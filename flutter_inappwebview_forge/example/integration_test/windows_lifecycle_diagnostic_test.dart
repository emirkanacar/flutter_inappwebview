import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_inappwebview_forge/flutter_inappwebview_forge.dart';
import 'package:integration_test/integration_test.dart';

import 'windows_diagnostic_util.dart';

// Opt-in Windows/WebView2 lifetime diagnostics for the records whose fix is
// in source but has never run on Windows:
//
// - #2840, #2733, #2575: create/destroy/recreate without a process crash
//   (MSVCP140 mutex, WinRT compositor lifetime).
// - #2752: geometry callbacks (resize, move, visibility) racing controller
//   teardown, with and without a transparent background.
// - #2814: FindInteractionController attached while the WebView, or a
//   child window from window.open, is closed.
// - #2778: HeadlessInAppWebView resize, renderer crash (Page.crash and a
//   killed renderer process), reload, dispose, recreate.
// - #2736: InAppBrowser resize, minimize/restore and close races.
//
// Each test also checks that no plugin host window is left behind.
//
// Run on Windows from flutter_inappwebview_forge/example:
//   fvm flutter test integration_test/windows_lifecycle_diagnostic_test.dart \
//     -d windows --dart-define=RUN_WINDOWS_DIAGNOSTICS=true
// A crash shows as a lost test connection, not a failed expectation; the
// runner script (tool/run_windows_diagnostics.ps1) records the exit
// code and the WebView2 crash logs.

const _run = bool.fromEnvironment('RUN_WINDOWS_DIAGNOSTICS');
const _cycles = int.fromEnvironment(
  'WINDOWS_DIAGNOSTIC_CYCLES',
  defaultValue: 20,
);
final _skip = !_run || !Platform.isWindows;
const _timeout = Timeout(Duration(minutes: 20));

const _page = '''
<!doctype html>
<html><head><title>lifecycle</title></head>
<body style="margin:0;background:transparent">
<p id="t">Windows lifecycle diagnostic</p>
<input id="f" value="find me find me">
</body></html>
''';

const _parentPage = '''
<!doctype html>
<html><head><title>parent</title></head>
<body><p>parent</p></body></html>
''';

Widget _app(Widget child) => MaterialApp(home: Scaffold(body: child));

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'Windows #2840/#2733/#2752/#2814 inline create-resize-dispose cycles',
    (tester) async {
      final runner = flutterRunnerWindow();
      expect(runner, isNotNull, reason: 'Flutter runner window not found');
      var size = const Size(600, 400);
      var show = false;
      var cycle = 0;
      late StateSetter setState;
      InAppWebViewController? controller;
      FindInteractionController? findController;
      var loaded = false;
      final outcomes = <String>[];

      await tester.pumpWidget(
        _app(
          StatefulBuilder(
            builder: (context, set) {
              setState = set;
              if (!show) return const Center(child: Text('empty'));
              return Center(
                child: SizedBox.fromSize(
                  size: size,
                  child: InAppWebView(
                    key: ValueKey('inline-$cycle'),
                    findInteractionController: findController,
                    initialSettings: InAppWebViewSettings(
                      transparentBackground: cycle % 3 == 0,
                    ),
                    initialData: InAppWebViewInitialData(data: _page),
                    onWebViewCreated: (c) => controller = c,
                    onLoadStop: (c, url) => loaded = true,
                  ),
                ),
              );
            },
          ),
        ),
      );

      for (cycle = 0; cycle < _cycles; cycle++) {
        loaded = false;
        controller = null;
        // One controller per WebView; a rebuild must not swap it.
        findController = cycle.isEven ? FindInteractionController() : null;
        size = const Size(600, 400);
        setState(() => show = true);
        final didLoad = await pumpUntil(tester, () => loaded);
        expect(didLoad, isTrue, reason: 'cycle $cycle: no onLoadStop');

        await findController?.findAll(find: 'find');
        // A pending callback that must complete, not hang, at dispose.
        final pending = controller!.callAsyncJavaScript(
          functionBody:
              'await new Promise(r => setTimeout(r, 3000)); return "done";',
        );

        // Geometry churn: Flutter layout changes and a native window resize,
        // the last ones in the same frame as the removal (#2752).
        for (var i = 0; i < 5; i++) {
          setState(() => size = Size(400.0 + i * 37, 300.0 + i * 23));
          await tester.pump(const Duration(milliseconds: 16));
        }
        resizeWindow(runner!.hwnd, 900 + cycle % 3 * 40, 700);
        setState(() {
          size = const Size(320, 240);
          show = false;
        });
        resizeWindow(runner.hwnd, 1000, 760);
        await tester.pump(const Duration(milliseconds: 300));

        String outcome;
        try {
          final result = await pending.timeout(const Duration(seconds: 5));
          outcome = result?.error ?? 'value:${result?.value}';
        } on TimeoutException {
          outcome = 'timeout';
        } catch (e) {
          outcome = 'exception:${e.runtimeType}';
        }
        outcomes.add(outcome);
        diag('inline-cycle', {
          'cycle': cycle,
          'transparent': cycle % 3 == 0,
          'find': cycle.isEven,
          'pending': outcome,
        });
      }

      final leftOver = await pumpUntil(
        tester,
        () => pluginHostWindows(kInlineWebViewClass).isEmpty,
        timeout: const Duration(seconds: 10),
      );
      diag('inline-summary', {
        'cycles': _cycles,
        'leaked': pluginHostWindows(kInlineWebViewClass).length,
        'outcomes': outcomes.toSet(),
      });
      expect(
        outcomes,
        isNot(contains('timeout')),
        reason: 'a pending callAsyncJavaScript never completed at dispose',
      );
      expect(leftOver, isTrue, reason: 'leaked CustomPlatformView windows');
    },
    skip: _skip,
    timeout: _timeout,
  );

  testWidgets(
    'Windows #2814 child window close with FindInteractionController',
    (tester) async {
      InAppWebViewController? parent;
      CreateWindowAction? childAction;
      FindInteractionController? childFind;
      InAppWebViewController? child;
      var parentLoaded = false;
      var childLoaded = false;
      var closeEvents = 0;
      late StateSetter setState;

      await tester.pumpWidget(
        _app(
          StatefulBuilder(
            builder: (context, set) {
              setState = set;
              return Column(
                children: [
                  Expanded(
                    child: InAppWebView(
                      initialSettings: InAppWebViewSettings(
                        javaScriptCanOpenWindowsAutomatically: true,
                        supportMultipleWindows: true,
                      ),
                      initialData: InAppWebViewInitialData(data: _parentPage),
                      onWebViewCreated: (c) => parent = c,
                      onLoadStop: (c, url) => parentLoaded = true,
                      onCreateWindow: (c, action) async {
                        set(() {
                          childAction = action;
                          childFind = FindInteractionController();
                        });
                        return true;
                      },
                    ),
                  ),
                  if (childAction != null)
                    Expanded(
                      child: InAppWebView(
                        key: ValueKey(childAction!.windowId),
                        windowId: childAction!.windowId,
                        findInteractionController: childFind,
                        onWebViewCreated: (c) => child = c,
                        onLoadStop: (c, url) => childLoaded = true,
                        onCloseWindow: (c) {
                          closeEvents++;
                          set(() => childAction = null);
                        },
                      ),
                    ),
                ],
              );
            },
          ),
        ),
      );
      expect(await pumpUntil(tester, () => parentLoaded), isTrue);

      final cycles = (_cycles / 2).ceil();
      var opened = 0;
      for (var cycle = 0; cycle < cycles; cycle++) {
        childLoaded = false;
        child = null;
        // WebView2 blocks the opener's window.open until the
        // NewWindowRequested deferral completes, which happens when the child
        // InAppWebView is created. Pump frames while it is pending; awaiting
        // it first would deadlock the test (frames only run on pump).
        final opening = parent!.evaluateJavascript(
          source:
              "window.open('about:blank#c$cycle', '_blank', 'width=300,height=200'); true",
        );
        final didOpen = await pumpUntil(
          tester,
          () => childAction != null && child != null,
          timeout: const Duration(seconds: 10),
        );
        await opening.timeout(
          const Duration(seconds: 5),
          onTimeout: () {
            diag('child-open-script-timeout', {'cycle': cycle});
            return null;
          },
        );
        if (!didOpen) {
          diag('child-open-missing', {'cycle': cycle});
          break;
        }
        opened++;
        await pumpUntil(
          tester,
          () => childLoaded,
          timeout: const Duration(seconds: 5),
        );
        await childFind?.findAll(find: 'x');
        final closesBefore = closeEvents;
        await child!.evaluateJavascript(source: 'window.close()');
        final closed = await pumpUntil(
          tester,
          () => closeEvents > closesBefore,
          timeout: const Duration(seconds: 5),
        );
        if (!closed) {
          // Remove the child anyway, which is the host-close path.
          setState(() => childAction = null);
        }
        await tester.pump(const Duration(milliseconds: 300));
        diag('child-cycle', {'cycle': cycle, 'closeEvent': closed});
      }

      // The parent must still answer after every child teardown.
      final alive = await parent!.evaluateJavascript(source: '1 + 1');
      diag('child-summary', {
        'opened': opened,
        'closeEvents': closeEvents,
        'parentAlive': alive,
      });
      expect(
        opened,
        greaterThan(0),
        reason: 'window.open never reached onCreateWindow',
      );
      expect(alive, anyOf(2, 2.0));
    },
    skip: _skip,
    timeout: _timeout,
  );

  testWidgets(
    'Windows #2778 headless resize, renderer crash, dispose, recreate',
    (tester) async {
      final outcomes = <String>[];
      final failures = <String>[];
      for (var cycle = 0; cycle < _cycles; cycle++) {
        var loads = 0;
        final failed = Completer<ProcessFailedDetail>();
        var terminated = false;
        final headless = HeadlessInAppWebView(
          initialSize: const Size(800, 600),
          initialData: InAppWebViewInitialData(data: _page),
          onLoadStop: (c, url) => loads++,
          // WebView2 reports a renderer exit as RENDER_PROCESS_EXITED:
          // onProcessFailed and onWebContentProcessDidTerminate. Only a
          // browser-process exit maps to onRenderProcessGone.
          onProcessFailed: (c, detail) {
            if (!failed.isCompleted) failed.complete(detail);
          },
          onWebContentProcessDidTerminate: (c) => terminated = true,
        );
        await headless.run();
        if (!await pumpUntil(tester, () => loads > 0)) {
          throw StateError('cycle $cycle: no onLoadStop');
        }

        for (var i = 0; i < 10; i++) {
          unawaited(headless.setSize(Size(400.0 + i * 50, 300.0 + i * 30)));
        }

        var crashed = 'no';
        if (cycle.isOdd) {
          // Crash the renderer two ways: from inside (Page.crash) and by
          // killing the renderer process, as a real renderer failure does.
          // Resize while it is gone, then restart it with reload().
          final how = cycle % 4 == 1 ? 'page-crash' : 'kill';
          if (how == 'page-crash') {
            unawaited(
              headless.webViewController
                      ?.callDevToolsProtocolMethod(methodName: 'Page.crash')
                      .then<void>((_) {}, onError: (_) {}) ??
                  Future<void>.value(),
            );
          } else {
            final killed = await killWebViewRenderers();
            if (killed.isEmpty) failures.add('$cycle: no renderer to kill');
          }
          final gotEvent = await pumpUntil(
            tester,
            () => failed.isCompleted,
            timeout: const Duration(seconds: 10),
          );
          unawaited(headless.setSize(const Size(640, 480)));
          var recovered = false;
          if (gotEvent) {
            final before = loads;
            unawaited(headless.webViewController?.reload());
            recovered = await pumpUntil(tester, () => loads > before);
          }
          final kind = gotEvent
              ? (await failed.future).kind.toNativeValue()
              : null;
          crashed =
              '$how(event=$gotEvent kind=$kind '
              'terminated=$terminated recovered=$recovered)';
          if (!gotEvent) failures.add('$cycle: $how: no onProcessFailed');
          if (gotEvent && !terminated) {
            failures.add('$cycle: $how: no onWebContentProcessDidTerminate');
          }
          if (gotEvent && !recovered) {
            failures.add('$cycle: $how: no load after reload');
          }
        }

        final sizeBefore = await headless.getSize();
        unawaited(headless.setSize(const Size(500, 500)));
        await headless.dispose();
        outcomes.add(crashed);
        diag('headless-cycle', {
          'cycle': cycle,
          'crash': crashed,
          'size': sizeBefore,
        });
        await tester.pump(const Duration(milliseconds: 100));
      }

      final clean = await pumpUntil(
        tester,
        () =>
            processWindowsOfClass(kHeadlessWebViewClass).isEmpty &&
            pluginHostWindows(kHeadlessWebViewClass).isEmpty,
        timeout: const Duration(seconds: 10),
      );
      diag('headless-summary', {
        'cycles': _cycles,
        'crashOutcomes': outcomes.toSet(),
        'failures': failures,
        'clean': clean,
      });
      expect(failures, isEmpty);
      expect(clean, isTrue, reason: 'leaked HeadlessInAppWebView windows');
    },
    skip: _skip,
    timeout: _timeout,
  );

  testWidgets(
    'Windows #2736 InAppBrowser resize, minimize and close races',
    (tester) async {
      await tester.pumpWidget(_app(const Center(child: Text('browser'))));
      final cycles = (_cycles / 2).ceil();
      var exits = 0;
      for (var cycle = 0; cycle < cycles; cycle++) {
        final browser = _DiagnosticBrowser();
        await browser.openData(data: _page);
        final opened = await pumpUntil(
          tester,
          () =>
              browser.loaded &&
              processWindowsOfClass(kInAppBrowserClass).isNotEmpty,
        );
        expect(opened, isTrue, reason: 'cycle $cycle: browser not shown');
        final window = processWindowsOfClass(kInAppBrowserClass).first;

        for (var i = 0; i < 5; i++) {
          resizeWindow(window.hwnd, 500 + i * 40, 400 + i * 30);
          await tester.pump(const Duration(milliseconds: 16));
        }
        minimizeWindow(window.hwnd);
        await tester.pump(const Duration(milliseconds: 200));
        restoreWindow(window.hwnd);

        // Close while resize messages are still queued: from Dart on even
        // cycles, from the title bar (WM_CLOSE) on odd ones.
        resizeWindow(window.hwnd, 700, 500);
        if (cycle.isEven) {
          unawaited(browser.close());
        } else {
          postClose(window.hwnd);
        }
        resizeWindow(window.hwnd, 720, 520);
        final exited = await pumpUntil(tester, () => browser.exited);
        if (exited) exits++;
        diag('browser-cycle', {
          'cycle': cycle,
          'closeBy': cycle.isEven ? 'dart' : 'wm_close',
          'onExit': exited,
        });
      }

      final clean = await pumpUntil(
        tester,
        () => processWindowsOfClass(kInAppBrowserClass).isEmpty,
        timeout: const Duration(seconds: 10),
      );
      diag('browser-summary', {
        'cycles': cycles,
        'exits': exits,
        'clean': clean,
      });
      expect(exits, cycles, reason: 'onExit missing after close');
      expect(clean, isTrue, reason: 'leaked InAppBrowser windows');
    },
    skip: _skip,
    timeout: _timeout,
  );
}

class _DiagnosticBrowser extends InAppBrowser {
  var loaded = false;
  var exited = false;

  @override
  void onLoadStop(WebUri? url) => loaded = true;

  @override
  void onExit() => exited = true;
}

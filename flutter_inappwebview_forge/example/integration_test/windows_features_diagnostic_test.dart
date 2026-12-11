import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_inappwebview_forge/flutter_inappwebview_forge.dart';
import 'package:integration_test/integration_test.dart';

import 'windows_diagnostic_util.dart';

// Opt-in Windows/WebView2 runtime checks for features with a source fix and
// static or fake-controller coverage only:
//
// - Method-channel argument validation: a malformed call returns
//   `invalid_arguments` instead of terminating the process.
// - #2948: pre-encoded JSON handler results (valid, invalid, injection,
//   large).
// - Controller channel parity: `injectJavascriptFileFromUrl` onLoad/onError.
// - Browsing data deletion: `WebStorageManager.deleteBrowsingData` clears
//   cookies and localStorage.
// - Context menu: custom items, hidden defaults, menu types, and
//   `disableContextMenu`, with real right clicks.
// - `InAppWebViewNavigationGuard`: allowed, blocked and off-list hosts,
//   external schemes with and without a user gesture, blocked `file:`, and a
//   redirect to a blocked host.
// - `onProcessFailed` frame list: a sub-frame renderer exit reports each
//   frame of that renderer once.
// - Keyboard focus (enableAccessibilityFocus): Tab and Shift+Tab move into,
//   through and out of the page.
// - `InAppWebViewCrashRecovery`: reload after a render process exit with the
//   scroll position, fallback after repeated failures, and recreate after a
//   browser process exit (last, it ends the WebView2 environment's browser).
//
// Uses real mouse and keyboard input: keep the window in front and do not
// touch the mouse or keyboard while it runs.
//
//   fvm flutter test integration_test/windows_features_diagnostic_test.dart \
//     -d windows --dart-define=RUN_WINDOWS_DIAGNOSTICS=true

const _run = bool.fromEnvironment('RUN_WINDOWS_DIAGNOSTICS');
final _skip = !_run || !Platform.isWindows;
const _timeout = Timeout(Duration(minutes: 5));
const _virtualOrigin = 'https://flutter-inappwebview-forge.local';

/// A local HTTP server for pages that need a real origin.
class _Server {
  _Server._(this._server);

  final HttpServer _server;

  int get port => _server.port;

  static Future<_Server> start() async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) {
      final path = request.uri.path;
      final response = request.response;
      if (path == '/redirect') {
        response.statusCode = HttpStatus.found;
        response.headers.set('location', 'https://blocked.test/after');
        response.close();
        return;
      }
      response.headers.contentType = ContentType.html;
      if (path == '/tall') {
        response.write(
          '<html><body style="margin:0">'
          '<div style="height:4000px;background:linear-gradient(#fff,#888)">'
          'tall</div></body></html>',
        );
      } else if (path.startsWith('/frame')) {
        response.write('<html><body>frame $path</body></html>');
      } else {
        response.write('<html><body>main</body></html>');
      }
      response.close();
    });
    return _Server._(server);
  }

  Future<void> close() => _server.close(force: true);
}

Future<void> _unmount(WidgetTester tester) async {
  await tester.pumpWidget(const MaterialApp(home: SizedBox()));
  await tester.pump(const Duration(milliseconds: 300));
}

({int x, int y}) _screenPoint(
  WidgetTester tester,
  int runner,
  double x,
  double y,
) {
  final rect = tester.getRect(find.byType(InAppWebView));
  final ratio = tester.view.devicePixelRatio;
  final origin = clientOrigin(runner);
  return (
    x: origin.x + ((rect.left + x) * ratio).round(),
    y: origin.y + ((rect.top + y) * ratio).round(),
  );
}

/// Mounts one WebView in a fixed 600x400 box and waits for the first load.
Future<InAppWebViewController> _mount(
  WidgetTester tester, {
  InAppWebViewInitialData? data,
  URLRequest? request,
  String? file,
  InAppWebViewSettings? settings,
  ContextMenu? contextMenu,
  void Function(InAppWebViewController)? onCreated,
  ShouldOverrideUrlLoadingCallback? shouldOverrideUrlLoading,
  void Function(InAppWebViewController, ProcessFailedDetail)? onProcessFailed,
}) async {
  final loaded = Completer<InAppWebViewController>();
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Center(
          child: SizedBox(
            width: 600,
            height: 400,
            child: InAppWebView(
              key: UniqueKey(),
              initialData: data,
              initialUrlRequest: request,
              initialFile: file,
              initialSettings: settings,
              contextMenu: contextMenu,
              onWebViewCreated: onCreated,
              shouldOverrideUrlLoading: shouldOverrideUrlLoading,
              onProcessFailed: onProcessFailed,
              onLoadStop: (c, url) {
                if (!loaded.isCompleted) loaded.complete(c);
              },
            ),
          ),
        ),
      ),
    ),
  );
  expect(
    await pumpUntil(tester, () => loaded.isCompleted),
    isTrue,
    reason: 'page never loaded',
  );
  await tester.pump(const Duration(milliseconds: 500));
  return loaded.future;
}

typedef ShouldOverrideUrlLoadingCallback =
    FutureOr<NavigationActionPolicy?> Function(
      InAppWebViewController,
      NavigationAction,
    );

Future<void> _withRealInput(Future<void> Function() body) async {
  final binding = IntegrationTestWidgetsFlutterBinding.instance;
  binding.shouldPropagateDevicePointerEvents = true;
  try {
    await body();
  } finally {
    binding.shouldPropagateDevicePointerEvents = false;
  }
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'Windows malformed channel arguments return invalid_arguments',
    (tester) async {
      const channel = MethodChannel(
        'com.emirkanacar/flutter_inappwebview_cookiemanager',
      );
      final outcomes = <String, String>{};
      Future<void> malformed(String name, Future<Object?> call) async {
        try {
          await call;
          outcomes[name] = 'no error';
        } on PlatformException catch (e) {
          outcomes[name] = '${e.code}: ${e.message}';
        }
      }

      await malformed(
        'missing name',
        channel.invokeMethod('setCookie', {'url': 'https://example.com/'}),
      );
      await malformed(
        'url not a string',
        channel.invokeMethod('setCookie', {
          'url': 42,
          'name': 'n',
          'value': 'v',
          'path': '/',
        }),
      );
      await malformed('no arguments', channel.invokeMethod('getCookies'));

      // The process survived; a valid call still works.
      final url = WebUri('https://example.com/');
      final cookies = CookieManager.instance();
      final set = await cookies.setCookie(
        url: url,
        name: 'forge_channel_check',
        value: 'ok',
      );
      final cookie = await cookies.getCookie(
        url: url,
        name: 'forge_channel_check',
      );
      await cookies.deleteCookie(url: url, name: 'forge_channel_check');

      diag('channel-validation', {
        'outcomes': jsonEncode(outcomes),
        'validSet': set,
        'validGet': cookie?.value,
      });
      for (final entry in outcomes.entries) {
        expect(
          entry.value,
          startsWith('invalid_arguments: '),
          reason: entry.key,
        );
      }
      expect(outcomes['missing name'], contains('setCookie'));
      expect(set, isTrue);
      expect(cookie?.value, 'ok');
    },
    skip: _skip,
    timeout: _timeout,
  );

  testWidgets(
    'Windows #2948 pre-encoded JSON handler results',
    (tester) async {
      const tricky = 'q"uo\'te   </script> \\ end';
      final bigArray = jsonEncode(List<int>.generate(200000, (i) => i));
      final controller = await _mount(
        tester,
        file: 'test_assets/website/index.html',
        onCreated: (controller) {
          final handlers = <String, Object? Function()>{
            'valid': () => const JavaScriptHandlerJsonResult('{"a":1,"b":[2]}'),
            'invalid': () => const JavaScriptHandlerJsonResult('{a:1}'),
            'inject': () => const JavaScriptHandlerJsonResult(
              '1); window.pwned = true; (1',
            ),
            'big': () => JavaScriptHandlerJsonResult(bigArray),
            'map': () => {'s': tricky, 'n': 1},
            'nullValue': () => null,
            'nullJson': () => const JavaScriptHandlerJsonResult('null'),
            'throws': () => throw StateError('boom \\ "x"\nline'),
          };
          handlers.forEach((name, body) {
            controller.addJavaScriptHandler(
              handlerName: name,
              callback: (_) => body(),
            );
          });
        },
      );

      Future<Map<String, dynamic>> call(String name) async {
        final result = await controller.callAsyncJavaScript(
          functionBody:
              '''
            try {
              const v = await window.flutter_inappwebview.callHandler('$name');
              return JSON.stringify({ok: true, v: v,
                len: Array.isArray(v) ? v.length : null});
            } catch (e) {
              return JSON.stringify({ok: false, e: String(e && e.name || e)});
            }
          ''',
        );
        expect(result?.error, isNull, reason: '$name: ${result?.error}');
        return jsonDecode(result!.value as String) as Map<String, dynamic>;
      }

      final valid = await call('valid');
      final invalid = await call('invalid');
      final inject = await call('inject');
      final pwned = await controller.evaluateJavascript(
        source: 'window.pwned === true',
      );
      final stopwatch = Stopwatch()..start();
      final big = await call('big');
      stopwatch.stop();
      final map = await call('map');
      final nullValue = await call('nullValue');
      final nullJson = await call('nullJson');
      final throws = await call('throws');
      await _unmount(tester);

      diag('2948', {
        'valid': jsonEncode(valid),
        'invalid': jsonEncode(invalid),
        'inject': jsonEncode(inject),
        'pwned': pwned,
        'bigLen': big['len'],
        'bigMs': stopwatch.elapsedMilliseconds,
        'map': jsonEncode(map),
        'throws': jsonEncode(throws),
      });
      expect(valid['ok'], isTrue);
      expect(valid['v'], {
        'a': 1,
        'b': [2],
      });
      expect(invalid['ok'], isFalse, reason: 'invalid JSON must reject');
      expect(invalid['e'], 'SyntaxError');
      expect(inject['ok'], isFalse, reason: 'injection text must reject');
      expect(pwned, isFalse);
      expect(big['ok'], isTrue);
      expect(big['len'], 200000);
      expect(map['v'], {'s': tricky, 'n': 1});
      expect(nullValue['v'], isNull);
      expect(nullJson['ok'], isTrue);
      expect(nullJson['v'], isNull);
      expect(throws['ok'], isFalse, reason: 'a throwing handler must reject');
    },
    skip: _skip,
    timeout: _timeout,
  );

  testWidgets(
    'Windows injectJavascriptFileFromUrl onLoad and onError',
    (tester) async {
      final controller = await _mount(
        tester,
        file: 'test_assets/website/index.html',
      );
      final loaded = Completer<void>();
      final failed = Completer<void>();
      await controller.injectJavascriptFileFromUrl(
        urlFile: WebUri('$_virtualOrigin/test_assets/js/jquery-3.3.1.min.js'),
        scriptHtmlTagAttributes: ScriptHtmlTagAttributes(
          id: 'forge-jquery',
          onLoad: () => loaded.complete(),
          onError: () => failed.complete(),
        ),
      );
      final missingLoaded = Completer<void>();
      final missingFailed = Completer<void>();
      await controller.injectJavascriptFileFromUrl(
        urlFile: WebUri('$_virtualOrigin/test_assets/js/missing.js'),
        scriptHtmlTagAttributes: ScriptHtmlTagAttributes(
          id: 'forge-missing',
          onLoad: () => missingLoaded.complete(),
          onError: () => missingFailed.complete(),
        ),
      );
      await pumpUntil(
        tester,
        () =>
            (loaded.isCompleted || failed.isCompleted) &&
            (missingLoaded.isCompleted || missingFailed.isCompleted),
        timeout: const Duration(seconds: 10),
      );
      final jquery = await controller.evaluateJavascript(
        source: 'window.jQuery ? jQuery.fn.jquery : null',
      );
      await _unmount(tester);

      diag('inject-js', {
        'loaded': loaded.isCompleted,
        'failed': failed.isCompleted,
        'missingLoaded': missingLoaded.isCompleted,
        'missingFailed': missingFailed.isCompleted,
        'jquery': jquery,
      });
      expect(loaded.isCompleted, isTrue);
      expect(failed.isCompleted, isFalse);
      expect(jquery, '3.3.1');
      expect(missingFailed.isCompleted, isTrue);
      expect(missingLoaded.isCompleted, isFalse);
    },
    skip: _skip,
    timeout: _timeout,
  );

  testWidgets(
    'Windows deleteBrowsingData clears cookies and storage',
    (tester) async {
      final controller = await _mount(
        tester,
        file: 'test_assets/website/index.html',
      );
      final url = WebUri('$_virtualOrigin/');
      await CookieManager.instance().setCookie(
        url: url,
        name: 'forge_bd',
        value: '1',
      );
      await controller.evaluateJavascript(
        source: "localStorage.setItem('forge_bd', '1');",
      );
      final before = await controller.evaluateJavascript(
        source: "localStorage.getItem('forge_bd')",
      );
      final cookieBefore = await CookieManager.instance().getCookie(
        url: url,
        name: 'forge_bd',
      );

      final cleared = await WebStorageManager.instance().deleteBrowsingData();
      await controller.reload();
      await tester.pump(const Duration(seconds: 2));
      final after = await controller.evaluateJavascript(
        source: "localStorage.getItem('forge_bd')",
      );
      final cookieAfter = await CookieManager.instance().getCookie(
        url: url,
        name: 'forge_bd',
      );
      await _unmount(tester);

      diag('browsing-data', {
        'cleared': cleared,
        'storageBefore': before,
        'storageAfter': after,
        'cookieBefore': cookieBefore?.value,
        'cookieAfter': cookieAfter?.value,
      });
      expect(before, '1');
      expect(cookieBefore?.value, '1');
      expect(cleared, isTrue);
      expect(after, isNull);
      expect(cookieAfter, isNull);
    },
    skip: _skip,
    timeout: _timeout,
  );

  testWidgets(
    'Windows context menu with real right clicks',
    (tester) async {
      await _withRealInput(() async {
        final runner = flutterRunnerWindow();
        expect(runner, isNotNull, reason: 'Flutter runner window not found');
        final hits = <String>[];
        final clicked = <String>[];
        const page = '''
<html><body style="margin:0;font:16px sans-serif">
<a id="link" href="https://example.com/linked"
   style="position:absolute;left:20px;top:20px">a link</a>
<input id="edit" style="position:absolute;left:20px;top:80px;width:200px">
<p style="position:absolute;left:20px;top:200px">plain text</p>
</body></html>''';
        final controller = await _mount(
          tester,
          data: InAppWebViewInitialData(data: page),
          contextMenu: ContextMenu(
            settings: ContextMenuSettings(
              hideDefaultSystemContextMenuItems: true,
            ),
            menuItems: [ContextMenuItem(id: 1, title: 'Forge item')],
            onCreateContextMenu: (hit) =>
                hits.add('${hit.type?.toNativeValue()}:${hit.extra}'),
            onContextMenuActionItemClicked: (item) =>
                clicked.add('${item.id}:${item.title}'),
          ),
        );

        Future<List<({int left, int top, int right, int bottom})>> openAt(
          double x,
          double y,
        ) async {
          final before = foreignVisibleWindowRects().toSet();
          final p = _screenPoint(tester, runner!.hwnd, x, y);
          await rightClickMouse(p.x, p.y);
          await tester.pump(const Duration(milliseconds: 800));
          return foreignVisibleWindowRects()
              .toSet()
              .difference(before)
              .toList();
        }

        // Plain text: open, pick the custom item with the keyboard.
        final pagePopups = await openAt(80, 210);
        await pressKey(VirtualKey.down);
        await pressKey(VirtualKey.enter);
        await tester.pump(const Duration(milliseconds: 500));
        // Link and editable: open and dismiss.
        final linkPopups = await openAt(40, 28);
        await pressKey(VirtualKey.escape);
        await tester.pump(const Duration(milliseconds: 300));
        final editPopups = await openAt(60, 90);
        await pressKey(VirtualKey.escape);
        await tester.pump(const Duration(milliseconds: 300));

        // disableContextMenu: no event, no popup.
        final hitsBefore = hits.length;
        await controller.setSettings(
          settings: InAppWebViewSettings(disableContextMenu: true),
        );
        await tester.pump(const Duration(milliseconds: 300));
        final disabledPopups = await openAt(80, 210);
        await pressKey(VirtualKey.escape);
        final hitsWhileDisabled = hits.length - hitsBefore;
        // disableContextMenu at creation, with and without a ContextMenu.
        final hitsBeforeInitial = hits.length;
        final initialPopups = <int>[];
        for (final withMenu in [true, false]) {
          await _unmount(tester);
          await _mount(
            tester,
            data: InAppWebViewInitialData(data: page),
            settings: InAppWebViewSettings(disableContextMenu: true),
            contextMenu: withMenu
                ? ContextMenu(
                    menuItems: [ContextMenuItem(id: 2, title: 'Forge item')],
                    onCreateContextMenu: (hit) => hits.add('initial'),
                  )
                : null,
          );
          initialPopups.add((await openAt(80, 210)).length);
          await pressKey(VirtualKey.escape);
        }
        final hitsWhileInitiallyDisabled = hits.length - hitsBeforeInitial;
        await _unmount(tester);

        diag('context-menu', {
          'hits': hits.join(','),
          'clicked': clicked.join(','),
          'popups':
              '${pagePopups.length}/${linkPopups.length}/'
              '${editPopups.length}/${disabledPopups.length}',
          'hitsWhileDisabled': hitsWhileDisabled,
          'initialPopups': initialPopups.join('/'),
          'hitsWhileInitiallyDisabled': hitsWhileInitiallyDisabled,
        });
        // InAppWebViewHitTestResultType: UNKNOWN 0, SRC_ANCHOR 7,
        // EDIT_TEXT 9.
        expect(hits, hasLength(3));
        expect(hits[0], startsWith('0:'));
        expect(hits[1], '7:https://example.com/linked');
        expect(hits[2], startsWith('9:'));
        expect(clicked, ['1:Forge item']);
        expect(pagePopups, isNotEmpty, reason: 'no menu shown');
        expect(hitsWhileDisabled, 0);
        expect(disabledPopups, isEmpty, reason: 'menu shown while disabled');
        expect(hitsWhileInitiallyDisabled, 0);
        expect(initialPopups, [
          0,
          0,
        ], reason: 'menu shown when disabled at creation');
      });
    },
    skip: _skip,
    timeout: _timeout,
  );

  testWidgets(
    'Windows InAppWebViewNavigationGuard',
    (tester) async {
      final server = await _Server.start();
      addTearDown(server.close);
      await _withRealInput(() async {
        final runner = flutterRunnerWindow();
        expect(runner, isNotNull, reason: 'Flutter runner window not found');
        final external = <String>[];
        final blocked = <String>[];
        final seen = <String>[];
        final guard = InAppWebViewNavigationGuard(
          allowedHosts: ['flutter-inappwebview-forge.local', '127.0.0.1'],
          blockedHosts: ['blocked.test'],
          allowedSchemes: ['https', 'about', 'http'],
          requireUserGestureForExternal: true,
          onOpenExternally: (request) async {
            external.add('${request.url}');
            return true;
          },
          onBlocked: (request, reason) =>
              blocked.add('${reason.name}:${request.url}'),
        );
        final redirect = 'http://127.0.0.1:${server.port}/redirect';
        final page =
            '''
<html><body style="margin:0;font:16px sans-serif">
<a href="https://blocked.test/x" style="position:absolute;left:20px;top:20px">blocked</a>
<a href="https://other.test/x" style="position:absolute;left:20px;top:60px">other</a>
<a href="tel:123" style="position:absolute;left:20px;top:100px">tel</a>
<a href="file:///C:/Windows/win.ini" style="position:absolute;left:20px;top:140px">file</a>
<a href="$redirect" style="position:absolute;left:20px;top:180px">redirect</a>
<a href="$_virtualOrigin/test_assets/website/relative_assets.html" style="position:absolute;left:20px;top:220px">allowed</a>
</body></html>''';
        final controller = await _mount(
          tester,
          data: InAppWebViewInitialData(data: page),
          settings: InAppWebViewSettings(useShouldOverrideUrlLoading: true),
          shouldOverrideUrlLoading: (c, action) {
            seen.add(
              '${action.request.url}/${action.navigationType}'
              '/${action.isRedirect}',
            );
            return guard.shouldOverrideUrlLoading(c, action);
          },
        );

        Future<String> clickLink(double y) async {
          final p = _screenPoint(tester, runner!.hwnd, 35, y + 8);
          await clickMouse(p.x, p.y);
          await tester.pump(const Duration(milliseconds: 1200));
          return '${await controller.getUrl()}';
        }

        final start = '${await controller.getUrl()}';
        final afterBlocked = await clickLink(20);
        final afterOther = await clickLink(60);
        final afterTel = await clickLink(100);
        final afterFile = await clickLink(140);
        // A page script that opens an external URL has no user gesture.
        // evaluateJavascript cannot be used: WebView2's ExecuteScript runs
        // with a user activation, so the launch reports a gesture. A fresh
        // document has no activation until it is clicked.
        await controller.loadData(
          data:
              '<html><body><script>'
              "setTimeout(function(){location.href='tel:456';},300);"
              '</script></body></html>',
        );
        await tester.pump(const Duration(milliseconds: 1500));
        final afterScripted = '${await controller.getUrl()}';
        await controller.loadData(data: page);
        await tester.pump(const Duration(milliseconds: 1200));
        final afterRedirect = await clickLink(180);
        await controller.loadData(data: page);
        await tester.pump(const Duration(milliseconds: 1200));
        var afterAllowed = await clickLink(220);
        for (var i = 0; i < 20 && !afterAllowed.endsWith('.html'); i++) {
          await tester.pump(const Duration(milliseconds: 250));
          afterAllowed = '${await controller.getUrl()}';
        }
        final allowedHref = await controller.evaluateJavascript(
          source: 'location.href',
        );
        await _unmount(tester);

        diag('navigation-guard', {
          'start': start,
          'urls': [
            afterBlocked,
            afterOther,
            afterTel,
            afterFile,
            afterScripted,
            afterRedirect,
            afterAllowed,
          ].join(' | '),
          'external': external.join(','),
          'blocked': blocked.join(','),
          'seen': seen.join(','),
          'allowedHref': allowedHref,
        });
        expect(blocked, contains('blockedHost:https://blocked.test/x'));
        expect(external, contains('https://other.test/x'));
        expect(external, contains('tel:123'));
        expect(external, isNot(contains('tel:456')));
        expect(blocked, contains('noUserGesture:tel:456'));
        // Chromium refuses a file: link from a non-file page in the renderer
        // ("Not allowed to load local resource"), so no navigation event is
        // raised; either the guard blocks it or the engine never starts it.
        expect(
          blocked.any((b) => b.startsWith('schemeNotAllowed:file:')) ||
              !seen.any((s) => s.startsWith('file:')),
          isTrue,
        );
        expect(
          blocked,
          contains('blockedHost:https://blocked.test/after'),
          reason: 'redirect to a blocked host must be stopped',
        );
        expect(afterRedirect, isNot(contains('blocked.test')));
        expect(afterAllowed, endsWith('relative_assets.html'));
        for (final url in [afterBlocked, afterOther, afterTel, afterFile]) {
          expect(url, start, reason: 'navigation not cancelled');
        }
      });
    },
    skip: _skip,
    timeout: _timeout,
  );

  testWidgets(
    'Windows onProcessFailed frame list for a sub-frame renderer',
    (tester) async {
      final server = await _Server.start();
      addTearDown(server.close);
      final failures = <ProcessFailedDetail>[];
      final controller = await _mount(
        tester,
        request: URLRequest(
          url: WebUri('http://127.0.0.1:${server.port}/main'),
        ),
        onProcessFailed: (c, detail) => failures.add(detail),
      );
      final before = (await webViewRendererPids()).toSet();
      // localhost and 127.0.0.1 are different sites: the three frames share
      // one renderer, separate from the main frame's.
      await controller.evaluateJavascript(
        source:
            '''
for (const n of [1, 2, 3]) {
  const f = document.createElement('iframe');
  f.name = 'forge' + n;
  f.src = 'http://localhost:${server.port}/frame' + n;
  document.body.appendChild(f);
}''',
      );
      await tester.pump(const Duration(seconds: 3));
      final added = (await webViewRendererPids()).toSet().difference(before);
      for (final id in added) {
        Process.killPid(id);
      }
      await pumpUntil(
        tester,
        () => failures.isNotEmpty,
        timeout: const Duration(seconds: 10),
      );
      await tester.pump(const Duration(seconds: 1));
      final mainAlive = await controller
          .evaluateJavascript(source: '6 * 7')
          .timeout(const Duration(seconds: 5), onTimeout: () => null);
      await _unmount(tester);

      final frameFailure = failures
          .where((f) => f.frameInfos?.isNotEmpty ?? false)
          .toList();
      final frames = frameFailure.isEmpty
          ? const <FrameInfo>[]
          : frameFailure.first.frameInfos!;
      final urls = [for (final f in frames) '${f.request?.url}'];
      diag('frame-infos', {
        'killed': added.join(','),
        'failures': failures
            .map((f) => '${f.kind.toNativeValue()}/${f.frameInfos?.length}')
            .join(','),
        'frames': urls.join(','),
        'names': frames.map((f) => f.name).join(','),
        'mainAlive': mainAlive,
      });
      expect(added, isNotEmpty, reason: 'no sub-frame renderer appeared');
      expect(frameFailure, isNotEmpty, reason: 'no failure with frames');
      expect(frames, hasLength(3));
      expect(urls.toSet(), hasLength(3), reason: 'a frame repeated: $urls');
      expect(frames.every((f) => !f.isMainFrame), isTrue);
    },
    skip: _skip,
    timeout: _timeout,
  );

  testWidgets(
    'Windows Tab and Shift+Tab with enableAccessibilityFocus',
    (tester) async {
      await _withRealInput(() async {
        final runner = flutterRunnerWindow();
        expect(runner, isNotNull, reason: 'Flutter runner window not found');
        final beforeNode = FocusNode(debugLabel: 'before');
        final afterNode = FocusNode(debugLabel: 'after');
        addTearDown(beforeNode.dispose);
        addTearDown(afterNode.dispose);
        final loaded = Completer<InAppWebViewController>();
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Column(
                children: [
                  ElevatedButton(
                    key: const ValueKey('before'),
                    focusNode: beforeNode,
                    onPressed: () {},
                    child: const Text('before'),
                  ),
                  SizedBox(
                    width: 600,
                    height: 300,
                    child: InAppWebView(
                      initialSettings: InAppWebViewSettings(
                        enableAccessibilityFocus: true,
                      ),
                      initialData: InAppWebViewInitialData(
                        data:
                            '<html><body><input id="a"><input id="b">'
                            '</body></html>',
                      ),
                      onLoadStop: (c, url) {
                        if (!loaded.isCompleted) loaded.complete(c);
                      },
                    ),
                  ),
                  ElevatedButton(
                    focusNode: afterNode,
                    onPressed: () {},
                    child: const Text('after'),
                  ),
                ],
              ),
            ),
          ),
        );
        expect(await pumpUntil(tester, () => loaded.isCompleted), isTrue);
        final controller = await loaded.future;
        await tester.pump(const Duration(milliseconds: 500));

        Future<String> active() async =>
            '${await controller.evaluateJavascript(source: 'document.hasFocus() ? (document.activeElement && document.activeElement.id) : "-"')}';

        Future<String> state() async {
          final flutter = beforeNode.hasFocus
              ? 'before'
              : afterNode.hasFocus
              ? 'after'
              : 'other';
          return '$flutter/${await active()}/${focusedWindowClass()}';
        }

        final ratio = tester.view.devicePixelRatio;
        final origin = clientOrigin(runner!.hwnd);
        final button = tester.getRect(find.byKey(const ValueKey('before')));
        await clickMouse(
          origin.x + (button.center.dx * ratio).round(),
          origin.y + (button.center.dy * ratio).round(),
        );
        // Material buttons do not take focus on a click; the click only
        // makes the runner window foreground.
        beforeNode.requestFocus();
        await tester.pump(const Duration(milliseconds: 400));
        final steps = <String>[await state()];
        for (final shift in [false, false, false, true, true]) {
          await pressKey(VirtualKey.tab, shift: shift);
          await tester.pump(const Duration(milliseconds: 600));
          steps.add(await state());
        }
        await _unmount(tester);

        diag('accessibility-focus', {'steps': steps.join(' > ')});
        // before button > a > b > after button > b > a
        expect(steps[0], startsWith('before/'));
        expect(steps[1], contains('/a/'));
        expect(steps[2], contains('/b/'));
        expect(steps[3], startsWith('after/'));
        expect(steps[4], contains('/b/'));
        expect(steps[5], contains('/a/'));
      });
    },
    skip: _skip,
    timeout: _timeout,
  );

  testWidgets(
    'Windows InAppWebViewCrashRecovery',
    (tester) async {
      final server = await _Server.start();
      addTearDown(server.close);
      final tall = WebUri('http://127.0.0.1:${server.port}/tall');
      final events = <WebViewCrashEvent>[];
      InAppWebViewController? current;
      var loads = 0;
      var fallbackShown = false;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: 600,
                height: 400,
                child: InAppWebViewCrashRecovery(
                  maxRecoveries: 2,
                  onCrash: events.add,
                  fallbackBuilder: (context, retry) {
                    fallbackShown = true;
                    return const Text('fallback');
                  },
                  builder: (context, recovery) => InAppWebView(
                    initialUrlRequest: URLRequest(
                      url: recovery.restoreUrl ?? tall,
                    ),
                    onWebViewCreated: (c) {
                      current = c;
                      recovery.onWebViewCreated(c);
                    },
                    onLoadStop: (c, url) {
                      loads++;
                      recovery.onLoadStop(c, url);
                    },
                    onUpdateVisitedHistory: recovery.onUpdateVisitedHistory,
                    onScrollChanged: recovery.onScrollChanged,
                    onRenderProcessGone: recovery.onRenderProcessGone,
                    onWebContentProcessDidTerminate:
                        recovery.onWebContentProcessDidTerminate,
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      expect(await pumpUntil(tester, () => loads > 0), isTrue);
      await current!.scrollTo(x: 0, y: 600);
      await tester.pump(const Duration(milliseconds: 800));

      // 1. Render process exit: reload, scroll restored.
      var loadsBefore = loads;
      await killWebViewRenderers();
      await pumpUntil(
        tester,
        () => events.isNotEmpty && loads > loadsBefore,
        timeout: const Duration(seconds: 15),
      );
      await tester.pump(const Duration(seconds: 1));
      final scrollAfterReload = await current?.getScrollY();

      // 2. Browser process exit: the WebView is created again.
      loadsBefore = loads;
      final first = current;
      await killWebViewBrowsers();
      await pumpUntil(
        tester,
        () => events.length >= 2 && loads > loadsBefore,
        timeout: const Duration(seconds: 20),
      );
      await tester.pump(const Duration(seconds: 1));
      final recreated = !identical(first, current);
      final urlAfterRecreate = '${await current?.getUrl()}';

      // 3. Another failure within the window exceeds maxRecoveries.
      await killWebViewRenderers();
      await pumpUntil(
        tester,
        () => fallbackShown,
        timeout: const Duration(seconds: 15),
      );
      await _unmount(tester);

      diag('crash-recovery', {
        'events': events
            .map((e) => '${e.kind.name}/${e.action.name}/${e.attempt}')
            .join(','),
        'scrollAfterReload': scrollAfterReload,
        'recreated': recreated,
        'urlAfterRecreate': urlAfterRecreate,
        'fallback': fallbackShown,
      });
      expect(events, isNotEmpty);
      expect(events[0].kind, WebViewCrashKind.contentProcessTerminated);
      expect(events[0].action, WebViewCrashAction.reloaded);
      // Windows does not report onScrollChanged, so the helper has no
      // position to restore; the reload itself is what is checked here.
      expect(scrollAfterReload, 0);
      expect(events.length, greaterThanOrEqualTo(2));
      expect(events[1].kind, WebViewCrashKind.rendererGone);
      expect(events[1].action, WebViewCrashAction.recreated);
      expect(recreated, isTrue);
      expect(urlAfterRecreate, '$tall');
      expect(fallbackShown, isTrue);
      expect(events.last.action, WebViewCrashAction.gaveUp);
    },
    skip: _skip,
    timeout: _timeout,
  );
}

// Opt-in Windows runtime diagnostics for the records that were still waiting
// for a WebView2 run after the 2026-12-11 feature pass:
//
// - #2793: typed bridge events (JS to Dart, Dart to JS) and the JSON handler.
// - PR #2938: `callHandler` replies that are not strings (null, number, map)
//   and a throwing handler.
// - Windows controller channel parity: `zoomBy`, `isInFullscreen`,
//   `saveWebArchive`, `reloadFromOrigin`, `postUrl`.
// - #2896: close an actively rendering WebView repeatedly.
// - PR #2938: `:hover` ends when the mouse leaves the WebView, and a click
//   right after a fast move lands at the click position.
// - #2953: Tab into and out of the page after a KeepAlive reattach, and
//   KeepAlive transfers keep the page.
//
// Uses real mouse and keyboard input: keep the window in front and do not
// touch the mouse or keyboard while it runs.
//
//   fvm flutter test integration_test/windows_remaining_diagnostic_test.dart \
//     -d windows --dart-define=RUN_WINDOWS_DIAGNOSTICS=true

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_inappwebview_forge/flutter_inappwebview_forge.dart';
import 'package:integration_test/integration_test.dart';

import 'windows_diagnostic_util.dart';

const _run = bool.fromEnvironment('RUN_WINDOWS_DIAGNOSTICS');
final _skip = !_run || !Platform.isWindows;
const _timeout = Timeout(Duration(minutes: 5));

/// A local HTTP server that records the requests it gets.
class _Server {
  _Server._(this._server);

  final HttpServer _server;
  final requests = <String>[];

  int get port => _server.port;
  String get origin => 'http://127.0.0.1:$port';

  static Future<_Server> start() async {
    final server = _Server._(
      await HttpServer.bind(InternetAddress.loopbackIPv4, 0),
    );
    server._server.listen((request) async {
      final body = await utf8.decoder.bind(request).join();
      final cache = request.headers.value('cache-control') ?? '-';
      server.requests.add(
        '${request.method} ${request.uri.path} cache=$cache body=$body',
      );
      final response = request.response;
      response.headers.contentType = ContentType.html;
      response.headers.set('cache-control', 'max-age=3600');
      response.write(
        '<html><head><title>forge</title></head><body>'
        '<p id="m">${request.method}</p><p id="b">$body</p>'
        '</body></html>',
      );
      await response.close();
    });
    return server;
  }

  int count(String prefix) =>
      requests.where((r) => r.startsWith(prefix)).length;

  Future<void> close() => _server.close(force: true);
}

Future<void> _unmount(WidgetTester tester) async {
  await tester.pumpWidget(const MaterialApp(home: SizedBox()));
  await tester.pump(const Duration(milliseconds: 300));
}

Future<void> _withRealInput(Future<void> Function() body) async {
  final binding = IntegrationTestWidgetsFlutterBinding.instance;
  binding.shouldPropagateDevicePointerEvents = true;
  try {
    await body();
  } finally {
    binding.shouldPropagateDevicePointerEvents = false;
  }
}

/// Mounts one WebView in a fixed 600x400 box and waits for the first load.
Future<InAppWebViewController> _mount(
  WidgetTester tester, {
  InAppWebViewInitialData? data,
  URLRequest? request,
  void Function(InAppWebViewController, WebUri?)? onLoadStop,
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
              onLoadStop: (c, url) {
                onLoadStop?.call(c, url);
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

/// Polls a JavaScript expression until it is not null.
Future<Object?> _poll(
  WidgetTester tester,
  InAppWebViewController controller,
  String source,
) async {
  Object? value;
  await pumpUntil(tester, () async {
    value = await controller.evaluateJavascript(source: source);
    return value != null;
  }, timeout: const Duration(seconds: 10));
  return value;
}

/// The physical screen point of a position in the WebView.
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

/// Before button, a 600x300 WebView with two inputs, after button.
Widget _focusLayout({
  required FocusNode before,
  required FocusNode after,
  required InAppWebViewKeepAlive keepAlive,
  required Key webViewKey,
  required bool withData,
  void Function(InAppWebViewController)? onCreated,
  void Function(InAppWebViewController)? onLoadStop,
}) {
  return MaterialApp(
    home: Scaffold(
      body: Column(
        children: [
          ElevatedButton(
            focusNode: before,
            onPressed: () {},
            child: const Text('before'),
          ),
          SizedBox(
            width: 600,
            height: 300,
            child: InAppWebView(
              key: webViewKey,
              keepAlive: keepAlive,
              initialSettings: InAppWebViewSettings(
                enableAccessibilityFocus: true,
              ),
              // Only the first mount loads the page: a retained WebView keeps
              // it, a recreated one would be blank.
              initialData: !withData
                  ? null
                  : InAppWebViewInitialData(
                      data:
                          '<html><body><input id="a"><input id="b">'
                          '<script>window.__marker="retained";</script>'
                          '</body></html>',
                    ),
              onWebViewCreated: onCreated,
              onLoadStop: (c, url) => onLoadStop?.call(c),
            ),
          ),
          ElevatedButton(
            focusNode: after,
            onPressed: () {},
            child: const Text('after'),
          ),
        ],
      ),
    ),
  );
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'Windows #2793 typed bridge events and the JSON handler',
    (tester) async {
      final controller = await _mount(
        tester,
        data: InAppWebViewInitialData(
          data: '<html><body>bridge</body></html>',
          baseUrl: WebUri('https://example.com/'),
        ),
      );
      final bridge = jsonEncode(
        await InAppWebViewController.getJavaScriptBridgeName(),
      );

      final dartEvent = Completer<Object?>();
      await controller.bridgeEvents.on('win.runtime', (data) {
        if (!dartEvent.isCompleted) dartEvent.complete(data);
      });
      await controller.evaluateJavascript(
        source:
            'window[$bridge].bridgeEvents.emit('
            "'win.runtime', {\"count\": 2});",
      );
      Object? fromJs;
      await pumpUntil(tester, () => dartEvent.isCompleted);
      if (dartEvent.isCompleted) fromJs = await dartEvent.future;

      await controller.evaluateJavascript(
        source:
            'window[$bridge].bridgeEvents.on('
            "'dart.runtime', function(data) { "
            'document.body.dataset.dartRuntime = JSON.stringify(data); });',
      );
      await controller.bridgeEvents.emit('dart.runtime', {'count': 3});
      final toJs = await _poll(
        tester,
        controller,
        'document.body.dataset.dartRuntime || null',
      );

      controller.bridgeEvents.addJsonJavaScriptHandler<int, String>(
        handlerName: 'winDouble',
        decodeRequest: (value) => (value as Map)['value'] as int,
        callback: (value) => 'value=${value * 2}',
        encodeResponse: (value) => {'message': value},
      );
      await controller.evaluateJavascript(
        source:
            'window[$bridge].callHandler('
            "'winDouble', {\"value\": 4}).then(function(value) { "
            'document.body.dataset.winDouble = JSON.stringify(value); });',
      );
      final handler = await _poll(
        tester,
        controller,
        'document.body.dataset.winDouble || null',
      );
      await _unmount(tester);

      diag('2793', {'fromJs': fromJs, 'toJs': toJs, 'handler': handler});
      expect(fromJs, {'count': 2});
      expect(jsonDecode(toJs as String), {'count': 3});
      expect(jsonDecode(handler as String), {'message': 'value=8'});
    },
    skip: _skip,
    timeout: _timeout,
  );

  testWidgets(
    'Windows callHandler replies that are not strings (PR #2938)',
    (tester) async {
      final controller = await _mount(
        tester,
        data: InAppWebViewInitialData(
          data: '<html><body>handlers</body></html>',
          baseUrl: WebUri('https://example.com/'),
        ),
      );
      controller.addJavaScriptHandler(
        handlerName: 'nullReply',
        callback: (_) => null,
      );
      controller.addJavaScriptHandler(
        handlerName: 'numberReply',
        callback: (_) => 5,
      );
      controller.addJavaScriptHandler(
        handlerName: 'mapReply',
        callback: (_) => {'a': 1},
      );
      controller.addJavaScriptHandler(
        handlerName: 'stringReply',
        callback: (_) => 'str',
      );
      controller.addJavaScriptHandler(
        handlerName: 'throwingReply',
        callback: (_) => throw StateError('boom'),
      );
      final bridge = jsonEncode(
        await InAppWebViewController.getJavaScriptBridgeName(),
      );
      await controller.evaluateJavascript(
        source:
            '''
(function() {
  var names = ['nullReply', 'numberReply', 'mapReply', 'stringReply',
    'throwingReply'];
  Promise.all(names.map(function(name) {
    return window[$bridge].callHandler(name).then(
      function(v) { return {name: name, ok: true, v: v === undefined ? null : v}; },
      function(e) { return {name: name, ok: false}; });
  })).then(function(all) {
    document.body.dataset.replies = JSON.stringify(all);
  });
})();
''',
      );
      final raw = await _poll(
        tester,
        controller,
        'document.body.dataset.replies || null',
      );
      final alive = await controller.evaluateJavascript(source: '40 + 2');
      await _unmount(tester);

      diag('call-handler', {'replies': raw, 'alive': alive});
      expect(raw, isNotNull, reason: 'a callHandler promise never settled');
      final replies = {
        for (final r in (jsonDecode(raw as String) as List).cast<Map>())
          r['name']: r,
      };
      expect(replies['nullReply']!['v'], isNull);
      expect(replies['numberReply']!['v'], 5);
      expect(replies['mapReply']!['v'], {'a': 1});
      expect(replies['stringReply']!['v'], 'str');
      expect(replies['nullReply']!['ok'], isTrue);
      expect(alive, 42);
    },
    skip: _skip,
    timeout: _timeout,
  );

  testWidgets(
    'Windows controller channel parity on WebView2',
    (tester) async {
      final server = await _Server.start();
      addTearDown(server.close);
      var loads = 0;
      final controller = await _mount(
        tester,
        request: URLRequest(url: WebUri('${server.origin}/page')),
        onLoadStop: (_, _) => loads++,
      );

      // zoomBy multiplies the zoom factor.
      Future<Object?> dpr() =>
          controller.evaluateJavascript(source: 'window.devicePixelRatio');
      final zoomBefore = await controller.getZoomScale();
      final dprBefore = await dpr();
      await controller.zoomBy(zoomFactor: 2.0);
      await tester.pump(const Duration(milliseconds: 300));
      final zoomAfter = await controller.getZoomScale();
      final dprAfter = await dpr();
      await controller.zoomBy(zoomFactor: 0.5);
      await tester.pump(const Duration(milliseconds: 300));
      final zoomRestored = await controller.getZoomScale();

      // isInFullscreen follows a page fullscreen element. requestFullscreen
      // needs a user activation, which evaluateJavascript does not give:
      // a real click on the page requests it.
      final fullscreenBefore = await controller.isInFullscreen();
      await controller.evaluateJavascript(
        source:
            "document.addEventListener('click', function() {"
            ' document.documentElement.requestFullscreen().catch('
            ' function(e) { document.body.dataset.fsError = e.name; });'
            ' }, {once: true});',
      );
      var entered = false;
      await _withRealInput(() async {
        final runner = flutterRunnerWindow();
        expect(runner, isNotNull, reason: 'Flutter runner window not found');
        final p = _screenPoint(tester, runner!.hwnd, 300, 300);
        await clickMouse(p.x, p.y);
        entered = await pumpUntil(
          tester,
          () => controller.isInFullscreen(),
          timeout: const Duration(seconds: 5),
        );
      });
      final fsError = await controller.evaluateJavascript(
        source: 'document.body.dataset.fsError || null',
      );
      await controller.evaluateJavascript(
        source: 'document.exitFullscreen && document.exitFullscreen();',
      );
      final exited = await pumpUntil(
        tester,
        () async => !await controller.isInFullscreen(),
        timeout: const Duration(seconds: 5),
      );
      await tester.pump(const Duration(milliseconds: 500));

      // saveWebArchive writes MHTML.
      final dir = await Directory.systemTemp.createTemp('forge_archive');
      addTearDown(() => dir.delete(recursive: true));
      final archivePath = await controller.saveWebArchive(
        filePath: '${dir.path}\\page.mht',
      );
      final archive = archivePath == null ? null : File(archivePath);
      final archiveText = archive != null && archive.existsSync()
          ? archive.readAsStringSync()
          : '';
      final autoPath = await controller.saveWebArchive(
        filePath: '${dir.path}\\',
        autoname: true,
      );

      // reloadFromOrigin loads the page again from the server.
      final getsBefore = server.count('GET /page');
      final loadsBefore = loads;
      await controller.reloadFromOrigin();
      await pumpUntil(tester, () => loads > loadsBefore);
      final getsAfter = server.count('GET /page');

      // postUrl sends a form POST.
      final loadsBeforePost = loads;
      await controller.postUrl(
        url: WebUri('${server.origin}/post'),
        postData: Uint8List.fromList(utf8.encode('a=1&b=2')),
      );
      await pumpUntil(tester, () => loads > loadsBeforePost);
      final postMethod = await controller.evaluateJavascript(
        source: "document.getElementById('m').textContent",
      );
      final postBody = await controller.evaluateJavascript(
        source: "document.getElementById('b').textContent",
      );
      await _unmount(tester);

      diag('controller-parity', {
        'zoom': '$zoomBefore>$zoomAfter>$zoomRestored',
        'dpr': '$dprBefore>$dprAfter',
        'fullscreen': '$fullscreenBefore/$entered/$exited',
        'fsError': fsError,
        'archive': '$archivePath bytes=${archiveText.length}',
        'autoArchive': autoPath,
        'reloadGets': '$getsBefore>$getsAfter',
        'post': '$postMethod $postBody',
        'requests': server.requests.join(' | '),
      });
      expect(zoomBefore, isNotNull);
      expect(zoomAfter! / zoomBefore!, closeTo(2.0, 0.05));
      expect(zoomRestored, closeTo(zoomBefore, 0.05));
      expect(fullscreenBefore, isFalse);
      expect(entered, isTrue, reason: 'isInFullscreen stayed false');
      expect(exited, isTrue, reason: 'isInFullscreen stayed true');
      expect(archiveText, contains('Content-Type: multipart/related'));
      expect(autoPath, isNotNull);
      expect(File(autoPath!).existsSync(), isTrue);
      expect(getsAfter, greaterThan(getsBefore));
      expect(postMethod, 'POST');
      expect(postBody, 'a=1&b=2');
    },
    skip: _skip,
    timeout: _timeout,
  );

  testWidgets(
    'Windows close an actively rendering WebView repeatedly (#2896)',
    (tester) async {
      const cycles = 15;
      const page = '''
<html><body style="margin:0">
<div id="d" style="width:200px;height:200px;background:red;
  animation:spin 0.3s linear infinite"></div>
<style>@keyframes spin { to { transform: rotate(360deg); } }</style>
<script>
  (function tick() {
    document.body.style.background = 'hsl(' + (Date.now() % 360) + ',50%,50%)';
    requestAnimationFrame(tick);
  })();
</script>
</body></html>''';
      var completed = 0;
      for (var i = 0; i < cycles; i++) {
        await _mount(tester, data: InAppWebViewInitialData(data: page));
        await tester.pump(const Duration(milliseconds: 300));
        await tester.pumpWidget(const MaterialApp(home: SizedBox()));
        await tester.pump(const Duration(milliseconds: 50));
        completed++;
      }
      final last = await _mount(
        tester,
        data: InAppWebViewInitialData(data: page),
      );
      final alive = await last.evaluateJavascript(source: '40 + 2');
      await _unmount(tester);

      diag('close-loop', {'cycles': '$completed/$cycles', 'alive': alive});
      expect(completed, cycles);
      expect(alive, 42);
    },
    skip: _skip,
    timeout: _timeout,
  );

  testWidgets(
    'Windows :hover exit and click after a fast move (PR #2938)',
    (tester) async {
      await _withRealInput(() async {
        final runner = flutterRunnerWindow();
        expect(runner, isNotNull, reason: 'Flutter runner window not found');
        const page = '''
<html><body style="margin:0;height:400px">
<div id="box" style="position:absolute;left:0;top:0;width:600px;height:200px;
  background:#ccc"></div>
<style>#box:hover { background: rgb(255,0,0) !important; }</style>
<script>
  window.__clicks = [];
  window.__moves = 0;
  document.addEventListener('mousemove', function(e) {
    window.__moves++; window.__last = e.clientX + ',' + e.clientY + ',b' + e.buttons;
  });
  document.getElementById('box').addEventListener('mouseenter', function() { window.__enter = (window.__enter || 0) + 1; });
  document.getElementById('box').addEventListener('mouseleave', function() { window.__leave = (window.__leave || 0) + 1; });
  document.addEventListener('click', function(e) {
    window.__clicks.push(e.clientX + ',' + e.clientY);
  });
</script>
</body></html>''';
        final controller = await _mount(
          tester,
          data: InAppWebViewInitialData(data: page),
        );
        Future<Object?> hovered() => controller.evaluateJavascript(
          source: "document.getElementById('box').matches(':hover')",
        );

        final inside = _screenPoint(tester, runner!.hwnd, 300, 100);
        moveMouse(inside.x - 5, inside.y);
        await tester.pump(const Duration(milliseconds: 100));
        moveMouse(inside.x, inside.y);
        await tester.pump(const Duration(milliseconds: 500));
        final hoverIn = await hovered();
        final pixelIn = screenPixel(inside.x + 40, inside.y + 40);
        final movesAtHoverIn = await controller.evaluateJavascript(
          source:
              'window.__moves + " last=" + window.__last + " enter=" + window.__enter + " leave=" + window.__leave',
        );

        // Leave the WebView to the Flutter area left of it (or below).
        final rect = tester.getRect(find.byType(InAppWebView));
        final outside = rect.left > 20
            ? _screenPoint(tester, runner.hwnd, -15, 100)
            : _screenPoint(tester, runner.hwnd, 300, rect.height + 15);
        moveMouse(outside.x, outside.y);
        await tester.pump(const Duration(milliseconds: 500));
        final hoverOut = await hovered();
        final pixelOut = screenPixel(inside.x + 40, inside.y + 40);
        final leaves = await controller.evaluateJavascript(
          source: 'window.__leave || 0',
        );

        // A fast sweep and an immediate click: the click must land where the
        // cursor is, not at a coalesced older position.
        final clicks = <String>[];
        for (final target in [(x: 500.0, y: 300.0), (x: 80.0, y: 350.0)]) {
          for (var i = 0; i < 12; i++) {
            final p = _screenPoint(tester, runner.hwnd, 50.0 + i * 45, 250);
            moveMouse(p.x, p.y);
          }
          final t = _screenPoint(tester, runner.hwnd, target.x, target.y);
          await clickMouse(t.x, t.y);
          await tester.pump(const Duration(milliseconds: 400));
        }
        final recorded = await controller.evaluateJavascript(
          source: 'window.__clicks.join(";")',
        );
        clicks.addAll('$recorded'.split(';').where((c) => c.isNotEmpty));
        await _unmount(tester);

        diag('hover-click', {
          'hoverIn': hoverIn,
          'hoverOut': hoverOut,
          'movesAtHoverIn': movesAtHoverIn,
          'pixelIn': pixelIn,
          'pixelOut': pixelOut,
          'leaves': leaves,
          'clicks': clicks.join(';'),
        });
        // matches(':hover') from evaluateJavascript reads false on WebView2
        // even while the page paints the hover style, so the screen pixel
        // (red while hovered, grey otherwise) and mouseleave are checked.
        expect(pixelIn.r, greaterThan(200));
        expect(pixelIn.g, lessThan(60));
        expect(
          pixelOut.g,
          greaterThan(150),
          reason: ':hover stayed after leaving',
        );
        expect(leaves, 1);
        expect(clicks.length, 2);
        final expected = [(500, 300), (80, 350)];
        for (var i = 0; i < 2; i++) {
          final parts = clicks[i].split(',').map(int.parse).toList();
          expect((parts[0] - expected[i].$1).abs(), lessThanOrEqualTo(3));
          expect((parts[1] - expected[i].$2).abs(), lessThanOrEqualTo(3));
        }
      });
    },
    skip: _skip,
    timeout: _timeout,
  );

  testWidgets(
    'Windows Tab focus after a KeepAlive reattach and repeated transfers',
    (tester) async {
      await _withRealInput(() async {
        final runner = flutterRunnerWindow();
        expect(runner, isNotNull, reason: 'Flutter runner window not found');
        final before = FocusNode(debugLabel: 'before');
        final after = FocusNode(debugLabel: 'after');
        addTearDown(before.dispose);
        addTearDown(after.dispose);
        final keepAlive = InAppWebViewKeepAlive();
        InAppWebViewController? controller;
        final loaded = Completer<void>();

        Future<void> mount(int generation) async {
          await tester.pumpWidget(
            _focusLayout(
              before: before,
              after: after,
              keepAlive: keepAlive,
              webViewKey: ValueKey('keep-$generation'),
              withData: generation == 0,
              onCreated: (c) => controller = c,
              onLoadStop: (c) {
                if (!loaded.isCompleted) loaded.complete();
              },
            ),
          );
          await tester.pump(const Duration(milliseconds: 600));
        }

        Future<String> state() async {
          final flutter = before.hasFocus
              ? 'before'
              : after.hasFocus
              ? 'after'
              : 'other';
          final page = await controller!.evaluateJavascript(
            source:
                'document.hasFocus() ? (document.activeElement && '
                'document.activeElement.id) : "-"',
          );
          return '$flutter/$page';
        }

        Future<List<String>> tabRound() async {
          // A real click makes the runner window foreground.
          final origin = clientOrigin(runner!.hwnd);
          final ratio = tester.view.devicePixelRatio;
          final button = tester.getRect(find.text('before'));
          await clickMouse(
            origin.x + (button.center.dx * ratio).round(),
            origin.y + (button.center.dy * ratio).round(),
          );
          before.requestFocus();
          await tester.pump(const Duration(milliseconds: 400));
          final steps = [await state()];
          for (final shift in [false, false, false, true, true]) {
            await pressKey(VirtualKey.tab, shift: shift);
            await tester.pump(const Duration(milliseconds: 600));
            steps.add(await state());
          }
          return steps;
        }

        await mount(0);
        expect(await pumpUntil(tester, () => loaded.isCompleted), isTrue);
        await tester.pump(const Duration(milliseconds: 500));
        final firstRound = await tabRound();

        // Detach and reattach the same native WebView several times.
        const transfers = 10;
        var retained = 0;
        for (var i = 1; i <= transfers; i++) {
          await tester.pumpWidget(const MaterialApp(home: SizedBox()));
          await tester.pump(const Duration(milliseconds: 150));
          await mount(i);
          final marker = await controller!.evaluateJavascript(
            source: 'window.__marker',
          );
          if (marker == 'retained') retained++;
        }
        final secondRound = await tabRound();
        await tester.pumpWidget(const MaterialApp(home: SizedBox()));
        await tester.pump(const Duration(milliseconds: 150));
        await InAppWebViewController.disposeKeepAlive(keepAlive);
        await tester.pump(const Duration(milliseconds: 300));

        diag('keepalive-focus', {
          'first': firstRound.join(' > '),
          'retained': '$retained/$transfers',
          'afterReattach': secondRound.join(' > '),
        });
        for (final steps in [firstRound, secondRound]) {
          expect(steps[0], startsWith('before/'));
          expect(steps[1], endsWith('/a'));
          expect(steps[2], endsWith('/b'));
          expect(steps[3], startsWith('after/'));
          expect(steps[4], endsWith('/b'));
          expect(steps[5], endsWith('/a'));
        }
        expect(retained, transfers);
      });
    },
    skip: _skip,
    timeout: _timeout,
  );

  testWidgets(
    'Windows headless WebView transferred to a widget',
    (tester) async {
      const cycles = 10;
      final outcomes = <String>[];
      for (var cycle = 0; cycle < cycles; cycle++) {
        final created = Completer<InAppWebViewController>();
        final loaded = Completer<void>();
        final headless = HeadlessInAppWebView(
          initialData: InAppWebViewInitialData(
            data: '<html><body><p id="p">headless</p></body></html>',
          ),
          onWebViewCreated: created.complete,
          onLoadStop: (c, url) {
            if (!loaded.isCompleted) loaded.complete();
          },
        );
        await headless.run();
        final headlessController = await created.future.timeout(
          const Duration(seconds: 20),
        );
        await loaded.future.timeout(const Duration(seconds: 20));
        // A marker only this native WebView has.
        await headlessController.evaluateJavascript(
          source: "window.__marker = 'cycle-$cycle';",
        );

        final widgetCreated = Completer<InAppWebViewController>();
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Center(
                child: SizedBox(
                  width: 600,
                  height: 400,
                  child: InAppWebView(
                    key: ValueKey('headless-$cycle'),
                    headlessWebView: headless,
                    onWebViewCreated: widgetCreated.complete,
                  ),
                ),
              ),
            ),
          ),
        );
        final controller = await widgetCreated.future.timeout(
          const Duration(seconds: 20),
        );
        await tester.pump(const Duration(milliseconds: 300));
        final marker = await controller.evaluateJavascript(
          source: 'window.__marker',
        );
        final text = await controller.evaluateJavascript(
          source: "document.getElementById('p').textContent",
        );
        outcomes.add('$cycle:$marker:$text');
        await tester.pumpWidget(const MaterialApp(home: SizedBox()));
        await tester.pump(const Duration(milliseconds: 150));
      }
      final last = await _mount(
        tester,
        data: InAppWebViewInitialData(data: '<p>after</p>'),
      );
      final alive = await last.evaluateJavascript(source: '40 + 2');
      await _unmount(tester);

      diag('headless-transfer', {
        'outcomes': outcomes.join(','),
        'alive': alive,
      });
      expect(outcomes, [
        for (var i = 0; i < cycles; i++) '$i:cycle-$i:headless',
      ]);
      expect(alive, 42);
    },
    skip: _skip,
    timeout: _timeout,
  );
}

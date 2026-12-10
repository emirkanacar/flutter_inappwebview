import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_inappwebview_forge/flutter_inappwebview_forge.dart';
import 'package:integration_test/integration_test.dart';

import 'windows_diagnostic_util.dart';

// Opt-in Windows/WebView2 runtime checks for records with a source fix and
// static coverage only:
//
// - #2872: loadFile serves Flutter assets from
//   https://flutter-inappwebview-forge.local, so relative CSS, JS, images and
//   fetch work.
// - #2725: getTitle returns the document title, not the URL.
// - #2812: pageZoom maps to the WebView2 ZoomFactor, at creation and later.
// - #2875: a permission request, including resources the Dart enum does not
//   know, reaches onPermissionRequest without crashing the process.
// - #2760: PullToRefreshSettings.allowWithNoScrollbar refreshes only from the
//   top of the page, and the default leaves touch scrolling alone.
// - Unreleased Windows controller methods: postUrl, reloadFromOrigin,
//   getSelectedText, isInFullscreen, saveWebArchive, zoomBy/getZoomScale
//   must not throw MissingPluginException.
//
//   fvm flutter test integration_test/windows_runtime_records_diagnostic_test.dart \
//     -d windows --dart-define=RUN_WINDOWS_DIAGNOSTICS=true

const _run = bool.fromEnvironment('RUN_WINDOWS_DIAGNOSTICS');
final _skip = !_run || !Platform.isWindows;
const _timeout = Timeout(Duration(minutes: 5));
const _virtualOrigin = 'https://flutter-inappwebview-forge.local';

Future<void> _mount(WidgetTester tester, Widget webView) => tester.pumpWidget(
  MaterialApp(
    home: Scaffold(
      body: Center(child: SizedBox(width: 600, height: 400, child: webView)),
    ),
  ),
);

Future<void> _unmount(WidgetTester tester) async {
  await tester.pumpWidget(const MaterialApp(home: SizedBox()));
  await tester.pump(const Duration(milliseconds: 300));
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'Windows #2872 loadFile relative assets',
    (tester) async {
      final loaded = Completer<InAppWebViewController>();
      await _mount(
        tester,
        InAppWebView(
          initialFile: 'test_assets/website/relative_assets.html',
          onLoadStop: (c, url) {
            if (!loaded.isCompleted) loaded.complete(c);
          },
        ),
      );
      expect(
        await pumpUntil(tester, () => loaded.isCompleted),
        isTrue,
        reason: 'asset page never loaded',
      );
      final controller = await loaded.future;

      final result = await controller.callAsyncJavaScript(
        functionBody: 'return await window.relativeAssets;',
      );
      final value = Map<String, dynamic>.from(result?.value as Map? ?? {});
      diag('2872', {...value, 'error': result?.error});

      expect(result?.error, isNull);
      expect(
        value['origin'],
        _virtualOrigin,
        reason: 'not served from the virtual host (legacy file: fallback?)',
      );
      expect(value['background'], 'rgb(0, 0, 255)', reason: 'CSS not applied');
      expect(value['jquery'], isNotNull, reason: 'relative script not loaded');
      expect(value['imageWidth'], greaterThan(0), reason: 'image not loaded');
      expect(value['fetched'], '200:true', reason: 'fetch of a relative URL');
      await _unmount(tester);
    },
    skip: _skip,
    timeout: _timeout,
  );

  testWidgets(
    'Windows #2725 title, #2812 pageZoom',
    (tester) async {
      Future<(InAppWebViewController, double)> open(double? zoom) async {
        final loaded = Completer<InAppWebViewController>();
        await _mount(
          tester,
          InAppWebView(
            key: ValueKey(zoom),
            initialSettings: InAppWebViewSettings(pageZoom: zoom),
            initialData: InAppWebViewInitialData(
              data:
                  '<html><head><title>Forge title 2725</title></head>'
                  '<body>zoom</body></html>',
            ),
            onLoadStop: (c, url) {
              if (!loaded.isCompleted) loaded.complete(c);
            },
          ),
        );
        expect(await pumpUntil(tester, () => loaded.isCompleted), isTrue);
        final c = await loaded.future;
        final dpr = await c.evaluateJavascript(
          source: 'window.devicePixelRatio',
        );
        return (c, (dpr as num).toDouble());
      }

      final (base, baseDpr) = await open(null);
      final title = await base.getTitle();
      final url = (await base.getUrl())?.toString();
      diag('2725', {'title': title, 'url': url});
      expect(title, 'Forge title 2725');
      await _unmount(tester);

      final (zoomed, zoomedDpr) = await open(1.5);
      final created = (await zoomed.getSettings())?.pageZoom;
      await zoomed.setSettings(settings: InAppWebViewSettings(pageZoom: 2.0));
      await tester.pump(const Duration(milliseconds: 500));
      final updated = (await zoomed.getSettings())?.pageZoom;
      final updatedDpr =
          (await zoomed.evaluateJavascript(source: 'window.devicePixelRatio')
                  as num)
              .toDouble();
      diag('2812', {
        'baseDpr': baseDpr,
        'createdZoom': created,
        'createdDpr': zoomedDpr,
        'updatedZoom': updated,
        'updatedDpr': updatedDpr,
      });
      expect(created, closeTo(1.5, 0.01));
      expect(updated, closeTo(2.0, 0.01));
      expect(zoomedDpr / baseDpr, closeTo(1.5, 0.1));
      expect(updatedDpr / baseDpr, closeTo(2.0, 0.1));
      await _unmount(tester);
    },
    skip: _skip,
    timeout: _timeout,
  );

  testWidgets(
    'Windows #2875 permission requests do not crash',
    (tester) async {
      final requests = <String>[];
      final loaded = Completer<InAppWebViewController>();
      await _mount(
        tester,
        InAppWebView(
          // A secure origin, so the permission APIs exist.
          initialFile: 'test_assets/website/index.html',
          onLoadStop: (c, url) {
            if (!loaded.isCompleted) loaded.complete(c);
          },
          onPermissionRequest: (c, request) async {
            requests.add(
              request.resources.map((r) => r.toNativeValue()).join('+'),
            );
            return PermissionResponse(
              resources: request.resources,
              action: PermissionResponseAction.DENY,
            );
          },
        ),
      );
      expect(await pumpUntil(tester, () => loaded.isCompleted), isTrue);
      final controller = await loaded.future;

      // Each call may need a user gesture or hardware the machine lacks; what
      // matters is that every request that reaches the plugin is parsed.
      await controller.evaluateJavascript(
        source: '''
      (function () {
        function q(f) { try { Promise.resolve(f()).catch(function () {}); } catch (e) {} }
        q(function () { return new Promise(function (r) {
          navigator.geolocation.getCurrentPosition(r, r); }); });
        q(function () { return Notification.requestPermission(); });
        q(function () { return navigator.clipboard.readText(); });
        q(function () { return navigator.requestMIDIAccess({sysex: true}); });
        q(function () { return window.getScreenDetails && window.getScreenDetails(); });
        q(function () { return window.queryLocalFonts && window.queryLocalFonts(); });
        q(function () { return navigator.mediaDevices.getUserMedia({video: true, audio: true}); });
      })();
      ''',
      );
      await pumpUntil(tester, () => false, timeout: const Duration(seconds: 5));
      final alive = await controller.evaluateJavascript(source: '40 + 2');
      diag('2875', {'requests': requests, 'alive': alive});
      expect(requests, isNotEmpty, reason: 'no permission request arrived');
      expect(alive, anyOf(42, 42.0));
      await _unmount(tester);
    },
    skip: _skip,
    timeout: _timeout,
  );

  testWidgets(
    'Windows #2760 pull-to-refresh with no scrollbar',
    (tester) async {
      Future<int> dragFromTop(
        PullToRefreshSettings settings, {
        required String page,
        int scrollY = 0,
      }) async {
        var refreshes = 0;
        late PullToRefreshController ptr;
        ptr = PullToRefreshController(
          settings: settings,
          onRefresh: () {
            refreshes++;
            ptr.endRefreshing();
          },
        );
        final loaded = Completer<InAppWebViewController>();
        await _mount(
          tester,
          InAppWebView(
            key: UniqueKey(),
            pullToRefreshController: ptr,
            initialData: InAppWebViewInitialData(data: page),
            onLoadStop: (c, url) {
              if (!loaded.isCompleted) loaded.complete(c);
            },
          ),
        );
        expect(await pumpUntil(tester, () => loaded.isCompleted), isTrue);
        final controller = await loaded.future;
        if (scrollY > 0) {
          await controller.scrollTo(x: 0, y: scrollY);
          await tester.pump(const Duration(milliseconds: 300));
        }

        final rect = tester.getRect(find.byType(InAppWebView));
        final gesture = await tester.startGesture(
          Offset(rect.center.dx, rect.top + 20),
          kind: PointerDeviceKind.touch,
        );
        // Let the async top-of-page check finish before moving.
        await tester.pump(const Duration(milliseconds: 400));
        for (var i = 0; i < 12; i++) {
          await gesture.moveBy(const Offset(0, 15));
          await tester.pump(const Duration(milliseconds: 16));
        }
        await gesture.up();
        await tester.pump(const Duration(milliseconds: 500));
        await ptr.setColor(Colors.red);
        await _unmount(tester);
        return refreshes;
      }

      const shortPage =
          '<body style="overflow:hidden;margin:0"><p>no scrollbar</p></body>';
      const longPage =
          '<body style="margin:0"><div style="height:4000px">long</div></body>';

      final atTop = await dragFromTop(
        PullToRefreshSettings(allowWithNoScrollbar: true),
        page: shortPage,
      );
      final scrolled = await dragFromTop(
        PullToRefreshSettings(allowWithNoScrollbar: true),
        page: longPage,
        scrollY: 800,
      );
      final defaults = await dragFromTop(
        PullToRefreshSettings(),
        page: shortPage,
      );
      diag('2760', {
        'noScrollbarAtTop': atTop,
        'scrolledMiddle': scrolled,
        'defaultSettings': defaults,
      });
      expect(atTop, 1, reason: 'no refresh from the top of a no-scroll page');
      expect(scrolled, 0, reason: 'refreshed from the middle of a page');
      expect(defaults, 0, reason: 'refreshed with allowWithNoScrollbar off');
    },
    skip: _skip,
    timeout: _timeout,
  );

  testWidgets(
    'Windows #2760 refresh indicator colours',
    (tester) async {
      final ptr = PullToRefreshController(
        settings: PullToRefreshSettings(
          allowWithNoScrollbar: true,
          color: Colors.blue,
          backgroundColor: Colors.yellow,
        ),
        onRefresh: () {},
      );
      final loaded = Completer<void>();
      await _mount(
        tester,
        InAppWebView(
          key: UniqueKey(),
          pullToRefreshController: ptr,
          initialData: InAppWebViewInitialData(data: '<p>colours</p>'),
          onLoadStop: (c, url) {
            if (!loaded.isCompleted) loaded.complete();
          },
        ),
      );
      expect(await pumpUntil(tester, () => loaded.isCompleted), isTrue);

      final indicator = find.byType(CircularProgressIndicator);
      (Color?, Color?) colours() {
        if (indicator.evaluate().isEmpty) return (null, null);
        final box = tester.widget<DecoratedBox>(
          find
              .ancestor(of: indicator, matching: find.byType(DecoratedBox))
              .first,
        );
        return (
          tester.widget<CircularProgressIndicator>(indicator).color,
          (box.decoration as BoxDecoration).color,
        );
      }

      await ptr.beginRefreshing();
      await tester.pump();
      final initial = colours();
      await ptr.setColor(Colors.red);
      await ptr.setBackgroundColor(Colors.green);
      await tester.pump();
      final changed = colours();
      await ptr.endRefreshing();
      await tester.pump();
      final hiddenAfterEnd = indicator.evaluate().isEmpty;
      diag('2760-colours', {
        'initial': initial,
        'changed': changed,
        'hiddenAfterEnd': hiddenAfterEnd,
      });
      await _unmount(tester);
      expect(initial, (Colors.blue, Colors.yellow));
      expect(changed, (Colors.red, Colors.green));
      expect(hiddenAfterEnd, isTrue);
    },
    skip: _skip,
    timeout: _timeout,
  );

  testWidgets(
    'Windows #2760 pull-to-refresh with real touch input',
    (tester) async {
      // Real WM_POINTER touch input from InjectTouchInput, the path a touch
      // screen uses, instead of synthetic Flutter events. The test binding
      // drops device pointer events unless told to pass them on.
      final binding = IntegrationTestWidgetsFlutterBinding.instance;
      // Reset in the body: flutter_test checks it before tear-downs run.
      try {
        binding.shouldPropagateDevicePointerEvents = true;
        final runner = flutterRunnerWindow();
        expect(runner, isNotNull, reason: 'Flutter runner window not found');

        Future<Map<String, Object?>> touchDrag(
          PullToRefreshSettings settings, {
          required String page,
          int scrollY = 0,
        }) async {
          var refreshes = 0;
          late PullToRefreshController ptr;
          ptr = PullToRefreshController(
            settings: settings,
            onRefresh: () {
              refreshes++;
              ptr.endRefreshing();
            },
          );
          final loaded = Completer<InAppWebViewController>();
          await _mount(
            tester,
            InAppWebView(
              key: UniqueKey(),
              pullToRefreshController: ptr,
              initialData: InAppWebViewInitialData(data: page),
              onLoadStop: (c, url) {
                if (!loaded.isCompleted) loaded.complete(c);
              },
            ),
          );
          expect(await pumpUntil(tester, () => loaded.isCompleted), isTrue);
          final controller = await loaded.future;
          if (scrollY > 0) {
            await controller.scrollTo(x: 0, y: scrollY);
            await tester.pump(const Duration(milliseconds: 300));
          }
          final before = await controller.getScrollY();

          final rect = tester.getRect(find.byType(InAppWebView));
          final ratio = tester.view.devicePixelRatio;
          final origin = clientOrigin(runner!.hwnd);
          final x = origin.x + (rect.center.dx * ratio).round();
          final y = origin.y + ((rect.top + 20) * ratio).round();
          final ownWindow = windowAtPoint(x, y).ownProcess;

          injectTouch(TouchPhase.down, x, y);
          // Let the async top-of-page check finish before moving.
          await tester.pump(const Duration(milliseconds: 400));
          for (var i = 1; i <= 12; i++) {
            injectTouch(TouchPhase.move, x, y + (i * 15 * ratio).round());
            await tester.pump(const Duration(milliseconds: 16));
          }
          injectTouch(TouchPhase.up, x, y + (12 * 15 * ratio).round());
          await tester.pump(const Duration(milliseconds: 800));
          final after = await controller.getScrollY();
          await _unmount(tester);
          return {
            'refreshes': refreshes,
            'scrollBefore': before,
            'scrollAfter': after,
            'ownWindow': ownWindow,
          };
        }

        const shortPage =
            '<body style="overflow:hidden;margin:0"><p>no scrollbar</p></body>';
        const longPage =
            '<body style="margin:0"><div style="height:4000px">long</div></body>';

        final atTop = await touchDrag(
          PullToRefreshSettings(allowWithNoScrollbar: true),
          page: shortPage,
        );
        final scrolled = await touchDrag(
          PullToRefreshSettings(allowWithNoScrollbar: true),
          page: longPage,
          scrollY: 800,
        );
        final defaults = await touchDrag(
          PullToRefreshSettings(),
          page: longPage,
          scrollY: 800,
        );
        diag('2760-touch', {
          'noScrollbarAtTop': atTop,
          'scrolledMiddle': scrolled,
          'defaultSettings': defaults,
        });
        for (final run in [atTop, scrolled, defaults]) {
          expect(
            run['ownWindow'],
            isTrue,
            reason: 'the touch point is covered by another window',
          );
        }
        expect(atTop['refreshes'], 1, reason: 'no refresh from the top');
        expect(scrolled['refreshes'], 0, reason: 'refreshed mid-page');
        expect(defaults['refreshes'], 0, reason: 'refreshed with defaults');
        expect(
          (defaults['scrollAfter']! as num) <
              (defaults['scrollBefore']! as num),
          isTrue,
          reason: 'touch drag did not scroll the page with default settings',
        );
      } finally {
        binding.shouldPropagateDevicePointerEvents = false;
      }
    },
    skip: _skip,
    timeout: _timeout,
  );

  testWidgets(
    'Windows controller methods added in Unreleased',
    (tester) async {
      final requests = <String>[];
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      server.listen((request) async {
        final body = await utf8.decodeStream(request);
        requests.add('${request.method} ${request.uri.path} $body');
        request.response.headers.contentType = ContentType.html;
        request.response.write(
          '<html><head><title>${request.method} ${request.uri.path}</title>'
          '</head><body><p id="s">select me</p></body></html>',
        );
        await request.response.close();
      });
      final base = 'http://127.0.0.1:${server.port}';

      var loads = 0;
      InAppWebViewController? controller;
      await _mount(
        tester,
        InAppWebView(
          initialUrlRequest: URLRequest(url: WebUri('$base/page')),
          onWebViewCreated: (c) => controller = c,
          onLoadStop: (c, url) => loads++,
        ),
      );
      expect(await pumpUntil(tester, () => loads > 0), isTrue);
      final c = controller!;
      final results = <String, Object?>{};

      Future<void> check(String name, Future<Object?> Function() call) async {
        try {
          results[name] = await call().timeout(const Duration(seconds: 15));
        } catch (e) {
          results[name] = 'THROW ${e.runtimeType}: $e';
        }
      }

      await check('getTitle', () => c.getTitle());
      await check('getSelectedText', () async {
        await c.evaluateJavascript(
          source: '''
        var r = document.createRange();
        r.selectNodeContents(document.getElementById('s'));
        getSelection().removeAllRanges(); getSelection().addRange(r);
        ''',
        );
        return c.getSelectedText();
      });
      await check('isInFullscreen', () => c.isInFullscreen());
      await check('zoomBy+getZoomScale', () async {
        await c.zoomBy(zoomFactor: 1.2);
        return c.getZoomScale();
      });
      await check('saveWebArchive', () async {
        final dir = await Directory.systemTemp.createTemp('forge_mht');
        final path = await c.saveWebArchive(filePath: '${dir.path}\\page.mht');
        final file = path == null ? null : File(path);
        final size = file != null && file.existsSync() ? file.lengthSync() : -1;
        await dir.delete(recursive: true);
        return size;
      });
      await check('reloadFromOrigin', () async {
        final before = requests.length;
        await c.reloadFromOrigin();
        await pumpUntil(tester, () => requests.length > before);
        return requests.length > before;
      });
      await check('postUrl', () async {
        final before = loads;
        await c.postUrl(
          url: WebUri('$base/post'),
          postData: Uint8List.fromList(utf8.encode('a=1&b=2')),
        );
        await pumpUntil(tester, () => loads > before);
        return requests.lastWhere(
          (r) => r.startsWith('POST'),
          orElse: () => '',
        );
      });

      diag('controller-methods', results);
      final thrown = results.entries
          .where((e) => '${e.value}'.startsWith('THROW'))
          .map((e) => '${e.key}: ${e.value}')
          .toList();
      expect(thrown, isEmpty);
      expect(results['getTitle'], 'GET /page');
      expect(results['getSelectedText'], 'select me');
      expect(results['isInFullscreen'], false);
      expect(results['saveWebArchive'], greaterThan(0));
      expect(results['reloadFromOrigin'], true);
      expect(results['postUrl'], 'POST /post a=1&b=2');
      await _unmount(tester);
    },
    skip: _skip,
    timeout: _timeout,
  );
}

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_inappwebview_forge/flutter_inappwebview_forge.dart';
import 'package:integration_test/integration_test.dart';

// Opt-in physical-device diagnostics for the iOS runtime records #2793
// (typed bridge events), PR #2853 (focus after platform-view reattachment),
// #2711 (stale goBack after teardown), and #2882 (openWithSystemBrowser
// without canOpenURL). The last test opens Safari; return to the app so the
// run can report its result.
const _runDiagnostic = bool.fromEnvironment(
  'RUN_IOS_RUNTIME_RECORDS_DIAGNOSTIC',
);
const _skip = !_runDiagnostic;

const _focusPage = '''
<!doctype html>
<html>
<body>
<input id="field" type="text">
<script>
  window.__forgeFocusEvents = 0;
  window.addEventListener('focus', function() { window.__forgeFocusEvents++; });
</script>
</body>
</html>
''';

String _historyPage(String name) =>
    '<!doctype html><html><body><p>$name</p></body></html>';

Future<void> _pumpUntil(
  WidgetTester tester,
  bool Function() condition, {
  required String reason,
  int attempts = 100,
}) async {
  for (var attempt = 0; attempt < attempts && !condition(); attempt++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
  expect(condition(), isTrue, reason: reason);
}

Future<Object?> _pollJavaScript(
  WidgetTester tester,
  InAppWebViewController controller,
  String source, {
  bool Function(Object?)? accept,
}) async {
  Object? value;
  for (var attempt = 0; attempt < 30; attempt++) {
    value = await controller.evaluateJavascript(source: source);
    if (accept == null ? value != null : accept(value)) return value;
    await tester.pump(const Duration(milliseconds: 100));
  }
  return value;
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'iOS #2793 typed bridge events and handlers work at runtime',
    (WidgetTester tester) async {
      final controllerCompleter = Completer<InAppWebViewController>();
      final dartEvent = Completer<Object?>();
      var loaded = false;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: InAppWebView(
              initialData: InAppWebViewInitialData(
                data: _historyPage('iOS bridge events diagnostic'),
                baseUrl: WebUri('https://example.com/'),
              ),
              onWebViewCreated: controllerCompleter.complete,
              onLoadStop: (controller, url) => loaded = true,
            ),
          ),
        ),
      );

      final controller = await controllerCompleter.future;
      await _pumpUntil(tester, () => loaded, reason: 'page did not load');
      final bridgeName = jsonEncode(
        await InAppWebViewController.getJavaScriptBridgeName(),
      );

      await controller.bridgeEvents.on('ios.runtime', (data) {
        if (!dartEvent.isCompleted) dartEvent.complete(data);
      });
      await controller.evaluateJavascript(
        source:
            'window[$bridgeName].bridgeEvents.emit('
            "'ios.runtime', {\"count\": 2});",
      );
      expect(await dartEvent.future.timeout(const Duration(seconds: 10)), {
        'count': 2,
      });

      await controller.evaluateJavascript(
        source:
            'window[$bridgeName].bridgeEvents.on('
            "'dart.runtime', function(data) { "
            'document.body.dataset.dartRuntime = JSON.stringify(data); });',
      );
      await controller.bridgeEvents.emit('dart.runtime', {'count': 3});
      final jsEvent = await _pollJavaScript(
        tester,
        controller,
        'document.body.dataset.dartRuntime || null',
      );
      expect(jsonDecode(jsEvent as String), {'count': 3});

      controller.bridgeEvents.addJsonJavaScriptHandler<int, String>(
        handlerName: 'iosDouble',
        decodeRequest: (value) => (value as Map)['value'] as int,
        callback: (value) => 'value=${value * 2}',
        encodeResponse: (value) => {'message': value},
      );
      await controller.evaluateJavascript(
        source:
            'window[$bridgeName].callHandler('
            "'iosDouble', {\"value\": 4}).then(function(value) { "
            'document.body.dataset.iosDouble = JSON.stringify(value); });',
      );
      final handlerResult = await _pollJavaScript(
        tester,
        controller,
        'document.body.dataset.iosDouble || null',
      );
      expect(jsonDecode(handlerResult as String), {'message': 'value=8'});
    },
    skip: _skip || !(Platform.isIOS || Platform.isMacOS),
    timeout: const Timeout(Duration(minutes: 2)),
  );

  testWidgets(
    'iOS PR #2853 requestFocus focuses the page after reattachment',
    (WidgetTester tester) async {
      final keepAlive = InAppWebViewKeepAlive();
      // Each attachment of a keepAlive WebView creates a new Dart controller.
      var controllerCompleter = Completer<InAppWebViewController>();
      var loaded = false;

      Widget webView() => InAppWebView(
        keepAlive: keepAlive,
        initialData: InAppWebViewInitialData(
          data: _focusPage,
          baseUrl: WebUri('https://example.com/'),
        ),
        onWebViewCreated: (controller) {
          if (!controllerCompleter.isCompleted) {
            controllerCompleter.complete(controller);
          }
        },
        onLoadStop: (controller, url) => loaded = true,
      );

      Widget host(bool showWebView) => MaterialApp(
        home: Scaffold(body: showWebView ? webView() : const Text('detached')),
      );

      await tester.pumpWidget(host(true));
      await controllerCompleter.future;
      await _pumpUntil(tester, () => loaded, reason: 'page did not load');

      for (var cycle = 0; cycle < 3; cycle++) {
        await tester.pumpWidget(host(false));
        await tester.pump(const Duration(milliseconds: 500));
        controllerCompleter = Completer<InAppWebViewController>();
        await tester.pumpWidget(host(true));
        final controller = await controllerCompleter.future.timeout(
          const Duration(seconds: 20),
        );
        // The reattached WKWebView joins a window one frame after
        // onWebViewCreated; UIKit refuses first responder until then.
        bool? focused;
        for (var attempt = 0; attempt < 30 && focused != true; attempt++) {
          await tester.pump(const Duration(milliseconds: 100));
          focused = await controller.requestFocus();
        }
        final hasFocus = await _pollJavaScript(
          tester,
          controller,
          'document.hasFocus()',
          accept: (value) => value == true,
        );
        final focusEvents = await controller.evaluateJavascript(
          source: 'window.__forgeFocusEvents',
        );
        debugPrint(
          'iOS #2853 cycle=$cycle requestFocus=$focused '
          'hasFocus=$hasFocus focusEvents=$focusEvents',
        );
        expect(focused, isTrue);
        expect(hasFocus, isTrue);
      }

      await InAppWebViewController.disposeKeepAlive(keepAlive);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 200));
    },
    skip: _skip || !Platform.isIOS,
    timeout: const Timeout(Duration(minutes: 2)),
  );

  testWidgets(
    'iOS #2711 stale goBack after teardown is a no-op',
    (WidgetTester tester) async {
      for (var cycle = 0; cycle < 4; cycle++) {
        final controllerCompleter = Completer<InAppWebViewController>();
        var loads = 0;

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: InAppWebView(
                initialData: InAppWebViewInitialData(
                  data: _historyPage('first-$cycle'),
                  baseUrl: WebUri('https://example.com/first'),
                ),
                onWebViewCreated: controllerCompleter.complete,
                onLoadStop: (controller, url) => loads++,
              ),
            ),
          ),
        );

        final controller = await controllerCompleter.future;
        await _pumpUntil(tester, () => loads >= 1, reason: 'first load');
        // A live goBack on an attached WebView completes normally.
        await controller.goBack();
        await tester.pump(const Duration(milliseconds: 200));

        // Simulate the app leaving and returning to the foreground, then
        // tear down the platform view while the Dart controller stays alive.
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.inactive,
        );
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
        // Race goBack against platform-view teardown: the call is sent
        // while the native channel is being removed. Calling a controller
        // after Dart disposal is a debug assertion by design, so the call
        // starts before the widget is removed.
        Object? staleError;
        final staleGoBack = controller.goBack().catchError((Object error) {
          staleError = error;
        });
        await tester.pumpWidget(const SizedBox.shrink());
        await staleGoBack;
        await tester.pump(const Duration(milliseconds: 500));
        debugPrint('iOS #2711 cycle=$cycle staleGoBackError=$staleError');
        expect(staleError, isNull);
      }
    },
    skip: _skip || !Platform.isIOS,
    timeout: const Timeout(Duration(minutes: 2)),
  );

  testWidgets(
    'iOS #2882 openWithSystemBrowser reports UIKit open results',
    (WidgetTester tester) async {
      Object? unopenableError;
      try {
        await InAppBrowser.openWithSystemBrowser(
          url: WebUri('forge-unregistered-scheme-2882://test'),
        );
      } catch (error) {
        unopenableError = error;
      }
      debugPrint('iOS #2882 unopenable error=$unopenableError');
      expect(unopenableError, isA<PlatformException>());
      expect(
        (unopenableError as PlatformException).message,
        contains('cannot be opened!'),
      );

      debugPrint('iOS #2882: Safari opens next; return to the app.');
      await InAppBrowser.openWithSystemBrowser(
        url: WebUri('https://flutter.dev'),
      );
      debugPrint('iOS #2882 https://flutter.dev opened');
    },
    skip: _skip || !Platform.isIOS,
    timeout: const Timeout(Duration(minutes: 2)),
  );
}

import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_inappwebview_forge/flutter_inappwebview_forge.dart';
import 'package:integration_test/integration_test.dart';

// Opt-in physical-device diagnostic for #2945: a renderer that dies while the
// web view is being disposed must not kill the app. Each round loads
// chrome://kill and disposes the web view after a different delay, so the
// renderer dies before, during, or after the dispose about:blank load. Check
// logcat afterwards for "wasn't handled by all associated webviews".
const _skip = !bool.fromEnvironment('RUN_ANDROID_RENDERER_KILL_DIAGNOSTIC');

const _page = '<!doctype html><html><body>renderer kill</body></html>';

Future<InAppWebViewController> _pumpWebView(
  WidgetTester tester,
  void Function() onGone,
) async {
  final controllerCompleter = Completer<InAppWebViewController>();
  var loaded = false;
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: InAppWebView(
          initialData: InAppWebViewInitialData(
            data: _page,
            baseUrl: WebUri('https://renderer-kill.example.com/'),
          ),
          onWebViewCreated: controllerCompleter.complete,
          onLoadStop: (controller, url) => loaded = true,
          onRenderProcessGone: (controller, detail) => onGone(),
        ),
      ),
    ),
  );
  final controller = await controllerCompleter.future;
  for (var attempt = 0; attempt < 100 && !loaded; attempt++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
  expect(loaded, isTrue, reason: 'page did not load');
  return controller;
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'Android renderer killed during dispose does not kill the app',
    (WidgetTester tester) async {
      final outcomes = <String>[];
      for (final delayMs in [0, 0, 5, 10, 20, 40, 80, 150, 300]) {
        var goneBeforeDispose = false;
        final controller = await _pumpWebView(
          tester,
          () => goneBeforeDispose = true,
        );
        unawaited(
          controller.loadUrl(
            urlRequest: URLRequest(url: WebUri('chrome://kill')),
          ),
        );
        if (delayMs > 0) {
          await Future<void>.delayed(Duration(milliseconds: delayMs));
        }
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(milliseconds: 1500));
        outcomes.add('delay=${delayMs}ms goneBeforeDispose=$goneBeforeDispose');
      }
      debugPrint('FORGE_2945_ROUNDS $outcomes');

      // The app is still alive: a new web view loads normally.
      await _pumpWebView(tester, () {});
      debugPrint('FORGE_2945_AFTER new web view loaded');
      await tester.pumpWidget(const SizedBox.shrink());
    },
    skip: _skip || !Platform.isAndroid,
    timeout: const Timeout(Duration(minutes: 3)),
  );
}

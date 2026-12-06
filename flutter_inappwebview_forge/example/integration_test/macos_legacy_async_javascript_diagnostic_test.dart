import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_inappwebview_forge/flutter_inappwebview_forge.dart';
import 'package:integration_test/integration_test.dart';

const _runDiagnostic = bool.fromEnvironment(
  'RUN_MACOS_LEGACY_ASYNC_JAVASCRIPT_DIAGNOSTIC',
);

// Opt-in runtime check for the macOS below-11 callAsyncJavaScript wrapper
// (evaluateJavaScript + onCallAsyncJavaScriptResultBelowIOS14Received).
// On macOS 10.15 the plugin takes this path by itself. On newer macOS it only
// runs when the `#available(macOS 11.0, *)` branch of `.callAsyncJavaScript`
// in WebViewChannelDelegate.swift is disabled by a local, uncommitted patch;
// the test logs which path answered (`MACOS_LEGACY_ASYNC path=...`).
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'macOS legacy callAsyncJavaScript wrapper',
    (tester) async {
      final created = Completer<InAppWebViewController>();
      var loads = 0;
      var show = true;
      late StateSetter setState;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, set) {
                setState = set;
                if (!show) return const SizedBox();
                return InAppWebView(
                  initialData: InAppWebViewInitialData(
                    data: '<!doctype html><html><body>legacy</body></html>',
                    baseUrl: WebUri('https://example.com/'),
                  ),
                  onWebViewCreated: created.complete,
                  onLoadStop: (_, __) => loads++,
                );
              },
            ),
          ),
        ),
      );

      final controller = await created.future;
      Future<void> waitLoads(int count) async {
        for (var i = 0; i < 100 && loads < count; i++) {
          await tester.pump(const Duration(milliseconds: 100));
        }
        expect(loads, greaterThanOrEqualTo(count), reason: 'page did not load');
      }

      await waitLoads(1);

      Future<CallAsyncJavaScriptResult?> call(
        String body, [
        Map<String, dynamic> arguments = const {},
      ]) async {
        final future = controller.callAsyncJavaScript(
          functionBody: body,
          arguments: arguments,
        );
        CallAsyncJavaScriptResult? result;
        var done = false;
        unawaited(
          future.then((value) {
            result = value;
            done = true;
          }),
        );
        for (var i = 0; i < 100 && !done; i++) {
          await tester.pump(const Duration(milliseconds: 100));
        }
        expect(done, isTrue, reason: 'callAsyncJavaScript did not complete');
        return result;
      }

      // Only the legacy wrapper encloses the body in `function(obj)`.
      final path = await call(
        'return typeof obj === "object" && obj !== null && obj.a === 1 '
        '? "legacy" : "native";',
        {'a': 1},
      );
      debugPrint('MACOS_LEGACY_ASYNC path=${path?.value}');

      const tricky = 'q"uo\'te </script> \\ end';
      final args = await call(
        'await new Promise(r => setTimeout(r, 200));'
        'return JSON.stringify({a: a + 1, s: s, l: l, n: n});',
        {
          'a': 41,
          's': tricky,
          'l': [1, 2],
          'n': null,
        },
      );
      expect(args?.error, isNull);
      expect(
        args?.value,
        '{"a":42,"s":${jsonEncode(tricky)},"l":[1,2],"n":null}',
      );

      final map = await call('return {x: x, y: [true]};', {'x': 'v'});
      expect(map?.error, isNull);
      expect(map?.value, {
        'x': 'v',
        'y': [true],
      });

      final rejected = await call('throw new Error("boom");');
      expect(rejected?.value, isNull);
      expect(rejected?.error, contains('boom'));

      final empty = await call('return null;');
      expect(empty?.error, isNull);
      expect(empty?.value, isNull);

      // A pending call completes when the page navigates away.
      final onNavigation = controller.callAsyncJavaScript(
        functionBody: 'await new Promise(() => {});',
      );
      await tester.pump(const Duration(milliseconds: 300));
      await controller.loadData(
        data: '<!doctype html><html><body>second</body></html>',
        baseUrl: WebUri('https://example.com/second'),
      );
      CallAsyncJavaScriptResult? navigated;
      var navigationDone = false;
      unawaited(
        onNavigation.then((value) {
          navigated = value;
          navigationDone = true;
        }),
      );
      for (var i = 0; i < 100 && !navigationDone; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(navigationDone, isTrue, reason: 'pending call kept on navigation');
      expect(navigated?.error, 'WebView navigation started');
      await waitLoads(2);

      // A pending call completes when the WebView is disposed.
      final onDispose = controller.callAsyncJavaScript(
        functionBody: 'await new Promise(() => {});',
      );
      await tester.pump(const Duration(milliseconds: 300));
      setState(() => show = false);
      CallAsyncJavaScriptResult? disposed;
      var disposeDone = false;
      unawaited(
        onDispose
            .then((value) {
              disposed = value;
              disposeDone = true;
            })
            .catchError((Object error) {
              debugPrint('MACOS_LEGACY_ASYNC dispose threw $error');
              disposeDone = true;
            }),
      );
      for (var i = 0; i < 100 && !disposeDone; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(disposeDone, isTrue, reason: 'pending call kept on dispose');
      debugPrint('MACOS_LEGACY_ASYNC dispose error=${disposed?.error}');
      expect(disposed?.error, 'WebView disposed');

      debugPrint('MACOS_LEGACY_ASYNC PASS');
    },
    skip: !_runDiagnostic || !Platform.isMacOS,
  );
}

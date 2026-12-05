import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_inappwebview_forge/flutter_inappwebview_forge.dart';
import 'package:integration_test/integration_test.dart';

// Opt-in physical-device diagnostic for PR #2954: disposing a web view while
// shouldInterceptRequest calls still wait for Dart must release the blocked
// WebView threads, ignore the late replies, and let a new web view load its
// intercepted resources at once.
const _skip = !bool.fromEnvironment('RUN_ANDROID_DISPOSE_INTERCEPT_DIAGNOSTIC');

String _page(String id, int images) =>
    '''
<!doctype html><html><body data-page="$id">
${List.generate(images, (i) => '<img src="https://intercept.example.com/$id-$i.png">').join()}
</body></html>
''';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'Android dispose with in-flight intercepted requests releases them',
    (WidgetTester tester) async {
      var slowStarted = 0;
      var slowFinished = 0;
      final firstCreated = Completer<void>();

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: InAppWebView(
              initialData: InAppWebViewInitialData(
                data: _page('slow', 6),
                baseUrl: WebUri('https://intercept.example.com/'),
              ),
              initialSettings: InAppWebViewSettings(
                useShouldInterceptRequest: true,
              ),
              onWebViewCreated: (_) => firstCreated.complete(),
              shouldInterceptRequest: (controller, request) async {
                if (!request.url.toString().contains('/slow-')) return null;
                slowStarted++;
                await Future<void>.delayed(const Duration(seconds: 12));
                slowFinished++;
                return null;
              },
            ),
          ),
        ),
      );
      await firstCreated.future;
      for (var attempt = 0; attempt < 50 && slowStarted == 0; attempt++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(slowStarted, greaterThan(0), reason: 'no request was intercepted');
      await tester.pump(const Duration(milliseconds: 500));
      final inFlight = slowStarted - slowFinished;

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 200));

      final watch = Stopwatch()..start();
      var fastIntercepted = 0;
      var loaded = false;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: InAppWebView(
              initialData: InAppWebViewInitialData(
                data: _page('fast', 6),
                baseUrl: WebUri('https://intercept.example.com/'),
              ),
              initialSettings: InAppWebViewSettings(
                useShouldInterceptRequest: true,
              ),
              shouldInterceptRequest: (controller, request) async {
                if (request.url.toString().contains('/fast-')) {
                  fastIntercepted++;
                }
                return null;
              },
              onLoadStop: (controller, url) => loaded = true,
            ),
          ),
        ),
      );
      for (var attempt = 0; attempt < 100 && !loaded; attempt++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      watch.stop();
      debugPrint(
        'Android #2954 inFlightAtDispose=$inFlight '
        'nextLoadMs=${watch.elapsedMilliseconds} fastIntercepted=$fastIntercepted',
      );
      expect(loaded, isTrue);
      expect(watch.elapsedMilliseconds, lessThan(8000));

      // Let the old handlers finish so their late replies hit the
      // cancelled callbacks while the app is still running.
      await Future<void>.delayed(const Duration(seconds: 12));
      await tester.pump(const Duration(milliseconds: 200));
      debugPrint('Android #2954 lateRepliesFinished=$slowFinished');
      await tester.pumpWidget(const SizedBox.shrink());
    },
    skip: _skip || !Platform.isAndroid,
    timeout: const Timeout(Duration(minutes: 2)),
  );
}

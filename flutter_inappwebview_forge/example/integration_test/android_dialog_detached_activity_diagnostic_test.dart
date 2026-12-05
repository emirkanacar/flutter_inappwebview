import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_inappwebview_forge/flutter_inappwebview_forge.dart';
import 'package:integration_test/integration_test.dart';

// Opt-in physical-device diagnostic for PR #2901 on Android: a Dart reply that
// arrives while the plugin has no activity must cancel the JavaScript dialog
// instead of leaving alert()/confirm()/prompt() blocked. The example
// MainActivity exposes a test-only channel that detaches the plugin from the
// activity (as a config change does) while the engine stays alive.
const _skip = !bool.fromEnvironment('RUN_ANDROID_DIALOG_DETACHED_DIAGNOSTIC');

const _activityChannel = MethodChannel(
  'com.emirkanacar.flutter_inappwebview_forge_example/android_2901_activity',
);

const _page = '''
<!doctype html><html><body>dialogs<script>
window.runDialogs = function () {
  window.dialogResult = null;
  setTimeout(function () {
    var start = Date.now();
    alert('a');
    var c = confirm('c');
    var p = prompt('p', 'default');
    window.dialogResult = JSON.stringify({c: c, p: p, ms: Date.now() - start});
  }, 0);
};
</script></body></html>
''';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'Android late dialog replies with a detached activity cancel the dialogs',
    (WidgetTester tester) async {
      // While detached, Dart answers late with handledByClient: false, which
      // makes the native side build a dialog with no activity.
      var handledByDart = false;
      var calls = 0;
      final controllerCompleter = Completer<InAppWebViewController>();
      var loaded = false;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: InAppWebView(
              initialData: InAppWebViewInitialData(
                data: _page,
                baseUrl: WebUri('https://dialogs.example.com/'),
              ),
              onWebViewCreated: controllerCompleter.complete,
              onLoadStop: (controller, url) => loaded = true,
              onJsAlert: (controller, request) async {
                calls++;
                if (handledByDart) {
                  return JsAlertResponse(
                    handledByClient: true,
                    action: JsAlertResponseAction.CONFIRM,
                  );
                }
                await Future<void>.delayed(const Duration(milliseconds: 1500));
                return JsAlertResponse(handledByClient: false);
              },
              onJsConfirm: (controller, request) async {
                calls++;
                if (handledByDart) {
                  return JsConfirmResponse(
                    handledByClient: true,
                    action: JsConfirmResponseAction.CONFIRM,
                  );
                }
                await Future<void>.delayed(const Duration(milliseconds: 1500));
                return JsConfirmResponse(handledByClient: false);
              },
              onJsPrompt: (controller, request) async {
                calls++;
                if (handledByDart) {
                  return JsPromptResponse(
                    handledByClient: true,
                    action: JsPromptResponseAction.CONFIRM,
                    value: 'from-dart',
                  );
                }
                await Future<void>.delayed(const Duration(milliseconds: 1500));
                return JsPromptResponse(handledByClient: false);
              },
            ),
          ),
        ),
      );
      final controller = await controllerCompleter.future;
      for (var attempt = 0; attempt < 100 && !loaded; attempt++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(loaded, isTrue);

      Future<Map<String, dynamic>?> runDialogs() async {
        await controller.evaluateJavascript(source: 'runDialogs();');
        for (var attempt = 0; attempt < 150; attempt++) {
          await tester.pump(const Duration(milliseconds: 100));
          // A blocked dialog also blocks evaluation; time out and retry.
          final raw = await controller
              .evaluateJavascript(source: 'window.dialogResult;')
              .timeout(const Duration(seconds: 2), onTimeout: () => null);
          if (raw is String) return jsonDecode(raw) as Map<String, dynamic>;
        }
        return null;
      }

      expect(await _activityChannel.invokeMethod<bool>('detach'), isTrue);
      Map<String, dynamic>? detached;
      try {
        detached = await runDialogs();
      } finally {
        expect(await _activityChannel.invokeMethod<bool>('reattach'), isTrue);
      }
      debugPrint('Android #2901 detached result=$detached calls=$calls');
      expect(detached, isNotNull, reason: 'JavaScript stayed blocked');
      expect(detached!['c'], isFalse);
      expect(detached['p'], isNull);
      expect(calls, 3);

      handledByDart = true;
      final attached = await runDialogs();
      debugPrint('Android #2901 reattached result=$attached');
      expect(attached, isNotNull);
      expect(attached!['c'], isTrue);
      expect(attached['p'], 'from-dart');
      await tester.pumpWidget(const SizedBox.shrink());
    },
    skip: _skip || !Platform.isAndroid,
    timeout: const Timeout(Duration(minutes: 2)),
  );
}

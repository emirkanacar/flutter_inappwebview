import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_inappwebview_forge/flutter_inappwebview_forge.dart';
import 'package:integration_test/integration_test.dart';

const _runDiagnostic = bool.fromEnvironment(
  'RUN_ANDROID_CAMERA_CAPTURE_DIAGNOSTIC',
);

const _page = '''
<!doctype html>
<html><head><meta name="viewport" content="width=device-width">
<style>
  label { display: block; margin: 24px; padding: 48px 0; font: 28px sans-serif;
          text-align: center; background: #1565c0; color: #fff; }
  input { display: none; }
</style></head>
<body>
<label>1. Photo<input id="photo" type="file" accept="image/*" capture="environment"></label>
<label>2. Video<input id="video" type="file" accept="video/*" capture="environment"></label>
<script>
  function report(kind, input) {
    var file = input.files && input.files[0];
    window.flutter_inappwebview.callHandler('cameraCapture', {
      kind: kind,
      count: input.files ? input.files.length : 0,
      name: file ? file.name : null,
      type: file ? file.type : null,
      size: file ? file.size : 0
    });
  }
  document.getElementById('photo').onchange = function () { report('photo', this); };
  document.getElementById('video').onchange = function () { report('video', this); };
</script>
</body></html>
''';

// Opt-in manual diagnostic for the Android camera/video capture upload path
// (FileProvider `Captures/` mapping, PR #2931 follow-up). A person at the
// device taps "1. Photo", takes and confirms a photo, then taps "2. Video",
// records a short clip, and confirms it. The host grants CAMERA when the test
// prints FORGE_CAMERA_READY, because the example declares the permission and
// the plugin falls back to the document picker while it is not granted.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized()
          .shouldPropagateDevicePointerEvents =
      true;

  testWidgets(
    'Android camera capture upload diagnostic',
    (WidgetTester tester) async {
      final results = <String, Completer<Map<String, dynamic>>>{
        'photo': Completer(),
        'video': Completer(),
      };
      var loaded = false;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SafeArea(
              child: InAppWebView(
                initialData: InAppWebViewInitialData(
                  data: _page,
                  baseUrl: WebUri('https://example.com/'),
                ),
                initialSettings: InAppWebViewSettings(javaScriptEnabled: true),
                onWebViewCreated: (controller) {
                  controller.addJavaScriptHandler(
                    handlerName: 'cameraCapture',
                    callback: (args) {
                      if (args.isEmpty || args.first is! Map) return;
                      final data = (args.first as Map).cast<String, dynamic>();
                      final completer = results[data['kind']];
                      if (completer != null && !completer.isCompleted) {
                        completer.complete(data);
                      }
                    },
                  );
                },
                onLoadStop: (controller, url) => loaded = true,
              ),
            ),
          ),
        ),
      );

      for (var attempt = 0; attempt < 100 && !loaded; attempt++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(loaded, isTrue);
      debugPrint('FORGE_CAMERA_READY');

      for (final kind in ['photo', 'video']) {
        final completer = results[kind]!;
        for (var second = 0; second < 180 && !completer.isCompleted; second++) {
          await tester.pump(const Duration(seconds: 1));
        }
        expect(completer.isCompleted, isTrue, reason: 'No $kind result.');
        final data = await completer.future;
        debugPrint('FORGE_CAMERA_RESULT $data');
        expect(data['count'], 1);
        expect(data['size'], greaterThan(0));
        expect(data['type'], startsWith(kind == 'photo' ? 'image/' : 'video/'));
      }
    },
    skip: !_runDiagnostic || !Platform.isAndroid,
    timeout: const Timeout(Duration(minutes: 8)),
  );
}

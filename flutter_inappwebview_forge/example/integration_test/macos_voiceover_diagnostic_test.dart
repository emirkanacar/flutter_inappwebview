import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_inappwebview_forge/flutter_inappwebview_forge.dart';
import 'package:integration_test/integration_test.dart';

const _runDiagnostic = bool.fromEnvironment('RUN_MACOS_VOICEOVER_DIAGNOSTIC');

const _page = '''
<!doctype html>
<html lang="en">
<head><title>VoiceOver page</title></head>
<body>
<h1>Forge VoiceOver heading</h1>
<p>Forge VoiceOver paragraph.</p>
<label for="name">Forge name field</label>
<input id="name">
<button id="go" onclick="window.__activated = true; this.textContent = 'Forge activated';">Forge button</button>
<script>window.__activated = false;</script>
</body>
</html>
''';

// Opt-in interactive check for #2952 with VoiceOver on macOS
// (`enableAccessibilityFocus: true`). The page stays open for up to 5
// minutes; check that the macOS accessibility tree exposes the page (an
// AXWebArea with the heading, the labelled field and the button) and that
// VoiceOver reads it. The run passes when the page button is activated
// (VO+Space on "Forge button").
void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'macOS #2952 VoiceOver reads and activates page content',
    (tester) async {
      binding.shouldPropagateDevicePointerEvents = true;
      final created = Completer<InAppWebViewController>();
      var loaded = false;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Column(
              children: [
                const TextField(
                  decoration: InputDecoration(labelText: 'Flutter before'),
                ),
                Expanded(
                  child: InAppWebView(
                    initialData: InAppWebViewInitialData(
                      data: _page,
                      baseUrl: WebUri('https://example.com/'),
                    ),
                    initialSettings: InAppWebViewSettings(
                      enableAccessibilityFocus: true,
                    ),
                    onWebViewCreated: created.complete,
                    onLoadStop: (_, __) => loaded = true,
                  ),
                ),
              ],
            ),
          ),
        ),
      );

      try {
        final controller = await created.future;
        for (var i = 0; i < 100 && !loaded; i++) {
          await tester.pump(const Duration(milliseconds: 100));
        }
        expect(loaded, isTrue, reason: 'page did not load');
        debugPrint('MACOS_VOICEOVER READY activate "Forge button"');
        var activated = false;
        for (var i = 0; i < 3000 && !activated; i++) {
          await tester.pump(const Duration(milliseconds: 100));
          if (i % 10 == 0) {
            activated =
                await controller.evaluateJavascript(
                  source: 'window.__activated === true',
                ) ==
                true;
          }
        }
        expect(activated, isTrue, reason: 'page button was not activated');
        debugPrint('MACOS_VOICEOVER PASS');
      } finally {
        binding.shouldPropagateDevicePointerEvents = false;
      }
    },
    skip: !_runDiagnostic || !Platform.isMacOS,
    timeout: const Timeout(Duration(minutes: 7)),
  );
}

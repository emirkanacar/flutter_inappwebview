import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_inappwebview_forge/flutter_inappwebview_forge.dart';
import 'package:integration_test/integration_test.dart';

const _runDiagnostic = bool.fromEnvironment(
  'RUN_MACOS_KEYBOARD_FOCUS_DIAGNOSTIC',
);

const _page = '''
<!doctype html>
<html>
<body>
<input id="a" placeholder="page a">
<input id="b" placeholder="page b">
<script>
  window.__focusLog = [];
  ['a', 'b'].forEach(function(id) {
    document.getElementById(id).addEventListener('focus', function() {
      window.__focusLog.push(id);
    });
  });
</script>
</body>
</html>
''';

// Opt-in interactive check for #2952 (enableAccessibilityFocus on macOS).
// Real key events are needed: start the run, then follow the printed
// `MACOS_FOCUS STEP` prompts in the app window. Each step waits up to 60 s.
// Use a real keyboard (or input that sends a Shift key-down): Shift+Tab
// posted to a background window carries no Shift key-down, so Flutter sees a
// plain Tab (`MACOS_FOCUS KEY tab shift=false`).
//   1. Click "before", press Tab: the page's first input gets focus.
//   2. Press Tab, Tab: focus leaves the page for "after".
//   3. Press Shift+Tab: the page's last input gets focus.
//   4. Click "before", then click inside the page: the WebView takes
//      Flutter focus and the page keeps keyboard focus.
//   5. Type "x" with the page focused: the page input receives it.
void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'macOS #2952 keyboard focus moves into and out of the page',
    (tester) async {
      // Let real clicks reach the app.
      binding.shouldPropagateDevicePointerEvents = true;
      // Log Tab presses so a failed step shows whether Shift arrived.
      bool logTab(KeyEvent event) {
        if (event is KeyDownEvent &&
            event.logicalKey == LogicalKeyboardKey.tab) {
          debugPrint(
            'MACOS_FOCUS KEY tab shift=${HardwareKeyboard.instance.isShiftPressed}',
          );
        }
        return false;
      }

      HardwareKeyboard.instance.addHandler(logTab);
      addTearDown(() => HardwareKeyboard.instance.removeHandler(logTab));
      final created = Completer<InAppWebViewController>();
      var loaded = false;
      final before = FocusNode(debugLabel: 'before');
      final after = FocusNode(debugLabel: 'after');

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Column(
              children: [
                TextField(
                  focusNode: before,
                  decoration: const InputDecoration(labelText: 'before'),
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
                TextField(
                  focusNode: after,
                  decoration: const InputDecoration(labelText: 'after'),
                ),
              ],
            ),
          ),
        ),
      );

      final controller = await created.future;
      for (var i = 0; i < 100 && !loaded; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(loaded, isTrue, reason: 'page did not load');

      Future<String> pageState() async {
        final value = await controller.evaluateJavascript(
          source:
              "JSON.stringify({log: window.__focusLog, "
              "active: document.activeElement && document.activeElement.id, "
              "a: document.getElementById('a').value})",
        );
        return value.toString();
      }

      Future<void> step(String prompt, Future<bool> Function() done) async {
        debugPrint('MACOS_FOCUS STEP $prompt');
        for (var i = 0; i < 600; i++) {
          await tester.pump(const Duration(milliseconds: 100));
          if (await done()) {
            debugPrint('MACOS_FOCUS OK $prompt ${await pageState()}');
            return;
          }
        }
        fail(
          'MACOS_FOCUS TIMEOUT $prompt ${await pageState()} '
          'before=${before.hasFocus} after=${after.hasFocus}',
        );
      }

      try {
        await step(
          '1 click before, press Tab',
          () async => (await pageState()).contains('"active":"a"'),
        );
        await step('2 press Tab, Tab', () async => after.hasFocus);
        await step(
          '3 press Shift+Tab',
          () async =>
              !after.hasFocus && (await pageState()).contains('"active":"b"'),
        );
        await step('4 click before, then click page input a', () async {
          final state = await pageState();
          return !before.hasFocus &&
              !after.hasFocus &&
              state.contains('"active":"a"') &&
              before.context != null;
        });
        await step(
          '5 type x',
          () async => (await pageState()).contains('"a":"x"'),
        );
        debugPrint('MACOS_FOCUS PASS');
      } finally {
        // Must be reset before the test body ends.
        binding.shouldPropagateDevicePointerEvents = false;
      }
    },
    skip: !_runDiagnostic || !Platform.isMacOS,
    timeout: const Timeout(Duration(minutes: 8)),
  );
}

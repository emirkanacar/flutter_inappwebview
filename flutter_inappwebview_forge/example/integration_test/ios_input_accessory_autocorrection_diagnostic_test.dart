import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_inappwebview_forge/flutter_inappwebview_forge.dart';
import 'package:integration_test/integration_test.dart';

const _runDiagnostic = bool.fromEnvironment(
  'RUN_IOS_INPUT_ACCESSORY_AUTOCORRECTION_DIAGNOSTIC',
);

// Set to false to measure the accessory bar with page autocorrection enabled.
const _accessoryWithAutocorrectionOff = bool.fromEnvironment(
  'IOS_INPUT_ACCESSORY_WITH_AUTOCORRECTION_OFF',
  defaultValue: true,
);

// Pause at key steps so the screen can be captured, then ask for a second tap.
const _observe = bool.fromEnvironment('IOS_INPUT_OBSERVE');

const _page = '''
<!doctype html>
<html>
<head>
  <meta name="viewport" content="width=device-width, initial-scale=1">
  <style>
    body { margin: 0; font: 20px sans-serif; }
    #a, #b, #c { display: block; box-sizing: border-box; width: 100%;
      margin: 0 0 8px; border: 2px solid #1565c0; font-size: 20px; }
    #a { height: 160px; }
    #b, #c { height: 80px; }
    #spacer { height: 1200px; }
  </style>
</head>
<body>
  <input id="a" type="text" spellcheck="true" placeholder="TAP HERE">
  <textarea id="b"></textarea>
  <div id="c" contenteditable="true">editable</div>
  <div id="spacer"></div>
</body>
</html>
''';

// Opt-in physical-device diagnostic for the iOS input accessory and
// `disableAutocorrection` settings (root 2.1.70). Run it with
// --dart-define=RUN_IOS_INPUT_ACCESSORY_AUTOCORRECTION_DIAGNOSTIC=true and tap
// the top text field once when the log asks. The accessory bar is measured
// through `visualViewport.height` while the keyboard stays open: disabling
// it must give the page more room, including after focus moves to a textarea
// and a contenteditable element.
void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'iOS input accessory and disableAutocorrection',
    (tester) async {
      final created = Completer<InAppWebViewController>();
      final loaded = Completer<void>();

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            resizeToAvoidBottomInset: false,
            body: SafeArea(
              child: InAppWebView(
                initialData: InAppWebViewInitialData(
                  data: _page,
                  baseUrl: WebUri('https://example.com/'),
                ),
                initialSettings: InAppWebViewSettings(
                  disableAutocorrection: true,
                  disableInputAccessoryView: false,
                ),
                onWebViewCreated: created.complete,
                onLoadStop: (_, __) {
                  if (!loaded.isCompleted) loaded.complete();
                },
              ),
            ),
          ),
        ),
      );

      final controller = await created.future;
      await loaded.future;
      await tester.pump(const Duration(milliseconds: 500));

      Future<Map<String, dynamic>> attributes() async {
        final result = await controller.evaluateJavascript(
          source: '''
            (() => {
              const out = {};
              for (const id of ['a', 'b', 'c', 'd']) {
                const e = document.getElementById(id);
                out[id] = e ? [e.getAttribute('autocorrect'),
                               e.getAttribute('spellcheck')] : null;
              }
              return out;
            })();
          ''',
        );
        return Map<String, dynamic>.from(result as Map);
      }

      // --- disableAutocorrection ---
      await controller.evaluateJavascript(
        source: '''
          const d = document.createElement('input');
          d.id = 'd';
          document.body.insertBefore(d, document.getElementById('spacer'));
        ''',
      );
      await tester.pump(const Duration(milliseconds: 300));
      final attrsOff = await attributes();
      debugPrint('IOS_INPUT autocorrect on=true: $attrsOff');
      for (final id in ['a', 'b', 'c', 'd']) {
        expect(attrsOff[id], ['off', 'false'], reason: '$id: $attrsOff');
      }

      await controller.setSettings(
        settings: InAppWebViewSettings(disableAutocorrection: false),
      );
      await tester.pump(const Duration(milliseconds: 300));
      final restored = await attributes();
      debugPrint('IOS_INPUT autocorrect on=false: $restored');
      expect(restored['a'], [null, 'true'], reason: '$restored');
      for (final id in ['b', 'c', 'd']) {
        expect(restored[id], [null, null], reason: '$id: $restored');
      }

      await controller.setSettings(
        settings: InAppWebViewSettings(disableAutocorrection: true),
      );
      await tester.pump(const Duration(milliseconds: 300));
      final again = await attributes();
      debugPrint('IOS_INPUT autocorrect on=true again: $again');
      for (final id in ['a', 'b', 'c', 'd']) {
        expect(again[id], ['off', 'false'], reason: '$id: $again');
      }

      // --- disableInputAccessoryView ---
      if (!_accessoryWithAutocorrectionOff) {
        await controller.setSettings(
          settings: InAppWebViewSettings(disableAutocorrection: false),
        );
        await tester.pump(const Duration(milliseconds: 300));
      }

      Future<Map<String, dynamic>> viewport() async {
        final result = await controller.evaluateJavascript(
          source: '''
            ({ "height": window.visualViewport.height,
               "active": document.activeElement && document.activeElement.id })
          ''',
        );
        return Map<String, dynamic>.from(result as Map);
      }

      double height(Map<String, dynamic> m) => (m['height'] as num).toDouble();

      final closed = height(await viewport());
      debugPrint('IOS_INPUT keyboard closed height=$closed');

      binding.shouldPropagateDevicePointerEvents = true;
      debugPrint('IOS_INPUT TAP THE TOP TEXT FIELD ON THE DEVICE');
      var open = await viewport();
      for (var i = 0; i < 240 && closed - height(open) < 100; i++) {
        await tester.pump(const Duration(milliseconds: 250));
        open = await viewport();
      }
      binding.shouldPropagateDevicePointerEvents = false;
      expect(
        closed - height(open),
        greaterThan(100),
        reason: 'keyboard did not open: $open',
      );
      await tester.pump(const Duration(seconds: 1));

      Future<Map<String, dynamic>> step(String label) async {
        await tester.pump(const Duration(milliseconds: 1200));
        final m = await viewport();
        debugPrint('IOS_INPUT $label: $m');
        if (_observe) {
          debugPrint(
            'IOS_INPUT SNAP ${label.replaceAll(RegExp(r'[^a-z]+'), '_')}',
          );
          await tester.pump(const Duration(seconds: 6));
        }
        expect(
          closed - height(m),
          greaterThan(100),
          reason: 'keyboard closed at $label: $m',
        );
        return m;
      }

      Future<void> focus(String id) => controller.evaluateJavascript(
        source: "document.getElementById('$id').focus()",
      );

      // A user tap and a programmatic focus change can present the keyboard
      // with different heights, so every state is compared after the same
      // kind of focus change.
      Future<Map<String, Map<String, dynamic>>> cycle(String state) async {
        final out = <String, Map<String, dynamic>>{};
        for (final id in ['b', 'c', 'a']) {
          await focus(id);
          out[id] = await step('$state, focus $id');
          expect(out[id]!['active'], id);
        }
        return out;
      }

      await step('accessory on, tapped input');
      final on = await cycle('accessory on');

      await controller.setSettings(
        settings: InAppWebViewSettings(disableInputAccessoryView: true),
      );
      await step('accessory off, same input');
      final off = await cycle('accessory off');

      await controller.setSettings(
        settings: InAppWebViewSettings(disableInputAccessoryView: false),
      );
      await step('accessory on again, same input');
      final back = await cycle('accessory on again');

      if (_observe) {
        await controller.evaluateJavascript(
          source: 'document.activeElement && document.activeElement.blur()',
        );
        await tester.pump(const Duration(seconds: 2));
        final closedAgain = height(await viewport());
        binding.shouldPropagateDevicePointerEvents = true;
        debugPrint('IOS_INPUT TAP THE TOP TEXT FIELD AGAIN');
        var retap = await viewport();
        for (var i = 0; i < 240 && closedAgain - height(retap) < 100; i++) {
          await tester.pump(const Duration(milliseconds: 250));
          retap = await viewport();
        }
        binding.shouldPropagateDevicePointerEvents = false;
        await step('accessory on again, manual retap');
      }

      for (final id in ['a', 'b', 'c']) {
        expect(
          height(off[id]!) - height(on[id]!),
          greaterThan(20),
          reason: 'accessory still shown for $id: on=${on[id]} off=${off[id]}',
        );
        // iOS 27 limitation: after a runtime toggle the keyboard keeps its
        // predictive bar even on `autocorrect="off"` fields, so the restored
        // height can be smaller than `on`. The bar itself must come back.
        expect(
          height(off[id]!) - height(back[id]!),
          greaterThan(20),
          reason:
              'accessory not restored for $id: off=${off[id]} '
              'back=${back[id]}',
        );
        if ((height(back[id]!) - height(on[id]!)).abs() > 2) {
          debugPrint(
            'IOS_INPUT predictive bar kept after toggle for $id: '
            'on=${on[id]} back=${back[id]}',
          );
        }
      }

      await controller.evaluateJavascript(
        source: 'document.activeElement && document.activeElement.blur()',
      );
      await tester.pump(const Duration(milliseconds: 800));
      debugPrint('IOS_INPUT PASS');
    },
    skip: !_runDiagnostic || !Platform.isIOS,
    timeout: const Timeout(Duration(minutes: 3)),
  );
}

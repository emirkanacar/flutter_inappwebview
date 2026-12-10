import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_inappwebview_forge_platform_interface/flutter_inappwebview_forge_platform_interface.dart';
import 'package:flutter_inappwebview_forge_windows/src/in_app_webview/headless_in_app_webview.dart';
import 'package:flutter_inappwebview_forge_windows/src/in_app_webview/in_app_webview.dart';

String _read(String path) =>
    File(path).readAsStringSync().replaceAll('\r\n', '\n');

/// Callbacks the Windows controller reads from `webviewParams`.
Set<String> _controllerCallbacks() {
  final source = _read('lib/src/in_app_webview/in_app_webview_controller.dart');
  return RegExp(
    r'webviewParams!?\.((?:on|should)[A-Za-z]+)',
  ).allMatches(source).map((m) => m.group(1)!).toSet();
}

void main() {
  // The 2026-12-10 runtime diagnostics found that both Windows creation
  // params classes dropped onProcessFailed and onAcceleratorKeyPressed when
  // converting the platform params, so the public callbacks never fired
  // although the native side sends both events (#2778).
  test('headless params forward onProcessFailed and onAcceleratorKeyPressed', () {
    final params =
        WindowsHeadlessInAppWebViewCreationParams.fromPlatformHeadlessInAppWebViewCreationParams(
          PlatformHeadlessInAppWebViewCreationParams(
            onProcessFailed: (controller, detail) {},
            onAcceleratorKeyPressed: (controller, detail) {},
          ),
        );
    expect(params.onProcessFailed, isNotNull);
    expect(params.onAcceleratorKeyPressed, isNotNull);
  });

  test('widget params forward onProcessFailed and onAcceleratorKeyPressed', () {
    final params =
        WindowsInAppWebViewWidgetCreationParams.fromPlatformInAppWebViewWidgetCreationParams(
          PlatformInAppWebViewWidgetCreationParams(
            onProcessFailed: (controller, detail) {},
            onAcceleratorKeyPressed: (controller, detail) {},
          ),
        );
    expect(params.onProcessFailed, isNotNull);
    expect(params.onAcceleratorKeyPressed, isNotNull);
  });

  test('every callback the controller dispatches is forwarded', () {
    final callbacks = _controllerCallbacks();
    expect(callbacks, contains('onProcessFailed'));
    for (final path in [
      'lib/src/in_app_webview/in_app_webview.dart',
      'lib/src/in_app_webview/headless_in_app_webview.dart',
    ]) {
      final source = _read(path);
      final missing = [
        for (final name in callbacks)
          if (!source.contains('super.$name,') ||
              !RegExp('$name:\\s*params\\.$name,').hasMatch(source))
            name,
      ];
      expect(missing, isEmpty, reason: '$path drops $missing');
    }
  });
}

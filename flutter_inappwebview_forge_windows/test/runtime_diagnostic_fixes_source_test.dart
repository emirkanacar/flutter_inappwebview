import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

// Source checks for the native fixes found by the opt-in Windows runtime
// diagnostics (flutter_inappwebview_forge/example/integration_test/
// windows_*_diagnostic_test.dart). The diagnostics are the behavioral
// evidence; these checks keep the fixes from being dropped silently.

File _sourceFile(String relativePath) {
  final candidates = [
    File(relativePath),
    File('flutter_inappwebview_forge_windows/$relativePath'),
  ];
  return candidates.firstWhere((file) => file.existsSync());
}

// Line endings depend on the checkout (core.autocrlf); compare as LF.
String _read(String relativePath) =>
    _sourceFile(relativePath).readAsStringSync().replaceAll('\r\n', '\n');

String _body(String source, String signature) {
  final start = source.indexOf(signature);
  expect(start, isNonNegative, reason: '$signature is missing');
  final end = source.indexOf('\n  }\n', start);
  expect(end, greaterThan(start), reason: '$signature has no end');
  return source.substring(start, end);
}

void main() {
  final webView = _read('windows/in_app_webview/in_app_webview.cpp');

  test('restore returns the host window to its state before hide (#2789)', () {
    // The visually hosted WebView's host window is created hidden. Showing it
    // unconditionally on restore left a visible top-level window behind.
    final body = _body(
      webView,
      'void InAppWebView::setVisibility(bool visible)',
    );
    expect(body, contains('hostVisibleBeforeHide_ ='));
    expect(body, contains('if (hostVisibleBeforeHide_)'));
    expect(body, contains('SW_HIDE'));
    expect(
      body.indexOf('SW_SHOWNOACTIVATE'),
      greaterThan(body.indexOf('if (hostVisibleBeforeHide_)')),
    );
  });

  test('pending script calls complete when the WebView closes', () {
    // A closed WebView2 controller never answers a pending Runtime.evaluate,
    // so the Dart Future of evaluateJavascript/callAsyncJavaScript hung.
    for (final signature in [
      'void InAppWebView::evaluateJavascript(',
      'void InAppWebView::callAsyncJavaScript(',
    ]) {
      final body = _body(webView, signature);
      expect(body, contains('pending->add('), reason: signature);
      expect(body, contains('pending->take(callId)'), reason: signature);
      expect(
        body,
        isNot(contains('[this, completionHandler]')),
        reason: '$signature: the WebView2 callback must not own the handler',
      );
    }
    expect(
      _body(webView, 'void InAppWebView::closeBeforeHostDestroyed()'),
      contains('completePendingScriptCalls()'),
    );
    expect(
      _body(webView, 'InAppWebView::~InAppWebView()'),
      contains('completePendingScriptCalls()'),
    );

    final pending = _read('windows/utils/pending_completions.h');
    expect(pending, contains('void completeAll()'));
    expect(pending, contains('closed_ = true;'));
    expect(
      _read('windows/CMakeLists.txt'),
      contains('"utils/pending_completions.h"'),
    );
  });

  test('permission decisions are not saved in the profile (#2875)', () {
    // With SavesInProfile left at its default (TRUE), onPermissionRequest was
    // called once per origin and permission, then never again.
    expect(webView, contains('put_SavesInProfile(FALSE)'));
    expect(
      webView.indexOf('put_SavesInProfile(FALSE)'),
      lessThan(webView.indexOf('channelDelegate->onPermissionRequest(')),
    );
  });

  test('capture objects are released on the platform thread (#2884)', () {
    // The texture unregistration callback destroys the bridge on the raster
    // thread. Releasing the Windows.Graphics.Capture objects there made a
    // cross-apartment call into the platform thread, which was waiting for
    // the engine to shut down: the process never exited after quit.
    final view = _read('windows/custom_platform_view/custom_platform_view.cc');
    final destructor = _body(view, 'CustomPlatformView::~CustomPlatformView()');
    expect(destructor, contains('texture_bridge_->ReleaseCapture()'));
    expect(
      destructor.indexOf('texture_bridge_->ReleaseCapture()'),
      lessThan(destructor.indexOf('UnregisterTexture(')),
    );

    final bridge = _read('windows/custom_platform_view/texture_bridge.cc');
    final release = _body(bridge, 'void TextureBridge::ReleaseCapture()');
    expect(release, contains('capture_item_ = nullptr;'));
    expect(release, contains('frame_pool_ = nullptr;'));
    expect(release, contains('capture_session_ = nullptr;'));
  });

  test('HeadlessInAppWebView answers setSize and getSize (#2778)', () {
    final delegate = _read(
      'windows/headless_in_app_webview/headless_webview_channel_delegate.cpp',
    );
    expect(delegate, contains('string_equals(methodName, "setSize")'));
    expect(delegate, contains('string_equals(methodName, "getSize")'));

    final headless = _read(
      'windows/headless_in_app_webview/headless_in_app_webview.cpp',
    );
    final setSize = _body(headless, 'void HeadlessInAppWebView::setSize(');
    expect(setSize, contains('!webView->webViewController'));
  });
}

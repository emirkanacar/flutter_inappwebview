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

  test('the inline host is a child window of the Flutter view (#2642)', () {
    // As an owned top-level window, WebView2 focus deactivated the app
    // window and every click re-activated it: the page saw blur on each
    // click and blur-dismissed menus lost their item clicks.
    final manager = _read('windows/in_app_webview/in_app_webview_manager.cpp');
    final create = _body(
      manager,
      'void InAppWebViewManager::createInAppWebView(',
    );
    expect(create, contains('WS_CHILD | WS_CLIPSIBLINGS'));

    final setPosition = webView.substring(
      webView.indexOf('void InAppWebView::setPosition('),
      webView.indexOf('void InAppWebView::setVisibility('),
    );
    expect(setPosition, contains('& WS_CHILD) != 0'));
    expect(
      setPosition,
      contains('SetWindowPos(webViewHWnd, nullptr, scaled_x, scaled_y'),
    );
  });

  test('a page click does not pull Win32 focus back to Flutter (#2642)', () {
    final view = _read('lib/src/in_app_webview/custom_platform_view.dart');
    final gate = view.substring(
      view.indexOf('bool _shouldTakeFlutterFocus()'),
      view.indexOf('Widget build(BuildContext context)'),
    );
    expect(gate, contains('manager.primaryFocus != manager.rootScope'));

    final down = view.substring(
      view.indexOf('onPointerDown: (ev) {'),
      view.indexOf('onPointerUp: (ev) {'),
    );
    expect(down, isNot(contains('if (!_focusNode.hasFocus)')));
    expect(down, contains('if (_shouldTakeFlutterFocus())'));
    // A click with no hover before it must not land at the last position.
    expect(
      down.indexOf('_controller._setCursorPos(ev.localPosition)'),
      lessThan(
        down.indexOf(
          'InAppWebViewPointerEventKind.down,\n                    button',
        ),
      ),
    );
  });

  test('malformed channel arguments do not terminate the process', () {
    // Plugins build with _HAS_EXCEPTIONS=0: std::get and map::at fail fast.
    final helpers = _read('windows/utils/flutter.h');
    expect(helpers, contains('struct ChannelArgumentError'));
    expect(
      helpers,
      contains('return fl_value_as<T>(fl_map_at(map, key), key);'),
    );
    expect(helpers, isNot(contains('return std::get<T>(map.at(')));
    expect(helpers, contains('fl_arguments_map('));

    final guard = _read('windows/types/channel_delegate.cpp');
    expect(guard, contains('catch (const ChannelArgumentError& e)'));

    for (final path in [
      'windows/cookie_manager.cpp',
      'windows/in_app_webview/webview_channel_delegate.cpp',
      'windows/webview_environment/webview_environment_channel_delegate.cpp',
      'windows/web_message/web_message_channel.cpp',
      'windows/web_message/web_message_listener_channel_delegate.cpp',
    ]) {
      final source = _read(path);
      expect(
        source,
        isNot(
          contains('std::get<flutter::EncodableMap>(*method_call.arguments())'),
        ),
        reason: path,
      );
      expect(
        source,
        contains('fl_arguments_map(method_call.arguments())'),
        reason: path,
      );
    }

    // CookieManager reads its arguments in an async environment callback,
    // outside ChannelDelegate's guard.
    final cookies = _read('windows/cookie_manager.cpp');
    expect(cookies, contains('catch (const ChannelArgumentError& e)'));
  });

  test('disableContextMenu stops the event and the menu', () {
    final webView = _read('windows/in_app_webview/in_app_webview.cpp');
    final handler = webView.substring(
      webView.indexOf('void InAppWebView::onContextMenuRequested('),
    );
    final disabled = handler.indexOf('settings->disableContextMenu');
    expect(disabled, isNonNegative);
    expect(disabled, lessThan(handler.indexOf('if (!contextMenu)')));
  });

  test('link activations and external schemes reach the URL guard', () {
    final webView = _read('windows/in_app_webview/in_app_webview.cpp');
    expect(
      webView,
      contains('navigationType = lastNavigationAction_->navigationType;'),
    );
    final launching = webView.substring(
      webView.indexOf('add_LaunchingExternalUriScheme('),
      webView.indexOf('add_LaunchingExternalUriScheme_HResult);'),
    );
    expect(
      launching,
      contains('settings && settings->useShouldOverrideUrlLoading'),
    );
    expect(launching, contains('channelDelegate->shouldOverrideUrlLoading('));
    expect(launching, contains('put_Cancel(TRUE)'));
  });

  test('Tab tracking survives HardwareKeyboard.clearState', () {
    final view = _read('lib/src/in_app_webview/custom_platform_view.dart');
    final install = view.substring(
      view.indexOf('static void install()'),
      view.indexOf('static bool? recentTraversal()'),
    );
    expect(install, contains('..removeHandler(_handle)'));
    expect(install, contains('..addHandler(_handle)'));
    expect(install, isNot(contains('_installed')));
  });

  test('a stale channel handler does not reach a destroyed delegate', () {
    final source = _read('windows/types/channel_delegate.cpp');
    expect(source, contains('[this, alive = alive_]'));
    expect(source, contains('if (!*alive) {'));
    expect(source, contains('*alive_ = false;'));
  });

  test(
    'a reattached KeepAlive view keeps its channel and returns to the pool',
    () {
      final manager = _read(
        'windows/in_app_webview/in_app_webview_manager.cpp',
      );
      final reattach = manager.substring(
        manager.indexOf(
          'if (keepAliveId.has_value() && map_contains(keepAliveWebViews',
        ),
        manager.indexOf('auto webViewEnvironment = '),
      );
      expect(reattach, isNot(contains('initChannel(textureId')));
      expect(reattach, contains('attachedKeepAliveIds.insert_or_assign'));

      final dispose = manager.substring(
        manager.indexOf('string_equals(methodName, "dispose")'),
        manager.indexOf('string_equals(methodName, "disposeKeepAlive")'),
      );
      expect(dispose, contains('attachedKeepAliveIds.find'));
      expect(dispose, contains('markDetachedRetained()'));
      expect(dispose, contains('keepAliveWebViews.insert_or_assign'));
    },
  );

  test('getZoomScale reads the controller zoom factor', () {
    final webView = _read('windows/in_app_webview/in_app_webview.cpp');
    final body = _body(webView, 'double InAppWebView::getZoomScale() const');
    expect(body, contains('webViewController->get_ZoomFactor(&current)'));
  });

  test('the channel guard logs its error with isError set', () {
    // debugLog is a one-argument macro; a second argument was dropped (C4002).
    final source = _read('windows/types/channel_delegate.cpp');
    expect(
      source,
      contains('(debugLog)(errorMessage, true, __FILE__, __LINE__);'),
    );
    expect(source, isNot(contains('debugLog(errorMessage, true);')));
  });

  test('the NuGet restore command has no DEPENDS in its TARGET form', () {
    // CMP0175: DEPENDS is not valid with add_custom_command(TARGET ...).
    final cmake = _read('windows/CMakeLists.txt');
    final restore = cmake.substring(
      cmake.indexOf('TARGET \${PROJECT_NAME}_DEPS PRE_BUILD'),
      cmake.indexOf('# Any new source files'),
    );
    expect(restore, isNot(contains('DEPENDS')));
  });
}

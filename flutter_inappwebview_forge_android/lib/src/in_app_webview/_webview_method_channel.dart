import 'package:flutter/services.dart';
import 'package:flutter_inappwebview_forge_platform_interface/flutter_inappwebview_forge_platform_interface.dart';

/// The method channel of one Android WebView.
///
/// The native side removes the channel's handler when the platform view or
/// the Flutter engine is torn down (`ChannelDelegateImpl.dispose`). A Dart
/// controller can still be reachable at that point: a timer, a `PopScope`
/// callback or an awaited future then calls it, and Flutter throws
/// `MissingPluginException` because nothing answers (#2590).
///
/// Every method this channel sends is handled by `WebViewChannelDelegate`,
/// and a live native WebView that is being disposed already answers `null`.
/// So a missing answer means the native WebView is gone, and the call
/// resolves to `null` like a call on a disposed controller. Native errors
/// (`PlatformException`) still reach the caller.
class WebViewMethodChannel extends MethodChannel {
  const WebViewMethodChannel(super.name);

  @override
  Future<T?> invokeMethod<T>(String method, [dynamic arguments]) async {
    try {
      return await super.invokeMethod<T>(method, arguments);
    } on MissingPluginException {
      _logDetached(method);
      return null;
    }
  }

  @override
  Future<List<T>?> invokeListMethod<T>(
    String method, [
    dynamic arguments,
  ]) async {
    try {
      return await super.invokeListMethod<T>(method, arguments);
    } on MissingPluginException {
      _logDetached(method);
      return null;
    }
  }

  @override
  Future<Map<K, V>?> invokeMapMethod<K, V>(
    String method, [
    dynamic arguments,
  ]) async {
    try {
      return await super.invokeMapMethod<K, V>(method, arguments);
    } on MissingPluginException {
      _logDetached(method);
      return null;
    }
  }

  void _logDetached(String method) {
    debugLog(
      className: 'AndroidInAppWebViewController',
      name: name,
      debugLoggingSettings: PlatformInAppWebViewController.debugLoggingSettings,
      method: method,
      args: 'no native WebView; returning null',
    );
  }
}

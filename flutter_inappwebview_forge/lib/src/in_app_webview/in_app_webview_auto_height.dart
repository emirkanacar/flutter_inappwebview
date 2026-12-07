import 'dart:collection';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_inappwebview_forge_platform_interface/flutter_inappwebview_forge_platform_interface.dart';

import 'in_app_webview_controller.dart';

/// Builds the [InAppWebView] that [InAppWebViewAutoHeight] sizes.
///
/// Pass [InAppWebViewAutoHeightController.userScripts] to
/// `initialUserScripts` and call
/// [InAppWebViewAutoHeightController.onWebViewCreated] from
/// `onWebViewCreated`.
typedef InAppWebViewAutoHeightBuilder =
    Widget Function(
      BuildContext context,
      InAppWebViewAutoHeightController autoHeight,
    );

/// Sizes an `InAppWebView` to the height of its page content, so HTML can be
/// placed inside a `ListView`, `Column`, or other scrollable without an inner
/// scrollbar.
///
/// The page measures its own content with a `ResizeObserver` and reports the
/// height through the JavaScript bridge; the WebView grows and shrinks as
/// images load, fonts swap, or content expands. No native code is involved,
/// so it works wherever user scripts and JavaScript handlers work.
///
/// ```dart
/// InAppWebViewAutoHeight(
///   builder: (context, autoHeight) => InAppWebView(
///     initialData: InAppWebViewInitialData(data: html),
///     initialUserScripts: autoHeight.userScripts,
///     onWebViewCreated: autoHeight.onWebViewCreated,
///   ),
/// )
/// ```
///
/// Content that is sized from the viewport (`height: 100%` on `html` and
/// `body`, `100vh`, or fixed-position layouts) follows the WebView height and
/// does not shrink it. The height is clamped to [maxHeight]: very tall
/// platform views are expensive to composite, so long documents are better
/// shown in a full-screen WebView.
class InAppWebViewAutoHeight extends StatefulWidget {
  /// Creates a WebView that sizes itself to its content.
  const InAppWebViewAutoHeight({
    super.key,
    required this.builder,
    this.minHeight = 1,
    this.maxHeight = 10000,
    this.onHeightChanged,
  }) : assert(minHeight > 0),
       assert(maxHeight >= minHeight);

  /// Builds the WebView. It is not rebuilt when the height changes.
  final InAppWebViewAutoHeightBuilder builder;

  /// Height used before the page reports its size, and the lower bound.
  ///
  /// Must be greater than zero: some platforms do not lay out a WebView with
  /// no height.
  final double minHeight;

  /// Upper bound for the reported height, in logical pixels.
  final double maxHeight;

  /// Called with the new height, in logical pixels, after it changes.
  final ValueChanged<double>? onHeightChanged;

  @override
  State<InAppWebViewAutoHeight> createState() => _InAppWebViewAutoHeightState();
}

class _InAppWebViewAutoHeightState extends State<InAppWebViewAutoHeight> {
  late final InAppWebViewAutoHeightController _autoHeight =
      InAppWebViewAutoHeightController._(this);
  late final ValueNotifier<double> _height = ValueNotifier(widget.minHeight);
  double? _layoutWidth;

  void _onReport(double cssHeight, double viewportWidth) {
    if (!mounted) return;
    var height = cssHeight;
    final layoutWidth = _layoutWidth;
    if (layoutWidth != null &&
        layoutWidth.isFinite &&
        layoutWidth > 0 &&
        viewportWidth > 0) {
      // Pages without a device-width viewport lay out wider than the view
      // (980 CSS px on WebKit) and are scaled down to fit.
      final scale = layoutWidth / viewportWidth;
      if (scale > 0.1 && scale < 10) height *= scale;
    }
    height = height.clamp(widget.minHeight, widget.maxHeight).toDouble();
    if ((height - _height.value).abs() < 0.5) return;
    _height.value = height;
    widget.onHeightChanged?.call(height);
  }

  @override
  void didUpdateWidget(InAppWebViewAutoHeight oldWidget) {
    super.didUpdateWidget(oldWidget);
    final clamped = _height.value
        .clamp(widget.minHeight, widget.maxHeight)
        .toDouble();
    if (clamped != _height.value) _height.value = clamped;
  }

  @override
  void dispose() {
    _autoHeight._detach();
    _height.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final child = widget.builder(context, _autoHeight);
    return LayoutBuilder(
      builder: (context, constraints) {
        _layoutWidth = constraints.maxWidth;
        return ValueListenableBuilder<double>(
          valueListenable: _height,
          builder: (context, height, child) =>
              SizedBox(height: height, child: child),
          child: child,
        );
      },
    );
  }
}

/// Connects one `InAppWebView` to its [InAppWebViewAutoHeight].
class InAppWebViewAutoHeightController {
  InAppWebViewAutoHeightController._(this._state);

  /// The JavaScript handler name used to report the content height.
  static const String handlerName =
      '__flutter_inappwebview_forge_auto_height__';

  static const String _defaultBridgeName = 'flutter_inappwebview';

  _InAppWebViewAutoHeightState? _state;
  InAppWebViewController? _controller;

  /// The user script that measures the page. Add it to `initialUserScripts`,
  /// together with any scripts of your own.
  UnmodifiableListView<UserScript> get userScripts =>
      UnmodifiableListView([measureUserScript]);

  /// The measuring script, injected at document end in the main frame.
  static final UserScript measureUserScript = UserScript(
    groupName: handlerName,
    source: measureScriptSource,
    injectionTime: UserScriptInjectionTime.AT_DOCUMENT_END,
    forMainFrameOnly: true,
  );

  /// The current height in logical pixels.
  double get height => _state?._height.value ?? 0;

  /// Registers the height handler. Call it from `onWebViewCreated`.
  void onWebViewCreated(InAppWebViewController controller) {
    _controller = controller;
    if (controller.hasJavaScriptHandler(handlerName: handlerName)) {
      controller.removeJavaScriptHandler(handlerName: handlerName);
    }
    controller.addJavaScriptHandler(
      handlerName: handlerName,
      callback: (arguments) {
        handleReport(arguments);
        return null;
      },
    );
    _installBridgeName(controller);
  }

  /// Applies a height report sent by the measuring script.
  ///
  /// Malformed reports are ignored.
  @visibleForTesting
  void handleReport(List<dynamic> arguments) {
    if (arguments.isEmpty || arguments.first is! Map) return;
    final report = arguments.first as Map;
    final height = report['height'];
    final viewportWidth = report['viewportWidth'];
    if (height is! num || !height.isFinite || height <= 0) return;
    _state?._onReport(
      height.toDouble(),
      viewportWidth is num && viewportWidth.isFinite
          ? viewportWidth.toDouble()
          : 0,
    );
  }

  /// The measuring script looks for the default bridge object. When the app
  /// renamed it with `setJavaScriptBridgeName`, tell the page the new name.
  Future<void> _installBridgeName(InAppWebViewController controller) async {
    String bridgeName;
    try {
      bridgeName = await controller.platform.getJavaScriptBridgeName();
    } catch (_) {
      return;
    }
    if (bridgeName == _defaultBridgeName ||
        !identical(_controller, controller)) {
      return;
    }
    final source = bridgeNameScriptSource(bridgeName);
    try {
      await controller.addUserScript(
        userScript: UserScript(
          groupName: handlerName,
          source: source,
          injectionTime: UserScriptInjectionTime.AT_DOCUMENT_START,
          forMainFrameOnly: true,
        ),
      );
      await controller.evaluateJavascript(
        source:
            '$source if (window.__forgeAutoHeight) '
            'window.__forgeAutoHeight.report(true);',
      );
    } catch (_) {
      // The WebView may already be gone; the next page load retries.
    }
  }

  void _detach() {
    final controller = _controller;
    _controller = null;
    _state = null;
    if (controller == null) return;
    try {
      controller.removeJavaScriptHandler(handlerName: handlerName);
    } catch (_) {
      // Disposed with the WebView.
    }
  }

  /// Sets the bridge object name the measuring script reports through.
  @visibleForTesting
  static String bridgeNameScriptSource(String bridgeName) =>
      'window.__forgeAutoHeightBridgeName = ${jsonEncode(bridgeName)};';

  /// Measures the content height and reports it on every change.
  ///
  /// The height is the larger of the `html` box, the `body` box including
  /// its bottom margin, and the `body` scroll height. Unlike
  /// `documentElement.scrollHeight` none of these is at least the viewport
  /// height, so the WebView can shrink again.
  @visibleForTesting
  static const String measureScriptSource =
      '''
(function () {
  if (window.__forgeAutoHeight) {
    window.__forgeAutoHeight.report(true);
    return;
  }
  var handler = '$handlerName';
  var last = -1;
  var scheduled = false;
  function bridge() {
    var name = window.__forgeAutoHeightBridgeName || '$_defaultBridgeName';
    var b = window[name];
    return b && typeof b.callHandler === 'function' ? b : null;
  }
  function measure() {
    var html = document.documentElement;
    if (!html) return 0;
    var height = html.getBoundingClientRect().height;
    var body = document.body;
    if (body) {
      var margin = parseFloat(window.getComputedStyle(body).marginBottom) || 0;
      var bottom = body.getBoundingClientRect().bottom + margin + (window.scrollY || 0);
      height = Math.max(height, bottom, body.scrollHeight);
    }
    return Math.ceil(height);
  }
  function report(force) {
    scheduled = false;
    var b = bridge();
    var height = measure();
    if (!b || !(height > 0)) return;
    if (!force && Math.abs(height - last) < 1) return;
    last = height;
    b.callHandler(handler, { height: height, viewportWidth: window.innerWidth });
  }
  function schedule() {
    if (scheduled) return;
    scheduled = true;
    window.setTimeout(function () { report(false); }, 16);
  }
  window.__forgeAutoHeight = { report: report };
  if (window.ResizeObserver) {
    var observer = new window.ResizeObserver(schedule);
    observer.observe(document.documentElement);
    if (document.body) observer.observe(document.body);
  } else if (window.MutationObserver) {
    new window.MutationObserver(schedule).observe(document.documentElement, {
      attributes: true, characterData: true, childList: true, subtree: true
    });
  }
  window.addEventListener('load', schedule);
  window.addEventListener('resize', schedule);
  window.addEventListener('flutterInAppWebViewPlatformReady', function () {
    report(true);
  });
  schedule();
})();
''';
}

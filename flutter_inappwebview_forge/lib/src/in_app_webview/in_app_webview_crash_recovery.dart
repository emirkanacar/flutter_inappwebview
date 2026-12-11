import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_inappwebview_forge_platform_interface/flutter_inappwebview_forge_platform_interface.dart';

import 'in_app_webview_controller.dart';

/// Builds the `InAppWebView` that [InAppWebViewCrashRecovery] watches.
///
/// Load [WebViewCrashRecoveryController.restoreUrl] when it is not null, and
/// forward the controller's callbacks (`onWebViewCreated`, `onLoadStop`,
/// `onUpdateVisitedHistory`, `onScrollChanged`, `onRenderProcessGone`, and
/// `onWebContentProcessDidTerminate`) to the WebView.
typedef InAppWebViewCrashRecoveryBuilder =
    Widget Function(
      BuildContext context,
      WebViewCrashRecoveryController recovery,
    );

/// Builds what is shown after [InAppWebViewCrashRecovery] stops recovering.
///
/// Call `retry` to create the WebView again.
typedef InAppWebViewCrashFallbackBuilder =
    Widget Function(BuildContext context, VoidCallback retry);

/// How the WebView process failure was reported.
enum WebViewCrashKind {
  /// `onRenderProcessGone`: Android renderer exit, Windows browser process
  /// exit, or Linux web process termination. The WebView cannot be used
  /// again and is created anew.
  rendererGone,

  /// `onWebContentProcessDidTerminate`: iOS and macOS web content process
  /// termination, or Windows render process exit. The WebView is reloaded.
  contentProcessTerminated,
}

/// What [InAppWebViewCrashRecovery] did after a failure.
enum WebViewCrashAction {
  /// The existing WebView was reloaded.
  reloaded,

  /// A new WebView was created with the last URL.
  recreated,

  /// Too many failures happened within the recovery window; the fallback is
  /// shown instead of a WebView.
  gaveUp,
}

/// A WebView process failure seen by [InAppWebViewCrashRecovery].
@immutable
class WebViewCrashEvent {
  /// Creates a crash event.
  const WebViewCrashEvent({
    required this.kind,
    required this.action,
    required this.attempt,
    this.didCrash,
    this.url,
  });

  /// Which callback reported the failure.
  final WebViewCrashKind kind;

  /// What was done about it.
  final WebViewCrashAction action;

  /// Number of failures within the current recovery window, starting at 1.
  final int attempt;

  /// For [WebViewCrashKind.rendererGone]: `true` when the process crashed,
  /// `false` when the system killed it (for example to reclaim memory).
  /// `null` for [WebViewCrashKind.contentProcessTerminated].
  final bool? didCrash;

  /// The last committed URL, if one was seen.
  final WebUri? url;

  @override
  String toString() =>
      'WebViewCrashEvent(kind: ${kind.name}, action: ${action.name}, '
      'attempt: $attempt, didCrash: $didCrash, url: $url)';
}

/// Recovers an `InAppWebView` when its page or render process dies.
///
/// After `onRenderProcessGone` the WebView is created again with the last
/// URL; after `onWebContentProcessDidTerminate` it is reloaded. When
/// [restoreScrollPosition] is true, the scroll position from before the
/// failure is restored once the same URL finishes loading. No native code is
/// involved; the helper only uses callbacks the plugin already reports.
///
/// ```dart
/// InAppWebViewCrashRecovery(
///   builder: (context, recovery) => InAppWebView(
///     initialUrlRequest: URLRequest(
///       url: recovery.restoreUrl ?? WebUri('https://example.com'),
///     ),
///     onWebViewCreated: recovery.onWebViewCreated,
///     onLoadStop: recovery.onLoadStop,
///     onUpdateVisitedHistory: recovery.onUpdateVisitedHistory,
///     onScrollChanged: recovery.onScrollChanged,
///     onRenderProcessGone: recovery.onRenderProcessGone,
///     onWebContentProcessDidTerminate:
///         recovery.onWebContentProcessDidTerminate,
///   ),
/// )
/// ```
///
/// If more than [maxRecoveries] failures happen within [recoveryWindow], the
/// helper stops and shows [fallbackBuilder]; its `retry` callback starts
/// again. Only the URL and scroll position are restored: POST bodies, form
/// input, and in-page state are lost. Do not combine it with
/// `InAppWebViewKeepAlive`, which would reattach the dead WebView.
class InAppWebViewCrashRecovery extends StatefulWidget {
  /// Creates a WebView that recovers from process failures.
  const InAppWebViewCrashRecovery({
    super.key,
    required this.builder,
    this.fallbackBuilder,
    this.maxRecoveries = 3,
    this.recoveryWindow = const Duration(minutes: 1),
    this.restoreScrollPosition = true,
    this.onCrash,
  }) : assert(maxRecoveries >= 0);

  /// Builds the WebView. It is called again with a new
  /// [WebViewCrashRecoveryController.generation] when the WebView is
  /// recreated.
  final InAppWebViewCrashRecoveryBuilder builder;

  /// Builds what is shown after recovery gives up. Defaults to an empty box.
  final InAppWebViewCrashFallbackBuilder? fallbackBuilder;

  /// Most failures recovered within [recoveryWindow]. One more failure in
  /// the window gives up.
  final int maxRecoveries;

  /// Period over which failures are counted.
  final Duration recoveryWindow;

  /// Whether to scroll back to the position from before the failure.
  ///
  /// The position comes from `onScrollChanged`, which Windows does not
  /// report, so on Windows only the URL is restored.
  final bool restoreScrollPosition;

  /// Called after each failure with what was done about it.
  final ValueChanged<WebViewCrashEvent>? onCrash;

  @override
  State<InAppWebViewCrashRecovery> createState() =>
      _InAppWebViewCrashRecoveryState();
}

class _PendingScroll {
  const _PendingScroll(this.url, this.x, this.y);

  final String url;
  final int x;
  final int y;
}

class _InAppWebViewCrashRecoveryState extends State<InAppWebViewCrashRecovery> {
  late final WebViewCrashRecoveryController _recovery =
      WebViewCrashRecoveryController._(this);

  int _generation = 0;
  bool _gaveUp = false;
  WebUri? _lastUrl;
  int _scrollX = 0;
  int _scrollY = 0;
  _PendingScroll? _pendingScroll;
  InAppWebViewController? _controller;
  // Controllers whose failure was already handled; later callbacks from a
  // dead WebView are ignored.
  final Set<PlatformInAppWebViewController> _failed = {};
  final List<DateTime> _failures = [];

  bool _isCurrent(InAppWebViewController controller) {
    final current = _controller;
    return current != null && identical(current.platform, controller.platform);
  }

  void _onWebViewCreated(InAppWebViewController controller) {
    _controller = controller;
  }

  void _onUrl(InAppWebViewController controller, WebUri? url) {
    if (!_isCurrent(controller) || url == null) return;
    if (_failed.contains(controller.platform)) return;
    final changed = _lastUrl?.toString() != url.toString();
    _lastUrl = url;
    if (changed) {
      _scrollX = 0;
      _scrollY = 0;
    }
  }

  void _onLoadStop(InAppWebViewController controller, WebUri? url) {
    if (!_isCurrent(controller)) return;
    if (_failed.contains(controller.platform)) return;
    final pending = _pendingScroll;
    _pendingScroll = null;
    _onUrl(controller, url);
    if (pending == null || url == null) return;
    if (pending.url != url.toString()) return;
    if (pending.x == 0 && pending.y == 0) return;
    _scrollX = pending.x;
    _scrollY = pending.y;
    controller.scrollTo(x: pending.x, y: pending.y).catchError((Object _) {});
  }

  void _onScrollChanged(InAppWebViewController controller, int x, int y) {
    if (!_isCurrent(controller)) return;
    if (_failed.contains(controller.platform)) return;
    // Ignore scroll events from the page that is still loading after a
    // failure, which report the top of a blank document.
    if (_pendingScroll != null) return;
    _scrollX = x;
    _scrollY = y;
  }

  void _onFailure(
    InAppWebViewController controller,
    WebViewCrashKind kind, {
    bool? didCrash,
  }) {
    if (!mounted || _gaveUp) return;
    // A callback from an older WebView, or a second report for the same
    // failure (Windows reports some failures twice).
    if (!_isCurrent(controller)) return;
    if (!_failed.add(controller.platform)) return;

    final now = DateTime.now();
    _failures.removeWhere((t) => now.difference(t) > widget.recoveryWindow);
    _failures.add(now);
    final attempt = _failures.length;
    final url = _lastUrl;

    final pendingUrl = url?.toString();
    if (widget.restoreScrollPosition && pendingUrl != null) {
      _pendingScroll = _PendingScroll(pendingUrl, _scrollX, _scrollY);
    } else {
      _pendingScroll = null;
    }

    if (attempt > widget.maxRecoveries) {
      _report(kind, WebViewCrashAction.gaveUp, attempt, didCrash, url);
      setState(() {
        _gaveUp = true;
        _controller = null;
        _pendingScroll = null;
      });
      return;
    }

    if (kind == WebViewCrashKind.contentProcessTerminated) {
      _report(kind, WebViewCrashAction.reloaded, attempt, didCrash, url);
      // The process can be replaced in place; the same controller stays in
      // use, so it is accepted again.
      _failed.remove(controller.platform);
      controller.reload().catchError((Object _) {
        if (!mounted || !_isCurrent(controller) || _gaveUp) return;
        _failed.add(controller.platform);
        _recreate();
      });
      return;
    }

    _report(kind, WebViewCrashAction.recreated, attempt, didCrash, url);
    _recreate();
  }

  void _recreate() {
    if (!mounted) return;
    setState(() {
      _controller = null;
      _generation++;
    });
  }

  void _report(
    WebViewCrashKind kind,
    WebViewCrashAction action,
    int attempt,
    bool? didCrash,
    WebUri? url,
  ) {
    final onCrash = widget.onCrash;
    if (onCrash == null) return;
    try {
      onCrash(
        WebViewCrashEvent(
          kind: kind,
          action: action,
          attempt: attempt,
          didCrash: didCrash,
          url: url,
        ),
      );
    } catch (error, stack) {
      FlutterError.reportError(
        FlutterErrorDetails(
          exception: error,
          stack: stack,
          library: 'flutter_inappwebview_forge',
          context: ErrorDescription('while calling onCrash'),
        ),
      );
    }
  }

  void _retry() {
    if (!mounted) return;
    setState(() {
      _failures.clear();
      _failed.clear();
      _gaveUp = false;
      _controller = null;
      _generation++;
    });
  }

  @override
  void dispose() {
    _controller = null;
    _failed.clear();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_gaveUp) {
      final fallback = widget.fallbackBuilder;
      return fallback != null
          ? fallback(context, _retry)
          : const SizedBox.expand();
    }
    return KeyedSubtree(
      key: ValueKey<int>(_generation),
      child: widget.builder(context, _recovery),
    );
  }
}

/// Callbacks and state that [InAppWebViewCrashRecovery] passes to its
/// builder.
class WebViewCrashRecoveryController {
  WebViewCrashRecoveryController._(this._state);

  final _InAppWebViewCrashRecoveryState _state;

  /// The URL to load in a recreated WebView, or `null` before the first
  /// failure. Use it in place of the initial URL when it is not null.
  WebUri? get restoreUrl => _state._generation == 0 ? null : _state._lastUrl;

  /// Increases each time the WebView is created again.
  int get generation => _state._generation;

  /// The last committed URL.
  WebUri? get lastUrl => _state._lastUrl;

  /// Pass to `InAppWebView.onWebViewCreated`.
  void onWebViewCreated(InAppWebViewController controller) =>
      _state._onWebViewCreated(controller);

  /// Pass to `InAppWebView.onLoadStop`.
  void onLoadStop(InAppWebViewController controller, WebUri? url) =>
      _state._onLoadStop(controller, url);

  /// Pass to `InAppWebView.onUpdateVisitedHistory`.
  void onUpdateVisitedHistory(
    InAppWebViewController controller,
    WebUri? url,
    bool? isReload,
  ) => _state._onUrl(controller, url);

  /// Pass to `InAppWebView.onScrollChanged`.
  void onScrollChanged(InAppWebViewController controller, int x, int y) =>
      _state._onScrollChanged(controller, x, y);

  /// Pass to `InAppWebView.onRenderProcessGone`.
  ///
  /// On Android, passing this callback also keeps the app alive when the
  /// renderer exits; without one, Android ends the app process.
  void onRenderProcessGone(
    InAppWebViewController controller,
    RenderProcessGoneDetail detail,
  ) => _state._onFailure(
    controller,
    WebViewCrashKind.rendererGone,
    didCrash: detail.didCrash,
  );

  /// Pass to `InAppWebView.onWebContentProcessDidTerminate`.
  void onWebContentProcessDidTerminate(InAppWebViewController controller) =>
      _state._onFailure(controller, WebViewCrashKind.contentProcessTerminated);

  /// Creates the WebView again and resets the failure count.
  void retry() => _state._retry();
}

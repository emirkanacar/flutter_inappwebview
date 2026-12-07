import 'dart:async';
import 'dart:collection';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_inappwebview_forge_platform_interface/flutter_inappwebview_forge_platform_interface.dart';

import 'in_app_webview_controller.dart';

/// Why a page was reported as settled.
enum PageSettledReason {
  /// The document finished loading, no `fetch` or `XMLHttpRequest` was in
  /// flight, no eager image was still loading, and the DOM did not change for
  /// [PageSettledObserver.idleTime].
  idle,

  /// [PageSettledObserver.timeout] passed first. The page may still be busy:
  /// see [PageSettledEvent.pendingRequests].
  timeout,
}

/// A page, or a single-page-app route, that has stopped loading and changing.
@immutable
class PageSettledEvent {
  /// Creates an event.
  const PageSettledEvent({
    required this.url,
    required this.elapsed,
    required this.reason,
    required this.pendingRequests,
  });

  /// Parses a report sent by the page; returns `null` when it is malformed.
  static PageSettledEvent? fromMap(Object? value) {
    if (value is! Map) return null;
    final url = value['url'];
    final elapsedMs = value['elapsedMs'];
    final reason = value['reason'];
    final pending = value['pendingRequests'];
    if (elapsedMs is! num || !elapsedMs.isFinite || elapsedMs < 0) return null;
    final parsedReason = switch (reason) {
      'idle' => PageSettledReason.idle,
      'timeout' => PageSettledReason.timeout,
      _ => null,
    };
    if (parsedReason == null) return null;
    return PageSettledEvent(
      url: url is String && url.isNotEmpty ? WebUri(url) : null,
      elapsed: Duration(microseconds: (elapsedMs * 1000).round()),
      reason: parsedReason,
      pendingRequests: pending is num && pending.isFinite && pending > 0
          ? pending.toInt()
          : 0,
    );
  }

  /// The page URL when it settled.
  final WebUri? url;

  /// Time from the start of the document, or of the route change, until it
  /// settled.
  final Duration elapsed;

  /// Why it was reported.
  final PageSettledReason reason;

  /// `fetch` and `XMLHttpRequest` calls still in flight. Always 0 for
  /// [PageSettledReason.idle].
  final int pendingRequests;

  /// Whether [PageSettledObserver.timeout] was reached first.
  bool get timedOut => reason == PageSettledReason.timeout;

  @override
  String toString() =>
      'PageSettledEvent(url: $url, elapsed: $elapsed, reason: ${reason.name}, '
      'pendingRequests: $pendingRequests)';
}

/// Reports when a page has really finished: `onLoadStop` fires once the
/// document has loaded, which in a single-page app is often before its data,
/// images, and rendering are done.
///
/// A page is settled when the document has loaded, no `fetch` or
/// `XMLHttpRequest` is in flight, no eagerly loaded image is pending, and the
/// DOM has not changed for [idleTime]. Single-page-app route changes
/// (`history.pushState`, `replaceState` to a new URL, `popstate`) start a new
/// cycle and report again. Use it to take a screenshot, read the page, or hide
/// a loading indicator.
///
/// ```dart
/// final settled = PageSettledObserver(
///   onPageSettled: (event) => setState(() => loading = false),
/// );
///
/// InAppWebView(
///   initialUrlRequest: URLRequest(url: WebUri('https://example.com')),
///   initialUserScripts: settled.userScripts,
///   onWebViewCreated: settled.onWebViewCreated,
/// );
///
/// // Later, for example before a screenshot:
/// await settled.waitForSettled();
/// ```
///
/// Use one observer per WebView and call [dispose] with the WebView. Only the
/// main frame is observed. Requests made by workers, `<iframe>`s, CSS, and
/// `navigator.sendBeacon` are not counted; neither are WebSocket or
/// EventSource streams, which stay open. Pages that change the DOM without
/// pause, such as tickers and JavaScript animations, settle by [timeout].
class PageSettledObserver {
  /// Creates an observer.
  PageSettledObserver({
    this.idleTime = const Duration(milliseconds: 500),
    this.timeout = const Duration(seconds: 15),
    this.onPageSettled,
  }) : assert(idleTime > Duration.zero),
       assert(timeout > idleTime);

  /// The JavaScript handler name used to report a settled page.
  static const String handlerName =
      '__flutter_inappwebview_forge_page_settled__';

  static const String _defaultBridgeName = 'flutter_inappwebview';

  /// How long the page must stay quiet.
  final Duration idleTime;

  /// The longest wait from the start of a document or route change.
  final Duration timeout;

  /// Called each time the page or a route settles.
  final ValueChanged<PageSettledEvent>? onPageSettled;

  InAppWebViewController? _controller;
  final List<Completer<PageSettledEvent>> _waiters = [];
  PageSettledEvent? _lastEvent;
  bool _disposed = false;

  /// The latest settled event, or `null` before the first one.
  PageSettledEvent? get lastEvent => _lastEvent;

  /// The user script that observes the page. Add it to `initialUserScripts`,
  /// together with any scripts of your own. It runs at document start so it
  /// sees the first requests.
  late final UnmodifiableListView<UserScript> userScripts =
      UnmodifiableListView([
        UserScript(
          groupName: handlerName,
          source: scriptSource(idleTime: idleTime, timeout: timeout),
          injectionTime: UserScriptInjectionTime.AT_DOCUMENT_START,
          forMainFrameOnly: true,
        ),
      ]);

  /// Registers the report handler. Call it from `onWebViewCreated`.
  void onWebViewCreated(InAppWebViewController controller) {
    if (_disposed) return;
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

  /// Completes when the current page or route is settled.
  ///
  /// Asks the page first, so it completes at once when the page has already
  /// settled. Otherwise it waits for the next report. Throws a
  /// [TimeoutException] after [timeout] (default: [PageSettledObserver.timeout]
  /// plus one second), and a [StateError] if the observer is disposed or has
  /// no WebView.
  Future<PageSettledEvent> waitForSettled({Duration? timeout}) async {
    final controller = _controller;
    if (_disposed || controller == null) {
      throw StateError('PageSettledObserver is not attached to a WebView.');
    }
    final completer = Completer<PageSettledEvent>();
    _waiters.add(completer);
    unawaited(_queryState(controller));
    try {
      return await completer.future.timeout(
        timeout ?? this.timeout + const Duration(seconds: 1),
      );
    } finally {
      _waiters.remove(completer);
    }
  }

  Future<void> _queryState(InAppWebViewController controller) async {
    Object? result;
    try {
      result = await controller.evaluateJavascript(
        source:
            'window.__forgePageSettled ? '
            'JSON.stringify(window.__forgePageSettled.state()) : null;',
      );
    } catch (_) {
      return;
    }
    if (result is String) {
      try {
        result = jsonDecode(result);
      } catch (_) {
        return;
      }
    }
    if (result is Map && result['settled'] == true) {
      final event = PageSettledEvent.fromMap(result['event']);
      if (event != null) _completeWaiters(event);
    }
  }

  /// Applies a report sent by the page. Malformed reports are ignored.
  @visibleForTesting
  void handleReport(List<dynamic> arguments) {
    if (_disposed || arguments.isEmpty) return;
    final event = PageSettledEvent.fromMap(arguments.first);
    if (event == null) return;
    _lastEvent = event;
    _completeWaiters(event);
    onPageSettled?.call(event);
  }

  void _completeWaiters(PageSettledEvent event) {
    for (final waiter in List.of(_waiters)) {
      if (!waiter.isCompleted) waiter.complete(event);
    }
    _waiters.clear();
  }

  /// The script looks for the default bridge object. When the app renamed it
  /// with `setJavaScriptBridgeName`, tell the page the new name.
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
            '$source if (window.__forgePageSettled) '
            'window.__forgePageSettled.flush();',
      );
    } catch (_) {
      // The WebView may already be gone; the next page load retries.
    }
  }

  /// Removes the handler and fails pending [waitForSettled] calls. Safe to
  /// call more than once.
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    final controller = _controller;
    _controller = null;
    for (final waiter in List.of(_waiters)) {
      if (!waiter.isCompleted) {
        waiter.completeError(StateError('PageSettledObserver was disposed.'));
      }
    }
    _waiters.clear();
    if (controller == null) return;
    try {
      controller.removeJavaScriptHandler(handlerName: handlerName);
    } catch (_) {
      // Disposed with the WebView.
    }
  }

  /// Sets the bridge object name the script reports through.
  @visibleForTesting
  static String bridgeNameScriptSource(String bridgeName) =>
      'window.__forgePageSettledBridgeName = ${jsonEncode(bridgeName)};';

  /// The observing script for the given timings.
  @visibleForTesting
  static String scriptSource({
    required Duration idleTime,
    required Duration timeout,
  }) => _scriptTemplate
      .replaceAll('__IDLE_MS__', '${idleTime.inMilliseconds}')
      .replaceAll('__TIMEOUT_MS__', '${timeout.inMilliseconds}');

  static const String _scriptTemplate =
      '''
(function () {
  if (window.__forgePageSettled) return;
  var IDLE = __IDLE_MS__;
  var TIMEOUT = __TIMEOUT_MS__;
  var handler = '$handlerName';
  var pending = 0;
  var start = 0;
  var settled = null;
  var queued = null;
  var ready = false;
  var idleTimer = null;
  var timeoutTimer = null;
  var now = function () {
    return window.performance && performance.now ? performance.now() : Date.now();
  };
  function bridge() {
    var name = window.__forgePageSettledBridgeName || '$_defaultBridgeName';
    var b = window[name];
    return b && typeof b.callHandler === 'function' ? b : null;
  }
  function send(event) {
    var b = bridge();
    if (b && (ready || b._platformReady === true)) {
      queued = null;
      try {
        var result = b.callHandler(handler, event);
        if (result && typeof result.catch === 'function') result.catch(function () {});
      } catch (_) {}
    } else {
      queued = event;
    }
  }
  function pendingImages() {
    var images = document.images || [];
    for (var i = 0; i < images.length; i++) {
      var img = images[i];
      if (!img.complete && img.loading !== 'lazy' && (img.currentSrc || img.src)) return true;
    }
    return false;
  }
  function finish(reason) {
    if (settled) return;
    window.clearTimeout(idleTimer);
    window.clearTimeout(timeoutTimer);
    settled = {
      url: String(window.location.href),
      elapsedMs: Math.max(0, Math.round(now() - start)),
      reason: reason,
      pendingRequests: reason === 'idle' ? 0 : pending
    };
    send(settled);
  }
  function check() {
    if (settled) return;
    if (document.readyState !== 'complete' || pending > 0) return;
    if (pendingImages()) { arm(); return; }
    finish('idle');
  }
  function arm() {
    if (settled) return;
    window.clearTimeout(idleTimer);
    idleTimer = window.setTimeout(check, IDLE);
  }
  function begin() {
    start = now();
    settled = null;
    window.clearTimeout(timeoutTimer);
    timeoutTimer = window.setTimeout(function () { finish('timeout'); }, TIMEOUT);
    arm();
  }
  function track() {
    pending++;
    var done = false;
    return function () {
      if (done) return;
      done = true;
      pending = Math.max(0, pending - 1);
      arm();
    };
  }
  if (typeof window.fetch === 'function') {
    var originalFetch = window.fetch;
    window.fetch = function () {
      var end = track();
      try {
        var p = originalFetch.apply(this, arguments);
        if (p && typeof p.then === 'function') p.then(end, end); else end();
        return p;
      } catch (e) {
        end();
        throw e;
      }
    };
  }
  if (window.XMLHttpRequest && XMLHttpRequest.prototype) {
    var originalSend = XMLHttpRequest.prototype.send;
    XMLHttpRequest.prototype.send = function () {
      var end = track();
      this.addEventListener('loadend', end);
      try {
        return originalSend.apply(this, arguments);
      } catch (e) {
        end();
        throw e;
      }
    };
  }
  function routeChanged() { begin(); }
  if (window.history) {
    ['pushState', 'replaceState'].forEach(function (name) {
      var original = history[name];
      if (typeof original !== 'function') return;
      history[name] = function () {
        var before = String(window.location.href);
        var result = original.apply(this, arguments);
        if (name === 'pushState' || String(window.location.href) !== before) routeChanged();
        return result;
      };
    });
  }
  window.addEventListener('popstate', routeChanged);
  if (window.MutationObserver && document.documentElement) {
    new MutationObserver(arm).observe(document.documentElement, {
      attributes: true, characterData: true, childList: true, subtree: true
    });
  }
  document.addEventListener('readystatechange', arm);
  window.addEventListener('load', arm);
  window.addEventListener('flutterInAppWebViewPlatformReady', function () {
    ready = true;
    if (queued) send(queued);
  });
  window.__forgePageSettled = {
    state: function () { return { settled: !!settled, event: settled }; },
    flush: function () { if (queued) send(queued); }
  };
  // The first cycle counts from navigation start (performance.now() == 0).
  timeoutTimer = window.setTimeout(function () { finish('timeout'); }, TIMEOUT);
  arm();
})();
''';
}

import 'dart:collection';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_inappwebview_forge_platform_interface/flutter_inappwebview_forge_platform_interface.dart';

import 'in_app_webview_controller.dart';

/// The page API that made a request.
enum NetworkRequestKind {
  /// `window.fetch`.
  fetch,

  /// `XMLHttpRequest`.
  xhr,
}

/// How a request ended.
enum NetworkRequestOutcome {
  /// A response arrived with a status below 400, or an opaque (`no-cors`)
  /// response whose status the page cannot read.
  success,

  /// A response arrived with a status of 400 or more.
  httpError,

  /// The request failed without a response: offline, DNS, TLS, or CORS
  /// failure. Browsers do not tell pages which one.
  networkError,

  /// The page aborted the request.
  aborted,

  /// The `XMLHttpRequest` `timeout` elapsed.
  timeout,
}

/// Which finished requests [NetworkActivityObserver] reports.
enum NetworkActivityReportMode {
  /// Every finished request.
  all,

  /// Failed requests and requests that took at least the slow threshold.
  failedOrSlow,

  /// Failed requests only.
  failed,
}

/// A finished `fetch` or `XMLHttpRequest` call made by a page.
@immutable
class NetworkRequestRecord {
  /// Creates a record.
  const NetworkRequestRecord({
    required this.kind,
    required this.method,
    required this.outcome,
    required this.duration,
    this.url,
    this.status,
    this.isSlow = false,
    this.pageUrl,
  });

  /// Parses a report sent by the page; returns `null` when it is malformed.
  static NetworkRequestRecord? fromMap(Object? value) {
    if (value is! Map) return null;
    final kind = switch (value['kind']) {
      'fetch' => NetworkRequestKind.fetch,
      'xhr' => NetworkRequestKind.xhr,
      _ => null,
    };
    final outcome = switch (value['outcome']) {
      'success' => NetworkRequestOutcome.success,
      'httpError' => NetworkRequestOutcome.httpError,
      'networkError' => NetworkRequestOutcome.networkError,
      'aborted' => NetworkRequestOutcome.aborted,
      'timeout' => NetworkRequestOutcome.timeout,
      _ => null,
    };
    final method = value['method'];
    final duration = value['duration'];
    if (kind == null ||
        outcome == null ||
        method is! String ||
        method.isEmpty ||
        duration is! num ||
        !duration.isFinite ||
        duration < 0) {
      return null;
    }
    final status = value['status'];
    return NetworkRequestRecord(
      kind: kind,
      method: method,
      outcome: outcome,
      duration: Duration(microseconds: (duration * 1000).round()),
      url: _url(value['url']),
      status: status is num && status.isFinite && status > 0
          ? status.toInt()
          : null,
      isSlow: value['slow'] == true,
      pageUrl: _url(value['page']),
    );
  }

  static WebUri? _url(Object? value) =>
      value is String && value.isNotEmpty ? WebUri(value) : null;

  /// Whether the page used `fetch` or `XMLHttpRequest`.
  final NetworkRequestKind kind;

  /// The HTTP method in upper case, such as `GET`.
  final String method;

  /// How the request ended.
  final NetworkRequestOutcome outcome;

  /// The time from the call until the request ended. For `fetch` this is
  /// until the response headers arrived, not until the body was read.
  final Duration duration;

  /// The absolute request URL. Credentials are always removed; the query and
  /// fragment are removed unless the observer was created with
  /// `includeQuery: true`. `null` when the page passed a URL that could not
  /// be parsed.
  final WebUri? url;

  /// The HTTP status, when a readable response arrived.
  final int? status;

  /// Whether [duration] reached the observer's slow threshold.
  final bool isSlow;

  /// The page URL when the request ended, reduced the same way as [url].
  final WebUri? pageUrl;

  /// Whether the request did not end in a [NetworkRequestOutcome.success].
  bool get isFailure => outcome != NetworkRequestOutcome.success;

  @override
  String toString() =>
      'NetworkRequestRecord(${kind.name} $method ${url ?? '?'} -> '
      '${outcome.name}${status == null ? '' : ' $status'} in '
      '${duration.inMilliseconds} ms${isSlow ? ', slow' : ''})';
}

/// Reports a page's `fetch` and `XMLHttpRequest` traffic: failed and slow
/// requests, and when the page starts and stops having requests in flight.
///
/// It sees what the page's own JavaScript requests, without enabling the
/// native request-interception settings and without reading request or
/// response headers or bodies.
///
/// ```dart
/// final network = NetworkActivityObserver(
///   onRequest: (request) => debugPrint('$request'),
///   onBusyChanged: (busy) => setState(() => _loading = busy),
/// );
///
/// InAppWebView(
///   initialUrlRequest: URLRequest(url: WebUri('https://example.com')),
///   initialUserScripts: network.userScripts,
///   onWebViewCreated: network.onWebViewCreated,
/// );
/// ```
///
/// Use one observer per WebView and call [dispose] with the WebView. Only the
/// main frame is observed. Not observed: navigations, images, scripts,
/// stylesheets and other resources the document loads itself,
/// `navigator.sendBeacon`, WebSocket, EventSource, and requests made by
/// workers or service workers. Requests that end before the JavaScript
/// bridge is ready are held and sent once it is. At most [maxReportsPerPage]
/// requests are reported per document.
class NetworkActivityObserver {
  /// Creates an observer.
  NetworkActivityObserver({
    this.onRequest,
    this.onBusyChanged,
    this.reportMode = NetworkActivityReportMode.failedOrSlow,
    this.slowThreshold = const Duration(seconds: 3),
    this.idleDelay = const Duration(milliseconds: 150),
    this.includeQuery = false,
    this.maxReportsPerPage = 200,
  }) : assert(maxReportsPerPage > 0),
       assert(!slowThreshold.isNegative),
       assert(!idleDelay.isNegative);

  /// The JavaScript handler name used to report activity.
  static const String handlerName =
      '__flutter_inappwebview_forge_network_activity__';

  static const String _defaultBridgeName = 'flutter_inappwebview';

  /// Called for each finished request that [reportMode] selects.
  final ValueChanged<NetworkRequestRecord>? onRequest;

  /// Called with `true` when the page starts a request while none was in
  /// flight, and with `false` when no request has been in flight for
  /// [idleDelay].
  final ValueChanged<bool>? onBusyChanged;

  /// Which finished requests are reported to [onRequest].
  final NetworkActivityReportMode reportMode;

  /// Requests that take at least this long are slow.
  final Duration slowThreshold;

  /// How long the page must have no request in flight before it is reported
  /// idle, so back-to-back requests do not toggle [onBusyChanged].
  final Duration idleDelay;

  /// Whether reported URLs keep their query and fragment. They are removed by
  /// default because they often carry tokens or personal data.
  final bool includeQuery;

  /// The most requests reported per document. Later ones are dropped;
  /// [droppedCount] tells how many.
  final int maxReportsPerPage;

  InAppWebViewController? _controller;
  bool _disposed = false;
  bool _busy = false;

  /// Whether the page last reported requests in flight.
  bool get isBusy => _busy;

  /// The user script that observes requests. Add it to `initialUserScripts`,
  /// together with any scripts of your own. It runs at document start so it
  /// sees the page's first requests.
  late final UnmodifiableListView<UserScript> userScripts =
      UnmodifiableListView([
        UserScript(
          groupName: handlerName,
          source: scriptSource(
            reportMode: reportMode,
            slowThreshold: slowThreshold,
            idleDelay: idleDelay,
            includeQuery: includeQuery,
            maxReportsPerPage: maxReportsPerPage,
          ),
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

  /// How many requests are in flight in the current document, or `null`
  /// when the page cannot be asked.
  Future<int?> pendingCount() => _askCount('pending');

  /// How many finished requests the current document dropped after reaching
  /// [maxReportsPerPage], or `null` when the page cannot be asked.
  Future<int?> droppedCount() => _askCount('dropped');

  Future<int?> _askCount(String name) async {
    final controller = _controller;
    if (_disposed || controller == null) return null;
    Object? result;
    try {
      result = await controller.evaluateJavascript(
        source:
            'window.__forgeNetActivity ? '
            'window.__forgeNetActivity.$name() : null;',
      );
    } catch (_) {
      return null;
    }
    if (result is String) result = num.tryParse(result);
    return result is num && result.isFinite && result >= 0
        ? result.toInt()
        : null;
  }

  /// Applies a report sent by the page. Malformed reports are ignored.
  @visibleForTesting
  void handleReport(List<dynamic> arguments) {
    if (_disposed || arguments.isEmpty) return;
    final report = arguments.first;
    if (report is! Map) return;
    switch (report['type']) {
      case 'busy':
        final busy = report['busy'];
        if (busy is! bool || busy == _busy) return;
        _busy = busy;
        onBusyChanged?.call(busy);
      case 'request':
        final record = NetworkRequestRecord.fromMap(report);
        if (record != null) onRequest?.call(record);
    }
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
            '$source if (window.__forgeNetActivity) '
            'window.__forgeNetActivity.flush();',
      );
    } catch (_) {
      // The WebView may already be gone; the next page load retries.
    }
  }

  /// Removes the handler. Safe to call more than once.
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    final controller = _controller;
    _controller = null;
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
      'window.__forgeNetActivityBridgeName = ${jsonEncode(bridgeName)};';

  /// The observing script for the given options.
  @visibleForTesting
  static String scriptSource({
    required NetworkActivityReportMode reportMode,
    required Duration slowThreshold,
    required Duration idleDelay,
    required bool includeQuery,
    required int maxReportsPerPage,
  }) => _scriptTemplate
      .replaceAll('__MODE__', jsonEncode(reportMode.name))
      .replaceAll('__SLOW_MS__', '${slowThreshold.inMilliseconds}')
      .replaceAll('__IDLE_MS__', '${idleDelay.inMilliseconds}')
      .replaceAll('__INCLUDE_QUERY__', '$includeQuery')
      .replaceAll('__MAX_REPORTS__', '$maxReportsPerPage');

  static const String _scriptTemplate =
      '''
(function () {
  if (window.__forgeNetActivity) return;
  var MODE = __MODE__;
  var SLOW = __SLOW_MS__;
  var IDLE = __IDLE_MS__;
  var INCLUDE_QUERY = __INCLUDE_QUERY__;
  var MAX = __MAX_REPORTS__;
  var MAX_URL = 2048;
  var handler = '$handlerName';
  var pending = 0;
  var busy = false;
  var sentBusy = false;
  var idleTimer = null;
  var sent = 0;
  var dropped = 0;
  var queue = [];
  var ready = false;
  var delivering = false;
  function now() {
    return window.performance && typeof performance.now === 'function' ? performance.now() : Date.now();
  }
  function bridge() {
    var name = window.__forgeNetActivityBridgeName || '$_defaultBridgeName';
    var b = window[name];
    return b && typeof b.callHandler === 'function' ? b : null;
  }
  function clean(value) {
    try {
      var u = new URL(String(value), window.location.href);
      u.username = '';
      u.password = '';
      if (!INCLUDE_QUERY) { u.search = ''; u.hash = ''; }
      var s = u.href;
      return s.length > MAX_URL ? s.substring(0, MAX_URL) + '...' : s;
    } catch (_) {
      return null;
    }
  }
  function deliver(report) {
    var b = bridge();
    delivering = true;
    try {
      var result = b.callHandler(handler, report);
      if (result && typeof result.catch === 'function') result.catch(function () {});
    } catch (_) {
    } finally {
      delivering = false;
    }
  }
  function flush() {
    var b = bridge();
    if (!b || !(ready || b._platformReady === true)) return;
    var items = queue;
    queue = [];
    for (var i = 0; i < items.length; i++) deliver(items[i]);
    if (busy !== sentBusy) {
      sentBusy = busy;
      deliver({ type: 'busy', busy: busy });
    }
  }
  function setBusy(value) {
    if (busy === value) return;
    busy = value;
    flush();
  }
  function begin(kind, method, url) {
    if (delivering) return null;
    pending++;
    if (idleTimer !== null) { window.clearTimeout(idleTimer); idleTimer = null; }
    setBusy(true);
    return {
      kind: kind,
      method: (typeof method === 'string' && method ? method : 'GET').toUpperCase(),
      url: clean(url),
      start: now(),
      done: false
    };
  }
  function release(request) {
    if (!request || request.done) return false;
    request.done = true;
    pending = Math.max(0, pending - 1);
    if (pending === 0) {
      if (idleTimer !== null) window.clearTimeout(idleTimer);
      idleTimer = window.setTimeout(function () {
        idleTimer = null;
        if (pending === 0) setBusy(false);
      }, IDLE);
    }
    return true;
  }
  function finish(request, outcome, status) {
    if (!release(request)) return;
    var duration = Math.max(0, now() - request.start);
    var slow = duration >= SLOW;
    var failed = outcome !== 'success';
    if (MODE === 'failed' && !failed) return;
    if (MODE === 'failedOrSlow' && !failed && !slow) return;
    if (sent >= MAX) { dropped++; return; }
    sent++;
    queue.push({
      type: 'request',
      kind: request.kind,
      method: request.method,
      url: request.url,
      status: typeof status === 'number' && status > 0 ? status : null,
      outcome: outcome,
      duration: duration,
      slow: slow,
      page: clean(window.location.href)
    });
    flush();
  }
  function fromStatus(status) {
    return status >= 400 ? 'httpError' : 'success';
  }
  if (typeof window.fetch === 'function') {
    var originalFetch = window.fetch;
    window.fetch = function (resource, init) {
      var method = null;
      var url = resource;
      try {
        if (init && typeof init.method === 'string') method = init.method;
        if (window.Request && resource instanceof window.Request) {
          url = resource.url;
          if (!method) method = resource.method;
        }
      } catch (_) {}
      var request = begin('fetch', method, url);
      var promise;
      try {
        promise = originalFetch.apply(this, arguments);
      } catch (e) {
        release(request);
        throw e;
      }
      if (request && promise && typeof promise.then === 'function') {
        promise.then(function (response) {
          var status = response ? response.status : 0;
          if (response && response.type === 'opaque') finish(request, 'success', null);
          else finish(request, fromStatus(status), status);
        }, function (error) {
          var aborted = error && error.name === 'AbortError';
          finish(request, aborted ? 'aborted' : 'networkError', null);
        });
      } else {
        release(request);
      }
      return promise;
    };
  }
  if (window.XMLHttpRequest && XMLHttpRequest.prototype) {
    var info = typeof WeakMap === 'function' ? new WeakMap() : null;
    var proto = XMLHttpRequest.prototype;
    var originalOpen = proto.open;
    var originalSend = proto.send;
    if (info && typeof originalOpen === 'function' && typeof originalSend === 'function') {
      proto.open = function (method, url) {
        info.set(this, { method: method, url: url });
        return originalOpen.apply(this, arguments);
      };
      proto.send = function () {
        var opened = info.get(this) || {};
        var request = begin('xhr', opened.method, opened.url);
        if (request) {
          var xhr = this;
          var ended = null;
          var onAbort = function () { ended = 'aborted'; };
          var onTimeout = function () { ended = 'timeout'; };
          var onError = function () { ended = 'networkError'; };
          var onEnd = function () {
            xhr.removeEventListener('abort', onAbort);
            xhr.removeEventListener('timeout', onTimeout);
            xhr.removeEventListener('error', onError);
            xhr.removeEventListener('loadend', onEnd);
            var status = 0;
            try { status = xhr.status; } catch (_) {}
            finish(request, ended || (status > 0 ? fromStatus(status) : 'networkError'), status);
          };
          xhr.addEventListener('abort', onAbort);
          xhr.addEventListener('timeout', onTimeout);
          xhr.addEventListener('error', onError);
          xhr.addEventListener('loadend', onEnd);
        }
        try {
          return originalSend.apply(this, arguments);
        } catch (e) {
          release(request);
          throw e;
        }
      };
    }
  }
  window.addEventListener('flutterInAppWebViewPlatformReady', function () {
    ready = true;
    flush();
  });
  window.__forgeNetActivity = {
    flush: flush,
    pending: function () { return pending; },
    dropped: function () { return dropped; }
  };
})();
''';
}

import 'dart:collection';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_inappwebview_forge_platform_interface/flutter_inappwebview_forge_platform_interface.dart';

import 'in_app_webview_controller.dart';

/// How a page error was raised.
enum JavaScriptPageErrorKind {
  /// An uncaught exception or syntax error (`window` `error` event).
  error,

  /// A rejected promise without a rejection handler (`unhandledrejection`).
  unhandledRejection,
}

/// An uncaught JavaScript error or unhandled promise rejection in a page.
@immutable
class JavaScriptPageError {
  /// Creates an error.
  const JavaScriptPageError({
    required this.kind,
    required this.message,
    this.name,
    this.stack,
    this.sourceUrl,
    this.line,
    this.column,
    this.pageUrl,
  });

  /// Parses a report sent by the page; returns `null` when it is malformed.
  static JavaScriptPageError? fromMap(Object? value) {
    if (value is! Map) return null;
    final kind = switch (value['kind']) {
      'error' => JavaScriptPageErrorKind.error,
      'unhandledrejection' => JavaScriptPageErrorKind.unhandledRejection,
      _ => null,
    };
    final message = value['message'];
    if (kind == null || message is! String) return null;
    return JavaScriptPageError(
      kind: kind,
      message: message,
      name: _string(value['name']),
      stack: _string(value['stack']),
      sourceUrl: _url(value['source']),
      line: _position(value['line']),
      column: _position(value['column']),
      pageUrl: _url(value['url']),
    );
  }

  static String? _string(Object? value) =>
      value is String && value.isNotEmpty ? value : null;

  static WebUri? _url(Object? value) {
    final string = _string(value);
    return string == null ? null : WebUri(string);
  }

  static int? _position(Object? value) =>
      value is num && value.isFinite && value > 0 ? value.toInt() : null;

  /// Whether this is an uncaught error or an unhandled rejection.
  final JavaScriptPageErrorKind kind;

  /// The error message, or the rejection reason as text.
  ///
  /// Errors thrown by a cross-origin script loaded without `crossorigin`
  /// and CORS headers are reported by the browser only as `Script error.`
  /// with no source, position, or stack.
  final String message;

  /// The error type, such as `TypeError`, when the thrown value is an
  /// `Error`.
  final String? name;

  /// The stack trace as the engine formats it, when the thrown value has
  /// one. The format differs between Chromium, WebKit, and Gecko.
  final String? stack;

  /// The script that raised the error. Not set for unhandled rejections.
  final WebUri? sourceUrl;

  /// The 1-based line in [sourceUrl], when known.
  final int? line;

  /// The 1-based column in [sourceUrl], when known.
  final int? column;

  /// The page URL when the error happened.
  final WebUri? pageUrl;

  /// Whether this is an unhandled promise rejection.
  bool get isUnhandledRejection =>
      kind == JavaScriptPageErrorKind.unhandledRejection;

  @override
  String toString() {
    final location = sourceUrl == null
        ? ''
        : ' at $sourceUrl${line == null ? '' : ':$line'}'
              '${column == null ? '' : ':$column'}';
    return 'JavaScriptPageError(${kind.name}: '
        '${name == null ? '' : '$name: '}$message$location)';
  }
}

/// Reports uncaught JavaScript errors and unhandled promise rejections in a
/// page, with their message, type, location, and stack trace, so an app can
/// log them or forward them to a crash reporter.
///
/// `onConsoleMessage` only sees what the page writes to the console; an
/// uncaught error reaches it, where it reaches it at all, as plain text
/// without a stack. This observer listens to the `error` and
/// `unhandledrejection` events itself.
///
/// ```dart
/// final errors = JavaScriptErrorObserver(
///   onError: (error) => debugPrint('$error\n${error.stack ?? ''}'),
/// );
///
/// InAppWebView(
///   initialUrlRequest: URLRequest(url: WebUri('https://example.com')),
///   initialUserScripts: errors.userScripts,
///   onWebViewCreated: errors.onWebViewCreated,
/// );
/// ```
///
/// Use one observer per WebView and call [dispose] with the WebView. Only the
/// main frame is observed; errors in `<iframe>`s and workers are not
/// reported. Errors raised before the JavaScript bridge is ready are held and
/// sent once it is. At most [maxErrorsPerPage] errors are sent per document,
/// so a page that throws in a loop does not flood the app.
class JavaScriptErrorObserver {
  /// Creates an observer.
  JavaScriptErrorObserver({this.onError, this.maxErrorsPerPage = 50})
    : assert(maxErrorsPerPage > 0);

  /// The JavaScript handler name used to report an error.
  static const String handlerName = '__flutter_inappwebview_forge_js_error__';

  static const String _defaultBridgeName = 'flutter_inappwebview';

  /// Called for each reported error.
  final ValueChanged<JavaScriptPageError>? onError;

  /// The most errors sent per document. Later errors in the same document are
  /// dropped; [droppedCount] tells how many.
  final int maxErrorsPerPage;

  InAppWebViewController? _controller;
  bool _disposed = false;

  /// The user script that listens for errors. Add it to `initialUserScripts`,
  /// together with any scripts of your own. It runs at document start so it
  /// sees errors in the page's first scripts.
  late final UnmodifiableListView<UserScript> userScripts =
      UnmodifiableListView([
        UserScript(
          groupName: handlerName,
          source: scriptSource(maxErrorsPerPage: maxErrorsPerPage),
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

  /// How many errors the current document dropped after reaching
  /// [maxErrorsPerPage], or `null` when the page cannot be asked.
  Future<int?> droppedCount() async {
    final controller = _controller;
    if (_disposed || controller == null) return null;
    Object? result;
    try {
      result = await controller.evaluateJavascript(
        source:
            'window.__forgeJsErrors ? window.__forgeJsErrors.dropped() : null;',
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
    final error = JavaScriptPageError.fromMap(arguments.first);
    if (error == null) return;
    onError?.call(error);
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
            '$source if (window.__forgeJsErrors) '
            'window.__forgeJsErrors.flush();',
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
      'window.__forgeJsErrorsBridgeName = ${jsonEncode(bridgeName)};';

  /// The listening script for the given limit.
  @visibleForTesting
  static String scriptSource({required int maxErrorsPerPage}) =>
      _scriptTemplate.replaceAll('__MAX_ERRORS__', '$maxErrorsPerPage');

  static const String _scriptTemplate =
      '''
(function () {
  if (window.__forgeJsErrors) return;
  var MAX = __MAX_ERRORS__;
  var MAX_TEXT = 4000;
  var MAX_STACK = 16000;
  var handler = '$handlerName';
  var sent = 0;
  var dropped = 0;
  var queue = [];
  var ready = false;
  function bridge() {
    var name = window.__forgeJsErrorsBridgeName || '$_defaultBridgeName';
    var b = window[name];
    return b && typeof b.callHandler === 'function' ? b : null;
  }
  function clip(value, max) {
    if (typeof value !== 'string') return null;
    return value.length > max ? value.substring(0, max) + '...' : value;
  }
  function describe(value) {
    if (value === undefined) return 'undefined';
    if (value === null) return 'null';
    if (typeof value === 'string') return value;
    try {
      if (typeof value === 'object') {
        var json = JSON.stringify(value);
        if (json !== undefined && json !== '{}') return json;
      }
    } catch (_) {}
    try { return String(value); } catch (_) { return Object.prototype.toString.call(value); }
  }
  function fromThrown(value) {
    var info = { message: null, name: null, stack: null };
    try {
      if (value && typeof value === 'object' && typeof value.message === 'string') {
        info.message = value.message;
        info.name = typeof value.name === 'string' ? value.name : null;
        info.stack = typeof value.stack === 'string' ? value.stack : null;
      } else {
        info.message = describe(value);
      }
    } catch (_) {
      info.message = 'Unreadable error';
    }
    return info;
  }
  function deliver(report) {
    var b = bridge();
    try {
      var result = b.callHandler(handler, report);
      if (result && typeof result.catch === 'function') result.catch(function () {});
    } catch (_) {}
  }
  function flush() {
    var b = bridge();
    if (!b || !(ready || b._platformReady === true)) return;
    var pending = queue;
    queue = [];
    for (var i = 0; i < pending.length; i++) deliver(pending[i]);
  }
  function report(kind, info, source, line, column) {
    if (sent >= MAX) { dropped++; return; }
    sent++;
    queue.push({
      kind: kind,
      message: clip(info.message, MAX_TEXT) || '',
      name: clip(info.name, 200),
      stack: clip(info.stack, MAX_STACK),
      source: typeof source === 'string' && source ? source : null,
      line: typeof line === 'number' ? line : null,
      column: typeof column === 'number' ? column : null,
      url: String(window.location.href)
    });
    flush();
  }
  window.addEventListener('error', function (event) {
    // Failed <img>, <script>, and <link> loads fire a plain Event on the
    // element; only script errors reach window as an ErrorEvent.
    if (!event || (window.ErrorEvent && !(event instanceof window.ErrorEvent))) return;
    var info = event.error !== undefined && event.error !== null
      ? fromThrown(event.error)
      : { message: null, name: null, stack: null };
    if (!info.message) info.message = typeof event.message === 'string' ? event.message : 'Script error.';
    report('error', info, event.filename, event.lineno, event.colno);
  });
  window.addEventListener('unhandledrejection', function (event) {
    report('unhandledrejection', fromThrown(event ? event.reason : undefined));
  });
  window.addEventListener('flutterInAppWebViewPlatformReady', function () {
    ready = true;
    flush();
  });
  window.__forgeJsErrors = {
    flush: flush,
    dropped: function () { return dropped; }
  };
})();
''';
}

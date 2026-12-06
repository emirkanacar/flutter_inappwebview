import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_inappwebview_forge/flutter_inappwebview_forge.dart';
import 'package:integration_test/integration_test.dart';

const _runDiagnostic = bool.fromEnvironment(
  'RUN_APPLE_CALL_HANDLER_AFTER_DISPOSE_DIAGNOSTIC',
);
const _cycles = 10;

// Opt-in runtime check for #2940 on iOS and macOS, following the issue's
// reproduction. Dispose removes the `callHandler` message handler, then
// removes the focused WebView from its superview, which fires `blur` in the
// page; the plugin's blur listener calls `callHandler`, and WebKit's
// postMessage rejects with InvalidAccessError. The bridge must consume that
// rejection, so the page gets no unhandledrejection.
//
// The page reports to a loopback HTTP server, because it cannot be read once
// the WebView is gone:
// - `blur`: the page ran during teardown;
// - `invalid`: a direct postMessage on the captured handler rejected in that
//   blur, so the handler was already removed (the case under test happened);
// - `unhandled`: an unhandledrejection reached the page (failure).
const _page = r'''
<!doctype html>
<html>
<body>
<input id="f">
<script>
  var cycle = location.search.slice(3);
  function report(kind, detail) {
    // Synchronous, so the request leaves even if the page is torn down
    // right after the handler returns.
    try {
      var x = new XMLHttpRequest();
      x.open('GET', '/e?c=' + cycle + '&k=' + kind + '&d=' +
          encodeURIComponent(detail || ''), false);
      x.send();
    } catch (_) {}
  }
  addEventListener('unhandledrejection', function(e) {
    report('unhandled', String(e.reason && e.reason.name || e.reason));
  });
  var handler = window.webkit.messageHandlers.callHandler;
  function teardown(kind) {
    report(kind);
    window.flutter_inappwebview.callHandler('ping');
    try {
      var p = handler.postMessage({probe: 1});
      if (p && typeof p.then === 'function') {
        p.then(null, function(e) { report('invalid', e && e.name); });
      }
    } catch (e) {
      report('invalid', String(e));
    }
  }
  addEventListener('blur', function() { teardown('blur'); });
  document.addEventListener('visibilitychange', function() {
    if (document.hidden) teardown('hidden');
  });
  report('ready');
</script>
</body>
</html>
''';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  final skip = !_runDiagnostic || !(Platform.isIOS || Platform.isMacOS);

  testWidgets('Apple #2940 callHandler after dispose', (tester) async {
    final events = <String>[];
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((request) {
      if (request.uri.path == '/e') {
        final q = request.uri.queryParameters;
        events.add('${q['c']}:${q['k']}:${q['d']}');
        request.response.statusCode = 204;
      } else {
        request.response.headers.contentType = ContentType.html;
        request.response.write(_page);
      }
      request.response.close();
    });

    var show = false;
    var cycle = 0;
    InAppWebViewController? controller;
    late StateSetter setState;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, set) {
              setState = set;
              if (!show) return const SizedBox();
              return InAppWebView(
                key: ValueKey(cycle),
                initialUrlRequest: URLRequest(
                  url: WebUri('http://127.0.0.1:${server.port}/page?c=$cycle'),
                ),
                onWebViewCreated: (c) {
                  controller = c;
                  c.addJavaScriptHandler(
                    handlerName: 'ping',
                    callback: (_) => null,
                  );
                },
              );
            },
          ),
        ),
      ),
    );

    Future<void> waitFor(bool Function() done) async {
      for (var i = 0; i < 100 && !done(); i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    var blurCycles = 0;
    var invalidCycles = 0;
    for (cycle = 0; cycle < _cycles; cycle++) {
      setState(() => show = true);
      await waitFor(() => events.contains('$cycle:ready:'));
      expect(events, contains('$cycle:ready:'), reason: 'cycle $cycle load');
      await controller!.requestFocus();
      await controller!.evaluateJavascript(
        source: "document.getElementById('f').focus()",
      );
      await tester.pump(const Duration(milliseconds: 500));
      final focus = await controller!.evaluateJavascript(
        source: 'document.hasFocus() + "/" + document.visibilityState',
      );
      debugPrint('APPLE_2940 cycle $cycle focus=$focus');
      setState(() => show = false);
      await tester.pump(const Duration(milliseconds: 1500));
      final mine = events.where((e) => e.startsWith('$cycle:')).toList();
      if (mine.any((e) => e.contains(':blur:'))) blurCycles++;
      if (mine.any((e) => e.contains(':invalid:'))) invalidCycles++;
      debugPrint('APPLE_2940 cycle $cycle $mine');
    }

    final unhandled = events.where((e) => e.contains(':unhandled:')).toList();
    debugPrint(
      'APPLE_2940 cycles=$_cycles blur=$blurCycles invalid=$invalidCycles '
      'unhandled=${unhandled.length}',
    );
    expect(unhandled, isEmpty, reason: 'unhandledrejection after dispose');
    expect(
      invalidCycles,
      greaterThan(0),
      reason: 'the page never ran after the handler was removed',
    );
    debugPrint('APPLE_2940 PASS');
  }, skip: skip);
}

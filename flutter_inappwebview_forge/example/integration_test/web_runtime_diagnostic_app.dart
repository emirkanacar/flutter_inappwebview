// Web browser runtime diagnostic (#2811, #2793, #2955, #2792, Web
// Sandbox.ALLOW_ALL).
//
// There is no chromedriver-based Web integration runner in this repository,
// so this is an app entry point instead of a test. Build it with the JS and
// the Wasm compiler, serve it, and open it in Chrome:
//
//   fvm flutter build web [--wasm] -t integration_test/web_runtime_diagnostic_app.dart
//
// Serve build/web on one port with `diag/same.html` copied into it, and
// `cross.html` from another port. Pass that port as `?cross=<port>`. The app
// prints `FORGE_WEB <check> PASS|FAIL <detail>` lines to the console and the
// page, and `FORGE_WEB_DONE pass=<n> fail=<n>` at the end.
//
// diag/same.html and cross.html must each contain a body taller than the
// viewport. same.html calls `flutter_inappwebview.callHandler('echo', ...)`
// on load and stores the reply in `window.__echoReply`.
import 'dart:async';
import 'dart:js_interop';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_inappwebview_forge/flutter_inappwebview_forge.dart';

@JS('eval')
external JSAny? _jsEval(JSString source);

String? _evalString(String source) =>
    (_jsEval(source.toJS) as JSString?)?.toDart;

void main() => runApp(const MaterialApp(home: _Diagnostic()));

class _Diagnostic extends StatefulWidget {
  const _Diagnostic();

  @override
  State<_Diagnostic> createState() => _DiagnosticState();
}

class _DiagnosticState extends State<_Diagnostic> {
  final _lines = <String>[];
  Widget _view = const SizedBox.shrink();
  var _pass = 0;
  var _fail = 0;

  void _check(String name, bool ok, [Object? detail]) {
    ok ? _pass++ : _fail++;
    final line = 'FORGE_WEB $name ${ok ? 'PASS' : 'FAIL'} ${detail ?? ''}';
    debugPrint(line);
    setState(() => _lines.add(line));
  }

  Future<void> _show(Widget view) async {
    setState(() => _view = view);
    await Future<void>.delayed(const Duration(milliseconds: 300));
  }

  Future<T?> _wait<T>(Future<T> future, [int seconds = 10]) => future
      .then<T?>((v) => v)
      .timeout(Duration(seconds: seconds), onTimeout: () => null);

  @override
  void initState() {
    super.initState();
    unawaited(_run());
  }

  Future<void> _run() async {
    final origin = Uri.base.origin;
    final crossPort = Uri.base.queryParameters['cross'] ?? '8766';
    final sameUrl = WebUri('$origin/diag/same.html');
    // Same scheme as the page, so an HTTPS run does not hit mixed content.
    final crossUrl = WebUri(
      '${Uri.base.scheme}://127.0.0.1:$crossPort/cross.html',
    );
    debugPrint(
      'FORGE_WEB_START wasm=${const bool.fromEnvironment('dart.tool.dart2wasm')} '
      'ua=${_evalString('navigator.userAgent')}',
    );

    try {
      await _sameOrigin(sameUrl);
    } catch (e) {
      _check('same-origin', false, e);
    }
    try {
      await _crossOrigin(crossUrl);
    } catch (e) {
      _check('cross-origin', false, e);
    }
    try {
      await _loadData(sameUrl);
    } catch (e) {
      _check('loadData', false, e);
    }
    try {
      await _sandbox(sameUrl);
    } catch (e) {
      _check('sandbox', false, e);
    }
    try {
      await _headlessTransfer(sameUrl);
    } catch (e) {
      _check('headless', false, e);
    }

    await _show(const SizedBox.shrink());
    final done = 'FORGE_WEB_DONE pass=$_pass fail=$_fail';
    debugPrint(done);
    setState(() => _lines.add(done));
  }

  Future<void> _sameOrigin(WebUri url) async {
    final created = Completer<InAppWebViewController>();
    final loaded = Completer<WebUri?>();
    final echoArgs = Completer<List<dynamic>>();
    final scrolled = Completer<int>();
    final history = Completer<WebUri?>();
    final console = Completer<String>();
    await _show(
      InAppWebView(
        key: UniqueKey(),
        initialUrlRequest: URLRequest(url: url),
        onWebViewCreated: (c) {
          c.addJavaScriptHandler(
            handlerName: 'echo',
            callback: (args) {
              if (!echoArgs.isCompleted) echoArgs.complete(args);
              return {
                'ok': true,
                'n': 2811,
                'list': [1, 'two'],
                'echo': args,
              };
            },
          );
          created.complete(c);
        },
        onLoadStop: (c, u) {
          if (!loaded.isCompleted) loaded.complete(u);
        },
        onScrollChanged: (c, x, y) {
          if (y > 0 && !scrolled.isCompleted) scrolled.complete(y);
        },
        onUpdateVisitedHistory: (c, u, isReload) {
          if (u.toString().contains('pushed') && !history.isCompleted) {
            history.complete(u);
          }
        },
        onConsoleMessage: (c, m) {
          if (m.message.contains('forge-console') && !console.isCompleted) {
            console.complete(m.message);
          }
        },
      ),
    );
    final controller = await _wait(created.future);
    final loadedUrl = await _wait(loaded.future);
    _check('same.onLoadStop', loadedUrl != null, loadedUrl);
    if (controller == null) return;

    final args = await _wait(echoArgs.future);
    _check(
      'same.bridge.jsToDart',
      args != null && args.isNotEmpty && args.first is Map,
      args,
    );
    await Future<void>.delayed(const Duration(milliseconds: 300));
    final reply = await controller.evaluateJavascript(
      source: 'JSON.stringify(window.__echoReply)',
    );
    _check(
      'same.bridge.typedReply',
      reply is String && reply.contains('"n":2811') && reply.contains('"two"'),
      reply,
    );

    final sum = await controller.evaluateJavascript(source: '1 + 2');
    _check('same.evaluateJavascript', sum == 3, sum);
    // callAsyncJavaScript is not a Web capability; it must fail with
    // UnimplementedError instead of hanging or returning a wrong value.
    Object? asyncError;
    try {
      await controller.callAsyncJavaScript(
        functionBody: 'return a * b;',
        arguments: {'a': 6, 'b': 7},
      );
    } catch (e) {
      asyncError = e;
    }
    _check(
      'same.callAsyncJavaScript.unsupported',
      asyncError is UnimplementedError,
      asyncError,
    );

    await controller.evaluateJavascript(source: 'window.scrollTo(0, 400);');
    final y = await _wait(scrolled.future, 5);
    _check('same.onScrollChanged', y != null, y);

    await controller.evaluateJavascript(
      source: "history.pushState({}, '', 'pushed.html');",
    );
    final pushed = await _wait(history.future, 5);
    _check('same.onUpdateVisitedHistory', pushed != null, pushed);
    final current = await controller.getUrl();
    _check(
      'same.getUrl',
      current.toString().endsWith('/diag/pushed.html'),
      current,
    );

    await controller.evaluateJavascript(
      source: "console.log('forge-console 2811');",
    );
    final message = await _wait(console.future, 5);
    _check('same.onConsoleMessage', message != null, message);
  }

  Future<void> _crossOrigin(WebUri url) async {
    final created = Completer<InAppWebViewController>();
    final loaded = Completer<bool>();
    await _show(
      InAppWebView(
        key: UniqueKey(),
        initialUrlRequest: URLRequest(url: url),
        onWebViewCreated: created.complete,
        onLoadStop: (c, u) {
          // The browser hides a cross-origin location, so the URL is null.
          if (!loaded.isCompleted) loaded.complete(true);
        },
      ),
    );
    final controller = await _wait(created.future);
    final fired = await _wait(loaded.future);
    _check('cross.onLoadStop', fired == true, fired);
    if (controller == null) return;
    // The browser blocks access to a cross-origin document. The plugin must
    // fail closed (null or an error) instead of throwing into the app.
    Object? value;
    Object? error;
    try {
      value = await controller.evaluateJavascript(source: 'document.title');
    } catch (e) {
      error = e;
    }
    _check(
      'cross.evaluateJavascript.failsClosed',
      value == null,
      'value=$value error=$error',
    );
    // Documented contract: a cross-origin location is null, never stale
    // initial data (docs/project-overview.md).
    final current = await controller.getUrl();
    _check('cross.getUrl.null', current == null, current);
  }

  // #2792: HTML from initialData/loadData goes into srcdoc, so the document
  // is same-origin with the app unless the sandbox leaves out
  // allow-same-origin. A data: URI made it opaque and every contentWindow
  // feature failed.
  Future<void> _loadData(WebUri sameUrl) async {
    const html =
        '<!DOCTYPE html><html><body><p id="d">forge-2792</p></body></html>';
    final created = Completer<InAppWebViewController>();
    // onLoadStop URLs in order; nextLoad() waits for the next one.
    final pendingLoads = <WebUri?>[];
    Completer<WebUri?>? loadWaiter;
    void onLoad(WebUri? url) {
      final waiter = loadWaiter;
      loadWaiter = null;
      waiter != null ? waiter.complete(url) : pendingLoads.add(url);
    }

    Future<WebUri?> nextLoad() {
      if (pendingLoads.isNotEmpty) {
        return Future.value(pendingLoads.removeAt(0));
      }
      return (loadWaiter = Completer<WebUri?>()).future;
    }

    final console = Completer<String>();
    await _show(
      InAppWebView(
        key: UniqueKey(),
        initialData: InAppWebViewInitialData(data: html),
        onWebViewCreated: created.complete,
        onLoadStop: (c, u) => onLoad(u),
        onConsoleMessage: (c, m) {
          if (m.message.contains('forge-console 2792') &&
              !console.isCompleted) {
            console.complete(m.message);
          }
        },
      ),
    );
    final controller = await _wait(created.future);
    final firstLoad = await _wait(nextLoad());
    _check('loadData.onLoadStop', firstLoad != null, firstLoad);
    if (controller == null) return;

    final text = await controller.evaluateJavascript(
      source: "document.getElementById('d').textContent",
    );
    _check('loadData.evaluateJavascript', text == 'forge-2792', text);
    await controller.evaluateJavascript(
      source: "console.log('forge-console 2792');",
    );
    final message = await _wait(console.future, 5);
    _check('loadData.onConsoleMessage', message != null, message);
    final url = await controller.getUrl();
    _check('loadData.getUrl', url.toString() == 'about:srcdoc', url);

    await controller.evaluateJavascript(source: 'window.__forge2792 = 1;');
    await controller.reload();
    final reloaded = await _wait(nextLoad());
    final afterReload = await controller.evaluateJavascript(
      source:
          "typeof window.__forge2792 + ':' + "
          "document.getElementById('d').textContent",
    );
    _check(
      'loadData.reload',
      reloaded != null && afterReload == 'undefined:forge-2792',
      'url=$reloaded value=$afterReload',
    );

    // A URL load after loadData must replace the srcdoc document.
    await controller.loadUrl(urlRequest: URLRequest(url: sameUrl));
    final urlLoad = await _wait(nextLoad());
    final path = await controller.evaluateJavascript(
      source: 'location.pathname',
    );
    final srcdocLeft = _evalString(
      "String(document.querySelector('iframe[srcdoc]') !== null)",
    );
    _check(
      'loadData.thenLoadUrl',
      path == '/diag/same.html' && srcdocLeft == 'false',
      'url=$urlLoad path=$path srcdocLeft=$srcdocLeft',
    );

    // Without allow-same-origin the document keeps an opaque origin.
    final isolatedCreated = Completer<InAppWebViewController>();
    final isolatedLoaded = Completer<void>();
    await _show(
      InAppWebView(
        key: UniqueKey(),
        initialData: InAppWebViewInitialData(data: html),
        initialSettings: InAppWebViewSettings(
          iframeSandbox: {Sandbox.ALLOW_SCRIPTS},
        ),
        onWebViewCreated: isolatedCreated.complete,
        onLoadStop: (c, u) {
          if (!isolatedLoaded.isCompleted) isolatedLoaded.complete();
        },
      ),
    );
    final isolated = await _wait(isolatedCreated.future);
    await _wait(isolatedLoaded.future);
    Object? isolatedValue;
    Object? isolatedError;
    try {
      isolatedValue = await isolated?.evaluateJavascript(
        source: "document.getElementById('d').textContent",
      );
    } catch (e) {
      isolatedError = e;
    }
    _check(
      'loadData.sandboxIsolated',
      isolated != null && isolatedValue == null,
      'value=$isolatedValue error=$isolatedError',
    );
  }

  Future<void> _sandbox(WebUri url) async {
    for (final entry in {
      'allowAll': Sandbox.ALLOW_ALL,
      'allowNone': Sandbox.ALLOW_NONE,
    }.entries) {
      final loaded = Completer<void>();
      await _show(
        InAppWebView(
          key: UniqueKey(),
          initialUrlRequest: URLRequest(url: url),
          initialSettings: InAppWebViewSettings(
            iframeSandbox: entry.value.toSet(),
          ),
          onLoadStop: (c, u) {
            if (!loaded.isCompleted) loaded.complete();
          },
        ),
      );
      await _wait(loaded.future);
      final attr = _evalString(
        "(function(){var f=document.querySelectorAll('iframe');"
        "if(!f.length)return 'no-iframe';var a=f[f.length-1].getAttribute('sandbox');"
        "return a===null?'absent':JSON.stringify(a);})()",
      );
      final ok = entry.key == 'allowAll' ? attr == 'absent' : attr == '""';
      _check('sandbox.${entry.key}', ok, attr);
    }
  }

  Future<void> _headlessTransfer(WebUri url) async {
    await _show(const SizedBox.shrink());
    final headlessLoaded = Completer<void>();
    final headless = HeadlessInAppWebView(
      initialUrlRequest: URLRequest(url: url),
      onLoadStop: (c, u) {
        if (!headlessLoaded.isCompleted) headlessLoaded.complete();
      },
    );
    await headless.run();
    await _wait(headlessLoaded.future);
    final headlessController = headless.webViewController;
    await headlessController?.evaluateJavascript(
      source: 'window.__forgeTransfer = 2955;',
    );

    final created = Completer<InAppWebViewController>();
    await _show(
      InAppWebView(
        key: UniqueKey(),
        headlessWebView: headless,
        onWebViewCreated: created.complete,
      ),
    );
    final controller = await _wait(created.future);
    _check('headless.transferCreated', controller != null);
    await Future<void>.delayed(const Duration(seconds: 1));
    final path = await controller?.evaluateJavascript(
      source: 'location.pathname',
    );
    _check('headless.transferSamePage', path == '/diag/same.html', path);
    // A browser reloads an iframe that moves to another parent, so page
    // state is not expected to survive the transfer. Informational only.
    final mark = await controller?.evaluateJavascript(
      source: 'window.__forgeTransfer',
    );
    debugPrint('FORGE_WEB_INFO headless.stateAfterTransfer=$mark');
    final iframes = _evalString(
      "String(document.querySelectorAll('iframe').length)",
    );
    _check('headless.singleIframe', iframes == '1', iframes);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Column(
        children: [
          SizedBox(height: 300, child: _view),
          Expanded(
            child: ListView(
              children: [
                for (final line in _lines)
                  Text(line, style: const TextStyle(fontSize: 12)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

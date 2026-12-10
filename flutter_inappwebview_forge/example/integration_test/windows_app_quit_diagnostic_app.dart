import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_inappwebview_forge/flutter_inappwebview_forge.dart';

import 'windows_diagnostic_util.dart';

// Windows check for #2884 and #2957: quitting the application with WebViews
// still alive must not crash. This is an app entry point, not a test: the
// harness cannot observe its own process exit. It mounts two inline
// WebViews, a KeepAlive WebView that is no longer in the tree, and a running
// HeadlessInAppWebView, waits for them to load, then closes the runner
// window the way the title-bar button does.
//
// tool/run_windows_diagnostics.ps1 builds it in release mode, runs it several
// times and reads the process exit code (0 is a clean quit; 0xC0000005,
// 0xC000041D and similar are the crashes from #2884/#2957). Progress is
// appended to the file named by FORGE_DIAG_OUT, because a release Windows app
// has no console.

final _out = Platform.environment['FORGE_DIAG_OUT'];

void _log(String line) {
  final out = _out;
  if (out == null) return;
  File(out).writeAsStringSync('$line\n', mode: FileMode.append, flush: true);
}

const _page = '<html><body><p>quit</p></body></html>';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runZonedGuarded(() => runApp(const _QuitApp()), (error, stack) {
    _log('dart-error $error');
  });
}

class _QuitApp extends StatefulWidget {
  const _QuitApp();

  @override
  State<_QuitApp> createState() => _QuitAppState();
}

class _QuitAppState extends State<_QuitApp> {
  final _keepAlive = InAppWebViewKeepAlive();
  final _loaded = <String>{};
  var _showKeepAlive = true;
  HeadlessInAppWebView? _headless;

  @override
  void initState() {
    super.initState();
    _log('start');
    _headless = HeadlessInAppWebView(
      initialData: InAppWebViewInitialData(data: _page),
      onLoadStop: (c, url) => _onLoaded('headless'),
    );
    unawaited(_headless!.run());
  }

  void _onLoaded(String name) {
    if (!_loaded.add(name)) return;
    _log('loaded $name');
    if (name == 'keepalive') {
      // Leave the KeepAlive WebView alive outside the widget tree.
      setState(() => _showKeepAlive = false);
    }
    if (_loaded.length == 4) unawaited(_quit());
  }

  Future<void> _quit() async {
    await Future<void>.delayed(const Duration(seconds: 2));
    final runner = flutterRunnerWindow();
    _log('quit runner=${runner != null}');
    if (runner != null) postClose(runner.hwnd);
  }

  Widget _webView(String name, {InAppWebViewKeepAlive? keepAlive}) => Expanded(
    child: InAppWebView(
      keepAlive: keepAlive,
      initialData: InAppWebViewInitialData(data: _page),
      onLoadStop: (c, url) => _onLoaded(name),
    ),
  );

  @override
  Widget build(BuildContext context) => MaterialApp(
    home: Scaffold(
      body: Row(
        children: [
          _webView('inline-1'),
          _webView('inline-2'),
          if (_showKeepAlive) _webView('keepalive', keepAlive: _keepAlive),
        ],
      ),
    ),
  );
}

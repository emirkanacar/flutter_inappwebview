import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_inappwebview_forge/flutter_inappwebview_forge.dart';
import 'package:integration_test/integration_test.dart';

const _runDiagnostic = bool.fromEnvironment(
  'RUN_APPLE_JSON_HANDLER_RESULT_DIAGNOSTIC',
);

// Opt-in runtime check for pre-encoded JSON handler results (#2948) on iOS
// and macOS. Valid JSON text resolves as a value; invalid or injected text
// rejects the callHandler promise and never runs as page code.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  final skip = !_runDiagnostic || !(Platform.isIOS || Platform.isMacOS);

  testWidgets('Apple #2948 pre-encoded JSON handler results', (tester) async {
    final created = Completer<InAppWebViewController>();
    var loaded = false;
    const tricky = 'q"uo\'te   </script> \\ end';
    final bigArray = jsonEncode(List<int>.generate(200000, (i) => i));

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: InAppWebView(
            initialData: InAppWebViewInitialData(
              data: '<!doctype html><html><body>json</body></html>',
              baseUrl: WebUri('https://example.com/'),
            ),
            onWebViewCreated: (controller) {
              final handlers = <String, Object? Function()>{
                'valid': () =>
                    const JavaScriptHandlerJsonResult('{"a":1,"b":[2]}'),
                'invalid': () => const JavaScriptHandlerJsonResult('{a:1}'),
                'inject': () => const JavaScriptHandlerJsonResult(
                  '1); window.pwned = true; (1',
                ),
                'big': () => JavaScriptHandlerJsonResult(bigArray),
                'map': () => {'s': tricky, 'n': 1},
                'nullValue': () => null,
                'nullJson': () => const JavaScriptHandlerJsonResult('null'),
                'throws': () => throw StateError('boom \\ "x"\nline'),
              };
              handlers.forEach((name, body) {
                controller.addJavaScriptHandler(
                  handlerName: name,
                  callback: (_) => body(),
                );
              });
              created.complete(controller);
            },
            onLoadStop: (_, __) => loaded = true,
          ),
        ),
      ),
    );

    final controller = await created.future;
    for (var i = 0; i < 100 && !loaded; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(loaded, isTrue, reason: 'page did not load');

    Future<Map<String, dynamic>> call(String name) async {
      final result = await controller.callAsyncJavaScript(
        functionBody:
            '''
          try {
            const v = await window.flutter_inappwebview.callHandler('$name');
            return JSON.stringify({ok: true, v: v,
              len: Array.isArray(v) ? v.length : null});
          } catch (e) {
            return JSON.stringify({ok: false, e: String(e && e.name || e)});
          }
        ''',
      );
      expect(result?.error, isNull, reason: '$name: ${result?.error}');
      return jsonDecode(result!.value as String) as Map<String, dynamic>;
    }

    final valid = await call('valid');
    expect(valid['ok'], isTrue);
    expect(valid['v'], {
      'a': 1,
      'b': [2],
    });

    final invalid = await call('invalid');
    expect(invalid['ok'], isFalse, reason: 'invalid JSON must reject');
    expect(invalid['e'], 'SyntaxError');

    final inject = await call('inject');
    expect(inject['ok'], isFalse, reason: 'injection text must reject');
    final pwned = await controller.evaluateJavascript(
      source: 'window.pwned === true',
    );
    expect(pwned, isFalse);

    final stopwatch = Stopwatch()..start();
    final big = await call('big');
    stopwatch.stop();
    expect(big['ok'], isTrue);
    expect(big['len'], 200000);
    debugPrint('APPLE_2948 big array ms=${stopwatch.elapsedMilliseconds}');

    final map = await call('map');
    expect(map['ok'], isTrue);
    expect(map['v'], {'s': tricky, 'n': 1});

    expect((await call('nullValue'))['v'], isNull);
    expect((await call('nullJson'))['v'], isNull);
    expect((await call('nullJson'))['ok'], isTrue);

    final throws = await call('throws');
    expect(throws['ok'], isFalse, reason: 'a throwing handler must reject');

    debugPrint('APPLE_2948 PASS');
  }, skip: skip);
}

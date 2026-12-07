import 'dart:io';

import 'package:flutter_inappwebview_forge_web/web/iframe_data_source.dart';
import 'package:flutter_test/flutter_test.dart';

// Regression for upstream #2792: loadData and initialData put HTML in a
// data: URI. A data: document has an opaque origin, so evaluateJavascript,
// onConsoleMessage, goBack and the other contentWindow features silently
// failed. HTML now goes into srcdoc, whose origin follows the iframe sandbox.

File _sourceFile(String relativePath) {
  final candidates = [
    File(relativePath),
    File('flutter_inappwebview_forge_web/$relativePath'),
  ];
  return candidates.firstWhere((file) => file.existsSync());
}

String _method(String source, String signature) {
  final start = source.indexOf(signature);
  expect(start, isNonNegative, reason: 'missing $signature');
  final end = source.indexOf('\n  }\n', start);
  return source.substring(start, end);
}

void main() {
  group('iframeDataSource', () {
    test('HTML goes into srcdoc unchanged', () {
      const html = '<p>a &amp; b</p><script>console.log(1)</script>';
      final source = iframeDataSource(data: html, mimeType: 'text/html');
      expect(source.srcdoc, html);
      expect(source.src, isNull);
    });

    test('HTML mime type parameters and case are ignored', () {
      for (final mimeType in [
        'TEXT/HTML',
        'text/html; charset=utf-8',
        ' text/html ',
      ]) {
        expect(
          iframeDataSource(data: 'x', mimeType: mimeType).srcdoc,
          'x',
          reason: mimeType,
        );
      }
    });

    test('other mime types keep a data: URI', () {
      final source = iframeDataSource(
        data: '{"a": 1}',
        mimeType: 'application/json',
      );
      expect(source.srcdoc, isNull);
      expect(
        source.src,
        'data:application/json,${Uri.encodeComponent('{"a": 1}')}',
      );
    });
  });

  test('the web view uses srcdoc and clears it for URL loads', () {
    final source = _sourceFile(
      'lib/web/in_app_web_view_web_element.dart',
    ).readAsStringSync();

    final loadData = _method(source, 'Future<void> loadData({');
    expect(loadData, contains('iframeDataSource('));
    expect(loadData, isNot(contains("'data:\$mimeType")));

    for (final signature in [
      'Future<void> loadUrl({',
      'Future<void> loadFile({',
    ]) {
      final body = _method(source, signature);
      expect(body, isNot(contains('iframe.src =')), reason: signature);
      expect(body, contains('_setIFrameSrc('), reason: signature);
    }
    final setSrc = _method(source, 'void _setIFrameSrc(');
    expect(setSrc, contains("removeAttribute('srcdoc')"));

    // A sandboxed srcdoc document cannot always be reloaded through its
    // location, and iframe.src is not its URL.
    expect(_method(source, 'Future<void> reload()'), contains('srcdoc'));
    expect(
      _method(source, 'Future<String?> getOriginalUrl()'),
      contains('_iframeSourceUrl()'),
    );
    expect(
      _method(source, 'Future<String?> getUrl()'),
      contains('_iframeSourceUrl()'),
    );
  });
}

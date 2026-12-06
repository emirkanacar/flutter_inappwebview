import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

File _sourceFile(String relativePath) {
  final candidates = [
    File(relativePath),
    File('flutter_inappwebview_forge_macos/$relativePath'),
  ];
  return candidates.firstWhere((file) => file.existsSync());
}

void main() {
  test('macOS completes pending callAsyncJavaScript when navigation starts', () {
    final source = _sourceFile(
      'macos/flutter_inappwebview_forge_macos/Sources/'
      'flutter_inappwebview_forge_macos/InAppWebView/InAppWebView.swift',
    ).readAsStringSync();

    // A navigation drops the page's pending calls; WebKit then reports
    // "Completion handler for function call is no longer reachable". Like
    // iOS, macOS must complete them first with a stable error.
    expect(
      source,
      contains(
        'finishPendingAsyncJavaScriptCalls(error: "WebView navigation started")',
      ),
    );
    expect(
      source,
      contains('finishPendingAsyncJavaScriptCalls(error: "WebView disposed")'),
    );
    final start = source.indexOf('didStartProvisionalNavigation navigation');
    expect(start, isNonNegative);
    final body = source.substring(start, source.indexOf('\n    }\n', start));
    expect(body, contains('finishPendingAsyncJavaScriptCallsOnNavigation()'));
    final navigation = source.indexOf(
      'private func finishPendingAsyncJavaScriptCallsOnNavigation()',
    );
    expect(navigation, isNonNegative);
    expect(
      source.substring(navigation, navigation + 200),
      contains('guard lifecycle.acceptsCallbacks else { return }'),
    );
  });
}

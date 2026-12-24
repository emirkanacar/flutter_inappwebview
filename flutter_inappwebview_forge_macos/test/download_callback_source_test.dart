import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('native downloads are answered when the WebView is already gone', () {
    const path =
        'macos/flutter_inappwebview_forge_macos/Sources/'
        'flutter_inappwebview_forge_macos/InAppWebView/InAppWebView.swift';
    final source = [
      File(path),
      File('flutter_inappwebview_forge_macos/$path'),
    ].firstWhere((file) => file.existsSync()).readAsStringSync();
    final start = source.indexOf('private func handleNativeDownload(');
    final end = source.indexOf('private func completeNativeDownload(');
    expect(start, isNonNegative);
    expect(end, greaterThan(start));
    final body = source.substring(start, end);

    expect(body, isNot(contains('self?.completeNativeDownload(')));
    // Both the default behaviour and the Dart reply need the fallback.
    expect(
      RegExp(
        r'guard let self = self else \{\s*'
        r'download\.delegate = nil\s*'
        r'completionHandler\(nil\)\s*'
        r'return( false)?\s*\}',
      ).allMatches(body),
      hasLength(2),
    );
  });
}

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

File _sourceFile(String relativePath) {
  final candidates = [
    File(relativePath),
    File('flutter_inappwebview_forge_macos/$relativePath'),
  ];
  return candidates.firstWhere((file) => file.existsSync());
}

const _sources =
    'macos/flutter_inappwebview_forge_macos/Sources/flutter_inappwebview_forge_macos';

// Upstream PR #2671: `WKWebsiteDataStore.nonPersistent()` returns a new store
// on every call, so `ProxyController.setProxyOverride` never reached incognito
// or container WebViews, and a WebView's own `proxySettings` was lost when
// `sharedCookiesEnabled` replaced the data store afterwards.
void main() {
  test('macOS proxy override is kept and applied to new data stores', () {
    final proxyManager = _sourceFile(
      '$_sources/ProxyManager.swift',
    ).readAsStringSync();

    expect(
      proxyManager,
      isNot(contains('WKWebsiteDataStore.nonPersistent().proxyConfigurations')),
    );
    expect(
      proxyManager,
      contains('static var overrideProxyConfigurations: [ProxyConfiguration]?'),
    );
    expect(
      proxyManager,
      contains(
        'ProxyManager.overrideProxyConfigurations = proxyConfigurations',
      ),
    );
    expect(
      proxyManager,
      contains('ProxyManager.overrideProxyConfigurations = nil'),
    );
    expect(
      proxyManager,
      contains('static func applyProxy(settings proxySettingsMap'),
    );
  });

  test('macOS WebView applies proxy after its data store is final', () {
    final webView = _sourceFile(
      '$_sources/InAppWebView/InAppWebView.swift',
    ).readAsStringSync();

    final apply = webView.indexOf(
      'ProxyManager.applyProxy(settings: settings.proxySettings',
    );
    final incognito = webView.indexOf('if settings.incognito {');
    final sharedCookies = webView.indexOf('if settings.sharedCookiesEnabled {');
    expect(apply, isNonNegative);
    expect(incognito, isNonNegative);
    expect(sharedCookies, isNonNegative);
    expect(apply, greaterThan(incognito));
    expect(apply, greaterThan(sharedCookies));
    expect('ProxyManager.applyProxy('.allMatches(webView).length, 1);
    final guard = webView.lastIndexOf('if #available(macOS 14.0, *) {', apply);
    expect(guard, greaterThan(sharedCookies));
  });
}

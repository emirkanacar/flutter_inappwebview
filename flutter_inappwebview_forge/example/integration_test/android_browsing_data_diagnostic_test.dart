import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_inappwebview_forge/flutter_inappwebview_forge.dart';
import 'package:integration_test/integration_test.dart';

// Opt-in physical-device diagnostics for the Android browsing data deletion
// APIs (WebStorageCompat.deleteBrowsingData / deleteBrowsingDataForSite) and
// Profile.warmUpRendererProcess. Results must match the provider's feature
// flags: supported providers delete the data or start a renderer, others
// reply false/null. The warm-up test holds for a few seconds around the call
// so a host-side `adb shell ps -A | grep sandboxed_process` loop can see the
// renderer start before any web view exists.
const _skip = !bool.fromEnvironment('RUN_ANDROID_BROWSING_DATA_DIAGNOSTIC');

const _blankPage = '<!doctype html><html><body>diagnostic</body></html>';

Future<InAppWebViewController> _pumpWebView(
  WidgetTester tester, {
  required String baseUrl,
}) async {
  final controllerCompleter = Completer<InAppWebViewController>();
  var loaded = false;
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: InAppWebView(
          initialData: InAppWebViewInitialData(
            data: _blankPage,
            baseUrl: WebUri(baseUrl),
          ),
          onWebViewCreated: controllerCompleter.complete,
          onLoadStop: (controller, url) => loaded = true,
        ),
      ),
    ),
  );
  final controller = await controllerCompleter.future;
  for (var attempt = 0; attempt < 100 && !loaded; attempt++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
  expect(loaded, isTrue, reason: 'page did not load');
  return controller;
}

Future<Set<String>> _cookieNames(String url) async {
  final cookies = await CookieManager.instance().getCookies(url: WebUri(url));
  return cookies.map((cookie) => cookie.name).toSet();
}

Future<void> _setCookie(String url, String name) async {
  expect(
    await CookieManager.instance().setCookie(
      url: WebUri(url),
      name: name,
      value: '1',
      expiresDate: DateTime.now()
          .add(const Duration(days: 1))
          .millisecondsSinceEpoch,
    ),
    isTrue,
  );
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  final cookieManager = CookieManager.instance();
  final storage = WebStorageManager.instance();

  testWidgets(
    'Android deleteBrowsingDataForSite removes only the site and subdomains',
    (WidgetTester tester) async {
      const target = 'https://www.example.com/';
      const targetSubdomain = 'https://sub.example.com/';
      const other = 'https://www.example.org/';
      await cookieManager.deleteAllCookies();

      final controller = await _pumpWebView(tester, baseUrl: target);
      await controller.evaluateJavascript(
        source: "localStorage.setItem('forge-site', 'kept?');",
      );
      for (final url in [target, targetSubdomain, other]) {
        await _setCookie(url, 'site');
      }
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 500));

      final deleted = await storage.deleteBrowsingDataForSite(
        site: 'https://www.example.com/path',
      );
      // DELETE_BROWSING_DATA has no Dart WebViewFeature constant; a null
      // reply means the provider lacks it, and then nothing may be deleted.
      debugPrint('Android deleteBrowsingDataForSite deleted=$deleted');
      if (deleted == null) {
        expect(deleted, isNull);
        expect(await _cookieNames(target), {'site'});
        await cookieManager.deleteAllCookies();
        return;
      }
      expect(deleted, 'example.com');
      expect(await _cookieNames(target), isEmpty);
      expect(await _cookieNames(targetSubdomain), isEmpty);
      expect(await _cookieNames(other), {'site'});

      final reloaded = await _pumpWebView(tester, baseUrl: target);
      expect(
        await reloaded.evaluateJavascript(
          source: "localStorage.getItem('forge-site');",
        ),
        isNull,
      );
      await tester.pumpWidget(const SizedBox.shrink());
      await cookieManager.deleteAllCookies();
    },
    skip: _skip || !Platform.isAndroid,
    timeout: const Timeout(Duration(minutes: 2)),
  );

  testWidgets(
    'Android deleteBrowsingData clears cookies and storage of every site',
    (WidgetTester tester) async {
      const first = 'https://www.example.com/';
      const second = 'https://www.example.org/';
      await cookieManager.deleteAllCookies();

      final controller = await _pumpWebView(tester, baseUrl: second);
      await controller.evaluateJavascript(
        source: "localStorage.setItem('forge-all', 'present');",
      );
      await _setCookie(first, 'all');
      await _setCookie(second, 'all');
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 500));

      final result = await storage.deleteBrowsingData().timeout(
        const Duration(seconds: 20),
      );
      debugPrint('Android deleteBrowsingData result=$result');
      if (!result) {
        expect(await _cookieNames(first), {'all'});
        await cookieManager.deleteAllCookies();
        return;
      }
      expect(await _cookieNames(first), isEmpty);
      expect(await _cookieNames(second), isEmpty);
      final reloaded = await _pumpWebView(tester, baseUrl: second);
      expect(
        await reloaded.evaluateJavascript(
          source: "localStorage.getItem('forge-all');",
        ),
        isNull,
      );
      await tester.pumpWidget(const SizedBox.shrink());
    },
    skip: _skip || !Platform.isAndroid,
    timeout: const Timeout(Duration(minutes: 2)),
  );

  testWidgets(
    'Android warmUpRendererProcess matches the provider feature flag',
    (WidgetTester tester) async {
      final supported = await WebViewFeature.isFeatureSupported(
        WebViewFeature.WARM_UP_RENDERER_PROCESS,
      );
      final containerId =
          'forge-warmup-${DateTime.now().microsecondsSinceEpoch}';
      final containers = ContainerController.instance();
      debugPrint('FORGE_WARMUP_BEFORE supported=$supported');
      await Future<void>.delayed(const Duration(seconds: 4));
      final warmed = await containers.warmUpRendererProcess(
        containerId: containerId,
      );
      debugPrint('FORGE_WARMUP_CALLED result=$warmed');
      await Future<void>.delayed(const Duration(seconds: 4));
      debugPrint('FORGE_WARMUP_AFTER');
      expect(warmed, supported);
      expect(await containers.warmUpRendererProcess(containerId: ''), isFalse);
      if (await containers.hasContainer(containerId)) {
        await containers.deleteContainer(containerId);
      }
    },
    skip: _skip || !Platform.isAndroid,
    timeout: const Timeout(Duration(minutes: 1)),
  );
}

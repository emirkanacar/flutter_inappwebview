import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_inappwebview_forge/flutter_inappwebview_forge.dart';
import 'package:integration_test/integration_test.dart';

// Opt-in physical-device diagnostics for iOS settings and website-data
// records (tests shared with macOS also run with `-d macos`): removeDataModifiedSince timestamp unit, site-scoped browsing data
// deletion, cookie policy, Lockdown Mode, writingToolsBehavior and
// obscuredContentInsets parsing, enableNativePromptDialog (PR #2901),
// JavaScript dialogs answered after the web view is removed (PR #2943), and
// content blockers failing closed (PR #2928; needs network to example.org).
const _runDiagnostic = bool.fromEnvironment('RUN_IOS_SETTINGS_DATA_DIAGNOSTIC');
const _skip = !_runDiagnostic;

const _blankPage = '<!doctype html><html><body>diagnostic</body></html>';

// Tests that also apply to macOS run there with the same opt-in define.
// _iosMajorVersion gates use iOS numbers; on macOS 26+ every gate passes.
final _isApple = Platform.isIOS || Platform.isMacOS;

int _iosMajorVersion() {
  final match = RegExp(r'(\d+)\.').firstMatch(Platform.operatingSystemVersion);
  return int.tryParse(match?.group(1) ?? '') ?? 0;
}

Future<void> _pumpUntil(
  WidgetTester tester,
  bool Function() condition, {
  required String reason,
  int attempts = 100,
}) async {
  for (var attempt = 0; attempt < attempts && !condition(); attempt++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
  expect(condition(), isTrue, reason: reason);
}

/// Pumps a single web view and returns its controller after the first load.
Future<InAppWebViewController> _pumpWebView(
  WidgetTester tester, {
  required String baseUrl,
  String data = _blankPage,
  InAppWebViewSettings? settings,
  Key? key,
  Future<JsPromptResponse?> Function(
    InAppWebViewController controller,
    JsPromptRequest request,
  )?
  onJsPrompt,
}) async {
  final controllerCompleter = Completer<InAppWebViewController>();
  var loaded = false;
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: InAppWebView(
          key: key,
          initialData: InAppWebViewInitialData(
            data: data,
            baseUrl: WebUri(baseUrl),
          ),
          initialSettings: settings,
          onWebViewCreated: controllerCompleter.complete,
          onLoadStop: (controller, url) => loaded = true,
          onJsPrompt: onJsPrompt,
        ),
      ),
    ),
  );
  final controller = await controllerCompleter.future;
  await _pumpUntil(tester, () => loaded, reason: 'page did not load');
  return controller;
}

Future<Set<String>> _cookieNames(String url) async {
  final cookies = await CookieManager.instance().getCookies(url: WebUri(url));
  return cookies.map((cookie) => cookie.name).toSet();
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  final cookieManager = CookieManager.instance();
  final storage = WebStorageManager.instance();

  testWidgets(
    'iOS removeDataModifiedSince keeps older data and removes newer data',
    (WidgetTester tester) async {
      const url = 'https://modified-since.example.com/';
      await cookieManager.deleteAllCookies();
      expect(
        await cookieManager.setCookie(
          url: WebUri(url),
          name: 'older',
          value: '1',
          expiresDate: DateTime.now()
              .add(const Duration(days: 1))
              .millisecondsSinceEpoch,
        ),
        isTrue,
      );
      await tester.pump(const Duration(seconds: 3));
      final cutoff = DateTime.now();
      await tester.pump(const Duration(seconds: 2));
      expect(
        await cookieManager.setCookie(
          url: WebUri(url),
          name: 'newer',
          value: '2',
          expiresDate: DateTime.now()
              .add(const Duration(days: 1))
              .millisecondsSinceEpoch,
        ),
        isTrue,
      );
      expect(await _cookieNames(url), {'older', 'newer'});

      await storage.removeDataModifiedSince(
        dataTypes: {WebsiteDataType.WKWebsiteDataTypeCookies},
        date: cutoff,
      );
      final remaining = await _cookieNames(url);
      debugPrint('iOS removeDataModifiedSince remaining=$remaining');
      expect(remaining, {'older'});
      await cookieManager.deleteAllCookies();
    },
    skip: _skip || !_isApple,
    timeout: const Timeout(Duration(minutes: 2)),
  );

  testWidgets(
    'iOS deleteBrowsingDataForSite removes only the site and its subdomains',
    (WidgetTester tester) async {
      const target = 'https://www.example.com/';
      const targetSubdomain = 'https://sub.example.com/';
      const other = 'https://www.example.org/';
      await cookieManager.deleteAllCookies();

      // Give the target site cookies and local storage, the other site a
      // cookie only.
      final controller = await _pumpWebView(tester, baseUrl: target);
      await controller.evaluateJavascript(
        source: "localStorage.setItem('forge-site', 'kept?');",
      );
      for (final url in [target, targetSubdomain, other]) {
        expect(
          await cookieManager.setCookie(
            url: WebUri(url),
            name: 'site',
            value: '1',
            expiresDate: DateTime.now()
                .add(const Duration(days: 1))
                .millisecondsSinceEpoch,
          ),
          isTrue,
        );
      }
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 500));

      final before = await storage.fetchDataRecords(
        dataTypes: WebsiteDataType.ALL,
      );
      debugPrint(
        'iOS deleteBrowsingDataForSite before='
        '${before.map((record) => record.displayName).toList()}',
      );

      final deleted = await storage.deleteBrowsingDataForSite(
        site: 'https://www.example.com/path',
      );
      final after = await storage.fetchDataRecords(
        dataTypes: WebsiteDataType.ALL,
      );
      final afterNames = after.map((record) => record.displayName).toSet();
      debugPrint(
        'iOS deleteBrowsingDataForSite deleted=$deleted after=$afterNames',
      );
      expect(deleted, 'example.com');
      expect(afterNames, isNot(contains('example.com')));
      expect(afterNames, contains('example.org'));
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
    skip: _skip || !_isApple,
    timeout: const Timeout(Duration(minutes: 2)),
  );

  testWidgets(
    'iOS cookie policy DISALLOW blocks cookies and ALLOW restores them',
    (WidgetTester tester) async {
      const url = 'https://cookie-policy.example.com/';
      await cookieManager.deleteAllCookies();
      try {
        expect(
          await cookieManager.setCookiePolicy(
            policy: HTTPCookieStorePolicy.DISALLOW,
          ),
          isTrue,
        );
        expect(
          await cookieManager.getCookiePolicy(),
          HTTPCookieStorePolicy.DISALLOW,
        );
        var controller = await _pumpWebView(
          tester,
          baseUrl: url,
          key: const ValueKey('disallow'),
        );
        await controller.evaluateJavascript(
          source: "document.cookie = 'blocked=1; path=/';",
        );
        await tester.pump(const Duration(milliseconds: 500));
        final blockedDocument = await controller.evaluateJavascript(
          source: 'document.cookie',
        );
        final blockedStore = await _cookieNames(url);
        debugPrint(
          'iOS cookie policy DISALLOW document=$blockedDocument '
          'store=$blockedStore',
        );
        expect(blockedDocument, isEmpty);
        expect(blockedStore, isNot(contains('blocked')));

        expect(
          await cookieManager.setCookiePolicy(
            policy: HTTPCookieStorePolicy.ALLOW,
          ),
          isTrue,
        );
        expect(
          await cookieManager.getCookiePolicy(),
          HTTPCookieStorePolicy.ALLOW,
        );
        controller = await _pumpWebView(
          tester,
          baseUrl: url,
          key: const ValueKey('allow'),
        );
        await controller.evaluateJavascript(
          source: "document.cookie = 'allowed=1; path=/';",
        );
        await tester.pump(const Duration(milliseconds: 500));
        final allowedDocument = await controller.evaluateJavascript(
          source: 'document.cookie',
        );
        debugPrint('iOS cookie policy ALLOW document=$allowedDocument');
        expect(allowedDocument, contains('allowed=1'));
      } finally {
        await cookieManager.setCookiePolicy(
          policy: HTTPCookieStorePolicy.ALLOW,
        );
        await tester.pumpWidget(const SizedBox.shrink());
        await cookieManager.deleteAllCookies();
      }
    },
    skip: _skip || !_isApple || _iosMajorVersion() < 17,
    timeout: const Timeout(Duration(minutes: 2)),
  );

  testWidgets(
    'iOS isLockdownModeEnabled true disables WebAssembly, false never freezes',
    (WidgetTester tester) async {
      const url = 'https://lockdown.example.com/';
      const step = Duration(seconds: 15);
      final fresh = await _pumpWebView(
        tester,
        baseUrl: 'https://lockdown-off.example.com/',
        key: const ValueKey('lockdown-off'),
        settings: InAppWebViewSettings(isLockdownModeEnabled: false),
      );
      final freshFuture = fresh.evaluateJavascript(
        source: 'typeof WebAssembly',
      );
      await freshFuture;
      await tester.pumpWidget(const SizedBox.shrink());
      final controllerCompleter = Completer<InAppWebViewController>();
      var loads = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: InAppWebView(
              initialData: InAppWebViewInitialData(
                data: _blankPage,
                baseUrl: WebUri(url),
              ),
              initialSettings: InAppWebViewSettings(
                isLockdownModeEnabled: true,
              ),
              onWebViewCreated: controllerCompleter.complete,
              onLoadStart: (controller, url) =>
                  debugPrint('iOS Lockdown onLoadStart $url'),
              onLoadStop: (controller, url) {
                loads++;
                debugPrint('iOS Lockdown onLoadStop $url loads=$loads');
              },
              onReceivedError: (controller, request, error) => debugPrint(
                'iOS Lockdown error ${request.url} ${error.type} '
                '${error.description}',
              ),
              onWebContentProcessDidTerminate: (controller) =>
                  debugPrint('iOS Lockdown content process terminated'),
            ),
          ),
        ),
      );
      final controller = await controllerCompleter.future.timeout(step);
      debugPrint('iOS Lockdown controller created');
      await _pumpUntil(tester, () => loads >= 1, reason: 'locked load');
      final locked = await controller
          .evaluateJavascript(source: 'typeof WebAssembly')
          .timeout(step);
      debugPrint('iOS Lockdown locked=$locked');

      await controller
          .setSettings(
            settings: InAppWebViewSettings(isLockdownModeEnabled: false),
          )
          .timeout(step);
      debugPrint('iOS Lockdown setSettings done');
      await controller
          .loadData(
            data: _blankPage,
            baseUrl: WebUri('https://lockdown.example.com/next'),
          )
          .timeout(step);
      debugPrint('iOS Lockdown loadData sent');
      await _pumpUntil(tester, () => loads >= 2, reason: 'unlocked load');
      final unlocked = await controller
          .evaluateJavascript(source: 'typeof WebAssembly')
          .timeout(step);
      final freshType = await freshFuture;
      debugPrint(
        'iOS Lockdown fresh=$freshType locked=$locked afterFalse=$unlocked',
      );
      // A `false` setting never freezes the app. On iOS it cannot undo
      // Lockdown Mode on a page that already runs with it (iOS 27 WebKit
      // limitation); macOS assigns `false` and the next navigation unlocks.
      expect(freshType, 'object');
      expect(locked, 'undefined');
      expect(unlocked, Platform.isMacOS ? 'object' : 'undefined');
      await tester.pumpWidget(const SizedBox.shrink());
    },
    skip: _skip || !_isApple || _iosMajorVersion() < 16,
    timeout: const Timeout(Duration(minutes: 2)),
  );

  testWidgets(
    'iOS writingToolsBehavior and obscuredContentInsets round-trip',
    (WidgetTester tester) async {
      // writingToolsBehavior is a WKWebViewConfiguration value, applied only
      // when the web view is created.
      late InAppWebViewController controller;
      InAppWebViewSettings? settings;
      for (final behavior in [
        IOSWritingToolsBehavior.NONE,
        IOSWritingToolsBehavior.LIMITED,
        IOSWritingToolsBehavior.COMPLETE,
        IOSWritingToolsBehavior.DEFAULT,
      ]) {
        controller = await _pumpWebView(
          tester,
          baseUrl: 'https://settings.example.com/',
          key: ValueKey('writing-$behavior'),
          settings: InAppWebViewSettings(writingToolsBehavior: behavior),
        );
        settings = await controller.getSettings();
        debugPrint(
          'iOS writingToolsBehavior set=$behavior '
          'get=${settings?.writingToolsBehavior}',
        );
        expect(settings?.writingToolsBehavior, behavior);
      }

      if (_iosMajorVersion() >= 26) {
        const insets = EdgeInsets.fromLTRB(4, 20, 8, 30);
        await controller.setSettings(
          settings: InAppWebViewSettings(obscuredContentInsets: insets),
        );
        settings = await controller.getSettings();
        debugPrint(
          'iOS obscuredContentInsets get=${settings?.obscuredContentInsets}',
        );
        expect(settings?.obscuredContentInsets, insets);
      }
      await tester.pumpWidget(const SizedBox.shrink());
    },
    skip: _skip || !Platform.isIOS || _iosMajorVersion() < 18,
    timeout: const Timeout(Duration(minutes: 2)),
  );

  testWidgets(
    'macOS obscuredContentInsets round-trip in initial and setSettings',
    (WidgetTester tester) async {
      const initial = EdgeInsets.fromLTRB(2, 10, 6, 12);
      final controller = await _pumpWebView(
        tester,
        baseUrl: 'https://settings.example.com/',
        key: const ValueKey('macos-insets'),
        settings: InAppWebViewSettings(obscuredContentInsets: initial),
      );
      final first = (await controller.getSettings())?.obscuredContentInsets;
      const insets = EdgeInsets.fromLTRB(4, 20, 8, 30);
      await controller.setSettings(
        settings: InAppWebViewSettings(obscuredContentInsets: insets),
      );
      final second = (await controller.getSettings())?.obscuredContentInsets;
      debugPrint('macOS obscuredContentInsets initial=$first set=$second');
      expect(first, initial);
      expect(second, insets);
      await tester.pumpWidget(const SizedBox.shrink());
    },
    skip: _skip || !Platform.isMacOS || _iosMajorVersion() < 26,
    timeout: const Timeout(Duration(minutes: 2)),
  );

  testWidgets(
    'iOS PR #2901 enableNativePromptDialog false cancels unhandled prompts',
    (WidgetTester tester) async {
      var respond = false;
      final controller = await _pumpWebView(
        tester,
        baseUrl: 'https://prompt.example.com/',
        settings: InAppWebViewSettings(enableNativePromptDialog: false),
        onJsPrompt: (controller, request) async {
          if (!respond) {
            return JsPromptResponse(handledByClient: false);
          }
          return JsPromptResponse(
            handledByClient: true,
            action: JsPromptResponseAction.CONFIRM,
            value: 'from-dart',
          );
        },
      );

      Future<Object?> runPrompt() => controller
          .callAsyncJavaScript(
            functionBody:
                "return await new Promise(function(resolve) { "
                "setTimeout(function() { resolve(prompt('q', 'd')); }, 0); });",
          )
          .then((result) => result?.value)
          .timeout(const Duration(seconds: 10));

      final unhandled = await runPrompt();
      respond = true;
      final handled = await runPrompt();
      debugPrint('iOS #2901 unhandled=$unhandled handled=$handled');
      expect(unhandled, isNull);
      expect(handled, 'from-dart');
      await tester.pumpWidget(const SizedBox.shrink());
    },
    skip: _skip || !Platform.isIOS,
    timeout: const Timeout(Duration(minutes: 2)),
  );

  testWidgets(
    'iOS PR #2943 dialogs answered after the web view is removed',
    (WidgetTester tester) async {
      for (final dialog in ['alert', 'confirm', 'prompt']) {
        final controllerCompleter = Completer<InAppWebViewController>();
        final dialogShown = Completer<void>();
        final answerAfterRemoval = Completer<void>();
        var loaded = false;
        var callbackReturned = false;

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: InAppWebView(
                key: ValueKey('dialog-$dialog'),
                initialData: InAppWebViewInitialData(
                  data: _blankPage,
                  baseUrl: WebUri('https://dialog.example.com/'),
                ),
                onWebViewCreated: controllerCompleter.complete,
                onLoadStop: (controller, url) => loaded = true,
                onJsAlert: (controller, request) async {
                  dialogShown.complete();
                  await answerAfterRemoval.future;
                  callbackReturned = true;
                  return JsAlertResponse(
                    handledByClient: true,
                    action: JsAlertResponseAction.CONFIRM,
                  );
                },
                onJsConfirm: (controller, request) async {
                  dialogShown.complete();
                  await answerAfterRemoval.future;
                  callbackReturned = true;
                  return JsConfirmResponse(
                    handledByClient: true,
                    action: JsConfirmResponseAction.CONFIRM,
                  );
                },
                onJsPrompt: (controller, request) async {
                  dialogShown.complete();
                  await answerAfterRemoval.future;
                  callbackReturned = true;
                  return JsPromptResponse(
                    handledByClient: true,
                    action: JsPromptResponseAction.CONFIRM,
                    value: 'late',
                  );
                },
              ),
            ),
          ),
        );
        final controller = await controllerCompleter.future;
        await _pumpUntil(tester, () => loaded, reason: '$dialog page load');
        await controller.evaluateJavascript(
          source: "setTimeout(function() { $dialog('x'); }, 0); true;",
        );
        await _pumpUntil(
          tester,
          () => dialogShown.isCompleted,
          reason: '$dialog callback',
        );

        // Remove the web view while Dart still owes the dialog an answer,
        // then answer it.
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(milliseconds: 500));
        answerAfterRemoval.complete();
        await tester.pump(const Duration(seconds: 1));
        debugPrint(
          'iOS #2943 dialog=$dialog callbackReturned=$callbackReturned',
        );
        expect(callbackReturned, isTrue);
      }
    },
    skip: _skip || !_isApple,
    timeout: const Timeout(Duration(minutes: 2)),
  );
  group('iOS PR #2928 content blockers fail closed', () {
    ContentBlocker block(String pattern) => ContentBlocker(
      trigger: ContentBlockerTrigger(urlFilter: pattern),
      action: ContentBlockerAction(type: ContentBlockerActionType.BLOCK),
    );

    // A blocked no-cors fetch rejects; an allowed one resolves with an opaque
    // response. Needs network access to example.org.
    Future<String?> fetchResult(
      InAppWebViewController controller,
      String path,
    ) async {
      final result = await controller.callAsyncJavaScript(
        functionBody:
            "try { await fetch('https://example.org/' + path + '?t=' + "
            "Date.now(), {mode: 'no-cors', cache: 'no-store'}); "
            "return 'loaded'; } catch (e) { return 'blocked'; }",
        arguments: {'path': path},
      );
      return result?.value as String?;
    }

    testWidgets(
      'rules block, and swapping them while requests run leaves no gap',
      (WidgetTester tester) async {
        final controller = await _pumpWebView(
          tester,
          baseUrl: 'https://example.com/',
          key: const ValueKey('blockers-valid'),
          settings: InAppWebViewSettings(
            contentBlockers: [block('forge-blocked')],
          ),
        );
        final blocked = await fetchResult(controller, 'forge-blocked');
        final allowed = await fetchResult(controller, 'forge-allowed');
        debugPrint('iOS #2928 blocked=$blocked allowed=$allowed');
        expect(allowed, 'loaded', reason: 'network to example.org needed');
        expect(blocked, 'blocked');

        // Fetch the blocked URL in a loop while the rule set is replaced by
        // one that still blocks it. Remove-then-compile let requests through.
        await controller.evaluateJavascript(
          source:
              'window.__forgeLeaks = 0; window.__forgeTries = 0;'
              'window.__forgeLoop = setInterval(function() {'
              '  window.__forgeTries++;'
              "  fetch('https://example.org/forge-blocked?t=' + Math.random(),"
              "        {mode: 'no-cors', cache: 'no-store'})"
              '    .then(function() { window.__forgeLeaks++; }, function() {});'
              '}, 10);',
        );
        await tester.pump(const Duration(milliseconds: 300));
        final nonce = DateTime.now().microsecondsSinceEpoch;
        await controller.setSettings(
          settings: InAppWebViewSettings(
            contentBlockers: [
              block('forge-blocked'),
              block('forge-other-$nonce'),
            ],
          ),
        );
        await tester.pump(const Duration(seconds: 2));
        await controller.evaluateJavascript(
          source: 'clearInterval(window.__forgeLoop);',
        );
        await tester.pump(const Duration(milliseconds: 500));
        final leaks = await controller.evaluateJavascript(
          source: 'window.__forgeLeaks',
        );
        final tries = await controller.evaluateJavascript(
          source: 'window.__forgeTries',
        );
        debugPrint('iOS #2928 swap tries=$tries leaks=$leaks');
        expect(leaks, 0);
        expect(
          await fetchResult(controller, 'forge-other-$nonce'),
          'blocked',
          reason: 'new rules in force',
        );
      },
      skip: _skip || !_isApple,
      timeout: const Timeout(Duration(minutes: 2)),
    );

    testWidgets(
      'invalid rules stop the initial load and cancel navigations',
      (WidgetTester tester) async {
        final controllerCompleter = Completer<InAppWebViewController>();
        var loadStops = 0;
        var loadStarts = 0;
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: InAppWebView(
                key: const ValueKey('blockers-invalid'),
                initialData: InAppWebViewInitialData(
                  data: _blankPage,
                  baseUrl: WebUri('https://example.com/'),
                ),
                initialSettings: InAppWebViewSettings(
                  contentBlockers: [block('[')],
                ),
                onWebViewCreated: controllerCompleter.complete,
                onLoadStart: (controller, url) => loadStarts++,
                onLoadStop: (controller, url) => loadStops++,
              ),
            ),
          ),
        );
        final controller = await controllerCompleter.future.timeout(
          const Duration(seconds: 15),
        );
        await tester.pump(const Duration(seconds: 3));
        debugPrint(
          'iOS #2928 invalid initial starts=$loadStarts stops=$loadStops',
        );
        expect(loadStops, 0, reason: 'initial load must not run');

        await controller.loadData(
          data: _blankPage,
          baseUrl: WebUri('https://example.com/next'),
        );
        await tester.pump(const Duration(seconds: 3));
        debugPrint(
          'iOS #2928 invalid navigation starts=$loadStarts stops=$loadStops',
        );
        expect(loadStops, 0, reason: 'navigation must be cancelled');

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(milliseconds: 300));
      },
      skip: _skip || !_isApple,
      timeout: const Timeout(Duration(minutes: 2)),
    );

    testWidgets(
      'disposing during a compile does not crash',
      (WidgetTester tester) async {
        for (var cycle = 0; cycle < 3; cycle++) {
          final created = Completer<void>();
          final nonce = DateTime.now().microsecondsSinceEpoch;
          await tester.pumpWidget(
            MaterialApp(
              home: Scaffold(
                body: InAppWebView(
                  key: ValueKey('blockers-dispose-$cycle'),
                  initialData: InAppWebViewInitialData(
                    data: _blankPage,
                    baseUrl: WebUri('https://example.com/'),
                  ),
                  // A new, large rule set forces a real compile.
                  initialSettings: InAppWebViewSettings(
                    contentBlockers: [
                      for (var i = 0; i < 2000; i++)
                        block('forge-dispose-$nonce-$i'),
                    ],
                  ),
                  onWebViewCreated: (_) {
                    if (!created.isCompleted) created.complete();
                  },
                ),
              ),
            ),
          );
          await created.future.timeout(const Duration(seconds: 15));
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pump(const Duration(seconds: 1));
          debugPrint('iOS #2928 dispose during compile cycle=$cycle ok');
        }
        // The app is still responsive: a new WebView with valid rules loads.
        final controller = await _pumpWebView(
          tester,
          baseUrl: 'https://example.com/',
          key: const ValueKey('blockers-after-dispose'),
          settings: InAppWebViewSettings(
            contentBlockers: [block('forge-blocked')],
          ),
        );
        expect(await fetchResult(controller, 'forge-blocked'), 'blocked');
      },
      skip: _skip || !_isApple,
      timeout: const Timeout(Duration(minutes: 2)),
    );
  });

  // Manual: double-tap a word in each text box so the edit menu opens. The
  // NONE box must not offer Writing Tools; the COMPLETE box must. Needs
  // Apple Intelligence on the device. Capture the screen while the menus are
  // open (`xcrun devicectl device capture screenshot`).
  testWidgets(
    'iOS writingToolsBehavior NONE hides and COMPLETE shows Writing Tools',
    (WidgetTester tester) async {
      if (_iosMajorVersion() < 18) return;
      // Live test bindings drop real touches unless told to forward them.
      final binding = tester.binding;
      if (binding is LiveTestWidgetsFlutterBinding) {
        binding.shouldPropagateDevicePointerEvents = true;
      }
      const page =
          '<!doctype html><html><head><meta name="viewport" '
          'content="width=device-width"></head><body style="font-size:20px">'
          '<textarea id="t" style="width:95%;height:120px;font-size:20px">'
          'This is a short paragraph that Writing Tools can rewrite or '
          'proofread for you.</textarea><script>'
          'window.__sel = false;'
          "document.addEventListener('selectionchange', function() {"
          '  var t = document.getElementById("t");'
          '  if (t.selectionEnd > t.selectionStart) window.__sel = true;'
          '});</script></body></html>';
      final controllers = <IOSWritingToolsBehavior, InAppWebViewController>{};
      Widget box(IOSWritingToolsBehavior behavior) => Expanded(
        child: Column(
          children: [
            Text('writingToolsBehavior: $behavior'),
            Expanded(
              child: InAppWebView(
                key: ValueKey('writing-ui-$behavior'),
                initialData: InAppWebViewInitialData(
                  data: page,
                  baseUrl: WebUri('https://example.com/'),
                ),
                initialSettings: InAppWebViewSettings(
                  writingToolsBehavior: behavior,
                ),
                onLoadStop: (controller, url) =>
                    controllers[behavior] = controller,
              ),
            ),
          ],
        ),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SafeArea(
              child: Column(
                children: [
                  box(IOSWritingToolsBehavior.NONE),
                  const Divider(thickness: 4),
                  box(IOSWritingToolsBehavior.COMPLETE),
                ],
              ),
            ),
          ),
        ),
      );
      await _pumpUntil(
        tester,
        () => controllers.length == 2,
        reason: 'pages did not load',
      );
      debugPrint('WRITING_TOOLS_READY: select a word in each box');
      final selected = <IOSWritingToolsBehavior>{};
      for (var i = 0; i < 900 && selected.length < 2; i++) {
        await tester.pump(const Duration(milliseconds: 100));
        if (i % 5 != 0) continue;
        for (final entry in controllers.entries) {
          if (selected.contains(entry.key)) continue;
          final value = await entry.value.evaluateJavascript(
            source: 'window.__sel',
          );
          if (value == true) {
            selected.add(entry.key);
            debugPrint('WRITING_TOOLS_SELECTED ${entry.key}');
          }
        }
      }
      // Keep the last menu on screen for the capture.
      await tester.pump(const Duration(seconds: 8));
      // The binding asserts that the test restores the flag.
      if (binding is LiveTestWidgetsFlutterBinding) {
        binding.shouldPropagateDevicePointerEvents = false;
      }
      expect(selected.length, 2, reason: 'select text in both boxes');
    },
    skip: _skip || !Platform.isIOS,
    timeout: const Timeout(Duration(minutes: 3)),
  );

  testWidgets(
    'iOS cookie policy applies to a container store only',
    (WidgetTester tester) async {
      if (_iosMajorVersion() < 17) return;
      final nonce = DateTime.now().microsecondsSinceEpoch;
      final containerId =
          '00000000-0000-4000-8000-${nonce.toRadixString(16).padLeft(12, '0')}';
      final controller = await _pumpWebView(
        tester,
        baseUrl: 'https://forge-policy.test/',
        key: const ValueKey('policy-container'),
        settings: InAppWebViewSettings(containerId: containerId),
      );
      // An earlier run may have left the default store at DISALLOW.
      await cookieManager.setCookiePolicy(policy: HTTPCookieStorePolicy.ALLOW);
      final defaultBefore = await cookieManager.getCookiePolicy();
      try {
        expect(
          await cookieManager.setCookiePolicy(
            policy: HTTPCookieStorePolicy.DISALLOW,
            webViewController: controller,
          ),
          isTrue,
        );
        final containerPolicy = await cookieManager.getCookiePolicy(
          webViewController: controller,
        );
        final defaultPolicy = await cookieManager.getCookiePolicy();
        await controller.evaluateJavascript(
          source: "document.cookie = 'blocked=1; path=/';",
        );
        final blockedCookie = await controller.evaluateJavascript(
          source: 'document.cookie',
        );
        debugPrint(
          'iOS container cookie policy container=$containerPolicy '
          'defaultBefore=$defaultBefore defaultAfter=$defaultPolicy '
          'cookie="$blockedCookie"',
        );
        expect(containerPolicy, HTTPCookieStorePolicy.DISALLOW);
        expect(blockedCookie, isEmpty);

        await cookieManager.setCookiePolicy(
          policy: HTTPCookieStorePolicy.ALLOW,
          webViewController: controller,
        );
        await controller.evaluateJavascript(
          source: "document.cookie = 'allowed=1; path=/';",
        );
        final allowedCookie = await controller.evaluateJavascript(
          source: 'document.cookie',
        );
        debugPrint('iOS container cookie policy allowed="$allowedCookie"');
        expect(allowedCookie, contains('allowed=1'));
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(milliseconds: 300));
        await ContainerController.instance().deleteContainer(containerId);
        await cookieManager.setCookiePolicy(
          policy: HTTPCookieStorePolicy.ALLOW,
        );
      }
    },
    skip: _skip || !_isApple,
    timeout: const Timeout(Duration(minutes: 2)),
  );

  // Manual: tap OK on the alert and the confirm that appear over the
  // InAppBrowser. Before PR #2943 they were presented from the root view
  // controller, which UIKit rejects while a modal is up, and never answered.
  testWidgets(
    'iOS PR #2943 panels appear and answer while a modal is presented',
    (WidgetTester tester) async {
      final binding = tester.binding;
      if (binding is LiveTestWidgetsFlutterBinding) {
        binding.shouldPropagateDevicePointerEvents = true;
      }
      final controller = await _pumpWebView(
        tester,
        baseUrl: 'https://example.com/',
        key: const ValueKey('panel-under-modal'),
      );
      final browser = _DiagnosticBrowser();
      await browser.openData(
        data:
            '<!doctype html><html><body><h1>Modal over the app</h1>'
            '</body></html>',
        baseUrl: WebUri('https://example.org/'),
      );
      // The modal covers the Flutter view, so frames stop and tester.pump
      // can stall; wait with plain timers until the modal is up.
      for (var i = 0; i < 100 && !browser.loaded; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
      expect(browser.loaded, isTrue, reason: 'modal load');
      await Future<void>.delayed(const Duration(seconds: 2));
      debugPrint('PANEL_READY: tap OK on the alert, then OK on the confirm');

      try {
        final alert = await controller
            .callAsyncJavaScript(
              functionBody: "alert('Forge #2943 alert: tap OK'); return 'ok';",
            )
            .timeout(const Duration(seconds: 60));
        final confirm = await controller
            .callAsyncJavaScript(
              functionBody: "return confirm('Forge #2943 confirm: tap OK');",
            )
            .timeout(const Duration(seconds: 60));
        debugPrint(
          'iOS #2943 modal alert=${alert?.value} confirm=${confirm?.value}',
        );
        expect(alert?.value, 'ok');
        expect(confirm?.value, isTrue);
      } finally {
        await browser
            .close()
            .timeout(const Duration(seconds: 5), onTimeout: () {});
        await Future<void>.delayed(const Duration(seconds: 1));
        if (binding is LiveTestWidgetsFlutterBinding) {
          binding.shouldPropagateDevicePointerEvents = false;
        }
      }
    },
    skip: _skip || !Platform.isIOS,
    timeout: const Timeout(Duration(minutes: 3)),
  );

  testWidgets(
    'iOS PR #2943 alert held by pauseTimers is answered on dispose',
    (WidgetTester tester) async {
      for (var cycle = 0; cycle < 3; cycle++) {
        final controller = await _pumpWebView(
          tester,
          baseUrl: 'https://example.com/',
          key: ValueKey('paused-$cycle'),
        );
        await controller.pauseTimers();
        // pauseTimers holds a native alert() handler. Queue a second alert
        // behind it, then let the WebView go away with the handler held.
        unawaited(
          controller.evaluateJavascript(source: "alert('second $cycle');"),
        );
        await tester.pump(const Duration(milliseconds: 300));
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(seconds: 1));
        debugPrint('iOS #2943 paused alert then dispose cycle=$cycle ok');
      }
      // The app is alive: a new WebView loads and runs script.
      final controller = await _pumpWebView(
        tester,
        baseUrl: 'https://example.com/',
        key: const ValueKey('paused-after'),
      );
      expect(await controller.evaluateJavascript(source: '1 + 1'), 2);
    },
    skip: _skip || !_isApple,
    timeout: const Timeout(Duration(minutes: 2)),
  );
}

class _DiagnosticBrowser extends InAppBrowser {
  bool loaded = false;

  @override
  void onLoadStop(WebUri? url) => loaded = true;
}

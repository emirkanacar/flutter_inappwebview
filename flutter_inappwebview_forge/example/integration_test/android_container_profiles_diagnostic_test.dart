import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_inappwebview_forge/flutter_inappwebview_forge.dart';
import 'package:integration_test/integration_test.dart';

const _cleanupOnly = bool.fromEnvironment('RUN_ANDROID_CONTAINER_CLEANUP');

const _page = '<!doctype html><html><body>container profile test</body></html>';

Future<void> _waitForLoad(WidgetTester tester, Completer<void> loaded) async {
  for (var attempt = 0; attempt < 100 && !loaded.isCompleted; attempt++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
  expect(loaded.isCompleted, isTrue);
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'Android container profiles isolate local storage',
    (WidgetTester tester) async {
      final firstLoaded = Completer<void>();
      final secondLoaded = Completer<void>();
      final firstController = Completer<InAppWebViewController>();
      final secondController = Completer<InAppWebViewController>();
      final suffix = DateTime.now().microsecondsSinceEpoch;
      final firstContainer = 'forge-container-$suffix-a';
      final secondContainer = 'forge-container-$suffix-b';

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Column(
              children: [
                SizedBox(
                  height: 240,
                  child: InAppWebView(
                    initialData: InAppWebViewInitialData(
                      data: _page,
                      baseUrl: WebUri('https://forge-container.test/'),
                    ),
                    initialSettings: InAppWebViewSettings(
                      containerId: firstContainer,
                    ),
                    onWebViewCreated: firstController.complete,
                    onLoadStop: (controller, url) {
                      if (!firstLoaded.isCompleted) {
                        firstLoaded.complete();
                      }
                    },
                  ),
                ),
                SizedBox(
                  height: 240,
                  child: InAppWebView(
                    initialData: InAppWebViewInitialData(
                      data: _page,
                      baseUrl: WebUri('https://forge-container.test/'),
                    ),
                    initialSettings: InAppWebViewSettings(
                      containerId: secondContainer,
                    ),
                    onWebViewCreated: secondController.complete,
                    onLoadStop: (controller, url) {
                      if (!secondLoaded.isCompleted) {
                        secondLoaded.complete();
                      }
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
      );

      await _waitForLoad(tester, firstLoaded);
      await _waitForLoad(tester, secondLoaded);
      final first = await firstController.future;
      final second = await secondController.future;

      await first.evaluateJavascript(
        source: "localStorage.setItem('forge-value', 'first');",
      );
      final secondBefore = await second.evaluateJavascript(
        source: "localStorage.getItem('forge-value');",
      );
      expect(secondBefore, isNull);

      await second.evaluateJavascript(
        source: "localStorage.setItem('forge-value', 'second');",
      );
      expect(
        await first.evaluateJavascript(
          source: "localStorage.getItem('forge-value');",
        ),
        'first',
      );
      expect(
        await second.evaluateJavascript(
          source: "localStorage.getItem('forge-value');",
        ),
        'second',
      );

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 200));

      final containers = ContainerController.instance();
      expect(await containers.hasContainer(firstContainer), isTrue);
      expect(await containers.hasContainer(secondContainer), isTrue);
      // Chromium keeps a profile in use for the rest of the process once a
      // WebView used it, so deletion must fail closed and keep the profile.
      // The cleanup test deletes it from a new process.
      final deleted = await containers.deleteContainer(firstContainer);
      debugPrint('FORGE_2825_SAME_PROCESS_DELETE deleted=$deleted');
      expect(await containers.hasContainer(firstContainer), !deleted);
    },
    skip: _cleanupOnly || !Platform.isAndroid,
    timeout: const Timeout(Duration(minutes: 2)),
  );

  // Run in a second app process: profiles a destroyed WebView used can only
  // be deleted after the process that used them has ended.
  testWidgets(
    'Android container profiles from an earlier process can be deleted',
    (WidgetTester tester) async {
      final containers = ContainerController.instance();
      final leftovers = (await containers.getAllContainerNames())
          .where((name) => name.startsWith('forge-container-'))
          .toList();
      debugPrint('FORGE_2825_CLEANUP leftovers=$leftovers');
      expect(leftovers, isNotEmpty);
      for (final name in leftovers) {
        expect(await containers.deleteContainer(name), isTrue);
        expect(await containers.hasContainer(name), isFalse);
      }
    },
    skip: !_cleanupOnly || !Platform.isAndroid,
  );
}

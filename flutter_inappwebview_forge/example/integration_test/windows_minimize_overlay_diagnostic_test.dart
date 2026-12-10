import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_inappwebview_forge/flutter_inappwebview_forge.dart';
import 'package:integration_test/integration_test.dart';

import 'windows_diagnostic_util.dart';

// Opt-in Windows check for #2789: after the app is minimized, the WebView2
// host window must be hidden, so it cannot keep taking clicks meant for the
// desktop, and must be shown again at the right place after restore.
//
// The test minimizes and restores the Flutter runner window with Win32 and
// reads the WS_VISIBLE style of every CustomPlatformView host window. It
// also asks Windows which window a click at the WebView's centre would reach
// (`WindowFromPoint`): one of this process's windows before minimizing, and
// none of them while minimized. The point must not be covered by another
// application's window when a cycle starts.
//
//   fvm flutter test integration_test/windows_minimize_overlay_diagnostic_test.dart \
//     -d windows --dart-define=RUN_WINDOWS_DIAGNOSTICS=true

const _run = bool.fromEnvironment('RUN_WINDOWS_DIAGNOSTICS');
const _cycles = 5;

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'Windows #2789 WebView host window is hidden while minimized',
    (tester) async {
      final runner = flutterRunnerWindow();
      expect(runner, isNotNull, reason: 'Flutter runner window not found');
      InAppWebViewController? controller;
      var loads = 0;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Row(
              children: [
                const SizedBox(width: 120),
                Expanded(
                  child: InAppWebView(
                    initialData: InAppWebViewInitialData(
                      data: '<p id="p">minimize</p>',
                    ),
                    onWebViewCreated: (c) => controller = c,
                    onLoadStop: (c, url) => loads++,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
      expect(await pumpUntil(tester, () => loads > 0), isTrue);

      bool hostsVisible(bool visible) {
        final hosts = pluginHostWindows(kInlineWebViewClass);
        return hosts.isNotEmpty &&
            hosts.every((w) => w.visibleStyle == visible);
      }

      // The host is a top-level owned window created without WS_VISIBLE; the
      // WebView renders through composition into the Flutter view, so the
      // host can stay hidden while the page is on screen. Record its
      // starting state and require restore to return to it, rather than
      // assuming it is visible.
      expect(
        await pumpUntil(
          tester,
          () => pluginHostWindows(kInlineWebViewClass).isNotEmpty,
        ),
        isTrue,
        reason: 'no $kInlineWebViewClass host window found',
      );
      final initiallyVisible = hostsVisible(true);
      diag('minimize-initial', {
        'hosts': pluginHostWindows(kInlineWebViewClass),
        'visible': initiallyVisible,
      });

      final failures = <String>[];
      for (var cycle = 0; cycle < _cycles; cycle++) {
        // Screen point (physical pixels) at the centre of the WebView.
        final rect = tester.getRect(find.byType(InAppWebView));
        final ratio = tester.view.devicePixelRatio;
        final origin = clientOrigin(runner!.hwnd);
        final x = origin.x + (rect.center.dx * ratio).round();
        final y = origin.y + (rect.center.dy * ratio).round();
        final hitBefore = windowAtPoint(x, y);

        minimizeWindow(runner.hwnd);
        final minimized = await pumpUntil(
          tester,
          () => isMinimized(runner.hwnd),
          timeout: const Duration(seconds: 5),
        );
        final hidden = await pumpUntil(
          tester,
          () => hostsVisible(false),
          timeout: const Duration(seconds: 5),
        );
        final whileMinimized = pluginHostWindows(kInlineWebViewClass);
        final hitMinimized = windowAtPoint(x, y);

        restoreWindow(runner.hwnd);
        final shown = await pumpUntil(
          tester,
          () => !isMinimized(runner.hwnd) && hostsVisible(initiallyVisible),
          timeout: const Duration(seconds: 5),
        );
        final afterRestore = pluginHostWindows(kInlineWebViewClass);

        // The page must still render and navigate after restore.
        final before = loads;
        await controller!.reload();
        final reloaded = await pumpUntil(tester, () => loads > before);

        diag('minimize-cycle', {
          'cycle': cycle,
          'minimized': minimized,
          'hiddenWhileMinimized': hidden,
          'hosts': whileMinimized,
          'point': '$x,$y',
          'hitBefore':
              '0x${hitBefore.hwnd.toRadixString(16)} '
              'own=${hitBefore.ownProcess}',
          'hitMinimized':
              '0x${hitMinimized.hwnd.toRadixString(16)} '
              'own=${hitMinimized.ownProcess}',
          'restoredToInitial': shown,
          'afterRestore': afterRestore,
          'reloaded': reloaded,
        });
        if (!minimized) failures.add('$cycle: runner did not minimize');
        if (!hidden) failures.add('$cycle: host visible while minimized');
        if (!hitBefore.ownProcess) {
          failures.add(
            '$cycle: the WebView centre ($x,$y) is covered by another '
            'window before minimizing; the click check is inconclusive',
          );
        }
        if (hitMinimized.ownProcess) {
          failures.add(
            '$cycle: a click at ($x,$y) still reaches this process while '
            'minimized (0x${hitMinimized.hwnd.toRadixString(16)})',
          );
        }
        if (!shown) {
          failures.add(
            '$cycle: host visibility after restore is not the initial '
            '(visible=$initiallyVisible): $afterRestore',
          );
        }
        if (!reloaded) failures.add('$cycle: no load after restore');
      }

      diag('minimize-summary', {'cycles': _cycles, 'failures': failures});
      expect(failures, isEmpty);
    },
    skip: !_run || !Platform.isWindows,
    timeout: const Timeout(Duration(minutes: 5)),
  );
}

import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_inappwebview_forge/flutter_inappwebview_forge.dart';
import 'package:integration_test/integration_test.dart';

// Opt-in physical-device diagnostics for the Android screenshot pipeline
// (#2909-#2911) gaps: the main looper stays responsive while a capture is
// scaled and compressed off-looper, a cancel during Bitmap.compress replies
// null, and disposing the web view with a capture in flight replies without
// hanging. The page fills the viewport with random pixels so the PNG compress
// is slow enough to observe.
const _skip = !bool.fromEnvironment('RUN_ANDROID_SCREENSHOT_DIAGNOSTIC');

const _noisePage = '''
<!doctype html><html><head>
<meta name="viewport" content="width=device-width, initial-scale=1">
<style>html,body{margin:0;height:100%;overflow:hidden}canvas{display:block}</style>
</head><body><canvas id="c"></canvas><script>
const c = document.getElementById('c');
c.width = innerWidth * devicePixelRatio;
c.height = innerHeight * devicePixelRatio;
c.style.width = innerWidth + 'px';
c.style.height = innerHeight + 'px';
const ctx = c.getContext('2d');
const img = ctx.createImageData(c.width, c.height);
for (let i = 0; i < img.data.length; i++) img.data[i] = (Math.random() * 256) | 0;
ctx.putImageData(img, 0, 0);
document.title = 'ready';
</script></body></html>
''';

Future<InAppWebViewController> _pumpNoise(WidgetTester tester) async {
  final controllerCompleter = Completer<InAppWebViewController>();
  var loaded = false;
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: InAppWebView(
          initialData: InAppWebViewInitialData(
            data: _noisePage,
            baseUrl: WebUri('https://screenshot.example.com/'),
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
  // Let the canvas reach the screen before the first capture.
  await tester.pump(const Duration(milliseconds: 800));
  return controller;
}

/// Pings the main looper with getUrl until [done] completes and returns the
/// slowest round trip in milliseconds.
Future<int> _maxLooperLatency(
  Future<void> done,
  InAppWebViewController c,
) async {
  var finished = false;
  unawaited(done.whenComplete(() => finished = true));
  var worst = 0;
  while (!finished) {
    final watch = Stopwatch()..start();
    await c.getUrl();
    watch.stop();
    if (watch.elapsedMilliseconds > worst) worst = watch.elapsedMilliseconds;
    await Future<void>.delayed(const Duration(milliseconds: 8));
  }
  return worst;
}

final _png = ScreenshotConfiguration(compressFormat: CompressFormat.PNG);

// PixelCopy reads the window surface, so the GPU canvas noise is captured and
// the PNG compress takes long enough to cancel in the middle of it.
final _noisePng = ScreenshotConfiguration(
  compressFormat: CompressFormat.PNG,
  usePixelCopy: true,
);

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'Android capture keeps the main looper responsive during compress',
    (WidgetTester tester) async {
      final controller = await _pumpNoise(tester);

      final idle = await _maxLooperLatency(
        Future<void>.delayed(const Duration(seconds: 1)),
        controller,
      );
      final results = <int>[];
      final latencies = <int>[];
      for (var run = 0; run < 5; run++) {
        final watch = Stopwatch()..start();
        final capture = controller.takeScreenshot(
          screenshotConfiguration: _noisePng,
        );
        latencies.add(await _maxLooperLatency(capture, controller));
        final bytes = await capture;
        watch.stop();
        expect(bytes, isNotNull);
        results.add(watch.elapsedMilliseconds);
      }
      debugPrint(
        'Android screenshot capture ms=$results looperMaxMs=$latencies '
        'idleMaxMs=$idle',
      );
      // An on-looper compress would stall getUrl for the whole capture.
      for (var run = 0; run < results.length; run++) {
        expect(latencies[run], lessThan(results[run]));
      }
      await tester.pumpWidget(const SizedBox.shrink());
    },
    skip: _skip || !Platform.isAndroid,
    timeout: const Timeout(Duration(minutes: 2)),
  );

  testWidgets(
    'Android cancel during compress replies null and the next capture works',
    (WidgetTester tester) async {
      final controller = await _pumpNoise(tester);
      final full = Stopwatch()..start();
      final fullBytes = await controller.takeScreenshot(
        screenshotConfiguration: _noisePng,
      );
      full.stop();
      expect(fullBytes, isNotNull);
      debugPrint('Android screenshot noise PNG bytes=${fullBytes!.length}');
      final total = full.elapsedMilliseconds;

      final outcomes = <String>[];
      for (final fraction in [0.5, 0.7, 0.85]) {
        final delay = (total * fraction).round();
        final signal = ScreenshotCancellationSignal();
        final watch = Stopwatch()..start();
        final capture = controller.takeScreenshot(
          screenshotConfiguration: _noisePng,
          cancellationSignal: signal,
        );
        await Future<void>.delayed(Duration(milliseconds: delay));
        signal.cancel('diagnostic');
        final bytes = await capture.timeout(const Duration(seconds: 10));
        watch.stop();
        outcomes.add(
          'cancelAt=${delay}ms reply=${bytes == null ? 'null' : '${bytes.length}B'} '
          'after=${watch.elapsedMilliseconds}ms',
        );
        expect(bytes, isNull);
      }
      expect(
        await controller.takeScreenshot(screenshotConfiguration: _noisePng),
        isNotNull,
      );
      debugPrint('Android screenshot fullMs=$total cancels=$outcomes');
      await tester.pumpWidget(const SizedBox.shrink());
    },
    skip: _skip || !Platform.isAndroid,
    timeout: const Timeout(Duration(minutes: 2)),
  );

  testWidgets(
    'Android dispose with a capture in flight replies and leaves no stuck slot',
    (WidgetTester tester) async {
      final outcomes = <String>[];
      for (final delayMs in [0, 20, 60, 150]) {
        final controller = await _pumpNoise(tester);
        final capture = controller.takeScreenshot(
          screenshotConfiguration: _png,
        );
        await Future<void>.delayed(Duration(milliseconds: delayMs));
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(milliseconds: 50));
        final bytes = await capture.timeout(const Duration(seconds: 10));
        outcomes.add(
          'disposeAt=${delayMs}ms reply=${bytes == null ? 'null' : '${bytes.length}B'}',
        );
      }
      // Leaked admission slots would make these concurrent captures fail.
      final controller = await _pumpNoise(tester);
      final first = controller.takeScreenshot(screenshotConfiguration: _png);
      final second = controller.takeScreenshot(screenshotConfiguration: _png);
      final after = await Future.wait([first, second]);
      debugPrint(
        'Android screenshot dispose=$outcomes '
        'afterPair=${after.map((b) => b?.length).toList()}',
      );
      expect(after.every((bytes) => bytes != null), isTrue);
      await tester.pumpWidget(const SizedBox.shrink());
    },
    skip: _skip || !Platform.isAndroid,
    timeout: const Timeout(Duration(minutes: 2)),
  );
}

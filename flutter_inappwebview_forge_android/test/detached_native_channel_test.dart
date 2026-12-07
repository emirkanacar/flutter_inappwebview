import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_inappwebview_forge_android/flutter_inappwebview_forge_android.dart';
import 'package:flutter_inappwebview_forge_platform_interface/flutter_inappwebview_forge_platform_interface.dart';

// Regression for #2590: the native side removes the WebView's method handler
// when the platform view or the engine is torn down. A Dart controller that is
// still reachable (a timer, a PopScope callback, an awaited future) then got a
// MissingPluginException for getUrl, canGoBack, loadUrl, takeScreenshot, ...
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channelName = 'com.emirkanacar/flutter_inappwebview_2590';
  const channel = MethodChannel(channelName);
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  AndroidInAppWebViewController newController() =>
      AndroidInAppWebViewController(
        AndroidInAppWebViewControllerCreationParams(id: 2590),
      );

  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  test('calls after the native handler is gone resolve to defaults', () async {
    // No mock handler: the channel has no native side, like a disposed view.
    final controller = newController();

    expect(await controller.getUrl(), isNull);
    expect(await controller.canGoBack(), isFalse);
    expect(await controller.canGoForward(), isFalse);
    expect(await controller.isLoading(), isFalse);
    expect(await controller.takeScreenshot(), isNull);
    expect(await controller.getSettings(), isNull);
    await controller.loadUrl(
      urlRequest: URLRequest(url: WebUri('https://example.com')),
    );
    await controller.reload();
    await controller.goBack();
    await controller.resumeTimers();
    await controller.setSettings(settings: InAppWebViewSettings());
    expect(await controller.evaluateJavascript(source: '1 + 1'), isNull);
    expect(await controller.getCopyBackForwardList(), isNull);
  });

  test('native errors and results still reach the caller', () async {
    final controller = newController();
    messenger.setMockMethodCallHandler(channel, (call) async {
      switch (call.method) {
        case 'getUrl':
          return 'https://example.com/page';
        case 'canGoBack':
          return true;
        case 'reload':
          throw PlatformException(code: 'reload', message: 'native failure');
      }
      return null;
    });

    expect((await controller.getUrl()).toString(), 'https://example.com/page');
    expect(await controller.canGoBack(), isTrue);
    await expectLater(controller.reload(), throwsA(isA<PlatformException>()));
  });

  test('a native handler that comes back is used again', () async {
    final controller = newController();
    expect(await controller.canGoBack(), isFalse);

    messenger.setMockMethodCallHandler(channel, (call) async => true);
    expect(await controller.canGoBack(), isTrue);
  });
}

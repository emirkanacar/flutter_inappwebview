import 'package:flutter/widgets.dart';
import 'package:flutter_inappwebview_forge/flutter_inappwebview_forge.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeController extends PlatformInAppWebViewController {
  _FakeController()
    : super.implementation(
        const PlatformInAppWebViewControllerCreationParams(id: 1),
      );

  int reloads = 0;
  bool failReload = false;
  final List<(int, int)> scrolls = [];

  @override
  Future<void> reload() async {
    reloads++;
    if (failReload) throw StateError('dead');
  }

  @override
  Future<void> scrollTo({
    required int x,
    required int y,
    bool animated = false,
  }) async {
    scrolls.add((x, y));
  }
}

class _Harness {
  final List<WebViewCrashRecoveryController> builds = [];
  final List<WebViewCrashEvent> events = [];
  int retries = 0;

  WebViewCrashRecoveryController get recovery => builds.last;

  Widget widget({int maxRecoveries = 3, bool restoreScroll = true}) =>
      Directionality(
        textDirection: TextDirection.ltr,
        child: InAppWebViewCrashRecovery(
          maxRecoveries: maxRecoveries,
          restoreScrollPosition: restoreScroll,
          onCrash: events.add,
          fallbackBuilder: (context, retry) => GestureDetector(
            onTap: () {
              retries++;
              retry();
            },
            child: const Text('fallback'),
          ),
          builder: (context, recovery) {
            builds.add(recovery);
            return Text('webview ${recovery.generation}');
          },
        ),
      );

  /// Creates a WebView for the current generation and loads [url].
  (_FakeController, InAppWebViewController) open(String url) {
    final fake = _FakeController();
    final controller = InAppWebViewController.fromPlatform(platform: fake);
    recovery.onWebViewCreated(controller);
    recovery.onUpdateVisitedHistory(controller, WebUri(url), false);
    recovery.onLoadStop(controller, WebUri(url));
    return (fake, controller);
  }
}

void main() {
  const url = 'https://example.com/article';

  testWidgets('recreates the WebView with the last URL after renderer loss', (
    tester,
  ) async {
    final h = _Harness();
    await tester.pumpWidget(h.widget());
    expect(h.recovery.restoreUrl, isNull);

    final (_, controller) = h.open(url);
    h.recovery.onScrollChanged(controller, 0, 640);
    h.recovery.onRenderProcessGone(
      controller,
      RenderProcessGoneDetail(didCrash: true),
    );
    await tester.pump();

    expect(find.text('webview 1'), findsOneWidget);
    expect(h.recovery.restoreUrl.toString(), url);
    expect(h.events.single.kind, WebViewCrashKind.rendererGone);
    expect(h.events.single.action, WebViewCrashAction.recreated);
    expect(h.events.single.didCrash, isTrue);
    expect(h.events.single.attempt, 1);

    // The new WebView restores the scroll position once the URL loads.
    final (fake, _) = h.open(url);
    expect(fake.scrolls, [(0, 640)]);
  });

  testWidgets('does not restore scroll on a different URL or when disabled', (
    tester,
  ) async {
    final h = _Harness();
    await tester.pumpWidget(h.widget());
    final (_, c1) = h.open(url);
    h.recovery.onScrollChanged(c1, 0, 300);
    h.recovery.onRenderProcessGone(
      c1,
      RenderProcessGoneDetail(didCrash: false),
    );
    await tester.pump();
    final (fake, _) = h.open('https://example.com/other');
    expect(fake.scrolls, isEmpty);

    final h2 = _Harness();
    await tester.pumpWidget(h2.widget(restoreScroll: false));
    final (_, c2) = h2.open(url);
    h2.recovery.onScrollChanged(c2, 0, 300);
    h2.recovery.onRenderProcessGone(
      c2,
      RenderProcessGoneDetail(didCrash: true),
    );
    await tester.pump();
    final (fake2, _) = h2.open(url);
    expect(fake2.scrolls, isEmpty);
  });

  testWidgets('reloads after content process termination', (tester) async {
    final h = _Harness();
    await tester.pumpWidget(h.widget());
    final (fake, controller) = h.open(url);
    h.recovery.onScrollChanged(controller, 10, 200);

    h.recovery.onWebContentProcessDidTerminate(controller);
    await tester.pump();
    expect(fake.reloads, 1);
    expect(find.text('webview 0'), findsOneWidget);
    expect(h.events.single.action, WebViewCrashAction.reloaded);
    expect(h.events.single.didCrash, isNull);

    // Blank-page scroll events during the reload are ignored.
    h.recovery.onScrollChanged(controller, 0, 0);
    h.recovery.onLoadStop(controller, WebUri(url));
    expect(fake.scrolls, [(10, 200)]);
  });

  testWidgets('recreates when reload fails', (tester) async {
    final h = _Harness();
    await tester.pumpWidget(h.widget());
    final (fake, controller) = h.open(url);
    fake.failReload = true;

    h.recovery.onWebContentProcessDidTerminate(controller);
    await tester.pump();
    // The reload error arrives asynchronously; rebuild after it.
    await tester.pump();
    expect(find.text('webview 1'), findsOneWidget);
    expect(h.recovery.restoreUrl.toString(), url);
  });

  testWidgets('ignores duplicate and stale failure reports', (tester) async {
    final h = _Harness();
    await tester.pumpWidget(h.widget());
    final (_, old) = h.open(url);
    final detail = RenderProcessGoneDetail(didCrash: true);
    h.recovery.onRenderProcessGone(old, detail);
    h.recovery.onRenderProcessGone(old, detail);
    await tester.pump();
    expect(h.events, hasLength(1));

    h.open(url);
    // A late report from the first WebView does nothing.
    h.recovery.onRenderProcessGone(old, detail);
    h.recovery.onWebContentProcessDidTerminate(old);
    await tester.pump();
    expect(h.events, hasLength(1));
    expect(find.text('webview 1'), findsOneWidget);
  });

  testWidgets('gives up after maxRecoveries and retries on request', (
    tester,
  ) async {
    final h = _Harness();
    await tester.pumpWidget(h.widget(maxRecoveries: 2));
    final detail = RenderProcessGoneDetail(didCrash: true);
    for (var i = 0; i < 3; i++) {
      final (_, controller) = h.open(url);
      h.recovery.onRenderProcessGone(controller, detail);
      await tester.pump();
    }

    expect(h.events.map((e) => e.action), [
      WebViewCrashAction.recreated,
      WebViewCrashAction.recreated,
      WebViewCrashAction.gaveUp,
    ]);
    expect(h.events.last.attempt, 3);
    expect(find.text('fallback'), findsOneWidget);

    await tester.tap(find.text('fallback'));
    await tester.pump();
    expect(h.retries, 1);
    expect(find.text('webview 3'), findsOneWidget);
    expect(h.recovery.restoreUrl.toString(), url);

    final (_, controller) = h.open(url);
    h.recovery.onRenderProcessGone(controller, detail);
    await tester.pump();
    expect(h.events.last.action, WebViewCrashAction.recreated);
    expect(h.events.last.attempt, 1);
  });

  testWidgets('a throwing onCrash is reported and recovery continues', (
    tester,
  ) async {
    late WebViewCrashRecoveryController recovery;
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: InAppWebViewCrashRecovery(
          onCrash: (_) => throw StateError('listener'),
          builder: (context, r) {
            recovery = r;
            return Text('webview ${r.generation}');
          },
        ),
      ),
    );
    final controller = InAppWebViewController.fromPlatform(
      platform: _FakeController(),
    );
    recovery.onWebViewCreated(controller);
    recovery.onRenderProcessGone(
      controller,
      RenderProcessGoneDetail(didCrash: true),
    );
    await tester.pump();
    expect(tester.takeException(), isStateError);
    expect(find.text('webview 1'), findsOneWidget);
  });
}

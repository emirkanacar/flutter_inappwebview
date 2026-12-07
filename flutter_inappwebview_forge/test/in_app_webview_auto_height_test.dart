import 'package:flutter/widgets.dart';
import 'package:flutter_inappwebview_forge/flutter_inappwebview_forge.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeController extends PlatformInAppWebViewController {
  _FakeController({this.bridgeName = 'flutter_inappwebview'})
    : super.implementation(
        const PlatformInAppWebViewControllerCreationParams(id: 1),
      );

  final String bridgeName;
  final Map<String, Function> handlers = {};
  final List<UserScript> userScripts = [];
  final List<String> evaluatedScripts = [];

  @override
  void addJavaScriptHandler({
    required String handlerName,
    required Function callback,
  }) {
    handlers[handlerName] = callback;
  }

  @override
  Function? removeJavaScriptHandler({required String handlerName}) =>
      handlers.remove(handlerName);

  @override
  bool hasJavaScriptHandler({required String handlerName}) =>
      handlers.containsKey(handlerName);

  @override
  Future<String> getJavaScriptBridgeName() async => bridgeName;

  @override
  Future<void> addUserScript({required UserScript userScript}) async {
    userScripts.add(userScript);
  }

  @override
  Future<dynamic> evaluateJavascript({
    required String source,
    ContentWorld? contentWorld,
  }) async {
    evaluatedScripts.add(source);
    return null;
  }
}

Future<InAppWebViewAutoHeightController> _pump(
  WidgetTester tester, {
  double width = 400,
  double minHeight = 1,
  double maxHeight = 10000,
  ValueChanged<double>? onHeightChanged,
  List<int>? builds,
}) async {
  late InAppWebViewAutoHeightController captured;
  await tester.pumpWidget(
    Directionality(
      textDirection: TextDirection.ltr,
      child: Align(
        alignment: Alignment.topLeft,
        child: SizedBox(
          width: width,
          child: InAppWebViewAutoHeight(
            minHeight: minHeight,
            maxHeight: maxHeight,
            onHeightChanged: onHeightChanged,
            builder: (context, autoHeight) {
              captured = autoHeight;
              builds?.add(1);
              return const ColoredBox(
                key: Key('webview'),
                color: Color(0xFF000000),
              );
            },
          ),
        ),
      ),
    ),
  );
  return captured;
}

double _height(WidgetTester tester) =>
    tester.getSize(find.byKey(const Key('webview'))).height;

void main() {
  testWidgets('starts at minHeight and follows reports', (tester) async {
    final changes = <double>[];
    final builds = <int>[];
    final autoHeight = await _pump(
      tester,
      minHeight: 40,
      onHeightChanged: changes.add,
      builds: builds,
    );
    expect(_height(tester), 40);

    autoHeight.handleReport([
      {'height': 320, 'viewportWidth': 400},
    ]);
    await tester.pump();
    expect(_height(tester), 320);
    expect(autoHeight.height, 320);

    autoHeight.handleReport([
      {'height': 120.2, 'viewportWidth': 400},
    ]);
    await tester.pump();
    expect(_height(tester), closeTo(120.2, 0.001));
    expect(changes, [320, closeTo(120.2, 0.001)]);
    // The WebView is built once; only the SizedBox follows the height.
    expect(builds, hasLength(1));
  });

  testWidgets('clamps to minHeight and maxHeight', (tester) async {
    final autoHeight = await _pump(tester, minHeight: 50, maxHeight: 500);

    autoHeight.handleReport([
      {'height': 5000, 'viewportWidth': 400},
    ]);
    await tester.pump();
    expect(_height(tester), 500);

    autoHeight.handleReport([
      {'height': 10, 'viewportWidth': 400},
    ]);
    await tester.pump();
    expect(_height(tester), 50);
  });

  testWidgets('scales pages laid out wider than the view', (tester) async {
    final autoHeight = await _pump(tester, width: 490);

    // A page without a device-width viewport lays out at 980 CSS px and is
    // shown at half scale.
    autoHeight.handleReport([
      {'height': 1000, 'viewportWidth': 980},
    ]);
    await tester.pump();
    expect(_height(tester), 500);
  });

  testWidgets('ignores malformed reports', (tester) async {
    final changes = <double>[];
    final autoHeight = await _pump(
      tester,
      minHeight: 30,
      onHeightChanged: changes.add,
    );

    for (final report in <List<dynamic>>[
      [],
      ['200'],
      [
        {'height': '200'},
      ],
      [
        {'height': -1},
      ],
      [
        {'height': double.nan},
      ],
      [
        {'height': double.infinity},
      ],
      [null],
    ]) {
      autoHeight.handleReport(report);
    }
    await tester.pump();
    expect(_height(tester), 30);
    expect(changes, isEmpty);

    // A missing or invalid viewport width falls back to unscaled CSS pixels.
    autoHeight.handleReport([
      {'height': 200, 'viewportWidth': 'x'},
    ]);
    await tester.pump();
    expect(_height(tester), 200);
  });

  testWidgets('registers the handler and routes reports', (tester) async {
    final autoHeight = await _pump(tester);
    final fake = _FakeController();
    fake.handlers[InAppWebViewAutoHeightController.handlerName] = () {};

    autoHeight.onWebViewCreated(
      InAppWebViewController.fromPlatform(platform: fake),
    );
    await tester.pump();

    final handler =
        fake.handlers[InAppWebViewAutoHeightController.handlerName]!;
    handler([
      {'height': 240, 'viewportWidth': 400},
    ]);
    await tester.pump();
    expect(_height(tester), 240);

    // The default bridge name needs no extra script.
    expect(fake.userScripts, isEmpty);
    expect(fake.evaluatedScripts, isEmpty);

    await tester.pumpWidget(const SizedBox());
    expect(fake.handlers, isEmpty);
    // Reports after dispose are ignored.
    handler([
      {'height': 300},
    ]);
  });

  testWidgets('passes a renamed bridge to the page', (tester) async {
    final autoHeight = await _pump(tester);
    final fake = _FakeController(bridgeName: "my'bridge");

    autoHeight.onWebViewCreated(
      InAppWebViewController.fromPlatform(platform: fake),
    );
    await tester.pump();

    final expected = InAppWebViewAutoHeightController.bridgeNameScriptSource(
      "my'bridge",
    );
    expect(expected, 'window.__forgeAutoHeightBridgeName = "my\'bridge";');
    expect(fake.userScripts.single.source, expected);
    expect(
      fake.userScripts.single.injectionTime,
      UserScriptInjectionTime.AT_DOCUMENT_START,
    );
    expect(fake.evaluatedScripts.single, startsWith(expected));
    expect(fake.evaluatedScripts.single, contains('report(true)'));
  });

  test('user script measures without the viewport-sized scroll height', () {
    final script = InAppWebViewAutoHeightController.measureUserScript;
    expect(script.injectionTime, UserScriptInjectionTime.AT_DOCUMENT_END);
    expect(script.forMainFrameOnly, isTrue);

    final source = InAppWebViewAutoHeightController.measureScriptSource;
    expect(
      source,
      contains("'${InAppWebViewAutoHeightController.handlerName}'"),
    );
    expect(source, contains('ResizeObserver'));
    expect(source, contains('flutterInAppWebViewPlatformReady'));
    expect(source, isNot(contains('documentElement.scrollHeight')));
  });
}

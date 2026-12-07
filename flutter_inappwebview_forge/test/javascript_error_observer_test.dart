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
  Object? Function(String source)? evaluate;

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
    return evaluate?.call(source);
  }
}

const _report = {
  'kind': 'error',
  'message': "Cannot read properties of undefined (reading 'x')",
  'name': 'TypeError',
  'stack': 'TypeError: ...\n    at render (https://example.com/app.js:12:5)',
  'source': 'https://example.com/app.js',
  'line': 12,
  'column': 5,
  'url': 'https://example.com/#/home',
};

void main() {
  group('JavaScriptPageError.fromMap', () {
    test('parses an error report', () {
      final error = JavaScriptPageError.fromMap(_report)!;
      expect(error.kind, JavaScriptPageErrorKind.error);
      expect(error.isUnhandledRejection, isFalse);
      expect(error.name, 'TypeError');
      expect(error.message, contains('reading'));
      expect(error.stack, contains('render'));
      expect(error.sourceUrl.toString(), 'https://example.com/app.js');
      expect(error.line, 12);
      expect(error.column, 5);
      expect(error.pageUrl.toString(), 'https://example.com/#/home');
      expect(
        error.toString(),
        contains('TypeError: Cannot read properties of undefined'),
      );
      expect(error.toString(), contains('app.js:12:5'));
    });

    test('parses a rejection without details', () {
      final error = JavaScriptPageError.fromMap({
        'kind': 'unhandledrejection',
        'message': '{"code":42}',
        'name': null,
        'stack': null,
        'source': null,
        'line': null,
        'column': null,
      })!;
      expect(error.isUnhandledRejection, isTrue);
      expect(error.message, '{"code":42}');
      expect(error.name, isNull);
      expect(error.stack, isNull);
      expect(error.sourceUrl, isNull);
      expect(error.line, isNull);
      expect(error.pageUrl, isNull);
    });

    test('rejects malformed reports and drops bad optional fields', () {
      for (final value in <Object?>[
        null,
        'error',
        <String, Object?>{},
        {'kind': 'warning', 'message': 'x'},
        {'kind': 'error'},
        {'kind': 'error', 'message': 7},
      ]) {
        expect(JavaScriptPageError.fromMap(value), isNull, reason: '$value');
      }
      final error = JavaScriptPageError.fromMap({
        'kind': 'error',
        'message': 'Script error.',
        'name': '',
        'stack': 3,
        'source': '',
        'line': 0,
        'column': double.nan,
        'url': false,
      })!;
      expect(error.name, isNull);
      expect(error.stack, isNull);
      expect(error.sourceUrl, isNull);
      expect(error.line, isNull);
      expect(error.column, isNull);
      expect(error.pageUrl, isNull);
    });
  });

  group('JavaScriptErrorObserver', () {
    late _FakeController fake;
    late InAppWebViewController controller;

    setUp(() {
      fake = _FakeController();
      controller = InAppWebViewController.fromPlatform(platform: fake);
    });

    test('registers the handler and calls onError', () async {
      final errors = <JavaScriptPageError>[];
      final observer = JavaScriptErrorObserver(onError: errors.add);
      fake.handlers[JavaScriptErrorObserver.handlerName] = () {};

      observer.onWebViewCreated(controller);
      await Future<void>.delayed(Duration.zero);

      final handler = fake.handlers[JavaScriptErrorObserver.handlerName]!;
      handler([_report]);
      handler(['not a map']);
      handler([]);
      expect(errors, hasLength(1));
      expect(errors.single.name, 'TypeError');
      // The default bridge name needs no extra script.
      expect(fake.userScripts, isEmpty);
      expect(fake.evaluatedScripts, isEmpty);

      observer.dispose();
      observer.dispose();
      expect(fake.handlers, isEmpty);
      handler([_report]);
      expect(errors, hasLength(1));

      // A disposed observer does not attach again.
      observer.onWebViewCreated(controller);
      expect(fake.handlers, isEmpty);
    });

    test('droppedCount asks the page', () async {
      final observer = JavaScriptErrorObserver();
      expect(await observer.droppedCount(), isNull);

      observer.onWebViewCreated(controller);
      fake.evaluate = (_) => 3;
      expect(await observer.droppedCount(), 3);
      fake.evaluate = (_) => '4';
      expect(await observer.droppedCount(), 4);
      fake.evaluate = (_) => null;
      expect(await observer.droppedCount(), isNull);
      fake.evaluate = (_) => throw Exception('gone');
      expect(await observer.droppedCount(), isNull);
      expect(fake.evaluatedScripts.last, contains('dropped()'));
    });

    test('passes a renamed bridge to the page', () async {
      fake = _FakeController(bridgeName: "my'bridge");
      final observer = JavaScriptErrorObserver();
      observer.onWebViewCreated(
        InAppWebViewController.fromPlatform(platform: fake),
      );
      await Future<void>.delayed(Duration.zero);

      final expected = JavaScriptErrorObserver.bridgeNameScriptSource(
        "my'bridge",
      );
      expect(expected, 'window.__forgeJsErrorsBridgeName = "my\'bridge";');
      expect(fake.userScripts.single.source, expected);
      expect(fake.evaluatedScripts.single, startsWith(expected));
      expect(fake.evaluatedScripts.single, contains('flush()'));
    });

    test('user script runs at document start with the limit', () {
      final observer = JavaScriptErrorObserver(maxErrorsPerPage: 7);
      final script = observer.userScripts.single;
      expect(script.injectionTime, UserScriptInjectionTime.AT_DOCUMENT_START);
      expect(script.forMainFrameOnly, isTrue);
      expect(script.source, contains('var MAX = 7;'));
      expect(script.source, isNot(contains('__MAX_ERRORS__')));
      expect(
        script.source,
        contains("'${JavaScriptErrorObserver.handlerName}'"),
      );
      for (final hook in [
        "addEventListener('error'",
        "addEventListener('unhandledrejection'",
        'ErrorEvent',
        'flutterInAppWebViewPlatformReady',
        '_platformReady',
      ]) {
        expect(script.source, contains(hook));
      }
    });
  });
}

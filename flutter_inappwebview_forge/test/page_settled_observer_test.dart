import 'dart:async';
import 'dart:convert';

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
  'url': 'https://example.com/app#/home',
  'elapsedMs': 1234.5,
  'reason': 'idle',
  'pendingRequests': 0,
};

void main() {
  group('PageSettledEvent.fromMap', () {
    test('parses a report', () {
      final event = PageSettledEvent.fromMap(_report)!;
      expect(event.url.toString(), 'https://example.com/app#/home');
      expect(event.elapsed, const Duration(microseconds: 1234500));
      expect(event.reason, PageSettledReason.idle);
      expect(event.timedOut, isFalse);
      expect(event.pendingRequests, 0);

      final timeout = PageSettledEvent.fromMap({
        'elapsedMs': 15000,
        'reason': 'timeout',
        'pendingRequests': 2,
      })!;
      expect(timeout.url, isNull);
      expect(timeout.timedOut, isTrue);
      expect(timeout.pendingRequests, 2);
    });

    test('rejects malformed reports', () {
      for (final value in <Object?>[
        null,
        'idle',
        <String, Object?>{},
        {'elapsedMs': 1, 'reason': 'busy'},
        {'elapsedMs': -1, 'reason': 'idle'},
        {'elapsedMs': double.nan, 'reason': 'idle'},
        {'elapsedMs': '1', 'reason': 'idle'},
      ]) {
        expect(PageSettledEvent.fromMap(value), isNull, reason: '$value');
      }
      // Bad optional fields fall back instead of rejecting the report.
      final event = PageSettledEvent.fromMap({
        'url': 7,
        'elapsedMs': 1,
        'reason': 'idle',
        'pendingRequests': double.infinity,
      })!;
      expect(event.url, isNull);
      expect(event.pendingRequests, 0);
    });
  });

  group('PageSettledObserver', () {
    late _FakeController fake;
    late InAppWebViewController controller;

    setUp(() {
      fake = _FakeController();
      controller = InAppWebViewController.fromPlatform(platform: fake);
    });

    test('registers the handler and calls onPageSettled', () async {
      final events = <PageSettledEvent>[];
      final observer = PageSettledObserver(onPageSettled: events.add);
      fake.handlers[PageSettledObserver.handlerName] = () {};

      observer.onWebViewCreated(controller);
      await Future<void>.delayed(Duration.zero);

      final handler = fake.handlers[PageSettledObserver.handlerName]!;
      handler([_report]);
      handler(['not a map']);
      expect(events, hasLength(1));
      expect(observer.lastEvent, same(events.single));
      // The default bridge name needs no extra script.
      expect(fake.userScripts, isEmpty);
      expect(fake.evaluatedScripts, isEmpty);

      observer.dispose();
      observer.dispose();
      expect(fake.handlers, isEmpty);
      handler([_report]);
      expect(events, hasLength(1));
    });

    test('waitForSettled completes at once on a settled page', () async {
      final observer = PageSettledObserver();
      observer.onWebViewCreated(controller);
      fake.evaluate = (source) => source.contains('state()')
          ? jsonEncode({'settled': true, 'event': _report})
          : null;

      final event = await observer.waitForSettled();
      expect(event.reason, PageSettledReason.idle);
      // Map results (platforms that decode JSON themselves) work too.
      fake.evaluate = (source) => {'settled': true, 'event': _report};
      expect((await observer.waitForSettled()).elapsed.inMilliseconds, 1234);
    });

    test('waitForSettled waits for the next report', () async {
      final observer = PageSettledObserver();
      observer.onWebViewCreated(controller);
      fake.evaluate = (_) => jsonEncode({'settled': false, 'event': null});

      var done = false;
      final future = observer.waitForSettled().then((e) {
        done = true;
        return e;
      });
      await Future<void>.delayed(Duration.zero);
      expect(done, isFalse);

      observer.handleReport([
        {'elapsedMs': 900, 'reason': 'timeout', 'pendingRequests': 1},
      ]);
      expect((await future).timedOut, isTrue);
    });

    test('waitForSettled times out and fails on dispose', () async {
      final observer = PageSettledObserver();
      expect(observer.waitForSettled, throwsStateError);

      observer.onWebViewCreated(controller);
      fake.evaluate = (_) => throw Exception('gone');
      await expectLater(
        observer.waitForSettled(timeout: const Duration(milliseconds: 10)),
        throwsA(isA<TimeoutException>()),
      );

      final pending = observer.waitForSettled();
      observer.dispose();
      await expectLater(pending, throwsStateError);
      expect(observer.waitForSettled, throwsStateError);
    });

    test('passes a renamed bridge to the page', () async {
      fake = _FakeController(bridgeName: "my'bridge");
      final observer = PageSettledObserver();
      observer.onWebViewCreated(
        InAppWebViewController.fromPlatform(platform: fake),
      );
      await Future<void>.delayed(Duration.zero);

      final expected = PageSettledObserver.bridgeNameScriptSource("my'bridge");
      expect(expected, 'window.__forgePageSettledBridgeName = "my\'bridge";');
      expect(fake.userScripts.single.source, expected);
      expect(fake.evaluatedScripts.single, startsWith(expected));
      expect(fake.evaluatedScripts.single, contains('flush()'));
    });

    test('user script runs at document start with the timings', () {
      final observer = PageSettledObserver(
        idleTime: const Duration(milliseconds: 300),
        timeout: const Duration(seconds: 8),
      );
      final script = observer.userScripts.single;
      expect(script.injectionTime, UserScriptInjectionTime.AT_DOCUMENT_START);
      expect(script.forMainFrameOnly, isTrue);
      expect(script.source, contains('var IDLE = 300;'));
      expect(script.source, contains('var TIMEOUT = 8000;'));
      expect(script.source, contains("'${PageSettledObserver.handlerName}'"));
      expect(script.source, isNot(contains('__IDLE_MS__')));
      for (final hook in [
        'window.fetch',
        'XMLHttpRequest.prototype.send',
        'pushState',
        'popstate',
        'MutationObserver',
        'flutterInAppWebViewPlatformReady',
        '_platformReady',
      ]) {
        expect(script.source, contains(hook));
      }
    });
  });
}

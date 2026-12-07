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
  'type': 'request',
  'kind': 'fetch',
  'method': 'POST',
  'url': 'https://api.example.com/orders',
  'status': 503,
  'outcome': 'httpError',
  'duration': 4250.5,
  'slow': true,
  'page': 'https://example.com/checkout',
};

void main() {
  group('NetworkRequestRecord.fromMap', () {
    test('parses a request report', () {
      final record = NetworkRequestRecord.fromMap(_report)!;
      expect(record.kind, NetworkRequestKind.fetch);
      expect(record.method, 'POST');
      expect(record.url.toString(), 'https://api.example.com/orders');
      expect(record.status, 503);
      expect(record.outcome, NetworkRequestOutcome.httpError);
      expect(record.isFailure, isTrue);
      expect(record.duration, const Duration(microseconds: 4250500));
      expect(record.isSlow, isTrue);
      expect(record.pageUrl.toString(), 'https://example.com/checkout');
      expect(record.toString(), contains('POST'));
      expect(record.toString(), contains('httpError 503'));
      expect(record.toString(), contains('4250 ms, slow'));
    });

    test('parses each outcome and kind', () {
      for (final outcome in NetworkRequestOutcome.values) {
        final record = NetworkRequestRecord.fromMap({
          ..._report,
          'kind': 'xhr',
          'outcome': outcome.name,
        })!;
        expect(record.kind, NetworkRequestKind.xhr);
        expect(record.outcome, outcome);
        expect(record.isFailure, outcome != NetworkRequestOutcome.success);
      }
    });

    test('rejects malformed reports and drops bad optional fields', () {
      for (final value in <Object?>[
        null,
        'request',
        <String, Object?>{},
        {..._report, 'kind': 'beacon'},
        {..._report, 'outcome': 'ok'},
        {..._report, 'method': ''},
        {..._report, 'method': 1},
        {..._report, 'duration': -1},
        {..._report, 'duration': double.nan},
        {..._report, 'duration': '10'},
      ]) {
        expect(NetworkRequestRecord.fromMap(value), isNull, reason: '$value');
      }
      final record = NetworkRequestRecord.fromMap({
        ..._report,
        'url': null,
        'status': 0,
        'slow': 'yes',
        'page': '',
      })!;
      expect(record.url, isNull);
      expect(record.status, isNull);
      expect(record.isSlow, isFalse);
      expect(record.pageUrl, isNull);
    });
  });

  group('NetworkActivityObserver', () {
    late _FakeController fake;
    late InAppWebViewController controller;

    setUp(() {
      fake = _FakeController();
      controller = InAppWebViewController.fromPlatform(platform: fake);
    });

    test('reports requests and busy changes', () async {
      final records = <NetworkRequestRecord>[];
      final busy = <bool>[];
      final observer = NetworkActivityObserver(
        onRequest: records.add,
        onBusyChanged: busy.add,
      );
      fake.handlers[NetworkActivityObserver.handlerName] = () {};

      observer.onWebViewCreated(controller);
      await Future<void>.delayed(Duration.zero);

      final handler = fake.handlers[NetworkActivityObserver.handlerName]!;
      handler([
        {'type': 'busy', 'busy': true},
      ]);
      handler([
        {'type': 'busy', 'busy': true},
      ]);
      handler([_report]);
      handler([
        {'type': 'busy', 'busy': false},
      ]);
      handler([
        {'type': 'busy', 'busy': 'no'},
      ]);
      handler([
        {'type': 'other'},
      ]);
      handler([
        {'type': 'request'},
      ]);
      handler(['not a map']);
      handler([]);
      expect(busy, [true, false]);
      expect(observer.isBusy, isFalse);
      expect(records, hasLength(1));
      expect(records.single.status, 503);
      // The default bridge name needs no extra script.
      expect(fake.userScripts, isEmpty);
      expect(fake.evaluatedScripts, isEmpty);

      observer.dispose();
      observer.dispose();
      expect(fake.handlers, isEmpty);
      handler([_report]);
      expect(records, hasLength(1));

      // A disposed observer does not attach again.
      observer.onWebViewCreated(controller);
      expect(fake.handlers, isEmpty);
    });

    test('pendingCount and droppedCount ask the page', () async {
      final observer = NetworkActivityObserver();
      expect(await observer.pendingCount(), isNull);
      expect(await observer.droppedCount(), isNull);

      observer.onWebViewCreated(controller);
      fake.evaluate = (_) => 2;
      expect(await observer.pendingCount(), 2);
      expect(fake.evaluatedScripts.last, contains('pending()'));
      fake.evaluate = (_) => '5';
      expect(await observer.droppedCount(), 5);
      expect(fake.evaluatedScripts.last, contains('dropped()'));
      fake.evaluate = (_) => -1;
      expect(await observer.pendingCount(), isNull);
      fake.evaluate = (_) => null;
      expect(await observer.pendingCount(), isNull);
      fake.evaluate = (_) => throw Exception('gone');
      expect(await observer.droppedCount(), isNull);
    });

    test('passes a renamed bridge to the page', () async {
      fake = _FakeController(bridgeName: "my'bridge");
      final observer = NetworkActivityObserver();
      observer.onWebViewCreated(
        InAppWebViewController.fromPlatform(platform: fake),
      );
      await Future<void>.delayed(Duration.zero);

      final expected = NetworkActivityObserver.bridgeNameScriptSource(
        "my'bridge",
      );
      expect(expected, 'window.__forgeNetActivityBridgeName = "my\'bridge";');
      expect(fake.userScripts.single.source, expected);
      expect(fake.evaluatedScripts.single, startsWith(expected));
      expect(fake.evaluatedScripts.single, contains('flush()'));
    });

    test('user script runs at document start with the options', () {
      final observer = NetworkActivityObserver(
        reportMode: NetworkActivityReportMode.all,
        slowThreshold: const Duration(milliseconds: 1500),
        idleDelay: const Duration(milliseconds: 40),
        includeQuery: true,
        maxReportsPerPage: 9,
      );
      final script = observer.userScripts.single;
      expect(script.injectionTime, UserScriptInjectionTime.AT_DOCUMENT_START);
      expect(script.forMainFrameOnly, isTrue);
      for (final option in [
        'var MODE = "all";',
        'var SLOW = 1500;',
        'var IDLE = 40;',
        'var INCLUDE_QUERY = true;',
        'var MAX = 9;',
        "'${NetworkActivityObserver.handlerName}'",
        'window.fetch = function',
        'proto.open = function',
        'proto.send = function',
        "u.username = ''",
        'flutterInAppWebViewPlatformReady',
        '_platformReady',
      ]) {
        expect(script.source, contains(option));
      }
      for (final placeholder in [
        '__MODE__',
        '__SLOW_MS__',
        '__IDLE_MS__',
        '__INCLUDE_QUERY__',
        '__MAX_REPORTS__',
      ]) {
        expect(script.source, isNot(contains(placeholder)));
      }

      final defaults = NetworkActivityObserver().userScripts.single.source;
      expect(defaults, contains('var MODE = "failedOrSlow";'));
      expect(defaults, contains('var SLOW = 3000;'));
      expect(defaults, contains('var INCLUDE_QUERY = false;'));
    });
  });
}

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:flutter_inappwebview_forge_platform_interface/flutter_inappwebview_forge_platform_interface.dart';
import 'package:flutter_inappwebview_forge_windows/flutter_inappwebview_forge_windows.dart';
import 'package:flutter_test/flutter_test.dart';

File _sourceFile(String relativePath) {
  final candidates = [
    File(relativePath),
    File('flutter_inappwebview_forge_windows/$relativePath'),
  ];
  return candidates.firstWhere((file) => file.existsSync());
}

Set<String> _invokedMethods(String source, String channelExpression) {
  final pattern = RegExp(
    RegExp.escape(channelExpression) +
        r"\.invokeMethod(?:<[^(]*>)?\(\s*'(\w+)'",
  );
  return pattern.allMatches(source).map((m) => m.group(1)!).toSet();
}

Set<String> _nativeHandlers(String source) => RegExp(
  r'string_equals\(methodName, "(\w+)"\)',
).allMatches(source).map((m) => m.group(1)!).toSet();

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Windows controller channel contract', () {
    test('every method sent to native has a native handler', () {
      // A Dart override that forwards to a method the native side does not
      // handle surfaces as MissingPluginException in the application.
      final dart = _sourceFile(
        'lib/src/in_app_webview/in_app_webview_controller.dart',
      ).readAsStringSync();
      final instanceHandlers = _nativeHandlers(
        _sourceFile(
          'windows/in_app_webview/webview_channel_delegate.cpp',
        ).readAsStringSync(),
      );
      final staticHandlers = _nativeHandlers(
        _sourceFile(
          'windows/in_app_webview/in_app_webview_manager.cpp',
        ).readAsStringSync(),
      );

      expect(
        _invokedMethods(dart, 'channel?').difference(instanceHandlers),
        isEmpty,
      );
      expect(
        _invokedMethods(dart, '_staticChannel').difference(staticHandlers),
        isEmpty,
      );
    });
  });

  group('Windows controller methods', () {
    const channel = MethodChannel('com.emirkanacar/flutter_inappwebview_test');
    late List<MethodCall> calls;
    late Map<String, dynamic Function(MethodCall)> responses;
    late WindowsInAppWebViewController controller;

    setUp(() {
      calls = [];
      responses = {};
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            calls.add(call);
            final response = responses[call.method];
            if (response != null) {
              return response(call);
            }
            if (call.method == 'getJavaScriptBridgeName') {
              return 'flutter_inappwebview';
            }
            throw MissingPluginException();
          });
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
            const MethodChannel('com.emirkanacar/flutter_inappwebview_manager'),
            (call) async {
              calls.add(call);
              if (call.method == 'getJavaScriptBridgeName') {
                return 'flutter_inappwebview';
              }
              throw MissingPluginException();
            },
          );
      controller = WindowsInAppWebViewController(
        WindowsInAppWebViewControllerCreationParams(id: 'test'),
      );
    });

    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
    });

    test('postUrl loads a form POST through loadUrl', () async {
      responses['loadUrl'] = (_) => true;
      final body = Uint8List.fromList(utf8.encode('a=1&b=2'));

      await controller.postUrl(
        url: WebUri('https://example.com/form'),
        postData: body,
      );

      expect(calls.single.method, 'loadUrl');
      final request = Map<String, dynamic>.from(
        calls.single.arguments['urlRequest'] as Map,
      );
      expect(request['url'], 'https://example.com/form');
      expect(request['method'], 'POST');
      expect(request['body'], body);
      expect(
        (request['headers'] as Map)['Content-Type'],
        'application/x-www-form-urlencoded',
      );
    });

    test('getSelectedText reads the DOM selection', () async {
      responses['evaluateJavascript'] = (_) => jsonEncode('picked');
      expect(await controller.getSelectedText(), 'picked');
      expect(
        calls.single.arguments['source'],
        contains('window.getSelection()'),
      );

      responses['evaluateJavascript'] = (_) => jsonEncode('');
      expect(await controller.getSelectedText(), isNull);
    });

    test('canScrollVertically and canScrollHorizontally use the DOM', () async {
      responses['evaluateJavascript'] = (_) => 'true';
      expect(await controller.canScrollVertically(), isTrue);
      expect(calls.last.arguments['source'], contains('scrollHeight'));

      responses['evaluateJavascript'] = (_) => 'false';
      expect(await controller.canScrollHorizontally(), isFalse);
      expect(calls.last.arguments['source'], contains('scrollWidth'));
    });

    test('reloadFromOrigin reloads without the cache', () async {
      responses['callDevToolsProtocolMethod'] = (_) => '{}';
      await controller.reloadFromOrigin();
      expect(calls.single.arguments['methodName'], 'Page.reload');
      expect(jsonDecode(calls.single.arguments['parametersAsJson'] as String), {
        'ignoreCache': true,
      });
    });

    test('clearCache clears the browser cache', () async {
      responses['callDevToolsProtocolMethod'] = (_) => '{}';
      // ignore: deprecated_member_use
      await controller.clearCache();
      expect(calls.single.arguments['methodName'], 'Network.clearBrowserCache');
    });

    test('saveWebArchive writes an MHTML snapshot', () async {
      final dir = await Directory.systemTemp.createTemp('forge_archive');
      addTearDown(() => dir.delete(recursive: true));
      responses['callDevToolsProtocolMethod'] = (_) =>
          jsonEncode({'data': 'MIME-Version: 1.0'});
      responses['getUrl'] = (_) => 'https://example.com/a?b=c';

      final explicit = '${dir.path}${Platform.pathSeparator}page.mht';
      expect(await controller.saveWebArchive(filePath: explicit), explicit);
      expect(File(explicit).readAsStringSync(), 'MIME-Version: 1.0');
      expect(calls.first.arguments['methodName'], 'Page.captureSnapshot');
      expect(jsonDecode(calls.first.arguments['parametersAsJson'] as String), {
        'format': 'mhtml',
      });

      final auto = await controller.saveWebArchive(
        filePath: dir.path,
        autoname: true,
      );
      expect(auto, isNotNull);
      expect(auto!, endsWith('.mht'));
      expect(File(auto).parent.path, dir.path);
      expect(File(auto).existsSync(), isTrue);

      responses['callDevToolsProtocolMethod'] = (_) => '{}';
      expect(await controller.saveWebArchive(filePath: explicit), isNull);
    });

    test(
      'injectJavascriptFileFromUrl escapes the URL and attributes',
      () async {
        responses['evaluateJavascript'] = (_) => null;
        const url = "https://example.com/a.js?x=');alert(1);//";

        await controller.injectJavascriptFileFromUrl(
          urlFile: WebUri(url),
          scriptHtmlTagAttributes: ScriptHtmlTagAttributes(id: "my'id"),
        );

        final source =
            calls
                    .lastWhere((c) => c.method == 'evaluateJavascript')
                    .arguments['source']
                as String;
        expect(source, contains(jsonEncode(WebUri(url).toString())));
        expect(source, contains(jsonEncode("my'id")));
        expect(source, contains("'onInjectedScriptLoaded'"));
        expect(source, contains("'onInjectedScriptError'"));
        expect(source, isNot(contains("'my'id'")));
      },
    );

    test('Apple-only methods are unimplemented without a channel call', () {
      final staticController = WindowsInAppWebViewController.static();
      final unsupported = <Future<void> Function()>[
        () => controller.hasOnlySecureContent(),
        () => controller.pauseAllMediaPlayback(),
        () => controller.setAllMediaPlaybackSuspended(suspended: true),
        () => controller.closeAllMediaPresentations(),
        () => controller.requestMediaPlaybackState(),
        () => controller.getCameraCaptureState(),
        () => controller.setCameraCaptureState(state: MediaCaptureState.ACTIVE),
        () => controller.getMicrophoneCaptureState(),
        () => controller.setMicrophoneCaptureState(
          state: MediaCaptureState.ACTIVE,
        ),
        () => controller.loadSimulatedRequest(
          urlRequest: URLRequest(url: WebUri('https://example.com')),
          data: Uint8List(0),
        ),
        () => controller.createWebArchiveData(),
        () => controller.pauseTimers(),
        () => controller.resumeTimers(),
        // ignore: deprecated_member_use
        () => controller.findAllAsync(find: 'a'),
        // ignore: deprecated_member_use
        () => controller.findNext(forward: true),
        // ignore: deprecated_member_use
        () => controller.clearMatches(),
        () => staticController.handlesURLScheme('https'),
        () => staticController.clearAllCache(),
        () => staticController.getDefaultUserAgent(),
      ];
      for (final call in unsupported) {
        expect(call, throwsA(isA<UnimplementedError>()));
      }
      expect(calls, isEmpty);
    });
  });
}

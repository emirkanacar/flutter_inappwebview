import 'package:flutter_inappwebview_forge/flutter_inappwebview_forge.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeController extends PlatformInAppWebViewController {
  _FakeController()
    : super.implementation(
        const PlatformInAppWebViewControllerCreationParams(id: 1),
      );
}

NavigationGuardRequest _request(
  String? url, {
  bool mainFrame = true,
  bool? hasGesture,
  NavigationType? type,
}) => NavigationGuardRequest(
  url: url == null ? null : WebUri(url),
  isForMainFrame: mainFrame,
  hasGesture: hasGesture,
  navigationType: type,
);

const _allow = NavigationGuardResult(
  NavigationGuardDecision.allow,
  NavigationGuardReason.allowed,
);

NavigationGuardResult _block(NavigationGuardReason reason) =>
    NavigationGuardResult(NavigationGuardDecision.block, reason);

NavigationGuardResult _external(NavigationGuardReason reason) =>
    NavigationGuardResult(NavigationGuardDecision.openExternally, reason);

void main() {
  group('NavigationGuardRequest', () {
    test('reads scheme and host from raw and parsed URLs', () {
      expect(_request('HTTPS://Example.COM./a').scheme, 'https');
      expect(_request('HTTPS://Example.COM./a').host, 'example.com');
      expect(_request('intent://not:valid_uri').scheme, 'intent');
      expect(_request('intent://not:valid_uri').host, '');
      expect(_request('no-scheme').scheme, '');
      expect(_request(null).scheme, '');
      expect(_request(null).host, '');
    });

    test('is user initiated by gesture or link activation', () {
      expect(_request('https://a.com').isUserInitiated, isFalse);
      expect(
        _request('https://a.com', hasGesture: false).isUserInitiated,
        isFalse,
      );
      expect(
        _request('https://a.com', hasGesture: true).isUserInitiated,
        isTrue,
      );
      expect(
        _request(
          'https://a.com',
          type: NavigationType.LINK_ACTIVATED,
        ).isUserInitiated,
        isTrue,
      );
      expect(
        _request('https://a.com', type: NavigationType.OTHER).isUserInitiated,
        isFalse,
      );
    });

    test('reads a navigation action', () {
      final request = NavigationGuardRequest.fromNavigationAction(
        NavigationAction(
          request: URLRequest(url: WebUri('tel:+123')),
          isForMainFrame: false,
          hasGesture: true,
          isRedirect: true,
        ),
      );
      expect(request.url.toString(), 'tel:+123');
      expect(request.isForMainFrame, isFalse);
      expect(request.hasGesture, isTrue);
      expect(request.isRedirect, isTrue);
    });
  });

  group('AndroidIntentUrl', () {
    test('parses an intent URL with a fallback', () {
      final intent = _request(
        'intent://scan/#Intent;scheme=zxing;package=com.example.scanner;'
        'action=android.intent.action.VIEW;'
        'S.browser_fallback_url=https%3A%2F%2Fexample.com%2Fapp%3Fa%3D1;end',
      ).androidIntent!;
      expect(intent.scheme, 'zxing');
      expect(intent.package, 'com.example.scanner');
      expect(intent.action, 'android.intent.action.VIEW');
      expect(intent.targetUrl.toString(), 'zxing://scan/');
      expect(intent.fallbackUrl.toString(), 'https://example.com/app?a=1');
    });

    test('drops a non-web fallback and handles missing parts', () {
      final intent = AndroidIntentUrl.parse(
        'intent:#Intent;S.browser_fallback_url=javascript%3Aalert(1);'
        'S.bad=%E0%A4%A;end',
      )!;
      expect(intent.fallbackUrl, isNull);
      expect(intent.scheme, isNull);
      expect(intent.targetUrl, isNull);
      expect(AndroidIntentUrl.parse('https://example.com'), isNull);
      expect(_request('https://example.com').androidIntent, isNull);
      final bare = AndroidIntentUrl.parse('intent://x')!;
      expect(bare.package, isNull);
      expect(bare.fallbackUrl, isNull);
    });
  });

  group('InAppWebViewNavigationGuard.evaluate', () {
    test('defaults: https and about load, external schemes open out', () {
      final guard = InAppWebViewNavigationGuard();
      expect(guard.evaluate(_request('https://any.example/')), _allow);
      expect(guard.evaluate(_request('about:blank')), _allow);
      for (final url in [
        'tel:+123',
        'mailto:a@b.c',
        'sms:+1',
        'geo:0,0',
        'market://details?id=x',
        'itms-apps://apps.apple.com/app/id1',
        'intent://scan/#Intent;scheme=zxing;end',
        'TEL:+1',
      ]) {
        expect(
          guard.evaluate(_request(url)),
          _external(NavigationGuardReason.externalScheme),
          reason: url,
        );
      }
      for (final url in [
        'http://example.com/',
        'file:///etc/passwd',
        'data:text/html,hi',
        'javascript:alert(1)',
        'custom://x',
      ]) {
        expect(
          guard.evaluate(_request(url)),
          _block(NavigationGuardReason.schemeNotAllowed),
          reason: url,
        );
      }
      for (final url in [null, 'no-scheme', 'https:///path']) {
        expect(
          guard.evaluate(_request(url)),
          _block(NavigationGuardReason.invalidUrl),
          reason: '$url',
        );
      }
    });

    test('host allow and block lists', () {
      final guard = InAppWebViewNavigationGuard(
        allowedHosts: [' Example.com. ', '*.cdn.example.com'],
        blockedHosts: ['ads.cdn.example.com'],
        allowedSchemes: ['https', 'http'],
      );
      expect(guard.allowedHosts, ['example.com', '*.cdn.example.com']);
      expect(guard.evaluate(_request('https://EXAMPLE.com:8443/x')), _allow);
      expect(guard.evaluate(_request('http://example.com/')), _allow);
      expect(guard.evaluate(_request('https://img.cdn.example.com/')), _allow);
      expect(guard.evaluate(_request('https://a.b.cdn.example.com/')), _allow);
      expect(
        guard.evaluate(_request('https://ads.cdn.example.com/')),
        _block(NavigationGuardReason.blockedHost),
      );
      for (final url in [
        'https://cdn.example.com/',
        'https://www.example.com/',
        'https://example.com.evil.test/',
        'https://evilexample.com/',
        'https://xcdn.example.com/',
      ]) {
        expect(
          guard.evaluate(_request(url)),
          _external(NavigationGuardReason.hostNotAllowed),
          reason: url,
        );
      }

      final strict = InAppWebViewNavigationGuard(
        allowedHosts: ['example.com'],
        hostNotAllowedDecision: NavigationGuardDecision.block,
      );
      expect(
        strict.evaluate(_request('https://other.test/')),
        _block(NavigationGuardReason.hostNotAllowed),
      );

      final blockOnly = InAppWebViewNavigationGuard(blockedHosts: ['bad.test']);
      expect(blockOnly.evaluate(_request('https://good.test/')), _allow);
      expect(
        blockOnly.evaluate(_request('https://BAD.test./')),
        _block(NavigationGuardReason.blockedHost),
      );
    });

    test('sub frames are allowed unless guarded, never opened out', () {
      final open = InAppWebViewNavigationGuard(allowedHosts: ['example.com']);
      expect(
        open.evaluate(_request('https://other.test/', mainFrame: false)),
        _allow,
      );
      expect(open.evaluate(_request('tel:1', mainFrame: false)), _allow);

      final guarded = InAppWebViewNavigationGuard(
        allowedHosts: ['example.com'],
        guardSubFrames: true,
      );
      expect(
        guarded.evaluate(_request('https://example.com/', mainFrame: false)),
        _allow,
      );
      expect(
        guarded.evaluate(_request('https://other.test/', mainFrame: false)),
        _block(NavigationGuardReason.hostNotAllowed),
      );
      expect(
        guarded.evaluate(_request('tel:1', mainFrame: false)),
        _block(NavigationGuardReason.externalScheme),
      );
      expect(
        guarded.evaluate(_request(null, mainFrame: false)),
        _block(NavigationGuardReason.invalidUrl),
      );
    });

    test('external URLs can require a user gesture', () {
      final guard = InAppWebViewNavigationGuard(
        allowedHosts: ['example.com'],
        requireUserGestureForExternal: true,
      );
      expect(
        guard.evaluate(_request('tel:1')),
        _block(NavigationGuardReason.noUserGesture),
      );
      expect(
        guard.evaluate(_request('https://other.test/', hasGesture: false)),
        _block(NavigationGuardReason.noUserGesture),
      );
      expect(
        guard.evaluate(_request('tel:1', hasGesture: true)),
        _external(NavigationGuardReason.externalScheme),
      );
      expect(
        guard.evaluate(
          _request('https://other.test/', type: NavigationType.LINK_ACTIVATED),
        ),
        _external(NavigationGuardReason.hostNotAllowed),
      );
    });

    test('custom scheme lists', () {
      final guard = InAppWebViewNavigationGuard(
        allowedSchemes: ['https', 'myapp'],
        externalSchemes: ['whatsapp'],
      );
      expect(guard.evaluate(_request('myapp://home')), _allow);
      expect(
        guard.evaluate(_request('whatsapp://send')),
        _external(NavigationGuardReason.externalScheme),
      );
      expect(
        guard.evaluate(_request('tel:1')),
        _block(NavigationGuardReason.schemeNotAllowed),
      );
    });
  });

  group('InAppWebViewNavigationGuard.check', () {
    test('returns policies and calls back', () async {
      final opened = <String>[];
      final blocked = <String>[];
      var launchResult = true;
      final guard = InAppWebViewNavigationGuard(
        allowedHosts: ['example.com'],
        onOpenExternally: (request) async {
          opened.add(request.url.toString());
          if (request.scheme == 'mailto') throw Exception('no mail app');
          return launchResult;
        },
        onBlocked: (request, reason) =>
            blocked.add('${reason.name} ${request.url?.rawValue}'),
      );

      expect(
        await guard.check(_request('https://example.com/')),
        NavigationActionPolicy.ALLOW,
      );
      expect(
        await guard.check(_request('tel:1')),
        NavigationActionPolicy.CANCEL,
      );
      expect(
        await guard.check(_request('file:///x')),
        NavigationActionPolicy.CANCEL,
      );
      launchResult = false;
      expect(
        await guard.check(_request('https://other.test/')),
        NavigationActionPolicy.CANCEL,
      );
      expect(
        await guard.check(_request('mailto:a@b.c')),
        NavigationActionPolicy.CANCEL,
      );
      await Future<void>.delayed(Duration.zero);

      expect(opened, ['tel:1', 'https://other.test/', 'mailto:a@b.c']);
      expect(blocked, [
        'schemeNotAllowed file:///x',
        'externalLaunchFailed https://other.test/',
        'externalLaunchFailed mailto:a@b.c',
      ]);
    });

    test('without an external handler, external URLs are blocked', () async {
      final blocked = <NavigationGuardReason>[];
      final guard = InAppWebViewNavigationGuard(
        onBlocked: (_, reason) => blocked.add(reason),
      );
      expect(
        await guard.check(_request('tel:1')),
        NavigationActionPolicy.CANCEL,
      );
      await Future<void>.delayed(Duration.zero);
      expect(blocked, [NavigationGuardReason.externalLaunchFailed]);
    });

    test(
      'decide overrides the rules and falls back on null or error',
      () async {
        final blocked = <NavigationGuardReason>[];
        final opened = <NavigationGuardRequest>[];
        final guard = InAppWebViewNavigationGuard(
          decide: (request) => switch (request.host) {
            'override.test' => NavigationGuardDecision.allow,
            'deny.example.com' => NavigationGuardDecision.block,
            'throws.test' => throw StateError('bug'),
            _ when request.url == null =>
              NavigationGuardDecision.openExternally,
            _ => null,
          },
          allowedHosts: ['*.example.com'],
          hostNotAllowedDecision: NavigationGuardDecision.block,
          onOpenExternally: (request) {
            opened.add(request);
            return true;
          },
          onBlocked: (_, reason) => blocked.add(reason),
        );
        expect(
          await guard.check(_request('https://override.test/')),
          NavigationActionPolicy.ALLOW,
        );
        expect(
          await guard.check(_request('https://deny.example.com/')),
          NavigationActionPolicy.CANCEL,
        );
        expect(
          await guard.check(_request('https://throws.test/')),
          NavigationActionPolicy.CANCEL,
        );
        expect(
          await guard.check(_request('https://www.example.com/')),
          NavigationActionPolicy.ALLOW,
        );
        expect(
          await guard.check(_request(null)),
          NavigationActionPolicy.CANCEL,
        );
        await Future<void>.delayed(Duration.zero);
        expect(blocked, [
          NavigationGuardReason.custom,
          NavigationGuardReason.hostNotAllowed,
          NavigationGuardReason.invalidUrl,
        ]);
        expect(opened, isEmpty);
      },
    );

    test('a throwing onBlocked does not change the policy', () async {
      final guard = InAppWebViewNavigationGuard(
        onBlocked: (_, _) => throw StateError('listener bug'),
      );
      expect(
        await guard.check(_request('file:///x')),
        NavigationActionPolicy.CANCEL,
      );
    });

    test('shouldOverrideUrlLoading reads the navigation action', () async {
      final guard = InAppWebViewNavigationGuard(allowedHosts: ['example.com']);
      final controller = InAppWebViewController.fromPlatform(
        platform: _FakeController(),
      );
      expect(
        await guard.shouldOverrideUrlLoading(
          controller,
          NavigationAction(
            request: URLRequest(url: WebUri('https://example.com/')),
            isForMainFrame: true,
          ),
        ),
        NavigationActionPolicy.ALLOW,
      );
      expect(
        await guard.shouldOverrideUrlLoading(
          controller,
          NavigationAction(
            request: URLRequest(url: WebUri('file:///x')),
            isForMainFrame: true,
          ),
        ),
        NavigationActionPolicy.CANCEL,
      );
    });
  });
}

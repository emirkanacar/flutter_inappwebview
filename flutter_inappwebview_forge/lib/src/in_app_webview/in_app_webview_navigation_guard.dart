import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_inappwebview_forge_platform_interface/flutter_inappwebview_forge_platform_interface.dart';

import 'in_app_webview_controller.dart';

/// What [InAppWebViewNavigationGuard] does with a navigation.
enum NavigationGuardDecision {
  /// Let the WebView load the URL.
  allow,

  /// Cancel the navigation.
  block,

  /// Cancel the navigation and pass the URL to
  /// [InAppWebViewNavigationGuard.onOpenExternally].
  openExternally,
}

/// Why [InAppWebViewNavigationGuard] made a decision.
enum NavigationGuardReason {
  /// The URL passed every rule.
  allowed,

  /// The guard's `decide` callback chose.
  custom,

  /// The navigation has no URL, no scheme, or an `http`/`https` URL without
  /// a host.
  invalidUrl,

  /// The host is in `blockedHosts`.
  blockedHost,

  /// `allowedHosts` is not empty and the host is not in it.
  hostNotAllowed,

  /// The scheme is neither in `allowedSchemes` nor in `externalSchemes`.
  schemeNotAllowed,

  /// The scheme is in `externalSchemes`, such as `tel` or `mailto`.
  externalScheme,

  /// The URL would open externally, but `requireUserGestureForExternal` is
  /// set and the platform did not report a user gesture.
  noUserGesture,

  /// The URL would open externally, but there is no
  /// [InAppWebViewNavigationGuard.onOpenExternally] or it returned `false`
  /// or threw.
  externalLaunchFailed,
}

/// The parts of a navigation the guard decides on.
@immutable
class NavigationGuardRequest {
  /// Creates a request.
  const NavigationGuardRequest({
    required this.url,
    this.isForMainFrame = true,
    this.hasGesture,
    this.isRedirect,
    this.navigationType,
  });

  /// Reads a request from the navigation action a WebView reports.
  factory NavigationGuardRequest.fromNavigationAction(
    NavigationAction action,
  ) => NavigationGuardRequest(
    url: action.request.url,
    isForMainFrame: action.isForMainFrame,
    hasGesture: action.hasGesture,
    isRedirect: action.isRedirect,
    navigationType: action.navigationType,
  );

  /// The URL about to load. Native callbacks may leave it unset.
  final WebUri? url;

  /// Whether the navigation is for the main frame.
  final bool isForMainFrame;

  /// Whether the platform associated a user gesture with the navigation.
  /// Reported on Android only; `null` elsewhere.
  final bool? hasGesture;

  /// Whether the navigation is a server-side redirect, where reported.
  final bool? isRedirect;

  /// The navigation type, where reported (iOS, macOS, and Windows).
  final NavigationType? navigationType;

  /// The URL scheme in lower case, read from the raw URL so that URLs Dart
  /// cannot parse, such as many `intent:` URLs, still have one. Empty when
  /// there is none.
  String get scheme {
    final raw = url?.rawValue ?? '';
    final match = _schemePattern.firstMatch(raw);
    return match == null ? '' : match.group(1)!.toLowerCase();
  }

  static final RegExp _schemePattern = RegExp(r'^([a-zA-Z][a-zA-Z0-9+.\-]*):');

  /// The host in lower case without a trailing dot, or an empty string.
  String get host {
    final value = url;
    if (value == null || !value.isValidUri) return '';
    var host = value.uriValue.host.toLowerCase();
    while (host.endsWith('.')) {
      host = host.substring(0, host.length - 1);
    }
    return host;
  }

  /// Whether the platform reported that a user started the navigation: a
  /// gesture on Android or a link activation on iOS, macOS, and Windows.
  bool get isUserInitiated =>
      hasGesture == true || navigationType == NavigationType.LINK_ACTIVATED;

  /// The parts of an Android `intent:` URL, or `null` for other URLs.
  AndroidIntentUrl? get androidIntent =>
      scheme == 'intent' ? AndroidIntentUrl.parse(url!.rawValue) : null;

  @override
  String toString() =>
      'NavigationGuardRequest(${url?.rawValue ?? 'no url'}'
      '${isForMainFrame ? '' : ', sub frame'})';
}

/// The parts of an Android `intent:` URL, such as
/// `intent://scan/#Intent;scheme=zxing;package=com.example;S.browser_fallback_url=https%3A%2F%2Fexample.com;end`.
@immutable
class AndroidIntentUrl {
  /// Creates the parts.
  const AndroidIntentUrl({
    this.scheme,
    this.package,
    this.action,
    this.targetUrl,
    this.fallbackUrl,
  });

  /// Parses an `intent:` URL; returns `null` when it is not one.
  static AndroidIntentUrl? parse(String value) {
    if (!value.toLowerCase().startsWith('intent:')) return null;
    final marker = value.indexOf('#Intent;');
    final body = marker < 0 ? value : value.substring(0, marker);
    final extras = <String, String>{};
    if (marker >= 0) {
      for (final part in value.substring(marker + 8).split(';')) {
        if (part == 'end') break;
        final equals = part.indexOf('=');
        if (equals <= 0) continue;
        String decoded;
        try {
          decoded = Uri.decodeComponent(part.substring(equals + 1));
        } catch (_) {
          continue;
        }
        extras[part.substring(0, equals)] = decoded;
      }
    }
    final scheme = _nonEmpty(extras['scheme']);
    final rest = body.substring('intent:'.length);
    final fallback = _nonEmpty(extras['S.browser_fallback_url']);
    final fallbackUri = fallback == null ? null : Uri.tryParse(fallback);
    return AndroidIntentUrl(
      scheme: scheme,
      package: _nonEmpty(extras['package']),
      action: _nonEmpty(extras['action']),
      targetUrl: scheme == null || !rest.startsWith('//')
          ? null
          : WebUri('$scheme:$rest'),
      fallbackUrl:
          fallbackUri != null &&
              (fallbackUri.isScheme('https') || fallbackUri.isScheme('http'))
          ? WebUri.uri(fallbackUri)
          : null,
    );
  }

  static String? _nonEmpty(String? value) =>
      value == null || value.isEmpty ? null : value;

  /// The scheme the intent targets, such as `zxing` or `https`.
  final String? scheme;

  /// The Android package that should handle it.
  final String? package;

  /// The intent action, such as `android.intent.action.VIEW`.
  final String? action;

  /// The URL with the intent scheme put back, such as `zxing://scan/`, when
  /// the intent names a scheme.
  final WebUri? targetUrl;

  /// The `S.browser_fallback_url` extra, when it is an `http` or `https`
  /// URL. Check it with [InAppWebViewNavigationGuard.evaluate] before
  /// loading it: navigations started by the app are not passed to the
  /// guard on every platform.
  final WebUri? fallbackUrl;
}

/// A decision and its reason.
@immutable
class NavigationGuardResult {
  /// Creates a result.
  const NavigationGuardResult(this.decision, this.reason);

  /// What the guard does.
  final NavigationGuardDecision decision;

  /// Why.
  final NavigationGuardReason reason;

  @override
  bool operator ==(Object other) =>
      other is NavigationGuardResult &&
      other.decision == decision &&
      other.reason == reason;

  @override
  int get hashCode => Object.hash(decision, reason);

  @override
  String toString() =>
      'NavigationGuardResult(${decision.name}, ${reason.name})';
}

/// Decides which URLs a WebView may load, which open in another app, and
/// which are blocked, from declared host and scheme lists, through
/// `shouldOverrideUrlLoading`.
///
/// ```dart
/// final guard = InAppWebViewNavigationGuard(
///   allowedHosts: ['example.com', '*.example.com'],
///   onOpenExternally: (request) =>
///       launchUrl(request.url!, mode: LaunchMode.externalApplication),
///   onBlocked: (request, reason) => debugPrint('$reason: $request'),
/// );
///
/// InAppWebView(
///   initialUrlRequest: URLRequest(url: WebUri('https://example.com')),
///   initialSettings: InAppWebViewSettings(useShouldOverrideUrlLoading: true),
///   shouldOverrideUrlLoading: guard.shouldOverrideUrlLoading,
/// );
/// ```
///
/// `launchUrl` comes from the `url_launcher` package, which this package
/// does not depend on. `useShouldOverrideUrlLoading` must be `true`, or the
/// WebView never asks the guard.
///
/// The rules, in order, for a main-frame navigation:
///
/// 1. No URL or no scheme: blocked.
/// 2. A scheme in [externalSchemes] (`tel`, `mailto`, `intent`, store
///    links, and so on): opened externally.
/// 3. A scheme not in [allowedSchemes]: blocked. By default only `https`
///    and `about` are allowed, so `http`, `file`, `data`, and `javascript`
///    navigations are blocked.
/// 4. An `http`/`https` host in [blockedHosts]: blocked.
/// 5. [allowedHosts] is not empty and the host is not in it:
///    [hostNotAllowedDecision], opened externally by default.
/// 6. Otherwise: allowed.
///
/// A `decide` callback, when given, runs first and can override the rules.
/// Sub-frame navigations are allowed without checks unless [guardSubFrames]
/// is set; then they follow the same rules but are never opened externally.
///
/// Not covered: the initial URL and URLs the app loads with `loadUrl`
/// (Android does not report them), `POST` navigations and sub-frames on
/// Android, links that open a new window (see `onCreateWindow`), and the
/// Web platform, which has no `shouldOverrideUrlLoading`. The guard holds no
/// WebView state, so one guard can serve several WebViews.
class InAppWebViewNavigationGuard {
  /// Creates a guard.
  ///
  /// Host patterns are either an exact host, `example.com`, or a wildcard,
  /// `*.example.com`, which matches subdomains but not `example.com`
  /// itself. Matching ignores case and port.
  InAppWebViewNavigationGuard({
    Iterable<String> allowedHosts = const [],
    Iterable<String> blockedHosts = const [],
    Iterable<String> allowedSchemes = defaultAllowedSchemes,
    Iterable<String> externalSchemes = defaultExternalSchemes,
    this.hostNotAllowedDecision = NavigationGuardDecision.openExternally,
    this.requireUserGestureForExternal = false,
    this.guardSubFrames = false,
    this.decide,
    this.onOpenExternally,
    this.onBlocked,
  }) : allowedHosts = _patterns(allowedHosts),
       blockedHosts = _patterns(blockedHosts),
       allowedSchemes = _schemes(allowedSchemes),
       externalSchemes = _schemes(externalSchemes),
       assert(hostNotAllowedDecision != NavigationGuardDecision.allow);

  /// The default [allowedSchemes].
  static const List<String> defaultAllowedSchemes = ['https', 'about'];

  /// The default [externalSchemes].
  static const List<String> defaultExternalSchemes = [
    'tel',
    'mailto',
    'sms',
    'facetime',
    'facetime-audio',
    'geo',
    'maps',
    'intent',
    'market',
    'itms-apps',
    'itms-appss',
  ];

  /// Hosts that may load. Empty means every host not in [blockedHosts].
  final List<String> allowedHosts;

  /// Hosts that never load. Checked before [allowedHosts].
  final List<String> blockedHosts;

  /// Schemes the WebView may load, in lower case.
  final Set<String> allowedSchemes;

  /// Schemes handed to [onOpenExternally], in lower case.
  final Set<String> externalSchemes;

  /// What happens to a main-frame `http`/`https` URL whose host is not in a
  /// non-empty [allowedHosts]: [NavigationGuardDecision.openExternally]
  /// (the default) or [NavigationGuardDecision.block].
  final NavigationGuardDecision hostNotAllowedDecision;

  /// Whether a URL opens externally only when the platform reports a user
  /// gesture ([NavigationGuardRequest.isUserInitiated]), so a page cannot
  /// open another app from a script or redirect. Gestures are reported on
  /// Android, and as link activations on iOS, macOS, and Windows; Linux
  /// reports neither, so every external URL is blocked there when this is
  /// set. Android may report no gesture for some real taps.
  final bool requireUserGestureForExternal;

  /// Whether sub-frame navigations are checked. Android does not report
  /// them.
  final bool guardSubFrames;

  /// Decides before the rules. Return `null` to apply the rules. If it
  /// throws, the rules apply.
  final FutureOr<NavigationGuardDecision?> Function(
    NavigationGuardRequest request,
  )?
  decide;

  /// Opens a URL in another app; return whether it did. Not awaited by the
  /// navigation, which is cancelled at once.
  final FutureOr<bool> Function(NavigationGuardRequest request)?
  onOpenExternally;

  /// Called for each navigation the guard blocks, including external URLs
  /// that could not be opened.
  final void Function(
    NavigationGuardRequest request,
    NavigationGuardReason reason,
  )?
  onBlocked;

  static List<String> _patterns(Iterable<String> values) {
    final patterns = <String>[];
    for (final value in values) {
      var pattern = value.trim().toLowerCase();
      while (pattern.endsWith('.')) {
        pattern = pattern.substring(0, pattern.length - 1);
      }
      assert(
        pattern.isNotEmpty &&
            !pattern.contains('/') &&
            !pattern.contains(':') &&
            (!pattern.contains('*') ||
                (pattern.startsWith('*.') &&
                    pattern.lastIndexOf('*') == 0 &&
                    pattern.length > 2)),
        'Invalid host pattern "$value": use "example.com" or "*.example.com".',
      );
      if (pattern.isNotEmpty) patterns.add(pattern);
    }
    return List.unmodifiable(patterns);
  }

  static Set<String> _schemes(Iterable<String> values) => Set.unmodifiable(
    values.map((value) => value.trim().toLowerCase()).where((v) => v != ''),
  );

  static bool _matches(String host, List<String> patterns) {
    for (final pattern in patterns) {
      if (pattern.startsWith('*.')) {
        if (host.endsWith(pattern.substring(1))) return true;
      } else if (host == pattern) {
        return true;
      }
    }
    return false;
  }

  /// Applies the rules to [request], without `decide` or any callback.
  NavigationGuardResult evaluate(NavigationGuardRequest request) {
    final scheme = request.scheme;
    if (scheme.isEmpty) {
      return const NavigationGuardResult(
        NavigationGuardDecision.block,
        NavigationGuardReason.invalidUrl,
      );
    }
    final mainFrame = request.isForMainFrame;
    if (!mainFrame && !guardSubFrames) {
      return const NavigationGuardResult(
        NavigationGuardDecision.allow,
        NavigationGuardReason.allowed,
      );
    }
    if (externalSchemes.contains(scheme)) {
      return _external(request, NavigationGuardReason.externalScheme);
    }
    if (!allowedSchemes.contains(scheme)) {
      return const NavigationGuardResult(
        NavigationGuardDecision.block,
        NavigationGuardReason.schemeNotAllowed,
      );
    }
    if (scheme == 'http' || scheme == 'https') {
      final host = request.host;
      if (host.isEmpty) {
        return const NavigationGuardResult(
          NavigationGuardDecision.block,
          NavigationGuardReason.invalidUrl,
        );
      }
      if (_matches(host, blockedHosts)) {
        return const NavigationGuardResult(
          NavigationGuardDecision.block,
          NavigationGuardReason.blockedHost,
        );
      }
      if (allowedHosts.isNotEmpty && !_matches(host, allowedHosts)) {
        return hostNotAllowedDecision == NavigationGuardDecision.openExternally
            ? _external(request, NavigationGuardReason.hostNotAllowed)
            : const NavigationGuardResult(
                NavigationGuardDecision.block,
                NavigationGuardReason.hostNotAllowed,
              );
      }
    }
    return const NavigationGuardResult(
      NavigationGuardDecision.allow,
      NavigationGuardReason.allowed,
    );
  }

  NavigationGuardResult _external(
    NavigationGuardRequest request,
    NavigationGuardReason reason,
  ) {
    if (!request.isForMainFrame) {
      return NavigationGuardResult(NavigationGuardDecision.block, reason);
    }
    if (requireUserGestureForExternal && !request.isUserInitiated) {
      return const NavigationGuardResult(
        NavigationGuardDecision.block,
        NavigationGuardReason.noUserGesture,
      );
    }
    return NavigationGuardResult(
      NavigationGuardDecision.openExternally,
      reason,
    );
  }

  /// Decides a navigation. Pass it as `shouldOverrideUrlLoading`.
  Future<NavigationActionPolicy?> shouldOverrideUrlLoading(
    InAppWebViewController controller,
    NavigationAction navigationAction,
  ) => check(NavigationGuardRequest.fromNavigationAction(navigationAction));

  /// Decides [request] with `decide` and the rules, calls [onBlocked] or
  /// starts [onOpenExternally], and returns the policy for the WebView.
  Future<NavigationActionPolicy> check(NavigationGuardRequest request) async {
    NavigationGuardResult? result;
    final custom = decide;
    if (custom != null) {
      try {
        final decision = await custom(request);
        if (decision != null) {
          result = NavigationGuardResult(
            decision,
            NavigationGuardReason.custom,
          );
        }
      } catch (_) {
        // Fall back to the rules.
      }
    }
    result ??= evaluate(request);
    if (result.decision == NavigationGuardDecision.openExternally &&
        request.url == null) {
      result = const NavigationGuardResult(
        NavigationGuardDecision.block,
        NavigationGuardReason.invalidUrl,
      );
    }
    switch (result.decision) {
      case NavigationGuardDecision.allow:
        return NavigationActionPolicy.ALLOW;
      case NavigationGuardDecision.block:
        _blocked(request, result.reason);
        return NavigationActionPolicy.CANCEL;
      case NavigationGuardDecision.openExternally:
        unawaited(_openExternally(request));
        return NavigationActionPolicy.CANCEL;
    }
  }

  Future<void> _openExternally(NavigationGuardRequest request) async {
    final open = onOpenExternally;
    var opened = false;
    if (open != null) {
      try {
        opened = await open(request);
      } catch (_) {
        opened = false;
      }
    }
    if (!opened) {
      _blocked(request, NavigationGuardReason.externalLaunchFailed);
    }
  }

  void _blocked(NavigationGuardRequest request, NavigationGuardReason reason) {
    try {
      onBlocked?.call(request, reason);
    } catch (_) {
      // A failing listener must not change the decision.
    }
  }
}

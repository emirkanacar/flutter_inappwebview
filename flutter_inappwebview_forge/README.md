# flutter_inappwebview_forge

A Flutter WebView plugin for Android, iOS, macOS, Windows, Linux, and Web: inline
WebViews, headless WebViews, and in-app browser windows.

## Features

- One Dart API over Android WebView, `WKWebView` (iOS, macOS), WebView2
  (Windows), WPE WebKit (Linux), and an iframe (Web)
- `InAppWebView`, `HeadlessInAppWebView`, and `InAppBrowser`
- JavaScript bridge, user scripts, cookies, storage, downloads, and a
  localhost server
- Keep a WebView alive across routes, or preload it before the route opens
- Helpers for page readiness, JavaScript errors, crash recovery, network
  activity, navigation rules, and auto height

## Requirements

| Target | Minimum |
| --- | --- |
| Flutter / Dart | Flutter 3.41, Dart 3.8 (tested on Flutter 3.50) |
| Android | API 24, AGP 7.3 (apps that need API 19-23: stay on 2.1.76) |
| iOS | 15.0, Xcode 15 |
| macOS | 10.14, Xcode 15 |
| Windows | WebView2 runtime; NuGet CLI on `PATH` to build |
| Linux | WPE WebKit development packages |
| Web | The support script in `web/index.html` |

Setup for each platform is in
[Getting started](https://github.com/emirkanacar/flutter_inappwebview/blob/master/documentation/getting-started.md#platform-setup).

## Install

```yaml
dependencies:
  flutter_inappwebview_forge: ^2.1.80
```

```dart
import 'package:flutter_inappwebview_forge/flutter_inappwebview_forge.dart';
```

The platform packages are added automatically. Do not use
`flutter_inappwebview` and `flutter_inappwebview_forge` in the same app.

## Quick start

```dart
class BrowserPage extends StatefulWidget {
  const BrowserPage({super.key});

  @override
  State<BrowserPage> createState() => _BrowserPageState();
}

class _BrowserPageState extends State<BrowserPage> {
  InAppWebViewController? _controller;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: InAppWebView(
          initialUrlRequest: URLRequest(url: WebUri('https://example.com')),
          onWebViewCreated: (controller) => _controller = controller,
          onLoadStop: (controller, url) => debugPrint('Loaded: $url'),
        ),
      ),
    );
  }
}
```

Keep the controller in `State`, and call it only after `onWebViewCreated`.

## Migrating from flutter_inappwebview

Change the dependency and the import; class names stay the same. See the
[migration guide](https://github.com/emirkanacar/flutter_inappwebview/blob/master/documentation/migration-from-upstream.md).

## Documentation

- [Getting started](https://github.com/emirkanacar/flutter_inappwebview/blob/master/documentation/getting-started.md)
- [Using InAppWebView](https://github.com/emirkanacar/flutter_inappwebview/blob/master/documentation/in-app-webview.md)
- [Examples](https://github.com/emirkanacar/flutter_inappwebview/blob/master/documentation/examples.md)
- [Feature guide](https://github.com/emirkanacar/flutter_inappwebview/blob/master/documentation/features.md)
- [Lifecycle and performance](https://github.com/emirkanacar/flutter_inappwebview/blob/master/documentation/lifecycle-and-performance.md)
- [Preload and reuse](https://github.com/emirkanacar/flutter_inappwebview/blob/master/documentation/preload-and-reuse.md)
- [Platform guide](https://github.com/emirkanacar/flutter_inappwebview/blob/master/documentation/platforms.md)
- [Troubleshooting](https://github.com/emirkanacar/flutter_inappwebview/blob/master/documentation/troubleshooting.md)
- [Migrating from flutter_inappwebview](https://github.com/emirkanacar/flutter_inappwebview/blob/master/documentation/migration-from-upstream.md)
- [Deprecated APIs](https://github.com/emirkanacar/flutter_inappwebview/blob/master/documentation/deprecated-api.md)
- [API reference](https://pub.dev/documentation/flutter_inappwebview_forge/latest/)
- [Changelog](CHANGELOG.md)

Report bugs in the
[issue tracker](https://github.com/emirkanacar/flutter_inappwebview/issues).

## License

A fork of [Flutter InAppWebView](https://github.com/pichillilorenzo/flutter_inappwebview),
created by Lorenzo Pichilli and its contributors, maintained by Emirkan Acar.
Apache License 2.0; see [LICENSE](LICENSE) and
[ATTRIBUTION.md](https://github.com/emirkanacar/flutter_inappwebview/blob/master/ATTRIBUTION.md).

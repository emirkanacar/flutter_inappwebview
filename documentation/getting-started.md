# Getting started

## Install

```yaml
dependencies:
  flutter_inappwebview_forge: ^2.1.80
```

```sh
flutter pub get
```

```dart
import 'package:flutter_inappwebview_forge/flutter_inappwebview_forge.dart';
```

The platform packages are endorsed, so they are added automatically. Do not
depend on `flutter_inappwebview` and `flutter_inappwebview_forge` in the same
app.

Requirements: Dart `^3.8.0`, Flutter `>=3.41.0`, Android API 24+, iOS 15+,
macOS 10.14+. The plugin is developed and tested on Flutter 3.50 stable. See
the [Platform guide](platforms.md) for Windows, Linux, and Web.

## First WebView

```dart
import 'package:flutter/material.dart';
import 'package:flutter_inappwebview_forge/flutter_inappwebview_forge.dart';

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
          onReceivedError: (controller, request, error) {
            if (request.isForMainFrame ?? false) {
              debugPrint('Error: ${error.description}');
            }
          },
        ),
      ),
    );
  }
}
```

Two rules prevent most problems:

- Keep the controller in `State`. Rebuilding the widget is fine; the native
  WebView is not recreated.
- Do not call controller methods before `onWebViewCreated`.

## Use the controller

```dart
await _controller?.loadUrl(
  urlRequest: URLRequest(url: WebUri('https://example.com/next')),
);

if (await _controller?.canGoBack() ?? false) {
  await _controller!.goBack();
}

final title = await _controller?.evaluateJavascript(source: 'document.title');
```

Navigation callbacks can fire more than once during redirects. Results can be
`null` (for example before the first load, or for cross-origin content on
Web), so handle `null`.

## Platform setup

### Android

Allow network access in `android/app/src/main/AndroidManifest.xml`:

```xml
<uses-permission android:name="android.permission.INTERNET" />
```

`minSdkVersion` must be 24 or higher. For plain `http` URLs, allow cleartext
traffic only for the domains that need it:

```xml
<!-- android/app/src/main/res/xml/network_security_config.xml -->
<network-security-config>
    <domain-config cleartextTrafficPermitted="true">
        <domain includeSubdomains="true">dev.example.com</domain>
    </domain-config>
</network-security-config>
```

```xml
<application android:networkSecurityConfig="@xml/network_security_config">
```

Camera, microphone, and file upload need the matching manifest permissions in
your app. The plugin cannot add them at runtime.

### iOS

For plain `http` URLs, add an ATS exception for that domain only, not a global
one:

```xml
<key>NSAppTransportSecurity</key>
<dict>
    <key>NSExceptionDomains</key>
    <dict>
        <key>dev.example.com</key>
        <dict>
            <key>NSIncludesSubdomains</key>
            <true/>
            <key>NSTemporaryExceptionAllowsInsecureHTTPLoads</key>
            <true/>
        </dict>
    </dict>
</dict>
```

Pages that use the camera or microphone need `NSCameraUsageDescription` and
`NSMicrophoneUsageDescription` in `Info.plist`.

### macOS

In Xcode, enable **Outgoing Connections (Client)** under the App Sandbox
capability of the Runner target.

### Windows

Install the WebView2 runtime on the target machine, and have the NuGet CLI on
`PATH` when you build.

### Linux

Install the WPE WebKit development packages. The package list is in the
[Platform guide](platforms.md#linux).

### Web

The WebView is an iframe. Add the support script to `web/index.html`:

```html
<script
  src="/assets/packages/flutter_inappwebview_forge_web/assets/web/web_support.js"
  defer>
</script>
```

If the app is served from a sub-path, check the real asset path under
`build/web/assets`. Cross-origin pages cannot be read or scripted from the
app.

## Load local files

Declare the files in `pubspec.yaml`:

```yaml
flutter:
  assets:
    - assets/website/
```

Then load the entry page:

```dart
InAppWebView(initialFile: 'assets/website/index.html')
```

Pages that need a real `http://` origin can be served with
[`InAppLocalhostServer`](features.md#serve-local-files-over-http).

## Next steps

- [Using InAppWebView](in-app-webview.md): settings, JavaScript, and the
  bridge.
- [Examples](examples.md): copyable screens and recipes.
- [Lifecycle and performance](lifecycle-and-performance.md): keep a WebView
  alive across routes.

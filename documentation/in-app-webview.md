# Using InAppWebView

`InAppWebView` places a native WebView in the widget tree. This page covers
the parts most apps use. The [API reference](/api/index.html) lists every
setting and callback.

## Initial content

Pass one of these:

```dart
InAppWebView(initialUrlRequest: URLRequest(url: WebUri('https://example.com')))

InAppWebView(initialFile: 'assets/website/index.html')

InAppWebView(
  initialData: InAppWebViewInitialData(
    data: '<h1>Hello</h1>',
    baseUrl: WebUri('https://example.com/'),
  ),
)
```

Load anything later through the controller (`loadUrl`, `loadFile`,
`loadData`).

## Settings

```dart
InAppWebView(
  initialSettings: InAppWebViewSettings(
    javaScriptEnabled: true,
    mediaPlaybackRequiresUserGesture: true,
    disableAutocorrection: true,
  ),
)
```

- Change settings on a live WebView with `controller.setSettings(...)`.
- Settings that select storage (`incognito`, `containerId`) are read once at
  creation. Changing them needs a new WebView.
- A setting a platform does not support is ignored. Check
  `InAppWebViewSettings.isPropertySupported(...)` when the behavior matters.
- `initialOptions` and the `*Options` classes are deprecated. See
  [Deprecated APIs](deprecated-api.md).

Platform-only settings are listed in the [Platform guide](platforms.md).

## Run JavaScript

```dart
final title = await controller.evaluateJavascript(source: 'document.title');

final result = await controller.callAsyncJavaScript(
  functionBody: 'const r = await fetch(url); return r.status;',
  arguments: {'url': 'https://example.com/health'},
);
debugPrint('${result?.value}');
```

Results are nullable. Check their type before you use them.

## JavaScript bridge

Register a handler in Dart, usually in `onWebViewCreated`:

```dart
controller.addJavaScriptHandler(
  handlerName: 'appBridge',
  callback: (arguments) => {'ok': true, 'received': arguments},
);
```

Call it from the page. The call returns a promise:

```javascript
const reply = await window.flutter_inappwebview.callHandler(
  'appBridge',
  {action: 'refresh'},
);
```

The page can call handlers once `flutterInAppWebViewPlatformReady` has fired
on `window`.

The return value is sent with `jsonEncode`. If you already have JSON text,
return `JavaScriptHandlerJsonResult(json)` to skip decoding and encoding. It
is parsed as JSON, never run as code; invalid JSON rejects the promise.

Every page the WebView loads can call your handlers. If the WebView can reach
pages you do not control, validate each argument and restrict the bridge with
`javaScriptBridgeEnabled` and `javaScriptBridgeOriginAllowList`.

## User scripts

Scripts in `initialUserScripts` run on every page load, before or after the
page's own code:

```dart
InAppWebView(
  initialUserScripts: UnmodifiableListView([
    UserScript(
      source: "window.appShell = {version: '1.0'};",
      injectionTime: UserScriptInjectionTime.AT_DOCUMENT_START,
      allowedOriginRules: {'https://example.com/*'},
    ),
  ]),
)
```

Use `AT_DOCUMENT_END` when the script needs the DOM. To change scripts at
runtime, use `controller.addUserScript` and `removeUserScript`.

## Keyboard and screen reader focus (macOS, Windows)

By default, Tab can stop on the WebView without entering the page, and screen
readers cannot read it. Turn on `enableAccessibilityFocus` to fix both:

```dart
InAppWebView(
  initialSettings: InAppWebViewSettings(enableAccessibilityFocus: true),
)
```

- Tab enters the page at its first focusable element (Shift+Tab at its last)
  and leaves it at the end, continuing in Flutter's focus order.
- macOS: clicking the page moves Flutter focus to the WebView, and VoiceOver
  reads the page.
- Windows: Narrator and NVDA can read the page. Their highlight rectangles
  may be offset, because the page is drawn as a Flutter texture.

## Keep the WebView alive

Creating a native WebView is expensive, and a new one loses the page state.
Create `InAppWebViewKeepAlive` and `InAppWebViewPreloader` objects outside
`build()`. See [Lifecycle and performance](lifecycle-and-performance.md).

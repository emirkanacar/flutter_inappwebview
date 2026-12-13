# Platform guide

| Platform | Engine | Minimum |
| --- | --- | --- |
| Android | System Android WebView (AndroidX WebKit 1.16) | API 24, AGP 7.3 |
| iOS | `WKWebView` | iOS 15, Xcode 15 |
| macOS | `WKWebView` | macOS 10.14, Xcode 15 |
| Windows | WebView2 | WebView2 runtime, NuGet CLI on `PATH` |
| Linux | WPE WebKit | WPE WebKit development packages |
| Web | `<iframe>` | Any browser Flutter Web supports |

All platforms need Flutter 3.41 or newer; the plugin is tested on Flutter
3.50 stable. Apps that must support Android API
19-23 have to stay on 2.1.76.

## Check support at runtime

Many features depend on the installed WebView, not only on the OS. Check
before you use them:

```dart
// A controller method:
if (InAppWebViewController.isMethodSupported(
  PlatformInAppWebViewControllerMethod.setAudioMuted,
)) {
  await controller.setAudioMuted(muted: true);
}

// A setting:
InAppWebViewSettings.isPropertySupported(
  InAppWebViewSettingsProperty.conversationContext,
);

// An Android WebView provider feature:
await WebViewFeature.isFeatureSupported(WebViewFeature.MUTE_AUDIO);
```

An unsupported call does nothing or returns `null`/`false`; it does not crash
the WebView.

## Android

Behavior of the keyboard, fullscreen, file chooser, and renderer partly
depends on the WebView provider installed on the device. Test on real devices
and note the provider version in bug reports.

Every API below needs the provider feature named next to it.

### Navigate with history control and headers

`navigate` (`NAVIGATION_LISTENER`) can replace the current history entry and
send headers. Without the feature it falls back to `loadUrl`:

```dart
await controller.navigate(
  url: WebUri('https://example.com/account'),
  replaceHistory: true,
  headers: {'X-App-Profile': 'work'},
);
```

### Prerender the likely next page

`prerenderUrl` (`PRERENDER_URL`) loads a page in the background so the next
navigation to it is fast. It costs memory and bandwidth:

```dart
await controller.prerenderUrl(url: WebUri('https://example.com/checkout'));
```

### Back/forward cache

Keeps recent pages in memory so Back is instant
(`BACK_FORWARD_CACHE_SETTINGS`):

```dart
InAppWebViewSettings(
  backForwardCacheEnabled: true,
  backForwardCacheTimeoutSeconds: 60,
  backForwardCacheMaxPagesInCache: 3,
)
```

### Save and restore state

`saveStateWithOptions` limits the saved size and can drop forward history.
Without support it falls back to `saveState`:

```dart
final state = await controller.saveStateWithOptions(
  maxSizeBytes: 512 * 1024,
  includeForwardHistory: false,
);
// Later, on a new WebView before it navigates:
if (state != null) await controller.restoreState(state);
```

### First paint

`onLoadStop` does not mean pixels are on screen. `onVisualStateReady` fires
after a frame has been drawn: after each finished load, or after you call
`postVisualStateCallback`:

```dart
InAppWebView(
  onVisualStateReady: (controller, requestId) {
    // Safe to hide a splash overlay.
  },
)
```

### Profiles

For a WebView with a `containerId`, `ContainerController` can prepare the
profile before the first page:

| Method | Feature |
| --- | --- |
| `preconnect(containerId:, url:)` | `PRECONNECT` |
| `prefetchUrl(containerId:, url:)` | `PROFILE_URL_PREFETCH` |
| `addCustomHeader(containerId:, headerName:, headerValue:)` | `CUSTOM_REQUEST_HEADERS` |
| `warmUpRendererProcess(containerId:)` | `WARM_UP_RENDERER_PROCESS` |

```dart
const profile = 'work';
final containers = ContainerController.instance();

// Start the renderer process before the first WebView of this profile.
await containers.warmUpRendererProcess(containerId: profile);

// Send a header with every request to example.com from this profile.
await containers.addCustomHeader(
  containerId: profile,
  headerName: 'X-App-Profile',
  headerValue: profile,
  originRules: {'https://example.com'},
);

// Open the connection and fetch the page ahead of time.
await containers.preconnect(containerId: profile, url: 'https://example.com');
await containers.prefetchUrl(
  containerId: profile,
  url: 'https://example.com/dashboard',
);

// Then create the WebView with the same profile.
InAppWebView(initialSettings: InAppWebViewSettings(containerId: profile));
```

Each call returns `false` when the provider does not support it.

### Restrict WebView construction

`useWebViewBuilder` (`WEBVIEW_BUILDER`) builds a WebView whose JavaScript
bridge only works for the listed origins. It is read at creation:

```dart
InAppWebViewSettings(
  useWebViewBuilder: true,
  webViewBuilderOriginAllowList: {'https://example.com'},
)
```

### Filter request interception

With `useShouldInterceptRequest`, every resource request waits for Dart. Limit
it to the URLs you need (Java regular expressions, partial match):

```dart
InAppWebViewSettings(
  useShouldInterceptRequest: true,
  shouldInterceptRequestUrlFilter: [r'^https://api\.example\.com/'],
)
```

Other requests load normally. An invalid pattern turns the filter off and
logs a warning.

### Process-wide configuration

Apply `ProcessGlobalConfig` once, in `main()`, before any WebView exists. A
second call, or a call after a WebView was created, fails:

```dart
void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (ProcessGlobalConfig.isClassSupported()) {
    await ProcessGlobalConfig.instance().apply(
      settings: ProcessGlobalConfigSettings(
        dataDirectorySuffix: 'my_app',
        // Optional: an AndroidX ProcessGlobalConfig UI-thread startup mode
        // constant. Needs a provider that supports it; ignored otherwise.
        // uiThreadStartupMode: ...,
      ),
    );
  }
  runApp(const MyApp());
}
```

### Service workers

`ServiceWorkerController` is Android-only:

```dart
if (ServiceWorkerController.isClassSupported()) {
  await ServiceWorkerController.instance().setServiceWorkerClient(
    ServiceWorkerClient(
      shouldInterceptRequest: (request) async => null,
    ),
  );
}
```

### Mute

`setAudioMuted` / `isAudioMuted` need `MUTE_AUDIO`.

### 16 KB page size

The Android package has no native libraries of its own. Check your release
build for 16 KB alignment anyway, because the Flutter engine and other
plugins add some. From a checkout of this repository:

```bash
tool/check_android_16k_alignment.sh build/app/outputs/bundle/release/app-release.aab
```

## iOS and macOS

Popups, focus, fullscreen, and authentication sheets depend on the app's
scene and window setup; test them on the OS versions you support.

| API | Minimum |
| --- | --- |
| `setAudioMuted` / `isAudioMuted` | iOS 15, macOS 12 |
| `FindInteractionController.findString` (find without the system UI) | iOS 14, macOS 11 |
| `isLockdownModeEnabled` setting | iOS 16, macOS 13 |
| `CookieManager.setCookiePolicy` / `getCookiePolicy` | iOS 17, macOS 14 |
| `CookieManager.addCookieChangedListener` | iOS, macOS |
| `obscuredContentInsets` setting | iOS 26, macOS 26 |
| `fetchWebViewData` / `restoreWebViewData` (session storage) | iOS 26, macOS 26 |
| `isBlockedByScreenTime` | iOS 26, macOS 26 |
| `conversationContext` setting (Smart Reply) | iOS 26 |
| `writingToolsBehavior`, `allowsInlinePredictions` settings | Where the OS has them |

### Lockdown Mode

```dart
InAppWebView(
  initialSettings: InAppWebViewSettings(
    // null: follow the system setting (default).
    // true: harden this WebView, for example for untrusted pages.
    // false: exempt it, for example for your own pages.
    isLockdownModeEnabled: true,
  ),
)
```

A change made with `setSettings` applies from the next navigation.

### Content under bars (iOS 26, macOS 26)

`obscuredContentInsets` tells the page which edges are covered by your own
toolbars, so it can lay out content and fixed elements around them:

```dart
InAppWebViewSettings(
  obscuredContentInsets: const EdgeInsets.only(top: 56, bottom: 80),
)
```

### Save and restore session storage (iOS 26, macOS 26)

```dart
final data = await controller.fetchWebViewData(
  dataTypes: {WebViewDataType.SESSION_STORAGE},
);

// Later, on a new WebView of the same site:
if (data != null) await controller.restoreWebViewData(data: data);
```

### Screen Time (iOS 26, macOS 26)

```dart
if (await controller.isBlockedByScreenTime()) {
  // The page is blocked by a Screen Time limit; show your own message.
}
```

### Cookie policy and changes

```dart
final cookies = CookieManager.instance();

// Stop storing and sending cookies, without deleting existing ones.
await cookies.setCookiePolicy(policy: HTTPCookieStorePolicy.DISALLOW);

await cookies.addCookieChangedListener((changed) {
  debugPrint('Cookies changed: ${changed.length}');
});
// Call removeCookieChangedListener when you are done.
```

Pass `webViewController` to target that WebView's data store, for example a
container.

### Find text

```dart
final find = FindInteractionController();
// Pass it to InAppWebView(findInteractionController: find).

final found = await find.findString(find: 'invoice', caseSensitive: false);
```

Other platforms use `findAll` and `findNext`.

### Smart Reply context (iOS 26)

```dart
InAppWebViewSettings(
  conversationContext: {
    'type': 'message',
    'threadIdentifier': 'thread-1',
    'entries': [
      {'text': 'Hello', 'senderIdentifier': 'user', 'entryIdentifier': 'e1'},
    ],
  },
)
```

The keys follow Apple's WebKit API.

### macOS

Enable **Outgoing Connections (Client)** in the App Sandbox. For keyboard and
VoiceOver access to the page, see
[keyboard and screen reader focus](in-app-webview.md#keyboard-and-screen-reader-focus-macos-windows).

## Windows

The WebView2 runtime is updated separately from your app; note its version
in bug reports. Native downloads, context menu items, and
`deleteBrowsingData` are supported. `onHideContextMenu` is not called. For
Narrator and NVDA support, see
[keyboard and screen reader focus](in-app-webview.md#keyboard-and-screen-reader-focus-macos-windows).

## Linux

Linux renders with WPE WebKit and needs these development packages, found
through `pkg-config`:

- GTK 3, libepoxy, libsecret, Wayland server, and libwpe;
- `wpe-webkit-2.0` with `wpe-platform-2.0` and `wpe-platform-headless-2.0`
  (recommended), or `wpe-webkit-1.1`/`1.0` with `wpebackend-fdo-1.0`.

Package names differ between distributions. Check what is installed:

```bash
pkg-config --modversion wpe-webkit-2.0 wpe-platform-2.0 gtk+-3.0 epoxy libsecret-1
```

If CMake fails, its error lists the packages it looked for. Building WPE from
source is described in
[`WPE_BACKEND.md`](https://github.com/emirkanacar/flutter_inappwebview/blob/master/flutter_inappwebview_forge_linux/WPE_BACKEND.md).

Linux uses `setMuted` / `isMuted` instead of `setAudioMuted`. There is no
`InAppBrowser` and no native download job.

## Web

The WebView is an `<iframe>`. Add the support script described in
[Getting started](getting-started.md#web).

- Browsers block access to cross-origin pages: the URL, title, DOM, and
  JavaScript of such a page are not available, and helpers that use the
  bridge (`PageSettledObserver`, `InAppWebViewAutoHeight`, ...) need a
  same-origin page.
- There is no `shouldOverrideUrlLoading`, no crash callback, and no
  `InAppLocalhostServer`.
- Apps can be built with `flutter build web --wasm`.
- Restrict the iframe with `iframeSandbox`. `{Sandbox.ALLOW_ALL}` omits the
  `sandbox` attribute; an empty set is the most restrictive:

  ```dart
  InAppWebViewSettings(
    iframeSandbox: {Sandbox.ALLOW_SCRIPTS, Sandbox.ALLOW_SAME_ORIGIN},
  )
  ```
- If Flutter widgets drawn over the iframe miss pointer events, use a
  pointer-interception widget in your app.

# Changelog

Highlights for app developers. Every change is listed in the
[package changelog](https://github.com/emirkanacar/flutter_inappwebview/blob/master/flutter_inappwebview_forge/CHANGELOG.md).

## 2.1.81 - 2026-12-24

Includes everything listed under 2.1.80, which was not published on pub.dev.

- iOS: no more "Completion handler ... was not called" crash when a Dart reply
  never arrives, for example while the app goes to the background
  ([Forge #31](https://github.com/emirkanacar/flutter_inappwebview/issues/31),
  fixed by [@josephcavanna](https://github.com/josephcavanna)). JavaScript
  panels and closed downloads are always answered as well (also on macOS).
- New Dart helpers: `InAppWebViewCrashRecovery`, `InAppWebViewNavigationGuard`,
  `InAppWebViewAutoHeight`, `NetworkActivityObserver`,
  `JavaScriptErrorObserver`, and `PageSettledObserver`.
- `takeScreenshot` accepts a `ScreenshotCancellationSignal`; Android adds
  `drawScaled` and `usePixelCopy`, which captures playing video.
- JavaScript handlers can return `JavaScriptHandlerJsonResult`. Handler results
  are parsed as JSON instead of run as code.
- iOS, macOS, and Linux: content blockers fail closed. Invalid rules stop
  loading instead of running the page unblocked.
- iOS: `isLockdownModeEnabled: false` no longer freezes the app on iOS 27.
- Android: safer dispose, renderer-crash, and JavaScript dialog handling.
- Windows: many controller methods work instead of throwing
  `MissingPluginException`; fixes for app quit, KeepAlive reattach, focus on
  click, and malformed channel arguments.
- Linux and Windows: fix app builds failing at CMake generation.
- Web: compiled JS and Wasm builds no longer fail with
  `LateInitializationError`. HTML from `loadData`/`initialData` is now
  same-origin with the app by default: load untrusted HTML with an
  `iframeSandbox` that leaves out `Sandbox.ALLOW_SAME_ORIGIN`.
- Requires Flutter 3.41.0 or newer.
- Ships with platform-interface 1.1.25, Android 1.0.59, iOS 2.1.39,
  macOS 1.1.14, Windows 1.0.18, Linux 1.0.11, and Web 1.0.6.

## 2.1.80 - 2026-11-14

- `WebStorageManager.deleteBrowsingData()` and
  `deleteBrowsingDataForSite(site:)` delete the complete browsing data set
  (cookies, cache, DOM storage, IndexedDB, service workers) for all sites or
  for one site and its subdomains. Supported on Android
  (`WebViewFeature.DELETE_BROWSING_DATA`), iOS, macOS, and Linux; Windows
  supports `deleteBrowsingData` only. Check `isMethodSupported` first.
- `WebStorageManager.removeDataModifiedSince` now removes the expected data
  on iOS, macOS, and Linux (the timestamp unit was misread natively).
- Windows: `ContextMenu` custom items, `hideDefaultSystemContextMenuItems`,
  `onCreateContextMenu`, and `onContextMenuActionItemClicked` are supported.
  `onHideContextMenu` is not called on Windows.
- Android: `ContainerController.warmUpRendererProcess(containerId:)` starts
  a profile's renderer process before its first WebView
  (`WebViewFeature.WARM_UP_RENDERER_PROCESS`).
- iOS 16+ / macOS 13+: `InAppWebViewSettings.isLockdownModeEnabled` enables
  Lockdown Mode for one WebView or exempts it from the system setting.
- iOS 17+ / macOS 14+: `CookieManager.setCookiePolicy` / `getCookiePolicy`
  with `HTTPCookieStorePolicy` stop a cookie store from storing and sending
  cookies without deleting them.
- iOS: `InAppWebViewSettings.writingToolsBehavior` is applied again.
- iOS, macOS, and Windows: a missing or wrong-type required channel argument
  throws a `PlatformException` (code `invalid_arguments`) instead of crashing
  the app (#2856).
- Android: native code unreachable with `minSdk 24` was removed. No behavior
  change.
- Ships with platform-interface 1.1.24, Android 1.0.58, iOS 2.1.38,
  macOS 1.1.13, Windows 1.0.17, Linux 1.0.10, and Web 1.0.5.

## 2.1.79 - 2026-11-13

- Web: `iframeSandbox: Sandbox.ALLOW_ALL` no longer renders the most
  restrictive `sandbox="null"`; the `sandbox` attribute is now omitted.
- `getHtml` logs (via `debugPrint`) when the `file://` asset fallback cannot
  read the Flutter asset instead of swallowing the error.
- Resolve the pub.dev static-analysis findings in every package and add a
  platform-interface example. No public API change.
- Ships with platform-interface 1.1.23, Android 1.0.57, iOS 2.1.37,
  macOS 1.1.12, Windows 1.0.16, Linux 1.0.9, and Web 1.0.5.

## 2.1.78 - 2026-11-13

- Fix iOS and macOS builds on Xcode 27 / Swift 6.4
  ([Forge #2](https://github.com/emirkanacar/flutter_inappwebview/issues/2)): `obscuredContentInsets` now uses the SDK
  `UIEdgeInsets` / `NSEdgeInsets` type, and macOS no longer exposes an
  internal cookie-store default argument or stores the macOS 14-only
  `ContainerManager` directly. No Dart API change.
- Ships with iOS 2.1.36 and macOS 1.1.11.

## 2.1.77 - 2026-08-21

- Continue native WebView API gap coverage: Android NavigationParameters
  + Profile `preconnect`, BFCache depth settings, opt-in WebViewBuilder,
  `saveStateWithOptions`, ProcessGlobalConfig UI-thread startup mode,
  Windows `DownloadJobController` parity, and iOS 26
  `conversationContext` (Smart Reply).
- **Android breaking floor:** `minSdkVersion` is now **24** and AndroidX
  WebKit is `1.16.0`. Stay on 2.1.76 for API 19–23 hosts.
- Ships with platform-interface 1.1.22, Android 1.0.56, iOS 2.1.35,
  Windows 1.0.15, and macOS 1.1.10.

## 2.1.76 - 2026-08-21

- Add `setAudioMuted` / `isAudioMuted`, opt-in native
  `DownloadJobController` downloads, Android `onVisualStateReady`,
  iOS/macOS cookie observers, `findString`, Android Profile headers
  and prefetch, feature-gated AndroidX WebKit 1.15 navigation APIs,
  and iOS 26 obscured-content / session-storage helpers.
- A `null` `onDownloadStarting` response remains notify-only.
- Ships with platform-interface 1.1.21, Android 1.0.55, iOS 2.1.34, and
  macOS 1.1.10. Android `minSdk 19` is unchanged.

## 2.1.75 - 2026-08-21

- Deprecated, still present: `InAppWebViewGroupOptions` / `*Options`,
  `initialOptions`, `setOptions` / `getOptions`, `onLoadError` /
  `onLoadHttpError`, `onDownloadStart` / `onDownloadStartRequest`,
  `androidOn*` / `iosOn*` callbacks, `clearCache()`, `findAllAsync`,
  `JavaScriptHandlerCallback`, and `IOS*` / `Android*` type aliases. Use the
  current names in [Deprecated APIs](deprecated-api.md). Removal needs a
  major version; see the
  [migration plan](https://github.com/emirkanacar/flutter_inappwebview/blob/master/docs/deprecated-api-migration-plan.md).
- Deprecated `saveFormData` now states that Android Autofill replaced
  WebView form-data saving. It is a no-op on API 26+ and has no Dart
  replacement.
- Deprecated `forceDark` / `forceDarkStrategy` remain; use
  `algorithmicDarkeningAllowed`.

## 2.1.74 - 2026-08-21

- iOS `InAppBrowser.openWithSystemBrowser` opens URLs with
  `UIApplication.open(_:options:completionHandler:)` instead of the iOS 27
  SDK-deprecated `canOpenURL` pre-check.

## 2.1.73 - 2026-08-21

- Pub.dev static analysis now uses lowerCamelCase `urls` on
  `prewarmConnections` and explicit `Future<void>` return types on
  `setServiceWorkerClient`.

## 2.1.72 - 2026-08-21

- Flutter web applications can compile with `flutter build web --wasm`.
- Localhost `dart:io` types stay behind `dart.library.io`; Web JavaScript
  bridge values convert to Dart primitives.
- `InAppLocalhostServer` remains unsupported on web.

## 2.1.71 - 2026-08-14

- Added opt-in `InAppWebViewPreloader` for headless startup and reuse through
  `InAppWebView(preloader: ...)`.
- Hardened Android, iOS, macOS, Windows, Linux, and Web keep-alive/headless
  ownership and disposal paths.
- Added cross-platform `disableAutocorrection` behavior for editable HTML
  elements.
- Added the iOS/macOS Universal Link navigation policy while retaining safe
  fallbacks on other platforms.
- Coalesced Web iframe scroll callbacks and avoided duplicate native script
  registration.
- Added lifecycle, ownership-transfer, and settings-performance regression
  coverage.

## 2.1.67 - 2026-08-13

- Added Windows pull-to-refresh support for pages without a vertical scrollbar.

## 2.1.65 - 2026-08-12

- Added persistent `ContainerController` support for platform data profiles.

## 2.1.57 - 2026-08-12

- Added the additive `InAppWebViewController.bridgeEvents` helper while
  preserving existing JavaScript handler behavior.

## Compatibility

Deprecated APIs keep working until a major version removes them; see
[Deprecated APIs](deprecated-api.md).

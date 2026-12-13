# Deprecated APIs

The old `*Options` classes, `android*`/`ios*` callbacks, and `IOS*`/`Android*`
type names still compile, so existing code keeps working. They will be
removed in a future major version. Use the current names below in new code;
the analyzer shows a `deprecated_member_use` warning for each old name.

`shouldAllowDeprecatedTLS` is not deprecated; the name refers to TLS 1.0 and
1.1.

## Options to Settings

| Deprecated | Current |
| --- | --- |
| `initialOptions` | `initialSettings` |
| `InAppWebViewGroupOptions`, `InAppWebViewOptions`, `AndroidInAppWebViewOptions`, `IOSInAppWebViewOptions` | `InAppWebViewSettings` |
| `setOptions` / `getOptions` | `setSettings` / `getSettings` |
| `InAppBrowserClassOptions`, `InAppBrowserOptions`, Android/iOS variants | `InAppBrowserClassSettings` / `InAppBrowserSettings` |
| `ChromeCustomTabsOptions`, `SafariOptions`, `ChromeSafariBrowserClassOptions` | `ChromeSafariBrowserSettings` |
| `PullToRefreshOptions` | `PullToRefreshSettings` |
| `ContextMenuOptions` | `ContextMenuSettings` |

```dart
InAppWebView(
  initialSettings: InAppWebViewSettings(
    javaScriptEnabled: true,
  ),
)
```

## Before and after

### Error callbacks

```dart
// Before:
// onLoadError: (controller, url, code, message) { ... }

// After:
onReceivedError: (controller, request, error) {
  if (request.isForMainFrame != true) return;
  debugPrint('${error.type}: ${error.description}');
},
```

### Download callbacks

```dart
// Before:
// onDownloadStartRequest: (controller, request) async { ... }

// After:
onDownloadStarting: (controller, request) async {
  return null; // notify-only
  // or return DownloadStartResponse(...);
},
```

### Find-in-page on the controller

```dart
// Before:
// await controller.findAllAsync(find: 'term');

// After:
final find = FindInteractionController();
await find.findAll(find: 'term');
// iOS/macOS alternative:
await find.findString(find: 'term');
```

### Cache clearing

```dart
// Before:
// await controller.clearCache();

// After:
await InAppWebViewController.clearAllCache();
```

## Widget and controller callbacks

| Deprecated | Current |
| --- | --- |
| `onLoadError` | `onReceivedError` |
| `onLoadHttpError` | `onReceivedHttpError` |
| `onDownloadStart`, `onDownloadStartRequest` | `onDownloadStarting` |
| `onLoadResourceCustomScheme` | `onLoadResourceWithCustomScheme` |
| widget `onFindResultReceived` | `FindInteractionController.onFindResultReceived` |
| `onPrint` | `onPrintRequest` |
| `onReceivedIcon` (old signature) | `onFaviconChanged` |
| `androidOnSafeBrowsingHit` | `onSafeBrowsingHit` |
| `androidOnPermissionRequest` | `onPermissionRequest` |
| `androidOnGeolocationPermissionsShowPrompt` / `HidePrompt` | unprefixed names |
| `androidShouldInterceptRequest` | `shouldInterceptRequest` |
| `androidOnRenderProcessGone` / `Responsive` / `Unresponsive` | unprefixed names |
| `androidOnFormResubmission` | `onFormResubmission` |
| `androidOnScaleChanged` | `onZoomScaleChanged` |
| `androidOnReceivedIcon` / `TouchIconUrl` / `JsBeforeUnload` / `ReceivedLoginRequest` | unprefixed names |
| `iosOnWebContentProcessDidTerminate` | `onWebContentProcessDidTerminate` |
| `iosOnDidReceiveServerRedirectForProvisionalNavigation` | unprefixed name |
| `iosOnNavigationResponse` | `onNavigationResponse` |
| `iosShouldAllowDeprecatedTLS` | `shouldAllowDeprecatedTLS` |

## Controller methods and related APIs

| Deprecated | Current |
| --- | --- |
| `clearCache()` | `InAppWebViewController.clearAllCache` |
| `findAllAsync` / `findNext` / `clearMatches` on controller | `FindInteractionController.findAll` / `findNext` / `clearMatches` |
| `getScale` | `getZoomScale` |
| `setSafeBrowsingWhitelist` | `setSafeBrowsingAllowlist` |
| `iosWKPdfConfiguration` | `pdfConfiguration` |
| `iosAllowingReadAccessTo` | `allowingReadAccessTo` |
| `androidHistoryUrl` | `historyUrl` |
| `iosAnimated` | `animated` |
| CookieManager `iosBelow11WebViewController` | `webViewController` |
| Chrome Custom Tabs `addDefaultShareMenuItem` | `shareState` |
| action button `action` | `onClick` |
| `JavaScriptHandlerCallback` | `JavaScriptHandlerFunction` |
| `AndroidInAppWebViewController`, `IOSInAppWebViewController` | `InAppWebViewController` |
| `AndroidWebStorageManager`, `IOSWebStorageManager` | `WebStorageManager` |
| `AndroidCookieManager` | `CookieManager` |
| `AndroidServiceWorkerController` / `AndroidServiceWorkerClient` | unprefixed classes |
| `setOptions` / `getOptions` on controller | `setSettings` / `getSettings` |
| `tRexRunnerHtml` / `tRexRunnerCss` on controller | static `tRexRunnerHtml` / `tRexRunnerCss` on `InAppWebViewController` |

## Settings fields that remain for compatibility

| Deprecated setting | Current guidance |
| --- | --- |
| `clearCache` | Call `InAppWebViewController.clearAllCache` |
| `clearSessionCache` | Call `CookieManager.removeSessionCookies` |
| `forceDark` / `forceDarkStrategy` | Use `algorithmicDarkeningAllowed`. On Android 13+ the old force-dark APIs are no-ops. |
| `saveFormData` | No Dart replacement. Android Autofill replaced WebView form-data saving; the setting is a no-op on API 26+ and is kept only for older Android versions. |

`IOS*` and `Android*` type names (`IOSSafariDismissButtonStyle`,
`AndroidWebViewFeature`, `IOSWKNavigationType`, and the same pattern for other
enums) map 1:1 to the unprefixed type. Use the unprefixed name in new code.

## Android file access

`allowUniversalAccessFromFileURLs: true` is ignored on Android. Serve local
files with `InAppLocalhostServer` or from an HTTPS origin you control.

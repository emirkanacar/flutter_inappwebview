## 1.0.18 - 2026-12-24

- The plugin builds without compiler or CMake warnings: member-shadowing
  names renamed, `std::getenv` replaced with `_dupenv_s`, an explicit status
  code cast, and no `DEPENDS` on the NuGet restore command (CMP0175). The
  WebView2 SDK header's own C4458 is suppressed at its include sites.
- Malformed method-channel calls are logged as errors; the `debugLog` macro
  dropped the error flag.
- A KeepAlive WebView attached again no longer crashes the application on
  the next controller call, and it stays retained after later detaches.
  The reattach renamed the WebView channel to the texture id while the Dart
  controller kept using the keepAliveId, and a second detach destroyed the
  native WebView. A channel handler left registered by a destroyed delegate
  now answers as an unregistered channel instead of reaching freed memory.
- `getZoomScale` returns the current zoom factor after `zoomBy`; it
  returned a cached value that `ZoomFactorChanged` did not update.
- A method call with a missing or wrongly typed argument returns an
  `invalid_arguments` error instead of terminating the application. Plugins
  build without C++ exceptions in `std::get`/`map::at`, so the existing
  guard never ran; the argument helpers now check before reading. This also
  covers `CookieManager`, which reads its arguments in an async callback.
- `disableContextMenu` now stops the context menu when a `ContextMenu` is
  set: no `onCreateContextMenu` event and no custom items.
- `shouldOverrideUrlLoading` reports a clicked link as `LINK_ACTIVATED`, and
  `tel:`, `mailto:` and app-scheme launches go through
  `shouldOverrideUrlLoading` before `onLaunchingExternalUriScheme`, so
  `InAppWebViewNavigationGuard` handles them instead of WebView2's own
  prompt.
- Tab traversal into the page with `enableAccessibilityFocus` keeps working
  after `HardwareKeyboard.clearState`.
- Mouse clicks no longer make the page lose focus, so items of menus that
  close on blur (Google Sheets toolbar menus, MUI autocomplete) can be
  clicked ([#2642](https://github.com/pichillilorenzo/flutter_inappwebview/issues/2642)).
  The inline WebView's hidden host window is now a child of the Flutter view
  instead of an owned top-level window, so WebView2 focus no longer
  deactivates the application window, and a click on the page requests
  Flutter focus only while another Flutter widget holds it. The first click
  after the cursor enters the WebView is sent at the click position instead
  of the last hover position.
- `onProcessFailed` and `onAcceleratorKeyPressed` now fire on Windows for
  `InAppWebView` and `HeadlessInAppWebView`
  ([#2778](https://github.com/pichillilorenzo/flutter_inappwebview/issues/2778)).
  The native side sent both events, but the Windows creation params dropped
  the callbacks. A renderer exit is reported through `onProcessFailed`
  (`RENDER_PROCESS_EXITED`) and `onWebContentProcessDidTerminate`.
- The application process exits after its window is closed with inline
  WebViews mounted ([#2884](https://github.com/pichillilorenzo/flutter_inappwebview/issues/2884)). The texture bridge's
  capture objects were released on the raster thread during engine
  shutdown, which waited on the blocked platform thread; they are now
  released on the platform thread.
- After a minimize and restore, an inline WebView's host window returns to
  the state it had before (hidden for the visually hosted WebView) instead of
  being shown as a top-level window ([#2789](https://github.com/pichillilorenzo/flutter_inappwebview/issues/2789)).
- A pending `evaluateJavascript` or `callAsyncJavaScript` completes when the
  WebView is disposed or its host window is destroyed (`null`, or the error
  `The WebView was disposed before the call completed.`) instead of never
  completing; WebView2 does not answer it after the controller closes.
- `HeadlessInAppWebView.setSize` and `getSize` work instead of throwing
  `MissingPluginException` ([#2778](https://github.com/pichillilorenzo/flutter_inappwebview/issues/2778)).
- `onPermissionRequest` is called for every permission request. The answer
  applies to that request only and is no longer saved in the WebView2
  profile, which stopped later requests for the same origin from reaching
  the app ([#2875](https://github.com/pichillilorenzo/flutter_inappwebview/issues/2875)).
- Build the plugin with `_DISABLE_CONSTEXPR_MUTEX_CONSTRUCTOR` ([#2575](https://github.com/pichillilorenzo/flutter_inappwebview/pull/2575),
  [#2840](https://github.com/pichillilorenzo/flutter_inappwebview/issues/2840)). With the MSVC 17.10 or later STL, a process that loads an older
  `MSVCP140.dll` crashed in `MSVCP140.dll` on the plugin's first mutex lock,
  while a WebView was created.
- `onProcessFailed` reports every frame of the failed process in
  `frameInfos`. The frame iterator advanced twice per loop, so the first
  frame and every second frame after it were missing.
- Controller methods that sent calls the WebView2 side does not handle no
  longer fail with `MissingPluginException`. `postUrl`, `getSelectedText`,
  `canScrollVertically`, `canScrollHorizontally`,
  `injectJavascriptFileFromUrl`, `reloadFromOrigin`, `clearCache`, and
  `saveWebArchive` (MHTML, `.mht`) are implemented with JavaScript or the
  DevTools Protocol; `zoomBy` and `isInFullscreen` get native handlers.
  Apple-only methods (media playback and capture state,
  `loadSimulatedRequest`, `createWebArchiveData`, `pauseTimers`,
  `handlesURLScheme`, `clearAllCache`, `getDefaultUserAgent`, and others)
  now throw `UnimplementedError`.
- At application quit, close each WebView2 controller when its host window
  receives `WM_DESTROY`, while the parent window still exists, instead of in
  the plugin destructor afterwards (`ERROR_INVALID_STATE`, [#2884](https://github.com/pichillilorenzo/flutter_inappwebview/issues/2884)).
  Every channel now uses a plugin messenger that is detached first when the
  plugin is destroyed, so channel teardown no longer calls into the
  engine's disconnected messenger (0xC000041D, [#2957](https://github.com/pichillilorenzo/flutter_inappwebview/pull/2957)).
- With `enableAccessibilityFocus: true`, Narrator and NVDA can read the page
  (the WebView2 UI Automation tree is exposed through the host window,
  `ICoreWebView2CompositionController2::AutomationProvider`), and Tab and
  Shift+Tab move focus into the page and back out to Flutter (`MoveFocus`,
  `MoveFocusRequested`). Links `uiautomationcore`. With the setting off the
  host window and focus behave as before ([#2953](https://github.com/pichillilorenzo/flutter_inappwebview/pull/2953)).
- JavaScript handler results are resolved with `JSON.parse` of a string
  literal instead of being spliced into JavaScript source; invalid JSON
  rejects the `callHandler` promise, and handler error messages are encoded
  as string literals. Supports `JavaScriptHandlerJsonResult` ([#2948](https://github.com/pichillilorenzo/flutter_inappwebview/pull/2948)).
- `takeScreenshot` accepts `cancellationSignal`. A cancelled signal returns
  `null` and discards a late result; the native snapshot is not interrupted
  ([#2910](https://github.com/pichillilorenzo/flutter_inappwebview/pull/2910)).
- Make the native code conform to Visual Studio 18 (MSVC 14.51): define
  `always_false_v`, fix the `to_uppercase`/`to_lowercase` in-place helpers,
  and drop class self-qualification from 18 member declarations (C4596)
  ([#2936](https://github.com/pichillilorenzo/flutter_inappwebview/pull/2936)). The experimental coroutine deprecation
  ([#2937](https://github.com/pichillilorenzo/flutter_inappwebview/pull/2937)) was already silenced.
- Fix the native build of every app that depends on the plugin. The CMake
  target and bundled-library variable still used the upstream names
  (`flutter_inappwebview_windows_plugin`), but Flutter's generated
  `generated_plugins.cmake` links `flutter_inappwebview_forge_windows_plugin`,
  so CMake generation failed. The public header folder is renamed to
  `include/flutter_inappwebview_forge_windows/` to match the generated plugin
  registrant. Found by the new native desktop CI job. The full header path
  is about 190 characters below the app root; keep the app root under about
  70 characters (or build from a `subst` drive) to stay within MSVC's
  260-character path limit.
- Fix compile errors in the `disableAutocorrection` plugin script and the
  proxy bypass list.
- Keep the texture callback and `TextureBridge` alive until Flutter's
  asynchronous `UnregisterTexture` completes. `~CustomPlatformView` freed both
  right after requesting unregistration, so the raster thread could call into
  freed memory when an actively rendering WebView was closed. Capture is now
  stopped first and the resources are released from the completion callback
  ([#2896](https://github.com/pichillilorenzo/flutter_inappwebview/issues/2896)).
- `callHandler` replies no longer throw `std::bad_variant_access` when the
  Dart result is not a string or the reply pointer is null; the JavaScript
  promise resolves with `null` instead (from upstream PR
  [#2938](https://github.com/pichillilorenzo/flutter_inappwebview/pull/2938)).
- Coalesce virtual cursor moves to one `setCursorPos` message per frame
  instead of one per hover sample. Button, touch and wheel input first flush a
  pending move so they use the current position; dispose drops it (from
  upstream PR [#2938](https://github.com/pichillilorenzo/flutter_inappwebview/pull/2938)).

## 1.0.17 - 2026-11-14

- Add `WebStorageManager` on Windows with `deleteBrowsingData()`, which
  clears the default WebView2 profile through
  `ICoreWebView2Profile2::ClearBrowsingDataAll` and returns `false` when the
  runtime does not expose the interface. `WindowsInAppWebViewPlatform` now
  creates `WindowsWebStorageManager`; its `fetchDataRecords`,
  `removeDataFor`, and `removeDataModifiedSince` overrides, which called
  native methods that never existed, were removed, so they throw
  `UnimplementedError` as the capability metadata already stated.
  `deleteBrowsingDataForSite` is not supported (WebView2 has no site-scoped
  clear API).
- Add native `ContextMenu` support for `InAppWebView`,
  `HeadlessInAppWebView`, and `InAppBrowser` through WebView2
  `ContextMenuRequested` (`ICoreWebView2_11`). Custom `menuItems` are
  appended as command items (requires `ICoreWebView2Environment9`) and
  report clicks through `onContextMenuActionItemClicked` with the original
  int or string id; `hideDefaultSystemContextMenuItems` removes the default
  items; `onCreateContextMenu` receives the hit-test type (link, image,
  image link, editable) and extra. The handler is registered only when a
  `ContextMenu` is supplied, so default behavior is unchanged without one,
  and no event is raised while `disableContextMenu` is `true`.
  `onHideContextMenu` is not called because WebView2 has no menu-dismissed
  event. Malformed menu items are skipped instead of throwing.
- Method-channel dispatch now catches the `std::out_of_range` /
  `std::bad_variant_access` thrown by `get_fl_map_value` (and any other C++
  exception) for a missing or wrong-type argument. The call completes with
  an `invalid_arguments` error (a `PlatformException` in Dart) instead of
  terminating the process; a handler that already completed its result is not
  completed twice. Channel names, method names, and payloads are unchanged.
  Native-side counterpart of
  [#2856](https://github.com/pichillilorenzo/flutter_inappwebview/issues/2856).

## 1.0.16 - 2026-11-13

- `getHtml` now logs (via `debugPrint`) when the `file://` asset fallback
  cannot read the Flutter asset instead of swallowing the error.
- Resolve the `flutter analyze` infos reported by the pub.dev static
  analysis check (`this.` qualifiers, empty catches, `print` replaced by
  `debugPrint`, overridden fields replaced by typed getters, super
  parameters, collection literals). No public API or behavior change.

## 1.0.15 - 2026-08-21

- Add Windows `DownloadJobController` parity for WebView2 downloads.
  Returning `DownloadStartResponse(handled: true, resultFilePath: ...)` from
  `onDownloadStarting` registers a native job that emits `onProgressChanged`
  / `onComplete` over
  `com.emirkanacar/flutter_inappwebview_downloadjobcontroller_<id>`. A `null`
  response remains notify-only.
- Depend on platform-interface 1.1.22.

## 1.0.14 - 2026-08-13

- Add `InAppWebViewSettings.disableAutocorrection` support for editable
  content in Windows WebView2.
- Replace duplicate headless and keep-alive IDs deterministically instead of
  silently dropping the newly-created WebView.
- Route WebView2 teardown and keep-alive reattachment through an internal
  lifecycle coordinator; retained WebViews now return to the active ownership
  map with a fresh channel/texture wrapper.
- Gate every WebView2 channel event and callback through the lifecycle
  coordinator so stale post-dispose events are dropped without changing the
  existing method or payload contract.

## 1.0.13 - 2026-08-13

- Add opt-in pull-to-refresh for WebView2 pages without a vertical scrollbar
  through `PullToRefreshSettings.allowWithNoScrollbar`. The gesture verifies
  the document is at the top edge and uses the existing `onRefresh` callback
  ([#2760](https://github.com/pichillilorenzo/flutter_inappwebview/issues/2760)).
  Windows native build and runtime validation remain pending.

## 1.0.12 - 2026-08-13

- Apply per-WebView proxy server and bypass settings to newly created WebView2
  environments. Existing explicit `WebViewEnvironment` instances retain their
  configured proxy options.

## 1.0.11 - 2026-08-12

- Add persistent WebView2 user-data containers through
  `ContainerController` and `InAppWebViewSettings.containerId`.

## 1.0.10 - 2026-08-12

- Serialize WebView2 controller resize, position, visibility, and teardown
  calls and reject late callbacks after disposal, preventing a native crash
  when `put_Bounds` or `put_RasterizationScale` races with `Close()`
  ([#2752](https://github.com/pichillilorenzo/flutter_inappwebview/issues/2752)).
  Windows runtime validation remains pending.

## 1.0.9 - 2026-08-12

- Update the Windows WIL package and apply MSVC `/FS` and experimental
  coroutine compatibility settings for Visual Studio 2026 / MSVC 14.5x
  builds ([#2839](https://github.com/pichillilorenzo/flutter_inappwebview/issues/2839), [#2869](https://github.com/pichillilorenzo/flutter_inappwebview/pull/2869)).
  Windows native build and runtime validation on the affected toolchain
  remain pending.

## 1.0.8 - 2026-08-12

- Dispose the Windows `FindInteractionController` before stopping or closing
  WebView2, preventing child-window teardown from removing find event handlers
  from an invalid controller state ([#2814](https://github.com/pichillilorenzo/flutter_inappwebview/issues/2814)).
  Windows 11/WebView2 multi-window runtime validation remains pending.

## 1.0.7 - 2026-08-08

- Guard headless WebView size callbacks after the WebView2 controller has been released during startup or renderer teardown ([#2778](https://github.com/pichillilorenzo/flutter_inappwebview/issues/2778)).

## 1.0.6 - 2026-08-08

- Guard the InAppBrowser resize callback when the WebView2 controller has already been released during window teardown ([#2736](https://github.com/pichillilorenzo/flutter_inappwebview/issues/2736)).

## 1.0.5 - 2026-08-06

- Add regression coverage confirming `getTitle()` uses the WebView2 document title ([#2725](https://github.com/pichillilorenzo/flutter_inappwebview/issues/2725)).
- Apply `InAppWebViewSettings.pageZoom` through WebView2 `ICoreWebView2Controller.ZoomFactor` and report the effective zoom factor in real settings.

## 1.0.4 - 2026-08-06

- Load Flutter assets through WebView2's restricted virtual HTTPS origin so relative local resources work without an opaque `file:` origin.
- Validate relative asset paths, reject `..` traversal, and percent-encode the virtual asset URL.
- Keep a diagnostic legacy file-navigation fallback for WebView2 runtimes without `ICoreWebView2_3`.
- Add static regression coverage and update the issue triage documentation for [#2872](https://github.com/pichillilorenzo/flutter_inappwebview/issues/2872).

## 1.0.3 - 2026-08-06

- Hide the WebView2 child window when the Flutter window is minimized so it cannot block desktop mouse input in the former application area.
- Emit native minimize/restore events and restore WebView2 visibility and screen position after the window is restored.
- Keep the Windows example's local federated dependency overrides aligned with the repository packages.
- Add regression coverage for the minimize/restore visibility path.

## 1.0.2 - 2026-08-06

- Prevent static WinRT/Composition COM resources from being released during DLL unload; shared resources now use explicit last-instance shutdown and process-lifetime raw pointers.
- Guard `CustomPlatformView` callbacks against disposed widgets and detached render boxes during asynchronous initialization and position reporting.
- Keep the Windows native lifetime fix and lifecycle guards documented for native create/destroy/recreate validation on Windows.

## 1.0.1 - 2026-08-06

- Prevent forward-incompatible WebView2 permission resource values from crashing permission request decoding; known resources remain available to applications.

## 1.0.0

- First `flutter_inappwebview_forge_windows` release as part of the Forge federated plugin.
- Reset the Windows implementation version to `1.0.0`.
- Original project attribution: [Lorenzo Pichilli and contributors](https://github.com/pichillilorenzo/flutter_inappwebview).

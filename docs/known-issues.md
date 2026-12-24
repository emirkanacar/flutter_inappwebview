# Known Issues and Upstream Triage

Last reviewed: 2026-11-21

Source: the provided `issues.csv` snapshot and the [flutter_inappwebview issue tracker](https://github.com/pichillilorenzo/flutter_inappwebview/issues). The CSV is a metadata/title export and contains 125 rows, all marked `OPEN`: 98 bugs, 16 enhancements, 3 showcase entries, and 8 records without a label. All 125 rows were screened; 78 issue records have local implementations or mitigations awaiting real runtime validation, #2709 is source-validated with a focused Dart regression test and has no native runtime gate, #2745 is closed by source review, #2570, #2584, #2598, #2636, #2659, #2680, #2688, #2698, #2713, #2723, #2727, #2753, #2796, #2815, and #2831 are host/platform- or dependency-specific boundaries with no Forge-owned fix, and 30 remain active implementation or reproduction work. The upstream `OPEN` value is retained as export metadata and must not be read as the current local implementation status.

The confidence labels below describe the evidence available during this review:

- **Confirmed path**: the report is consistent with a concrete code path in this repository.
- **Strong report**: the report contains a reproducible scenario and useful native/platform evidence, but the root cause still needs a regression test.
- **Needs reproduction**: the symptom is important, but the report does not yet contain enough evidence to safely change the implementation.
- **Host/platform boundary**: the evidence identifies an external runtime or
  provider failure with no package-owned control point; the upstream record
  remains open for host updates or additional evidence.

For the active backlog, priorities, work packages, and acceptance criteria, see the [open work plan](open-work-plan.md). For locally implemented issues that still need real device, provider, browser, native, or artifact tests, see [runtime-validation-pending.md](runtime-validation-pending.md).

## 2026-12-24 iOS and macOS download not answered after the WebView is released

Found while reviewing the Forge #31 fix; no separate issue record.

Root cause: in `handleNativeDownload` (`InAppWebView.swift`, iOS and macOS)
the default behaviour and the Dart reply both called
`self?.completeNativeDownload(...)`. If the WebView was released before the
answer, WebKit's `decideDestinationUsing` completion handler was never called.

Fix: both closures cancel the download with `completionHandler(nil)` when the
WebView is gone.

Evidence: `test/download_callback_source_test.dart` in the iOS and macOS
packages fails before the fix and passes after it.

Remaining gap: found by source review; no crash was observed, and the case was
not run on a device.

## 2026-12-23 iOS completion handler not called when a reply never arrives (Forge #31)

Forge-repository issue [Forge #31](https://github.com/emirkanacar/flutter_inappwebview/issues/31), not a CSV record. iOS 2.1.37 crashes in production
with `NSInternalInconsistencyException: Completion handler passed to
-[InAppWebView webView:didReceiveAuthenticationChallenge:completionHandler:]
was not called`, reported with the app going to the background.

Root cause: the callback classes in `WebViewChannelDelegate.swift` fall back
to their default behaviour in `deinit` when no reply arrived. They called
`self.defaultBehaviour(nil)`, but the `defaultBehaviour` getter in
`CallbackResult.swift` returns a closure that captures `self` weakly. During
`deinit` that reference is already `nil`, so nothing ran and WebKit's
completion handler was released without being called.

Fix: the 12 `deinit` blocks call `completeDefaultBehaviour(nil)` directly. It
is idempotent, so a callback that was already answered is not answered again.
macOS is not affected: its `CallbackResult` stores the closure.

Evidence: `Tests/CallbackResultTests.swift` (3 tests: no reply, reply,
explicit default) runs the real `CallbackResult` and `BaseCallbackResult`.
`tool/run_ios_native_lifecycle_tests.sh` runs it and also fails if a `deinit`
in `WebViewChannelDelegate.swift` calls `defaultBehaviour(nil)`; that check
failed before the fix and passes after it. The iOS example builds for the
Simulator (Xcode 27.2, Flutter 3.50.1).

Remaining gap: the crash is a race and was not reproduced on a device.

## 2026-12-12 Full Windows diagnostics run and headless transfer

`tool/run_windows_diagnostics.ps1` with the build-warning changes in the
tree (Windows 11 Pro 10.0.26300, WebView2 158.0.4370.61, Visual Studio 2026
/ MSVC 14.52, Flutter 3.44.8): `pub get`, debug and release builds, all
seven `windows_*_diagnostic_test.dart` files, the app-quit build and five
app-quit runs (exit 0, loaded 4/4), and 0 Application Error events.

- The feature test failed once: the context-menu check counted one new
  visible window of another process (`initialPopups=1/0`) while no
  context-menu event fired (`hitsWhileInitiallyDisabled=0`). Two reruns
  gave `0/0`. `foreignVisibleWindowRects` now counts only Chromium windows
  (`Chrome_WidgetWin_*`), so a notification or another application's window
  is not taken for a popup; the context-menu and `<select>` popup checks
  still detect WebView2's popups. Every other step passed in the same run.
- Headless-to-widget transfer (new test in
  `windows_remaining_diagnostic_test.dart`): 10 cycles of a running
  `HeadlessInAppWebView` passed to `InAppWebView(headlessWebView: ...)`; a
  marker set through the headless controller is read through the widget
  controller each time (10/10), and a new WebView works afterwards.

## 2026-12-12 Windows build warnings (#2820, #2672, #2691)

Clean debug and release builds of `flutter_inappwebview_forge/example`
(Visual Studio 2026 / MSVC 14.52, CMake 4, WebView2 SDK from NuGet, Flutter
3.44.8) reported these warnings; after the changes both builds report none:

- CMake CMP0175 (`CMakeLists.txt:32`): `add_custom_command(TARGET ...)`
  for the NuGet restore had a `DEPENDS` argument, which that form ignores.
  Removed; the command runs as before.
- C4002 (`types/channel_delegate.cpp`): `debugLog(errorMessage, true)`
  passed two arguments to the one-argument `debugLog` macro, so the
  `invalid_arguments` log was not marked as an error. The call now uses
  `(debugLog)(...)` with `isError` set.
- C4458 (member shadowed): `id` parameters of the web notification and
  print job controller registry, `settings` of `printCurrentPage` and
  `createPdf`, a structured-binding `id` in the dispose loop, and a local
  `proxySettings` in `InAppWebViewSettings` were renamed. The SDK's own
  `WebView2EnvironmentOptions.h` shadows members in its setters; its three
  include sites wrap it in `#pragma warning(push/disable : 4458/pop)`.
- C4244 (`types/web_resource_response.cpp`): the 64-bit status code is
  cast to `int` explicitly.
- C4996 (`container_manager.cpp`): `std::getenv` replaced with `_dupenv_s`.

MSB8028 ("intermediate directory contains files shared from another
project") appeared only in incremental builds after the same build folder
had been built through another path (a `subst` drive); a clean build in one
path does not report it, so it is not package-owned.

Evidence: clean debug and release builds without warnings; the feature (9)
and remaining (6) Windows diagnostics pass after the change; two source
checks in `flutter_inappwebview_forge_windows/test/runtime_diagnostic_fixes_source_test.dart`.
`flutter pub publish --dry-run` for the Windows package reports only the
uncommitted files and the repository's `pubspec_overrides.yaml` hint.

Remaining: Visual Studio 2022 and Linux builds (#2820, #2672), and the
example's `depend_on_referenced_packages` info in
`flutter_inappwebview_forge_windows/example/lib/main.dart`.

## 2026-12-11 Windows KeepAlive reattach, zoom, and the remaining runtime gates

`flutter_inappwebview_forge/example/integration_test/windows_remaining_diagnostic_test.dart`
(6 tests, real mouse and keyboard input, a local `HttpServer`). Same
environment as the
[feature pass](#2026-12-11-windows-feature-runtime-pass-channel-validation-context-menu-navigation-guard).
All 6 pass after the fixes below; the feature (9) and lifecycle (4)
diagnostics still pass.

KeepAlive reattach crashed the app (defect, fixed):

- The first controller call after a KeepAlive WebView was attached again
  ended in an access violation in `ChannelDelegate::HandleMethodCallGuarded`.
- Root cause, three parts:
  1. On reattach, `InAppWebViewManager::createInAppWebView` called
     `initChannel(textureId)`. The Dart controller of a KeepAlive view keeps
     the keepAliveId as its view id, so it went on calling the old channel,
     whose delegate `initChannel` had just destroyed.
  2. `flutter::MethodChannel` does not unregister its handler when it is
     destroyed, and the handler captured the delegate's `this`, so any call
     on a destroyed delegate's channel reached freed memory.
  3. After a reattach the view sat in `webViews`, so the next `dispose`
     from Dart destroyed the native WebView instead of returning it to
     `keepAliveWebViews`; only the first detach retained it.
- Fix: reattach keeps the keepAliveId channel (no `initChannel`) and records
  the texture id in `attachedKeepAliveIds`; `dispose` of such a view marks
  it detached and moves it back to `keepAliveWebViews`; `disposeKeepAlive`
  drops the record so a later `dispose` destroys an attached view. The
  `ChannelDelegate` handler captures a shared `alive_` flag that the
  destructor clears, and answers `NotImplemented` (as an unregistered
  channel does) once the delegate is gone.
- Evidence: 10 detach/reattach transfers keep the page (a script marker set
  only by the first load is still there 10/10), and Tab/Shift+Tab goes
  button > input a > input b > button and back both before and after the
  transfers.

`getZoomScale` stayed at 1.0 after `zoomBy` (defect, fixed): it returned a
value cached by `ZoomFactorChanged`, which was not raised for the
programmatic change, although the page zoomed (`devicePixelRatio` 1 to 2).
It now reads `ICoreWebView2Controller::get_ZoomFactor`. Evidence: 1.0, 2.0
after `zoomBy(2.0)`, 1.0 after `zoomBy(0.5)`.

Passed without changes:

- #2793 typed bridge events: JS-to-Dart, Dart-to-JS, and the JSON handler.
- PR #2938 `callHandler` replies: `null`, a number, a map and a string reach
  the page; a throwing handler rejects; the page stays responsive.
- Controller channel parity: `isInFullscreen` true after a page
  `requestFullscreen` from a real click and false after `exitFullscreen`;
  `saveWebArchive` writes MHTML (explicit path and autoname);
  `reloadFromOrigin` requests the page again with `Cache-Control:
  no-cache`; `postUrl` sends the form body as a POST.
- #2896: 15 mount/unmount cycles of a page animating with CSS and
  `requestAnimationFrame`, then a WebView still answers.
- PR #2938 hover and click: the hover style is painted while the mouse is
  over the element and removed after the mouse leaves the WebView
  (`mouseleave` once); a click right after a fast sweep lands within 3 px of
  its position (two targets). `matches(':hover')` read through
  `evaluateJavascript` returns `false` even while the hover style is painted,
  so the check uses the screen pixel.

Regression: three source checks in
`flutter_inappwebview_forge_windows/test/runtime_diagnostic_fixes_source_test.dart`.

Not covered: Narrator and NVDA, headless-to-widget transfer on Windows.

## 2026-12-11 Windows feature runtime pass (channel validation, context menu, navigation guard)

Runtime checks for the Windows records that were waiting for a WebView2 run,
in `flutter_inappwebview_forge/example/integration_test/windows_features_diagnostic_test.dart`
(real `mouse_event`/`keybd_event` input, a local `HttpServer`, renderer and
browser processes killed by PID). Environment: Windows 11 Pro 10.0.26300
x64, WebView2 158.0.4370.61, Visual Studio 2026 / MSVC 14.52, Flutter 3.44.8.
All 9 tests pass after the fixes below.

Method-channel argument validation (defect, fixed):

- A `setCookie` call without `name` terminated the app (fast fail
  `0xc0000409`, `FAST_FAIL_INVALID_ARG`; earlier a debug CRT abort). The cdb
  stack ends in `std::_Throw_bad_variant_access` from `get_fl_map_value` in
  `CookieManager::setCookie`.
- Root cause: Flutter's Windows CMake template builds plugins with
  `_HAS_EXCEPTIONS=0`, so `std::get` and `map::at` do not throw on a missing
  key or a wrong type; they fail fast, and `ChannelDelegate`'s try/catch never
  ran. `CookieManager` also reads its arguments inside the async
  default-environment callback, outside that guard.
- Fix: `utils/flutter.h` adds `ChannelArgumentError`, `fl_map_at`,
  `fl_value_as`, `fl_value_as_long`, and `fl_arguments_map`, which check
  before reading and throw `ChannelArgumentError`. `get_fl_map_value` and the
  map/list optional helpers use them. The channel delegates read their
  argument map through `fl_arguments_map`, `ChannelDelegate` catches
  `ChannelArgumentError`, and `CookieManager` catches it in the async
  callback; all return `invalid_arguments`.
- Evidence: missing `name`, a non-string `url`, and no arguments return
  `invalid_arguments` with the key in the message; a valid `setCookie` and
  `getCookie` work afterwards in the same process.

Context menu, `disableContextMenu` (defect, fixed): with a `ContextMenu`
set, `AreDefaultContextMenusEnabled(FALSE)` did not stop
`ContextMenuRequested`, so the event fired and the custom items showed.
`onContextMenuRequested` now marks the event handled and returns when the
setting is on. Evidence: plain text (type 0), link (type 7 with the URL) and
input (type 9) hits; a custom item selected with Down+Enter reaches
`onContextMenuActionItemClicked`; with `disableContextMenu` from
`setSettings` or at creation (with and without a `ContextMenu`) there is no
event and no popup window.

Navigation guard on Windows (two defects, fixed):

- A clicked link reached `shouldOverrideUrlLoading` without
  `LINK_ACTIVATED`, so `requireUserGestureForExternal` blocked every
  off-list host. With `useShouldOverrideUrlLoading` the callback comes from
  `Fetch.requestPaused`, which has no gesture; it now takes the navigation
  type from the matching `NavigationStarting` (same URL, main frame, not a
  redirect).
- `tel:` and other external schemes never reached
  `shouldOverrideUrlLoading` (Fetch pauses only http(s) requests) and
  WebView2 showed its own "open app" prompt, which also swallowed the next
  clicks. `LaunchingExternalUriScheme` now asks `shouldOverrideUrlLoading`
  first when it is enabled: cancel stops the launch, allow continues with
  `onLaunchingExternalUriScheme`.
- Evidence: blocked host, off-list host opened externally, `tel:123` opened
  externally, a page-timer `tel:456` blocked as `noUserGesture`, a redirect
  to a blocked host stopped, an allowed host loaded. A `file:` link from a
  non-file page is refused by Chromium in the renderer and raises no event.
  `evaluateJavascript` cannot stand for a script without a gesture: WebView2
  runs `ExecuteScript` with a user activation.

Passed without changes:

- `onProcessFailed` frame list: killing the renderer of three cross-origin
  iframes reports 3 failures with 3 distinct frames (URLs and names), main
  page alive.
- `InAppWebViewCrashRecovery`: renderer kill reloads, browser kill recreates
  with the same URL, a third failure shows the fallback (`gaveUp`). Windows
  does not report `onScrollChanged`, so the scroll position is not restored
  there; the helper's documentation now says so.
- `injectJavascriptFileFromUrl`: `onLoad` for an asset script (jQuery
  3.3.1), `onError` for a missing file.
- #2948 pre-encoded JSON: valid and map results, invalid JSON and injection
  rejected with `SyntaxError`, a 200000-item array in about 230 ms, a
  throwing handler rejects.
- `deleteBrowsingData`: cookie and localStorage cleared.
- Keyboard focus (#2953, `enableAccessibilityFocus`): Tab goes
  button > input a > input b > button, Shift+Tab back; Win32 focus is on
  `Chrome_WidgetWin_0` while the page has focus. A test-only gap was fixed on
  the way: `HardwareKeyboard.clearState` (called by flutter_test between
  tests) removed the Tab tracker's handler, which was installed once; it is
  now registered again for each web view.

Regression: four source checks in
`flutter_inappwebview_forge_windows/test/runtime_diagnostic_fixes_source_test.dart`.

Not covered: Narrator and NVDA (screen readers cannot be driven by the
test), KeepAlive reattach with Tab focus, Visual Studio 2022 builds.

## 2026-12-10 Windows focus, transparency and input (#2642, #2735, #2577, #2692, #2682)

Checked with real OS input and the composited screen in
`flutter_inappwebview_forge/example/integration_test/windows_input_diagnostic_test.dart`
(`mouse_event`, `keybd_event`, `GetPixel` on the desktop DC). Environment:
Windows 11 Pro 10.0.26300 x64, WebView2 158.0.4370.61, Visual Studio 2026 /
MSVC 14.52, Flutter 3.44.8 (the pinned SDK, installed by FVM) and 3.50.2.

#2642, clicks on blur-dismissed menus lost (defect, fixed):

- Reproduced with a Google Sheets style menu (opens on `mousedown`) and an
  MUI style autocomplete (list closes on input `blur`; the list's
  `mousedown` is cancelled so the input keeps focus). Before the fix the page
  logged window `blur`/`focus` around every click; the autocomplete closed on
  `blur` before `click`, so the option was never selected. The first click
  after the cursor jumped into the WebView also reached the page at (0, 0).
- Root cause, three parts:
  1. The inline host window (the WebView2 controller's parent) was created
     with style 0 and the Flutter view as owner: an owned top-level window.
     When WebView2 took keyboard focus it focused a window inside the host,
     which deactivated the application window; the next click re-activated
     it, and the runner's `WM_ACTIVATE` handler gave Win32 focus back to the
     Flutter view, so WebView2 lost focus.
  2. `onPointerDown` in `custom_platform_view.dart` called
     `_focusNode.requestFocus()` whenever the node had no focus. While
     WebView2 holds Win32 focus the framework parks Flutter focus on the
     root scope, so every click requested view focus and the engine called
     `SetFocus` on the Flutter view.
  3. Mouse button events are sent at the last hover position; a press with
     no hover before it used a stale position.
- Fix:
  - `InAppWebViewManager::createInAppWebView` creates the host with
    `WS_CHILD | WS_CLIPSIBLINGS`, still hidden (the page is drawn by the
    texture). `InAppWebView::setPosition` places a child host in Flutter view
    client coordinates; the old screen-coordinate path stays for any
    top-level host.
  - `_shouldTakeFlutterFocus()`: a page click requests Flutter focus only
    while another Flutter node holds it (not when focus is parked on the
    root scope), so a focused `TextField` still loses focus.
  - `onPointerDown`/`onPointerUp` send the pointer position before the
    button state.
- Evidence: menu item and autocomplete option clicked with no window
  `blur` in the log; a `<select>` popup opens directly below the element
  (element bottom 362, popup top 365, same left edge); real key presses go
  to a Flutter `TextField` and to a page input in turn across four clicks;
  the full diagnostics pass on Flutter 3.44.8 (lifecycle 4/4, minimize
  click-through 5/5, runtime records 7/7, input 5/5, app quit 5/5, no
  Application Error events). Regression: two source checks in
  `flutter_inappwebview_forge_windows/test/runtime_diagnostic_fixes_source_test.dart`
  fail without the fix.
- Not covered: IME candidate window position and multi-monitor setups with
  mixed DPI.

#2735, `transparentBackground` (no defect in Forge): Forge already applies
alpha 0 when the setting is `true` at creation and in `setSettings`. Screen
pixels over a red Flutter backdrop: red with `true` at creation and after
`setSettings(true)`; the page background with `false` at creation and after
`setSettings(false)` (18,18,18, the dark-theme default, on that machine).

#2577, focus and fill by `evaluateJavascript` (not reproduced):
`txt_amount.focus()` makes it `document.activeElement`; the reporter's
script fills the value, dispatches the synthetic focus event and submits the
form (`submitted=100`). Before the user clicks the page
`document.hasFocus()` is `false` and a programmatic `focus()` fires no
`focus` event, as in Chromium for any page without window focus; a
synthetic `dispatchEvent` reaches listeners.

#2692, desktop not clickable while minimized: the #2789 click-through check
covers it (`WindowFromPoint` at the WebView centre returns another process's
window while the app is minimized, 5/5; see the
[2026-12-10 diagnostics](#2026-12-10-windows-runtime-diagnostics-2778-2789-2875-2884)).

#2682, release build crashes on some machines only, debug works: the report
has no stack trace. The symptoms match #2840 (the release plugin uses the
system `MSVCP140.dll`, the debug plugin the debug CRT; one reporter found it
machine-specific), which is fixed and validated with `MSVCP140.dll` 14.30
and a crashing control build. Treated as resolved by #2840; a new report
with a stack would reopen it.

## 2026-12-10 Windows runtime diagnostics (#2778, #2789, #2875, #2884)

First run of the opt-in Windows diagnostics (`tool/run_windows_diagnostics.ps1`,
`flutter_inappwebview_forge/example/integration_test/windows_*_diagnostic_test.dart`).
Environment: Windows 11 Pro 10.0.26300 x64, WebView2 runtime 158.0.4370.61,
Visual Studio 2026 18.13 / MSVC 14.52, `MSVCP140.dll` 14.52, Flutter 3.50.2
(the repository pins 3.44.8 in `.fvmrc`; FVM was not installed).

Defects found and fixed:

- #2789, host window visible after restore: the inline host window is created
  without `WS_VISIBLE` (visual hosting renders into the Flutter view), but
  `InAppWebView::setVisibility(true)` always called
  `ShowWindow(SW_SHOWNOACTIVATE)`. After the first minimize/restore the hidden
  host became a visible top-level window (4 of 5 cycles). `setVisibility(false)`
  now records the host's `WS_VISIBLE` state once, and `setVisibility(true)`
  shows the host only if it was visible before.
- Pending script calls never completed at dispose: WebView2 does not invoke a
  pending `CallDevToolsProtocolMethod` completion after the controller is
  closed, so `callAsyncJavaScript` (and `evaluateJavascript`) Futures hung
  (20 of 20 inline cycles). The WebView2 callbacks also captured the handler
  with `this`. `utils/pending_completions.h` now owns each completion;
  `closeBeforeHostDestroyed()` and the destructor complete the rest once
  (`evaluateJavascript`: `null`; `callAsyncJavaScript`: error
  `The WebView was disposed before the call completed.`). A late WebView2
  callback finds its handler gone and returns without touching the view.
- #2778, headless `setSize`/`getSize`: `HeadlessWebViewChannelDelegate`
  answered only `dispose`, so `HeadlessInAppWebView.setSize` and `getSize`
  threw `MissingPluginException` on Windows. Both are now handled;
  `HeadlessInAppWebView::setSize` also checks the controller and the size.
- #2875, permission decisions saved in the profile:
  `ICoreWebView2PermissionRequestedEventArgs3::SavesInProfile` defaults to
  TRUE, so the first `PermissionResponse` was stored in the WebView2 profile
  and `onPermissionRequest` was not called again for that origin and kind,
  also in later sessions (a second run received no request). The handler now
  sets `SavesInProfile(FALSE)` when the runtime supports Args3, so the app's
  answer applies to that request only, as on the other platforms. Apps that
  relied on WebView2 remembering a decision must store it themselves.
- #2884, process did not exit after application quit (7 of 7 release runs
  before the fix: the window closed, the process stayed). A `cdb` stack of
  the hung debug build showed a deadlock. The main thread (STA) was in
  `FlutterWindow::OnDestroy` -> `FlutterDesktopViewControllerDestroy`, waiting
  for the engine threads. An engine thread was running the plugin's
  asynchronous texture unregistration callback, which destroyed
  `TextureBridgeGpu`; `~TextureBridge` released the Windows.Graphics.Capture
  objects (`remove_Closed`, the capture item and frame pool), and their
  agile references made a cross-apartment call into the main thread
  (`MTAThreadWaitForCall`). `~CustomPlatformView` now calls
  `TextureBridge::ReleaseCapture()` on the platform thread after `Stop()`, so
  the raster thread only releases D3D resources.
- #2778, `onProcessFailed` and `onAcceleratorKeyPressed` never fired on
  Windows. The native side sends both events and the Windows controller
  dispatches them, but `WindowsInAppWebViewWidgetCreationParams` and
  `WindowsHeadlessInAppWebViewCreationParams` had neither parameter, so
  converting the platform params dropped both callbacks. Found when the
  renderer-crash cycles received `onWebContentProcessDidTerminate` but never
  `onProcessFailed` (a `cdb` session showed no native exception). Both
  classes now forward them; `test/creation_params_callbacks_test.dart` checks
  that every callback the controller dispatches is forwarded (3/3 fail on the
  previous sources).

Diagnostic and script defects fixed (no plugin change): the host-window helper
searched only child windows, but the inline host is a top-level window owned
by the Flutter view, so the leak check always passed (`pluginHostWindows`
searches both); the minimize test assumed a visible host; the #2814 test
awaited the opener's `window.open` before pumping the frame that creates the
child (WebView2 blocks the opener until the `NewWindowRequested` deferral
completes); the runner script fell back to a command named `f` without FVM,
exited 0 when no step ran, lost `-d windows` to PowerShell's `-Debug`, and
read `-Only a,b` as one name.

Evidence:

- Diagnostics after the fixes (`build/windows_diagnostics/20261210-211539`):
  lifecycle, minimize-overlay and runtime-records all pass. Inline 20 cycles,
  0 leaked hosts, every pending call answered; child windows 10/10 opened and
  closed, parent alive; headless 20 cycles, sizes applied, no leaked windows;
  InAppBrowser 10/10 `onExit`, no leaked windows; minimize 5/5 hidden while
  minimized and back to the initial (hidden) state; #2872 relative assets,
  #2725 title, #2812 zoom 1.5/2.0, #2875 requests `[3, 4, 11]`, #2760, and the
  Unreleased controller methods pass. No Application Error events.
- App quit after the #2884 fix (`build/windows_diagnostics/20261210-212650`):
  5/5 release runs load two inline, a KeepAlive and a headless WebView and
  exit with code 0; the same three diagnostics pass in that run. The debug
  build also exits with 0.
- Profile build (AOT Dart, optimized native plugin; `flutter test` and
  `flutter drive` do not run desktop integration tests in release mode):
  the lifecycle diagnostic passes 5/5 through `flutter drive --profile` with
  the same results (inline 20 cycles, 0 leaked; child 10/10; headless 20;
  InAppBrowser 10/10).
- #2789 click check added to the minimize diagnostic: `WindowFromPoint` at the
  WebView's centre returns a window of this process before minimizing and a
  window of another process while minimized, 5/5 cycles.
- #2733/#2840 old runtimes: the release application-quit build with
  `MSVCP140.dll`/`VCRUNTIME140*.dll` 14.30.30626 beside `example.exe` and
  WebView2 154.0.4258.62 (Fixed Version, `WEBVIEW2_BROWSER_EXECUTABLE_FOLDER`)
  passes 10/10 (four WebViews, exit 0, no Application Error event; each run
  confirmed both versions were loaded). Control build without
  `_DISABLE_CONSTEXPR_MUTEX_CONSTRUCTOR`: 3/3 crash with `0xC0000005` in
  `MSVCP140.dll` 14.30 before any WebView loads, the #2840 signature.
- #2778 renderer crash: the headless diagnostic now crashes the renderer in
  10 of 20 cycles, alternately with `Page.crash` and by killing the
  `msedgewebview2.exe --type=renderer` process. With the callback fix every
  crash delivers `onProcessFailed` (`RENDER_PROCESS_EXITED`) and
  `onWebContentProcessDidTerminate`, `reload()` loads the page in a new
  renderer, and resize/dispose/recreate leave no window. On Windows a
  renderer exit is reported through these two callbacks;
  `onRenderProcessGone` is raised only when the browser process exits.
- #2760: indicator colours (blue/yellow from the settings, red/green after
  `setColor`/`setBackgroundColor`, hidden after `endRefreshing`); real touch
  through `InjectTouchInput`: one refresh from the top of a no-scrollbar
  page, none from a scrolled page (it scrolls 800 -> 551), none with default
  settings and touch scrolling intact (800 -> 550). A new `flutter create`
  app depending on the local packages builds in release, shows the WebView
  and exits with 0.
- `flutter_inappwebview_forge_windows/test/runtime_diagnostic_fixes_source_test.dart`
  checks the five fixes; the four checks written before the #2884 fix fail
  against the previous native sources.

Remaining gaps:

- #2884/#2957 two engines (Flutter engine boundary): a runner with two
  `FlutterViewController`s, each owning its engine, each window with an
  inline WebView (and a headless one in the second). After `WM_CLOSE` to the
  second window the process crashes with `0xC0000005` in
  `flutter_windows.dll` in 5/5 release runs, before the first engine's
  `reload()`/`evaluateJavascript` completes; the few runs that survive hang
  when the first window closes. A plugin-free app with the same runner
  crashes the same way (5/5, faults in `flutter_windows.dll` at varying
  offsets), as does the plugin build with no WebView in the second engine.
  The Windows plugin keeps no static engine, messenger or registrar pointer.
  The scenario cannot be validated on Flutter 3.50.2; rerun it on a newer
  Flutter (steps in the [test plan](windows-runtime-test-plan.md#two-flutter-engines-2884)).
- Resolved locally by these runs: #2725, #2733, #2736, #2752, #2760, #2778,
  #2789, #2812, #2814, #2840, #2872, #2875. The remaining gates have exact steps in the
  [Windows runtime test plan](windows-runtime-test-plan.md).
- The first runs used Flutter 3.50.2. A full rerun on the pinned 3.44.8
  (installed by FVM) on 2026-12-10 passed, with the #2642 changes in place
  ([details](#2026-12-10-windows-focus-transparency-and-input-2642-2735-2577-2692-2682)).
- `flutter test` in `flutter_inappwebview_forge_windows` fails 6 existing
  source tests on a `core.autocrlf=true` checkout (they search for `\n  }\n`
  in CRLF files); all 38 pass on an LF checkout. Not changed.

## 2026-12-08 Cross-platform and toolchain PR queue review (#2575)

The "Cross-platform stability" and "Toolchain and migration" PR queues were
checked against the current Forge source.

- [#2817](https://github.com/pichillilorenzo/flutter_inappwebview/pull/2817) (Android Java deprecation warnings, batch 1): already covered.
  The Kotlin package uses `Looper.getMainLooper()` for the shared handler,
  and Android 1.0.58 removed the `CookieSyncManager` branches
  ([#2641 and #2685](#2641-and-2685--android-javawebview-deprecation-warning-backlog)).
- [#2722](https://github.com/pichillilorenzo/flutter_inappwebview/pull/2722) (Android Payment Request): already in Forge as
  `paymentRequestEnabled` ([#2660](#2660---android-payment-request--google-pay)).
- [#2756](https://github.com/pichillilorenzo/flutter_inappwebview/pull/2756) (Android custom file chooser, [#2146](https://github.com/pichillilorenzo/flutter_inappwebview/issues/2146)): already in Forge.
  `onShowFileChooser` lets the app return its own file list, and
  `InAppWebViewChromeClient` falls back to the picker intent when the app
  does not handle the request. The rest of that PR's diff is an unrelated
  upstream merge.
- [#2574](https://github.com/pichillilorenzo/flutter_inappwebview/pull/2574) (Xcode 16 `evaluateJavaScript` override): already in Forge.
  The iOS and macOS `InAppWebView` override uses the
  `@MainActor @Sendable` completion handler under a compiler guard.
- [#2575](https://github.com/pichillilorenzo/flutter_inappwebview/pull/2575) (Windows `_DISABLE_CONSTEXPR_MUTEX_CONSTRUCTOR`): ported, see
  below.

Root cause: the MSVC 17.10 STL made the `std::mutex` constructor
`constexpr`. A binary built with that toolset that runs against an older
`MSVCP140.dll` crashes with an access violation in `MSVCP140.dll` on its
first mutex lock. The older DLL can be an app-local copy from another
component or a stale VC++ redistributable, so the crash happens on some
machines and not on others. The Windows plugin locks
`InAppWebViewManager::shared_resources_mutex_` and the controller mutex
while a WebView is created. This matches the creation crash reported in
[#2840](https://github.com/pichillilorenzo/flutter_inappwebview/issues/2840) ([record](#2840-and-2733--windows-native-lifetime-crashes)).

Fix (Windows 1.0.17 Unreleased): the plugin target is built with
`_DISABLE_CONSTEXPR_MUTEX_CONSTRUCTOR`, the workaround Microsoft documents
for this STL change. The mutex constructor is no longer `constexpr`, so the
static `shared_resources_mutex_` is initialized when the DLL loads instead of
at compile time. No mutex in the plugin needs constant initialization.

Evidence: `flutter_inappwebview_forge_windows/test/msvc_mutex_abi_source_test.dart`
fails before the fix and passes after it. All 38 Windows package tests pass
on macOS.

Remaining gap: no Windows build or run. Build the Windows example with MSVC
17.10 or later, then run it on a machine with an older `MSVCP140.dll` to
confirm the #2840 creation crash is gone.

## 2026-12-07 Web/JS PR queue review and Web `loadData` origin (#2792)

The "Web and JavaScript bridge" PR queue was checked against the current
Forge source.

- [#2794](https://github.com/pichillilorenzo/flutter_inappwebview/pull/2794) (`bridgeEvents` and typed handler helpers): already in Forge as
  [#2793](https://github.com/pichillilorenzo/flutter_inappwebview/issues/2793) (root package 2.1.57), with Web JS/Wasm,
  Android, iOS and macOS runtime runs.
- [#2715](https://github.com/pichillilorenzo/flutter_inappwebview/pull/2715) (AJAX interception in iframes) is not ported. It sets the
  interception flag on `window.top` instead of the frame's own window. In a
  same-origin iframe that overwrites the top window's flag, so a frame that
  loads later turns interception back on after the app switched it off at
  runtime. In a cross-origin iframe, reading the bridge object on `window.top`
  throws a `SecurityError` and the rest of the script never runs. Interception
  stops there only because of that exception. Apps that need to keep AJAX
  interception out of third-party frames, such as captchas, already have
  `pluginScriptsForMainFrameOnly` and `pluginScriptsOriginAllowList`.
- [#2495](https://github.com/pichillilorenzo/flutter_inappwebview/pull/2495) (move `web_support.js` functions to Dart) is not ported. It is a
  refactor with no behavior change, and the bundle is now built from
  `web_support/src` and checked by the #2955 bundle test.
- [#2792](https://github.com/pichillilorenzo/flutter_inappwebview/pull/2792) (Web `loadData` origin) is fixed, see below. The 2.0.7 row of
  the resolution log lists this PR next to #2737, but the `data:` URI was
  still in place.

Root cause: `loadData` and `initialData` put HTML in a `data:` URI. A `data:`
document always has an opaque origin, so `evaluateJavascript` returned
`null`, `onConsoleMessage`, `onLoadStop`, `getUrl`, `reload` and history
calls did nothing, and the JavaScript bridge was never injected. No error
reached the app.

Fix (Web 1.0.5 Unreleased): `iframeDataSource` (`lib/web/iframe_data_source.dart`)
puts `text/html` data (any case, with parameters) in the iframe's `srcdoc`
attribute. Other MIME types keep a `data:` URL, because `srcdoc` is always
parsed as HTML. URL and file loads go through `_setIFrameSrc`, which removes
`srcdoc` first, since `srcdoc` wins over `src`. `reload` sets `srcdoc` again
instead of using the document's location. `getUrl` (before the document
loads) and `getOriginalUrl` report `about:srcdoc` while a `srcdoc` document is
loaded.

Threat-model decision (2026-12-07, maintainer): a `srcdoc` document gets
the origin that the iframe sandbox allows. The default Web sandbox is none,
so `loadData` HTML now runs with the app's origin and can reach the app's
storage, cookies and DOM, like a same-origin `loadUrl` page. Content the app
does not trust must be loaded with an `iframeSandbox` that leaves out
`Sandbox.ALLOW_SAME_ORIGIN`. The document then keeps an opaque origin, and
`evaluateJavascript` fails closed as before. No new setting was added.

Evidence:

- `flutter_inappwebview_forge_web/test/load_data_srcdoc_test.dart` (4 tests)
  fails before the fix, because the helper does not exist and the source
  contract fails. It passes after the fix. All 14 Web package tests pass.
- Browser run on 2026-12-07 with
  `web_runtime_diagnostic_app.dart`, which gained a `loadData` group with 7
  checks. The browser was Chromium 156 (Claude desktop browser pane), served
  from `127.0.0.1` with a second origin for the cross-origin page.
  - JS build: 24/24 pass.
  - Wasm build (`main.dart.wasm` and `skwasm.wasm` loaded): 24/24 pass.
  - The same app built against the previous element source: 18/24. All six
    `loadData` checks that need the document failed, including
    `onLoadStop`, which never fired. The isolated-sandbox check passed.
- Checks covered:
  - `onLoadStop` (`about:srcdoc`)
  - `evaluateJavascript`
  - `onConsoleMessage`
  - `getUrl`
  - `reload`, which drops page state and keeps the content
  - `loadUrl` after `loadData`, which leaves no `srcdoc` attribute
  - with `iframeSandbox: {Sandbox.ALLOW_SCRIPTS}`, `evaluateJavascript`
    returns `null`

Remaining gap: Firefox and Safari were not run. The same run in those
browsers would confirm `srcdoc` origin and reload behavior there.

## 2026-12-07 Apple PR queue review and proxy override for new data stores (#2671)

The "iOS/macOS crashes and APIs" PR queue was checked against the current
Forge source. Five PRs are already in Forge and need no port:

- [#2828](https://github.com/pichillilorenzo/flutter_inappwebview/pull/2828) (macOS fractional frame drift): implemented as [#2826](https://github.com/pichillilorenzo/flutter_inappwebview/issues/2826);
  runtime validation is tracked in the runtime register.
- [#2836](https://github.com/pichillilorenzo/flutter_inappwebview/pull/2836) (`additionalHeaderFields`): implemented as [#2835](https://github.com/pichillilorenzo/flutter_inappwebview/issues/2835) in the
  platform interface and both Apple packages (2.1.1).
- [#2879](https://github.com/pichillilorenzo/flutter_inappwebview/pull/2879) (PrintJS semicolon): the `window.print` assignment ends with `;`
  on iOS and macOS (2.1.1).
- [#2870](https://github.com/pichillilorenzo/flutter_inappwebview/pull/2870) and [#2809](https://github.com/pichillilorenzo/flutter_inappwebview/pull/2809) (Xcode 26 `WebAuthenticationSession` availability):
  resolved as [#2830](https://github.com/pichillilorenzo/flutter_inappwebview/issues/2830) with a physical iOS 27 run; the macOS conformance
  lives on a separate macOS 10.15 type (#2891 source test).

[#2671](https://github.com/pichillilorenzo/flutter_inappwebview/pull/2671) (iOS 17+ WKWebView proxy) is not ported as written: it gives every
WebView a fresh non-persistent data store, which drops cookies, storage and
the container API. Its finding is valid, though: `ProxyManager` set the
override on `WKWebsiteDataStore.nonPersistent()`, which returns a new store on
every call, so `ProxyController.setProxyOverride` never reached incognito or
container WebViews. Separately, a WebView's own `proxySettings` was written
before `sharedCookiesEnabled` could replace the data store, and was lost then.

Fix (iOS 17+, macOS 14+): `ProxyManager` keeps the current override
(`overrideProxyConfigurations`, `nil` after `clearProxyOverride`) and still
sets it on the default store. `InAppWebView.preWKWebViewConfiguration` calls
`ProxyManager.applyProxy(settings:to:)` once, after every data store choice:
the WebView's own `proxySettings` wins, otherwise the override applies.
Clearing the override does not change WebViews that already exist with a
non-default store.

Evidence: `test/proxy_override_source_test.dart` in the iOS and macOS packages
(2 tests each) fails on the previous source and passes. The iOS package
source contract now checks the single `applyProxy` call. All iOS (43) and
macOS (48) package tests pass; the iOS simulator and macOS examples build with
Xcode 27.2.

macOS examples: Xcode 27 accepts macOS deployment targets from 12.0, so the
`flutter_inappwebview_forge` and `flutter_inappwebview_forge_macos` macOS
examples now target 12.0 in the Runner project and Podfile, and the Podfile
raises pods below 12.0 (FlutterMacOS declares 10.15). The package minimum
stays macOS 10.14.

Remaining gap (required evidence): on iOS 17+ and macOS 14+, with a local
proxy, check that a WebView created after `setProxyOverride` uses the proxy
when it is incognito, uses a `containerId`, or sets `sharedCookiesEnabled`
without `cacheEnabled`; that its own `proxySettings` wins over the override;
and that WebViews created after `clearProxyOverride` connect directly.

## 2026-12-07 Android missing-plugin errors after native WebView teardown (#2590)

Issue [#2590](https://github.com/pichillilorenzo/flutter_inappwebview/issues/2590):
production crash reports of `MissingPluginException(No implementation found
for method <m> on channel com.pichillilorenzo/flutter_inappwebview_<id>)` from
`AndroidInAppWebViewController`, for `takeScreenshot`, `isLoading`,
`canGoBack`, `loadUrl`, `reload`, `getUrl`, `setSettings` and `resumeTimers`.
One reporter gated the calls with `isMethodSupported` and still saw them, so
the method is supported and the channel is the problem.

Root cause: the native `ChannelDelegateImpl.dispose()` removes the WebView
channel's method handler when `FlutterWebView` is disposed (platform-view
teardown, `PlatformViewsController` disposing all views, or
`InAppWebViewManager.dispose()` on engine detach). While the handler is
installed, a disposed native WebView already answers `null`
(`WebViewChannelDelegate.onMethodCall` checks `acceptsCallbacks()`). After it
is removed, nothing answers and Flutter throws `MissingPluginException`. The
Dart controller can still be reachable at that point, for example from a
timer, a `PopScope` callback or a future that resumes during app shutdown.
Dart-side disposal is not the cause: a disposed Dart controller has no channel
and its calls return `null`.

Fix: the Android WebView controller sends its calls through
`WebViewMethodChannel` (`_webview_method_channel.dart`). This `MethodChannel`
returns `null` for `invokeMethod`, `invokeListMethod` and `invokeMapMethod`
when the call ends in `MissingPluginException`, and logs it through
`debugLog`. The controller methods already map `null` to their
disposed-controller defaults (`false`, `null`, no-op). `PlatformException`
from the native side still reaches the caller. The InAppBrowser controller
keeps its plain channel, because `close`, `show`, `hide` and `isHidden`
answer `notImplemented` on purpose for a WebView that is not in an
InAppBrowser. Every method the WebView controller sends on its instance
channel is in `WebViewChannelDelegateMethods`, so a missing answer there
means the native WebView is gone, not that a method is missing. This is the
same boundary as the iOS `goBack()` fix for #2711, applied to every Android
controller method.

Evidence: `flutter_inappwebview_forge_android/test/detached_native_channel_test.dart`
(3 tests) failed with `MissingPluginException` before the fix and passes after
it. It covers calls with no native handler, native results and a
`PlatformException` still reaching the caller, and a handler that comes back.
All 104 Android package tests pass. Analyze reports no issues in the changed
files. Dart-only change; no native build was needed.

Remaining gap (required evidence): an Android device run that calls the
controller from a timer while the WebView is removed, during
`SystemNavigator.pop()` / activity finish, and after KeepAlive and headless
transfers, checking that no `MissingPluginException` reaches the app.

iOS and macOS follow-up (2026-12-07): the Apple `ChannelDelegate.dispose()`
also removes the handler (`setMethodCallHandler(nil)`), and before this only
the iOS `goBack()` caught the exception (#2711). The iOS and macOS WebView
controllers now use the same `WebViewMethodChannel`. On both platforms
`WebViewChannelDelegate` answers `nil` when the WebView no longer accepts
callbacks, and answers `FlutterMethodNotImplemented` only for an unknown
method and for the InAppBrowser-only `close`, `show`, `hide` and `isHidden`,
which keep the plain InAppBrowser channel. The iOS `goBack()` catch stays and
is now redundant. Evidence:
`flutter_inappwebview_forge_ios/test/detached_native_channel_test.dart` and
`flutter_inappwebview_forge_macos/test/detached_native_channel_test.dart`
(3 tests each) failed before the change and pass after it; all 41 iOS and 46
macOS package tests pass. Remaining gap: the same device runs on iOS and
macOS (WebView removed while a timer calls it, app or window close, KeepAlive
and headless transfers).

## 2026-12-07 Windows `onProcessFailed` frame list skipped frames

Windows (Forge-local, found by source review): the WebView2 `ProcessFailed`
handler in `in_app_webview/in_app_webview.cpp` walked
`FrameInfosForFailedProcess` by calling `MoveNext` in the loop condition and
again at the end of the body. WebView2 iterators start on the first item, so
the first frame was never read and every second frame after it was skipped;
`ProcessFailedDetail.frameInfos` reported frames 2, 4, ... only.

Fix: read `get_HasCurrent`, take `GetCurrent`, then advance once with
`MoveNext`, stopping when it fails or reports no next item. A null iterator
or null `ICoreWebView2FrameInfo` is skipped instead of dereferenced.

Evidence: source review only. The loop has no native test harness and was
not compiled on macOS.

Remaining gap: Windows build (`native-desktop.yml`) and a WebView2 run that
makes a renderer with several frames fail (for example a page with iframes
killed through Task Manager or `chrome://kill`), checking that
`onProcessFailed` reports every frame once. No regression test yet.

## 2026-12-07 WebView crash recovery (`InAppWebViewCrashRecovery`)

Feature (Forge-local, root package only): when the render or web content
process died, the WebView stayed blank and applications had to write their
own recovery from the crash callbacks. On Android without an
`onRenderProcessGone` callback the app process is ended.

Implementation: `InAppWebViewCrashRecovery` is a widget whose builder
receives a `WebViewCrashRecoveryController` with callbacks to forward. It
tracks the last URL (`onUpdateVisitedHistory`, `onLoadStop`) and scroll
position (`onScrollChanged`). After `onRenderProcessGone` (Android API 26+,
Windows browser process exit, Linux web process termination) it changes the
`KeyedSubtree` key so the platform view is created again, and exposes the
last URL as `restoreUrl`. After `onWebContentProcessDidTerminate` (iOS,
macOS, Windows render process exit) it calls `reload()`, and recreates the
WebView if the reload fails. The scroll position is restored with `scrollTo`
on the first `onLoadStop` of the same URL; scroll events during that load
are ignored. Callbacks from a controller other than the current one, and a
second report for the same failed controller, are ignored. More than
`maxRecoveries` failures within `recoveryWindow` show `fallbackBuilder`,
whose `retry` resets the count. Every crash is reported through `onCrash`
with kind, action, attempt, `didCrash`, and URL; an exception thrown by
`onCrash` is sent to `FlutterError.reportError`. No native change is needed:
the Android client already marks the renderer lost, restores fullscreen
state, and returns `true` when the callback is set.

Evidence: `flutter_inappwebview_forge/test/in_app_webview_crash_recovery_test.dart`
(7 widget tests with a fake controller: recreate with restore URL and scroll,
no scroll restore on another URL or when disabled, reload after content
process termination, recreate when reload fails, duplicate and stale
reports, give up and retry, throwing `onCrash`). Analyze reports no issues
for the changed files.

Remaining gaps: not run on a device. Each platform needs a forced crash
(Android `chrome://crash` or `chrome://kill`, iOS/macOS killing the
`WebContent` process, Windows ending the msedgewebview2 renderer and browser
processes, Linux killing `WebKitWebProcess`) to confirm the callback fires,
the new or reloaded WebView loads the last URL, and the scroll position
returns. Not supported on Web.

## 2026-12-07 Navigation guard (`InAppWebViewNavigationGuard`)

Feature (Forge-local, root package only): applications wrote their own
`shouldOverrideUrlLoading` to keep a WebView on their sites, send `tel:`,
`mailto:`, store, and `intent:` links to other apps, and stop `file:` or
`javascript:` navigations. Hand-written versions often compare hosts with
`contains`/`endsWith` without a dot boundary, or forget non-HTTP schemes.

Implementation: `InAppWebViewNavigationGuard.check` takes a
`NavigationGuardRequest` built from the `NavigationAction` and returns
`ALLOW` or `CANCEL`. Rules for the main frame: no scheme blocks
(`invalidUrl`); `externalSchemes` open externally; schemes outside
`allowedSchemes` (default `https`, `about`) block; `http`/`https` without a
host block; `blockedHosts` block; hosts outside a non-empty `allowedHosts`
follow `hostNotAllowedDecision` (default open externally). Host patterns are
exact or `*.` subdomain wildcards compared on the lower-cased host without
trailing dots, so `example.com.evil.test` and `evilexample.com` do not
match. The scheme is read from the raw URL, so `intent:` URLs that
`Uri.parse` rejects are still recognized. Sub frames are allowed unless
`guardSubFrames` is set, and are never opened externally.
`requireUserGestureForExternal` needs `hasGesture == true` or
`NavigationType.LINK_ACTIVATED`. A `decide` callback runs first; `null` or a
throw falls back to the rules. External launches are not awaited by the
navigation; a missing, failing, or `false` `onOpenExternally` reports
`externalLaunchFailed` through `onBlocked`, and a throwing `onBlocked` does
not change the policy. `AndroidIntentUrl` parses `scheme`, `package`,
`action`, the target URL, and an `http`/`https`-only browser fallback. The
guard holds no WebView state.

Evidence: `flutter_inappwebview_forge/test/in_app_webview_navigation_guard_test.dart`
(15 tests: scheme and host reading, user-initiated detection, navigation
action mapping, intent parsing and unsafe fallback, default schemes, host
allow and block lists with look-alike hosts, sub frames, gesture
requirement, custom schemes, policies and callbacks, missing handler,
`decide` override and fallback, throwing listener,
`shouldOverrideUrlLoading`). Analyze reports no issues for the changed
files.

Remaining gap: no WebView run yet. Needs Android, iOS, macOS, Windows, and
Linux: a link to an allowed host, an off-list host opened in the browser, a
`tel:` and an `intent:` link, a blocked `file:` link, a redirect to a
blocked host, `requireUserGestureForExternal` on a scripted
`location.href = 'tel:...'`, and `guardSubFrames` on iOS/macOS. Android
`CANCEL` behavior for HTTP(S) main-frame navigations follows the existing
Forge note on `shouldOverrideUrlLoading`.

## 2026-12-07 Network activity reporting (`NetworkActivityObserver`)

Feature (Forge-local, root package only): applications could see page
requests only through the native interception settings
(`useShouldInterceptAjaxRequest`, `useShouldInterceptFetchRequest`), which
change request handling, or `onLoadResource`, which has no status or outcome.
There was no way to hear about failed or slow API calls or to know when a
single-page app was waiting on the network.

Implementation: `NetworkActivityObserver` supplies a document-start,
main-frame user script and registers the
`__flutter_inappwebview_forge_network_activity__` handler in
`onWebViewCreated`. The script wraps `window.fetch` and
`XMLHttpRequest.prototype.open`/`send` (a `WeakMap` keeps the method and URL),
and reports `kind`, `method`, `url`, `status`, `outcome` (`success`,
`httpError` for status 400 or more, `networkError`, `aborted`, `timeout`),
`duration`, `slow`, and the page URL. URLs are resolved against the page,
lose user name and password always, and lose query and fragment unless
`includeQuery` is set; they are cut at 2,048 characters. Filtering by
`reportMode` and the `maxReportsPerPage` cap happen in the page, so
unreported requests never cross the bridge; dropped ones are counted
(`droppedCount()`). Busy state is sent on a 0-to-1 in-flight transition and
idle after `idleDelay` with nothing in flight. Reports are queued until
`flutterInAppWebViewPlatformReady` (or `_platformReady`), and only the latest
busy state is sent then; a renamed bridge is passed to the page as for
`JavaScriptErrorObserver`. Requests started while the script is delivering a
report are not tracked, so a bridge built on `fetch` cannot loop.
`NetworkRequestRecord.fromMap` rejects reports without a known kind and
outcome, a method, and a finite non-negative duration; `dispose` is
idempotent.

Evidence: `flutter_inappwebview_forge/test/network_activity_observer_test.dart`
(7 tests: report parsing, every outcome and kind, malformed input, handler
registration and removal with busy de-duplication, `pendingCount` and
`droppedCount`, renamed bridge, script options). Analyze reports no issues
for the changed files.

Script run, 2026-12-07 (Node/V8 with a fake `window`, `fetch`, and
`XMLHttpRequest`, not a browser): a 500 response before the bridge was ready
was held and sent once it was, with credentials, query, and fragment removed
from the request and page URLs; a fast 200 was not reported in
`failedOrSlow` mode while a slow `POST` built from a `Request` and a rejected
fetch were; busy went true then false once; XHR 404, timeout, abort, and
error and a fetch `AbortError` gave `httpError`, `timeout`, `aborted`,
`networkError`, and `aborted`; past the cap requests were counted by
`dropped()` and `pending()` returned to 0; a second injection was a no-op.

Remaining gap: no browser or WebView run yet. Needs Android, iOS, macOS,
Windows, Linux, and Web (same-origin) with the real bridge: real fetch and
XHR failures (offline, CORS, abort), an opaque `no-cors` response, busy state
around an SPA route change, coexistence with `PageSettledObserver` and the
native fetch/XHR interception scripts, and a renamed bridge.

## 2026-12-07 JavaScript error reporting (`JavaScriptErrorObserver`)

Feature (Forge-local, root package only): applications had no structured way
to see uncaught page errors. `onConsoleMessage` gets console text only, with
no type, location, or stack, and unhandled promise rejections were not
reported at all.

Implementation: `JavaScriptErrorObserver` supplies a document-start,
main-frame user script and registers the
`__flutter_inappwebview_forge_js_error__` handler in `onWebViewCreated`. The
script listens to `window` `error` (only `ErrorEvent`, so failed resource
loads are skipped) and `unhandledrejection`, and reports `kind`, `message`,
`name`, `stack`, `source`, `line`, `column`, and the page URL. Non-`Error`
rejection reasons are described with `JSON.stringify` or `String`. Messages
are cut at 4,000 characters and stacks at 16,000; at most `maxErrorsPerPage`
reports are sent per document and the rest are counted (`droppedCount()`).
Reports are queued until `flutterInAppWebViewPlatformReady` (or the bridge's
`_platformReady` flag), so errors in the page's first scripts are delivered;
a renamed bridge is passed to the page as for `PageSettledObserver`.
`JavaScriptPageError.fromMap` rejects reports without a known kind or a
string message and drops malformed optional fields; `dispose` is idempotent.

Evidence: `flutter_inappwebview_forge/test/javascript_error_observer_test.dart`
(7 tests: report parsing, rejection without details, malformed input,
handler registration and removal, `droppedCount`, renamed bridge, script
limit and hooks). Analyze reports no issues for the changed files.

Browser run, 2026-12-07 (Chromium, built-in browser pane, a localhost page
with the generated script, a stub bridge that becomes ready at 500 ms, and a
limit of 5): a `ReferenceError` thrown by an inline script before the bridge
was ready was held and sent at 511 ms with its line, column, and stack; a
`TypeError` from a timer, a rejection with a plain object (`{"code":42}`), a
`RangeError` rejection (name and stack kept), and an empty rejection
(`undefined`) were each reported once; a broken `<img>` and a handled
rejection were not reported; four further errors past the limit were
dropped and `dropped()` returned 4. This exercises the script in a real
engine, not a WebView or the plugin bridge.

Remaining gap: no WebView run yet. Needs Android, iOS, macOS, Windows,
Linux, and Web (same-origin) with the real bridge: an early error held until
platform-ready, an unhandled rejection (WebKit and WebView2 included), a
cross-origin `Script error.`, and a renamed bridge.

## 2026-12-07 Page settled event (`PageSettledObserver`)

Feature (Forge-local, root package only): `onLoadStop` fires at document load,
which in single-page apps comes before data requests and rendering finish, so
applications took screenshots or read pages too early, or hid loading
indicators while content was still missing.

Implementation: `PageSettledObserver` supplies a document-start, main-frame
user script and registers the `__flutter_inappwebview_forge_page_settled__`
handler in `onWebViewCreated`. The script counts in-flight `fetch` and
`XMLHttpRequest` calls (wrapping `window.fetch` and
`XMLHttpRequest.prototype.send`), watches the DOM with a `MutationObserver`,
and reports once `document.readyState` is `complete`, no request is in
flight, no eager image is incomplete, and nothing changed for `idleTime`.
After `timeout` it reports with reason `timeout` and the pending request
count. `history.pushState`, `replaceState` to a new URL, and `popstate`
start a new cycle. Reports are held until `flutterInAppWebViewPlatformReady`
(or the bridge's `_platformReady` flag) and then sent; a renamed bridge is
passed to the page as for `InAppWebViewAutoHeight`. `waitForSettled` first
reads the page state with `evaluateJavascript` (string or map results), so it
does not depend on a report arriving after the call; `dispose` is idempotent,
removes the handler, and fails pending waits with `StateError`.

Evidence: `flutter_inappwebview_forge/test/page_settled_observer_test.dart`
(8 tests: report parsing and malformed input, handler registration and
removal, immediate and deferred `waitForSettled`, timeout and dispose,
renamed bridge, script timings and hooks). Root package tests pass; analyze
reports no issues for the changed files.

Browser run, 2026-12-07 (Chromium, built-in browser pane, localhost pages
with the generated script, a stub bridge, and a `fetch` stub that resolves
after 1200 ms): a page with a delayed `fetch` and DOM update settled at
1718 ms (`idle`); a `pushState` route with another delayed `fetch` reset the
state to unsettled and reported again at 1704 ms with the new URL; a page
mutating every 100 ms reported `timeout` at 2008 ms (timeout 2000 ms); a page
that settled at 308 ms before the platform-ready event (fired at 1500 ms)
held the report and sent it at 1509 ms. This exercises the script logic in
a real engine, not a WebView or the plugin bridge.

Remaining gap: no WebView run yet. Needs Android, iOS, macOS, Windows,
Linux, and Web (same-origin) with the real bridge: real `fetch` and XHR,
the route change, the platform-ready hold, and a renamed bridge.

## 2026-12-07 Content-height WebView (`InAppWebViewAutoHeight`)

Feature (Forge-local, root package only): HTML inside a `ListView` or
`Column` needs a WebView as tall as its content. `onContentSizeChanged` is
reported only on iOS and Linux, so there was no cross-platform way to do it.

Implementation: `InAppWebViewAutoHeight` wraps the application's
`InAppWebView` in a `SizedBox` driven by a `ValueNotifier`, so the WebView is
built once and never recreated on a height change. Its controller supplies a
document-end, main-frame user script and registers the
`__flutter_inappwebview_forge_auto_height__` handler in `onWebViewCreated`.
The script measures the larger of the `html` box, the `body` box plus its
bottom margin, and `body.scrollHeight`; it avoids
`documentElement.scrollHeight`, which is at least the viewport height and
would stop the view from shrinking. It reports on `ResizeObserver`
(fallback `MutationObserver`), `load`, `resize`, and
`flutterInAppWebViewPlatformReady`, throttled to one report per 16 ms and
only for changes of 1 CSS px or more. Dart scales by layout width over
`window.innerWidth` for pages laid out wider than the view, clamps to
`minHeight`/`maxHeight`, and ignores malformed reports. A renamed bridge is
passed to the page with a document-start script plus an immediate
`evaluateJavascript`. Dispose removes the handler; errors from a disposed
WebView are ignored.

Evidence: `flutter_inappwebview_forge/test/in_app_webview_auto_height_test.dart`
(9 tests: min/max clamp, viewport scaling, malformed reports, single build of
the WebView, handler registration and removal, renamed bridge script,
measuring script content). Root package tests pass; analyze reports no issues
for the changed files.

Remaining gap: no WebView has run the script yet. Needs a run on Android,
iOS, macOS, Windows, Linux, and Web (same-origin) in a `ListView`: grow on
image load, shrink after content is removed, a page without a device-width
viewport, a renamed bridge, KeepAlive reattach (whether `onWebViewCreated`
fires again), and dispose while a report is in flight.

## 2026-12-07 Windows controller channel parity

Windows (Forge-local, found by source review): 30 overrides in
`WindowsInAppWebViewController` sent method names over the instance or
`_manager` channel that the WebView2 native side never handles
(`webview_channel_delegate.cpp` ends in `NotImplemented()`), so the
application got `MissingPluginException`. `postUrl` was among them although
the platform interface listed Windows as supported. The overrides were
copied from the Apple controller and never matched to native handlers.

Fix:

- Implemented in Dart on existing native methods: `postUrl` (`loadUrl` with a
  form POST), `getSelectedText`, `canScrollVertically`,
  `canScrollHorizontally`, `injectJavascriptFileFromUrl` (JavaScript; the URL,
  attributes and bridge name are JSON-encoded), `reloadFromOrigin`
  (DevTools `Page.reload` with `ignoreCache`, a cache bypass rather than
  revalidation), deprecated `clearCache` (`Network.clearBrowserCache`), and
  `saveWebArchive` (`Page.captureSnapshot` MHTML written to `.mht`; autoname
  derives the file name from the URL). `getMetaThemeColor` now uses only the
  meta-tag path.
- Native handlers added: `zoomBy` (`ICoreWebView2Controller` zoom factor
  multiplied, non-positive factors ignored) and `isInFullscreen`
  (`ICoreWebView2::get_ContainsFullScreenElement`).
- Apple-only overrides removed, so they throw `UnimplementedError` like any
  unsupported method: `hasOnlySecureContent`, media playback and capture
  state, `loadSimulatedRequest`, `createWebArchiveData`, `pauseTimers`,
  `resumeTimers`, deprecated find methods, and static `handlesURLScheme`,
  `clearAllCache`, `getDefaultUserAgent`.
- Platform interface: Windows added to the supported platforms of the nine
  methods above and to `WebArchiveFormat.MHT`; serializers regenerated.

Evidence: `flutter_inappwebview_forge_windows/test/controller_channel_contract_test.dart`
fails before the fix (9/9) and passes after. It checks that every method
name the Dart controller sends has a `string_equals` handler in the native
dispatch files, and covers each Dart implementation against a mock channel.
Windows package (36), platform interface (52) and root package tests pass;
analyze reports no new issues.

Remaining gap: the C++ changes are not compiled yet. Needs a Windows build
(`native-desktop.yml`) and a run of `zoomBy`, `isInFullscreen` with a
fullscreen video, `saveWebArchive`, `reloadFromOrigin`, `postUrl` and
`injectJavascriptFileFromUrl` callbacks on WebView2. Linux may have similar
unhandled static methods; not yet checked.

## 2026-12-06 macOS 27 runtime pass (#2654, #2793, #2948, #2952, #2932)

Opt-in diagnostics run with `flutter test integration_test/<name> -d macos`
from `flutter_inappwebview_forge/example` on macOS 27.2.1 with Xcode 27.
Xcode 27 rejects the example's 10.15 deployment target, so the runs raised it
to 12.0 locally (Runner and Pods); that change is not committed.

One package bug was found and fixed.

- **A navigation could fail a pending `callAsyncJavaScript` with a raw
  WebKit error (macOS 1.1.x).** The #2654 disposal diagnostic failed 1 of
  100 cycles with "Completion handler for function call is no longer
  reachable". iOS completes pending calls with `WebView navigation started`
  when a provisional navigation starts; macOS only completed them on dispose,
  so WebKit's own error reached the caller when the page went away. Fix:
  `InAppWebView.swift` completes pending legacy and native async calls with
  `WebView navigation started` in `didStartProvisionalNavigation`, guarded by
  `lifecycle.acceptsCallbacks`; dispose still uses `WebView disposed`.
  Regression coverage:
  `flutter_inappwebview_forge_macos/test/async_javascript_navigation_source_test.dart`
  (fails against the old source).

Results (all pass):

- Method-channel argument validation
  (`apple_channel_argument_validation_diagnostic_test.dart`): malformed calls
  return `invalid_arguments`.
- #2948 pre-encoded JSON (`apple_json_handler_result_diagnostic_test.dart`,
  new, iOS and macOS): valid JSON resolves; `{a:1}` rejects with
  `SyntaxError`; `1); window.pwned = true; (1` rejects and `window.pwned`
  stays `false`; a 200,000-element array resolves in 19 ms; a map with
  quotes, U+2028, `</script>`, and a backslash compares equal; `null` and
  `JavaScriptHandlerJsonResult('null')` resolve to `null`; a throwing handler
  rejects.
- #2793 bridge (`ios_runtime_records_diagnostic_test.dart`, now also run on
  macOS): typed bridge events, JS-to-Dart, Dart-to-JS, and the JSON handler.
- Lifecycle wave (`ios_lifecycle_transfer_diagnostic_test.dart`, now also
  run on macOS): 50 KeepAlive and 50 headless transfers.
- #2654 disposal (`ios_disposal_lifecycle_diagnostic_test.dart`, now also
  run on macOS): 100 cycles after the fix (99 calls completed with
  `WebView navigation started`, 1 with `WebView disposed`).
- #2952 keyboard focus (`macos_keyboard_focus_diagnostic_test.dart`, new,
  interactive, `enableAccessibilityFocus: true`): Tab from a Flutter field
  focuses the page's first input; Tab past the last input moves to the next
  Flutter field; Shift+Tab from it focuses the page's last input; a click into
  the page takes Flutter focus off the field and keeps the page input focused;
  typing reaches the page input. Shift+Tab needs input with a Shift key-down:
  a Shift+Tab posted to a background window reaches Flutter as a plain Tab
  (the diagnostic logs `MACOS_FOCUS KEY tab shift=false`), so that step was
  driven with real key events.

- Legacy `callAsyncJavaScript` wrapper (PR #2932,
  `macos_legacy_async_javascript_diagnostic_test.dart`, new). macOS 10.15
  cannot run on this Apple Silicon Mac and Xcode 27 cannot target it, so
  the below-11 path was forced on macOS 27 with a local, uncommitted patch
  that disables the `#available(macOS 11.0, *)` branch of
  `.callAsyncJavaScript` in `WebViewChannelDelegate.swift`. The diagnostic
  confirms which path answered (`MACOS_LEGACY_ASYNC path=legacy`).
  Arguments (number, a string with quotes, `</script>` and a backslash, a
  list, `null`) arrive intact after an awaited timeout; an object result
  resolves as a map; a thrown `Error("boom")` returns the error with a
  `null` value; `return null` resolves to `null`; a pending call completes
  with `WebView navigation started` on `loadData` and with
  `WebView disposed` on dispose. This exercises the plugin's wrapper code,
  not the WebKit build of a real 10.15 system.

- #2940 `callHandler` after dispose
  (`apple_call_handler_after_dispose_diagnostic_test.dart`, new): not
  reproducible on macOS; no page code ran after dispose in 10 focused
  cycles; the iOS 27 Simulator gives the same result
  ([#2940 record](#2026-11-21-post-export-upstream-triage-2884-2958)).

- #2952 screen reader access (`macos_voiceover_diagnostic_test.dart`, new,
  interactive, `enableAccessibilityFocus: true`): the macOS accessibility
  tree, read through the AX API that VoiceOver uses, exposes the page as an
  `AXWebArea` inside the app window with the heading, paragraph text, the
  labelled `AXTextField` ("Forge name field"), and the `AXButton`; an
  `AXPress` on the button (the VoiceOver activate action) runs the page's
  click handler (`MACOS_VOICEOVER PASS`). When an AX client turns on Flutter
  semantics during the run, the test framework reports a `SemanticsHandle`
  still active at the end; that is a test-harness assertion, not a plugin
  error. Spoken VoiceOver output was not recorded.

Remaining gaps: none on macOS 27.

## 2026-12-06 Web browser runtime in JS and Wasm builds (#2811, #2793, #2955)

Runtime gate for #2811 (Chrome WasmGC), the #2793 Web bridge, the #2955
bundle smoke test, and Web `Sandbox.ALLOW_ALL`. The opt-in app
[`web_runtime_diagnostic_app.dart`](../flutter_inappwebview_forge/example/integration_test/web_runtime_diagnostic_app.dart)
is built with `flutter build web` and `flutter build web --wasm`, served
over HTTP with a second origin for the cross-origin page, and prints
`FORGE_WEB <check> PASS|FAIL` lines. There is no chromedriver runner in
the repository, so it is not a `flutter test` target.

The first run found three package bugs; none showed in `flutter test`
because the Web element is not constructed on the VM.

- **Every Web `InAppWebView` failed at creation (Web 1.0.5 regression).**
  `_channel` was declared `late MethodChannel?`, and `_configureChannel()`
  reads it (`_channel?.setMethodCallHandler(null)`) before the first
  assignment. Compiled builds threw `LateInitializationError` in the
  platform-view factory, so no iframe was created. Fix: a plain nullable
  field.
- **`HeadlessInAppWebView` failed on its initial load.** `windowId` was
  `late final int?` and only the widget path assigns it; `makeInitialLoad()`
  reads it. Fix: a plain nullable field.
- **Headless WebViews never loaded in Wasm builds.** The headless `run`
  call assigned the raw channel list `initialUserScripts` (a `List` of
  maps) to the `UnmodifiableListView<UserScript>?` field. dart2js at the
  default `-O4` omits that implicit check; dart2wasm throws "Runtime type
  check failed" and the run stops before the load. JS builds also handed
  maps to the user content controller when scripts were set. Fix:
  `decodeInitialUserScripts` (`lib/web/user_script_params.dart`) decodes
  the maps into `UserScript` objects.

Regression coverage: source-contract assertions for both fields in
`flutter_inappwebview_forge_web/test/flutter_inappwebview_web_test.dart`
(they fail against the old declarations) and
`test/user_script_params_test.dart`.

**Result (2026-12-06):** 17/17 checks pass in both the JS
(`wasm=false`) and the Wasm build (`main.dart.wasm` and `skwasm.wasm`
loaded). The browser was Chromium 156 (Claude desktop browser pane, user
agent `Chrome/156.0.8078.129`), macOS, served from `127.0.0.1`.

- Same origin: `onLoadStop`; bridge JS-to-Dart (`callHandler` arguments
  arrive as a map) and typed reply (`{"ok":true,"n":2811,"list":[1,"two"]}`
  reaches the page); `evaluateJavascript`; `onScrollChanged` (y=400);
  `onUpdateVisitedHistory` and `getUrl` after `pushState`;
  `onConsoleMessage`.
- `callAsyncJavaScript` throws `UnimplementedError`, as documented (Web is
  not a supported platform for it).
- Cross origin: `onLoadStop` fires with a null URL; `evaluateJavascript`
  returns null without throwing into the app; `getUrl` returns null (the
  documented contract, no stale initial URL). The bundle logs the expected
  `SecurityError` lines for its own injection attempts.
- `Sandbox.ALLOW_ALL` leaves no `sandbox` attribute; `ALLOW_NONE` sets an
  empty one.
- Headless transfer: the widget gets a controller, shows the headless page
  (`/diag/same.html`), and the document has exactly one iframe. JavaScript
  state does not survive the transfer: the browser reloads an iframe that
  moves to another parent. This is browser behavior, not a regression.

`onScrollChanged` is coalesced with `requestAnimationFrame`, so it does not
fire while the page is in a hidden tab or window.

**Safari (2026-12-06):** the same builds pass 17/17 in Safari 27.2 on
macOS 27.2.1. Flutter's loader keeps WebKit off its default Wasm allow list
(`{blink: true, gecko: false, webkit: false}`), so the Wasm build runs its
`main.dart.js` fallback in Safari by default. With
`config: {wasmAllowList: {webkit: true}}` passed to `_flutter.loader.load`
in a copy of the build, Safari loads `main.dart.wasm` and also passes 17/17.

**Google Chrome stable (2026-12-06):** both builds pass 17/17 in Chrome
158.0.8127.108 on macOS 27.2.1; the Wasm build loads `main.dart.wasm`.

**Firefox (2026-12-06):** the JS build passes 17/17 in Firefox 161.0.1 on
macOS 27.2.1. As in Safari, Flutter's default Wasm allow list excludes Gecko,
so the Wasm build runs `main.dart.js` there; a copy with
`wasmAllowList: {gecko: true}` loads `main.dart.wasm` and passes 17/17.

**HTTPS (2026-12-06):** headless Chrome 158 against a local HTTPS server with a self-signed
certificate (pinned by SPKI), both origins over HTTPS: JS 17/17 and Wasm 17/17 (`wasm=true`,
`main.dart.mjs` and `main.dart.wasm` loaded). The diagnostic now builds the cross-origin URL
with the page scheme, so an HTTPS run does not hit mixed content.

**Main example app (2026-12-06):** the release JS build of `flutter_inappwebview_forge/example`
in Chromium 156 opened the WebView Tester screen. `https://example.com` rendered in the WebView
and `onWebViewCreated`, `onLoadStart`, and `onLoadStop` were logged. `https://flutter.dev`
sends `X-Frame-Options: DENY`, so the browser leaves that iframe empty (expected). The first
run showed an uncaught `UnimplementedError`: the tester screen called `canGoBack` and
`canGoForward`, which are not Web capabilities. The example now checks
`InAppWebViewController.isMethodSupported` first; after the fix no new console errors appeared.

**Remaining gaps:** none for Web.

## 2026-11-21 Linux and Windows CMake plugin target name

Linux and Windows (Forge-only, found by the new `native-desktop.yml` job):
every app build failed at CMake generation with `No target
"flutter_inappwebview_forge_windows_plugin"`. Flutter's generated
`generated_plugins.cmake` links `<package>_plugin` and bundles
`<package>_bundled_libraries`, but both plugin `CMakeLists.txt` files still
used the upstream names from before the 1.0.0 rename, and the registrant's
`#include <flutter_inappwebview_forge_<os>/...>` did not match the
`include/flutter_inappwebview_<os>/` folder. The target, variable and include
folder now use the package name, and a source-level test in each package
checks them. Evidence:
the `native-desktop.yml` Linux and Windows example builds.

The same CI run then exposed native compile errors from Forge features that
had never been built:

- Linux containers (`InAppWebViewSettings.containerId`) called
  `webkit_website_data_manager_new` and
  `webkit_web_context_new_with_website_data_manager`, which WPE WebKit 2.0
  removed. A container now gets a persistent
  `webkit_network_session_new(dataDir, cacheDir)` session; an incognito
  (ephemeral) session takes precedence. A `contentBlockersChanged` typo in
  `setSettings` was also fixed.
- Windows `DISABLE_AUTOCORRECTION_JS_PLUGIN_SCRIPT` passed an extra argument
  to `PluginScript` and was called through a nonexistent `PluginScriptsUtil`
  class, and the proxy bypass list called `.value()` on a `std::vector`.

Windows path length: the registrant header resolves to
`<app>\windows\flutter\ephemeral\.plugin_symlinks\flutter_inappwebview_forge_windows\windows\include\flutter_inappwebview_forge_windows\flutter_inappwebview_windows_plugin_c_api.h`,
about 190 characters below the app root, and MSVC fails with C1083 once the
full path exceeds 260 characters (app roots longer than about 70 characters).
The header name is fixed by Flutter's `<package>/<pluginClass>.h` convention;
CI builds from a `subst` drive, and apps with long paths should do the same
or move the project.

Remaining gap: runtime check of Linux container data isolation on a device.

## 2026-11-21 Windows MSVC 18 conformance (#2936, #2937)

Windows (upstream [PR #2936](https://github.com/pichillilorenzo/flutter_inappwebview/pull/2936), [PR #2937](https://github.com/pichillilorenzo/flutter_inappwebview/pull/2937)): Visual Studio 18
(MSVC 14.51) rejects code that older MSVC accepted. All of it is compile-time
only.

- `utils/util.h` used `always_false_v` in a `static_assert` without defining
  it (C3861). It is now defined in the plugin namespace.
- `utils/string.h`: `void to_uppercase` returned a nonexistent `s2`
  (copy-paste from `to_uppercase_copy`). Both in-place helpers also took a
  `const&` they modify, so neither could be instantiated; they now take a
  non-const reference. Neither has a caller.
- 18 member declarations in 10 headers qualified their own class, for example
  `bool Rect::operator==` inside `class Rect` (C4596). The qualifiers are
  removed inside class bodies; out-of-class definitions are unchanged.
- #2937 (`<experimental/coroutine>` STL1011 at `cxx_std_17`) was already
  handled: `windows/CMakeLists.txt` defines
  `_SILENCE_EXPERIMENTAL_COROUTINE_DEPRECATION_WARNINGS`.

Evidence: a source regression test in
`flutter_inappwebview_forge_windows/test/stability_regression_test.dart`
scans every header for self-qualified members. `native-desktop.yml` builds the
example on `windows-2025-vs2026`. That runner built the unfixed sources without
these diagnostics, so the upstream 14.51 failure was not reproduced there; CI
confirms that the fixed sources still compile.

## 2026-11-21 Post-export upstream triage (#2884-#2958)

Upstream issues and PRs filed after the 125-issue CSV snapshot were screened
against Forge source. They do not change the export counts. Items already
handled in Forge: #2949/#2887/#2897 (`proguard-android-optimize.txt`), #2942
(Gradle assignment syntax), #2886 (`InternalStoragePathHandler` uses
`super.toMap()`), #2888 (latch wait has a timeout), Windows download
`ResultFilePath`, #2903 (Linux `initialUrlRequest`), Windows
`CustomPlatformView` mounted checks, and screenshot results on dispose
(`finishPendingScreenshotResultsOnDispose`). #2944, #2946, #2958, and #2907 are
fork promotion or showcase posts with no engineering action.

### Fixed locally, runtime validation pending

- **Android algorithmic darkening ([#2893](https://github.com/pichillilorenzo/flutter_inappwebview/issues/2893)).** Some providers report
  `ALGORITHMIC_DARKENING` and then throw a `ClassCastException`
  (`WebSettingsWrapper` to `ContentSettingsAdapter`) from
  `WebSettingsCompat.setAlgorithmicDarkeningAllowed`. Both call sites in
  `InAppWebView.kt` (`prepare()`, `setSettings()`) are wrapped in try/catch and
  log a warning. Gate: an affected provider creates a WebView.
- **Android renderer loss during dispose ([#2945](https://github.com/pichillilorenzo/flutter_inappwebview/issues/2945)).** The temporary
  client set by `dispose()` only handled `onPageFinished`; a renderer that died
  on `about:blank` reached the default `onRenderProcessGone`, which returns
  `false` and kills the app. The client now destroys once from either callback
  and returns `true`. Gate: kill the renderer (`chrome://kill`) while disposing.
  Resolved on 2026-12-05 on a Samsung SM-S931B (Android 17/API 37, WebView
  158.0.8127.92):
  [`android_renderer_kill_dispose_diagnostic_test.dart`](../flutter_inappwebview_forge/example/integration_test/android_renderer_kill_dispose_diagnostic_test.dart)
  loads `chrome://kill` and disposes after 0-300 ms in 9 rounds. In the 0, 0,
  and 5 ms rounds the renderer died after dispose had started; in the others
  `onRenderProcessGone` reached Dart first. Logcat shows 9 renderer crashes in
  the same app process, with no "wasn't handled by all associated webviews"
  termination, and a new web view loads afterwards.
- **iOS/macOS `callHandler` after dispose ([#2940](https://github.com/pichillilorenzo/flutter_inappwebview/issues/2940)).** WebKit's
  `UserMessageHandler.postMessage` returns a Promise that rejects with
  `InvalidAccessError` after the handler is removed. `JavaScriptBridgeJS.swift`
  captures `Promise.prototype.then` at injection and deletes the pending
  `_callHandlerID` entry on rejection. Gate: page calls `callHandler` after the
  WebView is disposed, no unhandled rejection in Web Inspector. Diagnostic:
  `apple_call_handler_after_dispose_diagnostic_test.dart` (iOS and macOS;
  the issue's reproduction, reported over a loopback HTTP server with
  synchronous XHR). macOS 27, 2026-12-06: not reproducible. In 10 cycles the
  page had focus (`document.hasFocus()` true, visible) and no `blur`,
  `visibilitychange`, or other page code ran after dispose, so the handler
  was never called after removal; no unhandled rejection either. A popup
  that outlives its opener keeps its own handlers. iOS 27 Simulator
  (iPhone 18 Pro), 2026-12-06: the same result; 10 focused cycles, no page
  code after dispose, no unhandled rejection. Closed as not reproducible on
  iOS 27 and macOS 27; the bridge guard stays. Reopen if a device or an
  older iOS runs page code after dispose (the diagnostic then expects
  `invalid > 0` and no `unhandled`).
- **Linux WPE 2.54 setting rename ([PR #2913](https://github.com/pichillilorenzo/flutter_inappwebview/pull/2913)).**
  `in_app_webview_settings.cc` uses `WPE_SETTING_REDUCED_MOTION` and defines it
  as `WPE_SETTING_DISABLE_ANIMATIONS` when older headers lack it. Gate: Linux
  build against WPE 2.54 and an older WPE.
- **Linux CMake probe isolation ([PR #2912](https://github.com/pichillilorenzo/flutter_inappwebview/pull/2912)).** The WPEPlatform
  `check_cxx_source_compiles` probe ran with the caller's `CMAKE_REQUIRED_*`
  state. It now runs between `cmake_push_check_state(RESET)` and
  `cmake_pop_check_state()` and links `*_LINK_LIBRARIES` (full paths), falling
  back to `*_LIBRARIES`. Gate: Linux configure with a non-default WPE prefix.
- **Linux server trust and auth values ([PR #2898](https://github.com/pichillilorenzo/flutter_inappwebview/pull/2898)).**
  `OnLoadFailedWithTlsErrors` captured WebKit's borrowed `failing_uri` pointer
  in the async Dart callback (use after free) and PROCEED reloaded the previous
  page. It now copies the URI and loads it after allowing the certificate. The
  SSL error `code` is the int `GTlsCertificateFlags` bit (REVOKED, EXPIRED,
  BAD_IDENTITY, UNKNOWN_CA, NOT_ACTIVATED; others `GENERIC_ERROR`) instead of
  a string, `previousFailureCount` is an int, and the platform interface adds
  `EnumLinuxPlatform` values to `HttpAuthResponseAction` and `SslErrorType`.
  Tests: `platform_interface/test/native_value_mapping_test.dart` and the new
  gtest `linux/test/authentication_challenge_test.cc` (not compiled on macOS).
  Gate: Linux build, gtest run, self-signed site PROCEED and CANCEL.
- **`WebResourceError` unknown type ([PR #2900](https://github.com/pichillilorenzo/flutter_inappwebview/pull/2900)).** `fromMap` returned
  `null` for an unknown native type although `type` is non-nullable. A custom
  deserializer falls back to `WebResourceErrorType.UNKNOWN`. Dart-only; covered
  by `native_value_mapping_test.dart`.
- **Windows texture lifetime ([#2896](https://github.com/pichillilorenzo/flutter_inappwebview/issues/2896)).** `~CustomPlatformView` called
  `UnregisterTexture(texture_id_, nullptr)` and then freed the
  `TextureVariant` and `TextureBridge`, while the raster thread could still run
  the texture callback that dereferences the bridge. The destructor now stops
  capture, clears the frame callback, and moves both objects into the
  `UnregisterTexture` completion callback. Gate: MSVC build; close an actively
  rendering WebView and the app repeatedly.
- **Windows `callHandler` reply decoding (from [PR #2938](https://github.com/pichillilorenzo/flutter_inappwebview/pull/2938)).**
  `std::get<std::string>` on a non-string reply or a null pointer threw inside
  the channel reply. `std::get_if` plus a null check resolve the promise with
  `null`. Gate: MSVC build.
- **Windows cursor move coalescing (from [PR #2938](https://github.com/pichillilorenzo/flutter_inappwebview/pull/2938)).** Every hover
  sample sent one `setCursorPos` platform message. `CursorMoveCoalescer` now
  sends only the last move of each frame. The native button, touch and wheel
  handlers reuse `lastCursorPos_`, so those calls flush a pending move first
  (upstream's version did not, so a click could land at an older position).
  Dispose drops a pending move. The upstream mouse `Leave` part was already
  present: `MouseRegion.onExit` sends `COREWEBVIEW2_MOUSE_EVENT_KIND_LEAVE`
  through `setPointerButton`. Gate: Windows hover, `:hover` exit, and
  click-after-fast-move check.
- **Android pending resource callbacks on dispose ([PR #2954](https://github.com/pichillilorenzo/flutter_inappwebview/pull/2954)).**
  `shouldInterceptRequest`, `onLoadResourceWithCustomScheme`, service-worker
  interception and asset-loader `handle` block a WebView thread for a Dart
  reply. After `dispose()` that reply can never arrive, so the thread waited for
  the full timeout. `ChannelDelegateImpl.invokeMethodAndWaitResult` now
  registers each waiting callback; `dispose()` cancels them, `Util` skips a
  dispatch that was queued before dispose, and a cancelled call returns `null`.
  Unlike upstream, which returns an empty blocking response, `null` keeps the
  existing timeout behavior (default WebView handling). Late replies are
  ignored because cancelled callbacks drop `success`/`error`. Gate: dispose a
  WebView with in-flight intercepted requests on a device. Evidence,
  2026-12-05, Samsung SM-S931B, Android 17 (API 37), Qualcomm, WebView 158,
  `integration_test/android_dispose_inflight_intercept_diagnostic_test.dart`:
  2 intercepted requests waited 12 s in Dart at dispose; the next WebView with
  interception loaded in 261 ms, the late replies were ignored, and the crash
  buffer stayed empty. Resolved on Android.
- **Web sourcemap ([#2955](https://github.com/pichillilorenzo/flutter_inappwebview/issues/2955)).** The published `web_support.js` embedded
  an inline development sourcemap. The build script no longer passes
  `--sourcemap=inline`. The checked-in bundle also contained hand edits
  (`getIFrameUrl`, `reattach`, `scheduleScrollChanged`) missing from
  `web_support/src`; they were ported back, and a rebuild now differs from the
  previous bundle only by one stripped comment and the sourcemap. Gate:
  browser smoke test of URL events, scroll events, and headless transfer.
  Passed on 2026-12-06 in JS and Wasm builds ([Web browser runs](#2026-12-06-web-browser-runtime-in-js-and-wasm-builds-2811-2793-2955)).

Each fix has a source-level regression test that fails on the previous source.

### Confirmed or plausible, not implemented

- **Android hybrid composition repaint ([#2950](https://github.com/pichillilorenzo/flutter_inappwebview/issues/2950), [#2889](https://github.com/pichillilorenzo/flutter_inappwebview/issues/2889)).**
  `LAYER_TYPE_HARDWARE` with hybrid composition can stop repainting. The
  proposed fix (`LAYER_TYPE_NONE`) changes rendering for every Android user and
  needs device evidence first. Not reproduced on 2026-11-21 on a Samsung
  SM-A165F (Android 17, WebView 157.0.8103.50) with release builds from
  Flutter 3.44.8 and 3.47.8: the #2950 page drew its bottom link after six
  keyboard open/close cycles (hybrid composition, `hardwareAcceleration:
  true`), and the #2889 `flutter.dev` page drew after four `reload()` calls.
  Upstream reports are from a Xiaomi (HyperOS) and a OnePlus 6T (Adreno 630),
  so the fault may be vendor- or GPU-specific.
- **Linux dispose crash ([#2904](https://github.com/pichillilorenzo/flutter_inappwebview/issues/2904)).** Needs a Linux reproduction.
- **Windows teardown ([#2884](https://github.com/pichillilorenzo/flutter_inappwebview/issues/2884), PR #2956, PR #2957).** Fixed
  locally on 2026-11-22; see
  [Windows teardown at application quit](#2026-11-22-windows-teardown-at-application-quit-2884-2956-2957).
- **Impeller black screen ([#2939](https://github.com/pichillilorenzo/flutter_inappwebview/issues/2939)).** Needs reproduction. Not reproduced
  on 2026-11-21 on the Samsung SM-A165F above (Flutter 3.47.8 release, Impeller
  on): the issue's app, with Home pressed while "WebView removed" was shown
  and resumed after the new WebView was built, drew the WebView in 4 of 4
  runs. The report used a Samsung SM-A146P and a Pixel 4a 5G.

### Ideas needing an API or product decision

webkitgtk support (#2890). macOS SwiftPM 10.15 (#2891) is already covered (see
[below](#2026-11-22-macos-swiftpm-1015-conformance-2891)). The closed
hardening PRs #2914-#2934 are triaged in
[Upstream hardening PRs #2914-#2934](#2026-11-22-upstream-hardening-prs-2914-2934-and-popup-content-worlds).

## 2026-11-22 Content blockers fail closed (#2928)

Upstream PR [#2928](https://github.com/pichillilorenzo/flutter_inappwebview/pull/2928), ported to iOS, macOS, and Linux.

Root cause:

- Every content blocker change removed the active rules first
  (`removeAllContentRuleLists` / `removeAllFilters`) and then compiled the new
  set asynchronously. Pages loaded during the compile ran without blocking,
  and a failed compile left no rules at all.
- The initial load ran even when compilation failed: iOS and macOS only
  printed the error and skipped the load callback in some paths, and Linux
  logged "loading content anyway".
- One fixed store identifier (`ContentBlockingRules`,
  `flutter_inappwebview_content_rules`) was shared by every WebView, so two
  concurrent compiles could hand one WebView the other's rules.

Fix:

- Each rule set is stored under its own identifier (SHA-256 of the sorted JSON
  on Apple, `std::hash` on Linux), looked up before compiling, and the new list
  is added before the previous one is removed. A failed compile keeps the
  previous rules. A result that arrives after a newer request is dropped.
  Identifiers of earlier processes are removed once per process.
- The initial load (`FlutterWebViewController`, `InAppBrowserWebViewController`,
  Linux `InAppWebView`) waits for the rules and does not run if they fail.
- A main-frame or subframe navigation while rules are requested but none are
  in force waits for them and is cancelled if they fail.
- Forge addition: Apple `dispose()` clears the request and answers waiting
  navigations with `.cancel`, so each `decisionHandler` is called exactly once
  and a late compile is not enforced on a disposed WebView. The Linux handler
  destructor already settles waiters.

Behavior change: invalid `contentBlockers` now stop the initial load and
cancel navigations instead of loading without blocking.

Evidence: `test/content_blocker_source_test.dart` in the iOS, macOS, and Linux
packages; iOS simulator and macOS example build. Linux native build is CI only.

iOS evidence, 2026-12-05, iPhone 17, iOS 27.2.1, `integration_test/ios_settings_data_diagnostic_test.dart`:

- a rule blocked a no-cors `fetch` of the matching URL while another URL
  loaded;
- 194 fetches of a blocked URL issued every 10 ms while `setSettings` replaced
  the rule set: none got through, and the new rule was in force afterwards;
- an invalid rule (`url-filter: "["`) stopped the initial load (no
  `onLoadStart`/`onLoadStop` in 3 s), and a later `loadData` was cancelled;
- three WebViews disposed right after creation with a new 2000-rule set did
  not crash, and a new WebView with valid rules then loaded and blocked.

macOS evidence, 2026-12-05, macOS 27.2.1, the same diagnostic with `-d macos`
(example deployment target raised to 12.0 locally; Xcode 27 rejects 10.15):
the same three checks passed (194 fetches during the swap, none got
through). iOS and macOS are validated. The Linux runtime run remains
([runtime-validation-pending.md](runtime-validation-pending.md)).

## 2026-11-22 Android screenshot of a playing video (#2732)

Issue [#2732](https://github.com/pichillilorenzo/flutter_inappwebview/issues/2732): `takeScreenshot` shows the video area of a playing `<video>`
as black (reported on an Android TV emulator, API 34).

Reproduction: `flutter_inappwebview_forge_android/example/integration_test/video_screenshot_test.dart`
plays a generated H.264 clip (`example/test_assets/screenshot_video.mp4`)
served through `shouldInterceptRequest`, takes a screenshot with and without
`usePixelCopy` in hybrid and texture composition, and measures the video
rectangle and the white page below it. Samsung SM-A165F, Android 17 (API 37),
WebView 157.0.8103.50:

| Composition | Path | Video rect colored | Page below black |
| --- | --- | --- | --- |
| hybrid | draw | 0.00 | 0.00 |
| hybrid | PixelCopy | 0.95 | 0.00 |
| texture | draw | 0.00 | 0.00 |
| texture | PixelCopy, before fix | 0.00 | 1.00 |
| texture | PixelCopy, after fix | 0.95 | 0.00 |

Root cause:

- `View.draw(canvas)` renders the page without the hardware-decoded video
  frame, so the default path cannot capture video on any composition. On this
  device the rectangle keeps the page colour; the reported black is the same
  missing frame on another renderer.
- `usePixelCopy` copied `PixelCopy.request(window, ...)`. In texture
  composition the WebView is shown through Flutter's `FlutterSurfaceView`, a
  separate surface, so the window copy succeeded with an all-black image
  instead of falling back.

Fix: with `useHybridComposition` off, `requestPixelCopy` looks for the visible
`FlutterSurfaceView` with a valid surface whose window bounds contain the
requested rect, offsets the rect into that surface, and copies from it. No
such surface (for example a `FlutterTextureView`, which draws into the window)
keeps the window copy; all other preconditions and failures still fall back
to drawing. The default path is unchanged; the `usePixelCopy` documentation
now says only the copy captures video. A copy contains anything drawn over the
WebView, as before.

Evidence: the device test above asserts both PixelCopy rows; the source
contract is in `flutter_inappwebview_forge_android/test/stability_regression_test.dart`.
Remaining gap: no Android TV, emulator, or virtual-display run; virtual display
is not the visible child of the window, so it still draws.

## 2026-11-22 macOS SwiftPM 10.15 conformance (#2891)

Upstream issue [#2891](https://github.com/pichillilorenzo/flutter_inappwebview/issues/2891): the macOS `Package.swift` declares
`.macOS("10.14")`, and a type conforming to
`ASWebAuthenticationPresentationContextProviding` (macOS 10.15) must be
available from the package minimum, so upstream SwiftPM builds fail.

Forge status: already covered, no source change. The conformance is on the
private `WebAuthenticationPresentationContextProviding` class marked
`@available(macOS 10.15, *)`, not on `WebAuthenticationSession`, so the
package compiles with the 10.14 minimum. The CocoaPods podspec also stays
at 10.14.

Evidence: `flutter_inappwebview_forge_macos/test/swiftpm_deployment_target_source_test.dart`
checks the manifest minimum, the single conformance, and its availability
attribute. A local build at the 10.14 minimum is not possible with Xcode 27,
which supports macOS 12.0 and later (the macOS example is built with
`MACOSX_DEPLOYMENT_TARGET=12.0`).

## 2026-11-22 Upstream hardening PRs #2914-#2934 and popup content worlds

Upstream closed PRs #2914 to #2934 on 2026-10-18 without merging them. Most
Windows PRs are stacked (each includes the previous one's commits).

Ported:

- [#2932](https://github.com/pichillilorenzo/flutter_inappwebview/pull/2932), iOS popup content worlds. Root cause: to avoid the
  WebKit popup crash (#2771, PR #2776), Forge ran every popup evaluation in
  the page world, including requests for a named `ContentWorld` or a
  subframe, so that code ran with page access. Fix: in a popup (`windowId`
  set), named worlds and non-nil frames fail closed (`evaluateJavascript`
  returns `null` and logs a console error; `callAsyncJavaScript` returns the
  error). The main-frame page world is unchanged. Upstream allows named worlds
  on iOS 18+; Forge keeps them closed on every version because the crash was
  observed up to iOS 26.
  iOS 27 Simulator, 2026-12-06 (`ios_multi_window_navigation_diagnostic_test.dart`,
  3 popup cycles): the page world evaluates, a named world returns `null`
  from `evaluateJavascript` and an error from `callAsyncJavaScript`. No
  public Dart API targets a subframe; inside the plugin only the fullscreen
  video helpers pass a frame. Native test
  `RunnerTests.testPopupEvaluationFailsClosedForSubframeAndNamedWorld`
  (iOS example, iOS 27 Simulator, 2026-12-06) marks a real `InAppWebView` as a
  popup and passes the `WKFrameInfo` of an iframe: `evaluateJavaScript` and
  `callAsyncJavaScript` in the subframe and a named world in the main frame
  fail with code -3 and run no script; the main-frame page world still
  evaluates. Run it with `xcodebuild test -workspace Runner.xcworkspace
  -scheme Runner -only-testing:RunnerTests -parallel-testing-enabled NO`
  (parallel clones failed to launch the host app).
- [#2931](https://github.com/pichillilorenzo/flutter_inappwebview/pull/2931). The legacy `callAsyncJavaScript` wrapper (iOS below
  14, macOS below 11) left its parameter list unclosed when arguments were
  passed. Fixed on iOS and macOS. Android already used `Captures/` (#2873); the
  public `Pictures/` and `Movies/` mappings were for pre-N Android and are
  removed (minSdk 24).
  On 2026-12-05 a Samsung SM-S931B (Android 17 / API 37, WebView 158) passed
  `android_camera_capture_upload_diagnostic_test.dart`. With CAMERA granted,
  `<input capture>` opened the camera directly, and both the captured photo
  (`image/jpeg`, 2.47 MB) and the recorded video (`video/mp4`, 2.30 MB)
  reached the page as one non-empty file each, served through the
  `Captures/`-only `FileProvider` mapping. No crash was logged. The fallback
  without CAMERA (document picker) and other camera apps were not covered.

Already covered: #2930 (Linux theme color guarded by
`WEBKIT_CHECK_VERSION(2, 50, 0)`) and the MSVC part of #2914.

Not ported, not compared in detail: Windows #2915-#2922 (input, rendering,
lifecycle; need Windows hardware, 2,300-4,000 lines each), #2923, #2925,
#2927, #2924 (example), #2926 (`CustomSchemeResponse.headers`, API
addition), #2929 (Linux DMA-BUF),
#2933 (cancel JavaScript work at document end), #2934 (macOS warnings).
#2928 was ported later ([Content blockers fail closed](#2026-11-22-content-blockers-fail-closed-2928)).

Evidence: iOS `test/flutter_inappwebview_ios_test.dart`, macOS
`test/legacy_async_wrapper_source_test.dart`, Android
`test/flutter_inappwebview_android_test.dart`; the iOS example builds for the
simulator.

The iOS popup run passed on 2026-12-05 (page world works, named world fails
closed, no crash; see #2867). The macOS legacy wrapper passed on
2026-12-06, forced on macOS 27 ([macOS 27 runtime pass](#2026-12-06-macos-27-runtime-pass-2654-2793-2948-2952-2932)).
Remaining gap: Android camera/video upload.

## 2026-11-22 Windows teardown at application quit (#2884, #2956, #2957)

Upstream issue [#2884](https://github.com/pichillilorenzo/flutter_inappwebview/issues/2884) and PRs
[#2956](https://github.com/pichillilorenzo/flutter_inappwebview/pull/2956) and [#2957](https://github.com/pichillilorenzo/flutter_inappwebview/pull/2957).

Root cause:

- #2884: when the application quits, Windows destroys the Flutter view window
  and its child windows, including each InAppWebView's hidden host window
  (the WebView2 controller's parent), before the engine destroys the plugin.
  `~InAppWebView` then called `Stop()`, `get_ParentWindow()`, and `Close()` on
  a controller whose parent window no longer existed. WebView2 logged
  `ERROR_INVALID_STATE` and could fail the browser process.
- #2957: the Windows engine clears its messenger's engine pointer before it
  destroys registrars. Channel delegates that unregister their handlers while
  the plugin is destroyed called `FlutterDesktopMessengerSetCallback` on the
  disconnected messenger (0xC000041D, an exception in a callback).
- #2956 (shared composition resources released after the dispatcher queue)
  was already covered in Forge: `InAppWebViewManager` counts instances under
  `shared_resources_mutex_` and, for the last manager, intentionally leaks the
  process-lifetime WinRT compositor objects before it shuts the dispatcher
  queue down. No change.

Fix:

- `InAppWebView::hostWindowProc` handles `WM_DESTROY`. When the window
  property still points to the view, `closeBeforeHostDestroyed()` removes the
  property, removes the FindInteraction handlers, detaches the
  `UserContentController` from the WebView (no script removals sent to a
  closed controller), and calls `Stop()` and `Close()` under
  `controllerMutex_` while the parent window still exists. It sets
  `nativeClosed_`, which makes `acceptsCallbacks()` false and makes the
  destructor skip `Stop()`, `DestroyWindow`, and `Close()`. The call is
  idempotent. A normal dispose is unchanged: the destructor removes the
  property before its own `DestroyWindow`, so `WM_DESTROY` finds no view.
- Port of #2957: every channel of the plugin uses
  `FlutterInappwebviewWindowsPlugin::messenger()`, a `PluginMessenger`
  wrapper that forwards to the registrar's messenger. The plugin destructor
  detaches it first, so later `Send` and `SetMessageHandler` calls are
  dropped. The wrapper is declared before the managers and is destroyed
  after them.

Evidence: `flutter_inappwebview_forge_windows/test/teardown_order_source_test.dart`
checks the `WM_DESTROY` path, the destructor guard, the detach order, and
that no source outside the plugin file uses `registrar->messenger()`. The
Windows example build runs on CI.

Remaining gaps: application quit with mounted InAppWebViews, closing one of
two Flutter engines' windows, and a KeepAlive WebView at quit need a Windows
run with WebView2 logs. 2026-12-10: the app-quit diagnostic found the process
did not exit after quit (a capture-object release deadlock, fixed) and then
passed 5/5; see
[Windows runtime diagnostics](#2026-12-10-windows-runtime-diagnostics-2778-2789-2875-2884). The pre-existing native GoogleTest file
(`windows/test/flutter_inappwebview_windows_plugin_test.cpp`) uses a default
plugin constructor that no longer exists and is not built; it was not changed.

## 2026-11-22 Keyboard and screen reader focus on macOS and Windows (#2952, #2953)

Upstream PRs [#2952](https://github.com/pichillilorenzo/flutter_inappwebview/pull/2952)
(macOS) and [#2953](https://github.com/pichillilorenzo/flutter_inappwebview/pull/2953)
(Windows), ported behind the new opt-in setting
`InAppWebViewSettings.enableAccessibilityFocus` (default `false`).

Root cause:

- macOS: Flutter focus could stand on the web view, but nothing made the
  `WKWebView` AppKit's first responder. Tab stopped on the view without
  entering the page. VoiceOver follows the first responder and found only an
  empty group for the platform view, so it could not read the page. The
  `_onMouseDown` workaround for upstream #2380 also unfocused Flutter on every
  click into the page.
- Windows: with visual hosting (composition controller) the page is a texture
  to Flutter. The WebView2 UI Automation tree is not attached to any window,
  so Narrator and NVDA saw nothing, and Win32 keyboard focus never moved into
  the page on Tab.

Fix:

- Platform interface: `enableAccessibilityFocus` (`bool?`, default `false`,
  supported on macOS and Windows).
- macOS: `InAppWebView+KeyboardFocus.swift`. A Dart `Focus` watcher (it never
  takes focus) around the `AppKitView` calls `_focusPage` with the Tab
  direction (`next`, `previous`, or none) or `_releasePage`. Native code
  makes the web view, or the Flutter view, first responder, and walks the key
  view loop once so WebKit picks the first or last element. The private
  `_webView:takeFocus:` delegate method returns the keyboard to Flutter and
  sends `_onTakeFocus`; `becomeFirstResponder` sends
  `_onBecomeFirstResponder` so a click moves Flutter focus onto the view.
  `_onMouseDown` now carries `accessibilityFocus`; Dart skips the unfocus
  only when it is set and Flutter focus is already on the view.
- Windows: the hidden host window class uses `InAppWebView::hostWindowProc`,
  which answers `WM_GETOBJECT`/`UiaRootObjectId` with
  `ICoreWebView2CompositionController2::get_AutomationProvider` through
  `UiaReturnRawElementProvider` (links `uiautomationcore`). The view is
  found through a window property. `moveFocus` calls `MoveFocus`
  NEXT/PREVIOUS after Tab traversal. A handled `MoveFocusRequested` returns
  Win32 focus to the Flutter view and sends `moveFocusRequested` on the
  custom platform view event channel.
- With the setting off every native entry point is a no-op or keeps the old
  path: `_focusPage`/`_releasePage` and `moveFocus` return without action,
  `_onBecomeFirstResponder` is not sent, `_webView:takeFocus:` walks the
  window key view loop as WebKit does without the delegate method,
  `hostWindowProc` falls through to `DefWindowProc`, `MoveFocusRequested` is
  left unhandled, and Dart keeps the #2380 unfocus.
- Lifetime: the Windows window property is removed first in the
  `InAppWebView` destructor (only if it still points at that view), and the
  move-focus callback is cleared there and in `~CustomPlatformView`. Dart
  clears the controller focus callbacks in `dispose`, closes the
  move-focus stream on dispose, and ignores channel errors from `moveFocus`.

Regression coverage: `test/accessibility_focus_setting_test.dart` in the
platform interface (default, round trip, supported platforms), and
`test/accessibility_focus_source_test.dart` source-contract tests in the
macOS (6) and Windows (5) packages.

Evidence: the macOS example builds (Xcode, deployment target 12.0); macOS
(35) and Windows (23) package tests pass; Windows relies on the CI build.

macOS Tab/Shift+Tab into and out of the page, a click into the page, and
typing passed on 2026-12-06
([details](#2026-12-06-macos-27-runtime-pass-2654-2793-2948-2952-2932)).

The macOS accessibility tree exposes the page content and the VoiceOver
activate action reaches the page (2026-12-06,
[details](#2026-12-06-macos-27-runtime-pass-2654-2793-2948-2952-2932)).

Remaining gaps: Windows Tab/Shift+Tab with Narrator and NVDA, including KeepAlive reattach. Windows
screen reader highlight rectangles may not match the page position (texture
hosting). `_webView:takeFocus:` is private WebKit API and is used only for
the delegate callback.

## 2026-11-21 Pre-encoded JSON handler results (#2948)

Upstream PR [#2948](https://github.com/pichillilorenzo/flutter_inappwebview/pull/2948), implemented with a parsed (not evaluated) delivery
path.

Root cause:

- A JavaScript handler result was always passed through `jsonEncode`. A
  handler that already held JSON text (from a cache, a file, or another
  bridge) had to decode it first, only for it to be encoded again.
- Upstream's change passes such text through unchanged. Native code then
  spliced the result into JavaScript source as `...resolve(<json>)` on
  Android, iOS, macOS, and Windows, and Linux ran it with
  `jsc_context_evaluate`. With text that is not produced by `jsonEncode`,
  invalid or untrusted text would run as code in the page.
- The error path built `new Error('<message>')` by escaping only single
  quotes, so a message with a backslash or newline broke the script.

Fix:

- New `JavaScriptHandlerJsonResult(String json)` in the platform interface.
  `JavaScriptHandlerJsonResult.encode` returns its text unchanged and
  `jsonEncode`s every other result; all six controllers use it. `toJson()`
  decodes the text, so the type also works nested inside other results.
- Android, iOS, macOS, and Windows embed the result as a string literal
  (`JSONObject.quote`, `JSONSerialization` with `.fragmentsAllowed`,
  `nlohmann::json::dump` with invalid UTF-8 replaced) and resolve with
  `JSON.parse`. A parse error rejects the `callHandler` promise. The handler
  entry is deleted before it is resolved or rejected.
- Linux builds the reply with `jsc_value_new_from_json`; invalid JSON (or
  text with an embedded NUL) answers with
  `webkit_script_message_reply_return_error_message`.
- Web already returns the text through `JSON.parse` in `web_support`; only
  the Dart encode changed.
- Error messages are encoded as string literals on iOS, macOS, and Windows.
- Results from `jsonEncode` are always valid JSON, so existing handlers
  resolve with the same values.

Regression coverage: `test/javascript_handler_json_result_test.dart` in the
platform interface (3 tests), and a
`test/javascript_handler_result_source_test.dart` source-contract test in the
Android, iOS, macOS, Windows, and Linux packages.

Evidence:

- Samsung SM-A165F, Android 17, WebView 157 (release build, 2026-11-21), and
  the iOS simulator (iPhone 18 Pro, debug build, 2026-11-22): valid JSON text resolved as an
  object; `{a:1}` rejected with `SyntaxError`; the injection text
  `1); window.pwned = true; (1` rejected and `window.pwned` stayed `false`;
  a 200,000-element array resolved (Android 122 ms, simulator 18 ms); a map,
  `null`, `JavaScriptHandlerJsonResult('null')`, and a throwing handler
  behaved as before (a string with quotes, U+2028, and `</script>`
  compared equal on Android);
- the Android, iOS simulator, and macOS examples build; the web package
  analyzes cleanly against the local platform interface.

Remaining gaps: Windows and Linux were validated only by source tests and CI
builds, not run; the iOS simulator logger cut the U+2028 string line, so that
comparison was not seen on iOS. macOS passed on 2026-12-06
([details](#2026-12-06-macos-27-runtime-pass-2654-2793-2948-2952-2932)).

## 2026-11-21 JavaScript dialog answers and native prompt control (#2901)

Upstream PR [#2901](https://github.com/pichillilorenzo/flutter_inappwebview/pull/2901), implemented with a `true` default and a Forge-side
Android dialog hardening.

Root cause:

- The Android dialog creators (`createAlertDialog`, `createConfirmDialog`,
  `createPromptDialog`, `createBeforeUnloadDialog`) returned on a missing
  activity without answering the `JsResult`. A Dart reply that arrived after
  `dispose()` (the chrome client clears `plugin`, so no activity) hit that
  path, and page JavaScript stayed blocked in `alert()`, `confirm()`,
  `prompt()`, or the before-unload prompt.
- `dispose()` cancelled only dialogs that were already shown. A result that
  was still waiting for the Dart reply was never answered.
- With no channel delegate, the handlers returned `false`, and the disposal
  chrome client was a plain `WebChromeClient`. Both let Android WebView open
  its own system dialog on a WebView that was being torn down.
- Apps could only suppress the native prompt by answering every `onJsPrompt`
  call with `handledByClient: true`.

Fix:

- `JsDialogResult` answers a `JsResult` at most once (`AtomicBoolean`). Every
  path (Dart reply, dialog buttons, channel error, missing activity, dispose)
  may answer; the first wins and late answers are ignored.
- The chrome client tracks unanswered results in `pendingJsResults`;
  `dispose()` cancels them. The dialog creators cancel when there is no
  activity, and a missing channel delegate cancels instead of returning
  `false`.
- `DisposedWebChromeClient` cancels all four JavaScript dialogs during
  teardown.
- New `InAppWebViewSettings.enableNativePromptDialog` (Android, iOS; default
  `true`, so existing behavior is unchanged). When `false`, a prompt that
  `onJsPrompt` does not handle (no callback, `null`, or
  `handledByClient: false`) is cancelled and `prompt()` returns `null`;
  `handledByClient: true` responses still apply. Upstream documented a `true`
  default but set `false` in code; Forge uses `true`.

Regression coverage: three source-contract tests in
`flutter_inappwebview_forge_android/test/stability_regression_test.dart` and
one in `flutter_inappwebview_forge_ios/test/javascript_panel_source_test.dart`.

Evidence, 2026-11-21, Samsung SM-A165F, Android 17, WebView 157 (release
build):

- `enableNativePromptDialog: false` with no callback and with
  `handledByClient: false`: `prompt()` returned `null` (14 ms, 6 ms);
  `handledByClient: true` with `CONFIRM` returned the value; turning the
  setting off with `setSettings` took effect on the next prompt;
- default setting: the native prompt dialog was shown and was removed 31 ms
  after the WebView was disposed;
- dispose while `onJsPrompt` was still waiting for Dart, then a reply 2.2 s
  later: no crash or error in logcat;
- the iOS example builds for the simulator.

iOS evidence, 2026-12-05, iPhone 17, iOS 27.2.1, `integration_test/ios_settings_data_diagnostic_test.dart`: with
`enableNativePromptDialog: false` and `handledByClient: false` `prompt()`
returned `null`; `handledByClient: true` with `CONFIRM` returned the Dart
value.

Remaining gap: the Android missing-activity path (late reply after dispose) was exercised only through
dispose, not with a detached activity.

Android detached-activity evidence, 2026-12-05, Samsung SM-S931B, Android 17
(API 37), WebView 158,
`integration_test/android_dialog_detached_activity_diagnostic_test.dart`: a
test-only channel in the example `MainActivity` detaches the plugin from the
activity (`onDetachedFromActivityForConfigChanges`) while the engine stays
alive. Dart answered `alert`, `confirm`, and `prompt` 1.5 s later with
`handledByClient: false`; with no activity each dialog was cancelled
(`confirm` `false`, `prompt` `null`) and the page script finished in 4.5 s.
After reattaching, Dart-handled answers returned `true` and the Dart value.
The crash buffer stayed empty. Resolved.

## 2026-11-21 Android screenshot encoder, cancellation, and PixelCopy (#2909-#2911)

Upstream PRs [#2909](https://github.com/pichillilorenzo/flutter_inappwebview/pull/2909),
[#2910](https://github.com/pichillilorenzo/flutter_inappwebview/pull/2910), and
[#2911](https://github.com/pichillilorenzo/flutter_inappwebview/pull/2911), ported
to Kotlin on top of the #2908 fix.

Root cause: Android `takeScreenshot` drew, scaled, and PNG/JPEG-compressed the
bitmap in one runnable on the WebView looper. A full-viewport PNG compress
takes hundreds of milliseconds, so every capture blocked the UI thread for
that long, and a capture could not be abandoned once requested.

Fix:

- `ScreenshotEncoder` runs scale and compress on one process-wide background
  `HandlerThread` (`fiwv-screenshot-encode`). The looper only parses the
  configuration and draws. The reply is still sent on the looper through
  `completeScreenshotResult`, so the result bookkeeping stays single-threaded
  and idempotent.
- Admission: at most 4 accepted captures per process (`MAX_IN_FLIGHT`) and 2
  per WebView (`MAX_PENDING_SCREENSHOTS_PER_WEBVIEW`) can hold bitmaps at once.
  A call over either limit replies `null` immediately. Before this change
  captures were serialized on the looper, so a third concurrent call on one
  WebView now returns `null` instead of waiting.
- `ScreenshotCancellationSignal` (platform interface) and the
  `cancellationSignal` parameter. The Android Dart controller sends a
  `requestId` and calls the new `cancelScreenshot` channel method. A native
  cancel replies `null`, removes a queued capture, and stops a running one at
  the next checkpoint; `CancellableByteArrayOutputStream` aborts
  `Bitmap.compress`. Other platforms reject pre-cancelled signals and discard
  late results in Dart only.
- `ScreenshotConfiguration.drawScaled` draws straight at `snapshotWidth` size.
  `usePixelCopy` (API 26+) copies the window surface; when the view is not the
  visible child of a window, the rect is not fully on screen, or the copy
  fails, it falls back to drawing.
- `dispose()` cancels every request after the looper queue is cleared, so
  unstarted requests release their admission slot.

Regression coverage: `flutter_inappwebview_forge_platform_interface/test/screenshot_cancellation_signal_test.dart`
(guard rules, serializer fields) and four source-contract tests in
`flutter_inappwebview_forge_android/test/stability_regression_test.dart`.

Evidence, 2026-11-21, Samsung SM-A165F, Android 17, WebView 157 (release
build, flutter.dev):

- default 1080x2105 PNG; `snapshotWidth: 300` gives 844x1645 with draw,
  `drawScaled`, and `usePixelCopy`; JPEG at 200 OK;
- `usePixelCopy` with a 300x5000 rect falls back to drawing (844x14063);
- cancel right after the call returns `null` in 0 ms; cancel after 30 ms
  returns `null`; a pre-cancelled signal returns `null`; the next capture
  succeeds;
- three concurrent calls: two images and one `null`;
- 60 consecutive captures at `snapshotWidth: 270` with draw, `drawScaled`, and
  `usePixelCopy`: 60/60 each (38.2 s, 34.8 s, 33.4 s).

Remaining gaps: UI-thread frame time during a capture was not measured; cancel
during `Bitmap.compress` was not isolated from cancel during the draw; dispose
with a capture in flight was not run on the device.

Evidence, 2026-12-05, Samsung SM-S931B, Android 17 (API 37), Qualcomm, WebView 158,
`integration_test/android_screenshot_robustness_diagnostic_test.dart` (a
full-viewport canvas of random pixels, PNG with `usePixelCopy`, 8.4 MB):

- five captures took 345-407 ms; a `getUrl` round trip on the main looper
  during them took at most 3 ms (11 ms when idle);
- cancels at 175, 245, and 298 ms of a 350 ms capture (inside the compress)
  replied `null` within 1-4 ms, and the next capture succeeded;
- disposing at 0, 20, and 60 ms after the call replied `null`, at 150 ms the
  image; two concurrent captures afterwards both succeeded, so no admission
  slot leaked.

All three gaps are closed; resolved on Android.

## 2026-11-21 JavaScript panel answers and Android screenshot robustness (#2943, #2908)

iOS and macOS (upstream [PR #2943](https://github.com/pichillilorenzo/flutter_inappwebview/pull/2943)): WebKit raises
`NSInternalInconsistencyException` ("Completion handler passed to ... was not
called") when a JavaScript panel handler is released unanswered. Paths that
could do so:

- iOS presented the panel from `window.rootViewController`. When another
  controller was already presented (a link menu, a modal), `present` failed
  silently and the handler was never called. `presentJavaScriptPanel` now
  walks to the topmost controller that is not being dismissed and answers the
  panel with its default value when the view is off-screen or UIKit rejects
  the presentation (`presentingViewController` stays nil).
- While timers were paused, a second `alert()` replaced the held handler
  without calling it, and `dispose()` released the held handler. Both now call
  it first (iOS and macOS).
- When the web view was released before the Dart callback returned,
  `self?.create...Dialog` did nothing. The panel is now answered with its
  default value (`()`, `false`, `nil`) on iOS and macOS.

Android (upstream [PR #2908](https://github.com/pichillilorenzo/flutter_inappwebview/pull/2908)): Forge already answered queued
screenshots on dispose, caught `OutOfMemoryError`, and defaulted a missing
`quality`. Remaining: a failed `Bitmap.compress` still replied with the
partial buffer (now `null`), and `snapshotWidth` overwrote the only reference
to the full-size bitmap, which was never recycled. Both bitmaps and the stream
are now released in `finally`; the scaled bitmap is recycled only when
`createScaledBitmap` returned a distinct object. The reply is sent once.

Evidence: `test/javascript_panel_source_test.dart` (iOS, macOS) and the
`takeScreenshot` test in the Android `stability_regression_test.dart` failed
before the fix. Example builds for Android, iOS Simulator, and macOS compile
(macOS with `MACOSX_DEPLOYMENT_TARGET=12.0`, because Xcode 27 rejects the
example's 10.15). Android device run, 2026-11-21, Samsung SM-A165F, Android 17
(API 37), WebView 157.0.8103.50, Flutter 3.47.8 release build:
`takeScreenshot` returned a PNG of 1080x2105 by default, 844x1645 with
`snapshotWidth: 300` (dp at density 2.8125), and a JPEG with
`snapshotWidth: 200, quality: 50`; 60 consecutive calls with
`snapshotWidth: 540` all returned data, without OOM or crash, and graphics
memory fell from 335 MB to 211 MB after the loop. iOS, 2026-12-05, iPhone 17, iOS 27.2.1, `integration_test/ios_settings_data_diagnostic_test.dart`:
`alert`, `confirm`, and `prompt` answered after the WebView was removed
returned normally without a crash. Same device: with an `InAppBrowser` modal
over the app, `alert` and `confirm` from the covered WebView were first
answered with their defaults without being shown. A full-screen modal takes the
covered Flutter view out of the window, so the WebView's `window` was nil and
no presenter was found. The lookup now falls back to
`UIApplication.shared.activeKeyWindow`; after the fix both panels appeared over
the modal, and tapping OK returned `ok` and `true`. Three cycles of
`pauseTimers()`, a second `alert()`, then dispose left the app working.
macOS evidence, 2026-12-05, macOS 27.2.1, the same diagnostic with `-d macos`
(example deployment target raised to 12.0 locally; Xcode 27 rejects 10.15):
panels answered after the WebView was removed and three `pauseTimers()`
dispose cycles passed. macOS shows panels with `NSAlert.runModal`, so the iOS
modal-presenter case does not apply. Remaining gap: a forced Android compress
failure (see runtime-validation-pending).

## 2026-11-21 Apple SwiftPM Flutter 3.41 baseline (#2951)

iOS and macOS ([#2951](https://github.com/pichillilorenzo/flutter_inappwebview/issues/2951)): both `Package.swift` manifests have depended on
`.package(name: "FlutterFramework", path: "../FlutterFramework")` since the
SwiftPM migration, but the pubspecs allowed Flutter 3.38.6 (iOS and the root
package) and 3.32.0 (macOS). Flutter creates the `FlutterFramework` package
from 3.41.0 (checked in the SDK history: `swift_package_manager.dart` has no
`FlutterFramework` at tag 3.38.6 and has it at 3.41.0), so an app on Flutter
3.38-3.40 with SwiftPM enabled could not resolve the manifest. CocoaPods
builds were not affected.

Fix: the root, iOS, and macOS packages and their examples require
`flutter: ">=3.41.0"`. The Dart constraint stays `^3.8.0`; Flutter 3.41
already implies a newer Dart. Android, Windows, Linux, Web, and the platform
interface keep `>=3.32.0`.

Evidence: `test/swiftpm_flutter_baseline_test.dart` in the iOS and macOS
packages fails when the manifest references `FlutterFramework` and the pubspec
allows a Flutter version below 3.41.

## 2026-11-13 Web `Sandbox.ALLOW_ALL` iframe sandbox

Web 1.0.5 (found during the pub.dev static-analysis cleanup, not a CSV
record): `iframeSandbox: Sandbox.ALLOW_ALL` was compared with `==`, but the
generated `Sandbox` equality compares against a null native value and never
matched, so the iframe received `sandbox="null"` (the most restrictive
sandbox). `isIframeSandboxAllowAll` in
`flutter_inappwebview_forge_web/lib/web/iframe_sandbox.dart` now detects the
value by its native value and the `sandbox` attribute is removed, on both
creation and `setSettings`. `test/iframe_sandbox_test.dart` failed before the
fix and passes after it. Runtime gate: browser check that an `ALLOW_ALL`
iframe has no `sandbox` attribute and can run scripts. Passed on 2026-12-06
in JS and Wasm builds ([Web browser runs](#2026-12-06-web-browser-runtime-in-js-and-wasm-builds-2811-2793-2955)).

## 2026-11-13 Android example build directory (Forge PR #1)

Android platform example (Forge PR #1, not a CSV record):
`example/android/build.gradle.kts` resolved `../build` from
`rootProject.layout.buildDirectory`, so outputs landed in
`example/android/build` and `flutter build apk` could not find the APK. The
example now resolves it from `rootProject.layout.projectDirectory`, matching
the root example. Example-only; no package release or channel change. A
source regression test failed before the fix and passes after it; the
Android package tests pass. Runtime gate: `flutter build apk --debug` in the
Android example on the pinned Flutter 3.44.8 (the local Flutter 3.50 requires
Gradle 9.3.1 and could not run the 8.13 example build). Evidence, 2026-12-05:
`fvm flutter build apk --debug` (Flutter 3.44.8) in the Android example built
`build/app/outputs/flutter-apk/app-debug.apk` and Flutter found it. Resolved.

## 2026-11-13 Xcode 27 / Swift 6.4 iOS and macOS build failure (Forge #2)

Forge-repository issue [Forge #2](https://github.com/emirkanacar/flutter_inappwebview/issues/2), not a CSV record. iOS 2.1.35 and macOS
1.1.10 (root 2.1.77) failed to compile on Xcode 27.2 / Swift 6.4.2:
`WKWebView.obscuredContentInsets` is `UIEdgeInsets` (iOS 26) /
`NSEdgeInsets` (macOS 26), but the 2.1.76 code assigned
`NSDirectionalEdgeInsets` and read `leading` / `trailing`; macOS public
cookie helpers used the internal `MyCookieManager.httpCookieStore` as a
default argument; and the macOS plugin stored the macOS 14-only
`ContainerManager` directly although the module targets macOS 10.14 (12.0
after the Flutter 3.50 template migration). iOS 2.1.36, macOS 1.1.11, and
root 2.1.78 assign/read the SDK inset type, drop the cookie default argument
(iOS parity; all callers pass the store), and store `containerManager` as
`Any?`. The Dart settings map (`top/left/bottom/right`), channel names, and
platform interface are unchanged; the Dart side was verified and left
unchanged. Source-contract regression tests failed before the fix and pass
after it. iOS/macOS package tests, `swift package dump-package`, the iOS
native lifecycle tests, and `flutter build ios --debug --no-codesign` /
`flutter build macos --debug` for both examples (Flutter 3.50.0, Swift
Package Manager plugin integration) pass. Runtime gate: an iOS 26+ and macOS
26+ run that applies `obscuredContentInsets` and reads it back through
`getSettings`, plus a CocoaPods-only host build.

iOS runtime, 2026-12-05, iPhone 17, iOS 27.2.1, `integration_test/ios_settings_data_diagnostic_test.dart`: `setSettings`
did not apply `obscuredContentInsets` (only creation did), so `getSettings`
read back `EdgeInsets.zero`. `setSettings` now assigns it on iOS 26+; the
diagnostic reads back `EdgeInsets(4, 20, 8, 30)`, and
`flutter_inappwebview_forge_ios/test/lockdown_and_cookie_policy_test.dart`
checks the branch. macOS evidence, 2026-12-05, macOS 27.2.1, the same diagnostic with `-d macos`
(example deployment target raised to 12.0 locally; Xcode 27 rejects 10.15): the same bug; `setSettings` now assigns
the insets on macOS 26+ too, and initial `(2, 10, 6, 12)` then `(4, 20, 8, 30)`
read back. `flutter_inappwebview_forge_macos/test/lockdown_and_cookie_policy_test.dart`
checks the branch. Remaining gap: the CocoaPods-only host build.

## 2026-08-21 Native WebView API gaps follow-up

Local feature, not a CSV issue. Root 2.1.77, platform-interface 1.1.22,
Android 1.0.56, iOS 2.1.35, and Windows 1.0.15 add NavigationParameters,
Profile `preconnect`, BFCache depth settings, opt-in WebViewBuilder,
`saveStateWithOptions`, ProcessGlobalConfig UI-thread startup mode,
Windows `DownloadJobController` parity, and iOS 26 `conversationContext`.
**Breaking Android floor:** `minSdk 24` + `androidx.webkit:1.16.0` (Track C).
Physical-device validation is tracked in
[runtime-validation-pending.md](runtime-validation-pending.md).

## 2026-08-21 Native WebView API gaps

Local feature, not a CSV issue. Root 2.1.76, platform-interface 1.1.21,
Android 1.0.55, iOS 2.1.34, and macOS 1.1.10 add mute, opt-in native
downloads, Android visual-state, iOS/macOS cookie observers, `findString`,
Profile headers/prefetch, feature-gated WebKit 1.15 navigation APIs, and
iOS 26 session-storage / Screen Time helpers. A `null`
`onDownloadStarting` response remains notify-only. Declared `minSdk 19`
is unchanged on that release line. Physical-device validation is tracked in
[runtime-validation-pending.md](runtime-validation-pending.md).

## 2026-08-21 iOS 27 `canOpenURL` deprecation

Upstream [#2882](https://github.com/pichillilorenzo/flutter_inappwebview/issues/2882)
was filed after the 125-issue CSV snapshot and does not change those export
counts. iOS 2.1.33 / root 2.1.74 remove the only `UIApplication.canOpenURL`
call site from `InAppBrowserManager.openWithSystemBrowser` and complete the
existing MethodChannel success/`cannot be opened!` contract from
`open(_:options:completionHandler:)`. macOS already reports
`NSWorkspace.shared.open` and is unchanged. Source-contract tests, SwiftPM
manifest validation, and the Xcode 27 iOS example debug build pass. An iOS 27
Simulator or device `InAppBrowser.openWithSystemBrowser` run, including a
malformed or unopenable URL, remains the runtime gate.

## 2026-08-21 Deprecated compatibility inventory

The 5.x `Options` classes, `androidOn*` / `iosOn*` callbacks, and
`IOS*` / `Android*` type names remain public compatibility shims. They are
not unused dead code. The application-facing mapping is
[Deprecated APIs](../documentation/deprecated-api.md). Public Dart shims and
MethodChannel names are not removed in this release. The sequence for host
apps and a later major-version removal is
[Deprecated API migration plan](deprecated-api-migration-plan.md).

`InAppWebViewSettings.saveFormData` now documents that Android Autofill
replaced WebView form-data saving: the setting is a no-op on API 26+ and has
no Dart replacement. Android native `clearCookies` / `clearAllCache` helpers
and the `saveFormData` setting field carry the same rationale instead of an
empty `@Deprecated` message.

Native Android SDK-deprecated call sites (`forceDark`, `saveFormData`,
`WebView.clearCache`, pre-Lollipop cookie APIs, AbsoluteLayout, legacy print)
stay behind `@file:Suppress("DEPRECATION")`. They were retained for the
original `minSdkVersion 19` floor; Android 1.0.56 / root 2.1.77 raised the
floor to 24, and the unreachable pre-API-24 branches were removed in the
Android 1.0.58 line (Phase 3 step 1). The remaining SDK-deprecated paths
are re-evaluated in Phase 3 step 2 of the deprecated API migration plan; see
[#2641 and #2685](#2641-and-2685--android-javawebview-deprecation-warning-backlog).
The example storage screen now uses `onReceivedError` instead of `onLoadError`.

## 2026-08-14 WebView prewarm and reuse helper

The root package now provides `InAppWebViewPreloader` for an opt-in
headless-to-inline handoff. It starts one existing `HeadlessInAppWebView`,
coalesces concurrent `prewarm()` calls, and passes the same native headless
owner plus `InAppWebViewKeepAlive` token to `InAppWebView(preloader: ...)`.
This avoids a second native WebView construction when a route is opened.

The feature reuses the existing Android/iOS/desktop/Web ownership path and
adds no native channel or public platform-interface contract. Source tests
cover single-flight prewarm, idempotent disposal, and ownership forwarding.
Release/profile measurements for cold-start time, first usable frame, memory,
and page-readiness behavior are still required before claiming a runtime
performance improvement. The application must retain the preloader for the
whole handoff and must not create it inside `build()`.

## 2026-08-13 Android/iOS lifecycle and settings refactor checkpoint

Source-validated lifecycle wave (Android 1.0.53, iOS 2.1.31, plus the
desktop/Web ownership slice). Public Dart and MethodChannel contracts are
unchanged.

- Ownership: KeepAlive and headless entries are non-null and removed before
  disposal; duplicate IDs dispose the previous owner; headless-to-normal
  transfer detaches the old map entry, re-registers the native WebView in the
  active map, and uses identity-checked cleanup so a late old wrapper cannot
  remove a newer owner. Plugin teardown snapshots and clears active/retained
  maps before disposing every WebView (Android, iOS, macOS). Print-job,
  Custom Tabs, authentication-session, and in-app-browser managers detach
  entries before disposing children.
- Coordinators: Android, iOS, macOS, Web, Windows, and Linux use an internal
  lifecycle coordinator for create, detach/reattach, and disposal; state
  transitions are serialized and disposal reaches the terminal state through
  guaranteed cleanup. Android no longer keeps a second `isDisposed` flag.
- Exactly-once completion: native callback results and default decisions,
  JavaScript UI (`alert`/`confirm`/`prompt`/`beforeunload`) error paths,
  bridge handler errors, archive/screenshot/PDF callbacks, async JavaScript
  (iOS/macOS drain pending results once during teardown), and Web async
  operations (operation IDs) complete once; a stale response cannot repeat a
  callback or fallback.
- Admission gates: incoming calls and outgoing events (including WebMessage,
  FindInteraction, and pull-to-refresh delegates) are rejected after disposal.
  Delayed Android IME, scroll-stop, context-menu, floating-menu, screenshot,
  and initial-load work, and delayed iOS keyboard, gesture, scroll,
  content-size, context-menu, focus, popup, and fullscreen work re-check the
  lifecycle before touching UI.
- Settings: Android skips unchanged content-blocker and asset-loader work; iOS
  skips unchanged content-blocker compilation, honors partial maps for
  `mediaType` and the scroll-disable axes, and maps `isPagingEnabled`
  correctly; Linux diffs against the previous snapshot; Web skips unchanged
  interop updates. iOS KVO registration is tracked per object/key path, and
  malformed screenshot options fall back to PNG defaults.

Runtime results and remaining gates are in the
[runtime register](runtime-validation-pending.md#runtime-results-recorded-so-far)
("Lifecycle wave" row).

On 2026-12-05 a Samsung SM-S931B (Android 17 / API 37, Qualcomm, WebView 158)
passed the Android lifecycle diagnostics: 50 KeepAlive and 50 headless
transfers (`android_lifecycle_transfer_diagnostic_test.dart`), IME after
dispose in virtual display and hybrid composition (#2555), the Flutter keyboard
after fullscreen exit (#2878, inset 0 to 313), and Vimeo fullscreen enter/exit
in virtual display and hybrid composition (#2819). The #2819 runs reported
`rendererGone=false`, so renderer loss itself was not exercised; the
diagnostic now forwards device taps so the player can be operated by hand.
The crash buffer stayed empty.

## Local feature and hardening records (not CSV issues)

These records are outside the 125-issue export. Their remaining runtime gates
are listed in
[runtime-validation-pending.md](runtime-validation-pending.md#records-outside-the-csv-export).

### Method-channel argument validation (iOS, macOS, Windows)

**Status:** iOS 2.1.38 / macOS 1.1.13 and Windows; runtime validation pending.
iOS and macOS read required arguments with `arguments!["key"] as! T` (about
170 sites) and Windows with `get_fl_map_value`, which throws
`std::out_of_range` / `std::bad_variant_access` with no handler, so a missing,
`null`, or wrong-type argument terminated the app. iOS/macOS now read required
values through `requiredArgument` (`Types/ChannelArguments.swift`) and complete
the call with an `invalid_arguments` `FlutterError`. Windows
`ChannelDelegate` wraps each `HandleMethodCall` in `HandleMethodCallGuarded`,
which catches C++ exceptions and completes with `invalid_arguments` only if
the handler has not already completed. Channel names, payload keys, and
optional defaults are unchanged; Linux typed getters already return defaults.
**Evidence:** `test/channel_argument_source_test.dart` in the iOS, macOS, and
Windows packages failed before and passes after; package tests, the iOS native
lifecycle tests, and both Apple example builds pass; a `swiftc` helper check
and a `clang++ -std=c++17` guard check against a stub Flutter wrapper cover
present, missing, `null`, wrong-type, throw-after-result, and non-`std::exception`
cases. **Required evidence:** an MSVC Windows build with the real wrapper and a
malformed call (for example `evaluateJavascript` without `source`) on each
platform returning `invalid_arguments` while the WebView keeps working.

### Browsing data deletion

**Status:** source-complete in platform interface, Android, iOS, macOS, Linux,
Windows, and root (2.1.80 line); Web not implemented. Android uses AndroidX
WebKit 1.16.0 `WebStorageCompat` behind `DELETE_BROWSING_DATA` and replies
once; iOS/macOS use `WKWebsiteDataStore` with the shared
`WebsiteDataSiteMatcher`; Linux clears `WEBKIT_WEBSITE_DATA_ALL` with a
standard-library matcher; Windows supports `deleteBrowsingData` only, through
`ICoreWebView2Profile2::ClearBrowsingDataAll` on a temp WebView of the default
environment. **Evidence:** Dart channel tests,
`tool/run_apple_website_data_matcher_tests.sh`,
`tool/run_linux_website_data_matcher_tests.sh`, Android debug APK, iOS
Simulator and macOS example builds. Linux and Windows native code was not
built. **Required evidence:** Android providers with and without the feature;
iOS/macOS removal of cookies, storage, IndexedDB, and service workers for the
site and subdomains only; Linux WPE run; Windows run that returns `false`
without `ICoreWebView2Profile2`.
**iOS evidence, 2026-12-05,** iPhone 17, iOS 27.2.1, `integration_test/ios_settings_data_diagnostic_test.dart`:
`deleteBrowsingDataForSite('https://www.example.com/path')` returned
`example.com`, removed cookies of `www.` and `sub.example.com` and the page's
localStorage, and kept `example.org`. macOS evidence, 2026-12-05, macOS 27.2.1, the same diagnostic with `-d macos`
(example deployment target raised to 12.0 locally; Xcode 27 rejects 10.15): same
result. Android evidence, 2026-12-05, Samsung SM-S931B, Android 17 (API 37), Qualcomm, WebView 158
(`DELETE_BROWSING_DATA` supported),
`integration_test/android_browsing_data_diagnostic_test.dart`:
`deleteBrowsingDataForSite` returned `example.com`, removed cookies of `www.`
and `sub.example.com` and the localStorage, and kept `example.org`;
`deleteBrowsingData` returned `true` and cleared cookies and localStorage of
every site. iOS, macOS, and Android with the feature are validated; an Android
provider without the feature, Linux, and Windows runs remain.

### `removeDataModifiedSince` timestamp unit

**Status:** fixed; iOS and macOS validated, Linux runtime pending. iOS/macOS read the Dart
millisecond timestamp as seconds, and Linux passed Unix seconds as a
microsecond `GTimeSpan`. Both native sides are fixed without a payload change;
Dart payload and native source-contract tests cover iOS, macOS, and Linux, and
the glib arithmetic was checked standalone. **iOS evidence, 2026-12-05,**
iPhone 17, iOS 27.2.1, `integration_test/ios_settings_data_diagnostic_test.dart`: a cookie set before the cutoff was kept and
one set after it was removed. macOS evidence, 2026-12-05, macOS 27.2.1, the same diagnostic with `-d macos`
(example deployment target raised to 12.0 locally; Xcode 27 rejects 10.15): same result.
**Required evidence:** Linux WPE run.

### Lockdown Mode and cookie policy

**Status:** source-complete in platform interface, iOS, macOS, root (2.1.80
line). `isLockdownModeEnabled` (iOS 16+, macOS 13+) is applied to the initial
`defaultWebpagePreferences` and every `decidePolicyFor:preferences:`
navigation; `nil` keeps the system value. `CookieManager.setCookiePolicy` /
`getCookiePolicy` use `HTTPCookieStorePolicy` (iOS 17+, macOS 14+).
Serialization, enum, channel, capability, and source-contract tests and both
Apple example builds pass. **Required evidence:** `true` disables
JIT/WebAssembly and `false` re-enables them under system Lockdown Mode;
`setSettings` applies on the next navigation; `DISALLOW` blocks cookies for
default and container stores and `ALLOW` restores them.

**iOS evidence and fix, 2026-12-05,** iPhone 17, iOS 27.2.1, `integration_test/ios_settings_data_diagnostic_test.dart`.
On iOS 27 assigning `false` to `WKWebpagePreferences.isLockdownModeEnabled`
never returns and blocks the main thread (file probe: the log stopped at the
setter, also when the value was already `false`); since iOS Flutter runs Dart
on the same thread the app froze on a white screen. `applyLockdownMode` now
assigns only `true`, and only when the value changes; `false` and `nil` keep
WebKit's value. With this, `isLockdownModeEnabled: true` makes
`typeof WebAssembly` `undefined`, a fresh `false` WebView has `object`, and
`setSettings(false)` plus a navigation no longer freezes. Limitation: `false`
cannot turn off Lockdown for a WebView that already has it, nor override system
Lockdown Mode. Cookie policy: `DISALLOW` gave an empty `document.cookie` and
no stored cookie, `ALLOW` restored it (default store only). Source-contract
asserts are in `flutter_inappwebview_forge_ios/test/lockdown_and_cookie_policy_test.dart`.
Container store, same day: `DISALLOW` set through a container WebView's
controller (iOS 17 `containerId`) read back `disallow` and gave an empty
`document.cookie`; `ALLOW` restored it. The plugin uses the container's own
`httpCookieStore`, but the default store then also read `disallow`
(`allow` before): on iOS 27 WebKit applies the cookie policy to every store,
not per container. The diagnostic restores `ALLOW` on the default store.
macOS evidence, 2026-12-05, macOS 27.2.1, the same diagnostic with `-d macos`
(example deployment target raised to 12.0 locally; Xcode 27 rejects 10.15):
assigning `false` does not freeze on macOS 27 and works: a `true` page had
`typeof WebAssembly` `undefined`, and after `setSettings(false)` plus a
navigation it was `object` again, so macOS keeps assigning both values.
Cookie policy (default and container store) behaved as on iOS, including the
policy reaching the default store. macOS is validated.

### iOS `writingToolsBehavior` parsing

**Status:** fixed; iOS validated (round trip and UI). The native setting was `Int?`,
not visible to Objective-C, so KVC `ISettings.parse` skipped it. It is now
parsed explicitly; a source-contract test and the Simulator build pass.
**iOS evidence, 2026-12-05,** iPhone 17, iOS 27.2.1, `integration_test/ios_settings_data_diagnostic_test.dart`: `NONE`,
`LIMITED`, `COMPLETE`, and `DEFAULT` set in `initialSettings` read back through
`getSettings` (the value is a `WKWebViewConfiguration` property, so
`setSettings` does not change it). Writing Tools UI, 2026-12-05, same device
with Apple Intelligence, manual check in the same diagnostic: the edit menu of
a selected word offers Writing Tools for `COMPLETE` and not for `NONE`.

### Android `warmUpRendererProcess`

**Status:** source-complete in platform interface, Android, root (2.1.80
line). The handler needs the profile store, a non-empty container id, and
`WARM_UP_RENDERER_PROCESS`, calls the experimental
`Profile.warmUpRendererProcess()` reflectively, and replies `false` on any
missing piece or exception. Channel, capability, and source-contract tests and
the example debug build pass. **Required evidence:** a provider with the
feature starts a sandboxed renderer early (`adb shell ps`) and shortens the
first load; a provider without it returns `false`. Evidence, 2026-12-05,
Samsung SM-S931B, Android 17 (API 37), Qualcomm, WebView 158,
`integration_test/android_browsing_data_diagnostic_test.dart`: the feature is
supported, the call returned `true` and an empty container id `false`; with no
WebView in the test, a second `sandboxed_process0` appeared in `adb shell ps`
after the call. The first-load time was not measured and no provider without
the feature was available (that path is covered by source and channel tests).
Resolved on Android.

### Windows context menu

**Status:** source-complete in Windows 1.0.17 for `InAppWebView`,
`HeadlessInAppWebView`, and `InAppBrowser`. `types/context_menu.cpp` parses
the params and `ICoreWebView2_11.add_ContextMenuRequested` is registered only
when a menu is supplied; custom items need `ICoreWebView2Environment9`.
WebView2 has no dismiss event, so `onHideContextMenu` is not raised. The
parser passes a standalone C++ check; the WebView2 code was not built.
**Required evidence:** custom items after the defaults, click callbacks with
id and title, `hideDefaultSystemContextMenuItems`, menu types 7/5/8/9/0, no
change without a `ContextMenu`, nothing raised with `disableContextMenu`.

## Resolution summary

### Local iOS input accessory and autocorrection controls

**Local status:** Implemented and source-validated; physical iOS keyboard
validation pending. **Affected package:** iOS WebKit input responder and
platform-interface settings. The existing `disableInputAccessoryView` path
now reloads the WebView responder hierarchy when the setting changes and when
the keyboard is about to appear, so refocusing another HTML input does not
retain a stale accessory view. The cross-platform
`InAppWebViewSettings.disableAutocorrection` setting installs a document-start
script that applies `autocorrect="off"` and `spellcheck="false"` to current and
dynamically-added editable HTML elements. This is a page-content hint; it does
not change the system keyboard preference globally. **Required evidence:**
physical iOS 15+ keyboard validation for the accessory path, plus native
runtime validation on Android, iOS, macOS, Windows, Linux, and Web for editable
inputs/textareas/contenteditable elements with and without the new setting.

Physical iOS 27.2.1 (iPhone 17), 2026-12-06, opt-in
[`ios_input_accessory_autocorrection_diagnostic_test.dart`](../flutter_inappwebview_forge/example/integration_test/ios_input_accessory_autocorrection_diagnostic_test.dart):

- `disableAutocorrection` passes. Input, textarea, contenteditable, and an
  input added after load get `autocorrect="off"` and `spellcheck="false"`;
  turning the setting off restores the page's own values (a preset
  `spellcheck="true"` comes back, added attributes are removed); turning it
  on again reapplies them.
- `disableInputAccessoryView` passes when the page allows autocorrection
  (`--dart-define=IOS_INPUT_ACCESSORY_WITH_AUTOCORRECTION_OFF=false`). With
  the keyboard open, `visualViewport.height` is 416 pt with the bar and
  484 pt without it, on the focused input and after focus moves to a
  textarea, a contenteditable element, and back; turning the setting on
  again restores 416 pt.
- **Platform limitation (iOS 27.2.1):** changing `disableInputAccessoryView`
  while the keyboard is open makes the keyboard show its predictive bar even
  on `autocorrect="off"` fields. Screenshots show the bar appear at the
  toggle itself; it stays after the accessory is turned back on and after
  a manual retap. `visualViewport.height` reports it at the next focus
  change (511 to 484 pt without the accessory, 443 to 416 pt with it).
  The trigger is the `reloadInputViews` call that applies the new accessory.
  Deferring the reload, skipping the reload on focus change, returning an
  empty view instead of `nil`, and reloading only the first responder all
  kept the bar, so no plugin-side fix was found. A value set in
  `initialSettings` was not measured separately. The diagnostic now checks
  that the accessory hides and returns, and logs the kept predictive bar;
  `--dart-define=IOS_INPUT_OBSERVE=true` pauses at each step for
  screenshots.
- iOS 15-17 physical runs remain open.

### #2690 - iOS 18 Writing Tools behavior

**Local status:** Implemented and source-validated; physical iOS validation
pending. **Affected package:** iOS WebKit settings and platform interface.
**Impact:** apps had no public Forge setting for choosing whether an iOS 18+
`WKWebView` used the system, complete, limited, or disabled Writing Tools
experience. **Fix:** platform-interface 1.1.15 adds the
`IOSWritingToolsBehavior` enum and the iOS-only
`InAppWebViewSettings.writingToolsBehavior` setting. iOS 2.1.30 applies the
raw value to the initial `WKWebViewConfiguration` under an iOS 18.0 guard and
reports the effective value through `getSettings()`. iOS 15-17 and devices
without Writing Tools support retain WebKit's default behavior. Platform
interface tests and iOS source-contract tests pass. **Required evidence:**
physical iOS 18+ runs for `NONE`, `DEFAULT`, `COMPLETE`, and `LIMITED`,
including device capability fallback and `getSettings()` readback. The API
configures WebKit's Writing Tools behavior; it does not itself enable or
guarantee Apple Intelligence availability.

### Cross-platform container API (upstream PR #2825)

The Android, iOS, macOS, Windows, and Linux storage slice is available in root
2.1.66, Android 1.0.52, iOS 2.1.29, macOS 1.1.8, Windows 1.0.12, Linux 1.0.7,
and platform-interface 1.1.13. On Android,
`InAppWebViewSettings.containerId` binds an AndroidX WebKit `ProfileStore`
profile before WebView state initialization; on iOS 17+, it binds a UUID to a
`WKWebsiteDataStore`. `ContainerController` lists, checks, and deletes named
containers. Cookie operations scoped with `webViewController` use that
WebView's profile/data-store cookie store on Android and iOS. On iOS 17+,
`InAppWebViewSettings.proxySettings` is also applied to that WebView data
store; Android keeps its existing process-wide proxy API. Android WebView
110+ with `MULTI_PROFILE` and iOS 17+ are required. Source tests, the Kotlin
build, and the Xcode iOS example build pass. Android cookie flush now fans out
to all container profiles. `ContainerController.clearContainerData` now clears
supported container data without deleting the profile. Desktop cookie operations
now honor `webViewController` on macOS and Linux. macOS 14+ and Linux apply
proxy settings to the selected data store/network session; Windows maps the
first default proxy rule and bypass list to arguments for newly created
WebView2 environments. Explicit Windows `WebViewEnvironment` instances keep
their existing options. Desktop native adapters are source-complete;
Windows/Linux target builds and macOS runtime validation remain pending.

**2026-12-05, physical iPhone 17 with iOS 27.2.1 (USB):** [`ios_container_profiles_diagnostic_test.dart`](../flutter_inappwebview_forge/example/integration_test/ios_container_profiles_diagnostic_test.dart) passes: two containers isolate `localStorage`, and `hasContainer`/`deleteContainer` return `true`. Before this run the test always skipped (it parsed the first character of "Version 27.2.1" as the iOS major version) and built a 13-digit last UUID group, which iOS rejects, so `containerId` was ignored. The iOS 17+ part of PR #2825 is device-validated; Android profile separation and desktop target builds remain pending.

**2026-12-05, Samsung SM-S931B with Android 17/API 37 (WebView 158.0.8127.92, USB):** [`android_container_profiles_diagnostic_test.dart`](../flutter_inappwebview_forge/example/integration_test/android_container_profiles_diagnostic_test.dart) passes. Two containers keep separate `localStorage`, and `hasContainer` returns `true` for both. Chromium treats a profile as in use for the rest of the app process once a WebView has used it; this held even 16 s after the WebViews were destroyed. `deleteContainer` therefore returns `false` in that process and keeps the profile, which matches the documented "when it is not in use" contract; it does not crash. A second app process (`flutter test --no-uninstall`, then a run with `RUN_ANDROID_CONTAINER_CLEANUP=true`) lists both leftover profiles, deletes them with `true`, and `hasContainer` then returns `false`. The Android part of PR #2825 is device-validated; desktop target builds remain pending.

| Local status | Count | Meaning |
| --- | ---: | --- |
| Resolved locally; runtime validation pending | 77 issues | The source, regression, and host/build boundary is complete; the remaining real validation is tracked in [runtime-validation-pending.md](runtime-validation-pending.md). |
| Resolved locally; no runtime gate | 1 issue ([#2709](https://github.com/pichillilorenzo/flutter_inappwebview/issues/2709)) | The pure Dart serialization path and regression test pass; no device/provider behavior is involved. |
| Closed by source review | 1 issue ([#2745](https://github.com/pichillilorenzo/flutter_inappwebview/issues/2745)) | No plugin-owned security sink was found; no package runtime gate is required. |
| Host/platform-specific boundary | 15 issues ([#2570](https://github.com/pichillilorenzo/flutter_inappwebview/issues/2570), [#2584](https://github.com/pichillilorenzo/flutter_inappwebview/issues/2584), [#2598](https://github.com/pichillilorenzo/flutter_inappwebview/issues/2598), [#2636](https://github.com/pichillilorenzo/flutter_inappwebview/issues/2636), [#2659](https://github.com/pichillilorenzo/flutter_inappwebview/issues/2659), [#2680](https://github.com/pichillilorenzo/flutter_inappwebview/issues/2680), [#2688](https://github.com/pichillilorenzo/flutter_inappwebview/issues/2688), [#2698](https://github.com/pichillilorenzo/flutter_inappwebview/issues/2698), [#2713](https://github.com/pichillilorenzo/flutter_inappwebview/issues/2713), [#2723](https://github.com/pichillilorenzo/flutter_inappwebview/issues/2723), [#2727](https://github.com/pichillilorenzo/flutter_inappwebview/issues/2727), [#2753](https://github.com/pichillilorenzo/flutter_inappwebview/issues/2753), [#2796](https://github.com/pichillilorenzo/flutter_inappwebview/issues/2796), [#2815](https://github.com/pichillilorenzo/flutter_inappwebview/issues/2815), [#2831](https://github.com/pichillilorenzo/flutter_inappwebview/issues/2831)) | The issue remains visible for host/provider/engine/application/site/dependency tracking, but no Forge-owned code change is justified by the available evidence. |
| Open implementation or reproduction | 31 issues | The active queue and acceptance criteria are tracked in [open-work-plan.md](open-work-plan.md). |

#### #2811 - Flutter web WASM (`dart2wasm`) compilation

**Local status:** Resolved locally; JS and Wasm browser runs pass 17/17 on 2026-12-06 ([details](#2026-12-06-web-browser-runtime-in-js-and-wasm-builds-2811-2793-2955)). **Affected package:** platform interface, Web, and root package. **Impact:** `flutter build web --wasm` failed because `InAppLocalhostServer` imported `dart:io` on every compilation target, and JS `nativeCommunication` callbacks passed raw `JSAny` values that dart2wasm does not auto-convert. **Fix:** localhost `dart:io` types are gated with `if (dart.library.io)`; `InAppLocalhostHttpRequest` is a `HttpRequest` typedef on VM platforms; Web callbacks convert view IDs and argument lists to Dart primitives. Platform-interface and Web tests pass, and both example apps compile with `--wasm`. **Required evidence:** Chrome with WasmGC, load a same-origin iframe WebView, confirm load/history/bridge events, and confirm cross-origin URL reads still return `null`.

#### #2673, #2594 - Android provider-specific `forceDarkStrategy` casts

**Local status:** Implemented and source-validated; provider/device validation pending. **Affected package:** Android native WebSettings compatibility boundary. **Impact:** affected WebView providers can report `FORCE_DARK_STRATEGY` as supported while their `WebSettingsWrapper` cannot be converted to the provider's internal `ContentSettingsAdapter`, causing a `ClassCastException` during WebView creation or settings readback. **Fix:** `forceDarkStrategy` setter and getter calls now fail open: provider exceptions are logged, the requested strategy is left at the provider default, and real-settings readback omits the unavailable value. **Required evidence:** Huawei/HONOR and OnePlus devices on the reported Android/WebView versions, with `forceDarkStrategy` set and read during create/update/dispose cycles.

#### #2707 - macOS browser-window teardown ownership

**Local status:** Implemented and source-validated; macOS/Xcode runtime validation pending. **Affected package:** macOS native WebView. **Impact:** a popup WebView could remain in the manager registry when its ownership state changed before disposal, leaving stale references during browser-window teardown. **Fix:** popup window IDs are removed unconditionally before the WebView releases its plugin reference. **Required evidence:** create/present/dismiss/recreate popup windows on macOS 11 through Tahoe with Xcode 26.

#### #2826 - macOS fractional platform-view frame drift

**Local status:** Implemented and source-validated; macOS runtime validation pending. **Affected package:** macOS platform-view container. **Impact:** AppKit autoresizing could round the native `WKWebView` width and origin away from Flutter's stable fractional platform-view bounds, causing content to resize or zoom across frames. **Fix:** the native WebView and controller no longer use autoresizing masks for sizing; the WebView frame is synchronized to finite controller bounds during initialization, layout, frame-size, bounds-size, and subview-resize callbacks. The source regression test passes, and the Xcode 27 macOS example build passes with a temporary `MACOSX_DEPLOYMENT_TARGET=12.0` command-line override. **Required evidence:** reproduce the fractional-width example on Retina macOS across supported macOS versions and confirm the native frame remains equal to the Flutter platform-view bounds during resize and refresh cycles.

#### #2697 - Android renderer callback type boundary

**Local status:** Implemented and source-validated; Android provider/device validation pending. **Affected package:** Android renderer-process client. **Impact:** a renderer callback delivered for a non-Forge WebView instance could throw a cast exception before the callback reached the channel layer. **Fix:** renderer callbacks now use a nullable type check and return for unrelated WebView instances. **Required evidence:** renderer unresponsive/responsive and renderer-gone flows across API 19/21/29/35/36 and OEM providers.

#### #2831 - iOS 26 geolocation permission prompt

**Local status:** Host/platform boundary; no Forge-owned iOS 26 fix is available through the public WebKit API. **Affected scope:** iOS/WebKit system geolocation prompt. **Impact:** the upstream report says the native location dialog appears but its buttons cannot be tapped. The installed WebKit SDK declares `WKUIDelegate.webView(_:requestGeolocationPermissionFor:initiatedByFrame:decisionHandler:)` at iOS 27.0, not iOS 26.0. The iPhone 17 Pro iOS 26.2 diagnostic loads a secure HTTPS page but leaves `callbackOrigin=null`; no public iOS 26 delegate lets Forge decide or dismiss that prompt. **Implementation boundary:** the bridge is compiled and advertised for iOS 27+, where a fresh 2026-08-10 HTTPS deny-path diagnostic receives `https://example.com` in Dart and returns `error:1`. Platform-interface metadata and source tests now match the SDK availability. A private WebKit selector or JavaScript geolocation replacement would violate the plugin's public-API and security contracts, so iOS 26 prompt behavior remains an Apple/WebKit boundary. **Required evidence:** Apple should validate the interactive grant/deny prompt on physical iOS 26 devices; Forge's iOS 27 path remains covered by the Simulator diagnostic.

#### #2797 - Android InAppBrowser activity-result ownership

**Local status:** Implemented and source-validated; Android activity/provider validation pending. **Affected package:** Android `InAppWebViewChromeClient` and `InAppBrowserActivity`. **Impact:** the file chooser listener could return `true` with no active chooser or clear a pending chooser for an unrelated request code, allowing it to consume another plugin's activity result. **Fix:** the ChromeClient now returns `false` for unclaimed or unknown results; only picker request codes clear file callbacks, and browser dispatch continues to iterate a snapshot of its listener list. **Required evidence:** keep an InAppBrowser foreground while a permission/activity-result plugin completes a request, then cover file chooser cancel/capture flows on Android API 35/36 and OEM providers.

#### #2709 - Android internal-storage path-handler serialization

**Local status:** Resolved locally; source and focused Dart regression tests pass; no native runtime gate. **Affected package:** Android Dart asset-loader API. **Impact:** `AndroidInternalStoragePathHandler.toMap()` could recursively call itself and overflow the stack. **Fix:** the override calls `super.toMap()` once and adds `directory`; the regression test verifies the base fields and directory are serialized without recursion.

#### #2711 - iOS missing-plugin error from a stale `goBack()` call

**Local status:** Resolved; physical iOS 27 device run passes. **Affected package:** iOS Dart controller and native platform-view channel lifecycle. **Impact:** the upstream report contains a production `MissingPluginException` for `goBack` on the WebView channel, affecting a reported subset of users after navigation/back handling. **Root cause boundary:** native `ChannelDelegate.dispose()` removes the method handler while a Dart controller can remain reachable during scene/platform-view teardown. **Fix:** iOS `goBack()` now catches only `MissingPluginException` from that stale channel path and treats it as an idempotent no-op; normal native errors remain unchanged. The regression test fails against the original implementation and passes after the fix. iOS package tests (2/2), SwiftPM manifest validation, and the iOS Simulator build pass. The iPhone 17 Pro disposal diagnostic now accepts the safe `WebView navigation started` result as well as `WebView disposed` and completes four teardown cycles without a missing-plugin failure or app crash. **Required evidence:** run a #2711-specific physical/device matrix with `PopScope`, scene background/foreground, platform-view removal/recreation, stale-controller calls, and channel/engine reattachment tracing.

**2026-12-05, physical iPhone 17 with iOS 27.2.1 (USB):** [`ios_runtime_records_diagnostic_test.dart`](../flutter_inappwebview_forge/example/integration_test/ios_runtime_records_diagnostic_test.dart) passes 4/4 cycles: an app background/foreground transition, then `goBack()` sent while the platform view is torn down, completes without `MissingPluginException` or a crash. Calling a controller after Dart disposal stays a debug-mode assertion by design.

#### #2814 - Windows child-window teardown

**Local status:** Resolved locally; Windows 11 / WebView2 158 child-window close/reopen with and without `FindInteractionController` passes on 2026-12-10 ([details](#2026-12-10-windows-runtime-diagnostics-2778-2789-2875-2884)). **Affected package:** Windows WebView2/FindInteraction teardown. **Impact:** closing a child window in the reported multi-window setup exits the host process, with logs pointing at `FindInteractionController` and WebView2 environment teardown. **Root cause:** the controller removed its WebView2 find event handlers after `Stop()`/`Close()`, when the WebView2 object could already be in an invalid state. **Fix:** `InAppWebView::~InAppWebView()` now disposes and releases `FindInteractionController` before stopping, destroying, or closing the WebView2 controller. Static source regression coverage passes. **Required evidence:** reproduce the reported Windows 11 multi-window flow with and without `FindInteractionController`, then run child-window close/recreate cycles on supported WebView2 versions and confirm the host process remains alive.

#### #2839 - Windows Visual Studio 2026/MSVC 14.5x build failure

**Local status:** Implemented; Visual Studio 2026 validated on 2026-12-10: the example and a new consuming app build with the `Visual Studio 18 2026` generator, MSVC 19.52 and Windows SDK 10.0.26100 in clean and incremental debug, profile and release builds, and the Windows runtime diagnostics pass ([details](#2026-12-10-windows-runtime-diagnostics-2778-2789-2875-2884)). Visual Studio 2022 compatibility is not checked (not installed on that machine). **Affected package:** Windows native CMake target. **Impact:** Visual Studio 2026/MSVC 14.5x can fail with STL1011 from `<experimental/coroutine>`, intermittent C1041 PDB contention under parallel `/MP` builds, and older WIL headers that do not compile cleanly with Windows SDK 10.0.26100. **Fix:** Windows 1.0.9 updates WIL to `1.0.260126.7`, adds `/FS` to serialize PDB writes, and defines Microsoft's `_SILENCE_EXPERIMENTAL_COROUTINE_DEPRECATION_WARNINGS` compatibility escape hatch for the current C++17 target. The WebView2 dependency was already at PR #2869's `1.0.4078.44` version. Static CMake source coverage passes. **Required evidence:** build the Windows example and a consuming app with Visual Studio 2026/MSVC 14.5x and Windows SDK 10.0.26100, then run clean and incremental builds and WebView navigation/runtime smoke tests; confirm VS 2022 compatibility remains intact.

#### #2736 - Windows InAppBrowser resize after teardown

**Local status:** Resolved locally; Windows 11 / WebView2 158 InAppBrowser resize, minimize/restore and close races pass in debug and profile builds on 2026-12-10 ([details](#2026-12-10-windows-runtime-diagnostics-2778-2789-2875-2884)). **Affected package:** Windows InAppBrowser. **Impact:** a late `WM_SIZE` callback could reach a released WebView2 controller during focus/resize or window teardown. **Fix:** the resize path now checks both the browser wrapper and WebView2 controller before updating bounds. **Required evidence:** minimize/restore, close/resize races, focus transitions, and release builds on supported Windows/WebView2 versions.

#### #2752 - Windows WebView2 controller crashes during resize/teardown

**Local status:** Implemented in Windows 1.0.10; resolved locally: Windows 11 / WebView2 158 create, resize, minimize/restore, navigation, dispose and recreate cycles, with and without a transparent background, pass in debug and profile builds on 2026-12-10 ([details](#2026-12-10-windows-runtime-diagnostics-2778-2789-2875-2884)). **Affected package:** Windows WebView2 controller lifetime. **Impact:** the upstream stack reaches `put_Bounds` and `put_RasterizationScale` while the controller is being closed, producing a native access violation in the WebView2/VC runtime path. **Root cause hypothesis:** late Flutter platform-view geometry callbacks can overlap controller teardown. **Fix:** resize, position, and visibility callbacks now stop immediately after disposal begins and serialize controller access with teardown through a mutex. **Required evidence:** reproduce transparent-background WebView creation on the affected Windows/WebView2 matrix, then run resize, minimize/restore, navigation, close, and recreate cycles in debug and release builds; confirm no access violation and no leaked child window.

#### #2763 - iOS popup WebView manager lifecycle

**Local status:** Implemented and source-validated; the rejected-popup path is validated on iOS 26.0, 26.2, and 27.0 Simulators and one physical iOS device run, while the broader physical matrix remains pending. **Affected package:** iOS `WKUIDelegate` popup creation. **Impact:** the rejected popup target was previously loaded into the caller WebView even when `onCreateWindow` returned `false`, so an external launch caused a duplicate embedded navigation. **Fix:** rejected or unhandled popup callbacks now remove the pending transport without loading the target; explicit `controller.loadUrl` from the callback remains available for same-window handling. Missing managers still return `nil` instead of synthesizing window ID `0`. **Evidence:** the opt-in `ios_popup_default_handling_diagnostic_test.dart` receives `https://example.com/popup` in `onCreateWindow`, returns `false`, and keeps the caller at `https://example.com/` on all three runtimes and on the physical iOS run. **Required evidence:** repeated `window.open`, `onCreateWindow` returning `false`/`true`, returned child attachment, navigation, disposal, and scene transitions on physical iOS 15-26.

#### #2745 - JavaScript `eval()` security claim

**Local status:** Closed by source review; no package vulnerability established. **Affected scope:** JavaScript bridge and generated plugin scripts. **Source review:** the only dynamic evaluation sites are the explicit Android content-world and Web iframe `evaluateJavascript` API wrappers, each receiving the caller-supplied `source` argument. Static regression tests pin those API boundaries and prevent accidental additional dynamic sinks. `evaluateJavascript` is an explicit public API and is not evidence of a package vulnerability by itself. A future claim still requires a concrete untrusted source-to-privileged-sink path and exploit reproduction.

#### #2536 - Android `Bundle.getSerializable` scanner finding

**Local status:** Fixed in source and Android 35 happy-path validated; negative/runtime matrix pending. **Affected package:** Android InAppBrowser and Chrome Custom Tabs activity handoff. **Impact:** plugin-owned activity extras previously used Java serialization for Flutter maps/lists, matching the scanner's `Bundle.getSerializable` trace. **Fix:** all browser activity maps/lists now use a recursive `Bundle` primitive/nested-`Bundle` codec; no `getSerializable`, `putSerializable`, or `java.io.Serializable` references remain in Android native source. During the Android 35 validation the Custom Tabs manager channel typo was corrected and its service session was kept bound until activity destruction so lifecycle callbacks survive the external tab transition. Activities remain `android:exported="false"`. **Evidence:** Android package tests pass (42 tests), the opt-in `emulator-5554` API 35 diagnostic passes for nested InAppBrowser and Chrome Custom Tabs payloads (`browserCreated`, `firstPageLoaded`, `opened`, `loaded`, and `closed`), and the debug APK launches Chrome's Custom Tab with the requested URL. **Remaining evidence:** physical/provider matrix, activity restore/rotation, and malformed external extras.

On 2026-12-05 a Samsung SM-S931B (Android 17 / API 37, WebView 158) passed the restore/rotation run of `android_bundle_codec_activity_handoff_diagnostic_test.dart` with `RUN_ANDROID_BUNDLE_CODEC_ROTATION=true`: the host rotated to landscape and back while `InAppBrowserActivity` was resumed (page state kept, history URL loaded, browser closed) and while the Samsung Internet Custom Tab was on top (tab closed with Back, `closed` delivered, no fatal exception). Dart timers can stall while the Flutter activity is stopped behind the tab, so the host closes the tab instead of a Dart delay. The `bundleCodec` user-script marker read `null` before and after rotation on the `openData` page; that is a separate user-script observation, not a codec failure. Malformed extras and provider coverage remain pending.

#### #2687 - Android release JAR synchronization

**Local status:** Mitigated in the example release path; JDK/provider/publish validation pending. **Affected scope:** Android example Gradle output discovery and plugin release artifact synchronization. **Impact:** Flutter could report no APK or a stale release registrant could retain the dev-only `integration_test` plugin, masking the actual plugin release gate. **Fix:** the example Gradle script now resolves its root build directory from the project directory (`../build`), so release output is placed under `example/build` as Flutter expects. A normal `flutter build apk --release` regenerates release tooling without the dev-only `integration_test` registrant; with JDK 21, `flutter build apk --release --no-pub` produces `build/app/outputs/flutter-apk/app-release.apk`, and `:flutter_inappwebview_forge_android:syncReleaseLibJars` succeeds. The APK installs on the API 35 `emulator-5554`; `MainActivity` remains resumed and no fatal crash appears in the smoke log. **Remaining validation:** clean JDK 17/21 matrix, real provider/device, AAB/publish artifact inspection, and ensuring the first release-tooling regeneration is run after pub changes. The remaining #2685/#2641 deprecation warning families are separate active work.

#### #2782, #2783 - Android callback ownership and input stability

**Local status:** Implemented and source-validated; Android provider/device validation pending. **Affected package:** Android client-certificate callback boundary. **Impact:** a provider callback delivered for a non-Forge WebView could be force-cast before the certificate request was completed. **Fix:** the callback now uses a nullable Forge-WebView cast and cancels the request for unrelated WebViews. **Required evidence:** client-certificate and input/focus transitions across supported Android API levels and OEM providers.

#### #2619 - iOS custom scheme callback ownership

**Local status:** Implemented and source-validated; iOS WebKit runtime validation pending. **Affected package:** iOS custom URL-scheme handler. **Impact:** a scheme callback for a non-Forge WebView could force-cast the WebView and terminate the process. **Fix:** the handler now rejects unrelated WebViews with a structured URL-scheme task error and removes the task from its pending map. **Required evidence:** custom schemes, disposal during an outstanding task, and WebKit callback ordering on supported iOS versions.

#### #2778 - Windows headless WebView controller teardown

**Local status:** Resolved locally on 2026-12-10 (Windows 11 / WebView2 158): 20 headless create/resize/dispose/recreate cycles, 10 of them with a renderer crash (`Page.crash` or a killed renderer process) followed by `onProcessFailed`, `onWebContentProcessDidTerminate` and a successful reload. The run found and fixed dropped `onProcessFailed`/`onAcceleratorKeyPressed` callbacks and the missing headless `setSize`/`getSize` handlers ([details](#2026-12-10-windows-runtime-diagnostics-2778-2789-2875-2884)). **Affected package:** Windows headless WebView. **Impact:** a late size callback could dereference a released WebView2 controller during startup or renderer teardown. **Fix:** size setters/getters now require both the WebView wrapper and controller before accessing bounds. **Required evidence:** create, resize, renderer restart, dispose, and recreate cycles on supported WebView2 runtimes.

#### #2584 - iOS 18.4 Simulator/WebKit startup crash

**Local status:** Host/platform boundary; no Forge-owned source fix. **Affected scope:** iOS Simulator, Xcode, and WebKit startup. **Impact:** the upstream report describes an iOS 18.4 Simulator crash while loading `libswiftWebKit.dylib`; issue comments identify newer Simulator/Xcode/WebKit combinations as the relevant variable rather than a Forge call path. **Required evidence:** reproduce with the reported Xcode/iOS Simulator matrix, compare a minimal native `WKWebView` host and a physical device, and retain a symbolicated stack. The record is intentionally excluded from the runtime-validation implementation count and is not related to the internal WebMessage payload checks below.

#### #2698 - Android System WebView renderer crash after provider update

**Local status:** Host/platform boundary; no Forge-owned source fix. **Affected scope:** Android System WebView/Chromium provider. **Impact:** the upstream report contains Chromium renderer-termination logs on a Redmi Note 13 Pro 5G after a specific Android System WebView update and says rolling the provider back stopped the symptom. It provides no Forge package version, plugin stack frame, or plugin-owned callback/control point. **Required evidence:** compare the reported provider versions with a minimal native WebView host and the Forge example on the same device, then retain a symbolicated Chromium trace before considering a package change. This record is excluded from the runtime-validation implementation count.

#### #2600 - iOS `windowId` popup `EXC_BAD_ACCESS`

**Local status:** Implemented and source-validated; iOS device/Xcode runtime validation pending. **Affected package:** iOS popup `WKWebView` lifecycle. **Impact:** a popup created with `windowId` could receive stale KVO callbacks or evaluate JavaScript through a transient shared content-world/frame and terminate with `EXC_BAD_ACCESS`. **Fix:** popup window-ID initialization is deferred onto the main queue, deduplicated per navigation, protected by `windowCreated`/dispose guards, and routed through the initialized page world; KVO now verifies the observed object before touching WebKit state. **Required evidence:** iOS 15–26 physical devices, Xcode 16/26, `window.open`, popup attach/dispose/recreate, `evaluateJavaScript`, `callAsyncJavaScript`, and navigation callbacks.

#### #2654 - iOS/Android WebView disposal crash boundary

On 2026-08-13, the final iOS code on the connected physical device completed
100 disposal/recreate cycles with only safe `WebView disposed` /
`WebView navigation started` outcomes. The same device also passed 50
KeepAlive and 50 headless-to-normal transfer cycles without uninstalling the
app. The connected iPhone 17 Pro Simulator also passes the expanded 100-cycle
disposal/recreate diagnostic.

The 2026-08-13 run completed all 100 pending JavaScript calls with the safe
`WebView navigation started` result and exit code 0; this is Simulator evidence,
not physical-device or provider coverage.

On 2026-12-05 a Samsung SM-S931B (Android 17 / API 37, WebView 158) passed
`android_disposal_lifecycle_diagnostic_test.dart` with the default 100
cycles, alternating hybrid composition and virtual display: all 100 pending
JavaScript calls ended with `WebView disposed`, exit code 0, and logcat showed
no fatal exception, native crash, or ANR.

**Local status:** Implemented and source/runtime-diagnostic validated; the final iOS and Android lifecycle diagnostics pass on connected physical modern targets, while broader provider and OEM matrices remain pending. **Affected packages:** iOS and Android native WebView lifecycle. **Impact:** the upstream report describes an iOS `EXC_BAD_ACCESS` while navigating away and disposing the WebView, plus an Android renderer termination during the same teardown flow. **Fix:** iOS disposal is idempotent before observer/WebKit cleanup and completes both native-content-world and legacy async JavaScript callbacks with a structured `WebView disposed` error; late WebKit callbacks are ignored after the pending table is cleared. Android disposal is idempotent, completes pending async JavaScript callbacks before releasing the channel, and keeps fullscreen teardown before native WebView destruction. The physical iOS and Android API 36 targets both passed the final 100 disposal/recreate plus 50+50 ownership-transfer matrix with `--no-uninstall`. Android's renderer exit code `-1` during explicit WebView destruction is recorded as expected teardown evidence, with no app `AndroidRuntime`, fatal, or ANR failure. External [#2491](https://github.com/pichillilorenzo/flutter_inappwebview/issues/2491), which is outside the supplied export, reports the same renderer signature after back navigation; its exact affected-OEM path remains pending. macOS 27 passes 100 cycles after a fix that completes pending async calls when a navigation starts ([details](#2026-12-06-macos-27-runtime-pass-2654-2793-2948-2952-2932)). **Required evidence:** complete Android API 33+/OEM/provider matrices including hybrid composition, forced renderer teardown, fullscreen/IME, and renderer logs; complete physical iOS 15-26 keyboard/scene/popup/provider coverage.

#### Internal iOS cookie property decoding (no upstream issue mapping)

**Local status:** Implemented and source-validated; iOS WebKit cookie runtime validation pending. **Affected package:** iOS cookie manager. **Impact:** cookie cleanup could force-unwrap or force-cast an absent or provider-specific `originURL` property, or assume the website data type set cast succeeded. **Fix:** origin values and website data types are decoded with optional checks and return a safe failure when the platform shape is unsupported. **Required evidence:** cookie deletion with String/URL/missing origin properties across iOS 15-26. This internal hardening must not be read as a fix for upstream #2600.

#### Internal iOS WebMessageListener payload validation (no upstream issue mapping)

**Local status:** Implemented and source-validated; iOS WebKit/provider validation pending. **Affected package:** iOS WebMessageListener creation. **Impact:** malformed platform-channel maps could force-cast listener IDs, JavaScript object names, or origin rules and terminate the app. **Fix:** listener creation now validates all required fields and returns `nil` for malformed payloads. **Required evidence:** listener creation with missing/null/wrong-type fields and disposal during message delivery. This internal hardening must not be read as a fix for upstream #2584.

#### #2697 - Android asynchronous startup callback lifetime

**Local status:** Implemented and source-validated; Android cold-start/device validation pending. **Affected package:** Android WebView startup coordinator. **Impact:** callbacks queued for asynchronous WebView provider startup could run after plugin detach and target disposed WebViews. **Fix:** plugin detach marks the coordinator disposed, clears pending callbacks, removes main-handler work, and shuts down the startup executor. **Required evidence:** headless and regular WebView cold start, detach/reattach, and release/AOT cycles.

#### #2717 - Android WebStorage provider callback entries

**Local status:** Implemented and source-validated; Android provider validation pending. **Affected package:** Android WebStorage manager. **Impact:** provider callback maps containing unexpected entries could throw a cast exception while enumerating origins. **Fix:** entries are decoded with a nullable `WebStorage.Origin` cast and malformed values are skipped. **Required evidence:** origins/quota/usage calls across Android API levels and WebView providers.

#### Internal iOS navigation channel payload validation (no upstream issue mapping)

**Local status:** Implemented and source-validated; iOS device validation pending. **Affected package:** iOS WebView channel delegate. **Impact:** malformed `postUrl` or `loadData` payloads could force-cast typed data or force-unwrap invalid URLs. **Fix:** required values are validated and a structured `invalid_arguments` error is returned. **Required evidence:** malformed/null payloads and valid POST/data navigation across iOS 15-26. This internal hardening is not associated with upstream #2654, whose report is a disposal crash.

The same validation now covers `loadFile`'s required asset path, preventing a null channel value from reaching native file resolution.

#### #2619 - macOS custom scheme callback ownership

**Local status:** Implemented and source-validated; macOS WebKit runtime validation pending. **Affected package:** macOS custom URL-scheme handler. **Impact:** a non-Forge WebView callback could be force-cast and crash the application. **Fix:** unsupported WebViews now receive a structured task error and are removed from the pending task map. **Required evidence:** custom scheme loading and disposal during outstanding tasks on macOS 10.14+.

#### #2697 - Android URL callback ownership

**Local status:** Implemented and source-validated; Android provider/device validation pending. **Affected package:** Android navigation client. **Impact:** an unrelated WebView callback could be force-cast during URL navigation. **Fix:** navigation callbacks now return the platform default behavior for non-Forge WebViews. **Required evidence:** navigation and renderer callback flows across supported providers.

The same ownership guard now covers page-started, page-finished, document-start, document-end, and main-frame error callbacks.

#### #2805 - iOS proxy payload validation

**Local status:** Implemented and source-validated; iOS 17+ proxy runtime validation pending. **Affected package:** iOS proxy manager. **Impact:** malformed proxy settings or rules could force-cast rule lists/URLs or unwrap invalid rule objects. **Fix:** proxy settings use optional map decoding and discard malformed rules safely. **Required evidence:** valid, empty, malformed, and mixed proxy rule lists on iOS 17+.

#### Internal iOS WebMessageChannel payload and index validation (no upstream issue mapping)

**Local status:** Implemented and source-validated; iOS WebKit runtime validation pending. **Affected package:** iOS WebMessageChannel delegate. **Impact:** malformed port indices or message maps could index outside the ports array or force-cast channel payloads. **Fix:** indices are bounds-checked and malformed messages return structured argument errors. **Required evidence:** valid/invalid port indices, null messages, closed ports, and disposal during message delivery. This internal hardening is separate from upstream #2584's Simulator/WebKit startup crash.

#### #2697 - Android Chrome callback ownership

**Local status:** Implemented and source-validated; Android provider/device validation pending. **Affected package:** Android WebChromeClient. **Impact:** progress, title, icon, or touch-icon callbacks could force-cast unrelated WebViews. **Fix:** callbacks now ignore non-Forge WebViews safely. **Required evidence:** provider callback flows during navigation, renderer restart, and teardown.

#### #2783 - Android file chooser callback ownership

**Local status:** Implemented and source-validated; Android provider/device validation pending. **Affected package:** Android file chooser callback bridge. **Impact:** provider/activity lifecycle changes could make the generic callback shape incompatible with an unchecked `ValueCallback` cast. **Fix:** callback casts are nullable and unsupported shapes return without invoking a stale callback. **Required evidence:** single/multiple selection, capture mode, cancellation, rotation, and dispose/recreate flows.

#### #2717 - macOS WebStorage cleanup payload validation

**Local status:** Implemented and source-validated; macOS runtime validation pending. **Affected package:** macOS WebStorage manager. **Impact:** malformed data type, record, timestamp, or display-name payloads could force-cast and terminate the app. **Fix:** required fields are validated and malformed records are skipped or rejected with structured errors. **Required evidence:** fetch/remove records with valid, empty, missing, and mixed-type payloads.

### 2026-08-08 issue work

#### #2856 - Android nullable and malformed callback payloads

**Local status:** Hardened in Android 1.0.37 (root 2.1.40); device/provider validation pending. **Affected package:** Android Dart controller. **Environment:** Flutter 3.44.8/Dart 3.12.2 development baseline; published package compatibility minimum remains Flutter 3.38.6. **User impact:** malformed or nullable WebView provider fields could cause a Dart type error while converting request results or dispatching normal callbacks. **Hypothesis:** dynamic channel values were passed directly to `WebUri`, nullable public fields, non-null `String` locals, or an unchecked `List` cast. **Fix:** optional URL, title, source, origin, callback ID, touch-icon, safe-browsing, print-job, and context-menu values are accepted only when they are strings; permission request and cancellation payloads now also reject a non-map payload, non-string origin, or non-list resources container before decoding, while filtering unknown resource entries. Invalid values return the existing native default behavior or empty-title behavior; the public channel and result contracts are unchanged. **Regression evidence:** the Android nullability test reproduces the prior `String`-to-`List` cast failure with a valid origin and malformed resources container, and passes after the guard; null/malformed cancellation payloads are also ignored safely. **Required evidence:** Android API/provider matrix covering null, empty, malformed, and wrong-type callback fields.

**iOS/macOS/Windows counterpart (unreleased):** required method-channel arguments are no longer force-cast on iOS/macOS or read with throwing lookups on Windows; malformed calls complete with `invalid_arguments`. Evidence and runtime gate: [runtime-validation-pending.md](#method-channel-argument-validation-ios-macos-windows).

### #2636 — iOS 18.4/18.5 Simulator missing `libswiftWebKit.dylib`

**Local status:** Host/platform-specific boundary; no Forge package fix. **Affected scope:** Apple Simulator runtime, WebKit, Xcode, and deployment-target configuration. **Impact:** the application can abort at launch because the Simulator dyld cannot resolve the system Swift WebKit library. **Confidence:** Host-specific boundary.

The upstream crash is a `DYLD 1 Library missing` failure for `/usr/lib/swift/libswiftWebKit.dylib`, not a Swift symbol or plugin-owned library bundled by Forge. The upstream investigation reports that the failure is specific to iOS 18.4/18.5 Simulator combinations when the deployment target is below the affected runtime requirement; iOS 18.6 Simulator and physical devices work, and newer/older Xcode or Simulator configurations are available workarounds. Forge intentionally supports iOS 15.0, so raising the package deployment target to 18.4 would break the supported contract and is not an acceptable fix.

**Required evidence:** if the host failure is reported again, capture the exact Xcode/Simulator runtime, architecture, deployment target, and whether the same app runs on a physical device. Re-test on a current Apple Simulator runtime before changing package code.

### #2659 — Android HTML time input picker NPE

**Local status:** Host/platform-specific boundary; no Forge package fix. **Affected scope:** Android framework/OEM WebView time picker. **Impact:** tapping the plus/minus controls for `<input type="time">` can terminate the process on affected Android 34+ Samsung devices. **Confidence:** Host/platform boundary from the native stack and source ownership review.

The supplied stack terminates in Android's `android.widget.TimePickerSpinnerDelegate.updateInputState` while handling a `NumberPicker` click. Forge's Android implementation delegates WebView UI to the platform and contains no `TimePickerDialog`, `DatePickerDialog`, or `TimePickerSpinnerDelegate` implementation to guard. The available plugin-owned file chooser callbacks are unrelated to HTML time input, so a speculative interception or replacement picker would change WebView behavior without a reproducible compatibility contract.

**Required evidence:** reproduce on the reported Samsung/API/WebView-provider matrix and compare the same HTML page in a minimal native Android WebView. Only add a Forge workaround if the failure is shown to cross the native WebView boundary and a stable interception API exists.

### #2727 — iOS modal sheet/dialog leaves WebView unresponsive

**Local status:** Host/platform-specific boundary; no Forge package fix. **Affected scope:** Flutter iOS platform-view gesture lifecycle. **Impact:** after dismissing `showModalBottomSheet` or `showDialog`, WebView JavaScript/touch handling can stop responding on older Flutter/iOS 26 combinations. **Confidence:** Host/platform boundary from the upstream reproduction history.

The upstream report has multiple confirmations that upgrading Flutter to 3.41/3.41.3 restores WebView interaction, while the failure appears across WebView plugins and is linked to Flutter platform-view gesture issues. Forge's iOS WebKit layer cannot safely reset Flutter's gesture arena or platform-view state. The repository keeps its Flutter compatibility baseline at 3.38.6; this record therefore remains a host/engine compatibility boundary rather than a speculative native patch.

**Required evidence:** if the failure is still reported on the supported baseline, capture the exact Flutter/Xcode/iOS versions and compare `flutter_inappwebview_forge` with a minimal native platform-view reproduction before considering a compatibility change.

### #2723 — iOS ListView/NestedScrollView taps stop after scrolling

**Local status:** Host/platform-specific boundary; no Forge package fix. **Affected scope:** Flutter iOS platform-view gesture arbitration. **Impact:** links inside a WebView can stop receiving taps after the containing ListView or ScrollView is scrolled. **Confidence:** Strong host-boundary evidence from the issue reproducer and linked framework workaround.

The upstream reproducer uses Flutter 3.35.5 and reports the failure only after parent scrolling. The linked [workaround](https://khal.it/blog/flutter-webview-tap-gestures-break-nestedscrollview-ios-fix) identifies this as a Flutter framework bug fixed by upgrading to Flutter 3.38.6+, which is Forge's compatibility baseline. Forge's iOS widget passes the caller's `gestureRecognizers` directly to Flutter's `UiKitView`; its native Swift layer can coordinate WebKit recognizers but cannot repair Flutter's gesture arena. Making `preventGestureDelay` or an eager recognizer the default would change public gesture arbitration for every iOS WebView and is not justified by the current evidence.

**Required evidence:** if the symptom reproduces on Flutter 3.38.6 or newer, capture a minimal example without `shouldOverrideUrlLoading` or external URL launching, compare a plain `UiKitView` and another WebView plugin, and record the exact iOS/Xcode/Flutter versions before considering a package-level change.

### #2713 — iOS Drawer dismissal leaves WebView touch unresponsive

**Local status:** Host/platform-specific boundary; no Forge package fix. **Affected scope:** Flutter iOS platform-view hit testing and gesture lifecycle. **Impact:** after a Drawer is dismissed, WebView taps and JavaScript-driven interaction can stop responding. **Confidence:** Strong host-boundary evidence from the upstream issue history.

The report aligns with Flutter's iOS platform-view gesture issue chain ([#175099](https://github.com/flutter/flutter/issues/175099), [#158961](https://github.com/flutter/flutter/issues/158961)). The reported PointerInterceptor/overlay workarounds act in Flutter's hit-testing layer, and the symptom is consistent with platform-view gesture state rather than a Forge WebKit callback or channel contract. Forge's iOS native layer cannot safely reset Flutter's gesture arena after a Drawer transition, so no speculative package patch is justified.

**Required evidence:** if the symptom reproduces on the supported Flutter 3.38.6 baseline, capture the exact Flutter/Xcode/iOS versions and a minimal platform-view reproduction, then compare another Flutter platform-view plugin or a native view. Only implement a Forge change if the failure crosses that host boundary and a stable plugin-owned control point is identified.

### #2598 — iOS draggable overlay scrolls the WebView

**Local status:** Host/platform-specific boundary; no Forge package fix. **Affected scope:** Flutter iOS platform-view hit testing and gesture arbitration. **Impact:** dragging a Flutter `Draggable`/`Positioned` widget above an iOS WebView can also scroll the WebView underneath. **Confidence:** Strong host-boundary evidence from the iOS 18/18.6 reports and source ownership review.

The report's moving overlay is owned by the host Flutter widget tree, while the Forge iOS widget passes `gestureRecognizers` directly to `UiKitView`. The native `gestureRecognizer` delegate permits simultaneous recognition, and the existing opt-in `preventGestureDelay` code only disables Flutter's delaying recognizer when the WebView itself is hit-tested; it cannot claim or cancel a pointer already targeted at an overlay. Changing that behavior globally would alter gesture arbitration for every iOS WebView and could break scrolling, links, and nested Flutter gestures.

**Required evidence:** reproduce a minimal overlay/WebView example on Flutter 3.38.6 and current stable across iOS 18+, compare a plain `UiKitView`, another WebView plugin, and a native view, and record whether the underlying scroll begins before or after the overlay's drag recognizer wins. Only add a Forge change if the failure crosses the Flutter hit-testing boundary and a stable plugin-owned control point is identified.

### #2815 — Android Firebase Auth reports missing initial state

**Local status:** Host/application/Firebase configuration boundary; no Forge
package fix. **Affected scope:** Android WebView auth redirects, Firebase
Authorized Domains, the consuming app's custom JavaScript, and the identity
provider flow. **Impact:** the reported Google sign-in flow reaches a white
page with `Unable to process request due to missing initial state` after the
account-selection redirect. **Confidence:** Strong host-boundary evidence;
the report uses Flutter 3.41.6/Android 12 and includes app-specific scripts
that rewrite the viewport, install a MutationObserver, save/restore auth
state, and reload the Firebase auth handler.

The supplied log also contains a `404` for the app's
`__/firebase/init.json`. A follow-up comment reports that adding the Android
package name to Firebase Authentication's Authorized Domains resolved the
same symptom. Forge exposes Web Storage and DOM storage through the Android
WebView, but does not automatically clear `sessionStorage` during navigation;
the reported snippet itself controls the auth-page reload and state restore.
There is therefore no reproducible plugin-owned storage or channel failure to
patch, and changing WebView storage semantics would risk breaking unrelated
OAuth flows.

**Required evidence:** reproduce with a minimal Firebase app and no custom
auth-page injection; verify the exact Firebase project, Authorized Domains,
OAuth redirect URI, SHA-1/package configuration, and WebView DOM-storage
settings; compare Android WebView with a native browser and a minimal
`InAppWebView` host. Reopen implementation work only if the minimal host still
loses state with valid Firebase configuration.

### #2793 — Typed JavaScript bridge events and handlers

**Local status:** Implemented additively in platform-interface 1.1.8 and root
2.1.57; the Android physical-device diagnostic passes, and the Web bridge
passes in JS and Wasm builds on 2026-12-06 ([Web browser runs](#2026-12-06-web-browser-runtime-in-js-and-wasm-builds-2811-2793-2955)), while broader Android
provider and other platform runtime validation remains pending. **Impact:** applications
must currently repeat low-level `evaluateJavascript` and handler boilerplate
for event-style communication and typed payload conversion. **Fix:** the new
`InAppWebViewController.bridgeEvents` helper installs an event API on the
runtime-configured bridge name, supports Dart and JavaScript listener
registration, dispatches JavaScript events through the existing handler
contract, and provides JSON/serialized typed handler codecs. Existing
`addJavaScriptHandler`, bridge readiness, forbidden-name, and native channel
contracts remain unchanged.

**Regression evidence:** platform-interface tests cover one-time installation,
duplicate listener suppression, JavaScript-to-Dart event dispatch, Dart-to-
JavaScript dispatch, and typed request/response conversion. Platform-interface
tests pass 7/7 and changed-file analysis reports no issues.

**Runtime evidence:** The opt-in Android diagnostic passed on 2026-08-12 with
JavaScript-to-Dart events, Dart-to-JavaScript dispatch, and an asynchronous
typed handler response. It used `--no-uninstall`, so the existing app install
was preserved.

**2026-12-05, physical iPhone 17 with iOS 27.2.1 (USB):** [`ios_runtime_records_diagnostic_test.dart`](../flutter_inappwebview_forge/example/integration_test/ios_runtime_records_diagnostic_test.dart) passes JS-to-Dart and Dart-to-JS events and a typed JSON handler response.

**Required validation:** broader Android provider coverage, plus Web,
Windows, macOS, and Linux examples
must verify bridge readiness, event ordering, listener removal, page reload,
disposal, handler exceptions, JSON-compatible payloads, and backpressure under
rapid emits. The helper must not be used before the WebView can evaluate
JavaScript.

### #2824 — iOS WebView URL does not load in an incomplete reproduction

**Local status:** Application callback configuration is the first confirmed
boundary; WebKit unresponsiveness still needs reproduction. **Affected scope:**
iOS navigation policy callback and WebKit page-process lifecycle. **Confidence:**
Strong application-level explanation, insufficient native evidence for a
plugin fix.

The upstream sample sets `shouldOverrideUrlLoading` to always return
`NavigationActionPolicy.CANCEL`. That explicitly prevents every navigation
from proceeding, including the initial page URL and subsequent redirects, so
the reported "URL not load" behavior is explained by the host callback. The
same report contains a `WebPageProxy::processDidBecomeUnresponsive` message,
but no complete stack trace, reproducible URL, native comparison, or minimal
page that separates a WebKit process hang from the unconditional cancellation.

**Required evidence:** first return `ALLOW` for the minimal sample and remove
the permission grant/callback overrides; then compare Safari, a minimal native
`WKWebView`, and Forge on the same HTTPS URL under the reported Xcode/Flutter
versions. Reopen Forge implementation work only if the page still fails with
an `ALLOW` policy and a reproducible WebKit/native trace.

### #2795 — iOS gesture ownership is lost around Flutter overlays

**Local status:** Active reproduction; no Forge-owned source fix established.
**Affected scope:** Flutter iOS platform-view gesture arena, `UiKitView`, and
Flutter controls layered above the WebView. **Confidence:** Strong report but
missing a native event trace.

The upstream report describes a `touchstart` reaching the WebView while a
Flutter `Slider` is touched above it, followed by a missing WebView
`touchend`. The current Forge path passes the caller's `gestureRecognizers`
directly to `UiKitView`. Its `preventGestureDelay` option only disables
Flutter's delaying recognizer after the WebView has already been hit; it cannot
identify an arbitrary Flutter overlay that owns the touch sequence. The iOS
native `hitTest` implementation likewise receives the platform-view hit, not
the Flutter overlay's ownership decision. Adding a global native recognizer or
forcing simultaneous recognition would risk stealing scroll, slider, and
WebView gestures from the host app.

**Required evidence:** reproduce with a minimal Flutter 3.38.6+ app containing
only an `InAppWebView` and a positioned `Slider`; capture Flutter gesture-arena
logs, `touchesBegan`/`touchesEnded`, the exact `gestureRecognizers` set, and
composition mode. Compare an empty set, an explicit vertical-drag set, and
the current `preventGestureDelay` setting. Reopen implementation work only if
the same ownership failure occurs in a minimal host without an overlay or
older Flutter engine.

### #2804 — iOS Passkey prompt is not shown

**Local status:** Active reproduction; no Forge-owned source fix established.
**Affected scope:** iOS 26 WebKit WebAuthn/passkey flow, relying-party site
configuration, and host-app entitlements. **Confidence:** Needs reproduction.

The upstream report is labeled as an iOS 26 issue, but contains no native
stack trace, passkey/WebAuthn JavaScript, relying-party ID, Associated Domains
configuration, or comparison with Safari and a minimal native `WKWebView`.
The supplied snippet is also incomplete. Forge's iOS implementation creates a
standard `WKWebViewConfiguration` and has no private or plugin-owned API that
can force WebKit to display a passkey prompt. Adding speculative JavaScript or
native credential code would risk changing the WebAuthn security boundary.

**Required evidence:** reproduce with a minimal HTTPS relying-party page on a
physical iOS 26 device; capture the WebAuthn exception/result, relying-party
ID, `apple-app-site-association`/associated-domain state, screen-lock and
passkey availability, and compare Safari, native `WKWebView`, and Forge. Only
reopen implementation work if the same valid page succeeds in Safari/native
WebKit but fails in Forge.

### #2570 — iOS Password AutoFill is not offered in `InAppWebView`

**Local status:** Host/application/site configuration boundary; no Forge package fix. **Affected scope:** iOS Password AutoFill, WKWebView, host-app entitlements, and the login site's HTML/domain association. **Impact:** iCloud Keychain suggestions appear in `ChromeSafariBrowser` but not in the reported `InAppWebView` login flow. **Confidence:** Needs host/device reproduction; the report has no HTML markup, Associated Domains entitlement, AASA response, or native comparison.

Apple's [Password AutoFill guidance](https://developer.apple.com/documentation/security/password-autofill) requires both the app's associated-domain setup and correctly identified fields; its [HTML guidance](https://developer.apple.com/documentation/security/enabling-password-autofill-on-an-html-input-element) calls for values such as `autocomplete="username"` and `autocomplete="current-password"`. Forge's iOS `preWKWebViewConfiguration` creates the standard `WKWebViewConfiguration`, process pool, and website data store, but exposes no plugin-owned Password AutoFill switch. The plugin also cannot add the consuming app's `webcredentials` entitlement, serve the site's `apple-app-site-association` file, or change a third-party login page's markup.

The different `ChromeSafariBrowser` result does not by itself establish a Forge regression: the two paths can use different app/domain association and browser credential contexts. No speculative native injection or credential bridge is justified without a physical-device comparison using the same domain, associated-domain entitlement, AASA response, and HTML form.

**Required evidence:** on a physical iOS device, verify the consuming app has `webcredentials:<domain>`, the domain serves a valid `apple-app-site-association`, the username/password fields use the required `autocomplete` values, and the same credential is available. Compare `InAppWebView`, `ChromeSafariBrowser`, and a minimal native `WKWebView` with the same URL and form; only implement a Forge change if the failure remains after those host/site prerequisites pass.

## Remaining validation and follow-up

Status lists and counts are in [runtime-validation-pending.md](runtime-validation-pending.md)
and [open-work-plan.md](open-work-plan.md). The records below keep root cause
and evidence only.

## Detailed findings

### #2760 — Windows pull-to-refresh without a vertical scrollbar

**Local status:** Implemented in platform-interface 1.1.14, Windows 1.0.13,
and root 2.1.67; resolved locally on 2026-12-10 (Windows 11 / WebView2 158): synthetic and real `InjectTouchInput` touch, indicator colours, and a consuming-app release build pass ([details](#2026-12-10-windows-runtime-diagnostics-2778-2789-2875-2884)).
**Affected package/platform:** Windows WebView2 inline `InAppWebView` and the
Flutter platform-view pointer bridge. **Impact:** pages that intentionally
hide or do not have a vertical scrollbar can opt into pull-to-refresh instead
of losing the refresh gesture. **Confidence:** Confirmed platform-view path;
WebView2 has no native refresh-control equivalent in the current adapter.

`PullToRefreshSettings.allowWithNoScrollbar` is an additive Windows-only
opt-in. When enabled, the Flutter pointer layer checks `window.scrollY <= 0`
on touch-down, accumulates a downward drag, and triggers the existing
`onRefresh` callback after the 80 logical-pixel threshold. A lightweight
Flutter indicator uses the controller's existing begin/end and color APIs.
The default remains disabled, so existing Windows WebView2 gestures are
unchanged; failed JavaScript top-edge checks safely disable the candidate
gesture. InAppBrowser and headless WebViews do not gain this inline platform
view gesture path.

The platform-interface capability metadata, generated serializer, Windows
controller, widget wiring, and regression source contracts are updated. The
platform-interface suite passes 14 tests and the Windows source-contract suite
passes 1 test. **Required evidence:** build the Windows example and a consuming
app on a supported Windows/WebView2 runtime; verify a no-scrollbar page
refreshes only from the top edge, a scrollable page does not refresh from the
middle, callback/end-refresh lifecycle works, color settings are honored,
and disabled/default settings preserve normal touch scrolling.

### PR #2243 - Android file chooser private-sandbox URI

**Local status:** Implemented in Android 1.0.41 and root 2.1.46; hostile
picker/provider runtime validation pending. **Impact:** A malicious third-party
file picker could return a `file://` URI into the host app's private data
directory, allowing the WebView to read and expose that file to page content.
**Confidence:** Confirmed native callback boundary from the upstream security
report.

The Android `InAppWebViewChromeClient` now canonicalizes file chooser paths to
collapse traversal segments, rejects paths under the host application's
canonical `ApplicationInfo.dataDir`, and applies a `/data/` defense-in-depth
check. The guard covers legacy single-URI results, modern single-select
results, and `ClipData` multi-select results. `content://` results and the
plugin's FileProvider capture URIs are not rejected.

The Android package suite passes 48/48 tests, `compileDebugKotlin`, and the
`assembleDebug` AAR task. **Remaining validation:** use an
external picker under test control to return private `file://` URIs, including
`../` traversal, mixed safe/private multi-select results, and API 19-35
provider variants; confirm the WebView receives no rejected URI and normal
content/capture selection still works. PR #2243 remains open upstream; no
upstream comment or state change was made.

### PR #2823 - Android audio capture file chooser

**Local status:** Implemented in Android 1.0.44 and root 2.1.51; audio
recorder/provider runtime validation pending. **Impact:** A page requesting
`audio/*` could open only the generic picker because the native chooser did not
offer or directly launch an audio recorder. **Confidence:** Confirmed missing
native intent path in the upstream PR and the Forge chooser implementation.

The Android `InAppWebViewChromeClient` now recognizes audio MIME types for
single-string and array accept lists. Capture-only audio requests use
`MediaStore.Audio.Media.RECORD_SOUND_ACTION` when the host has a recorder
provider; mixed chooser requests add the same intent only when it resolves.
Audio capture is intentionally independent of the camera permission guard used
for image and video capture. Recorder results continue through the existing
`Uri` callback path, so no channel or public Dart contract changes are needed.

**Remaining validation:** test `audio/*` and `audio/* capture`, mixed
`image/*,audio/*`, cancellation, returned `content://` URIs, missing recorder
providers, and camera-permission denied states on Android 10-16 and OEM WebView
providers. PR #2823 remains open upstream; no upstream state or comment was
changed.

### PR #2743 - Android WebAuthn support setting

**Local status:** Implemented in Android 1.0.45, platform interface 1.1.5,
and root 2.1.53; physical setting round-trip passes, while provider and
authenticator-flow validation remains pending. **Impact:**
Android WebView pages can explicitly opt into WebAuthn support for the
embedding app or, where the host has the required privileges, browser-wide
support. **Confidence:** Confirmed AndroidX WebKit API and feature-gated
settings path; runtime credential behavior is not yet validated.

The platform interface now exposes `WebAuthenticationSupport.NONE`,
`FOR_APP`, and `FOR_BROWSER`, together with `WebViewFeature.WEB_AUTHENTICATION`.
Android preserves WebView's default disabled behavior when the setting is
`null`, applies the selected level only after the AndroidX feature check, and
round-trips the effective value through `getRealSettings`. Unsupported WebView
providers therefore keep the existing default path rather than receiving an
unguarded compat call.

**Runtime evidence:** the 2026-08-12 physical Android diagnostic reports
`WEB_AUTHENTICATION=true` and effective `FOR_APP=1` through `getSettings()`.

**Remaining validation:** on Android 12-16 and representative OEM WebView
providers, verify `NONE`, `FOR_APP` with valid Digital Asset Links, and
`FOR_BROWSER` only for an appropriately privileged host. Exercise successful,
cancelled, and unavailable authenticator flows and confirm the effective
setting reported by `getRealSettings`. PR #2743 remains open upstream; no
upstream state or comment was changed.

### #2660 - Android Payment Request / Google Pay

**Local status:** Implemented in Android 1.0.46, platform interface 1.1.6,
and root 2.1.54; WebView-provider and physical-device validation pending.
**Impact:** Android WebView keeps the Payment Request API disabled by default,
so Google Pay pages cannot reach the Android WebView payment bridge unless the
embedding app explicitly enables the capability and satisfies Google's host,
provider, and merchant requirements. **Fix:** the public nullable
`InAppWebViewSettings.paymentRequestEnabled` setting is serialized through the
platform interface, exposed by `WebViewFeature.PAYMENT_REQUEST`, applied only
after `WebViewFeature.isFeatureSupported`, and returned by `getRealSettings`.
The Android library manifest declares the Chromium `PAY`, `IS_READY_TO_PAY`,
and `UPDATE_PAYMENT_DETAILS` intent queries required by the Payment Request
bridge. When the feature is unavailable or the setting is `null`, the plugin
does not make an unguarded compat call and preserves the WebView default.

**Runtime evidence:** the 2026-08-12 physical Android diagnostic reports
`PAYMENT_REQUEST=true` and effective `paymentRequestEnabled=true` through
`getSettings()`.

**Required validation:** exercise enabled and disabled Payment Request flows
on Android 12-16 with current Google WebView and representative OEM providers;
verify `IS_READY_TO_PAY`, successful and cancelled transactions, missing or
unavailable payment apps, merchant/host publication requirements, and the
`GOOGLE_PAY_SUPPORTED` suffix when a host supplies a custom user agent. The
manifest queries are plugin support; merchant configuration, Google Pay
publication, and any host-app permissions or policy remain the consuming
application's responsibility. The focused platform-interface and Android
tests plus `compileDebugKotlin` and `assembleDebug` pass.

### #2834 - Android Sec-CH-UA and Client Hints customization

**Local status:** Implemented in Android 1.0.47, platform interface 1.1.7,
and root 2.1.55; the physical Android User-Agent Client Hints diagnostic
passes, while the provider/request-header matrix remains pending.
**Impact:** Android WebView can emit `Sec-CH-UA` and related User-Agent Client
Hints while the plugin previously exposed only the legacy User-Agent string.
**Fix:** the Android-only nullable `InAppWebViewSettings.userAgentMetadata`
map accepts `brandVersionList`, `fullVersion`, `platform`, `platformVersion`,
`architecture`, `model`, `mobile`, `bitness`, and `wow64`; malformed brand
entries are filtered and `WebSettingsCompat.setUserAgentMetadata` is called
only when `WebViewFeature.USER_AGENT_METADATA` is available. Unknown fields
are ignored and unsupported WebViews retain their previous behavior.

This is a metadata customization API, not a guarantee that all Client Hints
headers can be suppressed: Chromium and the installed WebView still control
final header generation. **Runtime evidence:** the 2026-08-12 physical Android
diagnostic confirmed the configured platform, platform version, model, mobile
state, and full version list through `navigator.userAgentData`. On
2026-12-05 a Samsung SM-S931B (Android 17, WebView 158) passed the same
diagnostic, and a `fetch` subresource seen in `shouldInterceptRequest` carried
`sec-ch-ua: "ForgeBrowser";v="99"`, `sec-ch-ua-platform: "ForgeOS"`, and
`sec-ch-ua-mobile: ?1`, so the configured metadata reaches the request
headers on the current Google WebView. High-entropy request headers (sent only
after `Accept-CH`), custom User-Agent strings, partial metadata, and other
providers were not covered.
**Required validation:** Android 12-16 with current
Google WebView and representative OEM providers, comparing configured
metadata with request headers and `navigator.userAgentData`, including custom
User-Agent strings, empty/partial metadata, feature-unavailable providers,
and navigation/request interception behavior.

### #2846 - Android AGP 9 built-in Kotlin compatibility

**Local status:** Implemented in Android 1.0.48 and root 2.1.56; AGP 9,
Flutter >=3.47, and consuming-app validation pending. **Impact:** AGP 9's
built-in Kotlin model rejects plugins that force-apply the Kotlin Gradle
plugin. **Fix:** the Android library and both Forge example application
modules no longer apply `org.jetbrains.kotlin.android` from the `plugins`
block. They apply it only when the AGP major version is below 9 and configure
the Kotlin JVM target through `KotlinAndroidProjectExtension`. The root
example also no longer forces `android.builtInKotlin=false` or
`android.newDsl=false`.

**Required validation:** Flutter >=3.47 with AGP 9, Gradle 9, JDK 17, and
`android.builtInKotlin=true`; the legacy AGP 8/Flutter 3.44 path; both example
applications; plugin compile, release, and AAB tasks; and generated plugin
registrants. The Android static migration regression passes, but the current
environment does not provide the target Flutter/AGP 9 matrix.

### PR #2853 - iOS platform-view focus recovery

**Local status:** Implemented in iOS 2.1.25 and root 2.1.52; resolved on a
physical iOS 27 device. **Impact:** `requestFocus()` could return `false` and leave
`document.hasFocus()` false when an iOS WebView was embedded as a Flutter
platform view. **Confidence:** Confirmed native responder-selection path in
the upstream PR and the Forge implementation.

The iOS `InAppWebView.requestFocus()` implementation now walks the WebView
subtree, selects the first view that can become first responder, and falls back
to the WebView itself. Dart, platform-interface, and channel contracts remain
unchanged; `clearFocus()` is intentionally outside this focused fix.

**Remaining validation:** exercise `requestFocus()` after tab/platform-view
reattachment, verify `document.hasFocus()` and window focus events without a
physical tap, and compare iOS 15-26 device behavior with a minimal native
`WKWebView`. PR #2853 remains open upstream; no upstream state or comment was
changed.

**2026-12-05, physical iPhone 17 with iOS 27.2.1 (USB):** [`ios_runtime_records_diagnostic_test.dart`](../flutter_inappwebview_forge/example/integration_test/ios_runtime_records_diagnostic_test.dart) passes 3/3 keepAlive detach/reattach cycles: `requestFocus()` returns
`true`, `document.hasFocus()` is `true`, and a window `focus` event fires each
cycle, with no tap. Right after `onWebViewCreated` of a reattached WebView,
`requestFocus()` returns `false` because the `WKWebView` joins a window one
frame later and UIKit refuses first responder without a window; it returns
`true` once attached.

### #2873 — Restrict `FileProvider` paths

**Status:** Resolved in commit `9eaa2b791`. **Impact:** Security finding; no crash is required for this to matter. **Confidence:** Confirmed path.

The broad external-storage mapping has been removed from `flutter_inappwebview_forge_android/android/src/main/res/xml/provider_paths.xml`. The provider now exposes only the app-owned `Captures/` directory through `external-files-path`, plus the legacy public `Pictures/` and `Movies/` directories used on pre-N Android releases.

```xml
<external-files-path name="app_captures" path="Captures/"/>
<external-path name="pictures" path="Pictures/"/>
<external-path name="movies" path="Movies/"/>
```

The Android test suite covers all three mappings and asserts that the broad `path="."` mapping is absent. Android’s [FileProvider security guidance](https://developer.android.com/privacy-and-security/risks/file-providers) remains the reference for future path additions.

### #2875 — Windows crash on an unknown WebView2 permission resource

**Status:** Fixed in release 2.0.1 (platform interface 1.0.1); resolved locally: known and unknown permission kinds reach `onPermissionRequest` without a crash on Windows 11 / WebView2 158 on 2026-12-10, after the `SavesInProfile` fix ([details](#2026-12-10-windows-runtime-diagnostics-2778-2789-2875-2884)). **Impact:** Process-level crash on a normal website permission request. **Confidence:** Confirmed path.

WebView2 can provide a permission resource ID that this package does not know yet. In `flutter_inappwebview_forge_platform_interface/lib/src/types/permission_request.g.dart`, `PermissionResourceType.fromNativeValue(e)` is nullable, but the generated conversion force-unwraps the result. Issue [#2875](https://github.com/pichillilorenzo/flutter_inappwebview/issues/2875) reports resource ID `13` reaching this path and crashing a Windows application.

This was a forward-compatibility bug: the WebView2 enum can grow independently of the Dart enum. The exchangeable-object generator now filters only unsupported values from non-null enum collections, so known permission resources remain usable while a newly introduced native value is ignored. The same generated behavior is applied consistently to the other exchangeable enum collections.

The platform-interface regression test parses a request containing a known camera resource and native value `13`; it verifies that parsing succeeds and retains the known resource. The platform-interface analyzer and full test suite pass. A Windows native build still needs to be run on Windows before release.

### #2856 — Android `null` values cast to non-null `String`

**Status:** Hardened in Android 1.0.37 (root 2.1.40); device/provider validation pending. **Impact:** Runtime crash after upgrading to the 6.2 beta line. **Confidence:** Confirmed path.

Issue [#2856](https://github.com/pichillilorenzo/flutter_inappwebview/issues/2856) reports `type 'Null' is not a subtype of type 'String'`. The Android event handlers currently read platform-channel values as non-null strings, for example `origin` and `resources` in `InAppWebViewController`’s `onPermissionRequest` handler, and `url` in the safe-browsing handler. Native WebView callbacks can omit or change optional fields across OS/WebView versions.

The Android Dart event dispatcher now validates nullable and non-string `origin`, `url`, title, callback IDs, and other optional string values before constructing public types or dispatching callbacks. The permission request and cancellation paths additionally validate the channel map and resources container, normalize string resource entries, and return native default behavior for malformed payloads. It filters unknown permission-resource entries and uses an empty title for a context-menu item when Android omits or corrupts its optional title. Missing data in geolocation, permission, and safe-browsing callbacks returns control to the native default behavior. Regression coverage exercises null and wrong-type callback payloads, including a valid-origin/non-list-resources payload and malformed cancellation payloads.

### #2850 — iOS console arguments lose object and Error data

**Status:** Fixed in iOS 2.1.1. **Impact:** `console.log` converted objects to `[object Object]` and omitted useful `Error` message/stack data. **Confidence:** Confirmed local JavaScript bridge path.

The iOS console plugin script now serializes object arguments with `JSON.stringify` and preserves `Error.stack` or the error name/message fallback. Primitive values retain their string representation, and serialization failures fall back safely instead of preventing the console callback. Source-level regression assertions cover object and Error handling.

### #2863 — Android native WebView background color

**Status:** Fixed in Android 1.0.8 and root 2.1.1. **Impact:** Applications could not change the native Android WebView background independently of the page content. **Confidence:** Confirmed API gap.

`InAppWebViewController.setBackgroundColor` is now exposed through the platform interface and root controller, with Android-only capability metadata. The Android implementation sends the color through the per-WebView channel and calls `View.setBackgroundColor`; missing or malformed values return structured platform errors. Android channel regression coverage and the plugin Kotlin compilation pass.

### #2835 — WebAuthenticationSession additional headers

**Status:** Fixed in iOS 2.1.1 and macOS 1.1.1. **Impact:** Authentication requests could not attach provider-specific HTTP headers on supported Apple OS versions. **Confidence:** Confirmed API capability.

`WebAuthenticationSessionSettings.additionalHeaderFields` is now available on iOS 17.4+ and macOS 14.4+. The native sessions apply the map only on OS versions exposing `ASWebAuthenticationSession.additionalHeaderFields` and report the effective values through real-settings inspection. Older Apple versions retain the existing behavior without attempting the unavailable API.

### PR #2866 — Keep Universal Link login navigations inside WebView

**Local status:** Implemented and source-validated; associated-app Universal
Link runtime validation pending. **Affected scope:** iOS/macOS navigation policy
and the shared platform-interface enum. **Impact:** a login or OAuth POST could
be handed off by WebKit to an installed Universal Link app; canceling and
reissuing the request can lose the original POST body. **Confidence:** Confirmed
API capability and additive upstream proposal.

`NavigationActionPolicy.ALLOW_WITHOUT_TRYING_APP_LINK` maps to WebKit's raw
`allow + 2` policy on iOS/macOS and falls back to `ALLOW` on Android, Web,
Windows, and Linux. The raw mapping is defensive and returns ordinary `ALLOW`
if a WebKit runtime rejects the unknown value. The feature does not change
existing `ALLOW`, `CANCEL`, or `DOWNLOAD` behavior.

**Remaining validation:** use a physical iOS/macOS host with an installed
associated app and matching Universal Link domain; verify a form POST and an
OAuth redirect remain in the WebView, retain the POST body, and still invoke
`shouldOverrideUrlLoading` with the new policy.

### #2812 — Windows WebView2 page zoom

**Status:** Fixed in Windows 1.0.5 and root 2.1.1; resolved locally: `pageZoom` 1.5 and 2.0 apply at creation and later on Windows 11 / WebView2 158 on 2026-12-10 ([details](#2026-12-10-windows-runtime-diagnostics-2778-2789-2875-2884)). **Impact:** The shared `pageZoom` setting was unavailable on Windows even though WebView2 exposes a controller zoom factor. **Confidence:** Confirmed capability gap.

Windows now maps `InAppWebViewSettings.pageZoom` to `ICoreWebView2Controller.ZoomFactor` during creation and settings updates, and reads the effective factor from WebView2 in `getRealSettings`. Static Windows regression coverage checks both setter and getter paths.

### #2813 — macOS WebAuthenticationSession presentation anchor

**Status:** Fixed in macOS 1.1.1. **Impact:** Tahoe/Xcode authentication sessions could be presented from an invalid or stale window when the key window was not the first window returned by AppKit. **Confidence:** Confirmed lifecycle path.

The presentation anchor now prefers `NSApp.keyWindow`, then a visible main window, then any visible window, and finally an empty anchor. The fallback chain avoids force-unwrapping AppKit window state while preserving the existing macOS 10.15 availability boundary.

### #2830 — Xcode 26 `WebAuthenticationSession` availability compile failure

**Local status:** Resolved. Implemented in iOS 2.1.19 and macOS 1.1.6. On 2026-12-05 the iOS example builds with Xcode 27.2 and runs on a physical iOS 27.2.1 device; Xcode 26 is superseded by Xcode 27, so exact Xcode 26.4.1 validation is no longer required. **Affected package:** iOS/macOS native `WebAuthenticationSession`. **Impact:** Xcode 26 diagnoses the direct `ASWebAuthenticationPresentationContextProviding` conformance because the `presentationAnchor(for:)` witness has a narrower platform availability boundary than the enclosing session class. **Confidence:** Confirmed build compatibility path from upstream [PR #2809](https://github.com/pichillilorenzo/flutter_inappwebview/pull/2809).

The Forge implementation now keeps `WebAuthenticationSession` as a plain disposable session and supplies a retained, availability-gated presentation-provider object only on iOS 13+ or macOS 10.15+. The existing active-window and visible-window fallback behavior is preserved, and the provider is released during disposal. iOS/macOS source tests and Swift Package manifest checks pass. The macOS example build is currently blocked by the existing Xcode 27 project/Pods deployment target mismatch (`10.15` versus the toolchain's supported `12.0` minimum), which is separate from this Swift source fix.

**Required evidence:** build the iOS and macOS consuming examples with Xcode 26.4.1 and the supported CocoaPods/SPM configurations, then start/cancel/complete authentication sessions across the supported deployment targets and confirm the presentation anchor remains valid after scene/window changes.

### #2725 — Windows WebView2 title lookup

**Status:** Fixed in Windows 1.0.5; resolved locally: `getTitle()` returns the document title on Windows 11 / WebView2 158 on 2026-12-10 ([details](#2026-12-10-windows-runtime-diagnostics-2778-2789-2875-2884)). **Impact:** Calling `getTitle()` could return the current URL instead of the document title. **Confidence:** Confirmed native method path.

The native implementation uses `ICoreWebView2.get_DocumentTitle` and converts the result to the Dart response. Static Windows coverage now protects this method from regressing to URL lookup.

### #2741 — macOS `upgradeKnownHostsToHTTPS` unavailable selector

**Status:** Fixed in macOS 1.1.1. **Impact:** Accessing `WKWebViewConfiguration.upgradeKnownHostsToHTTPS` on macOS versions before 11.3 could crash with an unavailable-selector error. **Confidence:** Confirmed API availability mismatch.

The initial configuration path, runtime settings update path, and real-settings readback now guard the property with `if #available(macOS 11.3, *)`. Older macOS versions retain the default behavior without sending the unsupported selector.

### #2852 — Android ProGuard default file

**Status:** Fixed and protected in Android 1.0.8. **Impact:** Android release builds can fail when a legacy or unavailable `proguard-android.txt` filename is used. **Confidence:** Confirmed build configuration path.

The Android Gradle configuration uses the available `proguard-android-optimize.txt` default file for release and profile configurations. A package test asserts that the optimized filename remains present and the legacy filename does not regress into the build configuration.

### #2837 — Android WebView white screen after screen lock

**Status:** Fixed in Android 1.0.8; validate on Android 10 and affected OEM/device combinations. **Impact:** After a long screen-lock period, the WebView could remain visually blank until a touch or scroll triggered a redraw. **Confidence:** Strong report with a lifecycle rendering path.

When the WebView window becomes visible again, the Android implementation now schedules an animation invalidation and requests layout after forwarding the visibility callback. This keeps the redraw explicit without forcing a navigation or destroying the WebView state. A static regression assertion protects the visibility recovery path. The opt-in [`android_screen_lock_redraw_diagnostic_test.dart`](../flutter_inappwebview/example/integration_test/android_screen_lock_redraw_diagnostic_test.dart) reached a real ADB lock/unlock checkpoint on the API 35 `emulator-5554`; the DOM marker and URL survived and no AndroidRuntime, fatal, or renderer crash appeared in the captured log. On 2026-08-11, the Samsung A16 passes the same checkpoint in hybrid and virtual-display composition with clean test exits; the hybrid run has one system ActivityManager freeze warning but no app failure. On 2026-08-12, the connected Android 16/API 36 device also preserved the marker and URL after the ADB lock/unlock cycle with WebView 151. Android 10 and affected OEM/device validation remain required.

On 2026-12-05 a Samsung SM-S931B (Android 17 / API 37, WebView 158) passed `android_screen_lock_redraw_diagnostic_test.dart` in virtual display and hybrid composition: the host locked the device (`KEYCODE_SLEEP`) for about 3 seconds and woke it during the checkpoint, and the DOM marker and URL were unchanged afterwards, with no crash. This is a short lock; the long-lock white screen on Android 10 and affected OEM/provider combinations remains unvalidated.

#### #2721 — Android WebView display-size recovery

**Local status:** Resolved; passed on a Samsung SM-S931B with Android 17/API 37 on 2026-12-05. **Affected package:** Android hybrid-composition WebView geometry/lifecycle. **Impact:** after returning from Android accessibility or display-size settings, the WebView could retain stale geometry or redraw state; the report also includes a provider renderer crash during the visibility/dispose/recreate sequence. **Confidence:** Strong report; the geometry path is confirmed, while the renderer-crash cause remains provider-specific.

`InAppWebView` now shares an idempotent geometry-refresh helper between visibility recovery and `onSizeChanged`. A real size change calls `super.onSizeChanged`, invalidates the view, and requests layout; visibility recovery uses the same helper and ignores disposed instances. This keeps the native WebView bounds and redraw path synchronized when Android changes display metrics without forcing navigation or recreating the WebView. The Android source regression test and example APK/AAR build pass; this mitigation does not claim to eliminate a provider-owned Chromium renderer crash without device evidence.

The opt-in [`android_display_size_recovery_diagnostic_test.dart`](../flutter_inappwebview_forge/example/integration_test/android_display_size_recovery_diagnostic_test.dart) builds and starts on the API 35 AVD. Host-driven `adb shell wm size` change/reset operations temporarily make the AVD report `offline` and disconnect the Flutter VM service before the geometry assertion; no Forge/native crash is present in the captured log. On 2026-08-11 and again on 2026-08-12, the same reversible override on a physical Android 16/API 36 device restarted the example activity/VM service before the geometry assertion; the Activity remained up, no app crash or ANR was recorded, but no geometry result was produced. This is a display-override/harness limitation, not runtime proof of the fix.

The restart came from the example activity, not from Forge: its `configChanges` list lacked `smallestScreenSize` and `uiMode`, so a `wm size` override recreated the activity and Flutter destroyed the engine with it. The example manifest now uses Flutter's default `configChanges` list. The diagnostic prints `FORGE_2721_READY`, waits until it sees the overridden Flutter size, and then waits for the reset to restore both the Flutter and the web geometry. On 2026-12-05, a host script ran `wm size 900x2000` and, 6 s later, `wm size reset` on a Samsung SM-S931B (Android 17/API 37, Qualcomm, WebView 158.0.8127.92). The activity stayed alive. The Flutter size went from 360x780 to 300x666.7 and back to 360x780. The web page went from 980x2123 to 980x2178 and back to 980x2123 after 5 resize events. The test passed, and the crash log stayed empty.

**Remaining gaps (not blocking):** Android 16/API 36 accessibility/display-size changes with hybrid composition, API 35/36 and OEM WebView providers, native frame/bounds before and after the settings change, no renderer crash, no stale size, and no duplicate navigation/dispose callbacks.

### #2855 — macOS custom context-menu items do not render

**Status:** Fixed in macOS 1.1.1; validate on macOS 10.14+ with native right-click menus. **Impact:** Dart-provided `ContextMenu.menuItems` were never added to the native `WKWebView` menu and their actions could not reach Dart. **Confidence:** Confirmed missing native hook.

The macOS `WKWebView` now receives the initial and runtime `ContextMenu` configuration, uses AppKit’s `willOpenMenu`/`didCloseMenu` hooks to add custom `NSMenuItem` instances, and forwards `onCreateContextMenu`/`onHideContextMenu` lifecycle events. Targets are retained only while the menu is open, each action forwards its id/title through `onContextMenuActionItemClicked`, and numeric item identifiers are normalized without force-casting. The optional setting to hide default menu items is also honored.

### #2878 — Keyboard remains unavailable after exiting HTML5 fullscreen

**Status:** Source-hardened in Android 1.0.34 (root 2.1.35); the workaround-free Samsung A16 diagnostic passes, while Android 10/OEM and broader physical-device validation remain pending. **Impact:** The soft keyboard stops opening throughout the host app until the app is backgrounded/resumed or restarted. **Confidence:** Strong report.

The issue reproduces after `onShowCustomView`/`onHideCustomView` fullscreen cycles with hybrid composition. The native path removes the custom view, restores system UI/orientation, invokes `onExitFullscreen`, and clears fullscreen state in `InAppWebViewChromeClient.onHideCustomView()`. The repository also has custom IME proxy/focus handling in `InputAwareWebView.kt`. Together, this points to an IME/window association that is not restored when the fullscreen view is detached.

The reported workaround is invoking Flutter’s `TextInput.show` after exiting fullscreen, but that only masks the native lifecycle problem. The Forge implementation now retains the Flutter container view for hybrid composition and, after custom-view removal, requests focus and restarts the input connection on that actual Flutter view. The existing non-hybrid input proxy is reset as part of the same path.

An opt-in diagnostic is available at
[`flutter_inappwebview_forge/example/integration_test/android_fullscreen_keyboard_diagnostic_test.dart`](../flutter_inappwebview_forge/example/integration_test/android_fullscreen_keyboard_diagnostic_test.dart).
It uses a real HTML5 fullscreen request from a tapped page button, exits through
the page API, then focuses a separate Flutter `TextField`. The existing API 35
pass (`insetBeforeFocus=0.0`, `insetAfterFocus=24.0`) invokes
`SystemChannels.textInput.show`, so it is not independent proof of the native
restoration path. Two workaround-free attempts on `emulator-5554` with WebView
124 lost the Flutter VM service and then reported the AVD offline before the
keyboard assertion; no AndroidRuntime, ANR, or app crash was captured. On
2026-08-11, the workaround-free diagnostic passes on the Samsung A16
(`SM-A165F`, Android 16/API 36, WebView 150.0.7871.181), with
`insetBeforeFocus=0.0`, `insetAfterFocus=346.31`, and an active Flutter focus
node. Android 10/OEM and broader physical-device validation remain required.

**Remaining validation:** run a real-device regression covering fullscreen → exit → text input in a different Flutter widget, especially Samsung One UI and WebView 150+.

### #2819 — MediaTek fullscreen surface failure leaves a frozen WebView

**Status:** Hardened in Android 1.0.29 and Android 1.0.35; the Android package suite passes 49/49 tests as of 2026-08-10, while MediaTek/gralloc runtime validation remains pending. **Impact:** On affected MediaTek devices, a GPU/gralloc failure during fullscreen video can remove the native surface without firing the normal exit/error callbacks. The screen then remains black/white and fullscreen state is stale. **Confidence:** Strong report.

Issue [#2819](https://github.com/pichillilorenzo/flutter_inappwebview/issues/2819) includes native gralloc errors and reports that neither `onExitFullscreen`, `onRenderProcessGone`, nor `onReceivedError` is delivered. The upstream follow-up identifies the reproducible shape as the Vimeo content on `https://iframely.com/domains/vimeo` entering fullscreen, internet being disabled, and a banner or popup overlay being shown. This is a different failure mode from a normal `onHideCustomView` callback: cleanup must also be robust when the renderer or surface disappears first.

`FlutterWebView.dispose()` now checks the fullscreen state before destroying the WebView, asks the chrome client to remove the custom view, and emits the exit callback/state reset fallback if the activity or custom-view callback is already unavailable. The renderer-loss callback now uses the same idempotent fullscreen cleanup before forwarding `onRenderProcessGone`, covering the path where a renderer/surface failure arrives before `onHideCustomView()`. The normal fullscreen/exit path passes on the Samsung A16 (`SM-A165F`, Android 16/API 36, MediaTek MT6789, WebView 150.0.7871.181) through the #2878 diagnostic. On 2026-08-12, the opt-in [`android_renderer_fullscreen_diagnostic_test.dart`](../flutter_inappwebview/example/integration_test/android_renderer_fullscreen_diagnostic_test.dart) also enters the IFramely-generated direct Vimeo iframe in hybrid composition; after Wi-Fi is disabled during fullscreen, a black/loading surface is observed, but `onExitFullscreen` is delivered, `onRenderProcessGone` is not delivered, `fullscreenState=false`, and the test exits without an app crash or ANR. The upstream banner/popup plus forced MediaTek gralloc/renderer-loss path was not reproduced. A physical test using that exact page, network loss, overlay, and renderer teardown remains required before release.

### #2880 — iOS UIScene migration

**Status:** Fixed in iOS 2.0.0; the scene/window regression is covered by the iOS static regression suite in 2.0.1. **Impact:** Future iOS SDK/lifecycle changes can leave the plugin without a valid window or prevent launch. **Confidence:** Confirmed path for legacy API usage; device validation remains.

Issue [#2880](https://github.com/pichillilorenzo/flutter_inappwebview/issues/2880) calls out legacy `UIApplication.shared.delegate?.window` access. The Forge implementation now replaces those lookups with an active-scene key-window helper, registers the plugin with Flutter's scene lifecycle delegate, and raises the iOS minimum to 15.0. Flutter’s [UIScene migration guide](https://docs.flutter.dev/release/breaking-changes/uiscenedelegate) documents the same plugin migration contract.

**Remaining validation:** run the scene-aware example on iOS 15 and newer scene-based devices; exercise headless rendering, Web Authentication, and InAppBrowser presentation/dismissal while scenes move between active and inactive; validate the published CocoaPods source from a tagged release (the local podspec uses a path source).

### #2762 — Flutter engine gesture conflict on older Flutter versions

**Status:** Fixed in root 2.0.4 and iOS 2.0.1 by requiring Flutter `>=3.38.6`. **Impact:** iOS taps can be ignored or pass through the WebView on Flutter versions before the engine fix. **Confidence:** Strong report with an external dependency cause.

Issue [#2762](https://github.com/pichillilorenzo/flutter_inappwebview/issues/2762) identifies the fix as landing in Flutter 3.38.6. The root package, iOS implementation, and their example applications now declare that minimum explicitly, so incompatible Flutter versions fail dependency resolution instead of reaching the broken gesture path.

**Remaining validation:** test taps, scroll gestures, and gesture recognizers on Flutter 3.38.6 and the current stable release across iOS 15+ devices.

### #2868 — Samsung One UI custom selection toolbar renders `false`

**Status:** Hardened in Android 1.0.49; the 53-test Android package suite and `:app:compileDebugKotlin` pass, while Android 16/OEM provider validation remains. **Impact:** Visible Android text-selection UI corruption or a host crash when the custom context menu/action mode is used. **Confidence:** Strong report and confirmed native stack path.

The custom action-mode implementation in `InAppWebView.kt` clears the native menu and rebuilds it as Flutter/plugin UI. It previously converted every native item title with `menuItem.title.toString()` and rendered it as a `TextView`. An OEM item that is icon-only or has a non-user-facing title could therefore appear as the literal string `false`. Hybrid composition avoids the custom toolbar in the reported configuration, but has a performance cost.

**Implementation:** Android 1.0.49 preserves a native icon for icon-only entries, skips entries with neither a usable title nor icon, and treats the OEM placeholder `false` as non-user-facing metadata. Native action-mode creation and title/icon lookups catch both `Resources.NotFoundException` and JNI-wrapped `RuntimeException` failures, so malformed provider resources are logged and the action mode is skipped instead of escaping as an application crash. The Android source regression suite passes; an Android 16/OEM regression test matrix is still required.

**Relation to the reported `Resources$NotFoundException`:** the supplied crash also enters `InAppWebView.startActionMode` through Chromium’s selection popup. It is not proof that #2868 has the same root cause, but both symptoms make the custom action-mode path a high-value shared investigation target. The Samsung issue is a UI rendering defect; the supplied stack is a resource lookup failure.

### #2862 — Linux WPE WebKit build prerequisites are easy to miss

**Status:** Mitigated in Linux 1.0.2; Ubuntu 24.04/26.04 backend builds remain to be exercised. **Impact:** Ubuntu builds fail during CMake configuration when WPE WebKit development packages are absent or expose an unexpected `pkg-config` name. **Confidence:** Confirmed build requirement.

`flutter_inappwebview_forge_linux/linux/CMakeLists.txt` intentionally searches for WPE WebKit and stops with a fatal error when no supported package is found. Issue [#2862](https://github.com/pichillilorenzo/flutter_inappwebview/issues/2862) shows that this is not obvious on newer Ubuntu installations.

**Implementation:** Linux 1.0.2 adds a prerequisite matrix and `pkg-config` commands to the README. CMake now reports all supported WPE WebKit package names, the recommended and legacy backend package names, and the absolute path to `WPE_BACKEND.md` when configuration fails. This makes missing packages and mismatched `pkg-config` installations actionable on newer Ubuntu releases.

**Remaining validation:** run the generated example on Ubuntu 24.04/26.04 with both the WPEPlatform and legacy FDO configurations.

### #2861 — Linux Intel/X11 GPU fallback can render white or transparent

**Status:** Mitigated in Linux 1.0.5; Fedora/X11/Intel runtime validation remains pending. **Impact:** On Fedora/X11 with Intel i915, the default DMA-BUF/EGL path can show a black screen; disabling GL previously could result in a white/transparent but interactive view. **Confidence:** The reported rendering-path analysis is consistent with the native source.

The local implementation makes `FLUTTER_INAPPWEBVIEW_LINUX_DISABLE_GL=1` select software WPE buffers, sets `LIBGL_ALWAYS_SOFTWARE=1` before WPE starts, and skips EGL import so the pixel-buffer path receives CPU-readable frames. This may have a substantial performance cost.

**Remaining validation:** reproduce on supported Fedora/X11/Intel combinations, collect backend logs, and compare before/after frame output.

### #2688 — Android first navigation to a Flutter screen flickers

**Local status:** Host/platform-specific boundary; no Forge package fix. **Affected scope:** Android WebView/platform-view transition, Flutter route animation, and Android surface ordering. **Impact:** the upstream report says the first navigation from a WebView page to a native Flutter screen briefly displays WebView content and that subsequent transitions are noticeably slow. **Confidence:** Android 35 behavioral and visual evidence does not reproduce the reported failure, and source review found no Forge-owned route-animation or surface-ordering control point.

The opt-in diagnostic at
[`flutter_inappwebview_forge/example/integration_test/android_screen_transition_diagnostic_test.dart`](../flutter_inappwebview_forge/example/integration_test/android_screen_transition_diagnostic_test.dart)
passes on `emulator-5554` (API 35) with hybrid composition
(`webViewCreated=true`, `destinationPresent=true`, `webViewPresent=false`,
45 frame timings), virtual-display composition
(`loadStopObserved=true`, `destinationPresent=true`,
`webViewPresent=false`, 45 frame timings), and the example's direct native
`android.webkit.WebView` baseline (`destinationPresent=true`,
`webViewPresent=false`, 45 frame timings). The virtual-display run logs a
roughly 2.97-second startup `Davey`/GC stall before the WebView is hosted, but
this is a startup performance signal, not the reported transition flicker.

The latest hybrid run was also captured externally with ADB. The sampled
frames show a direct blue WebView-surface to orange Flutter-destination
transition with no blank, black, or returning WebView frame. The
`integration_test` screenshot API remains unsuitable for this run because it
blocked on the hybrid path; the external capture is the visual evidence used
for this local classification. This is not an upstream closure or a Forge
code fix. If the symptom recurs, capture the exact host app, Flutter version,
Android SDK/System WebView provider, composition mode, route animation, and a
minimal host comparison before reopening implementation work.

### #2680 — Android audio `ERR_FAILED` on mobile data

**Local status:** Host/provider boundary; no Forge-owned fix identified. **Affected scope:** Android WebView media/network delivery. **Impact:** the report describes an MP3 request that works on Wi-Fi but fails with `ERR_FAILED` on mobile data after an upgrade to target SDK 35; follow-up evidence identifies a Cloudflare `206 Partial Content` response whose body is empty in WebView inspection, while `webview_flutter` succeeds. The upstream record was stale-closed on 2026-08-07; the supplied export remains historical metadata and this local classification is not an upstream state change.

Source review found no Forge-owned audio transport or default interception change that can be safely patched: `shouldInterceptRequest` only returns a response when the application enables the callback and supplies one, otherwise Android WebView continues the request. The issue therefore remains visible for provider/carrier tracking, but is not counted as active Forge implementation work. Reopen the local implementation boundary only if the exact URL with request/range headers, Android System WebView version, API level, carrier, and `useShouldInterceptRequest` state reproduces in Forge while a native `WebView` and `webview_flutter` do not.

### #2872 — Windows `loadFile` and WebView2 file-origin semantics

**Status:** Fixed in Windows 1.0.4; resolved locally: relative CSS, JavaScript, images and nested URLs load on Windows 11 / WebView2 158 on 2026-12-10 ([details](#2026-12-10-windows-runtime-diagnostics-2778-2789-2875-2884)). **Impact:** `loadFile("assets/.../index.html")` can produce an unusable page because local subresources are blocked under the `file:` origin. **Confidence:** Strong report; the original file-navigation path is confirmed.

The Windows implementation resolves the Flutter asset to `data/flutter_assets/...` and passes the filesystem path to WebView2 `Navigate`. Issue [#2872](https://github.com/pichillilorenzo/flutter_inappwebview/issues/2872) reports that the resulting `file:` page has a unique security origin and cannot load the expected resources.

**Implementation:** Windows now validates that the requested Flutter asset is relative and stays inside `data/flutter_assets`, maps that directory to `https://flutter-inappwebview-forge.local` with WebView2's `DENY_CORS` access mode, percent-encodes the asset URL, and navigates through the virtual origin. Relative CSS, JavaScript, media, and fetch/XHR references therefore stay within a normal origin. Older WebView2 runtimes without `ICoreWebView2_3` retain the legacy file-navigation fallback and emit a diagnostic log.

**Remaining validation:** load an asset tree containing relative CSS, JavaScript, images, and nested URLs on Windows 10/11 with the supported WebView2 runtime.

### #2867 — iOS/Xcode-specific `EXC_BAD_ACCESS` in multi-window navigation

**Status:** Hardened in iOS 2.1.22; one physical iOS multi-window run passes, while the iOS 15–26/Xcode 16/26 matrix and symbolicated comparison remain pending. **Impact:** Potential native crash or lost JavaScript callback during `window.open`/multi-window flows. **Confidence:** The issue identifies a plausible evaluation/KVO path, but the report still lacks a usable symbolicated stack trace.

**2026-12-05, physical iPhone 17 with iOS 27.2.1 (USB):** [`ios_multi_window_navigation_diagnostic_test.dart`](../flutter_inappwebview_forge/example/integration_test/ios_multi_window_navigation_diagnostic_test.dart) passes 3/3 popup cycles with no crash. The test was updated for #2932: in a popup the page world evaluates, while a named world returns `null` from `evaluateJavascript` and an error from `callAsyncJavaScript`. #2867 is marked resolved.

Issue [#2867](https://github.com/pichillilorenzo/flutter_inappwebview/issues/2867) reports different behavior across Xcode 16/26 and iOS 18/26 while a popup WebView overrides JavaScript evaluation and handles `shouldOverrideUrlLoading`. The affected popup can receive KVO/navigation callbacks before Flutter attaches its platform view, and shared popup configurations can crash when WebKit evaluates against an uninitialized content world or stale frame.

**Implementation:** popup window-ID JavaScript initialization now stops until the platform view is attached, defers evaluation off KVO, deduplicates initialization per navigation, and ignores stale KVO objects after disposal. Popup `evaluateJavaScript`, `callAsyncJavaScript`, and generated content-world injections use the initialized page world across the supported iOS range, following the upstream workaround in [PR #2776](https://github.com/pichillilorenzo/flutter_inappwebview/pull/2776). Pending native and legacy async JavaScript callbacks are also drained with a structured `WebView navigation started` error before a new provisional navigation, so the Dart future cannot remain unresolved when WebKit cancels the old document. A fresh 2026-08-10 `flutter drive` run of `ios_multi_window_navigation_diagnostic_test.dart` passes three cycles on the iPhone 17 Pro iOS 26.2 Simulator, including popup attach/dispose, page/custom-world evaluation, `shouldOverrideUrlLoading`, and an async-navigation race; no `EXC_BAD_ACCESS`, `SIGSEGV`, `SIGABRT`, or fatal Simulator log is present. This is a targeted mitigation, not proof that every Xcode 26/iOS 18 crash is resolved.

**Remaining validation:** run `window.open` with popup navigation, `shouldOverrideUrlLoading`, both JavaScript APIs, generated content-world scripts, and popup disposal across iOS 15–26 with Xcode 16 and 26; collect a symbolicated crash if the failure persists.

### #2771 — iOS `evaluateJavaScript` receives a nil frame

**Status:** Fixed in iOS 2.1.2; run the iPad and multi-frame device matrix. **Impact:** WebKit can terminate the application when the content-world evaluation overload receives a nil `WKFrameInfo`. **Confidence:** Confirmed native call boundary and upstream fix.

**2026-12-05, physical iPhone 17 with iOS 27.2.1 (USB):** the iOS package `content_world_evaluate_test.dart` passes (page and custom world evaluation). #2771 is marked resolved.

Issue [#2771](https://github.com/pichillilorenzo/flutter_inappwebview/pull/2771) identifies the iPad crash path as an unsafe `evaluateJavaScript(_:in:in:)` call with no frame. The Forge implementation now keeps the existing page-world popup fallback, then returns a structured `NSError` before reaching the native content-world overload when a regular WebView still has no frame. This turns a process-level WebKit failure into a reportable JavaScript evaluation error.

**Remaining validation:** exercise `evaluateJavascript` from the main frame, an iframe, and an iPad `onCreateWindow` flow on iOS 15–18. Confirm that the Dart callback receives an error and the process remains alive when the frame is unavailable.

**Correction (unreleased, 2026-11-21):** the blanket nil-frame rejection also failed every `evaluateJavaScript(_:frame:contentWorld:)` call from a regular WebView, because WebKit uses a nil frame for the main frame and the Forge callers never pass a frame. Dart `evaluateJavascript(source:, contentWorld:)` (page or custom world), `enablePluginScriptAtRuntime` for all-world plugin scripts, and the console-hook runtime switch all completed with "Frame is nil" and did nothing. Popups still return earlier through the page-world fallback, so the #2771 popup path never reaches the content-world overload. A nil-frame page-world call now uses the frame-less `evaluateJavaScript(_:completionHandler:)` API as well, and only a nil-frame custom-world call on a created regular WebView goes to the content-world overload with the main frame. Device evidence on an iPhone (iOS 27.2.1): [`content_world_evaluate_test.dart`](../flutter_inappwebview_forge_ios/example/integration_test/content_world_evaluate_test.dart) returned `null` for page and custom worlds with the old guard and `2` / isolated custom-world state with the fix. The iPad `onCreateWindow` matrix above is still required.

### #2871 — iOS `callAsyncJavaScript` crashes before iOS 18

**Status:** Fixed in iOS 2.1.2; validate on iOS 15–17 and iOS 16.0.x. **Impact:** Page-world async JavaScript could enter WebKit's unstable content-world implementation, while popup and legacy result delivery could lose the callback. **Confidence:** Confirmed compatibility split from the upstream patch.

The iOS implementation now registers a native result message handler for the pre-iOS 14 compatibility shim, routes page-world calls through that shim on iOS 15–17, preserves native custom-world isolation on iOS 16.1+ and iOS 18+, and returns an explicit error for custom worlds on iOS 16.0.x. Popup WebViews continue to use the page world because their shared configuration does not reliably expose the bridge handler. Result messages carry the WebView window id so popup callbacks resolve on the correct transport.

**Remaining validation:** run page-world and custom-world calls with resolved and rejected promises, JSON-serialization failures, popup WebViews, and disposal during an outstanding call on iOS 15, 16.0, 16.1, 17, and 18.

Parked on 2026-12-06: Xcode 27.2 offers no iOS simulator runtime older than
18 (`xcodebuild -downloadPlatform iOS -buildVersion` 15.5 to 17.5 all report
"not available for download"). Validation needs a physical iOS 15-17 device
or a manually installed older runtime.

### #2474 — Android WebMessageListener on older WebView providers

**Status:** Fixed in Android 1.0.9; validate with Android 10 and older provider versions. **Impact:** `addWebMessageListener` returned success but did not create the JavaScript object when `WEB_MESSAGE_LISTENER` was unavailable, so JavaScript `postMessage` callbacks never reached Dart. **Confidence:** Confirmed missing fallback path.

When AndroidX WebKit does not expose the native listener feature, the Android implementation now installs a document-start JavaScript listener object and dispatches its messages through the existing bridge channel. Origin rules are checked in JavaScript and again in Kotlin, and ArrayBuffer payloads are converted to `ByteArray` before the normal `WebMessageCompatExt`/Dart serialization path. Native providers keep using the official `JavaScriptReplyProxy` implementation.

**Remaining validation:** test Android 10 or below with the system WebView and Chrome providers, explicit and wildcard origin rules, main-frame and iframe messages, string and ArrayBuffer payloads, and a disabled JavaScript bridge.

## Additional findings from the full CSV review

### #2849 and #2843 — Android cold-start initialization race

**Status:** Hardened in Android 1.0.38 (root 2.1.41); API 35 headless validation now passes, while physical-device and release/provider validation remain. **Impact:** A headless WebView can crash with `Must be started before we block!`; a release/AOT build can also fail to fire `onWebViewCreated` on roughly half of cold starts. **Confidence:** Strong report; the relevant synchronous initialization path is present in the repository.

Issue [#2849](https://github.com/pichillilorenzo/flutter_inappwebview/issues/2849) identifies `WebViewCompat.addDocumentStartJavaScript` being called before the Chromium engine is ready. In the review baseline, `InAppWebView.prepare()` synchronously registered the JavaScript bridge and called `prepareAndAddUserScripts()`, while `UserContentController` invoked `addDocumentStartJavaScript` directly. Issue [#2843](https://github.com/pichillilorenzo/flutter_inappwebview/issues/2843) additionally reports that this synchronous platform-view work can prevent the Dart platform-view-created callback from arriving in release builds when the JavaScript bridge is enabled.

This is directly relevant to the dependency update: the issue proposes the stable asynchronous startup API from `androidx.webkit:webkit:1.16.0`, but that would require a `minSdk` decision because this package still declares `minSdkVersion 19` and currently uses WebKit `1.14.0`.

**Implementation:** the Android plugin now requests AndroidX WebKit’s asynchronous provider startup at engine attach, waits for that callback before headless bridge/document-start registration, defers regular platform-view registration until Flutter attaches the view, retries transient script-registration failures, and waits for registration before the first load. If a provider leaves the startup callback pending, the coordinator now releases the first-load gate after a bounded five-second timeout and lets the existing bridge/document-start retry path continue. The coordinator also recreates its executor after engine detach and ignores stale startup generations during reattach. The WebKit dependency remains `1.14.0` so the package can keep its `minSdkVersion 19`; do not upgrade to 1.16.0 without deciding whether the minimum SDK can change. The opt-in profile/AOT diagnostic passes four clean installs on the API 35 AVD with WebView 124 (`created=true`, `loaded=true`, bridge and document-start values both `object`). On 2026-08-11, the opt-in [`android_headless_cold_start_diagnostic_test.dart`](../flutter_inappwebview_forge/example/integration_test/android_headless_cold_start_diagnostic_test.dart) also passes four headless create/load/dispose cycles with an `AT_DOCUMENT_START` bridge marker (`bridgeType=object`, `bridgeAtDocumentStart=object` for every cycle); the general headless suite passes 6/6. No app `AndroidRuntime`, ANR, or native fatal was captured. Explicit headless disposal emits the known Chromium renderer exit code `-1`, matching the teardown signature tracked separately under external #2491, but the test exits 0. **Remaining validation:** run release/R8 and provider cold starts on physical Android devices, including detach/reattach cycles.

On 2026-12-05 a Samsung SM-S931B (Android 17 / API 37, WebView 158) passed
both cold-start diagnostics in profile and release builds. Profile ran each
diagnostic three times through `flutter drive` (each run installs and
cold-starts the app). Release (AOT with R8) built each diagnostic as an APK
and cold-launched it five times from a force-stopped process. Every run
created and loaded the web view (`createdAfterMs` 233-247 ms in release),
every headless run completed four cycles, and the bridge was an `object` both
after load and at document start. The crash buffer stayed empty. Other
providers and older API levels remain pending.

### #2848 and #2700 — universal access from file URLs

**Status:** Fixed in release 2.0.2 (Android 1.0.3). **Impact:** Security risk if enabled for untrusted or mixed local content. **Confidence:** Confirmed setting path.

The repository previously applied `allowUniversalAccessFromFileURLs` directly to `WebSettings` during WebView setup and when settings changed. Issues [#2848](https://github.com/pichillilorenzo/flutter_inappwebview/issues/2848) and [#2700](https://github.com/pichillilorenzo/flutter_inappwebview/issues/2700) are the same security theme: universal file-URL access can weaken origin isolation and was flagged by security assessments.

The Android Forge implementation now preserves the Dart setting for federated API compatibility but ignores `true` at the native boundary, so the deprecated setter cannot be reached. The public setting documentation explains this Android behavior and recommends `WebViewAssetLoader`/controlled app origins for local resources. Applications that intentionally depended on universal file access must migrate to a controlled origin.

### #2840 and #2733 — Windows native lifetime crashes

**Status:** Mitigated in release 2.0.3 (Windows 1.0.2); resolved locally on 2026-12-10: with `MSVCP140.dll` 14.30 and WebView2 154, application create/quit passes 10/10, and the same build without `_DISABLE_CONSTEXPR_MUTEX_CONSTRUCTOR` reproduces the #2840 crash in `MSVCP140.dll` ([details](#2026-12-10-windows-runtime-diagnostics-2778-2789-2875-2884)). **Impact:** Process termination during WebView creation or application shutdown. **Confidence:** Strong reports; #2733 has a confirmed static lifetime path, while #2840 still needs an affected Windows machine for native confirmation.

Issue [#2840](https://github.com/pichillilorenzo/flutter_inappwebview/issues/2840) reports deterministic `MSVCP140.dll` access violations during `InAppWebView` creation on affected machines. Issue [#2733](https://github.com/pichillilorenzo/flutter_inappwebview/issues/2733) reports an exit-time access violation while static WinRT Composition objects are destroyed. The repository has a process-wide static compositor in `InAppWebViewManager`, so creation and shutdown deserve a shared native lifetime audit.

The Forge Windows implementation now keeps shared WinRT/Composition pointers out of static RAII destruction, tracks the last live manager, detaches shared resources before DLL teardown, and shuts down the dispatcher queue without releasing process-lifetime objects during unload. The Dart custom platform view also checks `mounted` after async initialization and `RenderBox.attached` after awaits before reporting size or position.

On 2026-12-08 the Windows plugin was also built with `_DISABLE_CONSTEXPR_MUTEX_CONSTRUCTOR` (upstream PR #2575). The MSVC 17.10 STL's `constexpr` mutex constructor crashes in an older `MSVCP140.dll` on the first lock, which matches the per-machine creation crash ([details](#2026-12-08-cross-platform-and-toolchain-pr-queue-review-2575)).

**Validation (2026-12-10):** the release application-quit build ran with `MSVCP140.dll`, `VCRUNTIME140.dll` and `VCRUNTIME140_1.dll` 14.30.30626 next to `example.exe` (loaded instead of the system 14.52 copies) and `WEBVIEW2_BROWSER_EXECUTABLE_FOLDER` set to the WebView2 154.0.4258.62 Fixed Version runtime. 10/10 runs loaded four WebViews and exited with 0; no Application Error event. A control build without `_DISABLE_CONSTEXPR_MUTEX_CONSTRUCTOR` crashed 3/3 with `0xC0000005` in `MSVCP140.dll` 14.30 (offset `0x131f8`) before any WebView loaded. Create/destroy/recreate cycles pass in the [2026-12-10 diagnostics](#2026-12-10-windows-runtime-diagnostics-2778-2789-2875-2884).

### #2580, #2718, and #2555 — Android blocking callback and lifecycle failures

**Status:** #2580 is source-fixed in Android 1.0.34 and passes the fresh 2026-08-10 API 35/WebView 124 rapid-navigation diagnostic without an app `AndroidRuntime`, fatal, ANR, or OOM log; physical Android 10/11 OEM/provider validation remains pending. #2718 is source-fixed in Android 1.0.43: asynchronous cookie mutations avoid the UI-thread flush and the explicit `flush` MethodChannel result now completes; Android 10/provider and Play Console validation gates remain. #2555 retains its separate Android 10 IME validation gate; fresh API 35 and 2026-08-11 Samsung A16 runs pass both composition modes and restore the Flutter keyboard after WebView disposal without an AndroidRuntime, fatal, or IME NPE. **Impact:** WebView deadlock/freeze, cookie-cleanup ANR, or Android 10 IME crash. **Confidence:** Strong report for #2580/#2718; #2555 is an older device-specific crash.

For [#2580](https://github.com/pichillilorenzo/flutter_inappwebview/issues/2580), the native `shouldInterceptRequest` path can synchronously wait for a Dart result through `Util.invokeMethodAndWaitResult`, which posts to the main looper and then blocks on a latch. This is a plausible deadlock when WebView resource callbacks and UI-thread work depend on each other. [#2718](https://github.com/pichillilorenzo/flutter_inappwebview/issues/2718) shows a Play Console native trace through `MyCookieManager.deleteAllCookies`, where `removeAllCookies` was followed immediately by `flush`. Android 1.0.42 removes the same blocking persistence call after asynchronous `setCookie`, `deleteCookie`, and `deleteCookies` mutations; Android 1.0.43 also completes the explicit `flush` result so the Dart future cannot remain pending after the native request. [#2555](https://github.com/pichillilorenzo/flutter_inappwebview/issues/2555) reports an `InputMethodManager` null crash on Android 10 and is related to the same general focus/lifecycle surface as #2878.

On 2026-12-05 a Samsung SM-S931B (Android 17 / API 37, WebView 158) passed `android_intercept_rapid_navigation_diagnostic_test.dart`, which now also issues 10 rapid `goBack` and 10 rapid `goForward` calls with interception active: the final page loaded, the web view settled on the initial page after back and the final page after forward, 37 requests were intercepted, and the crash buffer stayed empty. The rapid `loadData` burst leaves only two history entries (initial and final), so deeper back/forward stacks are not covered. Android 10/11 OEM runs remain pending.

The API 35 diagnostic then exposed a second Forge-owned failure in the rapid-navigation path: the Kotlin migration's `injectDeferredObject` implementation called the plugin's three-argument `evaluateJavascript` overload from inside itself instead of the platform two-argument `WebView.evaluateJavascript` method. Each evaluation re-entered the injection queue, and 24 rapid `loadData` navigations grew the main-thread heap until `OutOfMemoryError`. Android 1.0.34 now calls `super.evaluateJavascript`, with a source regression test covering the overload boundary. On `emulator-5554` (API 35, WebView 124), the fresh 2026-08-10 opt-in diagnostic completes all rapid navigations, reports `finalLoaded=true`, reaches the `final` DOM marker, records 31 interception callbacks, and exits without an app fatal crash, ANR, or OOM. The same diagnostic passes on 2026-08-11 on the Samsung A16 (`SM-A165F`, Android 16/API 36, WebView 150.0.7871.181); the filtered log contains only Chromium tile-memory warnings, not an app crash, ANR, or OOM.

The Forge implementation now caps concurrent synchronous resource-interception callbacks at two, dispatches `shouldInterceptRequest` and Service Worker interception to the front of the main looper queue, and uses a 250 ms callback timeout for this path. Queued dispatches are removed after timeout and late callback results are ignored; saturated or timed-out requests fall back to normal WebView loading. Android cookie mutations no longer call the blocking `flush()` immediately after asynchronous updates, and the explicit Flutter `flush` API now receives a successful completion result after the native request. The input-aware WebView requires both the container and target views to have an attached window/token before touching the IME connection, catches stale Android 10 IME runtime failures, and ignores detached delayed callbacks. The source regression suite covers the timeout, priority dispatch, backpressure, no-immediate-flush, explicit-flush completion, and detached-IME contracts.

The opt-in [`android_ime_lifecycle_diagnostic_test.dart`](../flutter_inappwebview/example/integration_test/android_ime_lifecycle_diagnostic_test.dart) passes on the API 35 AVD for both virtual-display and hybrid composition, including a fresh 2026-08-10 run: the HTML input becomes active, the WebView is cleared/disposed, and a separate Flutter input reopens the keyboard with a `24.0` bottom inset. No `AndroidRuntime`, fatal, or `InputMethodManager` NPE appears. This supports the lifecycle guard on a modern provider; Android 10 and OEM validation remains a release gate.

On 2026-08-13, the final Android lifecycle code passed on the connected
physical API 36 target without uninstalling the app: 100 disposal/recreate
cycles returned `WebView disposed`, and 50 KeepAlive plus 50 headless-to-normal
ownership transfers passed. The filtered post-test log contained no app
`AndroidRuntime`, fatal, signal, or ANR entry. This closes the current physical
device evidence for the lifecycle diagnostics; Android 10, broader OEM/provider,
renderer-loss, and IME-specific coverage remain separate release gates.

The existing remote-URL Cookie Manager integration test built and installed on
the API 35 `emulator-5554`, but timed out after 60 seconds before reaching its
cookie assertions. A fresh isolated `flutter drive` attempt on 2026-08-10
installed the test but Flutter 3.44.8 failed during VM-service setup with
`registerService: (-32000) Service connection disposed`. Neither attempt
captured an app fatal AndroidRuntime or ANR, but neither completed the cookie
flow, so this is not accepted as runtime proof. The new local diagnostic does
not depend on that remote page: on 2026-08-11 it completes 10/10 mutation and
explicit-flush cycles on the Samsung A16 (`SM-A165F`, Android 16/API 36,
MediaTek MT6789, WebView 150.0.7871.181), with durations from 21 to 279 ms and
an empty final cookie list. The filtered log contains only Chromium tile-memory
warnings. Android 10/provider and Play Console validation remain required.

The Android example build was also checked with the configured Flutter
toolchain. JDK 24 plus Gradle 8.13 fails before plugin Kotlin compilation while
creating `:app:outgoingVariants` (`OutgoingVariantsReportTask`, `Type T not
present`), while JDK 21 completes `assembleDebug` and the plugin's Kotlin
compilation. The JDK 21 release path reaches and completes the plugin's
`syncReleaseLibJars`, then fails at the generated example registrant because
the dev-only `integration_test` class is not on the release Java classpath.
Repeat release validation on the documented JDK 17 baseline with a clean
example/test harness before treating the final artifact gate as complete.

**Remaining validation:** run rapid back/forward navigation with `shouldInterceptRequest` on Android 10/11 physical OEM devices (including the reported Xiaomi/WebView provider family), repeat against current and updated System WebView providers, run Play Console cookie-clear scenarios, and run Android 10 text-input tests on physical devices.

### #2791 — `shouldOverrideUrlLoading` breaks browsing context

**Status:** Fixed in release 2.0.3 (Android 1.0.4); validate popup/payment and cancellation behavior on Android WebView versions in the release matrix. **Impact:** Payment and popup flows can lose `window.opener`, `Referer`, and `Sec-Fetch-Site` even when Dart returns `NavigationActionPolicy.ALLOW`. **Confidence:** Confirmed path.

Issue [#2791](https://github.com/pichillilorenzo/flutter_inappwebview/issues/2791) identifies the Android interception pattern: the original navigation is cancelled, then `allowShouldOverrideUrlLoading()` starts a new `loadUrl()`. The repository contained that same path in both `InAppWebViewClient.kt` and `InAppWebViewClientCompat.kt`. A new navigation cannot preserve all browser context from the cancelled one.

The Forge Android client now lets HTTP/HTTPS main-frame navigations continue through WebView when the Dart policy returns `ALLOW`, so the original browsing context remains intact. If Dart returns `CANCEL`, the current native navigation is stopped when its navigation token is still current. Non-HTTP(S) schemes retain the asynchronous reload path needed by the existing API contract.

**Remaining validation:** add a device integration test covering `window.opener`, `Referer`, `Sec-Fetch-Site`, POST navigation, and cancellation.

### #2882 — iOS 27 `canOpenURL` deprecation

**Local status:** Implemented in iOS 2.1.33 and root 2.1.74; resolved on a physical iOS 27 device. **Affected scope:** iOS `InAppBrowser.openWithSystemBrowser` native path. **Impact:** compiling against the iOS 27 SDK warns on `UIApplication.canOpenURL`, and that pre-check can also false-negative custom schemes that are not listed in `LSApplicationQueriesSchemes`. **Confidence:** Confirmed plugin call site; the Dart API, MethodChannel payload, and macOS `NSWorkspace.open` path are unchanged.

Issue [#2882](https://github.com/pichillilorenzo/flutter_inappwebview/issues/2882) is not in the supplied 125-issue CSV snapshot. The only `canOpenURL` call site was `InAppBrowserManager.openWithSystemBrowser`, which force-unwrapped the URL, rejected the channel when `canOpenURL` returned false, then fire-and-forget `open`/`openURL` and always completed `true`. The iOS 15 deployment target already made the iOS 10 `openURL` branch dead.

The Forge implementation now parses the URL with optional binding, calls `UIApplication.shared.open(_:options:completionHandler:)`, and invokes the existing `FlutterResult` exactly once from that completion: `true` on success, otherwise `FlutterError(code: "InAppBrowserManager", message: url + " cannot be opened!")`. The Dart `Future<void>` still completes on success and still throws `PlatformException` on failure; it now waits for UIKit's open result instead of the deprecated pre-check.

iOS package source-contract tests, `swift package dump-package`, and `flutter build ios --debug --no-codesign` for the iOS example against Xcode 27 / iOS 27.0 SDK pass.

**Remaining validation:** run `InAppBrowser.openWithSystemBrowser(url: https://flutter.dev)` on an iOS 27 Simulator or device, and confirm a malformed or unopenable URL still returns `cannot be opened!`.

**2026-12-05, physical iPhone 17 with iOS 27.2.1 (USB):** [`ios_runtime_records_diagnostic_test.dart`](../flutter_inappwebview_forge/example/integration_test/ios_runtime_records_diagnostic_test.dart) passes: `https://flutter.dev` opens in Safari and the call completes, and an unregistered custom scheme throws `PlatformException` with `cannot be opened!`.

### #2728 — Android 15 deprecated system-bar APIs

**Status:** Mitigated in Android 1.0.5. **Impact:** Play Console can report deprecated edge-to-edge/status-bar APIs in Android 15 builds. **Confidence:** Confirmed plugin call site; the complete warning may also include Flutter or host-app code.

Issue [#2728](https://github.com/pichillilorenzo/flutter_inappwebview/issues/2728) reports `Window.setStatusBarColor` and related system-bar APIs in a target-SDK 35 release. Android 15 enforces edge-to-edge, makes status-bar color ineffective, and deprecates the legacy color APIs; the [Android 15 behavior-change documentation](https://developer.android.com/about/versions/15/behavior-changes-15) recommends applying system-bar insets instead.

The Forge `InAppBrowserActivity` no longer emits a direct `statusBarColor` assignment. The existing `WindowCompat` edge-to-edge setup and toolbar `WindowInsetsCompat` listener remain responsible for safe top-bar layout without putting the deprecated API in the plugin bytecode.

**Remaining validation:** inspect a target-SDK 35/36 AAB in Play Console and separate plugin warnings from Flutter framework and host-application warnings.

### #2757 — pub.dev Pana analysis fails on disabled lint overrides

**Local status:** Implemented in the federated analysis configuration and in root 2.1.73 / platform-interface 1.1.19; republish/Pana 50/50 pending. **Affected scope:** package analysis and pub.dev platform-support scoring. **Impact:** Pana 0.23.3 crashes before analysis when a package's `linter.rules` map uses the string `ignore` value, preventing analysis results and platform badges from being generated. **Confidence:** Confirmed tool failure and configuration fix.

The related upstream [PR #2758](https://github.com/pichillilorenzo/flutter_inappwebview/pull/2758) changes disabled linter overrides from `ignore` to boolean `false`. Forge applies the same compatibility fix across the federated package analysis options. In an isolated package, Pana 0.23.3 reproduces the `type 'String' is not a subtype of type 'bool'` failure with the old form and passes static analysis with the boolean form. The current Pana 0.23.17 tool also no longer contains that type assumption.

The published 2.1.72 Pana report scores static analysis 40/50 for three `lints_core` INFO findings: `prewarmConnections` used a `URLs` parameter name, and two `setServiceWorkerClient` methods omitted return types. Root 2.1.73 and platform-interface 1.1.19 rename the positional parameter to `urls` and declare `Future<void>` on those methods. The iOS MethodChannel payload key remains `URLs`.

**Remaining validation:** republish 2.1.73 and retain a Pana report with static analysis 50/50. This record remains in the runtime validation register until that release gate passes.

### #2641 and #2685 — Android Java/WebView deprecation warning backlog

**Local status:** Implemented in Android 1.0.40; release/provider/publish validation pending. **Affected scope:** Android Kotlin/WebView compatibility and package release tooling. **Impact:** Android/Flutter upgrades exposed deprecated API warnings and obscured package-owned compatibility problems in analysis or publish output. **Confidence:** Confirmed warning paths; the compatibility boundaries are now explicit and validated at source/build level.

GitHub CLI review of upstream PR [#2817](https://github.com/pichillilorenzo/flutter_inappwebview/pull/2817) maps the current implementation to the maintained Kotlin package: the shared callback handler uses `Looper.getMainLooper()`, session-cookie clearing uses `removeSessionCookies(null)` on API 21+ and the legacy synchronous method only below API 21, and legacy cookie, WebView, print, fullscreen, and API-level compatibility paths are isolated with file-level deprecation boundaries. The public method-channel contract and API 19 fallback were unchanged in Android 1.0.40; `forceDark`, `saveFormData`, `AbsoluteLayout`, legacy print, and deprecated WebView callbacks were retained where no behavior-preserving replacement existed for the then-supported API range. Current state: Android 1.0.56 raised `minSdkVersion` to 24, so the API 19-23 fallback branches are unreachable on the current release line. Phase 3 step 1 (Android 1.0.58) removed them: every `SDK_INT` guard and `@RequiresApi` / `@TargetApi` annotation for API 24 and below, the `CookieSyncManager` / pre-Lollipop cookie branches, and the pre-API 21 `openFileChooser` / `PICKER_LEGACY` file chooser path. The always-taken branch was kept, so API 24+ behavior and the channel contract are unchanged; `test/min_sdk_dead_code_test.dart` guards against reintroduction, and the 71-test Android suite and example debug APK build pass. Re-evaluating the remaining SDK-deprecated paths (`forceDark`, `saveFormData`, `WebView.clearCache`, AbsoluteLayout, legacy print/fullscreen) is Phase 3 step 2 of the [deprecated API migration plan](deprecated-api-migration-plan.md). Application-facing Dart shims are listed in [Deprecated APIs](../documentation/deprecated-api.md).

The Android package suite passes 47/47 tests. `compileDebugKotlin` and the example debug APK build pass without package-owned Java/Android deprecation diagnostics. A direct release compile is still blocked by the generated dev-only `integration_test` registrant, and the normal Flutter release command is blocked in this environment by Flutter's stale configured Android Studio JDK path; these are release/toolchain gates rather than new plugin source failures.

**Required evidence:** regenerate a clean release registrant with a valid configured JDK, run JDK 17/21 Android release and AAB builds, inspect generated artifacts, complete provider/device coverage, and retain the publish dry-run output. Until those gates pass, #2641/#2685 remain in the runtime-validation register rather than being treated as fully resolved.

### #2703 — Android 16 KB page-size support

**Status:** Mitigated in Android 1.0.7 and root 2.0.6; validate each host application's produced AAB before submission. **Impact:** A Play submission can be rejected or restricted if its native libraries are not compatible with 16 KB pages. **Confidence:** The package-owned Android code has no JNI/NDK library; the final application's transitive native libraries still require artifact validation.

Issue [#2703](https://github.com/pichillilorenzo/flutter_inappwebview/issues/2703) tracks Android's 16 KB page-size policy. The Forge Android module does not currently ship its own NDK-built library, so support must be verified across the Flutter engine, transitive AARs, and the final application bundle rather than assumed from Kotlin compilation.

**Implementation:** `tool/check_android_16k_alignment.sh` checks every `.so` in a release APK/AAB for 16 KB ELF `PT_LOAD` alignment. It also runs `zipalign -P 16` for APKs and requires an AAB `PAGE_ALIGNMENT_16K` bundle configuration through `bundletool`. The Android README records the host-app responsibility for AGP, NDK, Flutter-engine, and device validation.

**Remaining validation:** run the checker against the release AAB produced by every consuming application and test the artifact on a 16 KB Android 15/16 emulator or device.

### #2859 — iOS keyboard dismissal leaves a stale scroll inset

**Status:** Fixed in iOS 2.0.1; validate on iOS 17.2+ devices. **Impact:** After dismissing the keyboard, scrolling can stop before the bottom because the WebView retains a negative keyboard compensation inset. **Confidence:** Confirmed local path and static regression coverage.

Issue [#2859](https://github.com/pichillilorenzo/flutter_inappwebview/issues/2859) identifies a regression of the keyboard/content-inset workaround originally added for #1947. The old restoration point ran from `keyboardWillHide`, while UIKit could still report the keyboard-inclusive `adjustedContentInset`; copying that value back produced a stale negative bottom inset.

The Forge implementation now only clears the keyboard-adjusted state in `keyboardWillHide` and restores the WebView inset after `keyboardDidHide`, with one main-queue turn for UIKit's final layout pass. The iOS regression test asserts that restoration is not performed from the early notification.

**Remaining validation:** exercise keyboard show/hide, focus changes between HTML inputs, interactive dismissal, and scroll-to-bottom on iOS 17.2 through the latest supported iOS release.

### #2787 — iOS keyboard dismissal leaves a reduced `visualViewport`

**Local status:** Source-fixed in iOS 2.1.20; Simulator and one physical iOS device run pass, while custom page-zoom and broader physical-device validation remain pending. **Affected scope:** iOS WebKit visual viewport and Flutter platform-view geometry. **Impact:** after an HTML keyboard was dismissed, `visualViewport.height` could remain smaller than the Flutter WebView and fixed-position page elements could appear offset from the bottom. **Confidence:** Confirmed Forge-owned path with source regression coverage, repeatable Simulator evidence, and one physical-device run.

**2026-12-05, physical iPhone 17 with iOS 27.2.1 (USB):** [`ios_keyboard_viewport_diagnostic_test.dart`](../flutter_inappwebview_forge/example/integration_test/ios_keyboard_viewport_diagnostic_test.dart) passes with a manual tap on the input: the visual viewport drops from 778 to 443 with the keyboard and returns to 778 at scale 1.0 after dismissal. The test now propagates device pointer events and waits up to 20 seconds for a real tap, because the test binding drops device taps and WebKit only shows the keyboard for a real touch. #2787 is marked resolved.

This report is distinct from #2859. #2859 covers stale native `UIScrollView.contentInset` restoration; #2787 exposed a second state mismatch where UIKit restored the frame and inset but WebKit retained a keyboard-induced zoom scale and DOM viewport. The fix retains the pre-keyboard `zoomScale` and `contentOffset`, restores them after `keyboardDidHide`, and refreshes the final platform-view frame/layout so WebKit recalculates its visual viewport. Upstream PR #2860 remains associated with the separate #2859 inset regression.

The opt-in diagnostic deliberately uses `resizeToAvoidBottomInset: false` and blurs the HTML input before hiding Flutter's text input channel. A fresh default-DDS iPhone 17 Pro iOS 26.2 Simulator run on 2026-08-10 measured `visualViewport.height` as `778.0 -> 435.4375 -> 778.0`, restored `visualViewport.scale` from `0.93925` to `1.0`, and returned the page offset to zero. The native frame was `402x778` before and after dismissal, with a transient `402x812` Flutter layout while the keyboard was visible. Earlier simulator reruns were inconclusive because of WebKit metrics and software-keyboard harness conditions; no product crash was captured.

**Remaining validation:** exercise HTML input focus changes, interactive dismissal, custom page zoom, and scroll-to-bottom on physical iOS 17 through the latest supported iOS release, and compare with a minimal native `WKWebView` host.

An opt-in integration diagnostic is available at
[`flutter_inappwebview_forge/example/integration_test/ios_keyboard_viewport_diagnostic_test.dart`](../flutter_inappwebview_forge/example/integration_test/ios_keyboard_viewport_diagnostic_test.dart).
Run it from `flutter_inappwebview_forge/example` with
`fvm flutter drive --no-pub --driver=test_driver/integration_test.dart --target=integration_test/ios_keyboard_viewport_diagnostic_test.dart -d <ios-device> --dart-define=RUN_IOS_KEYBOARD_VIEWPORT_DIAGNOSTIC=true`.
A fresh default-DDS iPhone 17 Pro iOS 26.2 run on 2026-08-10 passed the full
show/dismiss assertion with `778.0 -> 435.4375 -> 778.0` viewport heights and
zero offset after dismissal. Earlier clean DDS reruns on the current host did
not reproduce the transition: iOS 26.2 reported zero WebKit viewport metrics,
while the iOS 27 Simulator reached the initial `778px` viewport but did not
expose a software-keyboard transition (`keyboardDelta=0`). CoreSimulatorService
also reported intermittent connection failures during that validation. No
product crash was captured. On 2026-08-13, the final iOS code also passed the
show/dismiss assertion on the connected physical device: `visualViewport.height`
changed from `839.0` to `487.8125` while the keyboard was visible, then
returned to `839.0` with zero viewport offset after dismissal. The app remained
installed throughout the run. Physical iOS 17 runtime evidence, custom
page-zoom coverage, and the native frame/inset comparison remain required.

### #2753 — iOS iframe subresource failures do not reach `onReceivedError`

**Local status:** Host/WebKit capability boundary; no Forge-owned fix identified. **Affected scope:** iOS `WKNavigationDelegate` error reporting for iframe and other subresource requests. **Impact:** the report expects `onReceivedError` for an offline iframe request, matching Android behavior, but iOS only exposes navigation-level failure callbacks through the public WebKit delegate. **Confidence:** Strong platform-boundary evidence; the upstream report has no Forge stack or API that can supply the missing callback.

The iOS implementation forwards `webView(_:didFailProvisionalNavigation:withError:)` and `webView(_:didFail:withError:)` to the existing channel event. Apple's [`WKNavigationDelegate` documentation](https://developer.apple.com/documentation/webkit/wknavigationdelegate) defines these as navigation tracking/error callbacks and describes the delegate in terms of the main frame, not arbitrary HTTPS iframe subresources. A JavaScript error listener would be incomplete for cross-origin frames, media, opaque fetches, and failures below JavaScript, so adding one would not preserve the public `onReceivedError` contract. The issue remains visible for Apple/WebKit capability tracking and would require a documented API decision or new WebKit callback before implementation.

### #2796 — Android Pigeon build errors belong to an external dependency

**Local status:** Dependency attribution boundary; no Forge-owned fix identified. **Affected scope:** `webview_flutter_android` Pigeon-generated Java sources. **Impact:** the report's compiler errors reference missing `webview_flutter_android` 4.10.13 base classes, but the Forge package graph and source tree contain no `webview_flutter_android` dependency or its generated Pigeon classes. The only `webview_flutter` reference in this repository is an optional example test script.

Reproduce this locally only with a package graph that actually includes `webview_flutter_android`; the issue is not a Forge Android build path and is excluded from the active implementation count.

### #2720 — iOS localhost server is stale after background/resume

**Local status:** Implemented and source-validated; iOS/Android runtime validation pending. **Affected package:** shared platform-interface localhost server used by iOS and Android. **Impact:** after the OS terminates the local HTTP listener while the app is backgrounded, `isRunning()` could continue to return `true` and prevent an application from deciding whether the server must be started again. **Confidence:** Confirmed stale-reference path; the complete release-mode WebView resume failure remains unverified.

The default server now listens for the `HttpServer` request stream's `onDone` and `onError` events and clears its reference only when the callback belongs to the current server instance. This keeps intentional close, external listener termination, and replacement-server races idempotent. The platform-interface regression suite also covers normal close, controlled restart, and independent server lifecycles. The fix does not silently restart a server or reload a WebView, because the public API does not own the application's server instances or initial URL lifecycle.

**Required evidence:** run iOS and Android release builds through background/lock/resume with a local HTML asset, verify `isRunning()` becomes `false` after listener termination, explicitly restart the server, and reload the WebView. Confirm shared/non-shared ports and multiple server instances do not cross-clear each other's state.

### #2568 — iOS `shouldOverrideUrlLoading` header replacement deadlock

**Local status:** Hardened in iOS 2.1.17; physical iOS navigation/header validation pending. **Affected package:** iOS WebKit navigation delegate and method channel. **Impact:** when `shouldOverrideUrlLoading` cancels a navigation after calling `controller.loadUrl` with replacement headers, the WebView could turn white and remain in a navigation deadlock. **Confidence:** Confirmed callback-ordering path from the upstream reproducer.

While `WKNavigationDelegate.decidePolicyFor` waits for the Dart policy result, a nested `loadUrl` call is now queued instead of starting a second WebKit navigation immediately. Pending decisions are counted so concurrent policy callbacks cannot release the queue early; malformed URL requests are ignored safely. The queue is flushed only after the final decision handler receives `.allow` or `.cancel`, and queued requests are discarded during disposal. This preserves the existing public callback/policy contract while allowing the reported cancel-and-reload-with-headers flow to release the WebKit decision handler first. The iOS source regression and package tests pass.

**Required evidence:** physical iOS 18+ navigation with `useShouldOverrideUrlLoading`, HTTPS redirects and repeated taps, cancel-then-load with custom headers, normal allow behavior, back/forward, popup/window IDs, and disposal during a pending navigation callback.

### #2710, #2831, and #2763 — iOS fullscreen, prompt, and multi-window behavior

**Status:** #2710 was hardened in iOS 2.1.17 and is resolved: the 2026-12-05 physical iOS 27 run passed (see below); #2831 is classified as an iOS 26 WebKit boundary because the public decision delegate starts at iOS 27, and #2763 is source-fixed with the rejected-popup path validated on iOS 26.0, 26.2, and 27.0 Simulators. **Impact:** User-visible iOS regressions: fullscreen video can turn black/unresponsive, location prompts may not close, and rejected `onCreateWindow` targets could navigate the caller. **Confidence:** The targeted #2710 mitigation now passes a three-cycle seek/fullscreen Simulator diagnostic; the physical iOS/GPU symptom remains an Apple/WebKit runtime gate, while #2763 still requires the physical popup matrix.

**2026-12-05, physical iPhone 17 with iOS 27.2.1 (USB):** [`ios_popup_default_handling_diagnostic_test.dart`](../flutter_inappwebview_forge/example/integration_test/ios_popup_default_handling_diagnostic_test.dart) passes: the rejected popup does not navigate the caller. #2763 is marked resolved.

[Issue #2710](https://github.com/pichillilorenzo/flutter_inappwebview/issues/2710) has a concrete iOS 26 report: after an inline HTML5 video is scrubbed and enters native fullscreen, playback can become black or unresponsive. The report also reproduces with `webview_flutter` and remains after testing the available inline/PiP/fullscreen settings, which points to the WebKit/GPU layer rather than a package-only path.

**Forge mitigation:** on iOS 26 and later, `InAppWebViewSettings.useNativeFullscreenContainer` is enabled by default. After the injected iOS video monitor observes a seek/time change followed by fullscreen, Forge closes the WebKit media presentation and moves the same `WKWebView` into a full-screen UIKit container. The video element is temporarily styled to fill that container, and the original Flutter view hierarchy, constraints, frame, and media attributes are restored on exit. Set `useNativeFullscreenContainer` to `false` to opt out and retain the standard WebKit fullscreen path. The fallback remains available when a presenter or native handoff cannot be established.

This is a targeted mitigation rather than a claim that WebKit is fixed: it requires iOS 26+, JavaScript-enabled pages, and device validation across inline videos, iframe videos, orientation changes, and media controls. For affected paths on older iOS versions, forcing inline playback or using a native player/Safari remains an application-level workaround.

On 2026-08-11, the opt-in [`ios_fullscreen_video_seek_diagnostic_test.dart`](../flutter_inappwebview_forge/example/integration_test/ios_fullscreen_video_seek_diagnostic_test.dart) passed three cycles on the iPhone 17 Pro iOS 26.2 Simulator: a bundled H.264/AAC video played, seeked, entered the native fullscreen container, dismissed through the runtime opt-out, and re-entered. Each cycle produced the expected fullscreen state, the test exited with code 0, and the iOS package tests passed 2/2. The 2026-08-12 physical iOS run did not receive `onEnterFullscreen` after seek (`request=null`) and failed before the first cycle completed. Simulator evidence does not prove the physical iOS 26/GPU path; physical-device, HLS/iframe, orientation, and media-control validation remain required, so #2710 stays runtime-pending and the counts are unchanged.

On 2026-12-05 the same diagnostic passed 3/3 cycles on a physical iPhone 17 with iOS 27.2.1 (USB, exit code 0): each cycle received `onEnterFullscreen`, `isInFullscreen()` returned true, and the runtime opt-out produced `onExitFullscreen`. The logged `request=null` is expected: `evaluateJavascript` returns `null` for the async function's Promise, so it was not the cause of the 2026-08-12 failure. #2710 is marked resolved. Not covered: a physical iOS 26 device, HLS/iframe video, orientation changes, and media controls.

[#2831](https://github.com/pichillilorenzo/flutter_inappwebview/issues/2831) has an iOS 27 public decision bridge, but iOS 26 does not expose that callback and the iPhone 17 Pro iOS 26.2 run confirms the Dart callback is not invoked. A fresh 2026-08-10 iOS 27 deny-path diagnostic passes with `callbackOrigin=https://example.com` and `error:1`; the iOS 26 prompt remains an Apple/WebKit boundary. [#2763](https://github.com/pichillilorenzo/flutter_inappwebview/issues/2763) now has a source fix and passing iOS 26.0, 26.2, and 27.0 Simulator rejected-popup diagnostics; the physical popup device matrix remains required. Maintain an iOS matrix for Flutter, Xcode, iOS, keyboard, fullscreen, geolocation, and multi-window flows; do not present these as one common root cause.

### #2737 — Web platform reports stale navigation URLs

**Status:** Mitigated in Web 1.0.1; browser integration validation remains. **Impact:** Applications cannot reliably track the current page on the web platform. **Confidence:** Strong report; the source path and browser limitation are now explicit.

Issue [#2737](https://github.com/pichillilorenzo/flutter_inappwebview/issues/2737) reports that iframe-based `onLoadStart`, `onLoadStop`, `onProgressChanged`, and `getUrl()` continue to expose the initial URL after navigation. The Web implementation now reads `contentWindow.location.href` for same-origin documents and forwards that value through load/history events and `getUrl()`.

For a cross-origin document, the browser's same-origin policy can make `contentWindow.location.href` unreadable to the parent page. The implementation returns `null` in that case instead of repeating the iframe's initial `src`; an exact cross-origin URL still requires cooperation from the embedded page. Add a browser integration test covering same-origin redirects/history and cross-origin privacy behavior.

### #2789 and #2780 — Windows overlay and Linux WPE compatibility

**Status:** Fixed in Windows 1.0.3 and Linux 1.0.1. #2789 resolved locally on Windows 11 / WebView2 158 on 2026-12-10: the host window is hidden while minimized and a click where the WebView was reaches another process ([details](#2026-12-10-windows-runtime-diagnostics-2778-2789-2875-2884)). Linux (#2780) validation remains. **Impact:** A minimized Windows WebView can continue intercepting desktop clicks; Linux builds can fail against WebKit versions below 2.50. **Confidence:** Strong report for #2789; confirmed compile-risk path for #2780.

Issue [#2789](https://github.com/pichillilorenzo/flutter_inappwebview/issues/2789) is a reproducible platform-view hit-test/overlay regression after minimizing a Windows app. Issue [#2780](https://github.com/pichillilorenzo/flutter_inappwebview/issues/2780) matches an unguarded `webkit_web_view_get_theme_color` call in the Linux C++ source, which can cause an undefined-reference failure on older WPE WebKit versions.

**Implementation:** Windows 1.0.3 emits explicit minimize/restore events from `WM_SIZE`, hides the WebView2 controller and parent child window while minimized, and restores visibility plus the current Flutter position afterward. Linux 1.0.1 compiles `webkit_web_view_get_theme_color` only when `WEBKIT_CHECK_VERSION(2, 50, 0)` is true and returns no theme color on older WPE WebKit versions. Windows hit-testing and Linux builds still require native CI/device validation.

### Security claims requiring validation before labeling as vulnerabilities

- [#2745](https://github.com/pichillilorenzo/flutter_inappwebview/issues/2745) is closed locally by source review: dynamic evaluation is confined to explicit `evaluateJavascript` wrappers and no plugin-owned remote-data sink was found.
- [#2536](https://github.com/pichillilorenzo/flutter_inappwebview/issues/2536) is fixed locally by replacing activity-extra Java serialization with a primitive/nested-`Bundle` codec; Android source tests and the Android 35 InAppBrowser/Chrome Custom Tabs happy-path diagnostic pass. Restore/rotation, malformed-extra, physical/provider validation remains a release gate.

### Other crash and regression candidates retained for follow-up

These CSV entries are notable enough to keep in the engineering backlog. The
records already listed in [runtime-validation-pending.md](runtime-validation-pending.md)
have a documented local implementation or mitigation boundary; their next
action is target validation, not speculative code change. The remaining
active example that still needs a reproducible matrix before implementation
is [#2615](https://github.com/pichillilorenzo/flutter_inappwebview/issues/2615);
#2732 is resolved in [Android screenshot of a playing video](#2026-11-22-android-screenshot-of-a-playing-video-2732).
Duplicate `forceDarkStrategy` provider-cast reports [#2673](https://github.com/pichillilorenzo/flutter_inappwebview/issues/2673)
and [#2594](https://github.com/pichillilorenzo/flutter_inappwebview/issues/2594)
are already covered by the runtime register and should be validated together.

## Full CSV screening notes

The remaining CSV records were screened but not promoted to the incident-focused list because they are feature requests, showcases, duplicate/low-detail reports, or platform-specific warnings without enough evidence. Examples include SPM/Kotlin migration requests, proxy/payment-request features, page zoom/pull-to-refresh requests, showcase entries, and isolated build warnings. They should not be treated as evidence that the package itself is crashing until a reproducible package-level failure is available.

In particular, [#2863](https://github.com/pichillilorenzo/flutter_inappwebview/issues/2863), [#2846](https://github.com/pichillilorenzo/flutter_inappwebview/issues/2846), [#2842](https://github.com/pichillilorenzo/flutter_inappwebview/issues/2842), [#2835](https://github.com/pichillilorenzo/flutter_inappwebview/issues/2835), [#2834](https://github.com/pichillilorenzo/flutter_inappwebview/issues/2834), [#2793](https://github.com/pichillilorenzo/flutter_inappwebview/issues/2793), [#2769](https://github.com/pichillilorenzo/flutter_inappwebview/issues/2769), [#2760](https://github.com/pichillilorenzo/flutter_inappwebview/issues/2760), [#2712](https://github.com/pichillilorenzo/flutter_inappwebview/issues/2712), [#2690](https://github.com/pichillilorenzo/flutter_inappwebview/issues/2690), and [#2660](https://github.com/pichillilorenzo/flutter_inappwebview/issues/2660) are not error-rate priorities. This remains true whether a record is active or already has a local source boundary; runtime-pending records still retain their required platform gate.

## General engineering themes

1. Treat native platform values as versioned, nullable input. Avoid force-unwrapping enum conversions and unchecked `String` casts at the channel boundary.
2. Treat renderer, surface, fullscreen, and input lifecycles as independently failing state machines. Normal callbacks are not guaranteed during GPU or process failure.
3. Keep security-sensitive filesystem mappings least-privilege by default.
4. Publish a tested Flutter/OS/WebView/device compatibility matrix; dependency upgrades alone cannot resolve Flutter engine, OEM WebView, WebKit, or WPE backend regressions.

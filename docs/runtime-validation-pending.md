# Runtime Validation Pending

Last reviewed: 2026-12-12

Records whose local implementation or mitigation is complete but whose target
device, provider, browser, native runtime, or release artifact has not been
exercised. They are release gates, not active work, and are excluded from the
[open work plan](open-work-plan.md) counts. Root cause, fix, and full evidence
are in [known-issues.md](known-issues.md); this file keeps only the status and
the remaining gate.

## Current counts

| Local status | Issue records | Count |
| --- | --- | ---: |
| Implemented or mitigated; runtime validation pending | [Issue register](#issue-register) | 60 |
| Resolved locally; no runtime gate (pure Dart serialization) | [#2709](https://github.com/pichillilorenzo/flutter_inappwebview/issues/2709) | 1 |
| Closed by source review (no plugin-owned sink) | [#2745](https://github.com/pichillilorenzo/flutter_inappwebview/issues/2745) | 1 |
| Host/platform boundary (Apple/WebKit Simulator or callback limits, Android framework/provider/dependency, host app/site/Firebase config, Flutter engine/platform view) | #2570, #2584, #2598, #2636, #2659, #2680, #2688, #2698, #2713, #2723, #2727, #2753, #2796, #2815, #2831 | 15 |
| Resolved locally; physical iOS 27 device run ([details](known-issues.md#2710-2831-and-2763--ios-fullscreen-prompt-and-multi-window-behavior)) | [#2710](https://github.com/pichillilorenzo/flutter_inappwebview/issues/2710), [#2763](https://github.com/pichillilorenzo/flutter_inappwebview/issues/2763), [#2787](https://github.com/pichillilorenzo/flutter_inappwebview/issues/2787), [#2867](https://github.com/pichillilorenzo/flutter_inappwebview/issues/2867), [#2830](https://github.com/pichillilorenzo/flutter_inappwebview/issues/2830) ([details](known-issues.md#2830--xcode-26-webauthenticationsession-availability-compile-failure)), [#2711](https://github.com/pichillilorenzo/flutter_inappwebview/issues/2711) ([details](known-issues.md#2711---ios-missing-plugin-error-from-a-stale-goback-call)) | 6 |
| Resolved locally; Windows 11 / WebView2 158 diagnostics on 2026-12-10, plus `MSVCP140.dll` 14.30 and WebView2 154 for #2733 and #2840, real touch input for #2760 ([details](known-issues.md#2026-12-10-windows-runtime-diagnostics-2778-2789-2875-2884)) | [#2725](https://github.com/pichillilorenzo/flutter_inappwebview/issues/2725), [#2733](https://github.com/pichillilorenzo/flutter_inappwebview/issues/2733), [#2736](https://github.com/pichillilorenzo/flutter_inappwebview/issues/2736), [#2752](https://github.com/pichillilorenzo/flutter_inappwebview/issues/2752), [#2760](https://github.com/pichillilorenzo/flutter_inappwebview/issues/2760), [#2778](https://github.com/pichillilorenzo/flutter_inappwebview/issues/2778), [#2789](https://github.com/pichillilorenzo/flutter_inappwebview/issues/2789), [#2812](https://github.com/pichillilorenzo/flutter_inappwebview/issues/2812), [#2814](https://github.com/pichillilorenzo/flutter_inappwebview/issues/2814), [#2840](https://github.com/pichillilorenzo/flutter_inappwebview/issues/2840), [#2872](https://github.com/pichillilorenzo/flutter_inappwebview/issues/2872), [#2875](https://github.com/pichillilorenzo/flutter_inappwebview/issues/2875) | 12 |
| Resolved locally; Windows 11 real mouse, keyboard and screen checks on 2026-12-10 ([details](known-issues.md#2026-12-10-windows-focus-transparency-and-input-2642-2735-2577-2692-2682)) | [#2577](https://github.com/pichillilorenzo/flutter_inappwebview/issues/2577), [#2642](https://github.com/pichillilorenzo/flutter_inappwebview/issues/2642), [#2682](https://github.com/pichillilorenzo/flutter_inappwebview/issues/2682), [#2692](https://github.com/pichillilorenzo/flutter_inappwebview/issues/2692), [#2735](https://github.com/pichillilorenzo/flutter_inappwebview/issues/2735) | 5 |
| Open implementation or reproduction | [open work plan](open-work-plan.md) | 24 |
| **Issue export total** (upstream `OPEN` state unchanged) | | **125** |

Outside the 125-issue count:

- Nine PR-only records with local implementations: #2243, #2474, #2671,
  #2743, #2792, #2823, #2825, #2866, #2871. PRs #2771 and #2853 are resolved on a physical
  iOS 27 device ([#2771](known-issues.md#2771--ios-evaluatejavascript-receives-a-nil-frame),
  [#2853](known-issues.md#pr-2853---ios-platform-view-focus-recovery)).
- The 2026-11-21 post-export triage records. Post-export issue #2882 is
  resolved on a physical iOS 27 device ([details](known-issues.md#2882--ios-27-canopenurl-deprecation)).
- Forge-repository and local-feature records listed under
  [Records outside the CSV export](#records-outside-the-csv-export).

## Issue register

`#2536`, `#2555`, `#2568`, `#2580`, `#2590`, `#2594`, `#2600`, `#2619`, `#2641`,
`#2654`, `#2660`, `#2673`, `#2685`, `#2687`, `#2690`, `#2697`, `#2700`,
`#2703`, `#2707`, `#2717`, `#2718`, `#2720`,
`#2728`, `#2737`, `#2741`, `#2757`,
`#2762`, `#2780`, `#2782`, `#2783`,
`#2791`, `#2793`, `#2797`, `#2805`, `#2811`, `#2813`,
`#2819`, `#2826`, `#2834`, `#2835`, `#2837`, `#2839`,
`#2841`, `#2842`, `#2843`, `#2846`, `#2848`, `#2849`, `#2850`,
`#2852`, `#2855`, `#2856`, `#2859`, `#2861`, `#2862`, `#2863`,
`#2868`, `#2873`, `#2878`, `#2880` (60).

The per-issue gate is the "Required evidence" or "Remaining validation" line
of the issue's record in `known-issues.md`.

### Runtime results recorded so far

Short status only; the full device logs are in `known-issues.md`.
"A16" is a Samsung SM-A165F (Android 16/API 36, MediaTek, WebView 150).

| Record | Passed so far | Still required |
| --- | --- | --- |
| #2536 | API 35 AVD and A16: nested InAppBrowser and Custom Tabs handoff (A16 logs a system IntentRedirect warning only); Samsung SM-S931B Android 17: restore/rotation. | Malformed extras, provider coverage. |
| #2555 | API 35 AVD and A16: IME reopens after dispose, virtual display and hybrid; Samsung SM-S931B Android 17 the same. | Android 10, non-Samsung OEMs. |
| #2580 | API 35 and A16: 24 rapid navigations, no OOM/ANR; Samsung SM-S931B Android 17: the same plus rapid back/forward over two history entries. | Android 10/11 OEM, deeper back/forward stacks. |
| #2641, #2685 | Package tests and debug APK, no package-owned deprecation warnings; dead API <= 24 branches removed in Android 1.0.58. | API 24/29/35/36 cookies, file chooser, printing, fullscreen; clean JDK 17/21 release, AAB, publish dry-run. |
| #2654 | iOS Simulator 100 cycles; physical iOS 4 cycles; API 35 and A16 4 cycles; Samsung SM-S931B Android 17 100 cycles; macOS 27 100 cycles after a navigation-start fix ([details](known-issues.md#2026-12-06-macos-27-runtime-pass-2654-2793-2948-2952-2932)). | iOS 15-26, other Android OEMs/providers. |
| #2660 | Physical API 36 reports `PAYMENT_REQUEST=true`. | Android 12-16/OEM Google Pay flows, merchant config. |
| #2687 | JDK 21 release APK installs and launches on API 35. | Clean JDK 17, provider, AAB, publish. |
| #2690 | Platform-interface and iOS source tests. | iOS 18+ Writing Tools UI, capability fallback, `getSettings()`. |
| #2718 | A16: 10/10 mutation and flush cycles. | Android 10/provider, Play Console cookie clear. |
| #2757 | Pana 0.23.3 passes the corrected lint form locally. | Republished Pana 50/50 score. |
| #2793 | Physical Android and physical iOS 27: JS-to-Dart, Dart-to-JS, typed async response; Web JS and Wasm builds ([details](known-issues.md#2026-12-06-web-browser-runtime-in-js-and-wasm-builds-2811-2793-2955)); macOS 27 ([details](known-issues.md#2026-12-06-macos-27-runtime-pass-2654-2793-2948-2952-2932)). | Provider coverage; Linux. Windows passed on 2026-12-11 ([details](known-issues.md#2026-12-11-windows-keepalive-reattach-zoom-and-the-remaining-runtime-gates)). |
| #2819 | A16 normal fullscreen/exit; Vimeo network-loss run exits fullscreen cleanly; Samsung SM-S931B Android 17 (Qualcomm) fullscreen enter/exit in virtual display and hybrid, renderer not lost. | Physical MediaTek GPU/surface failure and renderer teardown. |
| #2834 | Physical Android: `getHighEntropyValues` returns the configured metadata; Android 17 / WebView 158 (Samsung SM-S931B) sends the configured low-entropy `Sec-CH-UA*` request headers. | High-entropy headers after `Accept-CH`, custom User-Agent and partial metadata, and other WebView providers. |
| #2837 | API 35 and A16 lock/unlock keep DOM and URL; Samsung SM-S931B Android 17 the same in virtual display and hybrid. | Android 10, affected OEM/provider, long lock. |
| #2843, #2849 | Four clean API 35 installs and A16 cold-start plus 4 headless cycles; Android 17 (Samsung SM-S931B) profile 3/3 and release/R8 5/5 cold starts for both diagnostics. | Broader providers and older API levels. |
| #2846 | Static migration regression. | Flutter >=3.47/AGP 9/JDK 17 built-in Kotlin; legacy AGP 8 app. |
| #2856 | Dart payload tests. | Android API/provider matrix. |
| #2839 | Visual Studio 2026 (MSVC 19.52, SDK 10.0.26100): example and consuming app, clean and incremental debug/profile/release builds, Windows diagnostics pass ([details](known-issues.md#2026-12-10-windows-runtime-diagnostics-2778-2789-2875-2884)). | Visual Studio 2022 build of the example and a consuming app. |
| #2878 | A16 without the `TextInput.show` workaround: keyboard returns; Samsung SM-S931B Android 17 the same. | Android 10, non-Samsung OEMs. |
| Lifecycle wave (Android 1.0.53, iOS 2.1.31, desktop/Web ownership) | iOS Simulator and physical iOS 100 cycles plus 50 KeepAlive / 50 headless transfers; API 35 emulator and physical API 36 the same; Samsung SM-S931B Android 17 transfers, fullscreen, and IME pass; Web headless transfer in JS and Wasm builds ([details](known-issues.md#2026-12-06-web-browser-runtime-in-js-and-wasm-builds-2811-2793-2955)); macOS 27 50 KeepAlive / 50 headless transfers ([details](known-issues.md#2026-12-06-macos-27-runtime-pass-2654-2793-2948-2952-2932)). | Android renderer loss/provider, physical iOS keyboard/scene/popup, Linux target runs. Windows lifecycle diagnostics and 10 KeepAlive transfers passed on 2026-12-11 after a reattach fix, and 10 headless-to-widget transfers on 2026-12-12 ([details](known-issues.md#2026-12-12-full-windows-diagnostics-run-and-headless-transfer)) ([details](known-issues.md#2026-12-11-windows-keepalive-reattach-zoom-and-the-remaining-runtime-gates)). |

### PR-only records

| PR | Still required |
| --- | --- |
| #2243 | External picker/provider matrix; Flutter APK wrapper build (blocked by the Gradle 8.13/JDK `OutgoingVariantsReportTask` failure). |
| #2474 | Older WebView providers without WebMessageListener. |
| #2671 | iOS 17+ / macOS 14+ proxy override on incognito, container and `sharedCookiesEnabled` WebViews ([details](known-issues.md#2026-12-07-apple-pr-queue-review-and-proxy-override-for-new-data-stores-2671)). |
| #2743 | Physical API 36 reports `FOR_APP`; `NONE`/`FOR_APP`/`FOR_BROWSER` with Digital Asset Links and WebAuthn flows. |
| #2792 | Firefox and Safari run of the `loadData` group in `web_runtime_diagnostic_app.dart`; Chromium JS and Wasm builds pass ([details](known-issues.md#2026-12-07-webjs-pr-queue-review-and-web-loaddata-origin-2792)). |
| #2871 | Pre-iOS 18 `callAsyncJavaScript` run. Parked: needs a physical iOS 15-17 device; Xcode 27.2 has no pre-18 simulator runtime ([details](known-issues.md#2871--ios-callasyncjavascript-crashes-before-ios-18)). |
| #2823 | Recorder provider, permission, cancel, returned URI. |
| #2825 | Desktop target builds (iOS 17+ data stores pass on physical iOS 27; Android profiles pass on Android 17, 2026-12-05). |
| #2866 | An associated app plus a Universal Link domain with a POST/OAuth flow. |

### Records outside the CSV export

Details for each are in `known-issues.md`. Removed on 2026-12-11 after the
Windows WebView2 run ([details](known-issues.md#2026-12-11-windows-feature-runtime-pass-channel-validation-context-menu-navigation-guard)):
the Windows `onProcessFailed` frame list, method-channel argument validation
(fixed on Windows), and the Windows context menu (`disableContextMenu` fixed).
Windows controller channel parity was removed the same day after its run
([details](known-issues.md#2026-12-11-windows-keepalive-reattach-zoom-and-the-remaining-runtime-gates)).

| Record | Still required |
| --- | --- |
| WebView crash recovery `InAppWebViewCrashRecovery`, 2026-12-07 ([details](known-issues.md#2026-12-07-webview-crash-recovery-inappwebviewcrashrecovery)) | Forced renderer/web process crash on Android (API 26+), iOS, macOS, and Linux: callback fires, the WebView reloads or is recreated with the last URL, scroll position returns, fallback after repeated crashes. Widget logic covered by 7 tests with a fake controller. Windows render and browser process passed on 2026-12-11 (URL only: Windows reports no scroll position, [details](known-issues.md#2026-12-11-windows-feature-runtime-pass-channel-validation-context-menu-navigation-guard)). |
| Navigation guard `InAppWebViewNavigationGuard`, 2026-12-07 ([details](known-issues.md#2026-12-07-navigation-guard-inappwebviewnavigationguard)) | WebView run on Android, iOS, macOS, and Linux: allowed and off-list hosts, `tel:` and `intent:` links, blocked `file:`, redirect to a blocked host, scripted external URL with the gesture requirement, guarded sub frames on Apple platforms. Windows passed on 2026-12-11 after two fixes ([details](known-issues.md#2026-12-11-windows-feature-runtime-pass-channel-validation-context-menu-navigation-guard)). |
| Network activity reporting `NetworkActivityObserver`, 2026-12-07 ([details](known-issues.md#2026-12-07-network-activity-reporting-networkactivityobserver)) | Browser and WebView run on every platform (Web same-origin) with the real bridge: real fetch/XHR failures, opaque response, busy state on route change, coexistence with `PageSettledObserver` and native interception, renamed bridge. Script logic passed in Node with fake fetch/XHR on 2026-12-07. |
| JavaScript error reporting `JavaScriptErrorObserver`, 2026-12-07 ([details](known-issues.md#2026-12-07-javascript-error-reporting-javascripterrorobserver)) | WebView run on every platform (Web same-origin) with the real bridge: early error held until platform-ready, unhandled rejection, cross-origin `Script error.`, renamed bridge. Script logic passed in Chromium with a stub bridge on 2026-12-07. |
| Page settled event `PageSettledObserver`, 2026-12-07 ([details](known-issues.md#2026-12-07-page-settled-event-pagesettledobserver)) | WebView run on every platform (Web same-origin) with the real bridge: real fetch/XHR, route change, platform-ready hold, renamed bridge. Script logic passed in Chromium with a stub bridge on 2026-12-07. |
| Content-height WebView `InAppWebViewAutoHeight`, 2026-12-07 ([details](known-issues.md#2026-12-07-content-height-webview-inappwebviewautoheight)) | A run on every platform (Web same-origin) inside a `ListView`: grow and shrink, non-device-width viewport, renamed bridge, KeepAlive reattach, dispose during a report. |
| Content blockers fail closed, 2026-11-22 ([details](known-issues.md#2026-11-22-content-blockers-fail-closed-2928)): PR #2928 | Linux: swapping rule sets while loading keeps blocking; invalid rules stop the initial load and cancel navigations; disposing during a compile answers the navigation once. iOS (iOS 27 device) and macOS 27 passed on 2026-12-05. |
| iOS popup content worlds and legacy async wrapper, 2026-11-22 ([details](known-issues.md#2026-11-22-upstream-hardening-prs-2914-2934-and-popup-content-worlds)): PR #2931, #2932 | None for iOS popups: page world, named-world and subframe fail-closed passed on the iOS 27 Simulator on 2026-12-06. macOS legacy wrapper with arguments passed on 2026-12-06, forced on macOS 27 ([details](known-issues.md#2026-12-06-macos-27-runtime-pass-2654-2793-2948-2952-2932)). |
| Windows teardown at application quit, 2026-11-22 ([details](known-issues.md#2026-11-22-windows-teardown-at-application-quit-2884-2956-2957)): #2884, PR #2956, PR #2957 | No plugin gate left. Closing one of two engines' windows crashes in `flutter_windows.dll` with Flutter 3.50.2 also in a plugin-free app (Flutter engine boundary, 2026-12-10); rerun on a newer Flutter ([test plan](windows-runtime-test-plan.md#two-flutter-engines-2884)). App quit with two inline, a KeepAlive and a headless WebView exits with 0 (5/5 release runs, Windows 11, WebView2 158) after the 2026-12-10 deadlock fix ([details](known-issues.md#2026-12-10-windows-runtime-diagnostics-2778-2789-2875-2884)). |
| Keyboard and screen reader focus, 2026-11-22 ([details](known-issues.md#2026-11-22-keyboard-and-screen-reader-focus-on-macos-and-windows-2952-2953)): PRs #2952, #2953 | Windows Narrator and NVDA. Windows Tab/Shift+Tab into and out of the page passed on 2026-12-11, also after KeepAlive reattach ([details](known-issues.md#2026-12-11-windows-keepalive-reattach-zoom-and-the-remaining-runtime-gates)) ([details](known-issues.md#2026-12-11-windows-feature-runtime-pass-channel-validation-context-menu-navigation-guard)). macOS 27 Tab/Shift+Tab, click, typing, and the VoiceOver accessibility tree and activate action passed on 2026-12-06 ([details](known-issues.md#2026-12-06-macos-27-runtime-pass-2654-2793-2948-2952-2932)). |
| Pre-encoded JSON handler results, 2026-11-21 ([details](known-issues.md#2026-11-21-pre-encoded-json-handler-results-2948)): PR #2948 | Linux run (valid, invalid, and large results). Windows (2026-12-11, [details](known-issues.md#2026-12-11-windows-feature-runtime-pass-channel-validation-context-menu-navigation-guard)), Android device (2026-11-21), iOS simulator (2026-11-22), and macOS 27 (2026-12-06) ([details](known-issues.md#2026-12-06-macos-27-runtime-pass-2654-2793-2948-2952-2932)) runs passed. |
| JavaScript panel answers and Android screenshot robustness, 2026-11-21 ([details](known-issues.md#2026-11-21-javascript-panel-answers-and-android-screenshot-robustness-2943-2908)): iOS/macOS PR #2943, Android PR #2908 | Android forced compress failure. Android captures passed on 2026-11-21; iOS (panels after release, panels over a modal after a fix, paused-timers alert then dispose) passed on an iOS 27 device on 2026-12-05; macOS 27 equivalents passed the same day. |
| Linux containers on WPE WebKit 2.0, 2026-11-21 ([details](known-issues.md#2026-11-21-linux-and-windows-cmake-plugin-target-name)) | Two `containerId` values keep separate cookies and storage; incognito stays ephemeral. |
| Post-export upstream fixes, 2026-11-21 ([details](known-issues.md#2026-11-21-post-export-upstream-triage-2884-2958)): Android #2893, #2945; iOS/macOS #2940; Linux PR #2898, #2912, #2913; Windows #2896, PR #2938 (callHandler, cursor coalescing); Android PR #2954; Web #2955 (browser smoke test passed 2026-12-06, [details](known-issues.md#2026-12-06-web-browser-runtime-in-js-and-wasm-builds-2811-2793-2955)); PR #2900 (Dart only) | Android #2893 affected-provider run (dispose with in-flight intercepted requests and #2945 renderer kill during dispose passed on Android 17 on 2026-12-05); Linux WPE 2.54 and older builds, gtest, TLS PROCEED/CANCEL. Windows MSVC build, close loop, `callHandler` replies, hover exit and click after a fast move passed on 2026-12-11 ([details](known-issues.md#2026-12-11-windows-keepalive-reattach-zoom-and-the-remaining-runtime-gates)). |
| iOS/macOS download answer after WebView release | Close the WebView while `onDownloadStarting` is waiting for Dart, on iOS and macOS ([details](known-issues.md#2026-12-24-ios-and-macos-download-not-answered-after-the-webview-is-released)). |
| iOS callback default behaviour on release (Forge #31) | A device run that backgrounds or closes the app while an authentication challenge is waiting for Dart ([details](known-issues.md#2026-12-23-ios-completion-handler-not-called-when-a-reply-never-arrives-forge-31)). |
| Xcode 27 / Swift 6.4 build (Forge #2; iOS 2.1.36, macOS 1.1.11) | CocoaPods-only host build. iOS round trip passed on iOS 27 and macOS 27 on 2026-12-05 after a `setSettings` fix on both ([details](known-issues.md#2026-11-13-xcode-27--swift-64-ios-and-macos-build-failure-forge-2)). |
| Browsing data deletion (root 2.1.80 line) | Android provider without `DELETE_BROWSING_DATA`; Linux WPE build. Windows WebView2 passed on 2026-12-11 ([details](known-issues.md#2026-12-11-windows-feature-runtime-pass-channel-validation-context-menu-navigation-guard)). iOS 27, macOS 27, and Android 17 (with the feature) passed on 2026-12-05 ([details](known-issues.md#browsing-data-deletion)). |
| `removeDataModifiedSince` timestamp unit | Linux WPE run. iOS 27 and macOS 27 passed on 2026-12-05 ([details](known-issues.md#removedatamodifiedsince-timestamp-unit)). |
| Native WebView API gaps (root 2.1.76, 2.1.77) | Providers with `MUTE_AUDIO`, NavigationListener, PRECONNECT, WEBVIEW_BUILDER, BFCache settings; real downloads; cookie observers; iOS 26 helpers. |
| iOS input accessory and `disableAutocorrection` (root 2.1.70) | Physical iOS 15-17; other platforms with input, textarea, contenteditable. Physical iOS 27.2.1 passed on 2026-12-06, with a recorded iOS predictive-bar limitation for runtime toggles ([details](known-issues.md#local-ios-input-accessory-and-autocorrection-controls)). |
| `InAppWebViewPreloader` | Release/profile measurements of cold start, first frame, memory. |

## Validation tracks

| Track | Required evidence |
| --- | --- |
| Android | Physical API/provider coverage, activity restore and rotation, malformed extras, IME/fullscreen, APK/AAB checks. |
| iOS/macOS | Physical WebKit/AppKit across supported OS versions, UIScene, popup/presentation, keyboard, authentication, geolocation, SPM and CocoaPods consuming apps. |
| Windows | WebView2 create/resize/dispose/recreate, affected runtime versions, minimize/focus, debug and release builds. Commands and pass criteria: [Windows runtime test plan](windows-runtime-test-plan.md). |
| Linux | WPE/WebKit build matrix, Fedora/X11/Intel frames, GL-disabled fallback, `pkg-config` configurations. |

A source test, static assertion, host build, or manifest check is supporting
evidence, not a replacement for the target runtime test.

## Status transitions

1. A complete local implementation leaves `open-work-plan.md` and enters this register.
2. A failed runtime gate moves the issue back to the open work plan with the failing environment.
3. When all required validation passes, remove the issue here and mark it locally validated in `known-issues.md` and the resolution log.
4. Host/platform boundaries are neither runtime-pending fixes nor upstream closures.
5. Do not change or comment on the upstream GitHub issue state.

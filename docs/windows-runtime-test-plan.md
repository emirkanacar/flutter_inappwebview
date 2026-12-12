# Windows Runtime Test Plan

How to run the Windows runtime gates and decide pass or fail. Status and
evidence stay in [known-issues.md](known-issues.md) and
[runtime-validation-pending.md](runtime-validation-pending.md); this file
only says what to run and what counts as a pass.

## Machine setup

- Windows 10 22H2 or Windows 11, x64. Developer Mode on (plugin symlinks).
- Visual Studio 2022 or 2026 with "Desktop development with C++", and the
  NuGet CLI on `PATH` (`winget install Microsoft.NuGet`).
- Smart App Control off: it blocks freshly built, unsigned debug executables.
- Paths over 260 characters fail in `link.exe` unless `LongPathsEnabled` is
  set. Without it, map the repository to a drive letter and run from there:
  `subst W: <repo>` (remove with `subst W: /D`).
- Flutter from the repository's `.fvmrc` (`fvm install`, then `fvm flutter`).
  The script uses `.fvm/flutter_sdk` when present.
- For native stacks of a hung or crashed process: WinDbg
  (`winget install --id Microsoft.WinDbg -e`), then
  `cdbX64 -pv -p <pid> -c "~*kn 40; q"` with the build's PDB folders on the
  symbol path. Use a debug build; release builds have no plugin PDBs.

## Automated run (all current diagnostics)

From the repository root:

```powershell
powershell -ExecutionPolicy Bypass -File tool/run_windows_diagnostics.ps1
```

It runs `pub get`, debug and release builds, every diagnostic test and
five application-quit runs, and writes `build/windows_diagnostics/<time>/`
(`summary.txt`, one log per step, `crash-events.log`). Pass: every step
`PASS`, exit code 0, `crash events since start: 0`, and these summary lines:

| Line | Pass value |
| --- | --- |
| `inline-summary` | `cycles=20 leaked=0`; `outcomes` only the disposed error |
| `child-summary` | `opened=10 closeEvents=10`, `parentAlive` > 0 |
| `headless-summary` | `clean=true` |
| `browser-summary` | `cycles=10 exits=10 clean=true` |
| `minimize-summary` | `failures=[]` (hidden while minimized, click reaches another process, restored to the initial state) |
| `2875` | `requests` contains every requested kind |
| `app-quit run N` | exit `0x00000000`, `loaded 4/4` |

`flutter test` cannot build desktop integration tests in release mode, and
`flutter drive` refuses release mode. For an optimized build run the
lifecycle test in profile mode:

```powershell
cd flutter_inappwebview_forge/example
flutter drive --driver=test_driver/integration_test.dart --target=integration_test/windows_lifecycle_diagnostic_test.dart --device-id=windows --profile --dart-define=RUN_WINDOWS_DIAGNOSTICS=true --dart-define=WINDOWS_DIAGNOSTIC_CYCLES=20
```

Rerun the whole set with the pinned Flutter version and on Windows 10 before
a release; record the result in the 2026-12-10 section of `known-issues.md`.

## Old Visual C++ and WebView2 runtimes (#2733, #2840)

Passed on 2026-12-10 ([evidence](known-issues.md#2026-12-10-windows-runtime-diagnostics-2778-2789-2875-2884)).
Rerun it after any change to the native build flags or the toolchain. No VM
is needed: `MSVCP140.dll` is not a KnownDLL, so a copy beside the executable
is loaded instead of the system one, and WebView2 honours
`WEBVIEW2_BROWSER_EXECUTABLE_FOLDER`.

1. Get an x64 `MSVCP140.dll`, `VCRUNTIME140.dll` and `VCRUNTIME140_1.dll`
   set older than 14.40 (the MSVC 17.10 `constexpr` mutex change). A
   Visual Studio installation has a 14.30 set in
   `C:\Program Files (x86)\Microsoft Visual Studio\Installer\Feedback\amd64`.
2. Download an older WebView2 Fixed Version runtime (x64 `.cab`) from the
   WebView2 page on developer.microsoft.com; it offers the last five
   versions. Check its signature, unpack it with `expand.exe <cab> -F:* <dir>`,
   and grant the sandbox read access:
   `icacls <dir> /grant *S-1-15-2-2:(OI)(CI)(RX) /grant *S-1-15-2-1:(OI)(CI)(RX) /T`.
3. Build the application-quit diagnostic:
   `flutter build windows --release --target=integration_test/windows_app_quit_diagnostic_app.dart`.
   Copy `build/windows/x64/runner/Release/` to a test folder and put the
   three DLLs beside `example.exe`.
4. Set `WEBVIEW2_BROWSER_EXECUTABLE_FOLDER` to the unpacked runtime folder and
   run `example.exe` 10 times, each with `FORGE_DIAG_OUT=<log path>`. During
   each run read the loaded `msvcp140.dll` (`(Get-Process -Id <pid>).Modules`)
   and the version of the child `msedgewebview2.exe`, to prove both old
   versions were used.
5. Control: build once with `_DISABLE_CONSTEXPR_MUTEX_CONSTRUCTOR` removed
   from `flutter_inappwebview_forge_windows/windows/CMakeLists.txt` and
   run it the same way; restore the file afterwards.

Pass: each run logs `loaded` for four WebViews and `quit runner=true`, exits
with code 0, and Event Viewer (Windows Logs > Application) has no
Application Error event 1000 for `example.exe`; the control crashes with
`0xC0000005` in `MSVCP140.dll`. If the control does not crash, the setup did
not load the old runtime and the run proves nothing. Fail: record the
faulting module and offset from event 1000 and a `cdb` stack.

## Renderer crash (#2778)

Passed on 2026-12-10; part of the lifecycle diagnostic. Odd headless cycles
crash the renderer, alternately with `Page.crash` and by killing the
`msedgewebview2.exe` process whose command line has `--type=renderer` and
whose parent is a WebView2 browser process of the test
(`killWebViewRenderers` in `windows_diagnostic_util.dart`).

Pass (`headless-summary`: `failures=[]`, `clean=true`): within 10 s each crash
delivers `onProcessFailed` with kind `RENDER_PROCESS_EXITED` (native value 1)
and `onWebContentProcessDidTerminate`; `reload()` then loads the page; resize,
dispose and recreate leave no window. On Windows `onRenderProcessGone` fires
only when the browser process exits, so do not wait for it here.

## Pull-to-refresh (#2760)

Passed on 2026-12-10; three tests in the runtime-records diagnostic:

- `pull-to-refresh with no scrollbar`: synthetic Flutter touch.
- `refresh indicator colours`: the indicator uses the settings' colours,
  follows `setColor`/`setBackgroundColor`, and hides after `endRefreshing`.
- `pull-to-refresh with real touch input`: real `WM_POINTER` touch from
  `InjectTouchInput` (`injectTouch` in the util). Pass: one refresh from the
  top of a no-scrollbar page; none on a scrolled page and with default
  settings, where the drag scrolls the page (`scrollAfter` < `scrollBefore`).
  Keep the window uncovered: the test fails when the touch point belongs to
  another window.

Consuming app: `flutter create --platforms=windows`, depend on
`flutter_inappwebview_forge` by path with `dependency_overrides` for every
forge package (otherwise pub uses the published versions), add an
`InAppWebView` with a `PullToRefreshController`, run
`flutter build windows --release`, start the executable and close it. Pass:
the build succeeds, the app starts a WebView2 process and exits with 0.

## Focus, transparency and mouse input (#2642, #2735, #2577)

Passed on 2026-12-10
([result](known-issues.md#2026-12-10-windows-focus-transparency-and-input-2642-2735-2577-2692-2682)).
`windows_input_diagnostic_test.dart` runs with the other diagnostics. It
moves the real cursor, clicks and types, and reads screen pixels, so keep the
test window in front, do not touch the mouse or keyboard, and keep other
windows off it while it runs.

Pass values:

- `transparent`: `controlRed=true` in every sample (the window was
  visible); `red=true` for `initialTrue` and `setTrue`, `red=false` for
  `setFalse` and `initialFalse`.
- `dropdown`: the log contains `all-click` and `opt-click`, no `win-blur`,
  and `value=Option 1`.
- `select`: a popup whose left edge matches the element and whose top is
  within 40 logical pixels of the element's bottom.
- `keyboard`: `step4=(flutter: abef, page: cdgh)`.
- `focus`: `active=txt_amount`, `submitted=100`.

By hand in a consuming app:
Type in a Flutter `TextField`, click the page, type, click the field again:
each keystroke lands where the last click was.

## Two Flutter engines (#2884)

Blocked by the Flutter engine on 3.50.2: the plugin-free control below
crashes ([result](known-issues.md#2026-12-10-windows-runtime-diagnostics-2778-2789-2875-2884)).
Rerun after a Flutter upgrade; run the control first.

1. `flutter create --platforms=windows` an app that depends on the local
   packages (as in the consuming-app check). In `windows/runner/main.cpp`
   create two `flutter::DartProject("data")` objects with entrypoint
   arguments `engine1` and `engine2`, and two `FlutterWindow`s titled
   `forge_engine1` (`SetQuitOnClose(true)`) and `forge_engine2`
   (`SetQuitOnClose(false)`).
2. In Dart, read the engine name from `main(List<String> args)`. Both
   engines show an inline `InAppWebView`; engine2 also runs a
   `HeadlessInAppWebView`. Each engine appends `ready` to its own log file
   once its WebViews load.
3. Build in release. For each of five runs: wait for both `ready` lines,
   post `WM_CLOSE` to `forge_engine2`, wait until that window is gone, then
   signal engine1 (a marker file) to `reload()` and
   `evaluateJavascript('6 * 7')`, then post `WM_CLOSE` to `forge_engine1`.
4. Control: the same runner and protocol with no plugin dependency (a
   platform-channel call such as `Clipboard.getData` instead of the WebView).

Pass: the control passes; then in the plugin app the process is alive after
engine2 closes, engine1 logs a reload and `eval=42`, and the process exits
with 0 within 10 s of closing engine1, five runs out of five, with no
Application Error event. If the control fails, the Flutter engine does not
support the scenario and the run says nothing about the plugin.

## Feature records (channel validation, context menu, guard, focus)

`windows_features_diagnostic_test.dart` covers the Windows records that
needed a WebView2 run. The runner script picks it up with the other
`windows_*_diagnostic_test.dart` files; alone, from
`flutter_inappwebview_forge/example`:

```powershell
fvm flutter test integration_test/windows_features_diagnostic_test.dart -d windows --dart-define=RUN_WINDOWS_DIAGNOSTICS=true
```

It moves the real mouse and presses real keys: keep the desktop idle and
the runner window unobstructed. Pass: `All tests passed!` (9 tests) and these
`WINDOWS_DIAG` lines:

| Line | Pass value |
| --- | --- |
| `channel-validation` | every outcome starts with `invalid_arguments`; `validSet=true validGet=ok` |
| `context-menu` | hits `0`, `7:<link>`, `9`; `clicked=1:Forge item`; `hitsWhileDisabled=0`, `initialPopups=0/0` |
| `navigation-guard` | `external` has the off-list host and `tel:123`; `blocked` has `noUserGesture:tel:456` and `blockedHost:https://blocked.test/after` |
| `frame-infos` | `failures=3/3`, three distinct frames |
| `accessibility-focus` | `before > a > b > after > b > a` |
| `crash-recovery` | `reloaded`, `recreated`, `gaveUp`; `fallback=true` |

Screen readers are not covered: with Narrator (Ctrl+Win+Enter) or NVDA
running, Tab into the example's WebView and check that the page's inputs
are announced, then Tab out; repeat after a KeepAlive reattach.

## KeepAlive, bridge, controller methods, hover (remaining gates)

`windows_remaining_diagnostic_test.dart`, run the same way as the feature
records (real input; keep the desktop idle):

```powershell
fvm flutter test integration_test/windows_remaining_diagnostic_test.dart -d windows --dart-define=RUN_WINDOWS_DIAGNOSTICS=true
```

Pass: `All tests passed!` (7 tests) and these `WINDOWS_DIAG` lines:

| Line | Pass value |
| --- | --- |
| `2793` | `fromJs={count: 2}`, `toJs={"count":3}`, `handler={"message":"value=8"}` |
| `call-handler` | null, 5, `{"a":1}` and `"str"` with `ok:true`; the throwing handler `ok:false`; `alive=42` |
| `controller-parity` | `zoom=1.0>2.0>1.0`, `fullscreen=false/true/true`, archive bytes > 0, `reloadGets` grows, `post=POST a=1&b=2` |
| `close-loop` | `cycles=15/15 alive=42` |
| `hover-click` | `pixelIn` red, `pixelOut` grey, `leaves=1`, two clicks at their targets |
| `keepalive-focus` | `retained=10/10`; both rounds `before > a > b > after > b > a` |
| `headless-transfer` | `0:cycle-0:headless` through `9:cycle-9:headless`, `alive=42` |

Run it on its own, not in one `flutter test` call with another desktop
integration file: the second app launch can fail with "The log reader
stopped unexpectedly".

## After a run

- Pass: add the run (environment, numbers, log folder) to the record's
  evidence in `known-issues.md`, remove the issue from the
  [issue register](runtime-validation-pending.md#issue-register), and add a
  short entry to the [resolution log](issue-pr-resolution-log.md).
- Fail: move the issue back to the [open work plan](open-work-plan.md) with
  the failing environment.

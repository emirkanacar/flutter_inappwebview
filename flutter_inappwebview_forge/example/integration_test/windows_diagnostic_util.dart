// Shared helpers for the opt-in Windows runtime diagnostics
// (`windows_*_diagnostic_test.dart`).
//
// The Win32 calls let a test see what the plugin did to native windows:
// whether a WebView host window is hidden while the app is minimized
// (#2789), and how many plugin windows are left after teardown. They use
// only `dart:ffi`, so the example needs no extra dependency; every function
// returns an empty or false result on other platforms.

import 'dart:async';
import 'dart:ffi';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

/// Window class of an inline `InAppWebView` host window
/// (`CustomPlatformView::CLASS_NAME`).
const kInlineWebViewClass = 'CustomPlatformView';

/// Window class of a `HeadlessInAppWebView` host window.
const kHeadlessWebViewClass = 'HeadlessInAppWebView';

/// Window class of an `InAppBrowser` top-level window.
const kInAppBrowserClass = 'InAppBrowser';

const _gwlStyle = -16;
const _wsVisible = 0x10000000;
const _swMinimize = 6;
const _swRestore = 9;
const _wmClose = 0x0010;
const _swpNoMove = 0x0002;
const _swpNoZOrder = 0x0004;
const _swpNoActivate = 0x0010;

typedef _EnumProcNative = Int32 Function(IntPtr hwnd, IntPtr lParam);

final class _Win32 {
  _Win32._() {
    final user32 = DynamicLibrary.open('user32.dll');
    final kernel32 = DynamicLibrary.open('kernel32.dll');
    enumWindows = user32
        .lookupFunction<
          Int32 Function(Pointer<NativeFunction<_EnumProcNative>>, IntPtr),
          int Function(Pointer<NativeFunction<_EnumProcNative>>, int)
        >('EnumWindows');
    enumChildWindows = user32
        .lookupFunction<
          Int32 Function(
            IntPtr,
            Pointer<NativeFunction<_EnumProcNative>>,
            IntPtr,
          ),
          int Function(int, Pointer<NativeFunction<_EnumProcNative>>, int)
        >('EnumChildWindows');
    getWindowThreadProcessId = user32
        .lookupFunction<
          Uint32 Function(IntPtr, Pointer<Uint32>),
          int Function(int, Pointer<Uint32>)
        >('GetWindowThreadProcessId');
    getClassName = user32
        .lookupFunction<
          Int32 Function(IntPtr, Pointer<Uint16>, Int32),
          int Function(int, Pointer<Uint16>, int)
        >('GetClassNameW');
    getWindowLongPtr = user32
        .lookupFunction<IntPtr Function(IntPtr, Int32), int Function(int, int)>(
          'GetWindowLongPtrW',
        );
    getParent = user32
        .lookupFunction<IntPtr Function(IntPtr), int Function(int)>(
          'GetParent',
        );
    showWindow = user32
        .lookupFunction<Int32 Function(IntPtr, Int32), int Function(int, int)>(
          'ShowWindow',
        );
    isIconic = user32.lookupFunction<Int32 Function(IntPtr), int Function(int)>(
      'IsIconic',
    );
    postMessage = user32
        .lookupFunction<
          Int32 Function(IntPtr, Uint32, IntPtr, IntPtr),
          int Function(int, int, int, int)
        >('PostMessageW');
    setWindowPos = user32
        .lookupFunction<
          Int32 Function(IntPtr, IntPtr, Int32, Int32, Int32, Int32, Uint32),
          int Function(int, int, int, int, int, int, int)
        >('SetWindowPos');
    clientToScreen = user32
        .lookupFunction<
          Int32 Function(IntPtr, Pointer<Int32>),
          int Function(int, Pointer<Int32>)
        >('ClientToScreen');
    // POINT is 8 bytes, passed by value in one register on x64.
    windowFromPoint = user32
        .lookupFunction<IntPtr Function(Int64), int Function(int)>(
          'WindowFromPoint',
        );
    initializeTouchInjection = user32
        .lookupFunction<Int32 Function(Uint32, Uint32), int Function(int, int)>(
          'InitializeTouchInjection',
        );
    injectTouchInput = user32
        .lookupFunction<
          Int32 Function(Uint32, Pointer<Uint8>),
          int Function(int, Pointer<Uint8>)
        >('InjectTouchInput');
    getWindowRect = user32
        .lookupFunction<
          Int32 Function(IntPtr, Pointer<Int32>),
          int Function(int, Pointer<Int32>)
        >('GetWindowRect');
    isWindowVisible = user32
        .lookupFunction<Int32 Function(IntPtr), int Function(int)>(
          'IsWindowVisible',
        );
    keybdEvent = user32
        .lookupFunction<
          Void Function(Uint8, Uint8, Uint32, IntPtr),
          void Function(int, int, int, int)
        >('keybd_event');
    setCursorPos = user32
        .lookupFunction<Int32 Function(Int32, Int32), int Function(int, int)>(
          'SetCursorPos',
        );
    mouseEvent = user32
        .lookupFunction<
          Void Function(Uint32, Uint32, Uint32, Uint32, IntPtr),
          void Function(int, int, int, int, int)
        >('mouse_event');
    getDC = user32.lookupFunction<IntPtr Function(IntPtr), int Function(int)>(
      'GetDC',
    );
    releaseDC = user32
        .lookupFunction<Int32 Function(IntPtr, IntPtr), int Function(int, int)>(
          'ReleaseDC',
        );
    getPixel = DynamicLibrary.open('gdi32.dll')
        .lookupFunction<
          Uint32 Function(IntPtr, Int32, Int32),
          int Function(int, int, int)
        >('GetPixel');
    getLastError = kernel32.lookupFunction<Uint32 Function(), int Function()>(
      'GetLastError',
    );
    getCurrentProcessId = kernel32
        .lookupFunction<Uint32 Function(), int Function()>(
          'GetCurrentProcessId',
        );
    getProcessHeap = kernel32.lookupFunction<IntPtr Function(), int Function()>(
      'GetProcessHeap',
    );
    heapAlloc = kernel32
        .lookupFunction<
          Pointer<Void> Function(IntPtr, Uint32, IntPtr),
          Pointer<Void> Function(int, int, int)
        >('HeapAlloc');
    getGUIThreadInfo = user32
        .lookupFunction<
          Int32 Function(Uint32, Pointer<Uint8>),
          int Function(int, Pointer<Uint8>)
        >('GetGUIThreadInfo');
    heapFree = kernel32
        .lookupFunction<
          Int32 Function(IntPtr, Uint32, Pointer<Void>),
          int Function(int, int, Pointer<Void>)
        >('HeapFree');
  }

  static final instance = _Win32._();

  late final int Function(Pointer<NativeFunction<_EnumProcNative>>, int)
  enumWindows;
  late final int Function(int, Pointer<NativeFunction<_EnumProcNative>>, int)
  enumChildWindows;
  late final int Function(int, Pointer<Uint32>) getWindowThreadProcessId;
  late final int Function(int, Pointer<Uint16>, int) getClassName;
  late final int Function(int, int) getWindowLongPtr;
  late final int Function(int) getParent;
  late final int Function(int, int) showWindow;
  late final int Function(int) isIconic;
  late final int Function(int, int, int, int) postMessage;
  late final int Function(int, int, int, int, int, int, int) setWindowPos;
  late final int Function(int, Pointer<Int32>) clientToScreen;
  late final int Function(int) windowFromPoint;
  late final int Function(int, int) initializeTouchInjection;
  late final int Function(int, Pointer<Uint8>) injectTouchInput;
  late final int Function(int, Pointer<Int32>) getWindowRect;
  late final int Function(int) isWindowVisible;
  late final void Function(int, int, int, int) keybdEvent;
  late final int Function(int, int) setCursorPos;
  late final void Function(int, int, int, int, int) mouseEvent;
  late final int Function(int) getDC;
  late final int Function(int, int) releaseDC;
  late final int Function(int, int, int) getPixel;
  late final int Function(int, Pointer<Uint8>) getGUIThreadInfo;
  late final int Function() getLastError;
  late final int Function() getCurrentProcessId;
  late final int Function() getProcessHeap;
  late final Pointer<Void> Function(int, int, int) heapAlloc;
  late final int Function(int, int, Pointer<Void>) heapFree;

  Pointer<T> alloc<T extends NativeType>(int bytes) {
    final p = heapAlloc(getProcessHeap(), 0x8 /* HEAP_ZERO_MEMORY */, bytes);
    if (p == nullptr) throw StateError('HeapAlloc($bytes) failed');
    return p.cast();
  }

  void free(Pointer p) => heapFree(getProcessHeap(), 0, p.cast());
}

/// A native window seen by the diagnostics.
@immutable
class Win32Window {
  const Win32Window(this.hwnd, this.className, {required this.visibleStyle});

  final int hwnd;
  final String className;

  /// `WS_VISIBLE` of this window itself, ignoring its ancestors, so a hidden
  /// child of a minimized window reads `false` and a shown one `true`.
  final bool visibleStyle;

  @override
  String toString() =>
      '$className(0x${hwnd.toRadixString(16)}, '
      '${visibleStyle ? 'visible' : 'hidden'})';
}

String _className(_Win32 w, int hwnd) {
  final buffer = w.alloc<Uint16>(512);
  try {
    final length = w.getClassName(hwnd, buffer, 256);
    return String.fromCharCodes(buffer.asTypedList(length));
  } finally {
    w.free(buffer);
  }
}

Win32Window _describe(_Win32 w, int hwnd) => Win32Window(
  hwnd,
  _className(w, hwnd),
  visibleStyle: w.getWindowLongPtr(hwnd, _gwlStyle) & _wsVisible != 0,
);

List<int> _enumerate(
  void Function(Pointer<NativeFunction<_EnumProcNative>>) run,
) {
  final found = <int>[];
  final callback = NativeCallable<_EnumProcNative>.isolateLocal((
    int hwnd,
    int _,
  ) {
    found.add(hwnd);
    return 1;
  }, exceptionalReturn: 0);
  try {
    run(callback.nativeFunction);
  } finally {
    callback.close();
  }
  return found;
}

/// Top-level windows of this process.
List<Win32Window> processTopLevelWindows() {
  if (!Platform.isWindows) return const [];
  final w = _Win32.instance;
  final pid = w.getCurrentProcessId();
  final pidOut = w.alloc<Uint32>(4);
  try {
    return [
      for (final hwnd in _enumerate((cb) => w.enumWindows(cb, 0)))
        if (w.getWindowThreadProcessId(hwnd, pidOut) != 0 &&
            pidOut.value == pid)
          _describe(w, hwnd),
    ];
  } finally {
    w.free(pidOut);
  }
}

/// The Flutter runner window (`FLUTTER_RUNNER_WIN32_WINDOW`), or null.
Win32Window? flutterRunnerWindow() {
  for (final window in processTopLevelWindows()) {
    if (window.className == 'FLUTTER_RUNNER_WIN32_WINDOW') return window;
  }
  return null;
}

/// All descendants of [parent] (recursively, as `EnumChildWindows` does).
List<Win32Window> childWindows(int parent) {
  if (!Platform.isWindows) return const [];
  final w = _Win32.instance;
  return [
    for (final hwnd in _enumerate((cb) => w.enumChildWindows(parent, cb, 0)))
      _describe(w, hwnd),
  ];
}

/// Plugin host windows of [className] in this process.
///
/// The inline host is created by `CreateWindowEx` without `WS_CHILD`, with
/// the Flutter view as its owner, so it is a top-level owned window that
/// `EnumChildWindows` on the runner does not list. Search both the top-level
/// windows of the process and the runner's descendants.
List<Win32Window> pluginHostWindows(String className) {
  final runner = flutterRunnerWindow();
  final byHwnd = <int, Win32Window>{
    for (final window in processWindowsOfClass(className)) window.hwnd: window,
    if (runner != null)
      for (final window in childWindows(runner.hwnd))
        if (window.className == className) window.hwnd: window,
  };
  return byHwnd.values.toList();
}

/// Top-level windows of this process with [className].
List<Win32Window> processWindowsOfClass(String className) =>
    processTopLevelWindows()
        .where((window) => window.className == className)
        .toList();

/// Screen position (physical pixels) of the top-left of [hwnd]'s client area.
({int x, int y}) clientOrigin(int hwnd) {
  final w = _Win32.instance;
  final point = w.alloc<Int32>(8);
  try {
    if (w.clientToScreen(hwnd, point) == 0) {
      throw StateError('ClientToScreen failed');
    }
    return (x: point[0], y: point[1]);
  } finally {
    w.free(point);
  }
}

/// The window that would receive a mouse click at the screen point
/// ([x], [y]) in physical pixels, as `WindowFromPoint` resolves it (hidden,
/// disabled and minimized windows are skipped), and whether it belongs to
/// this process.
({int hwnd, bool ownProcess}) windowAtPoint(int x, int y) {
  final w = _Win32.instance;
  final hwnd = w.windowFromPoint((x & 0xffffffff) | (y << 32));
  if (hwnd == 0) return (hwnd: 0, ownProcess: false);
  final pidOut = w.alloc<Uint32>(4);
  try {
    final ownProcess =
        w.getWindowThreadProcessId(hwnd, pidOut) != 0 &&
        pidOut.value == w.getCurrentProcessId();
    return (hwnd: hwnd, ownProcess: ownProcess);
  } finally {
    w.free(pidOut);
  }
}

/// Phases of an injected touch contact.
enum TouchPhase { down, move, up }

const _pointerFlagInRange = 0x2;
const _pointerFlagInContact = 0x4;
const _pointerFlagDown = 0x10000;
const _pointerFlagUpdate = 0x20000;
const _pointerFlagUp = 0x40000;
var _touchInjectionReady = false;

/// Sends one real Windows touch event (`InjectTouchInput`) at the screen
/// point ([x], [y]) in physical pixels. The OS delivers it to the window
/// under the point as `WM_POINTER` input, the same path as a touch screen.
/// Throws with the Win32 error if the injection is refused.
void injectTouch(TouchPhase phase, int x, int y) {
  final w = _Win32.instance;
  if (!_touchInjectionReady) {
    // One contact, TOUCH_FEEDBACK_NONE.
    if (w.initializeTouchInjection(1, 0x3) == 0) {
      throw StateError('InitializeTouchInjection failed: ${w.getLastError()}');
    }
    _touchInjectionReady = true;
  }
  // POINTER_TOUCH_INFO on x64: POINTER_INFO (96 bytes), touchFlags,
  // touchMask, rcContact, rcContactRaw, orientation, pressure: 144 bytes.
  final info = w.alloc<Uint8>(144);
  try {
    final data = info.cast<Uint32>();
    data[0] = 2; // pointerType = PT_TOUCH
    data[1] = 0; // pointerId
    data[3] = switch (phase) {
      TouchPhase.down =>
        _pointerFlagDown | _pointerFlagInRange | _pointerFlagInContact,
      TouchPhase.move =>
        _pointerFlagUpdate | _pointerFlagInRange | _pointerFlagInContact,
      TouchPhase.up => _pointerFlagUp,
    };
    final location = (info + 32).cast<Int32>(); // ptPixelLocation
    location[0] = x;
    location[1] = y;
    if (w.injectTouchInput(1, info) == 0) {
      throw StateError('InjectTouchInput($phase) failed: ${w.getLastError()}');
    }
  } finally {
    w.free(info);
  }
}

/// Kills the WebView2 renderer processes of this app: `msedgewebview2.exe`
/// with `--type=renderer` whose parent is a WebView2 browser process started
/// by this process. Returns the killed process IDs.
Future<List<int>> killWebViewRenderers() async {
  if (!Platform.isWindows) return const [];
  final script =
      '\$all = Get-CimInstance Win32_Process -Filter "Name=\'msedgewebview2.exe\'"; '
      '\$browsers = @(\$all | Where-Object { \$_.ParentProcessId -eq $pid } | '
      'ForEach-Object { \$_.ProcessId }); '
      '\$all | Where-Object { \$browsers -contains \$_.ParentProcessId -and '
      '\$_.CommandLine -like "*--type=renderer*" } | ForEach-Object { '
      'Stop-Process -Id \$_.ProcessId -Force; \$_.ProcessId }';
  final result = await Process.run('powershell', [
    '-NoProfile',
    '-NonInteractive',
    '-Command',
    script,
  ]);
  return [
    for (final line in (result.stdout as String).split('\n'))
      if (int.tryParse(line.trim()) case final id?) id,
  ];
}

bool isMinimized(int hwnd) =>
    Platform.isWindows && _Win32.instance.isIconic(hwnd) != 0;

void minimizeWindow(int hwnd) => _Win32.instance.showWindow(hwnd, _swMinimize);

void restoreWindow(int hwnd) => _Win32.instance.showWindow(hwnd, _swRestore);

/// Asks [hwnd] to close the way the title-bar button does.
void postClose(int hwnd) => _Win32.instance.postMessage(hwnd, _wmClose, 0, 0);

/// Resizes a top-level window without moving or activating it.
void resizeWindow(int hwnd, int width, int height) =>
    _Win32.instance.setWindowPos(
      hwnd,
      0,
      0,
      0,
      width,
      height,
      _swpNoMove | _swpNoZOrder | _swpNoActivate,
    );

/// Pumps real frames until [done] or [timeout]; returns whether [done].
Future<bool> pumpUntil(
  WidgetTester tester,
  FutureOr<bool> Function() done, {
  Duration timeout = const Duration(seconds: 20),
  Duration step = const Duration(milliseconds: 100),
}) async {
  final end = DateTime.now().add(timeout);
  while (DateTime.now().isBefore(end)) {
    if (await done()) return true;
    await tester.pump(step);
  }
  return await done();
}

/// One `WINDOWS_DIAG <tag> key=value ...` line, the format the runner script
/// collects from the test log.
void diag(String tag, [Map<String, Object?> fields = const {}]) {
  final buffer = StringBuffer('WINDOWS_DIAG $tag');
  fields.forEach((key, value) => buffer.write(' $key=$value'));
  debugPrint(buffer.toString());
}

/// Colour of the screen pixel at ([x], [y]) in physical pixels, as
/// `(r, g, b)` read from the desktop DC (what the user sees, after DWM
/// composition).
({int r, int g, int b}) screenPixel(int x, int y) {
  final w = _Win32.instance;
  final dc = w.getDC(0);
  try {
    final colorRef = w.getPixel(dc, x, y);
    return (
      r: colorRef & 0xff,
      g: (colorRef >> 8) & 0xff,
      b: (colorRef >> 16) & 0xff,
    );
  } finally {
    w.releaseDC(0, dc);
  }
}

const _mouseLeftDown = 0x0002;
const _mouseLeftUp = 0x0004;

/// Moves the real cursor to ([x], [y]) in physical screen pixels.
void moveMouse(int x, int y) => _Win32.instance.setCursorPos(x, y);

/// A real left click (`mouse_event`) at ([x], [y]) in physical screen
/// pixels: the OS delivers it to the window under the point, as a user's
/// click would be.
Future<void> clickMouse(int x, int y) async {
  final w = _Win32.instance;
  w.setCursorPos(x, y);
  await Future<void>.delayed(const Duration(milliseconds: 50));
  w.mouseEvent(_mouseLeftDown, 0, 0, 0, 0);
  await Future<void>.delayed(const Duration(milliseconds: 80));
  w.mouseEvent(_mouseLeftUp, 0, 0, 0, 0);
}

/// Screen rectangles (physical pixels) of the visible top-level windows of
/// other processes, such as WebView2's `<select>` and context-menu popups.
/// Only Chromium windows (`Chrome_WidgetWin_*`) count, so a notification or
/// another application's window opening during a check is not taken for a
/// popup.
List<({int left, int top, int right, int bottom})> foreignVisibleWindowRects() {
  if (!Platform.isWindows) return const [];
  final w = _Win32.instance;
  final pid = w.getCurrentProcessId();
  final pidOut = w.alloc<Uint32>(4);
  final rect = w.alloc<Int32>(16);
  try {
    return [
      for (final hwnd in _enumerate((cb) => w.enumWindows(cb, 0)))
        if (w.isWindowVisible(hwnd) != 0 &&
            w.getWindowThreadProcessId(hwnd, pidOut) != 0 &&
            pidOut.value != pid &&
            _className(w, hwnd).startsWith('Chrome_WidgetWin') &&
            w.getWindowRect(hwnd, rect) != 0)
          (left: rect[0], top: rect[1], right: rect[2], bottom: rect[3]),
    ];
  } finally {
    w.free(rect);
    w.free(pidOut);
  }
}

/// Types [text] (letters and digits only) with real key presses
/// (`keybd_event`), delivered to the window that has keyboard focus.
Future<void> typeKeys(String text) async {
  final w = _Win32.instance;
  for (final unit in text.toUpperCase().codeUnits) {
    w.keybdEvent(unit, 0, 0, 0);
    await Future<void>.delayed(const Duration(milliseconds: 30));
    w.keybdEvent(unit, 0, 0x0002 /* KEYEVENTF_KEYUP */, 0);
    await Future<void>.delayed(const Duration(milliseconds: 30));
  }
}

const _mouseRightDown = 0x0008;
const _mouseRightUp = 0x0010;

/// A real right click at ([x], [y]) in physical screen pixels.
Future<void> rightClickMouse(int x, int y) async {
  final w = _Win32.instance;
  w.setCursorPos(x, y);
  await Future<void>.delayed(const Duration(milliseconds: 50));
  w.mouseEvent(_mouseRightDown, 0, 0, 0, 0);
  await Future<void>.delayed(const Duration(milliseconds: 80));
  w.mouseEvent(_mouseRightUp, 0, 0, 0, 0);
}

/// Virtual-key codes used by the diagnostics.
abstract final class VirtualKey {
  static const tab = 0x09;
  static const enter = 0x0D;
  static const shift = 0x10;
  static const escape = 0x1B;
  static const down = 0x28;
}

/// Presses and releases [vk] with real key events, holding Shift when
/// [shift].
Future<void> pressKey(int vk, {bool shift = false}) async {
  final w = _Win32.instance;
  if (shift) w.keybdEvent(VirtualKey.shift, 0, 0, 0);
  w.keybdEvent(vk, 0, 0, 0);
  await Future<void>.delayed(const Duration(milliseconds: 40));
  w.keybdEvent(vk, 0, 0x0002, 0);
  if (shift) w.keybdEvent(VirtualKey.shift, 0, 0x0002, 0);
  await Future<void>.delayed(const Duration(milliseconds: 40));
}

Future<List<int>> _webViewProcesses({required bool renderers}) async {
  if (!Platform.isWindows) return const [];
  final filter = renderers
      ? '\$browsers -contains \$_.ParentProcessId -and '
            '\$_.CommandLine -like "*--type=renderer*"'
      : '\$_.ParentProcessId -eq $pid';
  final script =
      '\$all = Get-CimInstance Win32_Process -Filter "Name=\'msedgewebview2.exe\'"; '
      '\$browsers = @(\$all | Where-Object { \$_.ParentProcessId -eq $pid } | '
      'ForEach-Object { \$_.ProcessId }); '
      '\$all | Where-Object { $filter } | ForEach-Object { \$_.ProcessId }';
  final result = await Process.run('powershell', [
    '-NoProfile',
    '-NonInteractive',
    '-Command',
    script,
  ]);
  return [
    for (final line in (result.stdout as String).split('\n'))
      if (int.tryParse(line.trim()) case final id?) id,
  ];
}

/// Process IDs of this app's WebView2 renderer processes.
Future<List<int>> webViewRendererPids() => _webViewProcesses(renderers: true);

/// Kills this app's WebView2 browser processes (every WebView of the
/// environment fails with `BROWSER_PROCESS_EXITED`). Returns their IDs.
Future<List<int>> killWebViewBrowsers() async {
  final ids = await _webViewProcesses(renderers: false);
  for (final id in ids) {
    Process.killPid(id);
  }
  return ids;
}

/// The class of the window that has keyboard focus in the foreground thread,
/// or `null` when none does.
String? focusedWindowClass() {
  final w = _Win32.instance;
  // GUITHREADINFO (x64): cbSize, flags, hwndActive at 8, hwndFocus at 16.
  final info = w.alloc<Uint8>(72);
  try {
    info.cast<Uint32>().value = 72;
    if (w.getGUIThreadInfo(0, info) == 0) return null;
    final focus = Pointer<IntPtr>.fromAddress(info.address + 16).value;
    return focus == 0 ? null : _className(w, focus);
  } finally {
    w.free(info);
  }
}

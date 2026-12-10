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

/// Plugin host windows of [className] under the runner window.
List<Win32Window> pluginChildWindows(String className) {
  final runner = flutterRunnerWindow();
  if (runner == null) return const [];
  return childWindows(
    runner.hwnd,
  ).where((window) => window.className == className).toList();
}

/// Top-level windows of this process with [className].
List<Win32Window> processWindowsOfClass(String className) =>
    processTopLevelWindows()
        .where((window) => window.className == className)
        .toList();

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

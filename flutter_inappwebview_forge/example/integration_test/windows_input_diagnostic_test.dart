import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_inappwebview_forge/flutter_inappwebview_forge.dart';
import 'package:integration_test/integration_test.dart';

import 'windows_diagnostic_util.dart';

// Opt-in Windows/WebView2 checks for the focus, transparency and mouse-input
// records, with real OS input and the composited screen:
//
// - #2735: transparentBackground shows the Flutter content behind the
//   WebView, at creation and after setSettings in both directions.
// - #2642: a real mouse click selects an item of an in-page dropdown menu
//   (Google Sheets style: opens on mousedown) and an autocomplete option
//   (MUI style: closes on input blur).
// - #2577: evaluateJavascript can focus an input, fill it and click a
//   button, before the user has clicked the WebView.
//
// The window must stay in front and unobstructed while it runs.
//
//   fvm flutter test integration_test/windows_input_diagnostic_test.dart \
//     -d windows --dart-define=RUN_WINDOWS_DIAGNOSTICS=true

const _run = bool.fromEnvironment('RUN_WINDOWS_DIAGNOSTICS');
final _skip = !_run || !Platform.isWindows;
const _timeout = Timeout(Duration(minutes: 5));
const _red = Color(0xFFFF0000);

Future<void> _mount(WidgetTester tester, Widget webView) => tester.pumpWidget(
  MaterialApp(
    home: Scaffold(
      body: Center(
        child: Container(
          key: const ValueKey('backdrop'),
          width: 700,
          height: 500,
          color: _red,
          alignment: Alignment.center,
          child: SizedBox(width: 600, height: 400, child: webView),
        ),
      ),
    ),
  ),
);

Future<void> _unmount(WidgetTester tester) async {
  await tester.pumpWidget(const MaterialApp(home: SizedBox()));
  await tester.pump(const Duration(milliseconds: 300));
}

/// Screen point (physical pixels) of the CSS point ([x], [y]) of the
/// WebView, assuming zoom 1.
({int x, int y}) _screenPoint(
  WidgetTester tester,
  int runner,
  double x,
  double y,
) {
  final rect = tester.getRect(find.byType(InAppWebView));
  final ratio = tester.view.devicePixelRatio;
  final origin = clientOrigin(runner);
  return (
    x: origin.x + ((rect.left + x) * ratio).round(),
    y: origin.y + ((rect.top + y) * ratio).round(),
  );
}

bool _isRed(({int r, int g, int b}) c) => c.r > 200 && c.g < 80 && c.b < 80;

Future<InAppWebViewController> _load(
  WidgetTester tester,
  String page, {
  InAppWebViewSettings? settings,
}) async {
  final loaded = Completer<InAppWebViewController>();
  await _mount(
    tester,
    InAppWebView(
      key: UniqueKey(),
      initialSettings: settings,
      initialData: InAppWebViewInitialData(data: page),
      onLoadStop: (c, url) {
        if (!loaded.isCompleted) loaded.complete(c);
      },
    ),
  );
  expect(
    await pumpUntil(tester, () => loaded.isCompleted),
    isTrue,
    reason: 'page never loaded',
  );
  // Let the capture texture show the first frames.
  await tester.pump(const Duration(milliseconds: 800));
  return loaded.future;
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'Windows #2735 transparentBackground',
    (tester) async {
      final runner = flutterRunnerWindow();
      expect(runner, isNotNull, reason: 'Flutter runner window not found');
      const page =
          '<html><body style="margin:0"><p style="margin:300px 0 0 300px">'
          'x</p></body></html>';

      Future<Map<String, Object?>> sample() async {
        await tester.pump(const Duration(milliseconds: 800));
        final inside = _screenPoint(tester, runner!.hwnd, 40, 40);
        final backdrop = _screenPoint(tester, runner.hwnd, -20, -20);
        final c = screenPixel(inside.x, inside.y);
        final control = screenPixel(backdrop.x, backdrop.y);
        return {
          'controlRed': _isRed(control),
          'red': _isRed(c),
          'rgb': '${c.r},${c.g},${c.b}',
        };
      }

      final transparent = await _load(
        tester,
        page,
        settings: InAppWebViewSettings(transparentBackground: true),
      );
      final initialTrue = await sample();
      await transparent.setSettings(
        settings: InAppWebViewSettings(transparentBackground: false),
      );
      final setFalse = await sample();
      await transparent.setSettings(
        settings: InAppWebViewSettings(transparentBackground: true),
      );
      final setTrue = await sample();
      await _unmount(tester);

      await _load(
        tester,
        page,
        settings: InAppWebViewSettings(transparentBackground: false),
      );
      final initialFalse = await sample();
      await _unmount(tester);

      diag('transparent', {
        'initialTrue': jsonEncode(initialTrue),
        'setFalse': jsonEncode(setFalse),
        'setTrue': jsonEncode(setTrue),
        'initialFalse': jsonEncode(initialFalse),
      });
      for (final s in [initialTrue, setFalse, setTrue, initialFalse]) {
        expect(
          s['controlRed'],
          isTrue,
          reason: 'backdrop not visible on screen; window obstructed? $s',
        );
      }
      expect(initialTrue['red'], isTrue, reason: 'initial true: $initialTrue');
      // Opaque: the page background (white, or dark with a dark system
      // theme), not the red backdrop.
      expect(setFalse['red'], isFalse, reason: 'set false: $setFalse');
      expect(setTrue['red'], isTrue, reason: 'set true: $setTrue');
      expect(
        initialFalse['red'],
        isFalse,
        reason: 'initial false: $initialFalse',
      );
    },
    skip: _skip,
    timeout: _timeout,
  );

  testWidgets(
    'Windows #2642 dropdown menus with a real mouse',
    (tester) async {
      // Real mouse input reaches the WebView through Flutter pointer events;
      // the test binding drops device events unless told to pass them on.
      final binding = IntegrationTestWidgetsFlutterBinding.instance;
      // Reset in the body: flutter_test checks it before tear-downs run.
      try {
        binding.shouldPropagateDevicePointerEvents = true;
        final runner = flutterRunnerWindow();
        expect(runner, isNotNull, reason: 'Flutter runner window not found');
        const page = '''
<html><head><style>
body{margin:0;font:16px sans-serif}
#btn{position:absolute;left:20px;top:20px;width:120px;height:40px}
#menu{position:absolute;left:20px;top:70px;width:200px;display:none;background:#eee}
.item{height:40px;line-height:40px;padding-left:8px}
.item:hover{background:#ccc}
#inp{position:absolute;left:300px;top:20px;width:200px;height:30px}
#list{position:absolute;left:300px;top:60px;width:200px;display:none;margin:0;padding:0;background:#eee}
#opt{height:40px;line-height:40px;list-style:none}
</style></head><body>
<button id="btn">Borders</button>
<div id="menu"><div class="item" id="all">All borders</div><div class="item">Inner</div></div>
<input id="inp">
<ul id="list"><li id="opt">Option 1</li></ul>
<script>
window.log = [];
window.addEventListener('blur', () => log.push('win-blur'));
window.addEventListener('focus', () => log.push('win-focus'));
document.addEventListener('mouseup', e => log.push('up:' + (e.target.id || e.target.tagName)), true);
document.addEventListener('mousedown', e => log.push('down:' + (e.target.id || e.target.tagName) + '@' + e.clientX + ',' + e.clientY + '/' + window.devicePixelRatio), true);
btn.addEventListener('mousedown', e => { log.push('btn-down'); menu.style.display = 'block'; e.preventDefault(); });
document.addEventListener('mousedown', e => {
  if (!menu.contains(e.target) && e.target !== btn) menu.style.display = 'none';
}, true);
all.addEventListener('mousedown', () => log.push('all-down'));
all.addEventListener('mouseup', () => log.push('all-up'));
all.addEventListener('click', () => { log.push('all-click'); menu.style.display = 'none'; });
inp.addEventListener('focus', () => { log.push('inp-focus'); list.style.display = 'block'; });
inp.addEventListener('blur', () => { log.push('inp-blur'); list.style.display = 'none'; });
list.addEventListener('mousedown', e => e.preventDefault());
opt.addEventListener('click', () => { log.push('opt-click'); inp.value = 'Option 1'; });
</script></body></html>''';
        final controller = await _load(tester, page);

        Future<void> click(double x, double y) async {
          final p = _screenPoint(tester, runner!.hwnd, x, y);
          await clickMouse(p.x, p.y);
          await tester.pump(const Duration(milliseconds: 400));
        }

        await click(80, 40); // Borders
        await click(100, 90); // All borders
        await click(400, 35); // input
        await click(400, 80); // Option 1
        final log =
            (jsonDecode(
                      (await controller.evaluateJavascript(
                            source: 'JSON.stringify(log)',
                          ))
                          as String,
                    )
                    as List)
                .cast<String>();
        final value = await controller.evaluateJavascript(source: 'inp.value');
        await _unmount(tester);

        diag('dropdown', {'log': log.join(','), 'value': value});
        expect(
          log,
          contains('all-click'),
          reason: 'menu item click lost: $log',
        );
        expect(log, contains('opt-click'), reason: 'option click lost: $log');
        expect(value, 'Option 1');
        final optAt = log.indexOf('opt-click');
        expect(
          log.sublist(log.indexOf('inp-focus'), optAt),
          isNot(contains('inp-blur')),
          reason: 'input lost focus before the option click: $log',
        );
        // Each click left the page and came back (window blur/focus) while the
        // WebView host was a separate top-level window.
        expect(
          log.where((e) => e == 'win-blur'),
          isEmpty,
          reason: 'page lost window focus during clicks: $log',
        );
      } finally {
        binding.shouldPropagateDevicePointerEvents = false;
      }
    },
    skip: _skip,
    timeout: _timeout,
  );

  testWidgets(
    'Windows #2642 select popup opens at the element',
    (tester) async {
      final binding = IntegrationTestWidgetsFlutterBinding.instance;
      // Reset in the body: flutter_test checks it before tear-downs run.
      try {
        binding.shouldPropagateDevicePointerEvents = true;
        final runner = flutterRunnerWindow();
        expect(runner, isNotNull, reason: 'Flutter runner window not found');
        const page = '''
<html><body style="margin:0">
<select id="s" style="position:absolute;left:40px;top:150px;width:200px;height:30px">
<option>one</option><option>two</option><option>three</option>
</select></body></html>''';
        await _load(tester, page);
        final before = foreignVisibleWindowRects().toSet();
        final topLeft = _screenPoint(tester, runner!.hwnd, 40, 150);
        final bottom = _screenPoint(tester, runner.hwnd, 40, 180).y;
        final center = _screenPoint(tester, runner.hwnd, 140, 165);
        await clickMouse(center.x, center.y);
        await tester.pump(const Duration(milliseconds: 800));
        final popups = foreignVisibleWindowRects().toSet().difference(before);
        // Close the popup by clicking outside it, in the page.
        final away = _screenPoint(tester, runner.hwnd, 500, 350);
        await clickMouse(away.x, away.y);
        await tester.pump(const Duration(milliseconds: 300));
        await _unmount(tester);

        diag('select', {
          'element': '${topLeft.x},${topLeft.y}-$bottom',
          'popups': popups
              .map((r) => '${r.left},${r.top},${r.right},${r.bottom}')
              .join(';'),
        });
        final ratio = tester.view.devicePixelRatio;
        final slack = (40 * ratio).round();
        expect(
          popups.any(
            (r) =>
                (r.left - topLeft.x).abs() <= slack &&
                (r.top - bottom).abs() <= slack,
          ),
          isTrue,
          reason: 'no popup below the select at ${topLeft.x},$bottom: $popups',
        );
      } finally {
        binding.shouldPropagateDevicePointerEvents = false;
      }
    },
    skip: _skip,
    timeout: _timeout,
  );

  testWidgets(
    'Windows #2642 keyboard follows clicks between Flutter and the page',
    (tester) async {
      final binding = IntegrationTestWidgetsFlutterBinding.instance;
      // Reset in the body: flutter_test checks it before tear-downs run.
      try {
        binding.shouldPropagateDevicePointerEvents = true;
        final runner = flutterRunnerWindow();
        expect(runner, isNotNull, reason: 'Flutter runner window not found');
        final text = TextEditingController();
        addTearDown(text.dispose);
        final loaded = Completer<InAppWebViewController>();
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Column(
                children: [
                  SizedBox(
                    width: 600,
                    child: TextField(
                      key: const ValueKey('tf'),
                      controller: text,
                    ),
                  ),
                  SizedBox(
                    width: 600,
                    height: 300,
                    child: InAppWebView(
                      initialData: InAppWebViewInitialData(
                        data:
                            '<html><body style="margin:0"><input id="i" '
                            'style="position:absolute;left:10px;top:10px;'
                            'width:200px;height:30px"></body></html>',
                      ),
                      onLoadStop: (c, url) {
                        if (!loaded.isCompleted) loaded.complete(c);
                      },
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
        expect(await pumpUntil(tester, () => loaded.isCompleted), isTrue);
        final controller = await loaded.future;
        await tester.pump(const Duration(milliseconds: 500));

        final ratio = tester.view.devicePixelRatio;
        final origin = clientOrigin(runner!.hwnd);
        final field = tester.getRect(find.byKey(const ValueKey('tf'))).center;
        final fieldPoint = (
          x: origin.x + (field.dx * ratio).round(),
          y: origin.y + (field.dy * ratio).round(),
        );
        final input = _screenPoint(tester, runner.hwnd, 100, 25);

        Future<void> typeAt(({int x, int y}) p, String keys) async {
          await clickMouse(p.x, p.y);
          await tester.pump(const Duration(milliseconds: 400));
          await typeKeys(keys);
          await tester.pump(const Duration(milliseconds: 400));
        }

        Future<String> pageValue() async =>
            '${await controller.evaluateJavascript(source: 'i.value')}';

        await typeAt(fieldPoint, 'ab');
        final step1 = (flutter: text.text, page: await pageValue());
        await typeAt(input, 'cd');
        final step2 = (flutter: text.text, page: await pageValue());
        await typeAt(fieldPoint, 'ef');
        final step3 = (flutter: text.text, page: await pageValue());
        await typeAt(input, 'gh');
        final step4 = (flutter: text.text, page: await pageValue());
        await _unmount(tester);

        diag('keyboard', {
          'step1': step1,
          'step2': step2,
          'step3': step3,
          'step4': step4,
        });
        expect(step1, (flutter: 'ab', page: ''));
        expect(step2, (flutter: 'ab', page: 'cd'));
        expect(step3, (flutter: 'abef', page: 'cd'));
        expect(step4, (flutter: 'abef', page: 'cdgh'));
      } finally {
        binding.shouldPropagateDevicePointerEvents = false;
      }
    },
    skip: _skip,
    timeout: _timeout,
  );
  testWidgets(
    'Windows #2577 evaluateJavascript focus, fill and click',
    (tester) async {
      const page = '''
<html><body>
<form id="f" onsubmit="window.submitted = txt_amount.value; return false;">
<input id="txt_amount" required>
<button type="submit" disabled>Continue</button>
</form>
<script>
window.focusEvents = 0;
window.submitted = null;
txt_amount.addEventListener('focus', () => window.focusEvents++);
</script></body></html>''';
      final controller = await _load(tester, page);

      // Focus by code before the user clicked the WebView.
      final focus =
          jsonDecode(
                (await controller.evaluateJavascript(
                      source: '''
txt_amount.focus();
JSON.stringify({
  active: document.activeElement.id,
  hasFocus: document.hasFocus(),
  focusEvents: window.focusEvents,
});''',
                    ))
                    as String,
              )
              as Map<String, Object?>;

      // The reporter's script: fill, dispatch a synthetic focus event, enable
      // and click the submit button.
      await controller.evaluateJavascript(
        source: '''
var amount = document.getElementById('txt_amount');
amount.value = 100;
var button = document.querySelector('button');
button.disabled = false;
amount.addEventListener('focus', function () { amount.value = 100; });
setTimeout(function () {
  amount.removeAttribute('required');
  amount.dispatchEvent(new MouseEvent('focus', {bubbles: true, cancelable: true, view: window}));
  button.focus();
  button.click();
}, 300);''',
      );
      await tester.pump(const Duration(milliseconds: 800));
      final submitted = await controller.evaluateJavascript(
        source: 'window.submitted',
      );
      await _unmount(tester);

      diag('focus', {'focus': jsonEncode(focus), 'submitted': submitted});
      expect(focus['active'], 'txt_amount', reason: '$focus');
      expect(submitted, '100');
    },
    skip: _skip,
    timeout: _timeout,
  );
}

import 'package:flutter_inappwebview_forge_platform_interface/flutter_inappwebview_forge_platform_interface.dart';
import 'package:flutter_inappwebview_forge_web/web/user_script_params.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  // The headless `run` call delivers user scripts as a List of maps. A raw
  // list must never reach the typed `initialUserScripts` field (dart2wasm
  // rejects it, and dart2js would hand maps to the user content controller).
  test('Headless initialUserScripts maps decode to UserScript', () {
    final script = UserScript(
      source: 'window.__forge = 1;',
      injectionTime: UserScriptInjectionTime.AT_DOCUMENT_START,
    );
    final decoded = decodeInitialUserScripts(<dynamic>[
      script.toMap(),
      'not a map',
    ]);
    expect(decoded, hasLength(1));
    expect(decoded!.single, isA<UserScript>());
    expect(decoded.single.source, 'window.__forge = 1;');
    expect(
      decoded.single.injectionTime,
      UserScriptInjectionTime.AT_DOCUMENT_START,
    );
  });

  test('Empty and missing headless user scripts are handled', () {
    expect(decodeInitialUserScripts(<dynamic>[]), isEmpty);
    expect(decodeInitialUserScripts(null), isNull);
  });
}

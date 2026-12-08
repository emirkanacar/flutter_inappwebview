import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

// Regression for upstream PR #2575 (crash reports in #2840): the MSVC 17.10
// STL made the std::mutex constructor constexpr. A plugin built with that
// toolset and loaded next to an older MSVCP140.dll (an app-local copy or a
// stale VC++ redistributable) crashes with an access violation in
// MSVCP140.dll the first time it locks a mutex, which happens while a
// WebView is created. Microsoft's documented workaround is to build with
// _DISABLE_CONSTEXPR_MUTEX_CONSTRUCTOR.

File _sourceFile(String relativePath) {
  final candidates = [
    File(relativePath),
    File('flutter_inappwebview_forge_windows/$relativePath'),
  ];
  return candidates.firstWhere((file) => file.existsSync());
}

void main() {
  test('the plugin target builds with the non-constexpr mutex constructor', () {
    final cmake = _sourceFile('windows/CMakeLists.txt').readAsStringSync();
    final definitions = RegExp(
      r'target_compile_definitions\(\$\{PLUGIN_NAME\}\s+PRIVATE([^)]*)\)',
    ).allMatches(cmake).map((match) => match.group(1)!).join(' ');

    expect(definitions, contains('FLUTTER_PLUGIN_IMPL'));
    expect(definitions, contains('_DISABLE_CONSTEXPR_MUTEX_CONSTRUCTOR'));
  });

  test('no mutex needs constant initialization', () {
    // With the macro the std::mutex constructor is no longer constexpr, so a
    // constinit or constexpr mutex would stop compiling.
    for (final entity in Directory(
      _sourceFile('windows/CMakeLists.txt').parent.path,
    ).listSync(recursive: true).whereType<File>()) {
      final path = entity.path.replaceAll('\\', '/');
      if (!(path.endsWith('.h') ||
          path.endsWith('.cpp') ||
          path.endsWith('.cc'))) {
        continue;
      }
      final source = entity.readAsStringSync();
      expect(
        RegExp(r'(constinit|constexpr)\s+(static\s+)?std::\w*mutex')
            .hasMatch(source),
        isFalse,
        reason: path,
      );
    }
  });
}

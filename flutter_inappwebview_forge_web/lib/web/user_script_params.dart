import 'dart:collection';

import 'package:flutter_inappwebview_forge_platform_interface/flutter_inappwebview_forge_platform_interface.dart';

/// Decodes the `initialUserScripts` value of a headless `run` call.
///
/// The method channel delivers a `List` of maps, never typed [UserScript]
/// objects. Assigning that list to a `UnmodifiableListView<UserScript>?`
/// field fails the implicit type check in dart2wasm, so headless WebViews
/// never loaded in Wasm builds. Entries that are not maps are skipped.
UnmodifiableListView<UserScript>? decodeInitialUserScripts(Object? value) {
  if (value is! List) {
    return null;
  }
  final scripts = <UserScript>[];
  for (final entry in value) {
    if (entry is Map) {
      final script = UserScript.fromMap(entry.cast<String, dynamic>());
      if (script != null) {
        scripts.add(script);
      }
    }
  }
  return UnmodifiableListView(scripts);
}

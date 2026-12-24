# Migrating from flutter_inappwebview

`flutter_inappwebview_forge` is a maintained fork of
[Flutter InAppWebView](https://github.com/pichillilorenzo/flutter_inappwebview)
by Lorenzo Pichilli and its contributors. The Dart API is the same; the
package names are different.

## Steps

1. Replace the dependency:

   ```yaml
   dependencies:
     flutter_inappwebview_forge: ^2.1.81
   ```

2. Replace the imports:

   ```dart
   import 'package:flutter_inappwebview_forge/flutter_inappwebview_forge.dart';
   ```

3. Remove every `flutter_inappwebview*` package from `pubspec.yaml`. Having
   both plugins in one app registers two native implementations.
4. Set Android `minSdkVersion` to 24 or higher (see below).
5. Run `flutter pub get` and `flutter analyze`. Replace deprecated names that
   the analyzer reports using [Deprecated APIs](deprecated-api.md).
6. Test on real devices for each platform you ship.

## Package names

| Upstream | Forge |
| --- | --- |
| `flutter_inappwebview` | `flutter_inappwebview_forge` |
| `flutter_inappwebview_platform_interface` | `flutter_inappwebview_forge_platform_interface` |
| `flutter_inappwebview_android` | `flutter_inappwebview_forge_android` |
| `flutter_inappwebview_ios` | `flutter_inappwebview_forge_ios` |
| `flutter_inappwebview_macos` | `flutter_inappwebview_forge_macos` |
| `flutter_inappwebview_windows` | `flutter_inappwebview_forge_windows` |
| `flutter_inappwebview_linux` | `flutter_inappwebview_forge_linux` |
| `flutter_inappwebview_web` | `flutter_inappwebview_forge_web` |

Only the main package is needed in `pubspec.yaml`. The Android namespace is
`com.emirkanacar.flutter_inappwebview_forge_android`.

## Android API 24

Since 2.1.77 the Android package needs API 24 and AndroidX WebKit 1.16. Apps
that must support API 19-23 can stay on 2.1.76.

## What is the same, and what is new

Class names, settings, callbacks, and the JavaScript bridge
(`window.flutter_inappwebview`) are unchanged. Deprecated upstream names
still compile.

Some behavior differs where Forge fixes lifecycle and platform bugs. New APIs
are listed in the [Changelog](changelog.md), the [Feature guide](features.md),
and the [Platform guide](platforms.md).

## License

Forge keeps the Apache License 2.0 and the original copyright notices.

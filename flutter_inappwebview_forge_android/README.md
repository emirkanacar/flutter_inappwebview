# flutter_inappwebview_forge_android

The Android WebView implementation of
[`flutter_inappwebview_forge`](https://pub.dev/packages/flutter_inappwebview_forge).

You do not need to add this package to `pubspec.yaml`. Depend on
[`flutter_inappwebview_forge`](https://pub.dev/packages/flutter_inappwebview_forge)
and this implementation is included automatically. Add it only if you import
its platform-specific APIs directly.

## Requirements

- Android API 24 (`minSdkVersion 24`), AGP 7.3
- Android System WebView or Chrome; some features depend on its version. See
  the [Platform guide](https://github.com/emirkanacar/flutter_inappwebview/blob/master/documentation/platforms.md#android).

## 16 KB page size

This package has no native libraries of its own, but the Flutter engine and
other plugins do. Check your release build from a checkout of this
repository:

```bash
tool/check_android_16k_alignment.sh build/app/outputs/bundle/release/app-release.aab
```

It checks the ELF alignment of every `.so`, APK zip alignment, and an AAB's
16 KB page-alignment setting. See Android's
[16 KB page size guide](https://developer.android.com/guide/practices/page-sizes).

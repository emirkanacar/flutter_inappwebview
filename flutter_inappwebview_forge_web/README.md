# flutter_inappwebview_forge_web

The Web (`<iframe>`) implementation of
[`flutter_inappwebview_forge`](https://pub.dev/packages/flutter_inappwebview_forge).

You do not need to add this package to `pubspec.yaml`. Depend on
[`flutter_inappwebview_forge`](https://pub.dev/packages/flutter_inappwebview_forge)
and this implementation is included automatically. Add it only if you import
its platform-specific APIs directly.

## Notes

- Add the support script to `web/index.html`; see
  [Getting started](https://github.com/emirkanacar/flutter_inappwebview/blob/master/documentation/getting-started.md#web).
- Builds with `flutter build web --wasm`.
- Cross-origin pages cannot be read or scripted, and `InAppLocalhostServer`
  is not available.

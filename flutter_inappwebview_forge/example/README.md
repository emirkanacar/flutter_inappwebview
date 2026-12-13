# flutter_inappwebview_forge example

A demo app for `flutter_inappwebview_forge`: inline and headless WebViews,
`InAppBrowser`, the JavaScript bridge, cookies, and the helper classes. It
also holds the cross-platform integration tests.

```sh
flutter pub get
flutter run    # pick a device: -d android, ios, macos, windows, linux, chrome
flutter test integration_test -d <device>
```

The tests load local pages from `test_assets/`. More commands are in
[`docs/development.md`](../../docs/development.md).

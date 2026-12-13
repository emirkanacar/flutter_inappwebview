# Troubleshooting

## Opening the route is slow

Check that `build()` does not create a new WebView, `InAppWebViewKeepAlive`,
or `InAppWebViewPreloader`. For a page you know in advance, use
[Preload and reuse](preload-and-reuse.md). Measure on a real device in
profile or release mode.

## The page loses its scroll position or JavaScript state

The native WebView was destroyed and created again. Pass the same
`InAppWebViewKeepAlive` to the new widget, or hand the same
`InAppWebViewPreloader` to the new route. See
[Lifecycle and performance](lifecycle-and-performance.md).

## A permission prompt never appears

Check both sides:

1. The page asks through the right web API (`getUserMedia`, geolocation, and
   so on).
2. The app declares the native permission (Android manifest, iOS
   `Info.plist`) and handles `onPermissionRequest`.

The plugin cannot add a missing manifest permission or usage description at
runtime.

## The keyboard does not behave as expected

`disableAutocorrection` only affects editable HTML elements. It does not
choose a keyboard layout or remove the emoji key. Keyboard and IME behavior
on Android also depends on the installed WebView provider.

## A controller call returns null

This is expected before the first page has loaded, after the renderer has
crashed, after the WebView was disposed, and for cross-origin pages on Web.
Handle `null` instead of forcing a value.

## A call throws PlatformException `invalid_arguments`

On iOS, macOS, and Windows a method called with a missing or wrong-type
argument throws `PlatformException` with code `invalid_arguments` instead of
crashing the app. Check the values you pass (for example a `null` URL).
Catch it where input comes from the page or the user:

```dart
try {
  await controller.loadUrl(urlRequest: URLRequest(url: WebUri(input)));
} on PlatformException catch (e) {
  if (e.code == 'invalid_arguments') debugPrint('Bad input: ${e.message}');
}
```

## It only fails on one Android device

Renderer, IME, text selection, and fullscreen problems often come from the
device's WebView provider rather than the plugin. Update Android System
WebView (or Chrome) and test again, and compare with another device running
the same provider version.

## iOS says the app is not code signed

Select a valid development team and provisioning profile for the device in
Xcode. This is not related to the plugin.

## Reporting a bug

Open an issue at
[github.com/emirkanacar/flutter_inappwebview/issues](https://github.com/emirkanacar/flutter_inappwebview/issues)
and include:

1. Flutter and `flutter_inappwebview_forge` versions.
2. Platform, OS version, and device or emulator.
3. Android WebView provider version, or the WebView2 runtime version on
   Windows.
4. Whether the WebView is inline, headless, kept alive, or preloaded.
5. The smallest code that reproduces the problem, and the callbacks you
   expected compared with the ones you received.

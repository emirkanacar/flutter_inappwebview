# Preload and reuse

If you know which page a route will show, `InAppWebViewPreloader` creates the
native WebView and starts loading the page before the route opens. The route
then takes over that same WebView instead of creating a new one.

## Usage

```dart
class DashboardLauncher {
  final preloader = InAppWebViewPreloader(
    headlessWebView: HeadlessInAppWebView(
      initialUrlRequest: URLRequest(
        url: WebUri('https://example.com/dashboard'),
      ),
    ),
  );

  // Call early, for example when the previous screen appears.
  Future<void> prepare() => preloader.prewarm();

  Future<void> dispose() => preloader.dispose();
}
```

In the destination route:

```dart
InAppWebView(
  preloader: launcher.preloader,
  onWebViewCreated: (controller) {
    // Controller of the preloaded WebView.
  },
)
```

## Rules

- Keep the preloader alive until the route has shown the WebView, and do not
  dispose it while the route still uses it.
- Do not also pass an `InAppWebViewKeepAlive` for the same WebView.
- `prewarm()` starts the load; it does not wait for `onLoadStop`. Calling it
  again while it runs is safe, and a failed prewarm can be retried.
- Call `dispose()` when the app no longer needs the WebView.

## When not to preload

A preloaded WebView uses memory and network before the user asks for it. Skip
it when the page is rarely opened, the URL is not known yet, or the page shows
user data that should not be loaded early.

Measure on a real device: time from route push to a usable page, and memory,
with and without the preloader.

## Android: warm the profile first

With a named Android profile (`containerId`), you can also open the
connection before `prewarm()`:

```dart
const profile = 'dashboard';
const url = 'https://example.com/dashboard';

if (await WebViewFeature.isFeatureSupported(WebViewFeature.PRECONNECT)) {
  await ContainerController.instance().preconnect(
    containerId: profile,
    url: url,
  );
}

final preloader = InAppWebViewPreloader(
  headlessWebView: HeadlessInAppWebView(
    initialSettings: InAppWebViewSettings(containerId: profile),
    initialUrlRequest: URLRequest(url: WebUri(url)),
  ),
);
await preloader.prewarm();
```

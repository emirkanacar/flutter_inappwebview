# Lifecycle and performance

A native WebView is expensive to create, and a new one starts with an empty
page, JavaScript state, and scroll position. Most performance problems come
from recreating it by accident.

## Who owns the native WebView

| Pattern | Use it when | The native WebView lives until |
| --- | --- | --- |
| Plain `InAppWebView` | One screen owns the page | The widget is disposed |
| `InAppWebViewKeepAlive` | The widget is removed and later shown again | You call `disposeKeepAlive` |
| `InAppWebViewPreloader` | You know the page before the route opens | You call `dispose` on the preloader |

Create keep-alive and preloader objects outside `build()`, for example in
`initState` or in a service object. A rebuild must never create a new one.

## Keep a WebView across route changes

```dart
class AccountWebView {
  final keepAlive = InAppWebViewKeepAlive();

  Widget build() => InAppWebView(
    keepAlive: keepAlive,
    initialUrlRequest: URLRequest(url: WebUri('https://example.com/account')),
  );

  Future<void> dispose() => InAppWebViewController.disposeKeepAlive(keepAlive);
}
```

When the widget comes back with the same `keepAlive`, it shows the same
native WebView, with its page and scroll position. Call `disposeKeepAlive`
when the feature is finished; until then the WebView keeps its memory.

To open a page before its route is shown, use
[Preload and reuse](preload-and-reuse.md).

## Disposal

`dispose` and `disposeKeepAlive` are safe to call more than once. Do not use
a controller after its WebView has been disposed.

## Performance checklist

- Measure profile or release builds on a real device, not debug builds.
- Do not reload the page because the widget rebuilt.
- Do not clear cache or cookies to "speed up" a WebView; it makes the next
  load slower and logs users out.
- Keep settings that select storage (`incognito`, `containerId`) stable; a
  change needs a new WebView.
- Callbacks such as `onScrollChanged`, `onProgressChanged`, and bridge
  handlers can fire often. Keep them cheap and avoid a `setState` on every
  call.
- Each retained WebView keeps a renderer and its memory. Keep only those the
  user is likely to return to.
- `onLoadStop` is not "page ready" for single-page apps. Use
  [`PageSettledObserver`](features.md#know-when-a-page-has-really-finished).

Android-only tools for faster back navigation and state restore (BFCache
depth, `saveStateWithOptions`, first-paint callbacks) are in the
[Platform guide](platforms.md#android).

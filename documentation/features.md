# Feature guide

## Which API do I need?

| Need | API |
| --- | --- |
| Embed a page in a screen | `InAppWebView` |
| Open a page in its own native browser window | `InAppBrowser` |
| Run a WebView with no UI | `HeadlessInAppWebView` |
| Read and write cookies | `CookieManager` |
| Clear site data, cache, or storage | `WebStorageManager`, `ContainerController` |
| Keep separate logins (work and personal) | `containerId` + `ContainerController` |
| Download files natively | `onDownloadStarting` + `DownloadJobController` |
| Add items to the context menu | `ContextMenu` |
| Mute a page | `setAudioMuted` |
| Serve bundled files over `http://localhost` | `InAppLocalhostServer` |
| Sign in through an external provider | `WebAuthenticationSession` |
| Know when a single-page app has finished loading | `PageSettledObserver` |
| Report uncaught JavaScript errors | `JavaScriptErrorObserver` |
| Recover after the renderer crashes | `InAppWebViewCrashRecovery` |
| Report failed or slow `fetch`/XHR requests | `NetworkActivityObserver` |
| Allow, block, or open links externally | `InAppWebViewNavigationGuard` |
| Size a WebView to its content inside a list | `InAppWebViewAutoHeight` |
| Keep a WebView across routes, or preload it | [Lifecycle and performance](lifecycle-and-performance.md) |

Support differs by platform. Each class has static checks such as
`isClassSupported()`, `isMethodSupported(...)`, and
`isPropertySupported(...)`; use them before showing a platform-specific
action. APIs that exist on only one platform are in the
[Platform guide](platforms.md).

## In-app browser window

```dart
final browser = InAppBrowser();

await browser.openUrlRequest(
  urlRequest: URLRequest(url: WebUri('https://example.com/account')),
  settings: InAppBrowserClassSettings(
    browserSettings: InAppBrowserSettings(
      presentationStyle: ModalPresentationStyle.FULL_SCREEN,
    ),
  ),
);

await browser.close();
```

Supported on Android, iOS, macOS, and Windows. Keep the `browser` object while
the window is open. Override its methods (`onLoadStop`, `onExit`, ...) in a
subclass to receive events; an inline `InAppWebViewController` does not
control it.

## Cookies

```dart
final cookies = CookieManager.instance();
final url = WebUri('https://example.com/');

await cookies.setCookie(
  url: url,
  name: 'session_hint',
  value: 'signed-value-from-your-server',
  isSecure: true,
  isHttpOnly: true,
);

final current = await cookies.getCookies(url: url);
await cookies.deleteCookies(url: url);
```

Which cookies a WebView sees depends on its data store (default, container,
or incognito) and the platform's third-party cookie policy. Apple platforms
also have a cookie change listener and a cookie policy; see the
[Platform guide](platforms.md#ios-and-macos).

## Clear site data

`WebStorageManager.deleteBrowsingData` removes cookies, cache, DOM storage,
IndexedDB, and service workers for every site in the default data store.
`deleteBrowsingDataForSite` does the same for one site and its subdomains:

```dart
final storage = WebStorageManager.instance();

if (WebStorageManager.isMethodSupported(
  PlatformWebStorageManagerMethod.deleteBrowsingDataForSite,
)) {
  await storage.deleteBrowsingDataForSite(site: 'https://login.example.com');
}
```

| Platform | Support |
| --- | --- |
| Android | Both, when the provider has `WebViewFeature.DELETE_BROWSING_DATA` |
| iOS, macOS, Linux | Both |
| Windows | `deleteBrowsingData` only (needs `ICoreWebView2Profile2`) |

These calls do not touch container data; use
`ContainerController.clearContainerData` for that. Clearing data logs users
out and makes the next load slower; do it only when the user asks for a
reset.

## Separate profiles (containers)

A `containerId` gives a WebView its own persistent cookies and storage, for
example to keep a work and a personal account apart. It is read once, when the
WebView is created:

```dart
InAppWebView(
  initialSettings: InAppWebViewSettings(containerId: 'work'),
  initialUrlRequest: URLRequest(url: WebUri('https://example.com/account')),
)
```

```dart
final containers = ContainerController.instance();
if (await containers.hasContainer('work')) {
  await containers.clearContainerData('work');
}
```

Support depends on the platform and WebView/WebKit version; check
`ContainerController.isClassSupported()`. Android can also preconnect,
prefetch, and add headers per profile; see the
[Platform guide](platforms.md#android).

## Downloads

By default `onDownloadStarting` only reports a download, and your app
downloads the file itself. Return a `DOWNLOAD` response with an absolute path
to let the platform download it instead (Android, iOS, macOS, Windows):

```dart
InAppWebView(
  initialSettings: InAppWebViewSettings(useOnDownloadStart: true),
  onDownloadStarting: (controller, request) async {
    final dir = await getTemporaryDirectory(); // package:path_provider
    final path = '${dir.path}/${request.suggestedFilename ?? 'file.bin'}';

    final id = request.downloadId;
    if (id != null && DownloadJobController.isClassSupported()) {
      DownloadJobController(id: id)
        ..onProgressChanged = (progress) async => debugPrint('$progress')
        ..onComplete = (ok, error) async => debugPrint(ok ? path : '$error');
    }

    return DownloadStartResponse(
      handled: true,
      action: DownloadStartResponseAction.DOWNLOAD,
      resultFilePath: path,
    );
  },
)
```

- Return `null` to only be notified, or `CANCEL` to refuse the download.
- `handled: true` without a path starts nothing.
- Dispose a `DownloadJobController` when you no longer need its events.
- Linux and Web have no native download job.

## Serve local files over HTTP

Some web APIs refuse `file://` pages. `InAppLocalhostServer` serves your
assets from `http://localhost`:

```dart
final server = InAppLocalhostServer(
  port: 8080,
  documentRoot: 'assets/website/',
);
await server.start();

InAppWebView(
  initialUrlRequest: URLRequest(
    url: WebUri('http://localhost:8080/index.html'),
  ),
);

// When the feature is finished:
await server.close();
```

Not available on Web. On Android, allow cleartext traffic for `localhost`
as shown in [Getting started](getting-started.md#android).

## Sign in with an external provider

`WebAuthenticationSession` opens the system authentication sheet on iOS and
macOS and returns to your app through a callback URL scheme:

```dart
final session = await WebAuthenticationSession.create(
  url: WebUri('https://login.example.com/authorize'),
  callbackURLScheme: 'myapp',
  onComplete: (url, error) async {
    // Validate state and the authorization response before trusting `url`.
  },
);

if (await session.canStart()) {
  await session.start();
}
```

The provider must redirect to that scheme, and the app must register it.

## Custom context menu

Add your own items to the long-press or right-click menu (Android, iOS,
macOS, Windows):

```dart
InAppWebView(
  contextMenu: ContextMenu(
    menuItems: [
      ContextMenuItem(
        id: 1, // Android needs an int id.
        title: 'Share selection',
        action: () async {
          // Read the selection with controller.getSelectedText().
        },
      ),
    ],
    settings: ContextMenuSettings(hideDefaultSystemContextMenuItems: false),
    onCreateContextMenu: (hitTestResult) {
      debugPrint('Menu for ${hitTestResult.type}');
    },
    onContextMenuActionItemClicked: (item) {
      debugPrint('Clicked ${item.title}');
    },
  ),
)
```

`onHideContextMenu` is not called on Windows. Change the menu of a live
WebView with `controller.setContextMenu(...)`.

## Mute audio

```dart
if (InAppWebViewController.isMethodSupported(
  PlatformInAppWebViewControllerMethod.setAudioMuted,
)) {
  await controller.setAudioMuted(muted: true);
  final muted = await controller.isAudioMuted();
}
```

Supported on Android (`WebViewFeature.MUTE_AUDIO`), iOS 15+, and macOS 12+.
Linux uses `setMuted` / `isMuted` instead.

## Know when a page has really finished

`onLoadStop` fires when the document has loaded. In a single-page app that is
often before its data, images, and rendering are done. `PageSettledObserver`
reports when the page has gone quiet: the document has loaded, no `fetch` or
`XMLHttpRequest` is in flight, no eagerly loaded image is pending, and the
DOM has not changed for `idleTime` (500 ms by default). Use it to take a
screenshot, read the page, or hide a loading indicator.

```dart
class _ArticleScreenState extends State<ArticleScreen> {
  late final settled = PageSettledObserver(
    onPageSettled: (event) => setState(() => loading = false),
  );
  var loading = true;

  @override
  void dispose() {
    settled.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => InAppWebView(
    initialUrlRequest: URLRequest(url: WebUri('https://example.com')),
    initialUserScripts: settled.userScripts,
    onWebViewCreated: settled.onWebViewCreated,
  );
}
```

`await settled.waitForSettled()` completes at once when the current page has
already settled, and otherwise waits for the next report. Each event carries
the URL, the time since the document or route started, and a `reason`:
`idle`, or `timeout` when `timeout` (15 s by default) passed first.
Single-page-app route changes (`history.pushState`, `replaceState` to a new
URL, `popstate`) start a new cycle and report again.

Limits:

- Only the main frame is observed. Requests from workers, `<iframe>`s, CSS,
  and `navigator.sendBeacon` are not counted. WebSocket and EventSource
  streams stay open and are ignored.
- Pages that change the DOM without pause (tickers, JavaScript animations)
  settle by `timeout`; check `event.timedOut`.
- The script wraps `window.fetch`, `XMLHttpRequest.prototype.send`,
  `history.pushState`, and `history.replaceState` at document start. A page
  that replaces them again is not tracked.
- On Web the page must be same-origin with the app for the bridge to work.

## Report JavaScript errors

`onConsoleMessage` only sees what the page writes to the console.
`JavaScriptErrorObserver` listens for uncaught errors and unhandled promise
rejections itself and reports each one with its message, type (`TypeError`),
script URL, line, column, stack trace, and page URL, ready to log or forward
to a crash reporter.

```dart
class _ArticleScreenState extends State<ArticleScreen> {
  late final errors = JavaScriptErrorObserver(
    onError: (error) => crashReporter.recordError(
      error.toString(),
      StackTrace.fromString(error.stack ?? ''),
    ),
  );

  @override
  void dispose() {
    errors.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => InAppWebView(
    initialUrlRequest: URLRequest(url: WebUri('https://example.com')),
    initialUserScripts: errors.userScripts,
    onWebViewCreated: errors.onWebViewCreated,
  );
}
```

`crashReporter` stands for your own reporting code. Errors raised while the
page starts, before the JavaScript bridge is ready, are held and sent once it
is. To combine it with other helpers, concatenate their user scripts:
`initialUserScripts: UnmodifiableListView([...errors.userScripts,
...settled.userScripts])`.

Limits:

- Only the main frame is observed; errors in `<iframe>`s and workers are not
  reported.
- Failed image, script, and stylesheet loads are not script errors and are
  not reported; use `onReceivedError` and `onReceivedHttpError` for those.
- Errors thrown by a cross-origin script loaded without `crossorigin` and
  CORS headers arrive as `Script error.` with no location or stack: the
  browser hides the details.
- At most `maxErrorsPerPage` (50 by default) errors are sent per document;
  `await errors.droppedCount()` tells how many were dropped after that.
- Stack trace text differs between Chromium, WebKit, and Gecko; messages are
  cut at 4,000 and stacks at 16,000 characters.
- On Web the page must be same-origin with the app for the bridge to work.

## Recover from WebView crashes

The page's render or web content process can die: it crashes, or the system
ends it to reclaim memory. The WebView then shows a blank page, and on
Android the app itself is ended unless `onRenderProcessGone` is set.
`InAppWebViewCrashRecovery` handles both crash callbacks: after
`onRenderProcessGone` it creates the WebView again with the last URL, and
after `onWebContentProcessDidTerminate` it reloads it. The scroll position
from before the crash is restored once the same URL finishes loading.

```dart
InAppWebViewCrashRecovery(
  onCrash: (event) => log('$event'),
  fallbackBuilder: (context, retry) => Center(
    child: TextButton(onPressed: retry, child: const Text('Reload page')),
  ),
  builder: (context, recovery) => InAppWebView(
    initialUrlRequest: URLRequest(
      url: recovery.restoreUrl ?? WebUri('https://example.com'),
    ),
    onWebViewCreated: recovery.onWebViewCreated,
    onLoadStop: recovery.onLoadStop,
    onUpdateVisitedHistory: recovery.onUpdateVisitedHistory,
    onScrollChanged: recovery.onScrollChanged,
    onRenderProcessGone: recovery.onRenderProcessGone,
    onWebContentProcessDidTerminate: recovery.onWebContentProcessDidTerminate,
  ),
)
```

`restoreUrl` is `null` until the first crash; use it in place of your initial
URL. If your code needs the controller as well, call the `recovery` callback
from your own: `onWebViewCreated: (c) { recovery.onWebViewCreated(c);
_controller = c; }`. A recreated WebView calls `onWebViewCreated` again with a
new controller.

Which callback each platform uses:

| Platform | Callback | Action |
| --- | --- | --- |
| Android 8.0+ (API 26) | `onRenderProcessGone` | recreate |
| iOS, macOS | `onWebContentProcessDidTerminate` | reload |
| Windows | `onWebContentProcessDidTerminate` (render process exit) | reload |
| Windows | `onRenderProcessGone` (browser process exit) | recreate |
| Linux | `onRenderProcessGone` (web process terminated) | recreate |

Limits:

- More than `maxRecoveries` (3) crashes within `recoveryWindow` (1 minute)
  stop recovery, and `fallbackBuilder` is shown; its `retry` starts again.
- Only the URL and scroll position come back. POST bodies, form input,
  `sessionStorage` state, and other in-page state are lost; a page loaded
  with `initialData` must be rebuilt by your builder.
- Do not combine it with `InAppWebViewKeepAlive`: the keep-alive would
  reattach the dead WebView.
- An unresponsive (hung) renderer is not a crash; handle
  `onRenderProcessUnresponsive` yourself.
- Not supported on Web, which has no crash callback.

## Report network activity

`NetworkActivityObserver` watches the `fetch` and `XMLHttpRequest` calls a
page makes. It reports failed and slow requests with method, URL, status,
outcome, and duration, and tells the app when the page starts and stops
having requests in flight, for example to show a progress indicator for a
single-page app after `onLoadStop`. It does not turn on the native
request-interception settings and does not read headers or bodies.

```dart
class _ArticleScreenState extends State<ArticleScreen> {
  bool _loading = false;

  late final network = NetworkActivityObserver(
    onRequest: (request) => log.warning('$request'),
    onBusyChanged: (busy) => setState(() => _loading = busy),
  );

  @override
  void dispose() {
    network.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Stack(
    children: [
      InAppWebView(
        initialUrlRequest: URLRequest(url: WebUri('https://example.com')),
        initialUserScripts: network.userScripts,
        onWebViewCreated: network.onWebViewCreated,
      ),
      if (_loading) const LinearProgressIndicator(),
    ],
  );
}
```

`log` stands for your own logging code. Options:

- `reportMode`: `failedOrSlow` (default), `failed`, or `all`. A request has
  failed when it ends with a status of 400 or more, a network error, an
  abort, or a timeout.
- `slowThreshold`: 3 seconds by default.
- `idleDelay`: how long no request must be in flight before
  `onBusyChanged(false)`; 150 ms by default, so back-to-back requests do not
  flicker.
- `includeQuery`: reported URLs lose their query and fragment by default,
  because these often carry tokens. User name and password are always
  removed.
- `maxReportsPerPage`: 200 by default; `await network.droppedCount()` tells
  how many were dropped after that. `await network.pendingCount()` returns
  the requests in flight now.

Limits:

- Only the main frame's own JavaScript requests are seen. Navigations, images,
  scripts, stylesheets, `navigator.sendBeacon`, WebSocket, EventSource, and
  requests from `<iframe>`s, workers, and service workers are not; use
  `onReceivedError`, `onReceivedHttpError`, and `onLoadResource` for those.
- Browsers do not tell a page why a request failed: offline, DNS, TLS, and
  CORS failures are all `networkError`. A `no-cors` (opaque) response has no
  readable status and is reported as `success`.
- For `fetch`, the duration ends when the response headers arrive, not when
  the body has been read.
- On Web the page must be same-origin with the app for the bridge to work.

## Guard navigation

`InAppWebViewNavigationGuard` decides every navigation from declared host
and scheme lists, through `shouldOverrideUrlLoading`: your own pages load,
`tel:`, `mailto:`, store, and `intent:` links open in another app, other
sites open in the browser, and `file:`, `data:`, `javascript:`, and plain
`http` navigations are blocked.

```dart
final guard = InAppWebViewNavigationGuard(
  allowedHosts: ['example.com', '*.example.com'],
  onOpenExternally: (request) =>
      launchUrl(request.url!, mode: LaunchMode.externalApplication),
  onBlocked: (request, reason) => debugPrint('Blocked ($reason): $request'),
);

InAppWebView(
  initialUrlRequest: URLRequest(url: WebUri('https://example.com')),
  initialSettings: InAppWebViewSettings(useShouldOverrideUrlLoading: true),
  shouldOverrideUrlLoading: guard.shouldOverrideUrlLoading,
);
```

`launchUrl` comes from the `url_launcher` package; this package does not
depend on it. `useShouldOverrideUrlLoading: true` is required.

Rules for a main-frame navigation, in order:

1. No URL or no scheme: blocked.
2. A scheme in `externalSchemes` (by default `tel`, `mailto`, `sms`,
   `facetime`, `facetime-audio`, `geo`, `maps`, `intent`, `market`,
   `itms-apps`, `itms-appss`): opened externally.
3. A scheme not in `allowedSchemes` (by default `https` and `about`):
   blocked. Add `http` or your own scheme when you need it.
4. A host in `blockedHosts`: blocked.
5. `allowedHosts` is not empty and the host is not in it:
   `hostNotAllowedDecision`, opened externally by default or blocked.
6. Otherwise: allowed.

Host patterns are an exact host (`example.com`) or a wildcard
(`*.example.com`) that matches subdomains but not `example.com` itself;
case, a trailing dot, and the port are ignored. A `decide` callback runs
before the rules and can return a decision, or `null` to apply them.
`guard.evaluate(request)` applies the rules alone, for example to check a
URL before loading it from your own code.

Options:

- `requireUserGestureForExternal`: open another app only when the platform
  reports a user gesture (Android) or a link activation (iOS, macOS,
  Windows), so a page script or redirect cannot. Linux reports neither, so
  every external URL is blocked there with this option, and Android can
  report no gesture for some real taps.
- `guardSubFrames`: also check `<iframe>` navigations; they are blocked
  rather than opened externally. Android does not report them.
- For `intent:` URLs, `request.androidIntent` gives the target scheme,
  package, and `S.browser_fallback_url` (only `http`/`https`). Check a
  fallback with `guard.evaluate` before loading it.

If `onOpenExternally` is missing, returns `false`, or throws, the navigation
stays cancelled and `onBlocked` gets `externalLaunchFailed`.

Limits:

- Not guarded: the initial URL and URLs the app loads itself (Android does
  not report them), `POST` navigations on Android, and links that open a new
  window (handle `onCreateWindow`).
- The Web platform has no `shouldOverrideUrlLoading`.
- The guard decides navigations only; it does not filter sub-resource
  requests such as images or `fetch` calls. Use content blockers for those.

## Size a WebView to its content

`InAppWebViewAutoHeight` gives an `InAppWebView` the height of its page, so
HTML (an article body, an email, a rendered Markdown block) can sit inside a
`ListView` or `Column` with no inner scrollbar. The page measures itself with
a `ResizeObserver` and reports the height through the JavaScript bridge, so
the view grows and shrinks as images load, fonts swap, or details open. It
uses no native code and no `onContentSizeChanged` event.

```dart
ListView(
  children: [
    const Text('Article'),
    InAppWebViewAutoHeight(
      minHeight: 120,
      builder: (context, autoHeight) => InAppWebView(
        initialData: InAppWebViewInitialData(data: html),
        initialUserScripts: autoHeight.userScripts,
        onWebViewCreated: autoHeight.onWebViewCreated,
      ),
    ),
    const Text('Comments'),
  ],
)
```

Both hooks are required: `userScripts` installs the measuring script and
`onWebViewCreated` registers its handler. Add your own scripts next to it
(`[...autoHeight.userScripts, myScript]`) and call
`autoHeight.onWebViewCreated(controller)` from your own `onWebViewCreated`.
A renamed bridge (`setJavaScriptBridgeName`) is passed to the page
automatically.

Limits:

- Content sized from the viewport (`height: 100%` on `html` and `body`,
  `100vh`, or a fixed-position layout) follows the WebView height and does
  not shrink it. Size such pages by their content.
- The height is clamped to `maxHeight` (10000 by default). Very tall platform
  views are expensive to composite; show long documents in a full-screen
  WebView instead.
- Pages without a `width=device-width` viewport are laid out wider than the
  view and scaled; the reported height is scaled to match.
- Only the main frame is measured. On Web the page must be same-origin with
  the app for the bridge to work.
- The list does the scrolling. Where it is supported, set
  `disableVerticalScroll: true` so the WebView does not also take vertical
  drags.

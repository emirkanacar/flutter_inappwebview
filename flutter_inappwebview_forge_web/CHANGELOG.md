## 1.0.6 - 2026-12-24

- `loadData` and `initialData` load HTML through the iframe `srcdoc`
  instead of a `data:` URI ([#2792](https://github.com/pichillilorenzo/flutter_inappwebview/pull/2792)). The opaque `data:` origin made
  `evaluateJavascript` return `null` and silenced `onConsoleMessage`,
  `onLoadStop`, `reload`, history calls and the JavaScript bridge. The
  document now gets the origin the iframe sandbox allows: with the default (no
  sandbox) it is same-origin with the app, so load untrusted HTML with an
  `iframeSandbox` that leaves out `Sandbox.ALLOW_SAME_ORIGIN`. Other MIME types
  still use a `data:` URL. `getUrl` and `getOriginalUrl` report `about:srcdoc`.
- Fix every `InAppWebView` failing at creation in compiled Web builds (JS and
  Wasm) with `LateInitializationError`: the element method channel was a
  `late` field read before its first assignment. `HeadlessInAppWebView`
  failed the same way on its initial load because `windowId` was never
  assigned. Regression in 1.0.5.
- `HeadlessInAppWebView` now loads in Wasm builds: `initialUserScripts` from
  the `run` call are decoded into `UserScript` objects instead of assigning
  the raw channel list to the typed field, which dart2wasm rejected. JS builds
  also passed raw maps to the user content controller when scripts were set.
- Supports `JavaScriptHandlerJsonResult`: pre-encoded JSON text is returned to
  the page unchanged ([#2948](https://github.com/pichillilorenzo/flutter_inappwebview/pull/2948)).
- The `web_support.js` asset no longer embeds an inline development
  sourcemap ([#2955](https://github.com/pichillilorenzo/flutter_inappwebview/issues/2955)). The bundle is rebuilt from `web_support/src`,
  which now contains the iframe URL helper, `reattach`, and scroll coalescing
  that were previously only in the built asset. No behavior change.

## 1.0.5 - 2026-11-13

- `getHtml` now logs (via `debugPrint`) when the `file://` asset fallback
  cannot read the Flutter asset instead of swallowing the error.
- Resolve the `flutter analyze` infos reported by the pub.dev static
  analysis check (`this.` qualifiers, empty catches, `print` replaced by
  `debugPrint`, overridden fields replaced by typed getters, super
  parameters, collection literals). No public API or behavior change.
- Fix `iframeSandbox: Sandbox.ALLOW_ALL`: the iframe received
  `sandbox="null"` (the most restrictive sandbox) because the generated
  `Sandbox` equality never matched `ALLOW_ALL`. The value is now
  detected by its native value and the `sandbox` attribute is omitted.

## 1.0.4 - 2026-08-21

- Convert JavaScript `nativeCommunication` view IDs and argument lists to
  Dart primitives so iframe callbacks work under Flutter web WASM
  (`dart2wasm`) ([#2811](https://github.com/pichillilorenzo/flutter_inappwebview/issues/2811)).
- Load `web_support.js` from the Web example `index.html` so the JavaScript
  bridge is present for both JS and WASM bootstraps.

## 1.0.3 - 2026-08-13

- Add `InAppWebViewSettings.disableAutocorrection` support for editable
  content in Web iframe views.
- Preserve the underlying iframe and JavaScript bridge during headless to
  regular WebView transfer, rebind the MethodChannel to the new view ID, and
  make WebView/headless ownership disposal idempotent.
- Coalesce iframe scroll callbacks to one native channel dispatch per
  animation frame and drop the queued dispatch when the WebView is disposed.
- Route Web create, prepare, retained-transfer, reattach, and disposal paths
  through one internal lifecycle coordinator so callbacks are rejected after
  teardown without changing the Web MethodChannel contract.
- Track Web async callback operation IDs so duplicate completions are ignored
  and pending work is drained exactly once when disposal begins.
- Cache the last Web settings snapshot so unchanged `setSettings` calls do not
  cross the JavaScript interop boundary.

## 1.0.2 - 2026-08-08

- Reinforce same-origin current-URL reporting and the cross-origin `null` fallback for iframe navigation and `getUrl()` ([#2737](https://github.com/pichillilorenzo/flutter_inappwebview/issues/2737)).

## 1.0.1 - 2026-08-06

- Report the current same-origin iframe URL for load, history, and `getUrl()` paths instead of repeating the iframe's initial `src` after navigation.
- Return `null` for cross-origin iframe URLs that the browser's same-origin policy makes inaccessible, avoiding a misleading stale URL.
- Make Web URL event decoding nullable, add regression coverage, and document the browser limitation described in [#2737](https://github.com/pichillilorenzo/flutter_inappwebview/issues/2737).
- Keep the Web example's platform-interface dependency on the local federated package so offline lockfile resolution remains reproducible.
- Refresh the Web example lockfile for implementation 1.0.1 and platform interface 1.0.4.

## 1.0.0

- First `flutter_inappwebview_forge_web` release as part of the Forge federated plugin.
- Reset the Web implementation version to `1.0.0`.
- Original project attribution: [Lorenzo Pichilli and contributors](https://github.com/pichillilorenzo/flutter_inappwebview).

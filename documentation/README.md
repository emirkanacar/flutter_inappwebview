# Documentation

User guides for `flutter_inappwebview_forge`, published as a VitePress site.

- [Getting started](getting-started.md)
- [Using InAppWebView](in-app-webview.md)
- [Examples](examples.md)
- [Feature guide](features.md)
- [Lifecycle and performance](lifecycle-and-performance.md)
- [Preload and reuse](preload-and-reuse.md)
- [Platform guide](platforms.md)
- [Troubleshooting](troubleshooting.md)
- [Migrating from flutter_inappwebview](migration-from-upstream.md)
- [Deprecated APIs](deprecated-api.md)
- [Changelog](changelog.md)
- [API reference](api-reference.md)
- [Contributing](contributing.md)

## Run the site locally

From the repository root:

```sh
npm install --prefix documentation
npm run docs:site:dev
```

Open `http://localhost:5173/`. The first start also generates the Dart API
reference at `/api/index.html`. `npm run docs:site:build` builds the static
site.

Engineering records are in [`docs/`](../docs/README.md).

# flutter_inappwebview_forge_linux

The Linux WPE WebKit implementation of
[`flutter_inappwebview_forge`](https://pub.dev/packages/flutter_inappwebview_forge).

You do not need to add this package to `pubspec.yaml`. Depend on
[`flutter_inappwebview_forge`](https://pub.dev/packages/flutter_inappwebview_forge)
and this implementation is included automatically. Add it only if you import
its platform-specific APIs directly.

## Build requirements

These development packages must be found by `pkg-config`:

- GTK 3, libepoxy, libsecret, Wayland server, and libwpe
- `wpe-webkit-2.0` with `wpe-platform-2.0` and `wpe-platform-headless-2.0`
  (recommended), or `wpe-webkit-1.1`/`1.0` with `wpebackend-fdo-1.0`

Package names differ between distributions (on Debian/Ubuntu, for example
`libwpewebkit-1.0-dev`, `libwpe-1.0-dev`, `libsecret-1-dev`, `libepoxy-dev`,
`libwayland-dev`). Check what is installed:

```bash
pkg-config --modversion wpe-webkit-2.0 wpe-platform-2.0 wpe-platform-headless-2.0
pkg-config --modversion wpebackend-fdo-1.0 wpe-1.0 gtk+-3.0 epoxy libsecret-1 wayland-server
```

If CMake fails, its error lists the packages it looked for. Building WPE from
source: [`WPE_BACKEND.md`](WPE_BACKEND.md).

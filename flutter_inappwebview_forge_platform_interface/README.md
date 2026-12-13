# flutter_inappwebview_forge_platform_interface

A common platform interface for the [`flutter_inappwebview_forge`](https://pub.dev/packages/flutter_inappwebview_forge) plugin.

App developers do not need this package. It is for writing a platform
implementation of the plugin.

## Usage

To implement a new platform-specific implementation of `flutter_inappwebview_forge`, extend
[`InAppWebViewPlatform`](lib/src/inappwebview_platform.dart) with an implementation that performs the
platform-specific behavior, and when you register your plugin, set the default
`InAppWebViewPlatform` by calling
`InAppWebViewPlatform.instance = MyPlatformWebview()`.

## Breaking changes

Prefer non-breaking changes, such as adding a method, over breaking changes
to this package.

See https://flutter.dev/go/platform-interface-breaking-changes for a discussion
on why a less-clean interface is preferable to a breaking change.

A minimal custom implementation is in [`example/`](example/README.md).

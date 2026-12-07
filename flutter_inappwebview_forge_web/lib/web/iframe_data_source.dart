/// Where the web view's iframe gets the content of `loadData` from.
///
/// Exactly one of [srcdoc] and [src] is set.
class IFrameDataSource {
  const IFrameDataSource._({this.srcdoc, this.src});

  /// The HTML to put in the iframe's `srcdoc` attribute.
  final String? srcdoc;

  /// The `data:` URL to put in the iframe's `src` attribute.
  final String? src;
}

/// Chooses how `loadData` puts [data] in the iframe (upstream #2792).
///
/// HTML goes into `srcdoc`. A `srcdoc` document gets the origin the iframe
/// sandbox allows: the app's origin when the sandbox has
/// `allow-same-origin` (or there is no sandbox, the default), and an opaque
/// origin otherwise. Same-origin access is what `evaluateJavascript`,
/// `onConsoleMessage`, history navigation and the other `contentWindow`
/// features need. Content the app does not trust should be loaded with an
/// `iframeSandbox` that leaves out `Sandbox.ALLOW_SAME_ORIGIN`.
///
/// `srcdoc` is always parsed as HTML, so any other [mimeType] keeps a `data:`
/// URL, whose document always has an opaque origin.
IFrameDataSource iframeDataSource({
  required String data,
  required String mimeType,
}) {
  final essence = mimeType.split(';').first.trim().toLowerCase();
  if (essence == 'text/html') {
    return IFrameDataSource._(srcdoc: data);
  }
  return IFrameDataSource._(src: 'data:$mimeType,${Uri.encodeComponent(data)}');
}

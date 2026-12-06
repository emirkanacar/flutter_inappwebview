import UIKit
import WebKit
import XCTest

@testable import flutter_inappwebview_forge_ios

// This demonstrates a simple unit test of the Swift portion of this plugin's implementation.
//
// See https://developer.apple.com/documentation/xctest for more information about using XCTest.

class RunnerTests: XCTestCase {

  func testPluginModuleLoads() {
    XCTAssertEqual(
      String(describing: InAppWebViewFlutterPlugin.self),
      "InAppWebViewFlutterPlugin"
    )
  }

  // Upstream PR #2932: a popup WebView evaluates only in the page world of the
  // main frame; a named world or a subframe fails closed (code -3) without
  // running the script.
  func testPopupEvaluationFailsClosedForSubframeAndNamedWorld() throws {
    let frames = FrameCollector()
    let configuration = WKWebViewConfiguration()
    configuration.userContentController.add(frames, name: "forgeFrame")
    configuration.userContentController.addUserScript(
      WKUserScript(
        source: "window.webkit.messageHandlers.forgeFrame.postMessage(location.href);",
        injectionTime: .atDocumentEnd,
        forMainFrameOnly: false
      )
    )
    let webView = InAppWebView(
      id: nil, plugin: nil, frame: CGRect(x: 0, y: 0, width: 320, height: 480),
      configuration: configuration, contextMenu: nil)
    let window = UIWindow(frame: webView.frame)
    window.addSubview(webView)
    window.makeKeyAndVisible()
    defer {
      configuration.userContentController.removeScriptMessageHandler(forName: "forgeFrame")
      webView.removeFromSuperview()
    }

    let loaded = expectation(description: "main frame and subframe loaded")
    var fulfilled = false
    frames.onChange = {
      if !fulfilled, frames.main != nil, frames.sub != nil {
        fulfilled = true
        loaded.fulfill()
      }
    }
    webView.loadHTMLString(
      "<html><body>main<iframe srcdoc='<p>child</p>'></iframe>"
        + "<script>window.__forge = 0;</script></body></html>",
      baseURL: URL(string: "https://example.com/"))
    wait(for: [loaded], timeout: 20)
    let subframe = try XCTUnwrap(frames.sub)

    webView.windowId = 1
    webView.windowCreated = true

    XCTAssertEqual(try evaluate(webView, "window.__forge += 1; 'page'", frame: nil, world: .page), "page")

    let subframeError = try evaluateError(
      webView, "window.parent.__forge += 10; 'sub'", frame: subframe, world: .page)
    XCTAssertEqual(subframeError.code, -3)

    let worldError = try evaluateError(
      webView, "window.__forge += 100; 'world'", frame: nil, world: .world(name: "forge2932"))
    XCTAssertEqual(worldError.code, -3)

    var asyncError: NSError?
    let asyncDone = expectation(description: "callAsyncJavaScript in subframe")
    webView.callAsyncJavaScript(
      "window.parent.__forge += 1000; return 'async';", frame: subframe, contentWorld: .page
    ) { result in
      if case .failure(let error) = result { asyncError = error as NSError }
      asyncDone.fulfill()
    }
    wait(for: [asyncDone], timeout: 10)
    XCTAssertEqual(asyncError?.code, -3)

    // Only the main-frame page-world script ran.
    XCTAssertEqual(try evaluate(webView, "window.__forge", frame: nil, world: .page), "1")
  }

  private func evaluate(
    _ webView: InAppWebView, _ source: String, frame: WKFrameInfo?, world: WKContentWorld
  ) throws -> String {
    var value: Result<Any, Error>?
    let done = expectation(description: source)
    webView.evaluateJavaScript(source, frame: frame, contentWorld: world) { result in
      value = result
      done.fulfill()
    }
    wait(for: [done], timeout: 10)
    let result = try XCTUnwrap(value).get()
    if let string = result as? String { return string }
    if let number = result as? NSNumber { return number.stringValue }
    return String(describing: result)
  }

  private func evaluateError(
    _ webView: InAppWebView, _ source: String, frame: WKFrameInfo?, world: WKContentWorld
  ) throws -> NSError {
    var value: Result<Any, Error>?
    let done = expectation(description: source)
    webView.evaluateJavaScript(source, frame: frame, contentWorld: world) { result in
      value = result
      done.fulfill()
    }
    wait(for: [done], timeout: 10)
    guard case .failure(let error) = try XCTUnwrap(value) else {
      XCTFail("\(source) ran in a popup")
      return NSError(domain: "", code: 0)
    }
    return error as NSError
  }
}

private final class FrameCollector: NSObject, WKScriptMessageHandler {
  var main: WKFrameInfo?
  var sub: WKFrameInfo?
  var onChange: (() -> Void)?

  func userContentController(
    _ userContentController: WKUserContentController, didReceive message: WKScriptMessage
  ) {
    if message.frameInfo.isMainFrame {
      main = message.frameInfo
    } else {
      sub = message.frameInfo
    }
    onChange?()
  }
}

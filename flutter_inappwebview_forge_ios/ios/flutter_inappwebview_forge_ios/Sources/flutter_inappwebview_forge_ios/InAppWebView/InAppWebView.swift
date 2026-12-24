//
//  InAppWebView.swift
//  flutter_inappwebview
//
//  Created by Lorenzo on 21/10/18.
//

import Flutter
import Foundation
import UIKit
@preconcurrency import WebKit

public class InAppWebView: WKWebView, UIScrollViewDelegate, WKUIDelegate,
                            WKNavigationDelegate, WKScriptMessageHandler, UIGestureRecognizerDelegate,
                            WKDownloadDelegate,
                            PullToRefreshDelegate,
                            Disposable {
    private enum FullscreenPresentationState {
        case none
        case webKit
        case handoffPending
        case nativeContainer
    }

    static let METHOD_CHANNEL_NAME_PREFIX = "com.emirkanacar/flutter_inappwebview_"

    var id: Any? // viewId
    var plugin: InAppWebViewFlutterPlugin?
    var windowId: Int64?
    var windowCreated = false
    var windowBeforeCreatedCallbacks: [() -> ()] = []
    var inAppBrowserDelegate: InAppBrowserDelegate?
    var channelDelegate: WebViewChannelDelegate?
    var settings: InAppWebViewSettings?
    var pullToRefreshControl: PullToRefreshControl?
    var findInteractionController: FindInteractionController?
    var webMessageChannels: [String: WebMessageChannel] = [:]
    var webMessageListeners: [WebMessageListener] = []
    var currentOriginalUrl: URL?
    var inFullscreen = false
    var audioMuted = false
    weak var fullscreenWindow: UIWindow? // Track the window that entered fullscreen
    private var fullscreenPresentationState: FullscreenPresentationState = .none
    private var nativeFullscreenController: IOSFullscreenWebViewController?
    private var nativeFullscreenVideoID: String?
    private var nativeFullscreenFrameInfo: WKFrameInfo?
    private var lastSeekedVideoID: String?
    private var lastSeekedFrameInfo: WKFrameInfo?
    private var lastSeekedAt: Date?
    var preventGestureDelay = false
    public let channelEventFilter = ChannelEventFilter()
    private let lifecycle = WebViewLifecycleCoordinator()
    private var windowIdJSInitializationScheduled = false
    private var windowIdJSInitializationInFlight = false
    private var windowIdJSInitializedForCurrentNavigation = false
    private var windowIdJSInitializationGeneration = 0
    private var pendingNavigationActionDecisionCount = 0
    private var pendingNavigationActionDecisionHandlers: [UUID: () -> Void] = [:]
    private var navigationActionDecisionPending: Bool {
        pendingNavigationActionDecisionCount > 0
    }
    private var pendingNavigationActionLoadRequests: [(URLRequest, URL?)] = []
    private var isLoadingPendingNavigationAction = false
    private var registeredKVOObservers: [ObjectIdentifier: Set<String>] = [:]

    var isInFullscreenPresentation: Bool {
        if fullscreenPresentationState == .nativeContainer || inFullscreen {
            return true
        }
        if #available(iOS 16.0, *) {
            return fullscreenState == .enteringFullscreen || fullscreenState == .inFullscreen
        }
        return false
    }
    
    private static var sslCertificatesMap: [String: SslCertificate] = [:] // [URL host name : SslCertificate]
    private static var credentialsProposed: [URLCredential] = []
    
    var lastScrollX: CGFloat = 0
    var lastScrollY: CGFloat = 0
    
    // Used to manage pauseTimers() and resumeTimers()
    var isPausedTimers = false
    var isPausedTimersCompletionHandler: (() -> Void)?

    var contextMenu: [String: Any]?
    var initialUserScripts: [UserScript] = []
    
    // https://github.com/mozilla-mobile/firefox-ios/blob/50531a7e9e4d459fb11d4fcb7d4322e08103501f/Client/Frontend/Browser/ContextMenuHelper.swift
    fileprivate var nativeHighlightLongPressRecognizer: UILongPressGestureRecognizer?
    fileprivate var nativeLoupeGesture: UILongPressGestureRecognizer?
    var longPressRecognizer: UILongPressGestureRecognizer!
    var recognizerForDisablingContextMenuOnLinks: UILongPressGestureRecognizer!
    var lastLongPressTouchPoint: CGPoint?
    
    var panGestureRecognizer: UIPanGestureRecognizer!
    
    var lastTouchPoint: CGPoint?
    var lastTouchPointTimestamp = Int64(Date().timeIntervalSince1970 * 1000)
    
    var contextMenuIsShowing = false
    // flag used for the workaround to trigger onCreateContextMenu event as the same on Android
    var onCreateContextMenuEventTriggeredWhenMenuDisabled = false
    
    var customIMPs: [IMP] = []

    var callAsyncJavaScriptBelowIOS14Results: [String:((Any?) -> Void)] = [:]
    var pendingCallAsyncJavaScriptResults: [String:((Any?) -> Void)] = [:]
    private var pendingEvaluateJavaScriptResults: [String:((Any?) -> Void)] = [:]
    private var evaluateJavaScriptOperationIDs: [String: UInt64] = [:]
    private var callAsyncJavaScriptOperationIDs: [String: UInt64] = [:]
    private var callAsyncJavaScriptBelowIOS14OperationIDs: [String: UInt64] = [:]
    private var nativeCallAsyncJavaScriptResults: [String: (Result<Any, Error>) -> Void] = [:]
    private var nativeCallAsyncJavaScriptOperationIDs: [String: UInt64] = [:]
    private var pendingNativeLifecycleCallbacks: [String: (Any?) -> Void] = [:]
    private var pendingNativeLifecycleOperationIDs: [String: UInt64] = [:]
    
    var oldZoomScale = Float(1.0)
    
    fileprivate var interceptOnlyAsyncAjaxRequestsPluginScript: PluginScript?

    private var exceptedBridgeSecret = NSUUID().uuidString
    private var iosFullscreenVideoSecret = NSUUID().uuidString
    private var javaScriptBridgeEnabled = true
    
    init(id: Any?, plugin: InAppWebViewFlutterPlugin?, frame: CGRect, configuration: WKWebViewConfiguration,
         contextMenu: [String: Any]?, userScripts: [UserScript] = []) {
        super.init(frame: frame, configuration: configuration)
        self.id = id
        self.plugin = plugin
        if let id = id {
            plugin?.inAppWebViewManager?.webViews[String(describing: id)] = self
        }
        if let id = id, let registrar = plugin?.registrar {
            let channel = FlutterMethodChannel(name: InAppWebView.METHOD_CHANNEL_NAME_PREFIX + String(describing: id),
                                               binaryMessenger: registrar.messenger())
            self.channelDelegate = WebViewChannelDelegate(webView: self, channel: channel)
        }
        self.contextMenu = contextMenu
        self.initialUserScripts = userScripts
        uiDelegate = self
        navigationDelegate = self
        scrollView.delegate = self
        longPressRecognizer = UILongPressGestureRecognizer()
        longPressRecognizer.delegate = self
        longPressRecognizer.addTarget(self, action: #selector(longPressGestureDetected))
        recognizerForDisablingContextMenuOnLinks = UILongPressGestureRecognizer()
        recognizerForDisablingContextMenuOnLinks.delegate = self
        recognizerForDisablingContextMenuOnLinks.addTarget(self, action: #selector(longPressGestureDetected))
        recognizerForDisablingContextMenuOnLinks?.minimumPressDuration = 0.45
        panGestureRecognizer = UIPanGestureRecognizer()
        panGestureRecognizer.delegate = self
        panGestureRecognizer.addTarget(self, action: #selector(endDraggingDetected))
    }
    
    override public var frame: CGRect {
        get {
            return super.frame
        }
        set {
            super.frame = newValue
            resetScrollViewContentInset()
            if !_scrollViewContentInsetAdjusted &&
                (_scrollViewZoomScaleBeforeKeyboard != nil ||
                    _scrollViewContentOffsetBeforeKeyboard != nil) {
                restoreScrollViewViewportAfterKeyboard(refreshFrame: false)
            }
        }
    }

    private func resetScrollViewContentInset() {
        scrollView.contentInset = .zero
        if #available(iOS 11, *) {
            // Above iOS 11, adjust contentInset to compensate the adjustedContentInset so the sum will
            // always be 0.
            if scrollView.adjustedContentInset != .zero {
                let insetToAdjust = scrollView.adjustedContentInset
                scrollView.contentInset = UIEdgeInsets(top: -insetToAdjust.top, left: -insetToAdjust.left,
                                                       bottom: -insetToAdjust.bottom, right: -insetToAdjust.right)
            }
        }
    }

    private func restoreScrollViewViewportAfterKeyboard(refreshFrame: Bool = true) {
        resetScrollViewContentInset()

        if let zoomScale = _scrollViewZoomScaleBeforeKeyboard {
            scrollView.setZoomScale(zoomScale, animated: false)
        }
        if let contentOffset = _scrollViewContentOffsetBeforeKeyboard {
            scrollView.setContentOffset(contentOffset, animated: false)
        }

        // Reapply the current frame so WebKit recalculates its visual viewport
        // after UIKit has finished changing the keyboard-related layout.
        if refreshFrame {
            let currentFrame = frame
            frame = currentFrame
        }
        setNeedsLayout()
        layoutIfNeeded()
    }

    // Fix https://github.com/pichillilorenzo/flutter_inappwebview/issues/1947
    private var _scrollViewContentInsetAdjusted = false
    private var _scrollViewZoomScaleBeforeKeyboard: CGFloat?
    private var _scrollViewContentOffsetBeforeKeyboard: CGPoint?
    private var _scrollChangedUpdatePending = false
    private var _pendingScrollStartedByUser = false
    private var _pendingOldContentOffset: CGPoint?
    private var _contentSizeChangedUpdatePending = false
    private var _pendingOldContentSize: CGSize?
    private var _lastReportedProgress: Int?
    @objc func keyboardWillShow(notification: NSNotification) {
        // UIResponder.keyboardWillShowNotification will be fired also
        // when changing focus between HTML inputs with the keyboard already open
        if (scrollView.adjustedContentInset != .zero) {
            // if resizeToAvoidBottomInset is false on Flutter side,
            // scrollView.adjustedContentInset.bottom will be > 0
            if scrollView.adjustedContentInset.bottom > 0 {
                // if the scrollView.contentInset has already been fixed, do nothing
                if !_scrollViewContentInsetAdjusted {
                    _scrollViewContentInsetAdjusted = true
                    _scrollViewZoomScaleBeforeKeyboard = scrollView.zoomScale
                    _scrollViewContentOffsetBeforeKeyboard = scrollView.contentOffset
                    let insetToAdjust = scrollView.adjustedContentInset
                    scrollView.contentInset = UIEdgeInsets(top: -insetToAdjust.top, left: -insetToAdjust.left,
                                                           bottom: -insetToAdjust.bottom, right: -insetToAdjust.right)
                }
            } else {
                scrollView.contentInset = .zero
            }
        }
    }
    @objc func keyboardWillHide(notification: NSNotification) {
        _scrollViewContentInsetAdjusted = false
    }

    @objc func keyboardDidHide(notification: NSNotification) {
        // Wait for UIKit's final keyboard layout pass before reading
        // adjustedContentInset. Restoring from keyboardWillHide can capture the
        // stale keyboard inset and leave the WebView scrolled short of its end.
        DispatchQueue.main.async { [weak self] in
            guard let self = self,
                  self.lifecycle.acceptsCallbacks,
                  !self._scrollViewContentInsetAdjusted else {
                return
            }
            self.restoreScrollViewViewportAfterKeyboard()

            // Flutter may apply the final platform-view frame on the next main
            // queue turn after UIKit posts keyboardDidHide. Refresh once more
            // after that layout pass so WKWebView sees the restored viewport.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { [weak self] in
                guard let self = self,
                      self.lifecycle.acceptsCallbacks,
                      !self._scrollViewContentInsetAdjusted else {
                    return
                }
                self.restoreScrollViewViewportAfterKeyboard()
                self._scrollViewZoomScaleBeforeKeyboard = nil
                self._scrollViewContentOffsetBeforeKeyboard = nil
            }
        }
    }

    @objc func keyboardWillShowForInputAccessoryView(notification: NSNotification) {
        guard settings?.disableInputAccessoryView == true else {
            return
        }

        reloadInputViewsForWebViewHierarchy()
        DispatchQueue.main.async { [weak self] in
            guard let self = self, self.lifecycle.acceptsCallbacks else { return }
            self.reloadInputViewsForWebViewHierarchy()
        }
    }
    
    required public init(coder aDecoder: NSCoder) {
        super.init(coder: aDecoder)!
    }

    public func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer) -> Bool {
        return true
    }
    
    // BVC KVO events for all changes on the webview will call this.
    // It is called frequently during a page load (particularly on progress changes and URL changes).
    // WKContentView gesture setup is asynchronous, but it has completed by the time
    // the webview is ready to load a URL. After this has happened, we can override the gesture.
    func replaceGestureHandlerIfNeeded() {
        DispatchQueue.main.async { [weak self] in
            guard let self = self, self.lifecycle.acceptsCallbacks else { return }
            if self.gestureRecognizerWithDescriptionFragment("InAppWebView") == nil {
                self.replaceWebViewLongPress()
            }
        }
    }

    private func scheduleScrollChangedUpdate() {
        if _scrollChangedUpdatePending {
            return
        }
        _scrollChangedUpdatePending = true
        DispatchQueue.main.async { [weak self] in
            guard let self = self,
                  self.lifecycle.acceptsCallbacks,
                  self._scrollChangedUpdatePending else {
                return
            }
            self._scrollChangedUpdatePending = false
            let startedByUser = self._pendingScrollStartedByUser
            let oldContentOffset = self._pendingOldContentOffset
            self._pendingScrollStartedByUser = false
            self._pendingOldContentOffset = nil
            self.onScrollChanged(startedByUser: startedByUser, oldContentOffset: oldContentOffset)
        }
    }

    private func scheduleContentSizeChangedUpdate(oldContentSize: CGSize) {
        if _contentSizeChangedUpdatePending {
            return
        }
        _contentSizeChangedUpdatePending = true
        _pendingOldContentSize = oldContentSize
        DispatchQueue.main.async { [weak self] in
            guard let self = self,
                  self.lifecycle.acceptsCallbacks,
                  self._contentSizeChangedUpdatePending else {
                return
            }
            self._contentSizeChangedUpdatePending = false
            let pendingOldContentSize = self._pendingOldContentSize
            self._pendingOldContentSize = nil
            if let pendingOldContentSize = pendingOldContentSize {
                self.onContentSizeChanged(oldContentSize: pendingOldContentSize)
            }
        }
    }
    
    private func replaceWebViewLongPress() {
        // WebKit installs gesture handlers async. If `replaceWebViewLongPress` is called after a wkwebview in most cases a small delay is sufficient
        // See also https://bugs.webkit.org/show_bug.cgi?id=193366
        nativeHighlightLongPressRecognizer = gestureRecognizerWithDescriptionFragment("action=_highlightLongPressRecognized:")
        nativeLoupeGesture = gestureRecognizerWithDescriptionFragment("action=loupeGesture:")

        if let nativeLongPressRecognizer = gestureRecognizerWithDescriptionFragment("action=_longPressRecognized:") {
            nativeLongPressRecognizer.removeTarget(nil, action: nil)
            nativeLongPressRecognizer.addTarget(self, action: #selector(self.longPressGestureDetected))
        }
    }
    
    private func gestureRecognizerWithDescriptionFragment(_ descriptionFragment: String) -> UILongPressGestureRecognizer? {
        let result = self.scrollView.subviews.compactMap({ $0.gestureRecognizers }).joined().first(where: {
            return (($0 as? UILongPressGestureRecognizer) != nil) && $0.description.contains(descriptionFragment)
        })
        return result as? UILongPressGestureRecognizer
    }
    
    @objc func longPressGestureDetected(_ sender: UIGestureRecognizer) {
        if sender.state == .cancelled {
            return
        }

        guard sender.state == .began else {
            return
        }
        
        if sender == recognizerForDisablingContextMenuOnLinks,
           let settings = settings, !settings.disableLongPressContextMenuOnLinks {
            return
        }
        
        if sender == longPressRecognizer {
            // To prevent the tapped link from proceeding with navigation, "cancel" the native WKWebView
            // `_highlightLongPressRecognizer`. This preserves the original behavior as seen here:
            // https://github.com/WebKit/webkit/blob/d591647baf54b4b300ca5501c21a68455429e182/Source/WebKit/UIProcess/ios/WKContentViewInteraction.mm#L1600-L1614
            if let nativeHighlightLongPressRecognizer = nativeHighlightLongPressRecognizer,
                nativeHighlightLongPressRecognizer.isEnabled {
                nativeHighlightLongPressRecognizer.isEnabled = false
                nativeHighlightLongPressRecognizer.isEnabled = true
            }
        }

        //Finding actual touch location in webView
        var touchLocation = sender.location(in: self)
        touchLocation.x -= scrollView.contentInset.left
        touchLocation.y -= scrollView.contentInset.top
        touchLocation.x /= scrollView.zoomScale
        touchLocation.y /= scrollView.zoomScale

        lastLongPressTouchPoint = touchLocation

        evaluateJavaScript("window.\(JavaScriptBridgeJS.get_JAVASCRIPT_BRIDGE_NAME())._findElementsAtPoint(\(touchLocation.x),\(touchLocation.y))", completionHandler: { [weak self] (value, error) in
            guard let self = self, self.lifecycle.acceptsCallbacks else { return }
            if error != nil {
                print("Long press gesture recognizer error: \(error?.localizedDescription ?? "")")
            } else if let value = value as? [String: Any?] {
                let hitTestResult = HitTestResult.fromMap(map: value)!
                self.nativeLoupeGesture = self.gestureRecognizerWithDescriptionFragment("action=loupeGesture:")
                
                if sender == self.recognizerForDisablingContextMenuOnLinks,
                   hitTestResult.type.rawValue > HitTestResultType.unknownType.rawValue,
                   hitTestResult.type.rawValue < HitTestResultType.editTextType.rawValue {
                    self.nativeLoupeGesture?.isEnabled = false
                    self.nativeLoupeGesture?.isEnabled = true
                } else {
                    self.channelDelegate?.onLongPressHitTestResult(hitTestResult: hitTestResult)
                }
            } else if sender == self.longPressRecognizer {
                self.channelDelegate?.onLongPressHitTestResult(hitTestResult: HitTestResult(type: .unknownType, extra: nil))
            }
        })
    }
    
    public override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        lastTouchPoint = point
        lastTouchPointTimestamp = Int64(Date().timeIntervalSince1970 * 1000)
        SharedLastTouchPointTimestamp[self] = lastTouchPointTimestamp
        
        // re-build context menu items for the current webview
        UIMenuController.shared.menuItems = []
        if let menu = self.contextMenu {
            if let menuItems = menu["menuItems"] as? [[String : Any]] {
                for menuItem in menuItems {
                    let id = menuItem["id"]!
                    let title = menuItem["title"] as! String
                    let targetMethodName = "onContextMenuActionItemClicked-" + String(self.hash) + "-" +
                                            (id is Int64 ? String(id as! Int64) : id as! String)
                    if !self.responds(to: Selector(targetMethodName)) {
                        let customAction: () -> Void = {
                            self.channelDelegate?.onContextMenuActionItemClicked(id: id, title: title)
                            if #available(iOS 16.0, *) {
                                if #unavailable(iOS 16.4) {
                                    self.onHideContextMenu()
                                }
                            }
                        }
                        let castedCustomAction: AnyObject = unsafeBitCast(customAction as @convention(block) () -> Void, to: AnyObject.self)
                        let swizzledImplementation = imp_implementationWithBlock(castedCustomAction)
                        class_addMethod(InAppWebView.self, Selector(targetMethodName), swizzledImplementation, nil)
                        self.customIMPs.append(swizzledImplementation)
                    }
                    let item = UIMenuItem(title: title, action: Selector(targetMethodName))
                    UIMenuController.shared.menuItems!.append(item)
                }
            }
        }
        
        // https://github.com/pichillilorenzo/flutter_inappwebview/pull/1665
        if preventGestureDelay, let gestures = superview?.superview?.gestureRecognizers {
            for gesture in gestures {
                let gestureType = NSStringFromClass(type(of: gesture))
                if gestureType == "DelayingGestureRecognizer" || gestureType == "FlutterDelayingGestureRecognizer" {
                    gesture.isEnabled = false
                }
            }
        }
        
        return super.hitTest(point, with: event)
    }
    
    @available(iOS 13.0, *)
    public override func buildMenu(with builder: UIMenuBuilder) {
        if #available(iOS 16.0, *) {
            if let menu = contextMenu {
                let contextMenuSettings = ContextMenuSettings()
                if let contextMenuSettingsMap = menu["settings"] as? [String: Any?] {
                    let _ = contextMenuSettings.parse(settings: contextMenuSettingsMap)
                    if contextMenuSettings.hideDefaultSystemContextMenuItems {
                        builder.remove(menu: .lookup)
                    }
                }
            }
            
            if #unavailable(iOS 16.4), settings?.disableContextMenu == false {
                contextMenuIsShowing = false
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
                    guard let self = self, self.lifecycle.acceptsCallbacks else { return }
                    self.onCreateContextMenu()
                }
            }
        }
        super.buildMenu(with: builder)
    }
    
    @available(iOS 16.4, *)
    public func webView(_ webView: WKWebView, willPresentEditMenuWithAnimator animator: UIEditMenuInteractionAnimating) {
        onCreateContextMenu()
    }
    
    @available(iOS 16.4, *)
    public func webView(_ webView: WKWebView, willDismissEditMenuWithAnimator animator: UIEditMenuInteractionAnimating) {
        onHideContextMenu()
    }
    
    public override func canPerformAction(_ action: Selector, withSender sender: Any?) -> Bool {
        var needCheck = sender is UIMenuController
        if #available(iOS 13.0, *) {
            needCheck = sender is UIMenuElement || sender is UIMenuController
        }
        
        if needCheck {
            if settings?.disableContextMenu == true {
                if !onCreateContextMenuEventTriggeredWhenMenuDisabled {
                    // workaround to trigger onCreateContextMenu event as the same on Android
                    onCreateContextMenu()
                    onCreateContextMenuEventTriggeredWhenMenuDisabled = true
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
                        guard let self = self, self.lifecycle.acceptsCallbacks else { return }
                        self.onCreateContextMenuEventTriggeredWhenMenuDisabled = false
                    }
                }
                return false
            }
            
            if let menu = contextMenu {
                let contextMenuSettings = ContextMenuSettings()
                if let contextMenuSettingsMap = menu["settings"] as? [String: Any?] {
                    let _ = contextMenuSettings.parse(settings: contextMenuSettingsMap)
                    if !action.description.starts(with: "onContextMenuActionItemClicked-") && contextMenuSettings.hideDefaultSystemContextMenuItems {
                        return false
                    }
                }
            }
            
            if contextMenuIsShowing, !action.description.starts(with: "onContextMenuActionItemClicked-") {
                let id = action.description.compactMap({ $0.asciiValue?.description }).joined()
                channelDelegate?.onContextMenuActionItemClicked(id: id, title: action.description)
                if #available(iOS 16.0, *) {
                    if #unavailable(iOS 16.4) {
                        onHideContextMenu()
                    }
                }
            }
        }
        return super.canPerformAction(action, withSender: sender)
    }
    
    // For some reasons, using the scrollViewDidEndDragging event, in some rare cases, could block
    // the scroll gesture
    @objc func endDraggingDetected() {
        // detect end dragging
        if panGestureRecognizer.state == .ended {
            // fix for pull-to-refresh jittering when the touch drag event is held
            if let pullToRefreshControl = pullToRefreshControl,
               pullToRefreshControl.shouldCallOnRefresh {
                pullToRefreshControl.onRefresh()
            }
        }
    }

    public func prepare() {
        guard lifecycle.beginPreparing() else { return }
        lifecycle.markAttached()
        windowIdJSInitializationGeneration += 1
        windowIdJSInitializationScheduled = false
        windowIdJSInitializationInFlight = false
        windowIdJSInitializedForCurrentNavigation = false

        NotificationCenter.default.addObserver(self, selector: #selector(keyboardWillShowForInputAccessoryView(notification:)),
                                               name: UIResponder.keyboardWillShowNotification,
                                               object: nil)

        if #available(iOS 17.2, *) {
            // Fix https://github.com/pichillilorenzo/flutter_inappwebview/issues/1947
            NotificationCenter.default.addObserver(self, selector: #selector(keyboardWillShow(notification:)),
                                                   name: UIResponder.keyboardWillShowNotification,
                                                   object: nil)
            NotificationCenter.default.addObserver(self, selector: #selector(keyboardWillHide(notification:)),
                                                   name: UIResponder.keyboardWillHideNotification,
                                                   object: nil)
            NotificationCenter.default.addObserver(self, selector: #selector(keyboardDidHide(notification:)),
                                                   name: UIResponder.keyboardDidHideNotification,
                                                   object: nil)
        }
        
        scrollView.addGestureRecognizer(self.longPressRecognizer)
        scrollView.addGestureRecognizer(self.recognizerForDisablingContextMenuOnLinks)
        scrollView.addGestureRecognizer(self.panGestureRecognizer)
        registerKVOObserver(scrollView, keyPath: #keyPath(UIScrollView.contentOffset), options: [.new, .old])
        registerKVOObserver(scrollView, keyPath: #keyPath(UIScrollView.zoomScale), options: [.new, .old])
        registerKVOObserver(scrollView, keyPath: #keyPath(UIScrollView.contentSize), options: [.new, .old])

        registerKVOObserver(self, keyPath: #keyPath(WKWebView.estimatedProgress), options: .new)

        registerKVOObserver(self, keyPath: #keyPath(WKWebView.url), options: [.new, .old])

        registerKVOObserver(self, keyPath: #keyPath(WKWebView.title), options: [.new, .old])

        if #available(iOS 15.0, *) {
            registerKVOObserver(self, keyPath: #keyPath(WKWebView.cameraCaptureState), options: [.new, .old])

            registerKVOObserver(self, keyPath: #keyPath(WKWebView.microphoneCaptureState), options: [.new, .old])
        }
        
        if #unavailable(iOS 16.0) {
            NotificationCenter.default.addObserver(
                self,
                selector: #selector(onCreateContextMenu),
                name: UIMenuController.willShowMenuNotification,
                object: nil)
            
            NotificationCenter.default.addObserver(
                self,
                selector: #selector(onHideContextMenu),
                name: UIMenuController.didHideMenuNotification,
                object: nil)
        }
        
        // KVO observer for fullscreenState on iOS 16.0+
        // NOTE: As of iOS 26, KVO for fullscreenState doesn't reliably fire.
        // The UIWindow notifications below serve as the primary fullscreen detection mechanism.
        if #available(iOS 16.0, *) {
            registerKVOObserver(self, keyPath: #keyPath(WKWebView.fullscreenState), options: [.new, .old])
        }
        if #available(iOS 18.0, *) {
            registerKVOObserver(self, keyPath: "isWritingToolsActive", options: [.new, .old])
        }
        
        // Also listen for UIWindow notifications as a fallback for fullscreen detection
        // (works for iframe-based video fullscreen like YouTube)
        NotificationCenter.default.addObserver(self,
                                               selector: #selector(onEnterFullscreen(_:)),
                                               name: UIWindow.didBecomeVisibleNotification,
                                               object: nil)
        
        NotificationCenter.default.addObserver(self,
                                               selector: #selector(onExitFullscreen(_:)),
                                               name: UIWindow.didBecomeHiddenNotification,
                                               object: nil)
        
        if let settings = settings {
            isUserInteractionEnabled = settings.isUserInteractionEnabled
            
            if let viewAlpha = settings.alpha {
                alpha = CGFloat(viewAlpha)
            }
            
            javaScriptBridgeEnabled = settings.javaScriptBridgeEnabled
            if let javaScriptBridgeOriginAllowList = settings.javaScriptBridgeOriginAllowList, javaScriptBridgeOriginAllowList.isEmpty {
                // an empty list means that the JavaScript Bridge is not allowed for any origin.
                javaScriptBridgeEnabled = false
            }
            
            if settings.transparentBackground {
                isOpaque = false
                backgroundColor = UIColor.clear
                scrollView.backgroundColor = UIColor.clear
            }
            
            // prevent webView from bouncing
            if settings.disallowOverScroll {
                if responds(to: #selector(getter: scrollView)) {
                    scrollView.bounces = false
                }
                else {
                    for subview: UIView in subviews {
                        if subview is UIScrollView {
                            (subview as! UIScrollView).bounces = false
                        }
                    }
                }
            }
            
            if #available(iOS 11.0, *) {
                accessibilityIgnoresInvertColors = settings.accessibilityIgnoresInvertColors
                scrollView.contentInsetAdjustmentBehavior =
                    UIScrollView.ContentInsetAdjustmentBehavior.init(rawValue: settings.contentInsetAdjustmentBehavior)!
            }
            
            allowsBackForwardNavigationGestures = settings.allowsBackForwardNavigationGestures
            if #available(iOS 9.0, *) {
                allowsLinkPreview = settings.allowsLinkPreview
                if !settings.userAgent.isEmpty {
                    customUserAgent = settings.userAgent
                }
            }
            
            if #available(iOS 13.0, *) {
                scrollView.automaticallyAdjustsScrollIndicatorInsets = settings.automaticallyAdjustsScrollIndicatorInsets
            }
            
            scrollView.showsVerticalScrollIndicator = !settings.disableVerticalScroll
            scrollView.showsHorizontalScrollIndicator = !settings.disableHorizontalScroll
            scrollView.showsVerticalScrollIndicator = settings.verticalScrollBarEnabled
            scrollView.showsHorizontalScrollIndicator = settings.horizontalScrollBarEnabled
            scrollView.isScrollEnabled = !(settings.disableVerticalScroll && settings.disableHorizontalScroll)
            scrollView.isDirectionalLockEnabled = settings.isDirectionalLockEnabled

            scrollView.decelerationRate = Util.getDecelerationRate(type: settings.decelerationRate)
            scrollView.alwaysBounceVertical = settings.alwaysBounceVertical
            scrollView.alwaysBounceHorizontal = settings.alwaysBounceHorizontal
            scrollView.scrollsToTop = settings.scrollsToTop
            scrollView.isPagingEnabled = settings.isPagingEnabled
            scrollView.maximumZoomScale = CGFloat(settings.maximumZoomScale)
            scrollView.minimumZoomScale = CGFloat(settings.minimumZoomScale)
            
            if #available(iOS 14.0, *) {
                mediaType = settings.mediaType
                pageZoom = CGFloat(settings.pageZoom)
            }
            
            if #available(iOS 15.0, *) {
                if let underPageBackgroundColor = settings.underPageBackgroundColor, !underPageBackgroundColor.isEmpty {
                    self.underPageBackgroundColor = UIColor(hexString: underPageBackgroundColor)
                }
            }
            
            if #available(iOS 15.5, *) {
                if let minViewportInset = settings.minimumViewportInset, let maxViewportInset = settings.maximumViewportInset {
                    setMinimumViewportInset(minViewportInset, maximumViewportInset: maxViewportInset)
                }
            }
            
            if #available(iOS 16.0, *) {
                isFindInteractionEnabled = settings.isFindInteractionEnabled
            }
            
            if #available(iOS 16.4, *) {
                isInspectable = settings.isInspectable
            }

            if #available(iOS 26.0, *) {
                if let insets = settings.obscuredContentInsets {
                    obscuredContentInsets = insets
                }
                applyConversationContext(settings.conversationContext)
            }
            
            if settings.clearCache {
                clearCache()
            }
        }
        
        prepareAndAddUserScripts()
        
        if windowId != nil {
            // The new created window webview has the same WKWebViewConfiguration variable reference.
            // So, we cannot set another WKWebViewConfiguration for it unfortunately!
            // This is a limitation of the official WebKit API.
            lifecycle.markReady()
            return
        }
        
        configuration.preferences = WKPreferences()
        if let settings = settings {
            if #available(iOS 9.0, *) {
                configuration.allowsAirPlayForMediaPlayback = settings.allowsAirPlayForMediaPlayback
                configuration.allowsPictureInPictureMediaPlayback = settings.allowsPictureInPictureMediaPlayback
            }
            
            configuration.preferences.javaScriptCanOpenWindowsAutomatically = settings.javaScriptCanOpenWindowsAutomatically
            configuration.preferences.minimumFontSize = CGFloat(settings.minimumFontSize)
            
            if #available(iOS 13.0, *) {
                configuration.preferences.isFraudulentWebsiteWarningEnabled = settings.isFraudulentWebsiteWarningEnabled
                configuration.defaultWebpagePreferences.preferredContentMode = WKWebpagePreferences.ContentMode(rawValue: settings.preferredContentMode)!
            }
            
            configuration.preferences.javaScriptEnabled = settings.javaScriptEnabled
            if #available(iOS 14.0, *) {
                configuration.defaultWebpagePreferences.allowsContentJavaScript = settings.javaScriptEnabled
                applyLockdownMode(to: configuration.defaultWebpagePreferences)
            }
            
            if #available(iOS 15.0, *) {
                configuration.preferences.isTextInteractionEnabled = settings.isTextInteractionEnabled
            }
            if #available(iOS 15.4, *) {
                configuration.preferences.isSiteSpecificQuirksModeEnabled = settings.isSiteSpecificQuirksModeEnabled
                configuration.preferences.isElementFullscreenEnabled = settings.isElementFullscreenEnabled
            }
            if #available(iOS 16.4, *) {
                configuration.preferences.shouldPrintBackgrounds = settings.shouldPrintBackgrounds
            }
        }
    }
    
    public func prepareAndAddUserScripts() -> Void {
        if windowId != nil {
            // The new created window webview has the same WKWebViewConfiguration variable reference.
            // So, we cannot set another WKWebViewConfiguration for it unfortunately!
            // This is a limitation of the official WebKit API.
            return
        }
        configuration.userContentController.initialize()

        if settings?.disableAutocorrection == true {
            configuration.userContentController.addPluginScript(
                DisableAutocorrectionJS.DISABLE_AUTOCORRECTION_JS_PLUGIN_SCRIPT(
                    allowedOriginRules: settings?.pluginScriptsOriginAllowList,
                    forMainFrameOnly: settings?.pluginScriptsForMainFrameOnly ?? false
                )
            )
        }

        if #available(iOS 26.0, *) {
            configuration.userContentController.addPluginScript(
                IOSFullscreenVideoJS.pluginScript(
                    enabled: settings?.useNativeFullscreenContainer ?? true,
                    allowedOriginRules: settings?.pluginScriptsOriginAllowList,
                    messageSecret: iosFullscreenVideoSecret
                )
            )
        }

        if let applePayAPIEnabled = settings?.applePayAPIEnabled, applePayAPIEnabled {
            return
        }

        let callAsyncJavaScriptResultHandlerName = CallAsyncJavaScriptBelowIOS14WrapperJS.RESULT_MESSAGE_HANDLER_NAME
        configuration.userContentController.removeScriptMessageHandler(forName: callAsyncJavaScriptResultHandlerName)
        configuration.userContentController.add(self, name: callAsyncJavaScriptResultHandlerName)

        if javaScriptBridgeEnabled {
            let pluginScriptsOriginAllowList = settings?.pluginScriptsOriginAllowList
            let pluginScriptsForMainFrameOnly = settings?.pluginScriptsForMainFrameOnly ?? true
            
            let javaScriptBridgeOriginAllowList = settings?.javaScriptBridgeOriginAllowList ?? pluginScriptsOriginAllowList
            let javaScriptBridgeForMainFrameOnly = settings?.javaScriptBridgeForMainFrameOnly ?? pluginScriptsForMainFrameOnly
            
            // No Promise polyfill: WebKit on iOS 15+ ships a native Promise in every
            // content world, so the guarded polyfill never ran and only cost a parse.
            configuration.userContentController.addPluginScript(JavaScriptBridgeJS.JAVASCRIPT_BRIDGE_JS_PLUGIN_SCRIPT(expectedBridgeSecret: exceptedBridgeSecret, allowedOriginRules: javaScriptBridgeOriginAllowList, forMainFrameOnly: javaScriptBridgeForMainFrameOnly))
            // Without a Dart onConsoleMessage listener the console hook would only
            // stringify, post, and resolve every console call for nothing.
            if !channelEventFilter.isSkipped("onConsoleMessage") {
                configuration.userContentController.addPluginScript(ConsoleLogJS.CONSOLE_LOG_JS_PLUGIN_SCRIPT(allowedOriginRules: pluginScriptsOriginAllowList))
            }
            configuration.userContentController.addPluginScript(PrintJS.PRINT_JS_PLUGIN_SCRIPT(allowedOriginRules: pluginScriptsOriginAllowList, forMainFrameOnly: pluginScriptsForMainFrameOnly))
            configuration.userContentController.addPluginScript(OnWindowBlurEventJS.ON_WINDOW_BLUR_EVENT_JS_PLUGIN_SCRIPT(allowedOriginRules: pluginScriptsOriginAllowList))
            configuration.userContentController.addPluginScript(OnWindowFocusEventJS.ON_WINDOW_FOCUS_EVENT_JS_PLUGIN_SCRIPT(allowedOriginRules: pluginScriptsOriginAllowList))
            configuration.userContentController.addPluginScript(FindElementsAtPointJS.FIND_ELEMENTS_AT_POINT_JS_PLUGIN_SCRIPT(allowedOriginRules: pluginScriptsOriginAllowList))
            configuration.userContentController.addPluginScript(LastTouchedAnchorOrImageJS.LAST_TOUCHED_ANCHOR_OR_IMAGE_JS_PLUGIN_SCRIPT(allowedOriginRules: pluginScriptsOriginAllowList))
            configuration.userContentController.addPluginScript(FindTextHighlightJS.FIND_TEXT_HIGHLIGHT_JS_PLUGIN_SCRIPT(allowedOriginRules: pluginScriptsOriginAllowList))
            configuration.userContentController.addPluginScript(OriginalViewPortMetaTagContentJS.ORIGINAL_VIEWPORT_METATAG_CONTENT_JS_PLUGIN_SCRIPT(allowedOriginRules: pluginScriptsOriginAllowList))
            if let settings = settings {
                interceptOnlyAsyncAjaxRequestsPluginScript = InterceptAjaxRequestJS.createInterceptOnlyAsyncAjaxRequestsPluginScript(onlyAsync: settings.interceptOnlyAsyncAjaxRequests,
                                                                                                                                     allowedOriginRules: pluginScriptsOriginAllowList, forMainFrameOnly: pluginScriptsForMainFrameOnly)
                if settings.useShouldInterceptAjaxRequest {
                    if let interceptOnlyAsyncAjaxRequestsPluginScript = interceptOnlyAsyncAjaxRequestsPluginScript {
                        configuration.userContentController.addPluginScript(interceptOnlyAsyncAjaxRequestsPluginScript)
                    }
                    configuration.userContentController.addPluginScript(InterceptAjaxRequestJS.INTERCEPT_AJAX_REQUEST_JS_PLUGIN_SCRIPT(allowedOriginRules: pluginScriptsOriginAllowList,
                                                                                                                                       forMainFrameOnly: pluginScriptsForMainFrameOnly,
                                                                                                                                       initialUseOnAjaxReadyStateChange: settings.useOnAjaxReadyStateChange,
                                                                                                                                       initialUseOnAjaxProgress: settings.useOnAjaxProgress))
                }
                if settings.useShouldInterceptFetchRequest {
                    configuration.userContentController.addPluginScript(InterceptFetchRequestJS.INTERCEPT_FETCH_REQUEST_JS_PLUGIN_SCRIPT(allowedOriginRules: pluginScriptsOriginAllowList, forMainFrameOnly: pluginScriptsForMainFrameOnly))
                }
                if settings.useOnLoadResource {
                    configuration.userContentController.addPluginScript(OnLoadResourceJS.ON_LOAD_RESOURCE_JS_PLUGIN_SCRIPT(allowedOriginRules: pluginScriptsOriginAllowList, forMainFrameOnly: pluginScriptsForMainFrameOnly))
                }
                if !settings.supportZoom {
                    configuration.userContentController.addPluginScript(SupportZoomJS.NOT_SUPPORT_ZOOM_JS_PLUGIN_SCRIPT(allowedOriginRules: pluginScriptsOriginAllowList))
                } else if settings.enableViewportScale {
                    configuration.userContentController.addPluginScript(EnableViewportScaleJS.ENABLE_VIEWPORT_SCALE_JS_PLUGIN_SCRIPT(allowedOriginRules: pluginScriptsOriginAllowList))
                }
            }
        }
        configuration.userContentController.addUserOnlyScripts(initialUserScripts)
        configuration.userContentController.sync(scriptMessageHandler: self)
    }
    
    public static func preWKWebViewConfiguration(settings: InAppWebViewSettings?) -> WKWebViewConfiguration {
        let configuration = WKWebViewConfiguration()
        // initialzie WKUserContentController here to fix possible "undefined is not an object (evaluating 'window.webkit.messageHandlers')" javascript error
        configuration.userContentController = WKUserContentController()
        configuration.processPool = WKProcessPoolManager.sharedProcessPool
        
        if let settings = settings {
            configuration.allowsInlineMediaPlayback = settings.allowsInlineMediaPlayback
            configuration.suppressesIncrementalRendering = settings.suppressesIncrementalRendering
            configuration.selectionGranularity = WKSelectionGranularity.init(rawValue: settings.selectionGranularity)!
            
            if settings.allowUniversalAccessFromFileURLs {
                configuration.setValue(settings.allowUniversalAccessFromFileURLs, forKey: "allowUniversalAccessFromFileURLs")
            }
            
            if settings.allowFileAccessFromFileURLs {
                configuration.preferences.setValue(settings.allowFileAccessFromFileURLs, forKey: "allowFileAccessFromFileURLs")
            }
            
            if #available(iOS 9.0, *) {
                if settings.incognito {
                    configuration.websiteDataStore = WKWebsiteDataStore.nonPersistent()
                } else if #available(iOS 17.0, *),
                          let containerId = settings.containerId,
                          let identifier = UUID(uuidString: containerId) {
                    configuration.websiteDataStore = WKWebsiteDataStore(forIdentifier: identifier)
                } else if settings.cacheEnabled {
                    configuration.websiteDataStore = WKWebsiteDataStore.default()
                }
                if !settings.applicationNameForUserAgent.isEmpty {
                    if let applicationNameForUserAgent = configuration.applicationNameForUserAgent {
                        configuration.applicationNameForUserAgent = applicationNameForUserAgent + " " + settings.applicationNameForUserAgent
                    }
                }
            }
            
            if #available(iOS 10.0, *) {
                configuration.ignoresViewportScaleLimits = settings.ignoresViewportScaleLimits
                
                var dataDetectorTypes = WKDataDetectorTypes.init(rawValue: 0)
                for type in settings.dataDetectorTypes {
                    let dataDetectorType = Util.getDataDetectorType(type: type)
                    dataDetectorTypes = WKDataDetectorTypes(rawValue: dataDetectorTypes.rawValue | dataDetectorType.rawValue)
                }
                configuration.dataDetectorTypes = dataDetectorTypes
                
                configuration.mediaTypesRequiringUserActionForPlayback = settings.mediaPlaybackRequiresUserGesture ? .all : []
            } else {
                // Fallback on earlier versions
                configuration.mediaPlaybackRequiresUserAction = settings.mediaPlaybackRequiresUserGesture
            }
            
            if #available(iOS 11.0, *) {
                for scheme in settings.resourceCustomSchemes {
                    configuration.setURLSchemeHandler(CustomSchemeHandler(), forURLScheme: scheme)
                }
                if settings.sharedCookiesEnabled {
                    // More info to sending cookies with WKWebView
                    // https://stackoverflow.com/questions/26573137/can-i-set-the-cookies-to-be-used-by-a-wkwebview/26577303#26577303
                    // Set Cookies in iOS 11 and above, initialize websiteDataStore before setting cookies
                    // See also https://forums.developer.apple.com/thread/97194
                    // check if websiteDataStore has not been initialized before
                    if(!settings.incognito && !settings.cacheEnabled) {
                        configuration.websiteDataStore = WKWebsiteDataStore.nonPersistent()
                    }
                    for cookie in HTTPCookieStorage.shared.cookies ?? [] {
                        configuration.websiteDataStore.httpCookieStore.setCookie(cookie, completionHandler: nil)
                    }
                }
            }

            // After every data store choice above, including sharedCookiesEnabled.
            if #available(iOS 17.0, *) {
                ProxyManager.applyProxy(settings: settings.proxySettings,
                                        to: configuration.websiteDataStore)
            }
            
            if #available(iOS 14.0, *) {
                configuration.limitsNavigationsToAppBoundDomains = settings.limitsNavigationsToAppBoundDomains
            }
            
            if #available(iOS 15.0, *) {
                configuration.upgradeKnownHostsToHTTPS = settings.upgradeKnownHostsToHTTPS
            }
            if #available(iOS 18.0, *),
               let writingToolsBehavior = settings.writingToolsBehavior,
               let behavior = UIWritingToolsBehavior(rawValue: writingToolsBehavior) {
                configuration.writingToolsBehavior = behavior
            }
            if #available(iOS 17.0, *) {
                configuration.allowsInlinePredictions = settings.allowsInlinePredictions
            }
        }
        
        return configuration
    }
    
    @objc func onCreateContextMenu() {
        guard lifecycle.acceptsCallbacks else { return }
        let mapSorted = SharedLastTouchPointTimestamp.sorted { $0.value > $1.value }
        if (mapSorted.first?.key != self) {
            return
        }
        
        contextMenuIsShowing = true
        
        let hitTestResult = HitTestResult(type: .unknownType, extra: nil)
        
        if let lastLongPressTouhLocation = lastLongPressTouchPoint {
            if configuration.preferences.javaScriptEnabled {
                self.evaluateJavaScript("window.\(JavaScriptBridgeJS.get_JAVASCRIPT_BRIDGE_NAME())._findElementsAtPoint(\(lastLongPressTouhLocation.x),\(lastLongPressTouhLocation.y))", completionHandler: { [weak self] (value, error) in
                    guard let self = self, self.lifecycle.acceptsCallbacks else { return }
                    if error != nil {
                        print("Long press gesture recognizer error: \(error?.localizedDescription ?? "")")
                    } else if let value = value as? [String: Any?] {
                        self.channelDelegate?.onCreateContextMenu(hitTestResult: HitTestResult.fromMap(map: value) ?? hitTestResult)
                    } else {
                        self.channelDelegate?.onCreateContextMenu(hitTestResult: hitTestResult)
                    }
                })
            } else {
                channelDelegate?.onCreateContextMenu(hitTestResult: hitTestResult)
            }
        } else {
            channelDelegate?.onCreateContextMenu(hitTestResult: hitTestResult)
        }
    }
    
    @objc func onHideContextMenu() {
        if contextMenuIsShowing == false {
            return
        }
        contextMenuIsShowing = false
        channelDelegate?.onHideContextMenu()
    }
    
    override public func observeValue(forKeyPath keyPath: String?, of object: Any?,
                               change: [NSKeyValueChangeKey : Any]?, context: UnsafeMutableRawPointer?) {
        guard lifecycle.acceptsCallbacks else { return }

        if keyPath == #keyPath(WKWebView.estimatedProgress) ||
            keyPath == #keyPath(WKWebView.url) ||
            keyPath == #keyPath(WKWebView.title) {
            guard let observedWebView = object as? WKWebView, observedWebView === self else { return }
        } else if #available(iOS 15.0, *),
                  (keyPath == #keyPath(WKWebView.cameraCaptureState) ||
                   keyPath == #keyPath(WKWebView.microphoneCaptureState)) {
            guard let observedWebView = object as? WKWebView, observedWebView === self else { return }
        } else if keyPath == #keyPath(UIScrollView.contentOffset) ||
                    keyPath == #keyPath(UIScrollView.zoomScale) ||
                    keyPath == #keyPath(UIScrollView.contentSize) {
            guard let observedScrollView = object as? UIScrollView, observedScrollView === scrollView else { return }
        } else if #available(iOS 16.0, *), keyPath == #keyPath(WKWebView.fullscreenState) {
            guard let observedWebView = object as? WKWebView, observedWebView === self else { return }
        } else if #available(iOS 18.0, *), keyPath == "isWritingToolsActive" {
            guard let observedWebView = object as? WKWebView, observedWebView === self else { return }
        }

        if keyPath == #keyPath(WKWebView.estimatedProgress) {
            initializeWindowIdJS()
            let progress = Int(estimatedProgress * 100)
            if _lastReportedProgress != progress {
                _lastReportedProgress = progress
                channelDelegate?.onProgressChanged(progress: progress)
            }
            inAppBrowserDelegate?.didChangeProgress(progress: estimatedProgress)
        } else if keyPath == #keyPath(WKWebView.url) && change?[.newKey] is URL {
            initializeWindowIdJS()
            let newUrl = change?[NSKeyValueChangeKey.newKey] as? URL
            channelDelegate?.onUpdateVisitedHistory(url: newUrl?.absoluteString, isReload: nil)
            inAppBrowserDelegate?.didUpdateVisitedHistory(url: newUrl)
        } else if keyPath == #keyPath(WKWebView.title) && change?[.newKey] is String {
            let newTitle = change?[.newKey] as? String
            channelDelegate?.onTitleChanged(title: newTitle)
            inAppBrowserDelegate?.didChangeTitle(title: newTitle)
        } else if keyPath == #keyPath(UIScrollView.contentOffset) {
            let newContentOffset = change?[.newKey] as? CGPoint
            let oldContentOffset = change?[.oldKey] as? CGPoint
            let startedByUser = scrollView.isDragging || scrollView.isDecelerating
            if newContentOffset != oldContentOffset {
                _pendingScrollStartedByUser = _pendingScrollStartedByUser || startedByUser
                if _pendingOldContentOffset == nil {
                    _pendingOldContentOffset = oldContentOffset
                }
                scheduleScrollChangedUpdate()
            }
        } else if keyPath == #keyPath(UIScrollView.contentSize) {
            if let newContentSize = change?[.newKey] as? CGSize,
               let oldContentSize = change?[.oldKey] as? CGSize,
               newContentSize != oldContentSize {
                scheduleContentSizeChangedUpdate(oldContentSize: oldContentSize)
            }
        }
        else {
            if #available(iOS 15.0, *) {
                if keyPath == #keyPath(WKWebView.cameraCaptureState) || keyPath == #keyPath(WKWebView.microphoneCaptureState) {
                    var oldState: WKMediaCaptureState? = nil
                    if let oldValue = change?[.oldKey] as? Int {
                        oldState = WKMediaCaptureState.init(rawValue: oldValue)
                    }
                    var newState: WKMediaCaptureState? = nil
                    if let newValue = change?[.newKey] as? Int {
                        newState = WKMediaCaptureState.init(rawValue: newValue)
                    }
                    if oldState != newState {
                        if keyPath == #keyPath(WKWebView.cameraCaptureState) {
                            channelDelegate?.onCameraCaptureStateChanged(oldState: oldState, newState: newState)
                        } else {
                            channelDelegate?.onMicrophoneCaptureStateChanged(oldState: oldState, newState: newState)
                        }
                    }
                }
            }
            // Observe WebKit fullscreen transitions and unify them with the
            // UIWindow fallback. iOS 26 can skip this KVO path, so both are
            // intentionally retained.
            if #available(iOS 16.0, *) {
                if keyPath == #keyPath(WKWebView.fullscreenState) {
                    if fullscreenState == .enteringFullscreen {
                        if !beginNativeFullscreenFromRecentSeek() {
                            enterWebKitFullscreen(window: nil)
                        }
                    } else if fullscreenState == .exitingFullscreen {
                        exitWebKitFullscreen()
                    }
                }
            }
            if #available(iOS 18.0, *), keyPath == "isWritingToolsActive" {
                let isActive = (self.value(forKey: "isWritingToolsActive") as? Bool) ?? false
                channelDelegate?.onWritingToolsActiveChanged(isActive: isActive)
            }
        }
        replaceGestureHandlerIfNeeded()
    }
    
    public func initializeWindowIdJS() {
        guard let windowId = windowId,
              windowCreated,
              lifecycle.acceptsCallbacks,
              !windowIdJSInitializationScheduled,
              !windowIdJSInitializationInFlight,
              !windowIdJSInitializedForCurrentNavigation else { return }

        let source = WindowIdJS.WINDOW_ID_INITIALIZE_JS_SOURCE()
            .replacingOccurrences(of: PluginScriptsUtil.VAR_PLACEHOLDER_VALUE, with: String(windowId))
        let initializationGeneration = windowIdJSInitializationGeneration
        windowIdJSInitializationScheduled = true

        // KVO can fire while WebKit is still constructing a popup's page/content-world
        // objects. Defer the page-world evaluation until KVO has unwound and never evaluate
        // against a transient custom content world.
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            guard self.windowIdJSInitializationGeneration == initializationGeneration else { return }
            self.windowIdJSInitializationScheduled = false
            guard self.lifecycle.acceptsCallbacks,
                  self.windowCreated,
                  self.windowId == windowId else { return }

            self.windowIdJSInitializationInFlight = true
            self.evaluateJavascript(source: source) { [weak self] _ in
                guard let self = self else { return }
                guard self.windowIdJSInitializationGeneration == initializationGeneration,
                      self.lifecycle.acceptsCallbacks else { return }
                self.windowIdJSInitializationInFlight = false
                self.windowIdJSInitializedForCurrentNavigation = true
            }
        }
        lifecycle.markReady()
    }

    func markRetainedWebViewDetached() {
        lifecycle.markDetachedRetained()
    }

    func markRetainedWebViewReattached() {
        lifecycle.markAttached()
        lifecycle.markReady()
    }

    func acceptsCallbacks() -> Bool {
        lifecycle.acceptsCallbacks
    }

    private func registerKVOObserver(
        _ object: NSObject,
        keyPath: String,
        options: NSKeyValueObservingOptions
    ) {
        let objectID = ObjectIdentifier(object)
        if registeredKVOObservers[objectID]?.contains(keyPath) == true {
            return
        }
        object.addObserver(self, forKeyPath: keyPath, options: options, context: nil)
        registeredKVOObservers[objectID, default: []].insert(keyPath)
    }

    private func removeKVOObserver(_ object: NSObject, keyPath: String) {
        let objectID = ObjectIdentifier(object)
        guard var keyPaths = registeredKVOObservers[objectID],
              keyPaths.remove(keyPath) != nil else {
            return
        }
        if keyPaths.isEmpty {
            registeredKVOObservers.removeValue(forKey: objectID)
        } else {
            registeredKVOObservers[objectID] = keyPaths
        }
        object.removeObserver(self, forKeyPath: keyPath)
    }

    public func goBackOrForward(steps: Int) {
        if canGoBackOrForward(steps: steps) {
            if (steps > 0) {
                let index = steps - 1
                go(to: self.backForwardList.forwardList[index])
            }
            else if (steps < 0){
                let backListLength = self.backForwardList.backList.count
                let index = backListLength + steps
                go(to: self.backForwardList.backList[index])
            }
        }
    }
    
    public func canGoBackOrForward(steps: Int) -> Bool {
        let currentIndex = self.backForwardList.backList.count
        return (steps >= 0)
            ? steps <= self.backForwardList.forwardList.count
            : currentIndex + steps >= 0
    }
    
    @available(iOS 11.0, *)
    public func takeScreenshot (with: [String: Any?]?, completionHandler: @escaping (_ screenshot: Data?) -> Void) {
        guard let resultUuid = registerNativeLifecycleCallback({ value in
            completionHandler(value as? Data)
        }) else {
            return
        }
        var snapshotConfiguration: WKSnapshotConfiguration? = nil
        if let with = with {
            snapshotConfiguration = WKSnapshotConfiguration()
            if let rect = with["rect"] as? [String: Double] {
                snapshotConfiguration!.rect = CGRect.fromMap(map: rect)
            }
            if let snapshotWidth = with["snapshotWidth"] as? Double {
                snapshotConfiguration!.snapshotWidth = NSNumber(value: snapshotWidth)
            }
            if #available(iOS 13.0, *), let afterScreenUpdates = with["afterScreenUpdates"] as? Bool {
                snapshotConfiguration!.afterScreenUpdates = afterScreenUpdates
            }
        }
        takeSnapshot(with: snapshotConfiguration, completionHandler: { [weak self] (image, error) -> Void in
            var imageData: Data? = nil
            if let screenshot = image {
                if let with = with {
                    switch with["compressFormat"] as? String ?? "PNG" {
                    case "JPEG":
                        let quality = (with["quality"] as? NSNumber)?.doubleValue ?? 100
                        let compressionQuality = CGFloat(max(0, min(1, quality / 100)))
                        imageData = screenshot.jpegData(compressionQuality: compressionQuality)
                        break
                    case "PNG":
                        imageData = screenshot.pngData()
                        break
                    default:
                        imageData = screenshot.pngData()
                    }
                }
                else {
                    imageData = screenshot.pngData()
                }
            }
            self?.completeNativeLifecycleCallback(resultUuid, value: imageData)
        })
    }
    
    @available(iOS 14.0, *)
    public func createPdf (configuration: [String: Any?]?, completionHandler: @escaping (_ pdf: Data?) -> Void) {
        guard let resultUuid = registerNativeLifecycleCallback({ value in
            completionHandler(value as? Data)
        }) else {
            return
        }
        let pdfConfiguration: WKPDFConfiguration = .init()
        if let configuration = configuration {
            if let rect = configuration["rect"] as? [String: Double] {
                pdfConfiguration.rect = CGRect.fromMap(map: rect)
            }
        }
        createPDF(configuration: pdfConfiguration) { [weak self] (result) in
            switch (result) {
            case .success(let data):
                self?.completeNativeLifecycleCallback(resultUuid, value: data)
                return
            case .failure(let error):
                print(error.localizedDescription)
                self?.completeNativeLifecycleCallback(resultUuid, value: nil)
                return
            }
        }
    }
    
    @available(iOS 14.0, *)
    public func createWebArchiveData (dataCompletionHandler: @escaping (_ webArchiveData: Data?) -> Void) {
        guard let resultUuid = registerNativeLifecycleCallback({ value in
            dataCompletionHandler(value as? Data)
        }) else {
            return
        }
        super.createWebArchiveData(completionHandler: { [weak self] (result) in
            switch (result) {
            case .success(let data):
                self?.completeNativeLifecycleCallback(resultUuid, value: data)
                return
            case .failure(let error):
                print(error.localizedDescription)
                self?.completeNativeLifecycleCallback(resultUuid, value: nil)
                return
            }
        })
    }
    
    @available(iOS 14.0, *)
    public func saveWebArchive (filePath: String, autoname: Bool, completionHandler: @escaping (_ path: String?) -> Void) {
        guard let resultUuid = registerNativeLifecycleCallback({ value in
            completionHandler(value as? String)
        }) else {
            return
        }
        super.createWebArchiveData(completionHandler: { [weak self] (result) in
            guard let self = self else { return }
            var webArchiveData: Data?
            switch result {
            case .success(let data):
                webArchiveData = data
            case .failure(let error):
                print(error.localizedDescription)
            }
            if let webArchiveData = webArchiveData {
                var localUrl = URL(fileURLWithPath: filePath)
                if autoname {
                    if let url = self.url {
                        // tries to mimic Android saveWebArchive method
                        let invalidCharacters = CharacterSet(charactersIn: "\\/:*?\"<>|")
                                    .union(.newlines)
                                    .union(.illegalCharacters)
                                    .union(.controlCharacters)
                                
                        let currentPageUrlFileName = url.path
                            .components(separatedBy: invalidCharacters)
                            .joined(separator: "")
                        
                        let fullPath = filePath + "/" + currentPageUrlFileName + ".webarchive"
                        localUrl = URL(fileURLWithPath: fullPath)
                    } else {
                        self.completeNativeLifecycleCallback(resultUuid, value: nil)
                        return
                    }
                }
                do {
                    try webArchiveData.write(to: localUrl)
                        self.completeNativeLifecycleCallback(resultUuid, value: localUrl.path)
                } catch {
                    // Catch any errors
                    print(error.localizedDescription)
                    self.completeNativeLifecycleCallback(resultUuid, value: nil)
                }
            } else {
                self.completeNativeLifecycleCallback(resultUuid, value: nil)
            }
        })
    }
    
    private func flushPendingNavigationActionLoadRequests() {
        guard lifecycle.acceptsCallbacks else {
            pendingNavigationActionLoadRequests.removeAll()
            isLoadingPendingNavigationAction = false
            return
        }
        guard pendingNavigationActionDecisionCount == 0 else {
            return
        }

        let requests = pendingNavigationActionLoadRequests
        pendingNavigationActionLoadRequests.removeAll()
        guard !requests.isEmpty else {
            return
        }

        isLoadingPendingNavigationAction = true
        defer { isLoadingPendingNavigationAction = false }
        for request in requests {
            loadUrl(
                urlRequest: request.0,
                allowingReadAccessTo: request.1
            )
        }
    }

    public func loadUrl(urlRequest: URLRequest, allowingReadAccessTo: URL?) {
        guard let url = urlRequest.url else {
            return
        }

        if navigationActionDecisionPending && !isLoadingPendingNavigationAction {
            pendingNavigationActionLoadRequests.append((urlRequest, allowingReadAccessTo))
            return
        }

        if #available(iOS 9.0, *), let allowingReadAccessTo = allowingReadAccessTo, url.scheme == "file", allowingReadAccessTo.scheme == "file" {
            loadFileURL(url, allowingReadAccessTo: allowingReadAccessTo)
        } else {
            load(urlRequest)
        }
    }
    
    public func postUrl(url: URL, postData: Data) {
        var request = URLRequest(url: url)
        
        request.addValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.httpMethod = "POST"
        request.httpBody = postData
        load(request)
    }
    
    public func loadData(data: String, mimeType: String, encoding: String, baseUrl: URL, allowingReadAccessTo: URL?) {
        if #available(iOS 9.0, *), let allowingReadAccessTo = allowingReadAccessTo, baseUrl.scheme == "file", allowingReadAccessTo.scheme == "file" {
            loadFileURL(baseUrl, allowingReadAccessTo: allowingReadAccessTo)
        }
        
        if #available(iOS 9.0, *) {
            load(data.data(using: .utf8)!, mimeType: mimeType, characterEncodingName: encoding, baseURL: baseUrl)
        } else {
            loadHTMLString(data, baseURL: baseUrl)
        }
    }
    
    public func loadFile(assetFilePath: String) throws {
        if let plugin = plugin {
            let assetURL = try Util.getUrlAsset(plugin: plugin, assetFilePath: assetFilePath)
            let urlRequest = URLRequest(url: assetURL)
            loadUrl(urlRequest: urlRequest, allowingReadAccessTo: nil)
        }
    }
    
    /// The content rule list compiled from `settings.contentBlockers` that this WebView enforces.
    private var appliedContentRuleList: WKContentRuleList?

    /// Identifier of the latest request: "" for no rules, nil when it could not be encoded.
    private var requestedContentRuleListIdentifier: String? = ""

    /// Whether the latest request is still being looked up or compiled.
    private var contentRuleListPending = false

    /// Callers waiting for the latest request to take effect.
    private var contentRuleListWaiters: [(Bool) -> Void] = []

    private static let contentRuleListPrefix = "ContentBlockingRules-"

    /// Each rule set is stored under its own identifier, so lists of earlier runs pile up in
    /// the store; they are removed once per process.
    private static var staleContentRuleListsRemoved = false

    /// Identifiers this process requested, which the removal keeps.
    private static var requestedContentRuleListIdentifiers = Set<String>()

    /// Enforces `contentBlockers` on this WebView; `completion` reports whether the latest
    /// request took effect, so a caller whose request was superseded still gets an answer.
    ///
    /// The new list is added before the previous one is removed, so replacing the rules never
    /// leaves the WebView unprotected; when compilation fails the previous list stays in force.
    @available(iOS 11.0, *)
    public func applyContentBlockers(_ contentBlockers: [[String: [String: Any]]],
                                     completion: ((Bool) -> Void)? = nil) {
        if let completion = completion {
            contentRuleListWaiters.append(completion)
        }
        if contentBlockers.isEmpty {
            requestedContentRuleListIdentifier = ""
            enforceContentRuleList(nil)
            return
        }
        guard let jsonData = try? JSONSerialization.data(withJSONObject: contentBlockers, options: [.sortedKeys]),
              let encodedRules = String(data: jsonData, encoding: .utf8) else {
            print("InAppWebView: contentBlockers could not be encoded")
            requestedContentRuleListIdentifier = nil
            finishContentRuleListRequest(false)
            return
        }
        // The store is shared by every WebView: one identifier for different rules lets a
        // concurrent compile hand this WebView another WebView's rules.
        let identifier = InAppWebView.contentRuleListPrefix + Util.sha256Hex(encodedRules)
        requestedContentRuleListIdentifier = identifier
        InAppWebView.requestedContentRuleListIdentifiers.insert(identifier)
        if appliedContentRuleList?.identifier == identifier {
            finishContentRuleListRequest(true)
            return
        }
        contentRuleListPending = true
        let store: WKContentRuleListStore = WKContentRuleListStore.default()
        if !InAppWebView.staleContentRuleListsRemoved {
            InAppWebView.staleContentRuleListsRemoved = true
            store.getAvailableContentRuleListIdentifiers { identifiers in
                for stale in identifiers ?? []
                where stale.hasPrefix(InAppWebView.contentRuleListPrefix)
                    && !InAppWebView.requestedContentRuleListIdentifiers.contains(stale) {
                    store.removeContentRuleList(forIdentifier: stale) { _ in }
                }
            }
        }
        store.lookUpContentRuleList(forIdentifier: identifier) { [weak self] (storedList, _) in
            if let storedList = storedList {
                self?.contentRuleListReady(storedList, identifier: identifier)
                return
            }
            store.compileContentRuleList(
                forIdentifier: identifier,
                encodedContentRuleList: encodedRules) { [weak self] (compiledList, error) in
                    guard let self = self else {
                        return
                    }
                    if let compiledList = compiledList, error == nil {
                        self.contentRuleListReady(compiledList, identifier: identifier)
                        return
                    }
                    print("InAppWebView: contentBlockers failed to compile: " + (error?.localizedDescription ?? "unknown error"))
                    if self.requestedContentRuleListIdentifier == identifier {
                        self.finishContentRuleListRequest(false)
                    }
            }
        }
    }

    /// A list that is ready after a newer request was made is dropped: enforcing it would undo
    /// that request.
    @available(iOS 11.0, *)
    private func contentRuleListReady(_ contentRuleList: WKContentRuleList, identifier: String) {
        guard requestedContentRuleListIdentifier == identifier else {
            return
        }
        enforceContentRuleList(contentRuleList)
    }

    @available(iOS 11.0, *)
    private func enforceContentRuleList(_ contentRuleList: WKContentRuleList?) {
        let userContentController = configuration.userContentController
        let previous = appliedContentRuleList
        if let contentRuleList = contentRuleList {
            userContentController.add(contentRuleList)
        }
        if let previous = previous, previous.identifier != contentRuleList?.identifier {
            userContentController.remove(previous)
        }
        appliedContentRuleList = contentRuleList
        finishContentRuleListRequest(true)
    }

    private func finishContentRuleListRequest(_ applied: Bool) {
        contentRuleListPending = false
        let waiters = contentRuleListWaiters
        contentRuleListWaiters.removeAll()
        waiters.forEach { $0(applied) }
    }

    func setSettings(newSettings: InAppWebViewSettings, newSettingsMap: [String: Any]) {
        
        // MUST be the first! In this way, all the settings that uses evaluateJavaScript can be applied/blocked!
        if #available(iOS 13.0, *) {
            if newSettingsMap["applePayAPIEnabled"] != nil && settings?.applePayAPIEnabled != newSettings.applePayAPIEnabled {
                if let settings = settings {
                    settings.applePayAPIEnabled = newSettings.applePayAPIEnabled
                }
                if !newSettings.applePayAPIEnabled {
                    // re-add WKUserScripts for the next page load
                    prepareAndAddUserScripts()
                } else {
                    configuration.userContentController.removeAllUserScripts()
                }
            }
        }
        
        if newSettingsMap["isUserInteractionEnabled"] != nil && settings?.isUserInteractionEnabled != newSettings.isUserInteractionEnabled {
            isUserInteractionEnabled = newSettings.isUserInteractionEnabled
        }
        
        if newSettingsMap["alpha"] != nil, settings?.alpha != newSettings.alpha, let viewAlpha = newSettings.alpha {
            alpha = CGFloat(viewAlpha)
        }
        
        if newSettingsMap["transparentBackground"] != nil && settings?.transparentBackground != newSettings.transparentBackground {
            if newSettings.transparentBackground {
                isOpaque = false
                backgroundColor = UIColor.clear
                scrollView.backgroundColor = UIColor.clear
            } else {
                isOpaque = true
                backgroundColor = nil
                scrollView.backgroundColor = UIColor(red: 1, green: 1, blue: 1, alpha: 1)
            }
        }
        
        if newSettingsMap["disallowOverScroll"] != nil && settings?.disallowOverScroll != newSettings.disallowOverScroll {
            if responds(to: #selector(getter: scrollView)) {
                scrollView.bounces = !newSettings.disallowOverScroll
            }
            else {
                for subview: UIView in subviews {
                    if subview is UIScrollView {
                        (subview as! UIScrollView).bounces = !newSettings.disallowOverScroll
                    }
                }
            }
        }
        
        if #available(iOS 9.0, *) {
            if (newSettingsMap["incognito"] != nil && settings?.incognito != newSettings.incognito && newSettings.incognito) {
                configuration.websiteDataStore = WKWebsiteDataStore.nonPersistent()
            } else if (newSettingsMap["cacheEnabled"] != nil && settings?.cacheEnabled != newSettings.cacheEnabled && newSettings.cacheEnabled) {
                configuration.websiteDataStore = WKWebsiteDataStore.default()
            }
        }
        
        if #available(iOS 11.0, *) {
            if (newSettingsMap["sharedCookiesEnabled"] != nil && settings?.sharedCookiesEnabled != newSettings.sharedCookiesEnabled && newSettings.sharedCookiesEnabled) {
                if(!newSettings.incognito && !newSettings.cacheEnabled) {
                    configuration.websiteDataStore = WKWebsiteDataStore.nonPersistent()
                }
                for cookie in HTTPCookieStorage.shared.cookies ?? [] {
                    configuration.websiteDataStore.httpCookieStore.setCookie(cookie, completionHandler: nil)
                }
            }
            if newSettingsMap["accessibilityIgnoresInvertColors"] != nil && settings?.accessibilityIgnoresInvertColors != newSettings.accessibilityIgnoresInvertColors {
                accessibilityIgnoresInvertColors = newSettings.accessibilityIgnoresInvertColors
            }
            if newSettingsMap["contentInsetAdjustmentBehavior"] != nil && settings?.contentInsetAdjustmentBehavior != newSettings.contentInsetAdjustmentBehavior {
                scrollView.contentInsetAdjustmentBehavior =
                    UIScrollView.ContentInsetAdjustmentBehavior.init(rawValue: newSettings.contentInsetAdjustmentBehavior)!
            }
        }
        
        if newSettingsMap["enableViewportScale"] != nil && settings?.enableViewportScale != newSettings.enableViewportScale {
            if !newSettings.enableViewportScale {
                if configuration.userContentController.containsPluginScript(with: EnableViewportScaleJS.ENABLE_VIEWPORT_SCALE_JS_PLUGIN_SCRIPT_GROUP_NAME) {
                    configuration.userContentController.removePluginScripts(with: EnableViewportScaleJS.ENABLE_VIEWPORT_SCALE_JS_PLUGIN_SCRIPT_GROUP_NAME, shouldAddPreviousScripts: false)
                    evaluateJavaScript(EnableViewportScaleJS.NOT_ENABLE_VIEWPORT_SCALE_JS_SOURCE())
                }
            } else {
                evaluateJavaScript(EnableViewportScaleJS.ENABLE_VIEWPORT_SCALE_JS_SOURCE)
                if javaScriptBridgeEnabled {
                    configuration.userContentController.addPluginScript(EnableViewportScaleJS.ENABLE_VIEWPORT_SCALE_JS_PLUGIN_SCRIPT(allowedOriginRules: newSettings.pluginScriptsOriginAllowList))
                }
            }
        }
        
        if newSettingsMap["supportZoom"] != nil && settings?.supportZoom != newSettings.supportZoom {
            if newSettings.supportZoom {
                if configuration.userContentController.containsPluginScript(with: SupportZoomJS.NOT_SUPPORT_ZOOM_JS_PLUGIN_SCRIPT_GROUP_NAME) {
                    configuration.userContentController.removePluginScripts(with: SupportZoomJS.NOT_SUPPORT_ZOOM_JS_PLUGIN_SCRIPT_GROUP_NAME, shouldAddPreviousScripts: false)
                    evaluateJavaScript(SupportZoomJS.SUPPORT_ZOOM_JS_SOURCE())
                }
            } else {
                evaluateJavaScript(SupportZoomJS.NOT_SUPPORT_ZOOM_JS_SOURCE)
                if javaScriptBridgeEnabled {
                    configuration.userContentController.addPluginScript(SupportZoomJS.NOT_SUPPORT_ZOOM_JS_PLUGIN_SCRIPT(allowedOriginRules: newSettings.pluginScriptsOriginAllowList))
                }
            }
        }
        
        if newSettingsMap["useOnLoadResource"] != nil && settings?.useOnLoadResource != newSettings.useOnLoadResource {
            if let applePayAPIEnabled = settings?.applePayAPIEnabled, !applePayAPIEnabled {
                if javaScriptBridgeEnabled {
                    enablePluginScriptAtRuntime(flagVariable: OnLoadResourceJS.FLAG_VARIABLE_FOR_ON_LOAD_RESOURCE_JS_SOURCE(),
                                                enable: newSettings.useOnLoadResource,
                                                pluginScript: OnLoadResourceJS.ON_LOAD_RESOURCE_JS_PLUGIN_SCRIPT(allowedOriginRules: newSettings.pluginScriptsOriginAllowList,
                                                                                                                 forMainFrameOnly: newSettings.pluginScriptsForMainFrameOnly))
                }
            } else {
                newSettings.useOnLoadResource = false
            }
        }
        
        if newSettingsMap["useShouldInterceptAjaxRequest"] != nil && settings?.useShouldInterceptAjaxRequest != newSettings.useShouldInterceptAjaxRequest {
            if let applePayAPIEnabled = settings?.applePayAPIEnabled, !applePayAPIEnabled {
                if javaScriptBridgeEnabled {
                    enablePluginScriptAtRuntime(flagVariable: InterceptAjaxRequestJS.FLAG_VARIABLE_FOR_SHOULD_INTERCEPT_AJAX_REQUEST_JS_SOURCE(),
                                                enable: newSettings.useShouldInterceptAjaxRequest,
                                                pluginScript: InterceptAjaxRequestJS.INTERCEPT_AJAX_REQUEST_JS_PLUGIN_SCRIPT(allowedOriginRules: newSettings.pluginScriptsOriginAllowList,
                                                                                                                             forMainFrameOnly: newSettings.pluginScriptsForMainFrameOnly,
                                                                                                                             initialUseOnAjaxReadyStateChange: newSettings.useOnAjaxReadyStateChange,
                                                                                                                             initialUseOnAjaxProgress: newSettings.useOnAjaxProgress))
                }
            } else {
                newSettings.useShouldInterceptAjaxRequest = false
            }
        }
        
        if newSettingsMap["useOnAjaxReadyStateChange"] != nil && settings?.useOnAjaxReadyStateChange != newSettings.useOnAjaxReadyStateChange {
            if let applePayAPIEnabled = settings?.applePayAPIEnabled, !applePayAPIEnabled {
                if javaScriptBridgeEnabled {
                    evaluateJavaScript("\(InterceptAjaxRequestJS.FLAG_VARIABLE_FOR_ON_AJAX_READY_STATE_CHANGE()) = \(newSettings.useOnAjaxReadyStateChange);")
                }
            } else {
                newSettings.useOnAjaxReadyStateChange = false
            }
        }
        
        if newSettingsMap["useOnAjaxProgress"] != nil && settings?.useOnAjaxProgress != newSettings.useOnAjaxProgress {
            if let applePayAPIEnabled = settings?.applePayAPIEnabled, !applePayAPIEnabled {
                if javaScriptBridgeEnabled {
                    evaluateJavaScript("\(InterceptAjaxRequestJS.FLAG_VARIABLE_FOR_ON_AJAX_PROGRESS()) = \(newSettings.useOnAjaxProgress);")
                }
            } else {
                newSettings.useOnAjaxProgress = false
            }
        }
        
        if newSettingsMap["interceptOnlyAsyncAjaxRequests"] != nil && settings?.interceptOnlyAsyncAjaxRequests != newSettings.interceptOnlyAsyncAjaxRequests {
            if let applePayAPIEnabled = settings?.applePayAPIEnabled, !applePayAPIEnabled,
               let interceptOnlyAsyncAjaxRequestsPluginScript = interceptOnlyAsyncAjaxRequestsPluginScript {
                if javaScriptBridgeEnabled {
                    enablePluginScriptAtRuntime(flagVariable: InterceptAjaxRequestJS.FLAG_VARIABLE_FOR_INTERCEPT_ONLY_ASYNC_AJAX_REQUESTS_JS_SOURCE(),
                                                enable: newSettings.interceptOnlyAsyncAjaxRequests,
                                                pluginScript: interceptOnlyAsyncAjaxRequestsPluginScript)
                }
            }
        }
        
        if newSettingsMap["useShouldInterceptFetchRequest"] != nil && settings?.useShouldInterceptFetchRequest != newSettings.useShouldInterceptFetchRequest {
            if let applePayAPIEnabled = settings?.applePayAPIEnabled, !applePayAPIEnabled {
                if javaScriptBridgeEnabled {
                    enablePluginScriptAtRuntime(flagVariable: InterceptFetchRequestJS.FLAG_VARIABLE_FOR_SHOULD_INTERCEPT_FETCH_REQUEST_JS_SOURCE(),
                                                enable: newSettings.useShouldInterceptFetchRequest,
                                                pluginScript: InterceptFetchRequestJS.INTERCEPT_FETCH_REQUEST_JS_PLUGIN_SCRIPT(allowedOriginRules: newSettings.pluginScriptsOriginAllowList,
                                                                                                                               forMainFrameOnly: newSettings.pluginScriptsForMainFrameOnly))
                }
            } else {
                newSettings.useShouldInterceptFetchRequest = false
            }
        }
        
        if newSettingsMap["mediaPlaybackRequiresUserGesture"] != nil && settings?.mediaPlaybackRequiresUserGesture != newSettings.mediaPlaybackRequiresUserGesture {
            if #available(iOS 10.0, *) {
                configuration.mediaTypesRequiringUserActionForPlayback = (newSettings.mediaPlaybackRequiresUserGesture) ? .all : []
            } else {
                // Fallback on earlier versions
                configuration.mediaPlaybackRequiresUserAction = newSettings.mediaPlaybackRequiresUserGesture
            }
        }
        
        if newSettingsMap["allowsInlineMediaPlayback"] != nil && settings?.allowsInlineMediaPlayback != newSettings.allowsInlineMediaPlayback {
            configuration.allowsInlineMediaPlayback = newSettings.allowsInlineMediaPlayback
        }
        
        if newSettingsMap["suppressesIncrementalRendering"] != nil && settings?.suppressesIncrementalRendering != newSettings.suppressesIncrementalRendering {
            configuration.suppressesIncrementalRendering = newSettings.suppressesIncrementalRendering
        }
        
        if newSettingsMap["allowsBackForwardNavigationGestures"] != nil && settings?.allowsBackForwardNavigationGestures != newSettings.allowsBackForwardNavigationGestures {
            allowsBackForwardNavigationGestures = newSettings.allowsBackForwardNavigationGestures
        }
        
        if newSettingsMap["javaScriptCanOpenWindowsAutomatically"] != nil && settings?.javaScriptCanOpenWindowsAutomatically != newSettings.javaScriptCanOpenWindowsAutomatically {
            configuration.preferences.javaScriptCanOpenWindowsAutomatically = newSettings.javaScriptCanOpenWindowsAutomatically
        }
        
        if newSettingsMap["minimumFontSize"] != nil && settings?.minimumFontSize != newSettings.minimumFontSize {
            configuration.preferences.minimumFontSize = CGFloat(newSettings.minimumFontSize)
        }
        
        if newSettingsMap["selectionGranularity"] != nil && settings?.selectionGranularity != newSettings.selectionGranularity {
            configuration.selectionGranularity = WKSelectionGranularity.init(rawValue: newSettings.selectionGranularity)!
        }
        
        if #available(iOS 10.0, *) {
            if newSettingsMap["ignoresViewportScaleLimits"] != nil && settings?.ignoresViewportScaleLimits != newSettings.ignoresViewportScaleLimits {
                configuration.ignoresViewportScaleLimits = newSettings.ignoresViewportScaleLimits
            }
            
            if newSettingsMap["dataDetectorTypes"] != nil && settings?.dataDetectorTypes != newSettings.dataDetectorTypes {
                var dataDetectorTypes = WKDataDetectorTypes.init(rawValue: 0)
                for type in newSettings.dataDetectorTypes {
                    let dataDetectorType = Util.getDataDetectorType(type: type)
                    dataDetectorTypes = WKDataDetectorTypes(rawValue: dataDetectorTypes.rawValue | dataDetectorType.rawValue)
                }
                configuration.dataDetectorTypes = dataDetectorTypes
            }
        }
        
        if #available(iOS 13.0, *) {
            if newSettingsMap["isFraudulentWebsiteWarningEnabled"] != nil && settings?.isFraudulentWebsiteWarningEnabled != newSettings.isFraudulentWebsiteWarningEnabled {
                configuration.preferences.isFraudulentWebsiteWarningEnabled = newSettings.isFraudulentWebsiteWarningEnabled
            }
            if newSettingsMap["preferredContentMode"] != nil && settings?.preferredContentMode != newSettings.preferredContentMode {
                configuration.defaultWebpagePreferences.preferredContentMode = WKWebpagePreferences.ContentMode(rawValue: newSettings.preferredContentMode)!
            }
            if newSettingsMap["automaticallyAdjustsScrollIndicatorInsets"] != nil && settings?.automaticallyAdjustsScrollIndicatorInsets != newSettings.automaticallyAdjustsScrollIndicatorInsets {
                scrollView.automaticallyAdjustsScrollIndicatorInsets = newSettings.automaticallyAdjustsScrollIndicatorInsets
            }
        }
        
        if newSettingsMap["disableVerticalScroll"] != nil && settings?.disableVerticalScroll != newSettings.disableVerticalScroll {
            scrollView.showsVerticalScrollIndicator = !newSettings.disableVerticalScroll
        }
        if newSettingsMap["disableHorizontalScroll"] != nil && settings?.disableHorizontalScroll != newSettings.disableHorizontalScroll {
            scrollView.showsHorizontalScrollIndicator = !newSettings.disableHorizontalScroll
        }
        
        if newSettingsMap["verticalScrollBarEnabled"] != nil && settings?.verticalScrollBarEnabled != newSettings.verticalScrollBarEnabled {
            scrollView.showsVerticalScrollIndicator = newSettings.verticalScrollBarEnabled
        }
        if newSettingsMap["horizontalScrollBarEnabled"] != nil && settings?.horizontalScrollBarEnabled != newSettings.horizontalScrollBarEnabled {
            scrollView.showsHorizontalScrollIndicator = newSettings.horizontalScrollBarEnabled
        }
        
        if newSettingsMap["isDirectionalLockEnabled"] != nil && settings?.isDirectionalLockEnabled != newSettings.isDirectionalLockEnabled {
            scrollView.isDirectionalLockEnabled = newSettings.isDirectionalLockEnabled
        }
        
        if newSettingsMap["decelerationRate"] != nil && settings?.decelerationRate != newSettings.decelerationRate {
            scrollView.decelerationRate = Util.getDecelerationRate(type: newSettings.decelerationRate)
        }
        if newSettingsMap["alwaysBounceVertical"] != nil && settings?.alwaysBounceVertical != newSettings.alwaysBounceVertical {
            scrollView.alwaysBounceVertical = newSettings.alwaysBounceVertical
        }
        if newSettingsMap["alwaysBounceHorizontal"] != nil && settings?.alwaysBounceHorizontal != newSettings.alwaysBounceHorizontal {
            scrollView.alwaysBounceHorizontal = newSettings.alwaysBounceHorizontal
        }
        if newSettingsMap["scrollsToTop"] != nil && settings?.scrollsToTop != newSettings.scrollsToTop {
            scrollView.scrollsToTop = newSettings.scrollsToTop
        }
        if newSettingsMap["isPagingEnabled"] != nil && settings?.isPagingEnabled != newSettings.isPagingEnabled {
            scrollView.isPagingEnabled = newSettings.isPagingEnabled
        }
        if newSettingsMap["maximumZoomScale"] != nil && settings?.maximumZoomScale != newSettings.maximumZoomScale {
            scrollView.maximumZoomScale = CGFloat(newSettings.maximumZoomScale)
        }
        if newSettingsMap["minimumZoomScale"] != nil && settings?.minimumZoomScale != newSettings.minimumZoomScale {
            scrollView.minimumZoomScale = CGFloat(newSettings.minimumZoomScale)
        }
        
        if #available(iOS 9.0, *) {
            if newSettingsMap["allowsLinkPreview"] != nil && settings?.allowsLinkPreview != newSettings.allowsLinkPreview {
                allowsLinkPreview = newSettings.allowsLinkPreview
            }
            if newSettingsMap["allowsAirPlayForMediaPlayback"] != nil && settings?.allowsAirPlayForMediaPlayback != newSettings.allowsAirPlayForMediaPlayback {
                configuration.allowsAirPlayForMediaPlayback = newSettings.allowsAirPlayForMediaPlayback
            }
            if newSettingsMap["allowsPictureInPictureMediaPlayback"] != nil && settings?.allowsPictureInPictureMediaPlayback != newSettings.allowsPictureInPictureMediaPlayback {
                configuration.allowsPictureInPictureMediaPlayback = newSettings.allowsPictureInPictureMediaPlayback
            }
            if newSettingsMap["applicationNameForUserAgent"] != nil && settings?.applicationNameForUserAgent != newSettings.applicationNameForUserAgent && newSettings.applicationNameForUserAgent != "" {
                configuration.applicationNameForUserAgent = newSettings.applicationNameForUserAgent
            }
            if newSettingsMap["userAgent"] != nil && settings?.userAgent != newSettings.userAgent && newSettings.userAgent != "" {
                customUserAgent = newSettings.userAgent
            }
        }
        
        if newSettingsMap["allowUniversalAccessFromFileURLs"] != nil && settings?.allowUniversalAccessFromFileURLs != newSettings.allowUniversalAccessFromFileURLs {
            configuration.setValue(newSettings.allowUniversalAccessFromFileURLs, forKey: "allowUniversalAccessFromFileURLs")
        }
        
        if newSettingsMap["allowFileAccessFromFileURLs"] != nil && settings?.allowFileAccessFromFileURLs != newSettings.allowFileAccessFromFileURLs {
            configuration.preferences.setValue(newSettings.allowFileAccessFromFileURLs, forKey: "allowFileAccessFromFileURLs")
        }
        
        if newSettingsMap["clearCache"] != nil && newSettings.clearCache {
            clearCache()
        }
        
        if newSettingsMap["javaScriptEnabled"] != nil && settings?.javaScriptEnabled != newSettings.javaScriptEnabled {
            configuration.preferences.javaScriptEnabled = newSettings.javaScriptEnabled
        }
        
        if #available(iOS 14.0, *) {
            if newSettingsMap["mediaType"] != nil && settings?.mediaType != newSettings.mediaType {
                mediaType = newSettings.mediaType
            }
            
            if newSettingsMap["pageZoom"] != nil && settings?.pageZoom != newSettings.pageZoom {
                pageZoom = CGFloat(newSettings.pageZoom)
            }
            
            if newSettingsMap["limitsNavigationsToAppBoundDomains"] != nil && settings?.limitsNavigationsToAppBoundDomains != newSettings.limitsNavigationsToAppBoundDomains {
                configuration.limitsNavigationsToAppBoundDomains = newSettings.limitsNavigationsToAppBoundDomains
            }
            
            if newSettingsMap["javaScriptEnabled"] != nil && settings?.javaScriptEnabled != newSettings.javaScriptEnabled {
                configuration.defaultWebpagePreferences.allowsContentJavaScript = newSettings.javaScriptEnabled
            }
        }
        
        let contentBlockersChanged: Bool = {
            guard newSettingsMap["contentBlockers"] != nil else {
                return false
            }
            guard let currentContentBlockers = settings?.contentBlockers else {
                return true
            }
            guard let currentData = try? JSONSerialization.data(withJSONObject: currentContentBlockers, options: [.sortedKeys]),
                  let newData = try? JSONSerialization.data(withJSONObject: newSettings.contentBlockers, options: [.sortedKeys]) else {
                return currentContentBlockers.count != newSettings.contentBlockers.count
            }
            return currentData != newData
        }()

        if #available(iOS 11.0, *), contentBlockersChanged {
            applyContentBlockers(newSettings.contentBlockers)
        }
        
        if #available(iOS 15.0, *) {
            if newSettingsMap["upgradeKnownHostsToHTTPS"] != nil && settings?.upgradeKnownHostsToHTTPS != newSettings.upgradeKnownHostsToHTTPS {
                configuration.upgradeKnownHostsToHTTPS = newSettings.upgradeKnownHostsToHTTPS
            }
            if newSettingsMap["isTextInteractionEnabled"] != nil && settings?.isTextInteractionEnabled != newSettings.isTextInteractionEnabled {
                configuration.preferences.isTextInteractionEnabled = newSettings.isTextInteractionEnabled
            }
            if newSettingsMap["underPageBackgroundColor"] != nil, settings?.underPageBackgroundColor != newSettings.underPageBackgroundColor,
               let underPageBackgroundColor = newSettings.underPageBackgroundColor, !underPageBackgroundColor.isEmpty {
                self.underPageBackgroundColor = UIColor(hexString: underPageBackgroundColor)
            }
        }
        if #available(iOS 15.4, *) {
            if newSettingsMap["isSiteSpecificQuirksModeEnabled"] != nil, settings?.isSiteSpecificQuirksModeEnabled != newSettings.isSiteSpecificQuirksModeEnabled {
                configuration.preferences.isSiteSpecificQuirksModeEnabled = newSettings.isSiteSpecificQuirksModeEnabled
            }
        }
        if #available(iOS 15.5, *) {
            if ((newSettingsMap["minimumViewportInset"] != nil && settings?.minimumViewportInset != newSettings.minimumViewportInset) ||
               (newSettingsMap["maximumViewportInset"] != nil && settings?.maximumViewportInset != newSettings.maximumViewportInset)),
               let minViewportInset = newSettings.minimumViewportInset, let maxViewportInset = newSettings.maximumViewportInset {
                setMinimumViewportInset(minViewportInset, maximumViewportInset: maxViewportInset)
            }
        }
        if #available(iOS 16.0, *) {
            if newSettingsMap["isFindInteractionEnabled"] != nil, settings?.isFindInteractionEnabled != newSettings.isFindInteractionEnabled {
                isFindInteractionEnabled = newSettings.isFindInteractionEnabled
            }
        }
        if #available(iOS 16.4, *) {
            if newSettingsMap["isInspectable"] != nil, settings?.isInspectable != newSettings.isInspectable {
                isInspectable = newSettings.isInspectable
            }
            if newSettingsMap["shouldPrintBackgrounds"] != nil, settings?.shouldPrintBackgrounds != newSettings.shouldPrintBackgrounds {
                configuration.preferences.shouldPrintBackgrounds = newSettings.shouldPrintBackgrounds
            }
        }

        if #available(iOS 26.0, *),
           newSettingsMap["useNativeFullscreenContainer"] != nil,
           settings?.useNativeFullscreenContainer != newSettings.useNativeFullscreenContainer {
            evaluateNativeFullscreenVideo(
                source: IOSFullscreenVideoJS.setEnabledSource(newSettings.useNativeFullscreenContainer),
                frameInfo: nil
            )
            if newSettings.useNativeFullscreenContainer == false {
                if fullscreenPresentationState == .handoffPending {
                    fallbackToWebKitFullscreen()
                } else if let nativeFullscreenController = nativeFullscreenController {
                    nativeFullscreenController.dismissFullscreen(animated: true)
                }
            }
        }

        if #available(iOS 26.0, *), newSettingsMap["conversationContext"] != nil {
            applyConversationContext(newSettings.conversationContext)
        }

        if #available(iOS 26.0, *), newSettingsMap["obscuredContentInsets"] != nil,
           let insets = newSettings.obscuredContentInsets {
            obscuredContentInsets = insets
        }

        let inputAccessoryViewSettingChanged = newSettingsMap["disableInputAccessoryView"] != nil &&
            settings?.disableInputAccessoryView != newSettings.disableInputAccessoryView
        let autocorrectionSettingChanged = newSettingsMap["disableAutocorrection"] != nil &&
            settings?.disableAutocorrection != newSettings.disableAutocorrection

        let verticalScrollSettingChanged = newSettingsMap["disableVerticalScroll"] != nil &&
            settings?.disableVerticalScroll != newSettings.disableVerticalScroll
        let horizontalScrollSettingChanged = newSettingsMap["disableHorizontalScroll"] != nil &&
            settings?.disableHorizontalScroll != newSettings.disableHorizontalScroll
        if verticalScrollSettingChanged || horizontalScrollSettingChanged {
            let disableVerticalScroll = newSettingsMap["disableVerticalScroll"] != nil
                ? newSettings.disableVerticalScroll
                : (settings?.disableVerticalScroll ?? false)
            let disableHorizontalScroll = newSettingsMap["disableHorizontalScroll"] != nil
                ? newSettings.disableHorizontalScroll
                : (settings?.disableHorizontalScroll ?? false)
            scrollView.isScrollEnabled = !(disableVerticalScroll && disableHorizontalScroll)
        }

        self.settings = newSettings

        if inputAccessoryViewSettingChanged {
            reloadInputViewsForWebViewHierarchy()
        }

        if autocorrectionSettingChanged {
            let pluginScriptGroupName = DisableAutocorrectionJS.DISABLE_AUTOCORRECTION_JS_PLUGIN_SCRIPT_GROUP_NAME
            if newSettings.disableAutocorrection {
                configuration.userContentController.addPluginScript(
                    DisableAutocorrectionJS.DISABLE_AUTOCORRECTION_JS_PLUGIN_SCRIPT(
                        allowedOriginRules: newSettings.pluginScriptsOriginAllowList,
                        forMainFrameOnly: newSettings.pluginScriptsForMainFrameOnly
                    )
                )
                evaluateJavascript(source: DisableAutocorrectionJS.DISABLE_AUTOCORRECTION_JS_SOURCE())
            } else {
                configuration.userContentController.removePluginScripts(
                    with: pluginScriptGroupName,
                    shouldAddPreviousScripts: false
                )
                evaluateJavascript(source: DisableAutocorrectionJS.ENABLE_AUTOCORRECTION_JS_SOURCE())
            }
        }
    }
    
    func getSettings() -> [String: Any?]? {
        if (self.settings == nil) {
            return nil
        }
        return self.settings!.getRealSettings(obj: self)
    }
    
    /// Applies the `skippedEvents` creation parameter and keeps the console
    /// hook in line with it. Called again on every platform-view attach
    /// (KeepAlive reuse, headless transfer), when the WebView is already
    /// prepared, so a changed console listener is applied to the current
    /// document and to the scripts used by the next navigation.
    public func updateChannelEventFilter(_ raw: Any?) {
        let wasConsoleEnabled = !channelEventFilter.isSkipped("onConsoleMessage")
        channelEventFilter.update(raw)
        let consoleEnabled = !channelEventFilter.isSkipped("onConsoleMessage")
        // Before prepare() the scripts are not added yet and
        // prepareAndAddUserScripts() reads the filter itself. Popup windows
        // share the opener configuration and never own plugin scripts.
        guard consoleEnabled != wasConsoleEnabled, windowId == nil,
              javaScriptBridgeEnabled, lifecycle.state != .creating, lifecycle.acceptsCallbacks else {
            return
        }
        let userContentController = configuration.userContentController
        let groupName = ConsoleLogJS.CONSOLE_LOG_JS_PLUGIN_SCRIPT_GROUP_NAME
        if consoleEnabled {
            userContentController.addPluginScript(ConsoleLogJS.CONSOLE_LOG_JS_PLUGIN_SCRIPT(allowedOriginRules: settings?.pluginScriptsOriginAllowList))
            userContentController.sync(scriptMessageHandler: self)
        } else if userContentController.containsPluginScript(with: groupName) {
            userContentController.removePluginScripts(with: groupName)
        }
        // The hook source is guarded against double installation, so it is
        // safe to evaluate it in a document that already has it.
        var source = ConsoleLogJS.SET_CONSOLE_MESSAGES_ENABLED_JS_SOURCE(consoleEnabled)
        if consoleEnabled {
            source += ConsoleLogJS.CONSOLE_LOG_JS_SOURCE()
        }
        if #available(iOS 14.0, *) {
            for contentWorld in userContentController.contentWorlds {
                evaluateJavaScript(source, frame: nil, contentWorld: contentWorld, completionHandler: nil)
            }
        } else {
            evaluateJavaScript(source, completionHandler: nil)
        }
    }

    public func enablePluginScriptAtRuntime(flagVariable: String, enable: Bool, pluginScript: PluginScript) {
        evaluateJavascript(source: flagVariable) { (alreadyLoaded) in
            if let alreadyLoaded = alreadyLoaded as? Bool, alreadyLoaded {
                let enableSource = "\(flagVariable) = \(enable);"
                if #available(iOS 14.0, *), pluginScript.requiredInAllContentWorlds {
                    for contentWorld in self.configuration.userContentController.contentWorlds {
                        self.evaluateJavaScript(enableSource, frame: nil, contentWorld: contentWorld, completionHandler: nil)
                    }
                } else {
                    self.evaluateJavaScript(enableSource, completionHandler: nil)
                }
                if !enable {
                    self.configuration.userContentController.removePluginScripts(with: pluginScript.groupName!)
                }
            }
            else if enable {
                if #available(iOS 14.0, *), pluginScript.requiredInAllContentWorlds {
                    for contentWorld in self.configuration.userContentController.contentWorlds {
                        self.evaluateJavaScript(pluginScript.source, frame: nil, contentWorld: contentWorld, completionHandler: nil)
                        self.configuration.userContentController.addPluginScript(pluginScript)
                    }
                } else {
                    self.evaluateJavaScript(pluginScript.source, completionHandler: nil)
                    self.configuration.userContentController.addPluginScript(pluginScript)
                }
                self.configuration.userContentController.sync(scriptMessageHandler: self)
            }
        }
    }
    
    @available(*, deprecated, message: "Use InAppWebViewManager.clearAllCache instead.")
    public func clearCache() {
        if #available(iOS 9.0, *) {
            let date = NSDate(timeIntervalSince1970: 0)
            WKWebsiteDataStore.default().removeData(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(), modifiedSince: date as Date, completionHandler:{ })
        } else {
            var libraryPath = NSSearchPathForDirectoriesInDomains(FileManager.SearchPathDirectory.libraryDirectory, FileManager.SearchPathDomainMask.userDomainMask, false).first!
            libraryPath += "/Cookies"
            
            do {
                try FileManager.default.removeItem(atPath: libraryPath)
            } catch {
                print("can't clear cache")
            }
            URLCache.shared.removeAllCachedResponses()
        }
    }
    
    public func injectDeferredObject(source: String, withWrapper jsWrapper: String?, completionHandler: ((Any?) -> Void)? = nil) {
        var jsToInject = source
        if let wrapper = jsWrapper {
            let jsonData: Data? = try? JSONSerialization.data(withJSONObject: [source], options: [])
            let sourceArrayString = String(data: jsonData!, encoding: .utf8)
            let sourceString: String? = (sourceArrayString! as NSString).substring(with: NSRange(location: 1, length: (sourceArrayString?.count ?? 0) - 2))
            jsToInject = String(format: wrapper, sourceString!)
        }
        guard let completionHandler = completionHandler else {
            evaluateJavaScript(jsToInject, completionHandler: nil)
            return
        }
        guard lifecycle.acceptsCallbacks,
              let operationID = lifecycle.beginAsyncOperation() else {
            completionHandler(nil)
            return
        }
        let resultUuid = UUID().uuidString
        pendingEvaluateJavaScriptResults[resultUuid] = completionHandler
        evaluateJavaScriptOperationIDs[resultUuid] = operationID

        evaluateJavaScript(jsToInject) { [weak self] (value, error) in
            guard let self = self else {
                return
            }

            if let error = error {
                let userInfo = (error as NSError).userInfo
                let errorMessage = userInfo["WKJavaScriptExceptionMessage"] ??
                                   userInfo["NSLocalizedDescription"] as? String ??
                                   error.localizedDescription
                if self.lifecycle.acceptsCallbacks {
                    self.channelDelegate?.onConsoleMessage(message: String(describing: errorMessage), messageLevel: 3)
                }
            }
            self.consumeEvaluateJavaScriptResult(resultUuid, value: value)
        }
    }
    
    @available(iOS 14.0, *)
    public func injectDeferredObject(source: String, contentWorld: WKContentWorld, withWrapper jsWrapper: String?, completionHandler: ((Any?) -> Void)? = nil) {
        if windowId != nil && !windowCreated {
            completionHandler?(nil)
            return
        }
        // Upstream PR #2932: a popup only evaluates in the page world (see
        // evaluateJavaScript(_:frame:contentWorld:)). A named world fails closed
        // instead of running with page access.
        if windowId != nil, contentWorld != WKContentWorld.page {
            if lifecycle.acceptsCallbacks {
                channelDelegate?.onConsoleMessage(message: popupContentWorldUnavailableError().localizedDescription, messageLevel: 3)
            }
            completionHandler?(nil)
            return
        }

        var jsToInject = source
        if let wrapper = jsWrapper {
            let jsonData: Data? = try? JSONSerialization.data(withJSONObject: [source], options: [])
            let sourceArrayString = String(data: jsonData!, encoding: .utf8)
            let sourceString: String? = (sourceArrayString! as NSString).substring(with: NSRange(location: 1, length: (sourceArrayString?.count ?? 0) - 2))
            jsToInject = String(format: wrapper, sourceString!)
        }
        
        // A popup reuses the opener's configuration, but its content-world/frame objects can
        // still be transient while WebKit is creating the new window. Evaluate popup scripts in
        // the initialized page world to avoid the iOS 15–26 EXC_BAD_ACCESS path.
        let evaluationContentWorld = windowId == nil ? contentWorld : WKContentWorld.page
        jsToInject = configuration.userContentController.generateCodeForScriptEvaluation(
            scriptMessageHandler: self,
            source: jsToInject,
            contentWorld: evaluationContentWorld
        )

        guard let completionHandler = completionHandler else {
            if windowId != nil {
                evaluateJavaScript(jsToInject, completionHandler: nil)
            } else {
                evaluateJavaScript(jsToInject, frame: nil, contentWorld: contentWorld, completionHandler: nil)
            }
            return
        }
        guard lifecycle.acceptsCallbacks,
              let operationID = lifecycle.beginAsyncOperation() else {
            completionHandler(nil)
            return
        }
        let resultUuid = UUID().uuidString
        pendingEvaluateJavaScriptResults[resultUuid] = completionHandler
        evaluateJavaScriptOperationIDs[resultUuid] = operationID

        if windowId != nil {
            evaluateJavaScript(jsToInject) { [weak self] (value, error) in
                guard let self = self else { return }
                if let error = error {
                    let userInfo = (error as NSError).userInfo
                    let errorMessage = userInfo["WKJavaScriptExceptionMessage"] ??
                                       userInfo["NSLocalizedDescription"] as? String ??
                                       error.localizedDescription
                    if self.lifecycle.acceptsCallbacks {
                        self.channelDelegate?.onConsoleMessage(message: String(describing: errorMessage), messageLevel: 3)
                    }
                }
                self.consumeEvaluateJavaScriptResult(resultUuid, value: value)
            }
            return
        }

        evaluateJavaScript(jsToInject, frame: nil, contentWorld: contentWorld) { (evalResult) in
            guard self.lifecycle.acceptsCallbacks else {
                self.consumeEvaluateJavaScriptResult(resultUuid, value: nil)
                return
            }
            switch (evalResult) {
            case .success(let value):
                self.consumeEvaluateJavaScriptResult(resultUuid, value: value)
                return
            case .failure(let error):
                let userInfo = (error as NSError).userInfo
                let errorMessage = userInfo["WKJavaScriptExceptionMessage"] ??
                                   userInfo["NSLocalizedDescription"] as? String ??
                                   error.localizedDescription
                self.channelDelegate?.onConsoleMessage(message: String(describing: errorMessage), messageLevel: 3)
                break
            }
            self.consumeEvaluateJavaScriptResult(resultUuid, value: nil)
        }
    }
    
#if compiler(>=6.0)
    public override func evaluateJavaScript(_ javaScriptString: String, completionHandler: (@MainActor @Sendable (Any?, (any Error)?) -> Void)? = nil) {
        if let applePayAPIEnabled = settings?.applePayAPIEnabled, applePayAPIEnabled {
            if let completionHandler = completionHandler {
                completionHandler(nil, nil)
            }
            return
        }
        super.evaluateJavaScript(javaScriptString, completionHandler: completionHandler)
    }
#else
    public override func evaluateJavaScript(_ javaScriptString: String, completionHandler: ((Any?, Error?) -> Void)? = nil) {
        if let applePayAPIEnabled = settings?.applePayAPIEnabled, applePayAPIEnabled {
            if let completionHandler = completionHandler {
                completionHandler(nil, nil)
            }
            return
        }
        super.evaluateJavaScript(javaScriptString, completionHandler: completionHandler)
    }
#endif
    
    @available(iOS 14.0, *)
    public func evaluateJavaScript(_ javaScript: String, frame: WKFrameInfo? = nil, contentWorld: WKContentWorld, completionHandler: ((Result<Any, Error>) -> Void)? = nil) {
        guard lifecycle.acceptsCallbacks else {
            completionHandler?(.failure(webViewDisposedError()))
            return
        }
        if let applePayAPIEnabled = settings?.applePayAPIEnabled, applePayAPIEnabled {
            return
        }
        // Popup WebViews reuse the parent's WKWebViewConfiguration. WebKit can dereference an
        // uninitialized content-world/frame pair during popup creation on multiple iOS releases.
        // Popups therefore never reach the content-world overload: the main-frame page world
        // uses the frame-less API, and a named world or a subframe fails closed instead of
        // running in the page world (upstream PR #2932).
        if windowId != nil {
            guard windowCreated else {
                let error = NSError(
                    domain: "flutter_inappwebview_forge",
                    code: -2,
                    userInfo: [NSLocalizedDescriptionKey: "Popup WebView is not attached"]
                )
                completionHandler?(.failure(error))
                return
            }
            guard contentWorld == WKContentWorld.page, frame == nil else {
                completionHandler?(.failure(popupContentWorldUnavailableError()))
                return
            }
            evaluateJavaScriptInPageWorld(javaScript, completionHandler: completionHandler)
            return
        }
        // A nil frame means the main frame. Popups, where WebKit could crash on a
        // nil frame (#2771), already returned above. The page world keeps using
        // the frame-less API so it never reaches the content-world overload with
        // a nil frame; a custom world needs that overload and targets the main
        // frame of this fully created WebView.
        if frame == nil, contentWorld == WKContentWorld.page {
            evaluateJavaScriptInPageWorld(javaScript, completionHandler: completionHandler)
            return
        }
        super.evaluateJavaScript(javaScript, in: frame, in: contentWorld, completionHandler: completionHandler)
    }

    private func popupContentWorldUnavailableError() -> NSError {
        return NSError(
            domain: "flutter_inappwebview_forge",
            code: -3,
            userInfo: [NSLocalizedDescriptionKey: "Popup WebViews evaluate JavaScript only in the page world of the main frame"]
        )
    }

    private func evaluateJavaScriptInPageWorld(_ javaScript: String, completionHandler: ((Result<Any, Error>) -> Void)?) {
        super.evaluateJavaScript(javaScript) { result, error in
            if let error = error {
                completionHandler?(.failure(error))
            } else {
                completionHandler?(.success(result as Any))
            }
        }
    }
    
    public func evaluateJavascript(source: String, completionHandler: ((Any?) -> Void)? = nil) {
        injectDeferredObject(source: source, withWrapper: nil, completionHandler: completionHandler)
    }
    
    @available(iOS 14.0, *)
    public func evaluateJavascript(source: String, contentWorld: WKContentWorld, completionHandler: ((Any?) -> Void)? = nil) {
        injectDeferredObject(source: source, contentWorld: contentWorld, withWrapper: nil, completionHandler: completionHandler)
    }
    
    @available(iOS 14.0, *)
    public func callAsyncJavaScript(_ functionBody: String, arguments: [String : Any] = [:], frame: WKFrameInfo? = nil, contentWorld: WKContentWorld, completionHandler: ((Result<Any, Error>) -> Void)? = nil) {
        guard lifecycle.acceptsCallbacks else {
            completionHandler?(.failure(webViewDisposedError()))
            return
        }
        if let applePayAPIEnabled = settings?.applePayAPIEnabled, applePayAPIEnabled {
            return
        }
        let resultUuid = UUID().uuidString
        var wrappedCompletionHandler: ((Result<Any, Error>) -> Void)?
        if let completionHandler = completionHandler {
            guard let operationID = lifecycle.beginAsyncOperation() else {
                completionHandler(.failure(webViewDisposedError()))
                return
            }
            nativeCallAsyncJavaScriptResults[resultUuid] = completionHandler
            nativeCallAsyncJavaScriptOperationIDs[resultUuid] = operationID
            wrappedCompletionHandler = { [weak self] result in
                self?.consumeNativeCallAsyncJavaScriptResult(resultUuid, result: result)
            }
        }

        // Popup async evaluation stays in the main-frame page world for the same
        // popup/content-world crash path handled above; other worlds fail closed.
        if windowId != nil {
            guard windowCreated else {
                let error = NSError(
                    domain: "flutter_inappwebview_forge",
                    code: -2,
                    userInfo: [NSLocalizedDescriptionKey: "Popup WebView is not attached"]
                )
                if completionHandler != nil {
                    consumeNativeCallAsyncJavaScriptResult(resultUuid, result: .failure(error))
                }
                return
            }
            guard contentWorld == WKContentWorld.page, frame == nil else {
                if completionHandler != nil {
                    consumeNativeCallAsyncJavaScriptResult(resultUuid, result: .failure(popupContentWorldUnavailableError()))
                }
                return
            }
            super.callAsyncJavaScript(functionBody, arguments: arguments, in: nil, in: WKContentWorld.page, completionHandler: wrappedCompletionHandler)
            return
        }
        super.callAsyncJavaScript(functionBody, arguments: arguments, in: frame, in: contentWorld, completionHandler: wrappedCompletionHandler)
    }
    
    @available(iOS 14.0, *)
    public func callAsyncJavaScript(functionBody: String, arguments: [String:Any], contentWorld: WKContentWorld, completionHandler: ((Any?) -> Void)? = nil) {
        guard lifecycle.acceptsCallbacks else {
            completionHandler?(disposedJavaScriptResult())
            return
        }
        let jsToInject = configuration.userContentController.generateCodeForScriptEvaluation(scriptMessageHandler: self, source: functionBody, contentWorld: contentWorld)

        let resultUuid = NSUUID().uuidString
        if let completionHandler = completionHandler {
            guard let operationID = lifecycle.beginAsyncOperation() else {
                completionHandler(disposedJavaScriptResult())
                return
            }
            pendingCallAsyncJavaScriptResults[resultUuid] = completionHandler
            callAsyncJavaScriptOperationIDs[resultUuid] = operationID
        }

        callAsyncJavaScript(jsToInject, arguments: arguments, frame: nil, contentWorld: contentWorld) { [weak self] (evalResult) in
            guard let self = self,
                  let completionHandler = self.pendingCallAsyncJavaScriptResults.removeValue(forKey: resultUuid) else {
                return
            }
            self.callAsyncJavaScriptOperationIDs.removeValue(forKey: resultUuid).map { operationID in
                self.lifecycle.completeAsyncOperation(operationID)
            }

            var body: [String: Any?] = [
                "value": nil,
                "error": nil
            ]
            
            switch (evalResult) {
            case .success(let value):
                body["value"] = value
                break
            case .failure(let error):
                let userInfo = (error as NSError).userInfo
                body["error"] = userInfo["WKJavaScriptExceptionMessage"] ??
                                userInfo["NSLocalizedDescription"] as? String ??
                                error.localizedDescription
                self.channelDelegate?.onConsoleMessage(message: String(describing: body["error"]), messageLevel: 3)
                break
            }
            
            completionHandler(body)
        }
    }
    
    @available(iOS 10.3, *)
    public func callAsyncJavaScript(functionBody: String, arguments: [String:Any], completionHandler: ((Any?) -> Void)? = nil) {
        guard lifecycle.acceptsCallbacks else {
            completionHandler?(disposedJavaScriptResult())
            return
        }
        if let applePayAPIEnabled = settings?.applePayAPIEnabled, applePayAPIEnabled {
            completionHandler?(nil)
            return
        }
        
        var jsToInject = functionBody
        
        let resultUuid = NSUUID().uuidString
        if let completionHandler = completionHandler {
            guard let operationID = lifecycle.beginAsyncOperation() else {
                completionHandler(disposedJavaScriptResult())
                return
            }
            callAsyncJavaScriptBelowIOS14Results[resultUuid] = completionHandler
            callAsyncJavaScriptBelowIOS14OperationIDs[resultUuid] = operationID
        }
        
        var functionArgumentNamesList: [String] = []
        var functionArgumentValuesList: [String] = []
        let keys = arguments.keys
        keys.forEach { (key) in
            functionArgumentNamesList.append(key)
            functionArgumentValuesList.append("obj.\(key)")
        }
        
        let functionArgumentNames = functionArgumentNamesList.joined(separator: ", ")
        let functionArgumentValues = functionArgumentValuesList.joined(separator: ", ")
        
        jsToInject = CallAsyncJavaScriptBelowIOS14WrapperJS.CALL_ASYNC_JAVASCRIPT_BELOW_IOS_14_WRAPPER_JS()
            .replacingOccurrences(of: PluginScriptsUtil.VAR_FUNCTION_ARGUMENT_NAMES, with: functionArgumentNames)
            .replacingOccurrences(of: PluginScriptsUtil.VAR_FUNCTION_ARGUMENT_VALUES, with: functionArgumentValues)
            .replacingOccurrences(of: PluginScriptsUtil.VAR_FUNCTION_ARGUMENTS_OBJ, with: Util.JSONStringify(value: arguments))
            .replacingOccurrences(of: PluginScriptsUtil.VAR_FUNCTION_BODY, with: jsToInject)
            .replacingOccurrences(of: PluginScriptsUtil.VAR_RESULT_UUID, with: resultUuid)
            .replacingOccurrences(
                of: CallAsyncJavaScriptBelowIOS14WrapperJS.VAR_WINDOW_ID,
                with: windowId.map { String($0) } ?? "null"
            )
        
        evaluateJavaScript(jsToInject) { [weak self] (value, error) in
            guard let self = self else {
                return
            }
            if let error = error {
                let userInfo = (error as NSError).userInfo
                let errorMessage = userInfo["WKJavaScriptExceptionMessage"] ??
                                   userInfo["NSLocalizedDescription"] as? String ??
                                   error.localizedDescription
                self.channelDelegate?.onConsoleMessage(message: String(describing: errorMessage), messageLevel: 3)
                if let completionHandler = self.callAsyncJavaScriptBelowIOS14Results.removeValue(forKey: resultUuid) {
                    self.callAsyncJavaScriptBelowIOS14OperationIDs.removeValue(forKey: resultUuid).map { operationID in
                        self.lifecycle.completeAsyncOperation(operationID)
                    }
                    completionHandler([
                        "value": NSNull(),
                        "error": errorMessage
                    ])
                }
            }
        }
    }
    
    public func injectJavascriptFileFromUrl(urlFile: String, scriptHtmlTagAttributes: [String:Any?]?) {
        var scriptAttributes = ""
        if let scriptHtmlTagAttributes = scriptHtmlTagAttributes {
            if let typeAttr = scriptHtmlTagAttributes["type"] as? String {
                scriptAttributes += " script.type = '\(typeAttr.replacingOccurrences(of: "\'", with: "\\'"))'; "
            }
            if let idAttr = scriptHtmlTagAttributes["id"] as? String {
                let scriptIdEscaped = idAttr.replacingOccurrences(of: "\'", with: "\\'")
                scriptAttributes += " script.id = '\(scriptIdEscaped)'; "
                scriptAttributes += """
                script.onload = function() {
                    if (window.\(JavaScriptBridgeJS.get_JAVASCRIPT_BRIDGE_NAME()) != null) {
                        window.\(JavaScriptBridgeJS.get_JAVASCRIPT_BRIDGE_NAME()).callHandler('onInjectedScriptLoaded', '\(scriptIdEscaped)');
                    }
                };
                """
                scriptAttributes += """
                script.onerror = function() {
                    if (window.\(JavaScriptBridgeJS.get_JAVASCRIPT_BRIDGE_NAME()) != null) {
                        window.\(JavaScriptBridgeJS.get_JAVASCRIPT_BRIDGE_NAME()).callHandler('onInjectedScriptError', '\(scriptIdEscaped)');
                    }
                };
                """
            }
            if let asyncAttr = scriptHtmlTagAttributes["async"] as? Bool, asyncAttr {
                scriptAttributes += " script.async = true; "
            }
            if let deferAttr = scriptHtmlTagAttributes["defer"] as? Bool, deferAttr {
                scriptAttributes += " script.defer = true; "
            }
            if let crossOriginAttr = scriptHtmlTagAttributes["crossOrigin"] as? String {
                scriptAttributes += " script.crossOrigin = '\(crossOriginAttr.replacingOccurrences(of: "\'", with: "\\'"))'; "
            }
            if let integrityAttr = scriptHtmlTagAttributes["integrity"] as? String {
                scriptAttributes += " script.integrity = '\(integrityAttr.replacingOccurrences(of: "\'", with: "\\'"))'; "
            }
            if let noModuleAttr = scriptHtmlTagAttributes["noModule"] as? Bool, noModuleAttr {
                scriptAttributes += " script.noModule = true; "
            }
            if let nonceAttr = scriptHtmlTagAttributes["nonce"] as? String {
                scriptAttributes += " script.nonce = '\(nonceAttr.replacingOccurrences(of: "\'", with: "\\'"))'; "
            }
            if let referrerPolicyAttr = scriptHtmlTagAttributes["referrerPolicy"] as? String {
                scriptAttributes += " script.referrerPolicy = '\(referrerPolicyAttr.replacingOccurrences(of: "\'", with: "\\'"))'; "
            }
        }
        let jsWrapper = "(function(d) { var script = d.createElement('script'); \(scriptAttributes) script.src = %@; d.body.appendChild(script); })(document);"
        injectDeferredObject(source: urlFile, withWrapper: jsWrapper, completionHandler: nil)
    }
    
    public func injectCSSCode(source: String) {
        let jsWrapper = "(function(d) { var style = d.createElement('style'); style.innerHTML = %@; d.head.appendChild(style); })(document);"
        injectDeferredObject(source: source, withWrapper: jsWrapper, completionHandler: nil)
    }
    
    public func injectCSSFileFromUrl(urlFile: String, cssLinkHtmlTagAttributes: [String:Any?]?) {
        var cssLinkAttributes = ""
        var alternateStylesheet = ""
        if let cssLinkHtmlTagAttributes = cssLinkHtmlTagAttributes {
            if let idAttr = cssLinkHtmlTagAttributes["id"] as? String {
                cssLinkAttributes += " link.id = '\(idAttr.replacingOccurrences(of: "\'", with: "\\'"))'; "
            }
            if let mediaAttr = cssLinkHtmlTagAttributes["media"] as? String {
                cssLinkAttributes += " link.media = '\(mediaAttr.replacingOccurrences(of: "\'", with: "\\'"))'; "
            }
            if let crossOriginAttr = cssLinkHtmlTagAttributes["crossOrigin"] as? String {
                cssLinkAttributes += " link.crossOrigin = '\(crossOriginAttr.replacingOccurrences(of: "\'", with: "\\'"))'; "
            }
            if let integrityAttr = cssLinkHtmlTagAttributes["integrity"] as? String {
                cssLinkAttributes += " link.integrity = '\(integrityAttr.replacingOccurrences(of: "\'", with: "\\'"))'; "
            }
            if let referrerPolicyAttr = cssLinkHtmlTagAttributes["referrerPolicy"] as? String {
                cssLinkAttributes += " link.referrerPolicy = '\(referrerPolicyAttr.replacingOccurrences(of: "\'", with: "\\'"))'; "
            }
            if let disabledAttr = cssLinkHtmlTagAttributes["disabled"] as? Bool, disabledAttr {
                cssLinkAttributes += " link.disabled = true; "
            }
            if let alternateAttr = cssLinkHtmlTagAttributes["alternate"] as? Bool, alternateAttr {
                alternateStylesheet = "alternate "
            }
            if let titleAttr = cssLinkHtmlTagAttributes["title"] as? String {
                cssLinkAttributes += " link.title = '\(titleAttr.replacingOccurrences(of: "\'", with: "\\'"))'; "
            }
        }
        let jsWrapper = "(function(d) { var link = d.createElement('link'); link.rel='\(alternateStylesheet)stylesheet', link.type='text/css'; \(cssLinkAttributes) link.href = %@; d.head.appendChild(link); })(document);"
        injectDeferredObject(source: urlFile, withWrapper: jsWrapper, completionHandler: nil)
    }
    
    public func getCopyBackForwardList() -> [String: Any] {
        let currentList = backForwardList
        let currentIndex = currentList.backList.count
        var completeList = currentList.backList
        if currentList.currentItem != nil {
            completeList.append(currentList.currentItem!)
        }
        completeList.append(contentsOf: currentList.forwardList)
        
        var history: [[String: Any]] = []
        
        for (i, historyItem) in completeList.enumerated() {
            var historyItemMap: [String: Any] = [:]
            historyItemMap["originalUrl"] = historyItem.initialURL.absoluteString
            historyItemMap["title"] = historyItem.title
            historyItemMap["url"] = historyItem.url.absoluteString
            historyItemMap["index"] = i
            historyItemMap["offset"] = i - currentIndex
            history.append(historyItemMap)
        }
        
        var result: [String: Any] = [:]
        result["list"] = history
        result["currentIndex"] = currentIndex
        
        return result;
    }

    @available(iOS 15.0, *)
    public func webView(_ webView: WKWebView,
                        requestMediaCapturePermissionFor origin: WKSecurityOrigin,
                        initiatedByFrame frame: WKFrameInfo,
                        type: WKMediaCaptureType,
                        decisionHandler: @escaping (WKPermissionDecision) -> Void) {
        guard lifecycle.acceptsCallbacks else {
            decisionHandler(.deny)
            return
        }
        let origin = "\(origin.protocol)://\(origin.host)\(origin.port != 0 ? ":" + String(origin.port) : "")"
        let permissionRequest = PermissionRequest(origin: origin, resources: [type.rawValue], frame: frame)
        
        var decisionHandlerCalled = false
        let callback = WebViewChannelDelegate.PermissionRequestCallback()
        callback.nonNullSuccess = { (response: PermissionResponse) in
            if let action = response.action {
                decisionHandlerCalled = true
                switch action {
                    case 1:
                        decisionHandler(.grant)
                        break
                    case 2:
                        decisionHandler(.prompt)
                        break
                    default:
                        decisionHandler(.deny)
                }
                return false
            }
            return true
        }
        callback.defaultBehaviour = { (response: PermissionResponse?) in
            if !decisionHandlerCalled {
                decisionHandlerCalled = true
                decisionHandler(.deny)
            }
        }
        callback.error = { [weak callback] (code: String, message: String?, details: Any?) in
            print(code + ", " + (message ?? ""))
            callback?.defaultBehaviour(nil)
        }
        
        if let channelDelegate = channelDelegate {
            channelDelegate.onPermissionRequest(request: permissionRequest, callback: callback)
        } else {
            callback.defaultBehaviour(nil)
        }
    }
    
    @available(iOS 15.0, *)
    public func webView(_ webView: WKWebView,
                        requestDeviceOrientationAndMotionPermissionFor origin: WKSecurityOrigin,
                        initiatedByFrame frame: WKFrameInfo,
                        decisionHandler: @escaping (WKPermissionDecision) -> Void) {
        guard lifecycle.acceptsCallbacks else {
            decisionHandler(.deny)
            return
        }
        let origin = "\(origin.protocol)://\(origin.host)\(origin.port != 0 ? ":" + String(origin.port) : "")"
        let permissionRequest = PermissionRequest(origin: origin, resources: ["deviceOrientationAndMotion"], frame: frame)
        
        var decisionHandlerCalled = false
        let callback = WebViewChannelDelegate.PermissionRequestCallback()
        callback.nonNullSuccess = { (response: PermissionResponse) in
            if let action = response.action {
                decisionHandlerCalled = true
                switch action {
                    case 1:
                        decisionHandler(.grant)
                        break
                    case 2:
                        decisionHandler(.prompt)
                        break
                    default:
                        decisionHandler(.deny)
                }
                return false
            }
            return true
        }
        callback.defaultBehaviour = { (response: PermissionResponse?) in
            if !decisionHandlerCalled {
                decisionHandlerCalled = true
                decisionHandler(.deny)
            }
        }
        callback.error = { [weak callback] (code: String, message: String?, details: Any?) in
            print(code + ", " + (message ?? ""))
            callback?.defaultBehaviour(nil)
        }
        
        if let channelDelegate = channelDelegate {
            channelDelegate.onPermissionRequest(request: permissionRequest, callback: callback)
        } else {
            callback.defaultBehaviour(nil)
        }
    }

    // WKUIDelegate exposes this decision callback in the iOS 27 SDK. Keep the
    // witness out of older compiler/SDK builds, where iOS 26 WebKit owns the
    // system prompt and exposes no public Dart decision hook.
#if compiler(>=6.4)
    @available(iOS 27.0, *)
    public func webView(_ webView: WKWebView,
                        requestGeolocationPermissionFor origin: WKSecurityOrigin,
                        initiatedByFrame frame: WKFrameInfo,
                        decisionHandler: @escaping (WKPermissionDecision) -> Void) {
        guard lifecycle.acceptsCallbacks else {
            decisionHandler(.deny)
            return
        }
        let origin = "\(origin.protocol)://\(origin.host)\(origin.port != 0 ? ":" + String(origin.port) : "")"

        var decisionHandlerCalled = false
        let callback = WebViewChannelDelegate.GeolocationPermissionsShowPromptCallback()
        callback.nonNullSuccess = { (response: GeolocationPermissionShowPromptResponse) in
            if !decisionHandlerCalled {
                decisionHandlerCalled = true
                decisionHandler(response.allow ? .grant : .deny)
            }
            return false
        }
        callback.defaultBehaviour = { (_: GeolocationPermissionShowPromptResponse?) in
            if !decisionHandlerCalled {
                decisionHandlerCalled = true
                decisionHandler(.deny)
            }
        }
        callback.error = { [weak callback] (code: String, message: String?, details: Any?) in
            print(code + ", " + (message ?? ""))
            callback?.defaultBehaviour(nil)
        }

        if let channelDelegate = channelDelegate {
            channelDelegate.onGeolocationPermissionsShowPrompt(origin: origin, callback: callback)
        } else {
            callback.defaultBehaviour(nil)
        }
    }
#endif

    @available(iOS 13.0, *)
    public func webView(_ webView: WKWebView,
                 decidePolicyFor navigationAction: WKNavigationAction,
                 preferences: WKWebpagePreferences,
                 decisionHandler: @escaping (WKNavigationActionPolicy, WKWebpagePreferences) -> Void) {
        applyLockdownMode(to: preferences)
        self.webView(webView, decidePolicyFor: navigationAction, decisionHandler: {(navigationActionPolicy) -> Void in
            decisionHandler(navigationActionPolicy, preferences)
        })
    }

    /// Applies the `isLockdownModeEnabled` setting to a navigation's webpage
    /// preferences. A nil setting leaves WebKit's value (the system setting)
    /// untouched.
    ///
    /// On iOS 27 assigning `false` to `WKWebpagePreferences.isLockdownModeEnabled`
    /// never returns and blocks the main thread, even when the value is already
    /// `false`. Only `true` is assigned, and only when it changes the value, so a
    /// `false` setting keeps the current value instead of freezing the app.
    func applyLockdownMode(to preferences: WKWebpagePreferences) {
        if #available(iOS 16.0, *), settings?.isLockdownModeEnabled == true,
           !preferences.isLockdownModeEnabled {
            preferences.isLockdownModeEnabled = true
        }
    }
    
    @available(iOS 14.5, *)
    public func download(_ download: WKDownload, decideDestinationUsing response: URLResponse, suggestedFilename: String, completionHandler: @escaping (URL?) -> Void) {
        handleNativeDownload(
            download: download,
            response: response,
            suggestedFilename: suggestedFilename,
            completionHandler: completionHandler
        )
    }

    @available(iOS 14.5, *)
    public func webView(_ webView: WKWebView, navigationResponse: WKNavigationResponse, didBecome download: WKDownload) {
        handleNativeDownload(
            download: download,
            response: navigationResponse.response,
            suggestedFilename: navigationResponse.response.suggestedFilename ?? "download",
            completionHandler: { _ in }
        )
    }

    @available(iOS 14.5, *)
    private func handleNativeDownload(
        download: WKDownload,
        response: URLResponse,
        suggestedFilename: String,
        completionHandler: @escaping (URL?) -> Void
    ) {
        guard let url = response.url, settings?.useOnDownloadStart == true else {
            download.delegate = nil
            completionHandler(nil)
            return
        }
        let downloadId = UUID().uuidString
        let downloadStartRequest = DownloadStartRequest(
            url: url.absoluteString,
            userAgent: nil,
            contentDisposition: nil,
            mimeType: response.mimeType,
            contentLength: response.expectedContentLength,
            suggestedFilename: suggestedFilename,
            textEncodingName: response.textEncodingName,
            downloadId: downloadId
        )
        let callback = WebViewChannelDelegate.DownloadStartCallback()
        callback.defaultBehaviour = { [weak self] (response: DownloadStartResponse?) in
            // WebKit requires an answer even when the WebView is gone.
            guard let self = self else {
                download.delegate = nil
                completionHandler(nil)
                return
            }
            self.completeNativeDownload(
                download: download,
                downloadId: downloadId,
                response: response,
                suggestedFilename: suggestedFilename,
                completionHandler: completionHandler
            )
        }
        callback.nonNullSuccess = { [weak self] (response: DownloadStartResponse) in
            guard let self = self else {
                download.delegate = nil
                completionHandler(nil)
                return false
            }
            self.completeNativeDownload(
                download: download,
                downloadId: downloadId,
                response: response,
                suggestedFilename: suggestedFilename,
                completionHandler: completionHandler
            )
            return false
        }
        if let channelDelegate = channelDelegate {
            channelDelegate.onDownloadStarting(request: downloadStartRequest, callback: callback)
        } else {
            callback.defaultBehaviour(nil)
        }
    }

    @available(iOS 14.5, *)
    private func completeNativeDownload(
        download: WKDownload,
        downloadId: String,
        response: DownloadStartResponse?,
        suggestedFilename: String,
        completionHandler: @escaping (URL?) -> Void
    ) {
        if response == nil || response?.action == 0 || response?.handled != true ||
            response?.resultFilePath == nil || response?.resultFilePath?.isEmpty == true {
            download.delegate = nil
            completionHandler(nil)
            return
        }
        let destination = URL(fileURLWithPath: response!.resultFilePath!)
        try? FileManager.default.createDirectory(
            at: destination.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        if let plugin = plugin {
            let job = DownloadJobController(
                plugin: plugin,
                id: downloadId,
                download: download,
                destinationURL: destination
            )
            plugin.downloadJobManager?.jobs[downloadId] = job
        }
        completionHandler(destination)
    }

    public func setAudioMuted(muted: Bool, completionHandler: @escaping () -> Void) {
        audioMuted = muted
        if #available(iOS 15.0, *) {
            setAllMediaPlaybackSuspended(muted, completionHandler: completionHandler)
        } else {
            completionHandler()
        }
    }

    public func isAudioMuted() -> Bool {
        return audioMuted
    }

    public func fetchWebViewData(dataTypes: [Int], completionHandler: @escaping (FlutterStandardTypedData?) -> Void) {
        if #available(iOS 26.0, *) {
            fetchData(of: .sessionStorage) { data, _ in
                if let data = data {
                    completionHandler(FlutterStandardTypedData(bytes: data))
                } else {
                    completionHandler(nil)
                }
            }
        } else {
            completionHandler(nil)
        }
    }

    public func restoreWebViewData(data: Data, completionHandler: @escaping () -> Void) {
        if #available(iOS 26.0, *) {
            restoreData(data) { _ in
                completionHandler()
            }
        } else {
            completionHandler()
        }
    }

    public func isBlockedByScreenTimeValue() -> Bool {
        if #available(iOS 26.0, *) {
            return isBlockedByScreenTime
        }
        return false
    }
    
    public func webView(_ webView: WKWebView,
                 decidePolicyFor navigationAction: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        guard lifecycle.acceptsCallbacks else {
            decisionHandler(.cancel)
            return
        }
        // Rules were requested but none are in force: the page would run with no restrictions,
        // so the navigation waits for them, and is refused if they failed.
        if requestedContentRuleListIdentifier != "", appliedContentRuleList == nil {
            guard contentRuleListPending else {
                decisionHandler(.cancel)
                return
            }
            contentRuleListWaiters.append { [weak self] applied in
                guard let self = self, applied else {
                    decisionHandler(.cancel)
                    return
                }
                self.webView(webView, decidePolicyFor: navigationAction, decisionHandler: decisionHandler)
            }
            return
        }
        let decisionID = UUID()
        var decisionHandlerCalled = false
        let completeDecision: (WKNavigationActionPolicy) -> Void = { [weak self] policy in
            guard !decisionHandlerCalled else { return }
            decisionHandlerCalled = true
            self?.pendingNavigationActionDecisionHandlers.removeValue(forKey: decisionID)
            self?.pendingNavigationActionDecisionCount = max(0, (self?.pendingNavigationActionDecisionCount ?? 1) - 1)
            decisionHandler(policy)
            if self?.lifecycle.acceptsCallbacks == true {
                self?.flushPendingNavigationActionLoadRequests()
            } else {
                self?.pendingNavigationActionLoadRequests.removeAll()
                self?.isLoadingPendingNavigationAction = false
            }
        }
        pendingNavigationActionDecisionHandlers[decisionID] = {
            completeDecision(.cancel)
        }
        let callback = WebViewChannelDelegate.ShouldOverrideUrlLoadingCallback()
        callback.nonNullSuccess = { (response: WKNavigationActionPolicy) in
            completeDecision(response)
            return false
        }
        callback.defaultBehaviour = { (_: WKNavigationActionPolicy?) in
            completeDecision(.allow)
        }
        callback.error = { [weak callback] (code: String, message: String?, details: Any?) in
            print(code + ", " + (message ?? ""))
            callback?.defaultBehaviour(nil)
        }

        let runCallback = {
            guard self.lifecycle.acceptsCallbacks else {
                completeDecision(.cancel)
                return
            }
            if let useShouldOverrideUrlLoading = self.settings?.useShouldOverrideUrlLoading, useShouldOverrideUrlLoading, let channelDelegate = self.channelDelegate {
                channelDelegate.shouldOverrideUrlLoading(navigationAction: navigationAction, callback: callback)
            } else {
                callback.defaultBehaviour(nil)
            }
        }
        pendingNavigationActionDecisionCount += 1
        
        if windowId != nil, !windowCreated {
            windowBeforeCreatedCallbacks.append(runCallback)
        } else {
            runCallback()
        }
    }
    
    public func webView(_ webView: WKWebView,
                 decidePolicyFor navigationResponse: WKNavigationResponse,
                 decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void) {
        guard lifecycle.acceptsCallbacks else {
            decisionHandler(.allow)
            return
        }
        if let response = navigationResponse.response as? HTTPURLResponse, response.statusCode >= 400 {
            let request = WebResourceRequest.init(fromWKNavigationResponse: navigationResponse)
            let errorResponse = WebResourceResponse.init(fromWKNavigationResponse: navigationResponse)
            channelDelegate?.onReceivedHttpError(request: request, errorResponse: errorResponse)
        }
        
        let useOnNavigationResponse = settings?.useOnNavigationResponse
        
        if useOnNavigationResponse != nil, useOnNavigationResponse! {
            var decisionHandlerCalled = false
            let callback = WebViewChannelDelegate.NavigationResponseCallback()
            callback.nonNullSuccess = { (response: WKNavigationResponsePolicy) in
                decisionHandlerCalled = true
                decisionHandler(response)
                return false
            }
            callback.defaultBehaviour = { (response: WKNavigationResponsePolicy?) in
                if !decisionHandlerCalled {
                    decisionHandlerCalled = true
                    decisionHandler(.allow)
                }
            }
            callback.error = { [weak callback] (code: String, message: String?, details: Any?) in
                print(code + ", " + (message ?? ""))
                callback?.defaultBehaviour(nil)
            }
            
            if let channelDelegate = channelDelegate {
                channelDelegate.onNavigationResponse(navigationResponse: navigationResponse, callback: callback)
            } else {
                callback.defaultBehaviour(nil)
            }
        }
        
        if let useOnDownloadStart = settings?.useOnDownloadStart, useOnDownloadStart {
            if #available(iOS 14.5, *), !navigationResponse.canShowMIMEType, useOnNavigationResponse == nil || !useOnNavigationResponse! {
                decisionHandler(.download)
                return
            } else {
                let mimeType = navigationResponse.response.mimeType
                if let url = navigationResponse.response.url, navigationResponse.isForMainFrame {
                    if url.scheme != "file", mimeType != nil, !mimeType!.starts(with: "text/") {
                        let downloadStartRequest = DownloadStartRequest(url: url.absoluteString,
                                                                        userAgent: nil,
                                                                        contentDisposition: nil,
                                                                        mimeType: mimeType,
                                                                        contentLength: navigationResponse.response.expectedContentLength,
                                                                        suggestedFilename: navigationResponse.response.suggestedFilename,
                                                                        textEncodingName: navigationResponse.response.textEncodingName)
                        channelDelegate?.onDownloadStarting(request: downloadStartRequest)
                        if useOnNavigationResponse == nil || !useOnNavigationResponse! {
                            decisionHandler(.cancel)
                        }
                        return
                    }
                }
            }
        }
        
        if useOnNavigationResponse == nil || !useOnNavigationResponse! {
            decisionHandler(.allow)
        }
    }
    
    public func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        guard lifecycle.acceptsCallbacks else { return }
        currentOriginalUrl = url
        lastTouchPoint = nil
        finishPendingAsyncJavaScriptCallsOnNavigation()
        windowIdJSInitializationGeneration += 1
        windowIdJSInitializationScheduled = false
        windowIdJSInitializationInFlight = false
        windowIdJSInitializedForCurrentNavigation = false

        disposeWebMessageChannels()
        
        if #available(iOS 14.0, *) {
            configuration.userContentController.resetContentWorlds(windowId: windowId)
        }

        initializeWindowIdJS()
        
        channelDelegate?.onLoadStart(url: url?.absoluteString)
        
        inAppBrowserDelegate?.didStartNavigation(url: url)
    }
    
    public func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        guard lifecycle.acceptsCallbacks else { return }
        windowIdJSInitializedForCurrentNavigation = false
        initializeWindowIdJS()
        
        InAppWebView.credentialsProposed = []
        evaluateJavaScript(JavaScriptBridgeJS.PLATFORM_READY_JS_SOURCE, completionHandler: nil)
        
        // sometimes scrollView.contentSize doesn't fit all the frame.size available
        // so, we call setNeedsLayout to redraw the layout
        let webViewFrameSize = frame.size
        let scrollViewSize = scrollView.contentSize
        if (scrollViewSize.width < webViewFrameSize.width || scrollViewSize.height < webViewFrameSize.height) {
            setNeedsLayout()
        }

        channelDelegate?.onLoadStop(url: url?.absoluteString)
        
        inAppBrowserDelegate?.didFinishNavigation(url: url)
    }
    
    public func webView(_ view: WKWebView,
                 didFailProvisionalNavigation navigation: WKNavigation!,
                 withError error: Error) {
        webView(view, didFail: navigation, withError: error)
    }
    
    public func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        guard lifecycle.acceptsCallbacks else { return }
        InAppWebView.credentialsProposed = []
        
        var urlError: URL = url ?? URL(string: "about:blank")!
        var errorCode = -1
        var errorDescription = "domain=\(error._domain), code=\(error._code), \(error.localizedDescription)"
        
        if let info = error as? URLError {
            if let failingURL = info.failingURL {
                urlError = failingURL
            }
            errorCode = info.code.rawValue
            errorDescription = info.localizedDescription
        }
        else if let info = error._userInfo as? [String: Any] {
            if let failingUrl = info[NSURLErrorFailingURLErrorKey] as? URL {
                urlError = failingUrl
            }
            if let failingUrlString = info[NSURLErrorFailingURLStringErrorKey] as? String,
               let failingUrl = URL(string: failingUrlString) {
                urlError = failingUrl
            }
        }
        
        let webResourceRequest = WebResourceRequest(url: urlError, headers: nil)
        let webResourceError = WebResourceError(type: errorCode, errorDescription: errorDescription)
        
        channelDelegate?.onReceivedError(request: webResourceRequest, error: webResourceError)
        
        inAppBrowserDelegate?.didFailNavigation(url: url, error: error)
    }
    
    public func webView(_ webView: WKWebView, didReceive challenge: URLAuthenticationChallenge, completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
        guard lifecycle.acceptsCallbacks else {
            completionHandler(.performDefaultHandling, nil)
            return
        }
        var completionHandlerCalled = false
        if challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodHTTPBasic ||
            challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodDefault ||
            challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodHTTPDigest ||
            challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodNegotiate ||
            challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodNTLM {
            let host = challenge.protectionSpace.host
            let prot = challenge.protectionSpace.protocol
            let realm = challenge.protectionSpace.realm
            let port = challenge.protectionSpace.port
            
            let callback = WebViewChannelDelegate.ReceivedHttpAuthRequestCallback()
            callback.nonNullSuccess = { (response: HttpAuthResponse) in
                if let action = response.action {
                    completionHandlerCalled = true
                    switch action {
                        case 0:
                            InAppWebView.credentialsProposed = []
                            // used .performDefaultHandling to maintain consistency with Android
                            // because .cancelAuthenticationChallenge will call webView(_:didFail:withError:)
                            completionHandler(.performDefaultHandling, nil)
                            //completionHandler(.cancelAuthenticationChallenge, nil)
                            break
                        case 1:
                            let username = response.username
                            let password = response.password
                            let permanentPersistence = response.permanentPersistence
                            let persistence = (permanentPersistence) ? URLCredential.Persistence.permanent : URLCredential.Persistence.forSession
                            let credential = URLCredential(user: username, password: password, persistence: persistence)
                            completionHandler(.useCredential, credential)
                            break
                        case 2:
                            if InAppWebView.credentialsProposed.count == 0 {
                                for (protectionSpace, credentials) in CredentialDatabase.credentialStore.allCredentials {
                                    if protectionSpace.host == host && protectionSpace.realm == realm &&
                                    protectionSpace.protocol == prot && protectionSpace.port == port {
                                        for credential in credentials {
                                            InAppWebView.credentialsProposed.append(credential.value)
                                        }
                                        break
                                    }
                                }
                            }
                            if InAppWebView.credentialsProposed.count == 0, let credential = challenge.proposedCredential {
                                InAppWebView.credentialsProposed.append(credential)
                            }
                            
                            if let credential = InAppWebView.credentialsProposed.popLast() {
                                completionHandler(.useCredential, credential)
                            }
                            else {
                                completionHandler(.performDefaultHandling, nil)
                            }
                            break
                        default:
                            InAppWebView.credentialsProposed = []
                            completionHandler(.performDefaultHandling, nil)
                    }
                    return false
                }
                return true
            }
            callback.defaultBehaviour = { (response: HttpAuthResponse?) in
                if !completionHandlerCalled {
                    completionHandlerCalled = true
                    completionHandler(.performDefaultHandling, nil)
                }
            }
            callback.error = { [weak callback] (code: String, message: String?, details: Any?) in
                print(code + ", " + (message ?? ""))
                callback?.defaultBehaviour(nil)
            }
            
            let runCallback = {
                if let channelDelegate = self.channelDelegate {
                    channelDelegate.onReceivedHttpAuthRequest(challenge: HttpAuthenticationChallenge(fromChallenge: challenge), callback: callback)
                } else {
                    callback.defaultBehaviour(nil)
                }
            }
            
            if windowId != nil, !windowCreated {
                windowBeforeCreatedCallbacks.append(runCallback)
            } else {
                runCallback()
            }
        }
        else if challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust {
            guard let serverTrust = challenge.protectionSpace.serverTrust else {
                completionHandler(.performDefaultHandling, nil)
                return
            }
            
            if let scheme = challenge.protectionSpace.protocol, scheme == "https" {
                // workaround for ProtectionSpace SSL Certificate
                // https://github.com/pichillilorenzo/flutter_inappwebview/issues/1678
                DispatchQueue.global().async {
                    if let sslCertificate = challenge.protectionSpace.sslCertificate {
                        DispatchQueue.main.async {
                            InAppWebView.sslCertificatesMap[challenge.protectionSpace.host] = sslCertificate
                        }
                    }
                }
            }
            
            let callback = WebViewChannelDelegate.ReceivedServerTrustAuthRequestCallback()
            callback.nonNullSuccess = { (response: ServerTrustAuthResponse) in
                if let action = response.action {
                    completionHandlerCalled = true
                    switch action {
                        case 0:
                            InAppWebView.credentialsProposed = []
                            completionHandler(.cancelAuthenticationChallenge, nil)
                            break
                        case 1:
                            // workaround for https://github.com/pichillilorenzo/flutter_inappwebview/issues/1924
                            DispatchQueue.global().async {
                                let exceptions = SecTrustCopyExceptions(serverTrust)
                                SecTrustSetExceptions(serverTrust, exceptions)
                                let credential = URLCredential(trust: serverTrust)
                                completionHandler(.useCredential, credential)
                            }
                            break
                        default:
                            InAppWebView.credentialsProposed = []
                            completionHandler(.performDefaultHandling, nil)
                    }
                    return false
                }
                return true
            }
            callback.defaultBehaviour = { (response: ServerTrustAuthResponse?) in
                if !completionHandlerCalled {
                    completionHandlerCalled = true
                    completionHandler(.performDefaultHandling, nil)
                }
            }
            callback.error = { [weak callback] (code: String, message: String?, details: Any?) in
                print(code + ", " + (message ?? ""))
                callback?.defaultBehaviour(nil)
            }
            
            let runCallback = {
                if let channelDelegate = self.channelDelegate {
                    channelDelegate.onReceivedServerTrustAuthRequest(challenge: ServerTrustChallenge(fromChallenge: challenge), callback: callback)
                } else {
                    callback.defaultBehaviour(nil)
                }
            }
            
            if windowId != nil, !windowCreated {
                windowBeforeCreatedCallbacks.append(runCallback)
            } else {
                runCallback()
            }
        }
        else if challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodClientCertificate {
            let callback = WebViewChannelDelegate.ReceivedClientCertRequestCallback()
            callback.nonNullSuccess = { (response: ClientCertResponse) in
                if let action = response.action {
                    completionHandlerCalled = true
                    switch action {
                        case 0:
                            completionHandler(.cancelAuthenticationChallenge, nil)
                            break
                        case 1:
                            let certificatePath = response.certificatePath
                            let certificatePassword = response.certificatePassword ?? "";
                            
                            var path: String = certificatePath
                            do {
                                if let plugin = self.plugin {
                                    path = try Util.getAbsPathAsset(plugin: plugin, assetFilePath: certificatePath)
                                }
                            } catch {}
                            
                            if let PKCS12Data = NSData(contentsOfFile: path),
                               let identityAndTrust: IdentityAndTrust = self.extractIdentity(PKCS12Data: PKCS12Data, password: certificatePassword) {
                                let urlCredential: URLCredential = URLCredential(
                                    identity: identityAndTrust.identityRef,
                                    certificates: identityAndTrust.certArray as? [AnyObject],
                                    persistence: URLCredential.Persistence.forSession);
                                completionHandler(.useCredential, urlCredential)
                            } else {
                                completionHandler(.performDefaultHandling, nil)
                            }
                            
                            break
                        case 2:
                            completionHandler(.cancelAuthenticationChallenge, nil)
                            break
                        default:
                            completionHandler(.performDefaultHandling, nil)
                    }
                    return false
                }
                return true
            }
            callback.defaultBehaviour = { (response: ClientCertResponse?) in
                if !completionHandlerCalled {
                    completionHandlerCalled = true
                    completionHandler(.performDefaultHandling, nil)
                }
            }
            callback.error = { [weak callback] (code: String, message: String?, details: Any?) in
                print(code + ", " + (message ?? ""))
                callback?.defaultBehaviour(nil)
            }
            
            let runCallback = {
                if let channelDelegate = self.channelDelegate {
                    channelDelegate.onReceivedClientCertRequest(challenge: ClientCertChallenge(fromChallenge: challenge), callback: callback)
                } else {
                    callback.defaultBehaviour(nil)
                }
            }
            
            if windowId != nil, !windowCreated {
                windowBeforeCreatedCallbacks.append(runCallback)
            } else {
                runCallback()
            }
        }
        else {
            completionHandler(.performDefaultHandling, nil)
        }
    }
    
    struct IdentityAndTrust {
        var identityRef: SecIdentity
        var trust: SecTrust
        var certArray: AnyObject
    }

    func extractIdentity(PKCS12Data: NSData, password: String) -> IdentityAndTrust? {
        var identityAndTrust: IdentityAndTrust?
        var securityError: OSStatus = errSecSuccess

        var importResult: CFArray?
        securityError = SecPKCS12Import(
            PKCS12Data as NSData,
            [kSecImportExportPassphrase as String: password] as NSDictionary,
            &importResult
        )

        if securityError == errSecSuccess {
            let certItems: CFArray = importResult! as CFArray
            let certItemsArray: Array = certItems as Array
            let dict: AnyObject? = certItemsArray.first
            if let certEntry: Dictionary = dict as? Dictionary<String, AnyObject> {
                // grab the identity
                let identityPointer: AnyObject? = certEntry["identity"]
                let secIdentityRef:SecIdentity = (identityPointer as! SecIdentity?)!
                // grab the trust
                let trustPointer: AnyObject? = certEntry["trust"]
                let trustRef:SecTrust = trustPointer as! SecTrust
                // grab the cert
                let chainPointer: AnyObject? = certEntry["chain"]
                identityAndTrust = IdentityAndTrust(identityRef: secIdentityRef, trust: trustRef, certArray:  chainPointer!)
            }
        } else {
            print("Security Error: " + securityError.description)
            if #available(iOS 11.3, *) {
                print(SecCopyErrorMessageString(securityError, nil) ?? "")
            }
        }
        return identityAndTrust
    }
    
    /// Presents a JavaScript panel from the topmost view controller. WebKit
    /// requires every panel completion handler to be called, so `onFailure`
    /// answers the panel when UIKit cannot present it (another controller is
    /// being dismissed, the view is off-screen, or `present` is rejected).
    func presentJavaScriptPanel(_ panel: UIAlertController, onFailure: @escaping () -> Void) {
        var presenter: UIViewController? = inAppBrowserDelegate != nil
            ? inAppBrowserDelegate as? InAppBrowserWebViewController
            : (window ?? UIApplication.shared.activeKeyWindow)?.rootViewController
        while let presented = presenter?.presentedViewController, !presented.isBeingDismissed {
            presenter = presented
        }
        guard let presenter = presenter,
              !presenter.isBeingDismissed,
              presenter.viewIfLoaded?.window != nil else {
            onFailure()
            return
        }
        presenter.present(panel, animated: true, completion: nil)
        if panel.presentingViewController == nil {
            onFailure()
        }
    }

    func createAlertDialog(message: String?, responseMessage: String?, confirmButtonTitle: String?, completionHandler: @escaping () -> Void) {
        let title = responseMessage != nil && !responseMessage!.isEmpty ? responseMessage : message
        let okButton = confirmButtonTitle != nil && !confirmButtonTitle!.isEmpty ? confirmButtonTitle : NSLocalizedString("Ok", comment: "")
        let alertController = UIAlertController(title: title, message: nil,
                                                preferredStyle: UIAlertController.Style.alert);
        
        alertController.addAction(UIAlertAction(title: okButton, style: UIAlertAction.Style.default) {
            _ in completionHandler()}
        )
        
        presentJavaScriptPanel(alertController) {
            completionHandler()
        }
    }
    
    public func webView(_ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping () -> Void) {
        guard lifecycle.acceptsCallbacks else {
            completionHandler()
            return
        }

        if (isPausedTimers) {
            // WebKit requires every panel handler to be called; answer the
            // one that was held before replacing it.
            let previousPausedTimersCompletionHandler = isPausedTimersCompletionHandler
            isPausedTimersCompletionHandler = completionHandler
            previousPausedTimersCompletionHandler?()
            return
        }
        
        var completionHandlerCalled = false
        
        let callback = WebViewChannelDelegate.JsAlertCallback()
        callback.nonNullSuccess = { (response: JsAlertResponse) in
            if response.handledByClient {
                completionHandlerCalled = true
                let action = response.action ?? 1
                switch action {
                    case 0:
                        completionHandler()
                        break
                    default:
                        completionHandler()
                }
                return false
            }
            return true
        }
        callback.defaultBehaviour = { [weak self] (response: JsAlertResponse?) in
            if !completionHandlerCalled {
                completionHandlerCalled = true
                let responseMessage = response?.message
                let confirmButtonTitle = response?.confirmButtonTitle
                guard let self = self else {
                    completionHandler()
                    return
                }
                self.createAlertDialog(message: message, responseMessage: responseMessage,
                                       confirmButtonTitle: confirmButtonTitle, completionHandler: completionHandler)
            }
        }
        callback.error = { (code: String, message: String?, details: Any?) in
            if !completionHandlerCalled {
                completionHandlerCalled = true
                print(code + ", " + (message ?? ""))
                completionHandler()
            }
        }
        
        if let channelDelegate = channelDelegate {
            channelDelegate.onJsAlert(url: frame.request.url, message: message, isMainFrame: frame.isMainFrame, callback: callback)
        } else {
            callback.defaultBehaviour(nil)
        }
    }
    
    func createConfirmDialog(message: String?, responseMessage: String?, confirmButtonTitle: String?, cancelButtonTitle: String?, completionHandler: @escaping (Bool) -> Void) {
        let dialogMessage = responseMessage != nil && !responseMessage!.isEmpty ? responseMessage : message
        let okButton = confirmButtonTitle != nil && !confirmButtonTitle!.isEmpty ? confirmButtonTitle : NSLocalizedString("Ok", comment: "")
        let cancelButton = cancelButtonTitle != nil && !cancelButtonTitle!.isEmpty ? cancelButtonTitle : NSLocalizedString("Cancel", comment: "")
        
        let confirmController = UIAlertController(title: nil, message: dialogMessage, preferredStyle: .alert)
        
        confirmController.addAction(UIAlertAction(title: okButton, style: .default, handler: { (action) in
            completionHandler(true)
        }))
        
        confirmController.addAction(UIAlertAction(title: cancelButton, style: .cancel, handler: { (action) in
            completionHandler(false)
        }))
        
        presentJavaScriptPanel(confirmController) {
            completionHandler(false)
        }
    }
    
    public func webView(_ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo,
                 completionHandler: @escaping (Bool) -> Void) {
        guard lifecycle.acceptsCallbacks else {
            completionHandler(false)
            return
        }
        var completionHandlerCalled = false
        
        let callback = WebViewChannelDelegate.JsConfirmCallback()
        callback.nonNullSuccess = { (response: JsConfirmResponse) in
            if response.handledByClient {
                completionHandlerCalled = true
                let action = response.action ?? 1
                switch action {
                    case 0:
                        completionHandler(true)
                        break
                    case 1:
                        completionHandler(false)
                        break
                    default:
                        completionHandler(false)
                }
                return false
            }
            return true
        }
        callback.defaultBehaviour = { [weak self] (response: JsConfirmResponse?) in
            if !completionHandlerCalled {
                completionHandlerCalled = true
                let responseMessage = response?.message
                let confirmButtonTitle = response?.confirmButtonTitle
                let cancelButtonTitle = response?.cancelButtonTitle
                guard let self = self else {
                    completionHandler(false)
                    return
                }
                self.createConfirmDialog(message: message, responseMessage: responseMessage, confirmButtonTitle: confirmButtonTitle, cancelButtonTitle: cancelButtonTitle, completionHandler: completionHandler)
            }
        }
        callback.error = { (code: String, message: String?, details: Any?) in
            if !completionHandlerCalled {
                completionHandlerCalled = true
                print(code + ", " + (message ?? ""))
                completionHandler(false)
            }
        }
        
        if let channelDelegate = channelDelegate {
            channelDelegate.onJsConfirm(url: frame.request.url, message: message, isMainFrame: frame.isMainFrame, callback: callback)
        } else {
            callback.defaultBehaviour(nil)
        }
    }

    func createPromptDialog(message: String, defaultValue: String?, responseMessage: String?, confirmButtonTitle: String?, cancelButtonTitle: String?, value: String?, completionHandler: @escaping (String?) -> Void) {
        let dialogMessage = responseMessage != nil && !responseMessage!.isEmpty ? responseMessage : message
        let okButton = confirmButtonTitle != nil && !confirmButtonTitle!.isEmpty ? confirmButtonTitle : NSLocalizedString("Ok", comment: "")
        let cancelButton = cancelButtonTitle != nil && !cancelButtonTitle!.isEmpty ? cancelButtonTitle : NSLocalizedString("Cancel", comment: "")
        
        let promptController = UIAlertController(title: nil, message: dialogMessage, preferredStyle: .alert)
        
        promptController.addTextField { (textField) in
            textField.text = defaultValue
        }
        
        promptController.addAction(UIAlertAction(title: okButton, style: .default, handler: { (action) in
            if let v = value {
                completionHandler(v)
            }
            else if let text = promptController.textFields?.first?.text {
                completionHandler(text)
            } else {
                completionHandler("")
            }
        }))
        
        promptController.addAction(UIAlertAction(title: cancelButton, style: .cancel, handler: { (action) in
            completionHandler(nil)
        }))
        
        presentJavaScriptPanel(promptController) {
            completionHandler(nil)
        }
    }
    
    public func webView(_ webView: WKWebView, runJavaScriptTextInputPanelWithPrompt message: String, defaultText defaultValue: String?, initiatedByFrame frame: WKFrameInfo,
                 completionHandler: @escaping (String?) -> Void) {
        guard lifecycle.acceptsCallbacks else {
            completionHandler(nil)
            return
        }

        var completionHandlerCalled = false
        
        let callback = WebViewChannelDelegate.JsPromptCallback()
        callback.nonNullSuccess = { (response: JsPromptResponse) in
            if response.handledByClient {
                completionHandlerCalled = true
                let action = response.action ?? 1
                switch action {
                    case 0:
                        completionHandler(response.value)
                        break
                    case 1:
                        completionHandler(nil)
                        break
                    default:
                        completionHandler(nil)
                }
                return false
            }
            return true
        }
        callback.defaultBehaviour = { [weak self] (response: JsPromptResponse?) in
            if !completionHandlerCalled {
                completionHandlerCalled = true
                let responseMessage = response?.message
                let confirmButtonTitle = response?.confirmButtonTitle
                let cancelButtonTitle = response?.cancelButtonTitle
                let value = response?.value
                guard let self = self else {
                    completionHandler(nil)
                    return
                }
                guard self.settings?.enableNativePromptDialog != false else {
                    completionHandler(nil)
                    return
                }
                self.createPromptDialog(message: message, defaultValue: defaultValue, responseMessage: responseMessage, confirmButtonTitle: confirmButtonTitle,
                                        cancelButtonTitle: cancelButtonTitle, value: value, completionHandler: completionHandler)
            }
        }
        callback.error = { (code: String, message: String?, details: Any?) in
            if !completionHandlerCalled {
                completionHandlerCalled = true
                print(code + ", " + (message ?? ""))
                completionHandler(nil)
            }
        }
        
        if let channelDelegate = channelDelegate {
            channelDelegate.onJsPrompt(url: frame.request.url, message: message, defaultValue: defaultValue, isMainFrame: frame.isMainFrame, callback: callback)
        } else {
            callback.defaultBehaviour(nil)
        }
    }
    
    /// UIScrollViewDelegate is somehow bugged:
    /// if InAppWebView implements the UIScrollViewDelegate protocol and implement the scrollViewDidScroll event,
    /// then, when the user scrolls the content, the webview content is not rendered (just white space).
    /// Calling setNeedsLayout() resolves this problem, but, for some reason, the bounce effect is canceled.
    ///
    /// So, to track the same event, without implementing the scrollViewDidScroll event, we create
    /// an observer that observes the scrollView.contentOffset property.
    /// This way, we don't need to call setNeedsLayout() and all works fine.
    public func onScrollChanged(startedByUser: Bool, oldContentOffset: CGPoint?) {
        let disableVerticalScroll = settings?.disableVerticalScroll ?? false
        let disableHorizontalScroll = settings?.disableHorizontalScroll ?? false
        if startedByUser {
            if disableVerticalScroll && disableHorizontalScroll {
                scrollView.contentOffset = CGPoint(x: lastScrollX, y: lastScrollY)
            }
            else if disableVerticalScroll {
                if scrollView.contentOffset.y >= 0 || scrollView.contentOffset.y < 0 {
                    scrollView.contentOffset = CGPoint(x: scrollView.contentOffset.x, y: lastScrollY)
                }
            }
            else if disableHorizontalScroll {
                if scrollView.contentOffset.x >= 0 || scrollView.contentOffset.x < 0 {
                    scrollView.contentOffset = CGPoint(x: lastScrollX, y: scrollView.contentOffset.y)
                }
            }
        }
        if (!disableVerticalScroll && !disableHorizontalScroll) ||
            (disableVerticalScroll && scrollView.contentOffset.x != oldContentOffset?.x) ||
            (disableHorizontalScroll && scrollView.contentOffset.y != oldContentOffset?.y) {
            let x = Int(scrollView.contentOffset.x / scrollView.contentScaleFactor)
            let y = Int(scrollView.contentOffset.y / scrollView.contentScaleFactor)
            channelDelegate?.onScrollChanged(x: x, y: y)
        }
        lastScrollX = scrollView.contentOffset.x
        lastScrollY = scrollView.contentOffset.y
        
        let overScrolledHorizontally = lastScrollX < 0 || lastScrollX > (scrollView.contentSize.width - scrollView.frame.size.width)
        let overScrolledVertically = lastScrollY < 0 || lastScrollY > (scrollView.contentSize.height - scrollView.frame.size.height)
        if overScrolledHorizontally || overScrolledVertically {
            let x = Int(lastScrollX / scrollView.contentScaleFactor)
            let y = Int(lastScrollY / scrollView.contentScaleFactor)
            channelDelegate?.onOverScrolled(x: x, y: y,
                           clampedX: overScrolledHorizontally,
                           clampedY: overScrolledVertically)
        }
    }
    
    public func onContentSizeChanged(oldContentSize: CGSize) {
        channelDelegate?.onContentSizeChanged(oldContentSize: oldContentSize,
                                              newContentSize: scrollView.contentSize)
    }
    
    public func scrollViewDidZoom(_ scrollView: UIScrollView) {
        let newScale = Float(scrollView.zoomScale)
        if newScale != oldZoomScale {
            channelDelegate?.onZoomScaleChanged(newScale: newScale, oldScale: oldZoomScale)
            oldZoomScale = newScale
        }
    }
    
    public func webView(_ webView: WKWebView,
                        createWebViewWith configuration: WKWebViewConfiguration,
                  for navigationAction: WKNavigationAction,
                  windowFeatures: WKWindowFeatures) -> WKWebView? {
        guard lifecycle.acceptsCallbacks else { return nil }

        var windowId: Int64 = 0
        let inAppWebViewManager = plugin?.inAppWebViewManager
        if let inAppWebViewManager = inAppWebViewManager {
            inAppWebViewManager.windowAutoincrementId += 1
            windowId = inAppWebViewManager.windowAutoincrementId
        } else {
            return nil
        }
        
        let windowWebView = InAppWebView(id: nil, plugin: nil, frame: self.bounds, configuration: configuration, contextMenu: nil)
        windowWebView.windowId = windowId

        let webViewTransport = WebViewTransport(
            webView: windowWebView,
            request: navigationAction.request
        )

        inAppWebViewManager?.windowWebViews[windowId] = webViewTransport
        
        let createWindowAction = CreateWindowAction(navigationAction: navigationAction, windowId: windowId, windowFeatures: windowFeatures, isDialog: nil)
        
        let callback = WebViewChannelDelegate.CreateWindowCallback()
        callback.nonNullSuccess = { (handledByClient: Bool) in
            return !handledByClient
        }
        callback.defaultBehaviour = { (handledByClient: Bool?) in
            // A nil/false onCreateWindow result means that the host did not
            // accept the popup. Keep the WebKit target window blocked, just
            // like Android and the public API contract; callers that want to
            // reuse the current WebView can explicitly call loadUrl from the
            // callback before returning false.
            inAppWebViewManager?.windowWebViews.removeValue(forKey: windowId)
        }
        callback.error = { [weak callback] (code: String, message: String?, details: Any?) in
            print(code + ", " + (message ?? ""))
            callback?.defaultBehaviour(nil)
        }
        
        if let channelDelegate = channelDelegate {
            channelDelegate.onCreateWindow(createWindowAction: createWindowAction, callback: callback)
        } else {
            callback.defaultBehaviour(nil)
        }
        
        return windowWebView
    }
    
    public func webView(_ webView: WKWebView,
                        authenticationChallenge challenge: URLAuthenticationChallenge,
                        shouldAllowDeprecatedTLS decisionHandler: @escaping (Bool) -> Void) {
        guard lifecycle.acceptsCallbacks else {
            decisionHandler(false)
            return
        }
        var decisionHandlerCalled = false
        let callback = WebViewChannelDelegate.ShouldAllowDeprecatedTLSCallback()
        callback.nonNullSuccess = { (action: Bool) in
            decisionHandlerCalled = true
            decisionHandler(action)
            return false
        }
        callback.defaultBehaviour = { (action: Bool?) in
            if !decisionHandlerCalled {
                decisionHandlerCalled = true
                decisionHandler(false)
            }
        }
        callback.error = { [weak callback] (code: String, message: String?, details: Any?) in
            print(code + ", " + (message ?? ""))
            callback?.defaultBehaviour(nil)
        }
        
        let runCallback = {
            if let channelDelegate = self.channelDelegate {
                channelDelegate.shouldAllowDeprecatedTLS(challenge: challenge, callback: callback)
            } else {
                callback.defaultBehaviour(nil)
            }
        }
        
        if windowId != nil, !windowCreated {
            windowBeforeCreatedCallbacks.append(runCallback)
        } else {
            runCallback()
        }
    }
    
    public func webViewDidClose(_ webView: WKWebView) {
        guard lifecycle.acceptsCallbacks else { return }
        channelDelegate?.onCloseWindow()
    }
    
    public func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        guard lifecycle.markRendererLost() else { return }
        channelDelegate?.onWebContentProcessDidTerminate()
    }
    
    public func webView(_ webView: WKWebView,
                        didCommit navigation: WKNavigation!) {
        guard lifecycle.acceptsCallbacks else { return }
        channelDelegate?.onPageCommitVisible(url: url?.absoluteString)
    }
    
    public func webView(_ webView: WKWebView,
                        didReceiveServerRedirectForProvisionalNavigation navigation: WKNavigation!) {
        guard lifecycle.acceptsCallbacks else { return }
        channelDelegate?.onDidReceiveServerRedirectForProvisionalNavigation()
    }
    
//    @available(iOS 13.0, *)
//    public func webView(_ webView: WKWebView,
//                        contextMenuConfigurationForElement elementInfo: WKContextMenuElementInfo,
//                        completionHandler: @escaping (UIContextMenuConfiguration?) -> Void) {
//        print("contextMenuConfigurationForElement")
//        let actionProvider: UIContextMenuActionProvider = { _ in
//            let editMenu = UIMenu(title: "Edit...", children: [
//                UIAction(title: "Copy") { action in
//
//                },
//                UIAction(title: "Duplicate") { action in
//
//                }
//            ])
//            return UIMenu(title: "Title", children: [
//                UIAction(title: "Share") { action in
//
//                },
//                editMenu
//            ])
//        }
//        let contextMenuConfiguration = UIContextMenuConfiguration(identifier: nil, previewProvider: nil, actionProvider: actionProvider)
//        //completionHandler(contextMenuConfiguration)
//        completionHandler(nil)
////        onContextMenuConfigurationForElement(linkURL: elementInfo.linkURL?.absoluteString, result: nil/*{(result) -> Void in
////            if result is FlutterError {
////                print((result as! FlutterError).message ?? "")
////            }
////            else if (result as? NSObject) == FlutterMethodNotImplemented {
////                completionHandler(nil)
////            }
////            else {
////                var response: [String: Any]
////                if let r = result {
////                    response = r as! [String: Any]
////                    var action = response["action"] as? Int
////                    action = action != nil ? action : 0;
////                    switch action {
////                        case 0:
////                            break
////                        case 1:
////                            break
////                        default:
////                            completionHandler(nil)
////                    }
////                    return;
////                }
////                completionHandler(nil)
////            }
////        }*/)
//    }
////
//    @available(iOS 13.0, *)
//    public func webView(_ webView: WKWebView,
//                        contextMenuDidEndForElement elementInfo: WKContextMenuElementInfo) {
//        print("contextMenuDidEndForElement")
//        print(elementInfo)
//        //onContextMenuDidEndForElement(linkURL: elementInfo.linkURL?.absoluteString)
//    }
//
//    @available(iOS 13.0, *)
//    public func webView(_ webView: WKWebView,
//                        contextMenuForElement elementInfo: WKContextMenuElementInfo,
//                        willCommitWithAnimator animator: UIContextMenuInteractionCommitAnimating) {
//        print("willCommitWithAnimator")
//        print(elementInfo)
////        onWillCommitWithAnimator(linkURL: elementInfo.linkURL?.absoluteString, result: nil/*{(result) -> Void in
////            if result is FlutterError {
////                print((result as! FlutterError).message ?? "")
////            }
////            else if (result as? NSObject) == FlutterMethodNotImplemented {
////
////            }
////            else {
////                var response: [String: Any]
////                if let r = result {
////                    response = r as! [String: Any]
////                    var action = response["action"] as? Int
////                    action = action != nil ? action : 0;
//////                    switch action {
//////                        case 0:
//////                            break
//////                        case 1:
//////                            break
//////                        default:
//////
//////                    }
////                    return;
////                }
////
////            }
////        }*/)
//    }
//
//    @available(iOS 13.0, *)
//    public func webView(_ webView: WKWebView,
//                        contextMenuWillPresentForElement elementInfo: WKContextMenuElementInfo) {
//        print("contextMenuWillPresentForElement")
//        print(elementInfo.linkURL)
//        //onContextMenuWillPresentForElement(linkURL: elementInfo.linkURL?.absoluteString)
//    }
    
    
    /// Determines if the window notification is likely for a fullscreen video/media presentation
    /// that originated from THIS specific WebView instance.
    /// Uses heuristics based on window properties rather than private class names to avoid App Store rejection.
    /// See: https://github.com/pichillilorenzo/flutter_inappwebview/issues/2754
    private func isFullscreenMediaWindow(_ notificationObject: AnyObject?) -> Bool {
        guard let fullscreenWindow = notificationObject as? UIWindow else {
            return false
        }
        
        // First, check if this WebView is still in the view hierarchy and has a window
        guard let myWindow = self.window else {
            return false
        }
        
        // Check if the fullscreen window is in the same window scene as our WebView (iOS 13+)
        // This helps ensure the fullscreen event is related to our app/scene
        if #available(iOS 13.0, *) {
            if fullscreenWindow.windowScene != myWindow.windowScene {
                return false
            }
        }
        
        let screenBounds = UIScreen.main.bounds
        let windowFrame = fullscreenWindow.frame
        
        // Check if the window is full screen or close to it (allowing small margins)
        let isFullScreenSize = windowFrame.width >= screenBounds.width * 0.9 &&
                               windowFrame.height >= screenBounds.height * 0.9
        
        // Fullscreen video windows typically have an elevated window level
        let hasElevatedWindowLevel = fullscreenWindow.windowLevel >= .normal
        
        // Exclude obvious non-media windows by checking type description
        let windowTypeDescription = NSStringFromClass(type(of: fullscreenWindow))
        let isLikelySystemWindow = windowTypeDescription.contains("Keyboard") ||
                                   windowTypeDescription.contains("TextEffects") ||
                                   windowTypeDescription.contains("Alert") ||
                                   windowTypeDescription.contains("StatusBar") ||
                                   windowTypeDescription.contains("Accessibility")
        
        if isLikelySystemWindow {
            return false
        }
        
        // For a valid fullscreen from our WebView:
        // 1. Must be fullscreen size
        // 2. Must have elevated window level (typical for video fullscreen overlays)
        // 3. Should be in the same window scene
        return isFullScreenSize && hasElevatedWindowLevel
    }
    
    private func nativeFullscreenContainerEnabled() -> Bool {
        guard #available(iOS 26.0, *) else { return false }
        return settings?.useNativeFullscreenContainer ?? true
    }

    private func rememberSeekedVideo(videoID: String, frameInfo: WKFrameInfo) {
        lastSeekedVideoID = videoID
        lastSeekedFrameInfo = frameInfo
        lastSeekedAt = Date()
    }

    private func hasRecentSeek(for videoID: String?) -> Bool {
        guard let videoID = videoID,
              lastSeekedVideoID == videoID,
              let lastSeekedAt = lastSeekedAt else {
            return false
        }
        return Date().timeIntervalSince(lastSeekedAt) <= 15
    }

    private func evaluateNativeFullscreenVideo(source: String, frameInfo: WKFrameInfo?, completion: (() -> Void)? = nil) {
        if #available(iOS 14.0, *) {
            evaluateJavaScript(source, frame: frameInfo, contentWorld: .page) { _ in
                completion?()
            }
        } else {
#if compiler(>=6.0)
            evaluateJavaScript(source) { _, _ in
                completion?()
            }
#else
            evaluateJavaScript(source) { _ in
                completion?()
            }
#endif
        }
    }

    private func beginNativeFullscreenFromRecentSeek() -> Bool {
        guard nativeFullscreenContainerEnabled(),
              fullscreenPresentationState != .handoffPending,
              fullscreenPresentationState != .nativeContainer,
              let videoID = lastSeekedVideoID,
              let frameInfo = lastSeekedFrameInfo,
              hasRecentSeek(for: videoID) else {
            return false
        }
        beginNativeFullscreenContainer(videoID: videoID, frameInfo: frameInfo)
        return true
    }

    private func beginNativeFullscreenContainer(videoID: String, frameInfo: WKFrameInfo) {
        guard nativeFullscreenContainerEnabled(),
              fullscreenPresentationState != .handoffPending,
              fullscreenPresentationState != .nativeContainer else {
            return
        }

        fullscreenPresentationState = .handoffPending
        nativeFullscreenVideoID = videoID
        nativeFullscreenFrameInfo = frameInfo

        // Apply the CSS handoff before asking WebKit to close its media
        // presentation. This keeps the same media element visible throughout
        // the transition and avoids the stale iOS 26 fullscreen surface.
        let presentContainer = { [weak self] in
            DispatchQueue.main.async { [weak self] in
                guard let self = self, self.lifecycle.acceptsCallbacks else { return }
                self.presentNativeFullscreenContainer()
            }
        }

        evaluateNativeFullscreenVideo(
            source: IOSFullscreenVideoJS.enterSource(videoID: videoID),
            frameInfo: frameInfo
        ) { [weak self] in
            guard let self = self, self.fullscreenPresentationState == .handoffPending else { return }
            if #available(iOS 16.0, *) {
                self.closeAllMediaPresentations(completionHandler: presentContainer)
            } else {
                self.closeAllMediaPresentations()
                presentContainer()
            }
        }
    }

    private func presentNativeFullscreenContainer() {
        guard fullscreenPresentationState == .handoffPending,
              nativeFullscreenVideoID != nil,
              let presenter = UIApplication.shared.visibleViewController,
              presenter.viewIfLoaded?.window != nil else {
            fallbackToWebKitFullscreen()
            return
        }

        let controller = IOSFullscreenWebViewController(webView: self)
        controller.onPresented = { [weak self] controller in
            self?.nativeFullscreenControllerDidPresent(controller)
        }
        controller.onPresentationFailed = { [weak self] controller in
            self?.nativeFullscreenPresentationFailed(controller)
        }
        controller.onRequestDismiss = { [weak self] in
            self?.exitNativeFullscreenVideo()
        }
        controller.onDismissed = { [weak self] controller in
            self?.nativeFullscreenControllerDidDismiss(controller)
        }
        nativeFullscreenController = controller
        presenter.present(controller, animated: true)
    }

    private func nativeFullscreenControllerDidPresent(_ controller: IOSFullscreenWebViewController) {
        guard nativeFullscreenController === controller,
              fullscreenPresentationState == .handoffPending else {
            return
        }
        fullscreenPresentationState = .nativeContainer
        inFullscreen = true
        fullscreenWindow = nil
        channelDelegate?.onEnterFullscreen()
    }

    private func nativeFullscreenPresentationFailed(_ controller: IOSFullscreenWebViewController) {
        guard nativeFullscreenController === controller else { return }
        fallbackToWebKitFullscreen()
        controller.dismissWithoutCallback()
        nativeFullscreenController = nil
    }

    private func exitNativeFullscreenVideo() {
        guard let videoID = nativeFullscreenVideoID else { return }
        evaluateNativeFullscreenVideo(
            source: IOSFullscreenVideoJS.exitSource(videoID: videoID),
            frameInfo: nativeFullscreenFrameInfo
        )
    }

    private func nativeFullscreenControllerDidDismiss(_ controller: IOSFullscreenWebViewController) {
        guard nativeFullscreenController === controller else { return }
        nativeFullscreenController = nil
        nativeFullscreenVideoID = nil
        nativeFullscreenFrameInfo = nil
        lastSeekedVideoID = nil
        lastSeekedFrameInfo = nil
        lastSeekedAt = nil
        fullscreenPresentationState = .none
        fullscreenWindow = nil
        if inFullscreen {
            inFullscreen = false
            channelDelegate?.onExitFullscreen()
        }
    }

    private func fallbackToWebKitFullscreen() {
        guard let videoID = nativeFullscreenVideoID else {
            fullscreenPresentationState = .none
            return
        }
        evaluateNativeFullscreenVideo(
            source: IOSFullscreenVideoJS.fallbackSource(videoID: videoID),
            frameInfo: nativeFullscreenFrameInfo
        )
        fullscreenPresentationState = .none
        nativeFullscreenVideoID = nil
        nativeFullscreenFrameInfo = nil
    }

    private func enterWebKitFullscreen(window: UIWindow?) {
        guard fullscreenPresentationState != .handoffPending,
              fullscreenPresentationState != .nativeContainer,
              !inFullscreen else {
            return
        }
        fullscreenPresentationState = .webKit
        fullscreenWindow = window
        inFullscreen = true
        channelDelegate?.onEnterFullscreen()
    }

    private func exitWebKitFullscreen() {
        guard fullscreenPresentationState == .webKit || inFullscreen else { return }
        guard fullscreenPresentationState != .handoffPending,
              fullscreenPresentationState != .nativeContainer else {
            return
        }
        fullscreenPresentationState = .none
        fullscreenWindow = nil
        if inFullscreen {
            inFullscreen = false
            channelDelegate?.onExitFullscreen()
        }
    }

    @objc func onEnterFullscreen(_ notification: Notification) {
        if beginNativeFullscreenFromRecentSeek() {
            return
        }
        if isFullscreenMediaWindow(notification.object as AnyObject?) {
            enterWebKitFullscreen(window: notification.object as? UIWindow)
        }
    }

    @objc func onExitFullscreen(_ notification: Notification) {
        guard fullscreenPresentationState == .webKit || inFullscreen else { return }
        let hiddenWindow = notification.object as? UIWindow
        let isTrackedFullscreenWindow = fullscreenWindow != nil && fullscreenWindow === hiddenWindow
        let isLikelyFullscreenExit = isTrackedFullscreenWindow || isFullscreenMediaWindow(notification.object as AnyObject?)
        if isLikelyFullscreenExit {
            exitWebKitFullscreen()
        }
    }
    
//    public func onContextMenuConfigurationForElement(linkURL: String?, result: FlutterResult?) {
//        let arguments: [String: Any?] = ["linkURL": linkURL]
//        channel?.invokeMethod("onContextMenuConfigurationForElement", arguments: arguments, result: result)
//    }
//
//    public func onContextMenuDidEndForElement(linkURL: String?) {
//        let arguments: [String: Any?] = ["linkURL": linkURL]
//        channel?.invokeMethod("onContextMenuDidEndForElement", arguments: arguments)
//    }
//
//    public func onWillCommitWithAnimator(linkURL: String?, result: FlutterResult?) {
//        let arguments: [String: Any?] = ["linkURL": linkURL]
//        channel?.invokeMethod("onWillCommitWithAnimator", arguments: arguments, result: result)
//    }
//
//    public func onContextMenuWillPresentForElement(linkURL: String?) {
//        let arguments: [String: Any?] = ["linkURL": linkURL]
//        channel?.invokeMethod("onContextMenuWillPresentForElement", arguments: arguments)
//    }

    private func handleIOSFullscreenVideoMessage(_ message: WKScriptMessage) -> Bool {
        guard message.name == IOSFullscreenVideoJS.messageHandlerName,
              let body = message.body as? [String: Any?],
              body["secret"] as? String == iosFullscreenVideoSecret,
              let type = body["type"] as? String else {
            return message.name == IOSFullscreenVideoJS.messageHandlerName
        }

        guard let videoID = body["videoId"] as? String else {
            return true
        }

        switch type {
        case "seeked":
            rememberSeekedVideo(videoID: videoID, frameInfo: message.frameInfo)
        case "fullscreenWillBegin":
            let hasSeeked = body["hasSeeked"] as? Bool ?? false
            if hasSeeked {
                rememberSeekedVideo(videoID: videoID, frameInfo: message.frameInfo)
            }
            if nativeFullscreenContainerEnabled(), (hasSeeked || hasRecentSeek(for: videoID)) {
                beginNativeFullscreenContainer(videoID: videoID, frameInfo: message.frameInfo)
            }
        case "fullscreenDidEnd":
            if fullscreenPresentationState == .webKit {
                exitWebKitFullscreen()
            }
        default:
            break
        }
        return true
    }

    public func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard lifecycle.acceptsCallbacks else { return }
        if handleIOSFullscreenVideoMessage(message) {
            return
        }

        if message.name == CallAsyncJavaScriptBelowIOS14WrapperJS.RESULT_MESSAGE_HANDLER_NAME {
            guard let messageBody = message.body as? String,
                  let data = messageBody.data(using: .utf8),
                  let jsonData = try? JSONSerialization.jsonObject(with: data, options: .mutableContainers) as? [String: Any],
                  let resultUuid = jsonData["resultUuid"] as? String else {
                return
            }

            var targetWebView = message.webView as? InAppWebView ?? self
            if let windowIdNumber = jsonData["windowId"] as? NSNumber,
               let webViewTransport = plugin?.inAppWebViewManager?.windowWebViews[windowIdNumber.int64Value] {
                targetWebView = webViewTransport.webView
            }

            if let result = targetWebView.callAsyncJavaScriptBelowIOS14Results.removeValue(forKey: resultUuid) {
                targetWebView.callAsyncJavaScriptBelowIOS14OperationIDs.removeValue(forKey: resultUuid).map { operationID in
                    targetWebView.lifecycle.completeAsyncOperation(operationID)
                }
                result([
                    "value": jsonData["value"],
                    "error": jsonData["error"]
                ])
            }
            return
        }

        guard javaScriptBridgeEnabled else {
            return
        }
        
        guard let body = message.body as? [String: Any?] else {
            return
        }
        
        guard let bridgeSecret = body["_bridgeSecret"] as? String, bridgeSecret == exceptedBridgeSecret else {
            print("Bridge access attempt with wrong secret token, possibly from malicious code from origin \(message.frameInfo.securityOrigin)")
            return
        }
        
        var sourceOrigin: URL? = nil
        let securityOrigin = message.frameInfo.securityOrigin
        let scheme = securityOrigin.protocol
        let host = securityOrigin.host
        let port = securityOrigin.port
        if !scheme.isEmpty, !host.isEmpty {
            sourceOrigin = URL(string: "\(scheme)://\(host)\(port != 0 ? ":" + String(port) : "")")
        }
        let requestUrl = message.frameInfo.request.url
        
        var isOriginAllowed = false
        if let javaScriptHandlersOriginAllowList = settings?.javaScriptHandlersOriginAllowList {
            if let origin = sourceOrigin?.absoluteString {
                for allowedOrigin in javaScriptHandlersOriginAllowList {
                    if origin.range(of: allowedOrigin, options: .regularExpression, range: nil, locale: nil) != nil {
                        isOriginAllowed = true
                        break
                    }
                }
            }
        } else {
            // origin is by default allowed if the allow list is null
            isOriginAllowed = true
        }
        
        if !isOriginAllowed {
          print("Bridge access attempt from an origin not allowed: \(message.frameInfo.securityOrigin)")
          return
        }
        
        if message.name == "callHandler" {
            guard let handlerName = body["handlerName"] as? String else {
                print("handlerName is null or undefined")
                return
            }
            
            let _windowId = body["_windowId"] as? Int64
            var webView = self
            if let wId = _windowId, let webViewTransport = plugin?.inAppWebViewManager?.windowWebViews[wId] {
                webView = webViewTransport.webView
            }
            var isInternalHandler = true
            switch (handlerName) {
                case "onPrintRequest":
                    let settings = PrintJobSettings()
                    settings.handledByClient = true
                    if let printJobId = webView.printCurrentPage(settings: settings) {
                        let callback = WebViewChannelDelegate.PrintRequestCallback()
                        callback.nonNullSuccess = { (handledByClient: Bool) in
                            return !handledByClient
                        }
                        callback.defaultBehaviour = { (handledByClient: Bool?) in
                            if let printJob = webView.plugin?.printJobManager?.jobs[printJobId] {
                                printJob.disposeNoDismiss()
                            }
                        }
                        callback.error = { [weak callback] (code: String, message: String?, details: Any?) in
                            print(code + ", " + (message ?? ""))
                            callback?.defaultBehaviour(nil)
                        }
                        webView.channelDelegate?.onPrintRequest(url: webView.url, printJobId: printJobId, callback: callback)
                    }
                    break
                case "onConsoleMessage":
                    if let args = body["args"] as? String, let data = args.data(using: .utf8) {
                        let jsonArgs = try? JSONSerialization.jsonObject(with: data, options: .mutableContainers) as? [[String: Any]]
                        if let jsonData = jsonArgs?.first {
                            var messageLevel = 1
                            switch (jsonData["level"] as? String) {
                            case "log":
                                messageLevel = 1
                                break
                            case "debug":
                                // on Android, console.debug is TIP
                                messageLevel = 0
                                break
                            case "error":
                                messageLevel = 3
                                break
                            case "info":
                                // on Android, console.info is LOG
                                messageLevel = 1
                                break
                            case "warn":
                                messageLevel = 2
                                break
                            default:
                                messageLevel = 1
                                break
                            }
                            let consoleMessage = jsonData["message"] as? String ?? ""
                            
                            webView.channelDelegate?.onConsoleMessage(message: consoleMessage, messageLevel: messageLevel)
                        }
                    }
                    break
                case "onFindResultReceived":
                    if let args = body["args"] as? String, let data = args.data(using: .utf8) {
                        let jsonArgs = try? JSONSerialization.jsonObject(with: data, options: .mutableContainers) as? [[String: Any]]
                        if let jsonData = jsonArgs?.first,
                           let findResult = jsonData["findResult"] as? [String: Any],
                           let activeMatchOrdinal = findResult["activeMatchOrdinal"] as? Int,
                           let numberOfMatches = findResult["numberOfMatches"] as? Int,
                           let isDoneCounting = findResult["isDoneCounting"] as? Bool {
                            webView.findInteractionController?.channelDelegate?.onFindResultReceived(activeMatchOrdinal: activeMatchOrdinal, numberOfMatches: numberOfMatches, isDoneCounting: isDoneCounting)
                            webView.channelDelegate?.onFindResultReceived(activeMatchOrdinal: activeMatchOrdinal, numberOfMatches: numberOfMatches, isDoneCounting: isDoneCounting)
                        }
                    }
                    break
                case "onCallAsyncJavaScriptResultBelowIOS14Received":
                    if let args = body["args"] as? String, let data = args.data(using: .utf8) {
                        let jsonArgs = try? JSONSerialization.jsonObject(with: data, options: .mutableContainers) as? [[String: Any]]
                        if let jsonData = jsonArgs?.first,
                           let resultUuid = jsonData["resultUuid"] as? String,
                           let result = webView.callAsyncJavaScriptBelowIOS14Results[resultUuid] {
                            result([
                                "value": jsonData["value"],
                                "error": jsonData["error"]
                            ])
                            webView.callAsyncJavaScriptBelowIOS14Results.removeValue(forKey: resultUuid)
                            webView.callAsyncJavaScriptBelowIOS14OperationIDs.removeValue(forKey: resultUuid).map { operationID in
                                webView.lifecycle.completeAsyncOperation(operationID)
                            }
                        }
                    }
                    break
                case "onWebMessagePortMessageReceived":
                    if let args = body["args"] as? String, let data = args.data(using: .utf8) {
                        let jsonArgs = try? JSONSerialization.jsonObject(with: data, options: .mutableContainers) as? [[String: Any]]
                        if let jsonData = jsonArgs?.first,
                           let webMessageChannelId = jsonData["webMessageChannelId"] as? String,
                           let index = jsonData["index"] as? Int64 {
                            var webMessage: WebMessage? = nil
                            if let webMessageMap = jsonData["message"] as? [String : Any?] {
                                webMessage = WebMessage.fromMap(map: webMessageMap)
                            }
                            
                            if let webMessageChannel = webView.webMessageChannels[webMessageChannelId] {
                                webMessageChannel.channelDelegate?.onMessage(index: index, message: webMessage)
                            }
                        }
                    }
                    break
                case "onWebMessageListenerPostMessageReceived":
                    if let args = body["args"] as? String, let data = args.data(using: .utf8) {
                        let jsonArgs = try? JSONSerialization.jsonObject(with: data, options: .mutableContainers) as? [[String: Any]]
                        if let jsonData = jsonArgs?.first, let jsObjectName = jsonData["jsObjectName"] as? String {
                            var webMessage: WebMessage? = nil
                            if let webMessageMap = jsonData["message"] as? [String : Any?] {
                                webMessage = WebMessage.fromMap(map: webMessageMap)
                            }
                            
                            if let webMessageListener = webView.webMessageListeners.first(where: ({($0.jsObjectName == jsObjectName)})) {
                                let isMainFrame = message.frameInfo.isMainFrame
                                
                                var scheme: String? = nil
                                var host: String? = nil
                                var port: Int? = nil
                                if #available(iOS 9.0, *) {
                                    let sourceOrigin = message.frameInfo.securityOrigin
                                    scheme = sourceOrigin.protocol
                                    host = sourceOrigin.host
                                    port = sourceOrigin.port
                                } else if let url = message.frameInfo.request.url {
                                    scheme = url.scheme
                                    host = url.host
                                    port = url.port
                                }
                                
                                if !webMessageListener.isOriginAllowed(scheme: scheme, host: host, port: port) {
                                    return
                                }
                                
                                var sourceOrigin: URL? = nil
                                if let scheme = scheme, !scheme.isEmpty, let host = host, !host.isEmpty {
                                    sourceOrigin = URL(string: "\(scheme)://\(host)\(port != nil && port != 0 ? ":" + String(port!) : "")")
                                }
                                webMessageListener.channelDelegate?.onPostMessage(message: webMessage, sourceOrigin: sourceOrigin, isMainFrame: isMainFrame)
                            }
                        }
                    }
                    break
                default:
                    isInternalHandler = false
                    break
            }
            
            let _callHandlerID = body["_callHandlerID"] as? Int64 ?? 0
            
            if isInternalHandler {
                evaluateJavaScript("""
if(window.\(JavaScriptBridgeJS.get_JAVASCRIPT_BRIDGE_NAME())[\(_callHandlerID)] != null) {
    window.\(JavaScriptBridgeJS.get_JAVASCRIPT_BRIDGE_NAME())[\(_callHandlerID)].resolve();
    delete window.\(JavaScriptBridgeJS.get_JAVASCRIPT_BRIDGE_NAME())[\(_callHandlerID)];
}
""", completionHandler: nil)
                return
            }
            
            let args = body["args"] as? String ?? ""
            
            let callback = WebViewChannelDelegate.CallJsHandlerCallback()
            callback.defaultBehaviour = { (response: Any?) in
                var json = "null"
                if let r = response as? String {
                    json = r
                }
                
                // The result is JSON text from Dart, possibly passed through
                // unchanged (JavaScriptHandlerJsonResult). Parse it from a string
                // literal so it never runs as code; invalid JSON rejects.
                webView.evaluateJavaScript("""
(function() {
    var handler = window.\(JavaScriptBridgeJS.get_JAVASCRIPT_BRIDGE_NAME())[\(_callHandlerID)];
    if (handler == null) { return; }
    delete window.\(JavaScriptBridgeJS.get_JAVASCRIPT_BRIDGE_NAME())[\(_callHandlerID)];
    var value;
    try { value = JSON.parse(\(Util.javaScriptStringLiteral(json))); }
    catch (e) { handler.reject(e); return; }
    handler.resolve(value);
})();
""", completionHandler: nil)
            }
            callback.error = { (code: String, message: String?, details: Any?) in
                let errorMessage = code + (message != nil ? ", " + (message ?? "") : "")
                print(errorMessage)
                
                webView.evaluateJavaScript("""
if(window.\(JavaScriptBridgeJS.get_JAVASCRIPT_BRIDGE_NAME())[\(_callHandlerID)] != null) {
    window.\(JavaScriptBridgeJS.get_JAVASCRIPT_BRIDGE_NAME())[\(_callHandlerID)].reject(new Error(\(Util.javaScriptStringLiteral(errorMessage))));
    delete window.\(JavaScriptBridgeJS.get_JAVASCRIPT_BRIDGE_NAME())[\(_callHandlerID)];
}
""", completionHandler: nil)
            }
            
            if let channelDelegate = webView.channelDelegate {
                let data = JavaScriptHandlerFunctionData(
                    args: args, isMainFrame: message.frameInfo.isMainFrame,
                    origin: sourceOrigin?.absoluteString ?? "",
                    requestUrl: requestUrl?.absoluteString ?? ""
                )
                channelDelegate.onCallJsHandler(handlerName: handlerName, data: data, callback: callback)
            }
        }
    }
    
    public func scrollTo(x: Int, y: Int, animated: Bool) {
        scrollView.setContentOffset(CGPoint(x: x, y: y), animated: animated)
    }
    
    public func scrollBy(x: Int, y: Int, animated: Bool) {
        let newX = CGFloat(x) + scrollView.contentOffset.x
        let newY = CGFloat(y) + scrollView.contentOffset.y
        scrollView.setContentOffset(CGPoint(x: newX, y: newY), animated: animated)
    }
    
    
    public func pauseTimers() {
        if !isPausedTimers {
            isPausedTimers = true
            let script = "alert();";
            self.evaluateJavaScript(script, completionHandler: nil)
        }
    }
    
    public func resumeTimers() {
        if isPausedTimers {
            if let completionHandler = isPausedTimersCompletionHandler {
                self.isPausedTimersCompletionHandler = nil
                completionHandler()
            }
            isPausedTimers = false
        }
    }
    
    public func printCurrentPage(settings: PrintJobSettings? = nil,
                                 completionHandler: UIPrintInteractionController.CompletionHandler? = nil) -> String? {
        var printJobId: String? = nil
        if let settings = settings, settings.handledByClient {
            printJobId = NSUUID().uuidString
        }
        
        let printController = UIPrintInteractionController.shared
        let printFormatter = self.viewPrintFormatter()
        if let settings = settings {
            if let margins = settings.margins {
                printFormatter.perPageContentInsets = margins
            }
            if let maximumContentHeight = settings.maximumContentHeight {
                printFormatter.maximumContentHeight = maximumContentHeight
            }
            if let maximumContentWidth = settings.maximumContentWidth {
                printFormatter.maximumContentWidth = maximumContentWidth
            }
        }
        printController.printFormatter = printFormatter
        
        printController.printInfo = UIPrintInfo(dictionary: nil)
        if let printInfo = printController.printInfo {
            printInfo.jobName = settings?.jobName ?? (title ?? url?.absoluteString ?? "") + " Document"
            if let settings = settings {
                if let orientationValue = settings.orientation,
                    let orientation = UIPrintInfo.Orientation.init(rawValue: orientationValue) {
                    printInfo.orientation = orientation
                }
                if let duplexModeValue = settings.duplexMode,
                    let duplexMode = UIPrintInfo.Duplex.init(rawValue: duplexModeValue) {
                    printInfo.duplex = duplexMode
                }
                if let outputTypeValue = settings.outputType,
                    let outputType = UIPrintInfo.OutputType.init(rawValue: outputTypeValue) {
                    printInfo.outputType = outputType
                }
            }
        }
        
        // initialize print renderer and set its formatter
        let printRenderer = CustomUIPrintPageRenderer(numberOfPage: settings?.numberOfPages,
                                                      forceRenderingQuality: settings?.forceRenderingQuality)
        printRenderer.addPrintFormatter(printFormatter, startingAtPageAt: 0)
        if let settings = settings {
            if let footerHeight = settings.footerHeight {
                printRenderer.footerHeight = footerHeight
            }
            if let headerHeight = settings.headerHeight {
                printRenderer.headerHeight = headerHeight
            }
        }
        printController.printPageRenderer = printRenderer
        
        if let settings = settings {
            printController.showsNumberOfCopies = settings.showsNumberOfCopies
            printController.showsPaperSelectionForLoadedPapers = settings.showsPaperSelectionForLoadedPapers
            if #available(iOS 15.0, *) {
                printController.showsPaperOrientation = settings.showsPaperOrientation
            }
        }
        
        let animated = settings?.animated ?? true
        if let id = printJobId, let plugin = plugin {
            let printJob = PrintJobController(plugin: plugin, id: id, job: printController, settings: settings)
            plugin.printJobManager?.jobs[id] = printJob
            printJob.present(animated: animated, completionHandler: completionHandler)
        } else {
            printController.present(animated: animated, completionHandler: completionHandler)
        }
        
        return printJobId
    }
    
    public func getContentHeight() -> Int64 {
        return Int64(scrollView.contentSize.height)
    }
    
    public func getContentWidth() -> Int64 {
        return Int64(scrollView.contentSize.width)
    }
    
    public func zoomBy(zoomFactor: Float, animated: Bool) {
        let currentZoomScale = scrollView.zoomScale
        scrollView.setZoomScale(currentZoomScale * CGFloat(zoomFactor), animated: animated)
    }
    
    public func getOriginalUrl() -> URL? {
        return currentOriginalUrl
    }
    
    public func getZoomScale() -> Float {
        return Float(scrollView.zoomScale)
    }
    
    public func getSelectedText(completionHandler: @escaping (Any?, Error?) -> Void) {
        if configuration.preferences.javaScriptEnabled {
            evaluateJavaScript(PluginScriptsUtil.GET_SELECTED_TEXT_JS_SOURCE, completionHandler: completionHandler)
        } else {
            completionHandler(nil, nil)
        }
    }
    
    public func getHitTestResult(completionHandler: @escaping (HitTestResult) -> Void) {
        if configuration.preferences.javaScriptEnabled, let lastTouchLocation = lastTouchPoint {
            self.evaluateJavaScript("window.\(JavaScriptBridgeJS.get_JAVASCRIPT_BRIDGE_NAME())._findElementsAtPoint(\(lastTouchLocation.x),\(lastTouchLocation.y))", completionHandler: {(value, error) in
                if error != nil {
                    print("getHitTestResult error: \(error?.localizedDescription ?? "")")
                    completionHandler(HitTestResult(type: .unknownType, extra: nil))
                } else if let value = value as? [String: Any?] {
                    let hitTestResult = HitTestResult.fromMap(map: value)!
                    completionHandler(hitTestResult)
                } else {
                    completionHandler(HitTestResult(type: .unknownType, extra: nil))
                }
            })
        } else {
            completionHandler(HitTestResult(type: .unknownType, extra: nil))
        }
    }
    
    public func requestFocusNodeHref(completionHandler: @escaping ([String: Any?]?, Error?) -> Void) {
        if configuration.preferences.javaScriptEnabled {
            // add some delay to make it sure _lastAnchorOrImageTouched is updated
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in
                guard let self = self, self.lifecycle.acceptsCallbacks else {
                    completionHandler(nil, nil)
                    return
                }
                self.evaluateJavaScript("window.\(JavaScriptBridgeJS.get_JAVASCRIPT_BRIDGE_NAME())._lastAnchorOrImageTouched", completionHandler: { [weak self] (value, error) in
                    guard let self = self, self.lifecycle.acceptsCallbacks else {
                        completionHandler(nil, nil)
                        return
                    }
                    let lastAnchorOrImageTouched = value as? [String: Any?]
                    completionHandler(lastAnchorOrImageTouched, error)
                })
            }
        } else {
            completionHandler(nil, nil)
        }
    }
    
    public func requestImageRef(completionHandler: @escaping ([String: Any?]?, Error?) -> Void) {
        if configuration.preferences.javaScriptEnabled {
            // add some delay to make it sure _lastImageTouched is updated
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in
                guard let self = self, self.lifecycle.acceptsCallbacks else {
                    completionHandler(nil, nil)
                    return
                }
                self.evaluateJavaScript("window.\(JavaScriptBridgeJS.get_JAVASCRIPT_BRIDGE_NAME())._lastImageTouched", completionHandler: { [weak self] (value, error) in
                    guard let self = self, self.lifecycle.acceptsCallbacks else {
                        completionHandler(nil, nil)
                        return
                    }
                    let lastImageTouched = value as? [String: Any?]
                    completionHandler(lastImageTouched, error)
                })
            }
        } else {
            completionHandler(nil, nil)
        }
    }
    
    public func clearFocus() -> Bool {
        return self.scrollView.subviews.first?.resignFirstResponder() ?? false
    }

    public func requestFocus() -> Bool {
        var stack: [UIView] = subviews
        while !stack.isEmpty {
            let view = stack.removeFirst()
            if view.canBecomeFirstResponder, view.becomeFirstResponder() {
                return true
            }
            stack.append(contentsOf: view.subviews)
        }
        return becomeFirstResponder()
    }
    
    public func getCertificate() -> SslCertificate? {
        guard let scheme = url?.scheme,
              scheme == "https",
              let host = url?.host,
              let sslCertificate = InAppWebView.sslCertificatesMap[host] else {
            return nil
        }
        return sslCertificate
    }
    
    public func isSecureContext(completionHandler: @escaping (_ isSecureContext: Bool) -> Void) {
        evaluateJavascript(source: "window.isSecureContext") { (isSecureContext) in
            if let isSecureContext = isSecureContext {
                completionHandler(isSecureContext as? Bool ?? false)
                return
            }
            completionHandler(false)
        }
    }
    
    public func canScrollVertically() -> Bool {
        return scrollView.contentSize.height > self.frame.height
    }
    
    public func canScrollHorizontally() -> Bool {
        return scrollView.contentSize.width > self.frame.width
    }
    
    public func enablePullToRefresh() {
        if let pullToRefreshControl = pullToRefreshControl {
            if #available(iOS 10.0, *) {
                scrollView.refreshControl = pullToRefreshControl
            } else {
                scrollView.addSubview(pullToRefreshControl)
            }
        }
    }
    
    public func disablePullToRefresh() {
        pullToRefreshControl?.removeFromSuperview()
        if #available(iOS 10.0, *) {
            scrollView.refreshControl = nil
        }
    }
    
    public func isPullToRefreshEnabled() -> Bool {
        if #available(iOS 10.0, *) {
            return scrollView.refreshControl != nil
        } else {
            return pullToRefreshControl?.superview != nil
        }
    }
    
    public func createWebMessageChannel(completionHandler: ((WebMessageChannel?) -> Void)? = nil) -> WebMessageChannel? {
        guard let plugin = plugin else {
            completionHandler?(nil)
            return nil
        }
        let id = NSUUID().uuidString
        let webMessageChannel = WebMessageChannel(plugin: plugin, id: id)
        webMessageChannel.initJsInstance(webView: self, completionHandler: completionHandler)
        webMessageChannels[id] = webMessageChannel
        
        return webMessageChannel
    }
    
    public func postWebMessage(message: WebMessage, targetOrigin: String, completionHandler: ((Any?) -> Void)? = nil) throws {
        var portsString = "null"
        if let ports = message.ports {
            var portArrayString: [String] = []
            for port in ports {
                if port.isStarted {
                    throw NSError(domain: "Port is already started", code: 0)
                }
                if port.isClosed || port.isTransferred {
                    throw NSError(domain: "Port is already closed or transferred", code: 0)
                }
                port.isTransferred = true
                portArrayString.append("\(WebMessageChannelJS.WEB_MESSAGE_CHANNELS_VARIABLE_NAME())['\(port.webMessageChannel!.id)'].\(port.name)")
            }
            portsString = "[" + portArrayString.joined(separator: ", ") + "]"
        }
        
        let url = URL(string: targetOrigin)?.absoluteString ?? "*"
        let source = """
        (function() {
            window.postMessage(\(message.jsData), '\(url)', \(portsString));
        })();
        """
        evaluateJavascript(source: source, completionHandler: completionHandler)
        message.dispose()
    }
    
    public func addWebMessageListener(webMessageListener: WebMessageListener) throws {
        if webMessageListeners.map({ ($0.jsObjectName) }).contains(webMessageListener.jsObjectName) {
            throw NSError(domain: "jsObjectName \(webMessageListener.jsObjectName) was already added.", code: 0)
        }
        try webMessageListener.assertOriginRulesValid()
        webMessageListener.initJsInstance(webView: self)
        webMessageListeners.append(webMessageListener)
    }
    
    public func disposeWebMessageChannels() {
        for webMessageChannel in webMessageChannels.values {
            webMessageChannel.dispose()
        }
        webMessageChannels.removeAll()
    }
    
    // https://stackoverflow.com/a/58001395/4637638
    public override var inputAccessoryView: UIView? {
        return settings?.disableInputAccessoryView ?? false ? nil : super.inputAccessoryView
    }

    private func reloadInputViewsForWebViewHierarchy() {
        super.reloadInputViews()

        func reloadInputViews(in view: UIView) {
            view.reloadInputViews()
            for subview in view.subviews {
                reloadInputViews(in: subview)
            }
        }

        for subview in subviews {
            reloadInputViews(in: subview)
        }
    }

    private var _inputMethodEnabled = true
    public override var inputView: UIView? {
        return _inputMethodEnabled ? super.inputView : UIView()
    }
    
    public func setInputMethodEnabled(enabled: Bool) {
        _inputMethodEnabled = enabled
        for subview in self.scrollView.subviews {
            subview.reloadInputViews()
        }
    }
    
    public func hideInputMethod() {
        endEditing(true)
    }
    
    @available(iOS 15.0, *)
    public func saveState() -> Data? {
        return interactionState is NSData || interactionState is Data ? interactionState as? Data : nil
    }
    
    @available(iOS 15.0, *)
    public func restoreState(state: Data) {
        interactionState = state
    }
    
    public func runWindowBeforeCreatedCallbacks() {
        let callbacks = windowBeforeCreatedCallbacks
        callbacks.forEach { (callback) in
            callback()
        }
        windowBeforeCreatedCallbacks.removeAll()
    }

    private func finishPendingAsyncJavaScriptCalls(error: String) {
        let pendingCallbacks = Array(
            Array(callAsyncJavaScriptBelowIOS14Results.values)
                + Array(pendingCallAsyncJavaScriptResults.values)
        )
        let pendingEvaluateCallbacks = Array(pendingEvaluateJavaScriptResults.values)
        let pendingOperationIDs = Array(callAsyncJavaScriptOperationIDs.values) +
            Array(callAsyncJavaScriptBelowIOS14OperationIDs.values) +
            Array(evaluateJavaScriptOperationIDs.values) +
            Array(nativeCallAsyncJavaScriptOperationIDs.values) +
            Array(pendingNativeLifecycleOperationIDs.values)
        let nativeCallbacks = Array(nativeCallAsyncJavaScriptResults.values)
        let nativeLifecycleCallbacks = Array(pendingNativeLifecycleCallbacks.values)
        callAsyncJavaScriptBelowIOS14Results.removeAll()
        pendingCallAsyncJavaScriptResults.removeAll()
        pendingEvaluateJavaScriptResults.removeAll()
        callAsyncJavaScriptOperationIDs.removeAll()
        callAsyncJavaScriptBelowIOS14OperationIDs.removeAll()
        evaluateJavaScriptOperationIDs.removeAll()
        nativeCallAsyncJavaScriptResults.removeAll()
        nativeCallAsyncJavaScriptOperationIDs.removeAll()
        pendingNativeLifecycleCallbacks.removeAll()
        pendingNativeLifecycleOperationIDs.removeAll()
        pendingOperationIDs.forEach { operationID in
            lifecycle.completeAsyncOperation(operationID)
        }
        pendingCallbacks.forEach { callback in
            callback([
                "value": NSNull(),
                "error": error
            ])
        }
        pendingEvaluateCallbacks.forEach { callback in
            callback(nil)
        }
        nativeCallbacks.forEach { callback in
            callback(.failure(webViewAsyncError(error)))
        }
        nativeLifecycleCallbacks.forEach { callback in
            callback(nil)
        }
    }

    private func finishPendingAsyncJavaScriptCallsOnDispose() {
        finishPendingAsyncJavaScriptCalls(error: "WebView disposed")
    }

    private func finishPendingAsyncJavaScriptCallsOnNavigation() {
        guard lifecycle.acceptsCallbacks else { return }
        finishPendingAsyncJavaScriptCalls(error: "WebView navigation started")
    }

    private func finishPendingNavigationActionDecisionsOnDispose() {
        let pendingHandlers = Array(pendingNavigationActionDecisionHandlers.values)
        pendingHandlers.forEach { handler in
            handler()
        }
        pendingNavigationActionDecisionHandlers.removeAll()
        pendingNavigationActionDecisionCount = 0
        pendingNavigationActionLoadRequests.removeAll()
        isLoadingPendingNavigationAction = false
    }

    private func consumeNativeCallAsyncJavaScriptResult(_ resultUuid: String, result: Result<Any, Error>) {
        guard let completionHandler = nativeCallAsyncJavaScriptResults.removeValue(forKey: resultUuid) else {
            return
        }
        nativeCallAsyncJavaScriptOperationIDs.removeValue(forKey: resultUuid).map { operationID in
            lifecycle.completeAsyncOperation(operationID)
        }
        completionHandler(result)
    }

    private func consumeEvaluateJavaScriptResult(_ resultUuid: String, value: Any?) {
        guard let completionHandler = pendingEvaluateJavaScriptResults.removeValue(forKey: resultUuid) else {
            return
        }
        evaluateJavaScriptOperationIDs.removeValue(forKey: resultUuid).map { operationID in
            lifecycle.completeAsyncOperation(operationID)
        }
        completionHandler(value)
    }

    @discardableResult
    private func registerNativeLifecycleCallback(_ callback: @escaping (Any?) -> Void) -> String? {
        guard lifecycle.acceptsCallbacks,
              let operationID = lifecycle.beginAsyncOperation() else {
            callback(nil)
            return nil
        }
        let resultUuid = UUID().uuidString
        pendingNativeLifecycleCallbacks[resultUuid] = callback
        pendingNativeLifecycleOperationIDs[resultUuid] = operationID
        return resultUuid
    }

    private func completeNativeLifecycleCallback(_ resultUuid: String, value: Any?) {
        guard let callback = pendingNativeLifecycleCallbacks.removeValue(forKey: resultUuid) else {
            return
        }
        pendingNativeLifecycleOperationIDs.removeValue(forKey: resultUuid).map { operationID in
            lifecycle.completeAsyncOperation(operationID)
        }
        callback(value)
    }

    public func dispose() {
        guard lifecycle.beginDisposal() else { return }
        defer { lifecycle.finishDisposal() }
        // A navigation waiting for content blockers must still get its one decision, and a
        // compile that finishes later must not enforce rules on a disposed WebView.
        requestedContentRuleListIdentifier = ""
        appliedContentRuleList = nil
        finishContentRuleListRequest(false)
        if let id = id,
           plugin?.inAppWebViewManager?.webViews[String(describing: id)] === self {
            plugin?.inAppWebViewManager?.webViews.removeValue(forKey: String(describing: id))
        }
        windowIdJSInitializationGeneration += 1
        windowIdJSInitializationScheduled = false
        windowIdJSInitializationInFlight = false
        windowIdJSInitializedForCurrentNavigation = false

        if nativeFullscreenVideoID != nil {
            exitNativeFullscreenVideo()
        }
        if let nativeFullscreenController = nativeFullscreenController {
            nativeFullscreenController.dismissWithoutCallback()
            self.nativeFullscreenController = nil
        }
        nativeFullscreenVideoID = nil
        nativeFullscreenFrameInfo = nil
        fullscreenPresentationState = .none
        inFullscreen = false
        clearConversationContextIfSupported()
        channelDelegate?.dispose()
        channelDelegate = nil
        finishPendingNavigationActionDecisionsOnDispose()
        runWindowBeforeCreatedCallbacks()
        removeKVOObserver(self, keyPath: #keyPath(WKWebView.estimatedProgress))
        removeKVOObserver(self, keyPath: #keyPath(WKWebView.url))
        removeKVOObserver(self, keyPath: #keyPath(WKWebView.title))
        if #available(iOS 15.0, *) {
            removeKVOObserver(self, keyPath: #keyPath(WKWebView.cameraCaptureState))
            removeKVOObserver(self, keyPath: #keyPath(WKWebView.microphoneCaptureState))
        }
        if #available(iOS 16.0, *) {
            removeKVOObserver(self, keyPath: #keyPath(WKWebView.fullscreenState))
        }
        removeKVOObserver(scrollView, keyPath: #keyPath(UIScrollView.contentOffset))
        removeKVOObserver(scrollView, keyPath: #keyPath(UIScrollView.zoomScale))
        removeKVOObserver(scrollView, keyPath: #keyPath(UIScrollView.contentSize))
        resumeTimers()
        stopLoading()
        disposeWebMessageChannels()
        for webMessageListener in webMessageListeners {
            webMessageListener.dispose()
        }
        webMessageListeners.removeAll()
        interceptOnlyAsyncAjaxRequestsPluginScript = nil
        if windowId == nil {
            configuration.userContentController.removeScriptMessageHandler(
                forName: CallAsyncJavaScriptBelowIOS14WrapperJS.RESULT_MESSAGE_HANDLER_NAME
            )
            configuration.userContentController.removeAllPluginScriptMessageHandlers()
            configuration.userContentController.removeAllUserScripts()
            if #available(iOS 11.0, *) {
                configuration.userContentController.removeAllContentRuleLists()
            }
        } else if let wId = windowId, plugin?.inAppWebViewManager?.windowWebViews[wId] != nil {
            plugin?.inAppWebViewManager?.windowWebViews.removeValue(forKey: wId)
        }
        configuration.userContentController.dispose(windowId: windowId)
        NotificationCenter.default.removeObserver(self)
        for imp in customIMPs {
            imp_removeBlock(imp)
        }
        longPressRecognizer.removeTarget(self, action: #selector(longPressGestureDetected))
        longPressRecognizer.delegate = nil
        scrollView.removeGestureRecognizer(longPressRecognizer)
        recognizerForDisablingContextMenuOnLinks.removeTarget(self, action: #selector(longPressGestureDetected))
        recognizerForDisablingContextMenuOnLinks.delegate = nil
        scrollView.removeGestureRecognizer(recognizerForDisablingContextMenuOnLinks)
        panGestureRecognizer.removeTarget(self, action: #selector(endDraggingDetected))
        panGestureRecognizer.delegate = nil
        scrollView.removeGestureRecognizer(panGestureRecognizer)
        disablePullToRefresh()
        pullToRefreshControl?.dispose()
        pullToRefreshControl = nil
        findInteractionController?.dispose()
        findInteractionController = nil
        uiDelegate = nil
        navigationDelegate = nil
        scrollView.delegate = nil
        let pausedTimersCompletionHandler = isPausedTimersCompletionHandler
        isPausedTimersCompletionHandler = nil
        pausedTimersCompletionHandler?()
        SharedLastTouchPointTimestamp.removeValue(forKey: self)
        finishPendingAsyncJavaScriptCallsOnDispose()
        _scrollChangedUpdatePending = false
        _pendingScrollStartedByUser = false
        _pendingOldContentOffset = nil
        _contentSizeChangedUpdatePending = false
        _pendingOldContentSize = nil
        _lastReportedProgress = nil
        plugin = nil
    }

    private func webViewDisposedError() -> NSError {
        webViewAsyncError("WebView disposed")
    }

    private func webViewAsyncError(_ message: String) -> NSError {
        NSError(
            domain: "flutter_inappwebview_forge",
            code: -1,
            userInfo: [NSLocalizedDescriptionKey: message]
        )
    }

    private func disposedJavaScriptResult() -> [String: Any?] {
        ["value": NSNull(), "error": "WebView disposed"]
    }

    /// Applies Smart Reply conversation context via soft-linked UIKit types.
    /// No-op on Mac Catalyst, older OS versions, or when classes are unavailable.
    private func applyConversationContext(_ payload: [String: Any]?) {
        #if targetEnvironment(macCatalyst)
        return
        #else
        guard #available(iOS 26.0, *) else { return }
        guard responds(to: NSSelectorFromString("setConversationContext:")) else { return }
        if let payload = payload,
           let context = InAppWebViewSettings.makeConversationContext(from: payload) {
            setValue(context, forKey: "conversationContext")
        } else {
            setValue(nil, forKey: "conversationContext")
        }
        #endif
    }

    private func clearConversationContextIfSupported() {
        #if targetEnvironment(macCatalyst)
        return
        #else
        guard #available(iOS 26.0, *) else { return }
        guard responds(to: NSSelectorFromString("setConversationContext:")) else { return }
        setValue(nil, forKey: "conversationContext")
        #endif
    }
    
    deinit {
        debugPrint("InAppWebView - dealloc")
    }
}

import AVFoundation
import MediaPlayer
import os
import SwiftUI
import WebKit

enum MobileSafariUserAgent {
    /// Current mobile Safari token for the OS that is actually running.
    static var current: String {
        let version = ProcessInfo.processInfo.operatingSystemVersion
        let safari = "\(version.majorVersion).\(version.minorVersion)"
        let os = "\(version.majorVersion)_\(version.minorVersion)"
        return "Mozilla/5.0 (iPhone; CPU iPhone OS \(os) like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/\(safari) Mobile/15E148 Safari/604.1"
    }
}

struct YouTubeWebView: UIViewRepresentable {
    let webView: WKWebView
    let colorScheme: ColorScheme

    func makeUIView(context: Context) -> WKWebView {
        applyAppearance(to: webView)
        return webView
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {
        applyAppearance(to: uiView)
    }

    private func applyAppearance(to webView: WKWebView) {
        let color = AppAppearance.uiColor(colorScheme)
        webView.backgroundColor = color
        webView.scrollView.backgroundColor = color
        webView.underPageBackgroundColor = color
        webView.overrideUserInterfaceStyle = colorScheme == .dark ? .dark : .light
    }
}

nonisolated enum PageGestures {
    static let pullStartMaxY: CGFloat = 140
    static let pullDistance: CGFloat = 90
    static let edgeDistance: CGFloat = 48
    static let refreshMessage = "ynoadsRefresh"

    static func shouldGoBack(fromLeftEdge: Bool, translationX: CGFloat, canGoBack: Bool) -> Bool {
        guard canGoBack else {
            return false
        }
        if fromLeftEdge {
            return translationX > edgeDistance
        }
        return translationX < -edgeDistance
    }

    static var pullSource: String {
        """
        (function(){
        var host = String(location.hostname || "").toLowerCase();
        var youtube = host === "youtube.com" || host.endsWith(".youtube.com");
        var embedded = host === "youtube-nocookie.com" || host.endsWith(".youtube-nocookie.com");
        if (!youtube && !embedded) return;
        var startY = 0;
        var startX = 0;
        document.addEventListener("touchstart", function(event) {
          if (!event.touches.length) return;
          startY = event.touches[0].clientY;
          startX = event.touches[0].clientX;
        }, { passive: true });
        document.addEventListener("touchend", function(event) {
          if (!event.changedTouches.length || startY > \(Int(pullStartMaxY))) return;
          var touch = event.changedTouches[0];
          var dx = Math.abs(touch.clientX - startX);
          var dy = touch.clientY - startY;
          if (dy < \(Int(pullDistance)) || dx > dy) return;
          window.webkit.messageHandlers.\(refreshMessage).postMessage("refresh");
        }, { passive: true });
        })();
        """
    }
}

final class YouTubeWebCoordinator: NSObject, WKNavigationDelegate, WKScriptMessageHandler {
    var onPageFinished: (@MainActor (WKWebView) -> Void)?
    let passwordBridge = PasswordAutofillBridge()
    let refreshControl = UIRefreshControl()
    private weak var page: WKWebView?

    func webView(
        _ webView: WKWebView,
        decidePolicyFor navigationAction: WKNavigationAction,
        decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
    ) {
        let isMainFrame = navigationAction.targetFrame?.isMainFrame ?? true
        switch NavigationPolicy.decide(url: navigationAction.request.url, isMainFrame: isMainFrame) {
        case .allow:
            decisionHandler(.allow)
        case .openInSafari(let url):
            decisionHandler(.cancel)
            Task { @MainActor in
                await UIApplication.shared.open(url)
            }
        }
    }

    func webView(
        _ webView: WKWebView,
        createWebViewWith configuration: WKWebViewConfiguration,
        for navigationAction: WKNavigationAction,
        windowFeatures: WKWindowFeatures
    ) -> WKWebView? {
        let isMainFrame = navigationAction.targetFrame?.isMainFrame ?? true
        switch NavigationPolicy.decide(url: navigationAction.request.url, isMainFrame: isMainFrame) {
        case .allow:
            webView.load(navigationAction.request)
        case .openInSafari(let url):
            Task { @MainActor in
                await UIApplication.shared.open(url)
            }
        }
        return nil
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        endRefresh()
        let finished = webView
        Task { @MainActor in
            onPageFinished?(finished)
        }
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        endRefresh()
    }

    func webView(
        _ webView: WKWebView,
        didFailProvisionalNavigation navigation: WKNavigation!,
        withError error: Error
    ) {
        endRefresh()
    }

    func userContentController(
        _ userContentController: WKUserContentController,
        didReceive message: WKScriptMessage
    ) {
        Task { @MainActor in
            if message.name == PageGestures.refreshMessage {
                reloadFromPull()
            }
            if message.name == PlaybackKeepAlive.logMessage, let text = message.body as? String {
                PlaybackLog.line(text)
                if text.hasPrefix("begin-fs") {
                    page?.configuration.allowsPictureInPictureMediaPlayback = false
                    PlaybackLog.line("pip-capability off")
                }
            }
        }
    }

    @MainActor
    func attachGestures(to webView: WKWebView) {
        page = webView
        refreshControl.addTarget(self, action: #selector(pulledToRefresh), for: .valueChanged)
        webView.scrollView.alwaysBounceVertical = true
        webView.scrollView.bounces = true
        webView.scrollView.refreshControl = refreshControl

        let left = UIScreenEdgePanGestureRecognizer(target: self, action: #selector(swipedFromEdge(_:)))
        left.edges = .left
        let right = UIScreenEdgePanGestureRecognizer(target: self, action: #selector(swipedFromEdge(_:)))
        right.edges = .right
        webView.addGestureRecognizer(left)
        webView.addGestureRecognizer(right)
    }

    @MainActor
    func reloadFromPull() {
        guard let page else {
            return
        }
        if !refreshControl.isRefreshing {
            refreshControl.beginRefreshing()
        }
        page.reload()
    }

    @MainActor
    private func endRefresh() {
        refreshControl.endRefreshing()
    }

    @objc private func pulledToRefresh() {
        Task { @MainActor in
            reloadFromPull()
        }
    }

    @objc private func swipedFromEdge(_ gesture: UIScreenEdgePanGestureRecognizer) {
        guard gesture.state == .ended, let page else {
            return
        }
        let translation = gesture.translation(in: page).x
        let fromLeft = gesture.edges.contains(.left)
        guard PageGestures.shouldGoBack(
            fromLeftEdge: fromLeft,
            translationX: translation,
            canGoBack: page.canGoBack
        ) else {
            return
        }
        page.goBack()
    }
}

enum PlaybackLog {
    private static let log = Logger(subsystem: "dev.ynoads.app", category: "playback")

    static func line(_ text: String) {
        print("ynoads: \(text)")
        log.log("\(text, privacy: .public)")
    }
}

enum YouTubeWebFactory {
    @MainActor
    static func make(
        ruleList: WKContentRuleList?,
        userScriptSource: String,
        coordinator: YouTubeWebCoordinator
    ) -> WKWebView {
        let contentController = WKUserContentController()
        if let ruleList {
            contentController.add(ruleList)
        }
        contentController.addUserScript(
            WKUserScript(
                source: PlaybackKeepAlive.source,
                injectionTime: .atDocumentStart,
                forMainFrameOnly: false
            )
        )
        if PlaybackExercise.watchURL != nil {
            contentController.addUserScript(
                WKUserScript(
                    source: PlaybackKeepAlive.nudge,
                    injectionTime: .atDocumentEnd,
                    forMainFrameOnly: false
                )
            )
        }
        let userScript = WKUserScript(
            source: userScriptSource,
            injectionTime: .atDocumentStart,
            forMainFrameOnly: false
        )
        contentController.addUserScript(userScript)
        contentController.addUserScript(
            WKUserScript(
                source: PasswordAutofill.focusSource,
                injectionTime: .atDocumentStart,
                forMainFrameOnly: false
            )
        )
        contentController.add(coordinator.passwordBridge, name: PasswordAutofill.messageName)
        contentController.add(coordinator, name: PageGestures.refreshMessage)
        contentController.add(coordinator, name: PlaybackKeepAlive.logMessage)
        contentController.addUserScript(
            WKUserScript(
                source: PageGestures.pullSource,
                injectionTime: .atDocumentStart,
                forMainFrameOnly: false
            )
        )

        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .default()
        configuration.allowsInlineMediaPlayback = true
        configuration.mediaTypesRequiringUserActionForPlayback = []
        configuration.allowsPictureInPictureMediaPlayback = true
        configuration.userContentController = contentController

        let webView = WKWebView(frame: .zero, configuration: configuration)
        coordinator.passwordBridge.webView = webView
        webView.customUserAgent = MobileSafariUserAgent.current
        webView.isInspectable = true
        webView.navigationDelegate = coordinator
        webView.allowsBackForwardNavigationGestures = false
        coordinator.attachGestures(to: webView)
        webView.scrollView.contentInsetAdjustmentBehavior = .never
        webView.backgroundColor = .systemBackground
        webView.scrollView.backgroundColor = .systemBackground
        webView.underPageBackgroundColor = .systemBackground
        PlaybackRemote.start(on: webView)
        if PlaybackProbe.isEnabled, let page = PlaybackProbe.pageURL {
            attachStatus(to: webView)
            webView.loadFileURL(page, allowingReadAccessTo: page.deletingLastPathComponent())
        } else if let watch = PlaybackExercise.watchURL {
            attachStatus(to: webView)
            webView.load(URLRequest(url: watch))
        } else {
            webView.load(URLRequest(url: NavigationPolicy.startURL))
        }
        return webView
    }

    @MainActor
    private static func attachStatus(to webView: WKWebView) {
        let label = UILabel(frame: CGRect(x: 8, y: 80, width: 360, height: 44))
        label.accessibilityIdentifier = "ynoads-probe-status"
        label.isUserInteractionEnabled = false
        label.textColor = .white
        label.backgroundColor = UIColor.black.withAlphaComponent(0.65)
        label.font = .systemFont(ofSize: 13)
        label.numberOfLines = 2
        label.text = "starting"
        webView.addSubview(label)
        let log = Logger(subsystem: "dev.ynoads.app", category: "playback")
        Task { @MainActor in
            for _ in 0..<90 {
                try? await Task.sleep(for: .seconds(1))
                let title = webView.title ?? ""
                if title.isEmpty {
                    continue
                }
                label.text = title
                print("ynoads-playback \(title)")
                log.log("\(title, privacy: .public)")
            }
        }
    }
}

enum PlaybackProbe {
    static var nativeFullscreen: Bool {
        ProcessInfo.processInfo.arguments.contains("-NativeFullscreen")
    }

    static var isEnabled: Bool {
        nativeFullscreen || ProcessInfo.processInfo.arguments.contains("-PlaybackProbe")
    }

    static var pageURL: URL? {
        Bundle.main.url(forResource: "probe", withExtension: "html")
    }
}

enum PlaybackExercise {
    static var watchURL: URL? {
        let arguments = ProcessInfo.processInfo.arguments
        guard let flag = arguments.firstIndex(of: "-WatchURL"), flag + 1 < arguments.count else {
            return nil
        }
        return URL(string: arguments[flag + 1])
    }
}

enum PlaybackRemote {
    @MainActor
    static func start(on webView: WKWebView) {
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .moviePlayback)
        if #available(iOS 27.0, *) {
            session.activate(options: []) { _, _ in }
        } else {
            try? session.setActive(true)
        }
        UIApplication.shared.beginReceivingRemoteControlEvents()

        let center = MPRemoteCommandCenter.shared()
        center.playCommand.isEnabled = true
        center.pauseCommand.isEnabled = true
        center.playCommand.addTarget { _ in
            run(PlaybackKeepAlive.play, in: webView)
            return .success
        }
        center.pauseCommand.addTarget { _ in
            run(PlaybackKeepAlive.pause, in: webView)
            return .success
        }
    }

    @MainActor
    private static func run(_ script: String, in webView: WKWebView) {
        Task { @MainActor in
            do {
                try await webView.evaluateJavaScript(script)
            } catch {
                return
            }
        }
    }
}

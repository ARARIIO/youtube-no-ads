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

    func makeUIView(context: Context) -> WKWebView {
        webView
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {}
}

final class YouTubeWebCoordinator: NSObject, WKNavigationDelegate {
    var onCanGoBack: (@MainActor (Bool) -> Void)?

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

    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
        publish(webView.canGoBack)
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        publish(webView.canGoBack)
    }

    private func publish(_ canGoBack: Bool) {
        Task { @MainActor in
            onCanGoBack?(canGoBack)
        }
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
        let userScript = WKUserScript(
            source: userScriptSource,
            injectionTime: .atDocumentStart,
            forMainFrameOnly: false
        )
        contentController.addUserScript(userScript)

        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .default()
        configuration.allowsInlineMediaPlayback = true
        configuration.mediaTypesRequiringUserActionForPlayback = []
        configuration.allowsPictureInPictureMediaPlayback = false
        configuration.userContentController = contentController

        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.customUserAgent = MobileSafariUserAgent.current
        webView.isInspectable = true
        webView.navigationDelegate = coordinator
        webView.allowsBackForwardNavigationGestures = true
        webView.scrollView.contentInsetAdjustmentBehavior = .never
        webView.backgroundColor = .black
        webView.load(URLRequest(url: NavigationPolicy.startURL))
        return webView
    }
}

import SwiftData
import SwiftUI
import UIKit
import WebKit

@MainActor
@Observable
final class PlayerModel {
    var webView: WKWebView?
    private var didStart = false
    private let coordinator = YouTubeWebCoordinator()

    func start(context: ModelContext) async {
        guard !didStart else {
            return
        }
        didStart = true
        coordinator.onPageFinished = { webView in
            AccountMemory.capture(from: webView, into: context)
        }
        let page = await FilterPipeline.prepare()
        webView = YouTubeWebFactory.make(
            ruleList: page.ruleList,
            userScriptSource: page.userScript,
            coordinator: coordinator
        )
    }
}

enum AppAppearance {
    static func background(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(uiColor: darkBackground) : Color(uiColor: lightBackground)
    }

    static func uiColor(_ scheme: ColorScheme) -> UIColor {
        scheme == .dark ? darkBackground : lightBackground
    }

    private static let lightBackground = UIColor.white
    private static let darkBackground = UIColor(red: 0.059, green: 0.059, blue: 0.059, alpha: 1)
}

struct PlayerScreen: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.scenePhase) private var scenePhase
    @State private var model = PlayerModel()

    var body: some View {
        ZStack {
            AppAppearance.background(colorScheme)
            if let webView = model.webView {
                YouTubeWebView(webView: webView, colorScheme: colorScheme)
                    .ignoresSafeArea(edges: .bottom)
            }
        }
        .background(AppAppearance.background(colorScheme).ignoresSafeArea())
        .task {
            await model.start(context: modelContext)
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.willResignActiveNotification)) { _ in
            PlaybackLog.line("resign-active")
        }
        .onChange(of: scenePhase) { _, phase in
            let fullscreen = model.webView.map { String(describing: $0.fullscreenState) } ?? "none"
            PlaybackLog.line("scene \(phase) webview=\(fullscreen)")
            guard let webView = model.webView else {
                return
            }
            if phase == .inactive {
                Task { @MainActor in
                    try? await webView.evaluateJavaScript("window.__ynoadsReport && window.__ynoadsReport()")
                }
            }
            if phase == .background {
                webView.configuration.allowsPictureInPictureMediaPlayback = true
                PlaybackLog.line("pip-capability on")
                Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(800))
                    try? await webView.evaluateJavaScript("window.__ynoadsOpenPip && window.__ynoadsOpenPip()")
                }
            }
        }
    }
}

enum AccountMemory {
    @MainActor
    static func capture(from webView: WKWebView, into context: ModelContext) {
        guard AccountIdentity.shouldRead(url: webView.url) else {
            return
        }
        webView.evaluateJavaScript(AccountIdentity.script) { result, _ in
            let label = result as? String ?? ""
            let name = AccountIdentity.displayName(from: label)
            Task { @MainActor in
                try? AccountStore.remember(name: name, in: context)
            }
        }
    }
}

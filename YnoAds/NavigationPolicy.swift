import Foundation

nonisolated enum NavigationDecision: Equatable {
    case allow
    case openInSafari(URL)
}

/// Main-frame navigations stay inside the app only for the agreed hosts.
/// Subframes are left to the content rules.
nonisolated enum NavigationPolicy {
    static let startURL = URL(string: "https://www.youtube.com/")!

    static func decide(url: URL?, isMainFrame: Bool) -> NavigationDecision {
        guard isMainFrame, let url else {
            return .allow
        }
        guard let host = url.host?.lowercased() else {
            return .allow
        }
        if isAllowed(host) {
            return .allow
        }
        return .openInSafari(url)
    }

    static func isAllowed(_ host: String) -> Bool {
        let host = host.lowercased()
        if host == "accounts.google.com" || host.hasSuffix(".accounts.google.com") {
            return true
        }
        if host == "youtube.com" || host.hasSuffix(".youtube.com") {
            return true
        }
        if host == "youtube-nocookie.com" || host.hasSuffix(".youtube-nocookie.com") {
            return true
        }
        if host == "googlevideo.com" || host.hasSuffix(".googlevideo.com") {
            return true
        }
        return false
    }
}

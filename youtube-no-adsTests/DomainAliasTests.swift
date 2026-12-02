import Foundation
import Testing
@testable import YnoAds

struct DomainAliasTests {
    @Test func aliasesWwwScriptletWithoutTouchingArguments() {
        let line = #"www.youtube.com##+js(trusted-rpfr, '"adPlacements"', 'www.youtube.com')"#
        let result = DomainAlias.alias(line)
        #expect(result.hasPrefix("m.youtube.com,www.youtube.com##+js"))
        #expect(result.contains("'www.youtube.com'"))
    }

    @Test func leavesMobileHostInPlace() {
        let line = "m.youtube.com,www.youtube.com##+js(rmnt, script)"
        #expect(DomainAlias.alias(line) == line)
    }

    @Test func leavesNetworkRulesAlone() {
        let line = "||www.youtube.com/api/stats^$domain=youtube.com"
        #expect(DomainAlias.alias(line) == line)
    }

    @Test func leavesCommentsAlone() {
        let line = "! www.youtube.com##+js(rmnt, script)"
        #expect(DomainAlias.alias(line) == line)
    }

    @Test func prepareAppendsVideoException() {
        let prepared = FilterText.prepare("www.youtube.com##.ad\n")
        #expect(prepared.contains("m.youtube.com,www.youtube.com##.ad"))
        #expect(prepared.contains(FilterText.videoException))
    }

    @Test func scriptGuardRejectsGoogleSignInHost() {
        #expect(YouTubeHost.allowsScript("accounts.google.com") == false)
        #expect(YouTubeHost.allowsScript("m.youtube.com"))
        #expect(YouTubeHost.allowsScript("www.youtube-nocookie.com"))
    }

    @Test @MainActor func buildsScriptletForMobileAlias() {
        let raw = #"www.youtube.com##+js(trusted-rpfr, '"adPlacements"', '"no_ads"', player?)"#
        let script = FilterPipeline.blockingScript(for: raw)
        #expect(script?.contains("if (!youtube && !embedded) return;") == true)
        #expect(script?.contains("adPlacements") == true)
        #expect(script?.contains("accounts.google.com") == false)
    }

    @Test func edgeSwipeGoesBackFromEitherSide() {
        #expect(PageGestures.shouldGoBack(fromLeftEdge: true, translationX: 80, canGoBack: true))
        #expect(PageGestures.shouldGoBack(fromLeftEdge: false, translationX: -80, canGoBack: true))
        #expect(PageGestures.shouldGoBack(fromLeftEdge: true, translationX: 10, canGoBack: true) == false)
        #expect(PageGestures.shouldGoBack(fromLeftEdge: false, translationX: -80, canGoBack: false) == false)
        #expect(PageGestures.pullSource.contains(PageGestures.refreshMessage))
    }

    @Test func externalLinksLeaveTheApp() {
        let youtube = URL(string: "https://m.youtube.com/watch?v=abc")!
        let external = URL(string: "https://example.com/path")!
        #expect(NavigationPolicy.decide(url: youtube, isMainFrame: true) == .allow)
        #expect(NavigationPolicy.decide(url: external, isMainFrame: true) == .openInSafari(external))
        #expect(NavigationPolicy.decide(url: external, isMainFrame: false) == .allow)
        #expect(NavigationPolicy.isAllowed("accounts.google.com"))
    }
}

import Foundation
import SwiftUI
import Testing
import UIKit
@testable import YnoAds

struct AppCoverageTests {
    @Test func pageScriptLeavesPictureInPictureToTheSystem() {
        let source = PlaybackKeepAlive.source
        #expect(source.contains("if (!youtube && !embedded) return;"))
        #expect(source.contains("ynoadsLog"))
        #expect(source.contains("window.__ynoadsReport"))
        #expect(source.contains("webkitEnterFullscreen") == false)
        #expect(source.contains("webkitExitFullscreen") == false)
        #expect(source.contains("webkitSetPresentationMode") == false)
        #expect(source.contains(".play()") == false)
        #expect(PlaybackKeepAlive.nudge.contains("webkitExitFullscreen") == false)
        #expect(PlaybackKeepAlive.nudge.contains("playsinline") == false)
    }

    @Test func scriptsStayOnTheirOwnHosts() {
        #expect(PlaybackKeepAlive.source.contains("accounts.google.com") == false)
        #expect(PasswordAutofill.focusSource.contains("accounts.google.com"))
        #expect(PageGestures.pullSource.contains("if (!youtube && !embedded) return;"))
        #expect(YouTubeHost.allowsScript("accounts.google.com") == false)
        #expect(GoogleSignInHost.matches("accounts.google.com"))
        #expect(GoogleSignInHost.matches("www.youtube.com") == false)
    }

    @Test func navigationKeepsYouTubeAndSendsOtherSitesOut() {
        let watch = URL(string: "https://www.youtube.com/watch?v=abc")!
        let mobile = URL(string: "https://m.youtube.com/")!
        let video = URL(string: "https://rr3---sn.googlevideo.com/videoplayback")!
        let signIn = URL(string: "https://accounts.google.com/v3/signin")!
        let other = URL(string: "https://example.com/out")!
        #expect(NavigationPolicy.decide(url: watch, isMainFrame: true) == .allow)
        #expect(NavigationPolicy.decide(url: mobile, isMainFrame: true) == .allow)
        #expect(NavigationPolicy.decide(url: video, isMainFrame: true) == .allow)
        #expect(NavigationPolicy.decide(url: signIn, isMainFrame: true) == .allow)
        #expect(NavigationPolicy.decide(url: other, isMainFrame: true) == .openInSafari(other))
        #expect(NavigationPolicy.decide(url: other, isMainFrame: false) == .allow)
    }

    @Test func filtersAliasMobileHostAndKeepTheVideoStream() {
        let prepared = FilterText.prepare("www.youtube.com##+js(trusted-rpfr, 'x')\n||www.youtube.com/videoplayback^\n")
        #expect(prepared.contains("m.youtube.com,www.youtube.com##+js"))
        #expect(prepared.contains("||www.youtube.com/videoplayback^"))
        #expect(prepared.contains(FilterText.videoException))
        let dropped = FilterText.prepare("||www.youtube.com/watch?$xhr,1p,replace=/\"adPlacements\"/\"no_ads\"/\n||imasdk.googleapis.com/js/sdkloader/ima3.js$script,3p,redirect=google-ima.js\nwww.youtube.com##+js(rmnt, script)\n")
        #expect(dropped.contains("replace=") == false)
        #expect(dropped.contains("redirect=") == false)
        #expect(dropped.contains("##+js(rmnt, script)"))
        let noise = FilterText.prepare("~bing.com,*##iframe[id]\n/\\.googlevideo\\.com\\/videoplayback\\?expire=(?:[0-9])&/$xhr\nwww.youtube.com##+js(rmnt, script)\n")
        #expect(noise.contains("*##iframe") == false)
        #expect(noise.contains("(?:") == false)
        #expect(noise.contains("##+js(rmnt, script)"))
    }

    @Test func themeColorsAreNotPureBlack() {
        #expect(AppAppearance.uiColor(.light) == .white)
        #expect(AppAppearance.uiColor(.dark) != .black)
        #expect(AppAppearance.uiColor(.dark) != .white)
    }

    @Test func passwordLiteralCannotBreakOutOfThePage() {
        let filled = PasswordAutofill.fillSource(user: "a\"b</script>", password: "line\n")
        #expect(filled.contains(#""a\"b<\/script>""#))
        #expect(filled.contains(#""line\n""#))
        #expect(PasswordAutofill.focusSource.contains(".value") == false)
    }
}

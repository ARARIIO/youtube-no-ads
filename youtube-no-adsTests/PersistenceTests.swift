import Foundation
import SwiftData
import SwiftUI
import Testing
import UIKit
@testable import YnoAds

@MainActor
struct PersistenceTests {
    @MainActor
    private final class Database {
        let container: ModelContainer
        var context: ModelContext { container.mainContext }

        init() throws {
            container = try AppDatabase.container(inMemory: true)
        }
    }

    private func database() throws -> Database {
        try Database()
    }

    @Test func readsAccountLabelWithoutThePrefix() {
        #expect(AccountIdentity.displayName(from: "Аккаунт: Артур") == "Артур")
        #expect(AccountIdentity.displayName(from: "Account: Artur") == "Artur")
        #expect(AccountIdentity.displayName(from: "   ") == "")
    }

    @Test func doesNotReadTheGoogleSignInPage() {
        let signIn = URL(string: "https://accounts.google.com/signin")!
        let watch = URL(string: "https://m.youtube.com/watch?v=abc")!
        #expect(AccountIdentity.shouldRead(url: signIn) == false)
        #expect(AccountIdentity.shouldRead(url: watch))
        #expect(AccountIdentity.script.contains("accounts.google.com") == false)
    }

    @Test func remembersASingleAccountAndUpdatesTheName() throws {
        let database = try database()
        let context = database.context
        try AccountStore.remember(name: "Артур", in: context)
        try AccountStore.remember(name: "  ", in: context)
        try AccountStore.remember(name: "Артур К.", in: context)
        let account = try AccountStore.current(in: context)
        #expect(account?.displayName == "Артур К.")
        let rows = try context.fetch(FetchDescriptor<ViewerAccount>())
        #expect(rows.count == 1)
    }

    @Test func listsDownloadsNewestFirstAndDeletesThem() throws {
        let database = try database()
        let context = database.context
        let older = try DownloadCatalog.add(
            videoID: "old",
            title: "Старый",
            resolution: "360p",
            byteCount: 1_000,
            relativePath: "old.mp4",
            in: context
        )
        older.createdAt = Date(timeIntervalSince1970: 10)
        let newer = try DownloadCatalog.add(
            videoID: "new",
            title: "Новый",
            resolution: "720p",
            byteCount: 5_000,
            relativePath: "new.mp4",
            in: context
        )
        newer.createdAt = Date(timeIntervalSince1970: 20)
        try context.save()

        let listed = try DownloadCatalog.all(in: context)
        #expect(listed.map(\.videoID) == ["new", "old"])
        #expect(listed.first?.resolution == "720p")
        #expect(listed.first?.byteCount == 5_000)

        try DownloadCatalog.delete(newer, in: context)
        let remaining = try DownloadCatalog.all(in: context)
        #expect(remaining.map(\.videoID) == ["old"])
    }

    @Test func passwordSuggestionStaysOnTheGoogleSignInHost() {
        let signIn = "accounts.google.com"
        #expect(GoogleSignInHost.matches(signIn))
        #expect(GoogleSignInHost.matches("m.youtube.com") == false)
        #expect(PasswordAutofill.focusSource.contains("accounts.google.com"))
        #expect(PasswordAutofill.focusSource.contains(PasswordAutofill.messageName))
        #expect(PasswordAutofill.focusSource.contains(".value") == false)
        let filled = PasswordAutofill.fillSource(user: "a\"b</script>", password: "p\\ass")
        #expect(filled.contains(#""a\"b<\/script>""#))
        #expect(filled.contains(#""p\\ass""#))
    }

    @Test func appearanceMatchesTheActiveScheme() {
        #expect(AppAppearance.uiColor(.light) == UIColor.white)
        #expect(AppAppearance.uiColor(.dark) != UIColor.white)
        #expect(AppAppearance.uiColor(.dark) != UIColor.black)
    }

    @Test func playbackScriptDoesNotDrivePictureInPicture() {
        #expect(PlaybackKeepAlive.source.contains("if (!youtube && !embedded) return;"))
        #expect(PlaybackKeepAlive.source.contains("webkitEnterFullscreen") == false)
        #expect(PlaybackKeepAlive.source.contains("webkitSetPresentationMode") == false)
        #expect(PlaybackKeepAlive.source.contains(".play()") == false)
        #expect(PlaybackKeepAlive.play.contains("querySelector(\"video\")"))
        #expect(PlaybackKeepAlive.pause.contains("video.pause()"))
    }
}

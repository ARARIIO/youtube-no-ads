import Foundation
import SwiftData

@Model
final class ViewerAccount {
    var displayName: String
    var updatedAt: Date

    init(displayName: String, updatedAt: Date = .now) {
        self.displayName = displayName
        self.updatedAt = updatedAt
    }
}

@Model
final class DownloadedVideo {
    var videoID: String
    var title: String
    var resolution: String
    var byteCount: Int64
    var relativePath: String
    var createdAt: Date

    init(
        videoID: String,
        title: String,
        resolution: String,
        byteCount: Int64,
        relativePath: String,
        createdAt: Date = .now
    ) {
        self.videoID = videoID
        self.title = title
        self.resolution = resolution
        self.byteCount = byteCount
        self.relativePath = relativePath
        self.createdAt = createdAt
    }
}

enum AppDatabase {
    static func container(inMemory: Bool = false) throws -> ModelContainer {
        let configuration = ModelConfiguration(isStoredInMemoryOnly: inMemory)
        return try ModelContainer(
            for: ViewerAccount.self,
            DownloadedVideo.self,
            configurations: configuration
        )
    }
}

enum AccountIdentity {
    static let script = """
    (function(){
    var host = String(location.hostname || "").toLowerCase();
    var youtube = host === "youtube.com" || host.endsWith(".youtube.com");
    var embedded = host === "youtube-nocookie.com" || host.endsWith(".youtube-nocookie.com");
    if (!youtube && !embedded) return "";
    var node = document.querySelector("button#avatar-btn, a#avatar-btn");
    if (!node) return "";
    return node.getAttribute("aria-label") || "";
    })();
    """

    static func displayName(from label: String) -> String {
        var value = label.trimmingCharacters(in: .whitespacesAndNewlines)
        let prefixes = ["Аккаунт: ", "Аккаунт:", "Account: ", "Account:"]
        for prefix in prefixes where value.hasPrefix(prefix) {
            value = String(value.dropFirst(prefix.count))
                .trimmingCharacters(in: .whitespacesAndNewlines)
            break
        }
        return value
    }

    static func shouldRead(url: URL?) -> Bool {
        guard let host = url?.host else {
            return false
        }
        return YouTubeHost.allowsScript(host)
    }
}

enum AccountStore {
    @MainActor
    static func remember(name: String, in context: ModelContext) throws {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return
        }
        let existing = try context.fetch(FetchDescriptor<ViewerAccount>())
        if let account = existing.first {
            account.displayName = trimmed
            account.updatedAt = .now
            for extra in existing.dropFirst() {
                context.delete(extra)
            }
        } else {
            context.insert(ViewerAccount(displayName: trimmed))
        }
        try context.save()
    }

    @MainActor
    static func current(in context: ModelContext) throws -> ViewerAccount? {
        try context.fetch(FetchDescriptor<ViewerAccount>()).first
    }
}

enum DownloadCatalog {
    @MainActor
    static func add(
        videoID: String,
        title: String,
        resolution: String,
        byteCount: Int64,
        relativePath: String,
        in context: ModelContext
    ) throws -> DownloadedVideo {
        let video = DownloadedVideo(
            videoID: videoID,
            title: title,
            resolution: resolution,
            byteCount: byteCount,
            relativePath: relativePath
        )
        context.insert(video)
        try context.save()
        return video
    }

    @MainActor
    static func all(in context: ModelContext) throws -> [DownloadedVideo] {
        let descriptor = FetchDescriptor<DownloadedVideo>(
            sortBy: [SortDescriptor(\.createdAt, order: .reverse)]
        )
        return try context.fetch(descriptor)
    }

    @MainActor
    static func delete(_ video: DownloadedVideo, in context: ModelContext) throws {
        context.delete(video)
        try context.save()
    }
}

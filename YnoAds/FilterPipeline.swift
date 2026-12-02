import CryptoKit
import Foundation
import ContentBlockerConverter
import FilterEngine
import JavaScriptCore
import os
import WebKit

private nonisolated let filterLog = Logger(subsystem: "dev.ynoads.app", category: "filters")

enum FilterNotice: Equatable, Sendable {
    case applied
    case keptPrevious
    case unavailable
}

enum FilterStatusText {
    static let updating = "Обновляем списки"

    static func line(notice: FilterNotice, date: Date?) -> String {
        switch notice {
        case .applied:
            guard let date else {
                return "Блокировки нет"
            }
            return "Списки: \(format(date))"
        case .keptPrevious:
            guard let date else {
                return "Новый список не применился"
            }
            return "Новый список не применился. Списки: \(format(date))"
        case .unavailable:
            return "Блокировки нет"
        }
    }

    private static func format(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "ru_RU")
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        return formatter.string(from: date)
    }
}

nonisolated struct PreparedList: Sendable {
    let json: String
    let userScript: String
    let fingerprint: String
    let listDate: Date
    let rawText: String
}

private enum CandidateOrigin: Sendable {
    case download
    case cache
    case bundle
}

private struct ListCandidate: Sendable {
    let origin: CandidateOrigin
    let rawText: String
    let listDate: Date
}

nonisolated private enum ListSources {
    static let primaryURL = URL(string: "https://ublockorigin.github.io/uAssetsCDN/filters/quick-fixes.txt")!
    static let fallbackURL = URL(string: "https://raw.githubusercontent.com/uBlockOrigin/uAssets/master/filters/quick-fixes.txt")!
    static let ruleListIdentifier = "ynoads-quick-fixes"

    static func collect() async -> [ListCandidate] {
        let bundle = bundled()
        let cached = archive()
        var candidates: [ListCandidate] = []
        if let downloaded = await download() {
            candidates.append(downloaded)
        }
        if let cached, let bundle, cached.listDate > bundle.listDate {
            candidates.append(cached)
        } else if let cached, bundle == nil {
            candidates.append(cached)
        }
        if let bundle {
            candidates.append(bundle)
        }
        return candidates
    }

    private static func bundled() -> ListCandidate? {
        guard let text = resourceText(name: "quick-fixes", ext: "txt") else {
            return nil
        }
        return ListCandidate(origin: .bundle, rawText: text, listDate: listDate(in: text) ?? .distantPast)
    }

    private static func archive() -> ListCandidate? {
        guard
            let directory = supportDirectory(),
            let meta = readMeta(in: directory),
            let text = try? String(contentsOf: directory.appendingPathComponent("quick-fixes.txt"), encoding: .utf8)
        else {
            return nil
        }
        return ListCandidate(origin: .cache, rawText: text, listDate: meta.listDate)
    }

    private static func download() async -> ListCandidate? {
        if let text = await fetch(primaryURL) {
            return ListCandidate(origin: .download, rawText: text, listDate: listDate(in: text) ?? Date())
        }
        if let text = await fetch(fallbackURL) {
            return ListCandidate(origin: .download, rawText: text, listDate: listDate(in: text) ?? Date())
        }
        return nil
    }

    private static func fetch(_ url: URL) async -> String? {
        var request = URLRequest(url: url)
        request.timeoutInterval = 20
        request.cachePolicy = .reloadIgnoringLocalCacheData
        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
                return nil
            }
            guard let text = String(data: data, encoding: .utf8), isFilterList(text) else {
                return nil
            }
            return text
        } catch {
            filterLog.error("List download failed: \(error.localizedDescription, privacy: .public)")
            return nil
        }
    }

    private static func isFilterList(_ text: String) -> Bool {
        text.count > 1000 && text.contains("! Title:") && text.contains("youtube.com") && !text.contains("<html")
    }

    static func listDate(in text: String) -> Date? {
        for line in text.split(separator: "\n", maxSplits: 40) {
            let row = String(line)
            let prefix = "! Last modified:"
            guard row.hasPrefix(prefix) else {
                continue
            }
            let value = row.dropFirst(prefix.count).trimmingCharacters(in: .whitespaces)
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.dateFormat = "EEE, dd MMM yyyy HH:mm:ss Z"
            return formatter.date(from: value)
        }
        return nil
    }

    static func supportDirectory() -> URL? {
        guard let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else {
            return nil
        }
        let directory = base.appendingPathComponent("ynoads", isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            return directory
        } catch {
            return nil
        }
    }

    static func save(rawText: String, userScript: String, fingerprint: String, listDate: Date) {
        guard let directory = supportDirectory() else {
            return
        }
        let meta = ArchiveMeta(fingerprint: fingerprint, listDate: listDate)
        guard let metaData = try? JSONEncoder().encode(meta) else {
            return
        }
        try? rawText.write(to: directory.appendingPathComponent("quick-fixes.txt"), atomically: true, encoding: .utf8)
        try? userScript.write(to: directory.appendingPathComponent("user-script.js"), atomically: true, encoding: .utf8)
        try? metaData.write(to: directory.appendingPathComponent("meta.json"), options: .atomic)
    }

    static func savedFingerprint() -> String? {
        guard let directory = supportDirectory() else {
            return nil
        }
        return readMeta(in: directory)?.fingerprint
    }

    static func savedScript() -> (script: String, date: Date)? {
        guard
            let directory = supportDirectory(),
            let meta = readMeta(in: directory),
            let script = try? String(contentsOf: directory.appendingPathComponent("user-script.js"), encoding: .utf8)
        else {
            return nil
        }
        return (script, meta.listDate)
    }

    private static func readMeta(in directory: URL) -> ArchiveMeta? {
        guard let data = try? Data(contentsOf: directory.appendingPathComponent("meta.json")) else {
            return nil
        }
        return try? JSONDecoder().decode(ArchiveMeta.self, from: data)
    }

    private static func resourceText(name: String, ext: String) -> String? {
        let url = Bundle.main.url(forResource: name, withExtension: ext)
            ?? Bundle.main.url(forResource: name, withExtension: ext, subdirectory: "Resources")
        guard let url else {
            return nil
        }
        return try? String(contentsOf: url, encoding: .utf8)
    }
}

nonisolated private struct ArchiveMeta: Codable, Sendable {
    let fingerprint: String
    let listDate: Date
}

nonisolated private struct ScriptletCall: Hashable, Codable, Sendable {
    let name: String
    let args: [String]
}

nonisolated private enum ListBuilder {
    static func build(_ candidate: ListCandidate) -> PreparedList? {
        let processed = FilterText.prepare(candidate.rawText)
        let lines = processed.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        let conversion = ContentBlockerConverter().convertArray(
            rules: lines,
            safariVersion: SafariVersion.autodetect(),
            advancedBlocking: true,
            maxJsonSizeBytes: nil,
            progress: nil
        )
        filterLog.info(
            "Converted \(conversion.sourceRulesCount, privacy: .public) rules, safari \(conversion.safariRulesCount, privacy: .public), advanced \(conversion.advancedRulesCount, privacy: .public), errors \(conversion.errorsCount, privacy: .public)"
        )
        let calls = scriptletCalls(from: conversion.advancedRulesText ?? "")
        guard let userScript = UserScriptBuilder.make(calls: calls) else {
            return nil
        }
        let fingerprint = sha256(processed)
        return PreparedList(
            json: conversion.safariRulesJSON,
            userScript: userScript,
            fingerprint: fingerprint,
            listDate: candidate.listDate,
            rawText: candidate.rawText
        )
    }

    private static func scriptletCalls(from advancedRules: String) -> [ScriptletCall] {
        guard !advancedRules.isEmpty, let directory = ListSources.supportDirectory() else {
            return []
        }
        let container = directory.appendingPathComponent("engine", isDirectory: true)
        do {
            let webExtension = try WebExtension(containerURL: container)
            _ = try webExtension.buildFilterEngine(rules: advancedRules)
            let pages = [
                "https://m.youtube.com/",
                "https://www.youtube.com/",
                "https://youtube.com/",
                "https://www.youtube-nocookie.com/",
            ]
            var seen = Set<ScriptletCall>()
            var ordered: [ScriptletCall] = []
            for page in pages {
                guard let url = URL(string: page), let configuration = webExtension.lookup(pageUrl: url, topUrl: nil) else {
                    continue
                }
                for scriptlet in configuration.scriptlets where YouTubeHost.allowsScript(url.host ?? "") {
                    let call = ScriptletCall(name: scriptlet.name, args: scriptlet.args)
                    if seen.insert(call).inserted {
                        ordered.append(call)
                    }
                }
            }
            filterLog.info("YouTube scriptlets: \(ordered.count, privacy: .public)")
            return ordered
        } catch {
            filterLog.error("Scriptlet lookup failed: \(error.localizedDescription, privacy: .public)")
            return []
        }
    }

    private static func sha256(_ text: String) -> String {
        SHA256.hash(data: Data(text.utf8)).map { String(format: "%02x", $0) }.joined()
    }
}

nonisolated enum PlaybackKeepAlive {
    static let logMessage = "ynoadsLog"

    /// While the system player is fullscreen, Picture in Picture stays off so the
    /// Home indicator does not start the illegal fullscreen exit. The window is
    /// opened once after that player has already closed.
    static let source = """
    (function(){
    var host = String(location.hostname || "").toLowerCase();
    var youtube = host === "youtube.com" || host.endsWith(".youtube.com");
    var embedded = host === "youtube-nocookie.com" || host.endsWith(".youtube-nocookie.com");
    if (!youtube && !embedded) return;
    function report(reason) {
      var parts = [];
      visit(document, parts);
      var text = reason + " vis=" + document.visibilityState + (parts.length ? " [" + parts.join(" | ") + "]" : " videos=0");
      try { window.webkit.messageHandlers.ynoadsLog.postMessage(text.slice(0, 700)); } catch (logError) {}
    }
    function describe(video) {
      return "mode=" + (video.webkitPresentationMode || "")
        + " fs=" + (video.webkitDisplayingFullscreen ? "1" : "0")
        + " paused=" + (video.paused ? "1" : "0")
        + " t=" + Math.round(video.currentTime || 0);
    }
    function visit(node, parts) {
      if (!node || !node.querySelectorAll) return;
      var videos = node.querySelectorAll("video");
      for (var i = 0; i < videos.length; i++) {
        if (parts) parts.push(describe(videos[i]));
        watch(videos[i]);
        if (videos[i].webkitDisplayingFullscreen) videos[i].setAttribute("disablePictureInPicture", "");
      }
      var all = node.querySelectorAll("*");
      for (var j = 0; j < all.length; j++) {
        if (all[j].shadowRoot) visit(all[j].shadowRoot, parts);
      }
    }
    function chosen() {
      var best = null;
      function consider(node) {
        if (!node || !node.querySelectorAll) return;
        var videos = node.querySelectorAll("video");
        for (var i = 0; i < videos.length; i++) {
          var video = videos[i];
          if (video.currentTime === 0 && video.paused) continue;
          if (!best || video.clientWidth > best.clientWidth) best = video;
        }
        var all = node.querySelectorAll("*");
        for (var j = 0; j < all.length; j++) if (all[j].shadowRoot) consider(all[j].shadowRoot);
      }
      consider(document);
      return best;
    }
    function watch(video) {
      if (!video || video.__ynoadsWatched) return;
      video.__ynoadsWatched = true;
      video.addEventListener("webkitbeginfullscreen", function() {
        video.setAttribute("disablePictureInPicture", "");
        report("begin-fs");
      });
      video.addEventListener("webkitpresentationmodechanged", function() { report("mode"); });
      video.addEventListener("webkitendfullscreen", function() { report("end-fs"); });
      video.addEventListener("pause", function() { report("pause-event"); });
    }
    window.__ynoadsOpenPip = function() {
      var video = chosen();
      report("open-pip");
      if (!video) return;
      video.removeAttribute("disablePictureInPicture");
      try {
        if (video.webkitSupportsPresentationMode && video.webkitSupportsPresentationMode("picture-in-picture")) {
          video.webkitSetPresentationMode("picture-in-picture");
        }
      } catch (pipError) {}
      if (video.paused && !video.ended) {
        var pending = video.play();
        if (pending && pending.catch) pending.catch(function() {});
      }
      report("open-pip-done");
    };
    window.__ynoadsReport = function() {
      window.__ynoadsLeaving = true;
      report("swift");
    };
    report("ready");
    setInterval(function() { visit(document, null); }, 400);
    })();
    """

    static let nudge = """
    (function(){
    var host = String(location.hostname || "").toLowerCase();
    var youtube = host === "youtube.com" || host.endsWith(".youtube.com");
    var embedded = host === "youtube-nocookie.com" || host.endsWith(".youtube-nocookie.com");
    if (!youtube && !embedded) return;
    var started = false;
    var entered = false;
    function first(node) {
      if (!node || !node.querySelectorAll) return null;
      var videos = node.querySelectorAll("video");
      var best = null;
      for (var i = 0; i < videos.length; i++) {
        if (!best || videos[i].clientWidth > best.clientWidth) best = videos[i];
      }
      var all = node.querySelectorAll("*");
      for (var j = 0; j < all.length; j++) {
        if (!all[j].shadowRoot) continue;
        var nested = first(all[j].shadowRoot);
        if (nested && (!best || nested.clientWidth > best.clientWidth)) best = nested;
      }
      return best;
    }
    function tick() {
      var video = first(document);
      if (!video) { document.title = "ynoads none"; return; }
      if (!started && video.paused) {
        var pending = video.play();
        if (pending && pending.catch) pending.catch(function(){});
      }
      if (!entered && !video.paused && video.currentTime > 0) {
        started = true;
        entered = true;
        try { video.webkitEnterFullscreen(); } catch (enterError) {}
      }
      document.title = "ynoads " + (video.paused ? "paused" : "playing")
        + " mode=" + (video.webkitPresentationMode || "")
        + " fs=" + (video.webkitDisplayingFullscreen ? "1" : "0")
        + " t=" + Math.round(video.currentTime || 0)
        + " guard=" + (window.__ynoadsGuard || "-");
    }
    tick();
    setInterval(tick, 1000);
    })();
    """

    static let play = """
    (function(){
    var video = document.querySelector("video");
    if (!video) return;
    var pending = video.play();
    if (pending && pending.catch) pending.catch(function() {});
    })();
    """

    static let pause = """
    (function(){
    var video = document.querySelector("video");
    if (video) video.pause();
    })();
    """
}

nonisolated enum UserScriptBuilder {
    static func guardOnly() -> String {
        wrap(body: "")
    }

    fileprivate static func make(calls: [ScriptletCall]) -> String? {
        let body: String
        if calls.isEmpty {
            body = ""
        } else if let generated = ScriptletRuntime.generate(calls) {
            body = generated
        } else {
            return nil
        }
        return wrap(body: body)
    }

    private static func wrap(body: String) -> String {
        """
        (function(){
        var host = String(location.hostname || "").toLowerCase();
        var youtube = host === "youtube.com" || host.endsWith(".youtube.com");
        var embedded = host === "youtube-nocookie.com" || host.endsWith(".youtube-nocookie.com");
        if (!youtube && !embedded) return;
        try {
        \(body)
        } catch (ynoadsError) {}
        })();
        """
    }
}

nonisolated private enum ScriptletRuntime {
    static func generate(_ calls: [ScriptletCall]) -> String? {
        guard let library = librarySource() else {
            filterLog.error("Scriptlet runtime is missing from the bundle")
            return nil
        }
        guard let payload = try? JSONEncoder().encode(calls), let json = String(data: payload, encoding: .utf8) else {
            return nil
        }
        let context = JSContext()
        let failure = JSFailure()
        context?.exceptionHandler = { _, exception in
            failure.message = exception?.toString()
        }
        context?.evaluateScript("var ynoadsPayload = \(json);\n\(library)\nvar ynoadsOutput = globalThis.ynoadsBuildScriptlets(ynoadsPayload);")
        if let message = failure.message {
            filterLog.error("Scriptlet runtime error: \(message, privacy: .public)")
            return nil
        }
        return context?.objectForKeyedSubscript("ynoadsOutput")?.toString() ?? ""
    }

    private static func librarySource() -> String? {
        let url = Bundle.main.url(forResource: "scriptlets-invoke", withExtension: "js")
            ?? Bundle.main.url(forResource: "scriptlets-invoke", withExtension: "js", subdirectory: "Resources")
        guard let url else {
            return nil
        }
        return try? String(contentsOf: url, encoding: .utf8)
    }
}

nonisolated private final class JSFailure {
    var message: String?
}

enum ContentRuleStore {
    static let identifier = ListSources.ruleListIdentifier

    static func compile(json: String) async -> WKContentRuleList? {
        await withCheckedContinuation { continuation in
            WKContentRuleListStore.default().compileContentRuleList(
                forIdentifier: identifier,
                encodedContentRuleList: json
            ) { list, error in
                if let error {
                    filterLog.error("Content rule compile failed: \(error.localizedDescription, privacy: .public)")
                }
                continuation.resume(returning: list)
            }
        }
    }

    static func lookup() async -> WKContentRuleList? {
        await withCheckedContinuation { continuation in
            WKContentRuleListStore.default().lookUpContentRuleList(forIdentifier: identifier) { list, _ in
                continuation.resume(returning: list)
            }
        }
    }
}

enum FilterPipeline {
    struct ReadyPage: Sendable {
        let ruleList: WKContentRuleList?
        let userScript: String
        let notice: FilterNotice
        let listDate: Date?
    }

    static func blockingScript(for rawText: String) -> String? {
        let candidate = ListCandidate(origin: .bundle, rawText: rawText, listDate: .distantPast)
        return ListBuilder.build(candidate)?.userScript
    }

    static func prepare() async -> ReadyPage {
        let candidates = await ListSources.collect()
        var downloadFailedToApply = false
        for candidate in candidates {
            if candidate.origin == .download,
               let fingerprint = ListSources.savedFingerprint(),
               let prepared = await Task.detached(priority: .userInitiated, operation: {
                   ListBuilder.build(candidate)
               }).value,
               prepared.fingerprint == fingerprint,
               let existing = await ContentRuleStore.lookup() {
                return ReadyPage(
                    ruleList: existing,
                    userScript: prepared.userScript,
                    notice: .applied,
                    listDate: prepared.listDate
                )
            }

            guard let prepared = await Task.detached(priority: .userInitiated, operation: {
                ListBuilder.build(candidate)
            }).value else {
                if candidate.origin == .download {
                    downloadFailedToApply = true
                }
                continue
            }

            if let ruleList = await ContentRuleStore.compile(json: prepared.json) {
                ListSources.save(
                    rawText: prepared.rawText,
                    userScript: prepared.userScript,
                    fingerprint: prepared.fingerprint,
                    listDate: prepared.listDate
                )
                let notice: FilterNotice = downloadFailedToApply && candidate.origin != .download
                    ? .keptPrevious
                    : .applied
                return ReadyPage(
                    ruleList: ruleList,
                    userScript: prepared.userScript,
                    notice: notice,
                    listDate: prepared.listDate
                )
            }

            if candidate.origin == .download {
                downloadFailedToApply = true
            }
        }

        if let existing = await ContentRuleStore.lookup(), let saved = ListSources.savedScript() {
            return ReadyPage(
                ruleList: existing,
                userScript: saved.script,
                notice: .keptPrevious,
                listDate: saved.date
            )
        }

        return ReadyPage(
            ruleList: nil,
            userScript: UserScriptBuilder.guardOnly(),
            notice: .unavailable,
            listDate: nil
        )
    }
}

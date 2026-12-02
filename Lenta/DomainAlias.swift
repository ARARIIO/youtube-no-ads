import Foundation

/// Adds `m.youtube.com` to cosmetic and scriptlet rules written for `www.youtube.com`.
/// Network rules and the text after the cosmetic marker stay as they are.
nonisolated enum DomainAlias {
    private static let markers = ["#@%#", "#@$#", "#@?#", "#%#", "#$#", "#?#", "#@#", "##"]

    static func alias(_ line: String) -> String {
        if line.isEmpty || line.hasPrefix("!") {
            return line
        }
        guard let marker = earliestMarker(in: line) else {
            return line
        }

        let domains = String(line[..<marker.lowerBound])
        let rest = String(line[marker.lowerBound...])
        let parts = domains.split(separator: ",", omittingEmptySubsequences: false).map {
            String($0).trimmingCharacters(in: .whitespaces)
        }
        guard parts.contains("www.youtube.com"), !parts.contains("m.youtube.com") else {
            return line
        }

        var updated: [String] = []
        for part in parts {
            if part == "www.youtube.com" {
                updated.append("m.youtube.com")
            }
            updated.append(part)
        }
        return updated.joined(separator: ",") + rest
    }

    private static func earliestMarker(in line: String) -> Range<String.Index>? {
        var found: Range<String.Index>?
        for marker in markers {
            guard let range = line.range(of: marker) else {
                continue
            }
            if let current = found {
                if range.lowerBound < current.lowerBound {
                    found = range
                }
            } else {
                found = range
            }
        }
        return found
    }
}

nonisolated enum FilterText {
    static let videoException = "@@||googlevideo.com/videoplayback^"

    static func prepare(_ raw: String) -> String {
        let aliased = raw.split(separator: "\n", omittingEmptySubsequences: false)
            .map { DomainAlias.alias(String($0)) }
            .joined(separator: "\n")
        if aliased.contains(videoException) {
            return aliased.hasSuffix("\n") ? aliased : aliased + "\n"
        }
        let base = aliased.hasSuffix("\n") ? aliased : aliased + "\n"
        return base + videoException + "\n"
    }
}

nonisolated enum YouTubeHost {
    static func allowsScript(_ host: String) -> Bool {
        let host = host.lowercased()
        if host == "youtube.com" || host.hasSuffix(".youtube.com") {
            return true
        }
        if host == "youtube-nocookie.com" || host.hasSuffix(".youtube-nocookie.com") {
            return true
        }
        return false
    }
}

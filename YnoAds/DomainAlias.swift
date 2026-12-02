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

    private static let unsupportedMarkers = [
        ",replace=", "$replace",
        ",redirect-rule=", "$redirect-rule",
        ",redirect=", "$redirect=",
        ",uritransform=", "$uritransform",
        ",header=", "$header=",
        ",strict1p", "$strict1p",
        ",strict3p", "$strict3p",
        ",to="
    ]

    static func isSupported(_ line: String) -> Bool {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        if trimmed.isEmpty || trimmed.hasPrefix("!") {
            return true
        }
        for marker in unsupportedMarkers where line.contains(marker) {
            return false
        }
        if hasShortDomain(trimmed) || hasUnsupportedRegex(trimmed) {
            return false
        }
        return true
    }

    /// Safari rejects a domain token shorter than two characters. `*` is that token.
    private static func hasShortDomain(_ line: String) -> Bool {
        guard let hash = line.firstIndex(of: "#") else {
            return false
        }
        for token in line[..<hash].split(separator: ",") {
            var name = token.trimmingCharacters(in: .whitespaces)
            if name.hasPrefix("~") {
                name.removeFirst()
            }
            if name.count < 2 {
                return true
            }
        }
        return false
    }

    /// `(?:` is a quantifier in Safari's checker, so those patterns never compile.
    private static func hasUnsupportedRegex(_ line: String) -> Bool {
        guard line.hasPrefix("/") else {
            return false
        }
        var index = line.index(after: line.startIndex)
        while index < line.endIndex {
            if line[index] == "\\" {
                guard let next = line.index(index, offsetBy: 2, limitedBy: line.endIndex) else {
                    return false
                }
                index = next
                continue
            }
            if line[index] == "/" {
                let pattern = line[line.index(after: line.startIndex)..<index]
                return pattern.contains("(?:")
            }
            index = line.index(after: index)
        }
        return false
    }

    static func prepare(_ raw: String) -> String {
        let aliased = raw.split(separator: "\n", omittingEmptySubsequences: false)
            .map { String($0) }
            .filter(isSupported)
            .map { DomainAlias.alias($0) }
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

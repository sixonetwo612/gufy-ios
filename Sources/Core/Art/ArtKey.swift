import Foundation

/// Album keys for the owner's art (ART.md "Album key"). Must match tools/art_upload.py exactly.
///
/// norm(s) = NFKD -> drop combining marks (Mn) -> lowercase -> keep only a-z and 0-9;
///           if that leaves nothing: lowercase(NFC(s)) with all whitespace removed.
/// key  = norm(album) + U+001F + norm(artist)
/// base = key(album with every "(...)" and "[...]" part removed, artist)
public enum ArtKey {
    public static let separator = "\u{1F}"

    public static func norm(_ s: String) -> String {
        var out = String.UnicodeScalarView()
        for scalar in s.decomposedStringWithCompatibilityMapping.unicodeScalars
        where scalar.properties.generalCategory != .nonspacingMark {
            for lower in String(scalar).lowercased().unicodeScalars {
                let v = lower.value
                if (0x61...0x7A).contains(v) || (0x30...0x39).contains(v) { out.append(lower) }
            }
        }
        if !out.isEmpty { return String(out) }
        // Fallback for titles with no Latin letters or digits (e.g. Japanese).
        // Python's str.split() whitespace also covers U+001C...U+001F.
        let nfcLower = s.precomposedStringWithCanonicalMapping.lowercased()
        var kept = String.UnicodeScalarView()
        for scalar in nfcLower.unicodeScalars
        where !(scalar.properties.isWhitespace || (0x1C...0x1F).contains(scalar.value)) {
            kept.append(scalar)
        }
        return String(kept)
    }

    public static func key(album: String, artist: String) -> String {
        norm(album) + separator + norm(artist)
    }

    public static func base(album: String, artist: String) -> String {
        key(album: stripBrackets(album), artist: artist)
    }

    /// Removes every "(...)" and "[...]" part, exactly like Python re.sub(r"\([^)]*\)|\[[^\]]*\]", "", s).
    static func stripBrackets(_ s: String) -> String {
        let range = NSRange(s.startIndex..., in: s)
        return bracketParts.stringByReplacingMatches(in: s, range: range, withTemplate: "")
    }

    private static let bracketParts = try! NSRegularExpression(pattern: #"\([^)]*\)|\[[^\]]*\]"#)
}

import Foundation

// MARK: - Text: Arabic matching exactly as the page does it, bidi isolation, digits

enum TText {
    /// «اشرح لي» (Control Center, the Mac menu bar): the words written at the start of the «اسأل» field. The person
    /// completes the question and presses «تشغيل»; nothing is sent from the control. Arabic matches `searchPrefixes`.
    static func explainSeed(english: Bool) -> String { english ? "Explain simply:" : "اشرح لي ببساطة:" }

    // MARK: Matching (src/services/instantSearch.ts normalizeArabic + src/lib/qawlSearch.ts)

    /// Fold Arabic into a canonical, diacritic-free, punctuation-free form (the page's `normalizeArabic`).
    static func normalizeArabic(_ input: String) -> String {
        if input.isEmpty { return "" }
        var out = String.UnicodeScalarView()
        for s in input.unicodeScalars {
            let v = s.value
            // tashkeel, superscript alef, tatweel
            if (0x0617...0x061A).contains(v) || (0x064B...0x0652).contains(v) || v == 0x0670 || v == 0x0640 { continue }
            var scalar = s
            switch v {
            case 0x0622, 0x0623, 0x0625, 0x0671: scalar = Unicode.Scalar(0x0627)!   // آ أ إ ٱ -> ا
            case 0x0649: scalar = Unicode.Scalar(0x064A)!                           // ى -> ي
            case 0x0629: scalar = Unicode.Scalar(0x0647)!                           // ة -> ه
            case 0x0624: scalar = Unicode.Scalar(0x0648)!                           // ؤ -> و
            case 0x0626: scalar = Unicode.Scalar(0x064A)!                           // ئ -> ي
            case 0x0621: continue                                                   // ء dropped
            default: break
            }
            let sv = scalar.value
            let keep = (0x0600...0x06FF).contains(sv) || (0x30...0x39).contains(sv) || (0x41...0x5A).contains(sv) || (0x61...0x7A).contains(sv)
            if keep { out.append(scalar) }
            else if CharacterSet.whitespacesAndNewlines.contains(scalar) { out.append(" ") }
            else { out.append(" ") }
        }
        return collapse(String(out)).lowercased()
    }

    /// Text for matching: normalized, and Arabic punctuation as spaces (`normalizeForQawlMatch`).
    static func normalizeForMatch(_ text: String?) -> String {
        let n = normalizeArabic(text ?? "")
        let spaced = String(n.map { "؟،؛«»".contains($0) ? " " : $0 })
        return collapse(spaced)
    }

    static func collapse(_ s: String) -> String {
        s.split(whereSeparator: { $0.isWhitespace || $0.isNewline }).joined(separator: " ")
    }

    // MARK: Search box text (HomeView `normalizeQawlSearchText`)

    static let searchPrefixes = [
        "أريد فهماً واضحاً لهذا الموضوع:", "أريد فهمًا واضحًا لهذا الموضوع:",
        "اريد فهماً واضحاً لهذا الموضوع:", "اريد فهمًا واضحًا لهذا الموضوع:", "اشرح لي ببساطة:"
    ]

    static func normalizeSearchText(_ value: String) -> String {
        var text = collapse(value)
        var changed = true
        while changed {
            changed = false
            for prefix in searchPrefixes where text.lowercased().hasPrefix(prefix.lowercased()) {
                text = String(text.dropFirst(prefix.count)).trimmingCharacters(in: .whitespacesAndNewlines)
                changed = true
            }
        }
        for prefix in searchPrefixes {
            let escaped = NSRegularExpression.escapedPattern(for: prefix)
            if let re = try? NSRegularExpression(pattern: "(?:\(escaped)\\s*)+", options: .caseInsensitive) {
                text = re.stringByReplacingMatches(in: text, range: NSRange(text.startIndex..., in: text), withTemplate: "")
                    .trimmingCharacters(in: .whitespacesAndNewlines)
            }
        }
        // Sentences, without the same sentence twice.
        if let splitter = try? NSRegularExpression(pattern: "(?<=[؟?!.])\\s+|[:：]") {
            let marked = splitter.stringByReplacingMatches(in: text, range: NSRange(text.startIndex..., in: text), withTemplate: "\u{1}")
            let parts = marked.components(separatedBy: "\u{1}").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
            if parts.count > 1 {
                var seen = Set<String>(); var unique: [String] = []
                for part in parts {
                    let key = collapse(String(part.unicodeScalars.filter { !((0x064B...0x065F).contains($0.value)) })).lowercased()
                    if seen.insert(key).inserted { unique.append(part) }
                }
                text = unique.joined(separator: " ")
            }
        }
        // A sentence typed twice in a row.
        let words = text.split(separator: " ").map(String.init)
        if words.count >= 4, words.count % 2 == 0 {
            let half = words.count / 2
            if Array(words[..<half]) == Array(words[half...]) { text = words[..<half].joined(separator: " ") }
        }
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: Bidi and digits

    /// People's own text (a question, a name) is wrapped so mixed Arabic and Latin never reorder the words around it.
    static func isolate(_ s: String) -> String {
        s.isEmpty ? s : "\u{2068}" + s + "\u{2069}"
    }

    /// Western digits in both languages, as the page writes them.
    static func latin(_ n: Int) -> String { String(n) }

    static func clamp(_ s: String, _ n: Int) -> String { String(s.prefix(n)) }
}

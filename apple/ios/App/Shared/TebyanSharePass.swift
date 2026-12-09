import Foundation
import Security

// MARK: - «اشرح لي في تبيان» (the Share extension): what the app tells it, and the one request it may make
//
// No App Group. The app and its extensions already share one keychain access group (TebyanShared.swift), so the app
// leaves a small «pass» there while someone is signed in to تبيان on this device: only that fact and the language.
// No credential, no account id, nothing read from the page's Firebase session (that never leaves the page).
// Foundation and Security only, so the tests run it.

struct TebyanSharePass: Codable, Equatable {
    var v = 1
    var english: Bool
    var at: Date
}

enum TebyanShareKeychain {
    static let service = "com.dralfailakawi.tebyan.ios.shared"
    static let account = "share-pass"

    /// The same group as the widgets' (Info.plist `TebyanSharedKeychainGroup`). Nil in unsigned builds.
    static var accessGroup: String? {
        guard let g = Bundle.main.object(forInfoDictionaryKey: "TebyanSharedKeychainGroup") as? String,
              !g.isEmpty, !g.contains("$(") else { return nil }
        return g
    }

    private static func query() -> [String: Any] {
        var q: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                kSecAttrService as String: service,
                                kSecAttrAccount as String: account]
        if let g = accessGroup { q[kSecAttrAccessGroup as String] = g }
        return q
    }

    static func read() -> TebyanSharePass? {
        var q = query()
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var out: AnyObject?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let data = out as? Data else { return nil }
        return decode(data)
    }

    static func write(_ pass: TebyanSharePass) {
        guard let data = encode(pass) else { return }
        let update: [String: Any] = [kSecValueData as String: data]
        if SecItemUpdate(query() as CFDictionary, update as CFDictionary) == errSecItemNotFound {
            var add = query()
            add[kSecValueData as String] = data
            add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            SecItemAdd(add as CFDictionary, nil)
        }
    }

    static func clear() { SecItemDelete(query() as CFDictionary) }

    static func encode(_ pass: TebyanSharePass) -> Data? {
        let e = JSONEncoder(); e.dateEncodingStrategy = .secondsSince1970
        return try? e.encode(pass)
    }

    static func decode(_ data: Data) -> TebyanSharePass? {
        let d = JSONDecoder(); d.dateDecodingStrategy = .secondsSince1970
        guard let p = try? d.decode(TebyanSharePass.self, from: data), p.v == 1 else { return nil }
        return p
    }

    /// What the app should leave for the extension, given what the page says: a pass for a real signed-in person
    /// (the demo answers locally and never reaches the AI service), nothing otherwise.
    static func pass(authenticated: Bool, demo: Bool, english: Bool, now: Date = Date()) -> TebyanSharePass? {
        authenticated && !demo ? TebyanSharePass(english: english, at: now) : nil
    }
}

/// The one request the extension makes, built only after the person agreed and pressed «اشرح»: the shared text (clipped)
/// to the site's own AI endpoint (`/api/ai/generate`, the same one the site uses), which forwards it to Google Gemini.
enum TebyanExplain {
    static let site = URL(string: "https://tebyan.dr-alfailakawi.com")!
    static let model = "gemini-2.5-flash"
    /// Enough for a paragraph or a page; a whole book is not explained in a sheet.
    static let maxCharacters = 4000

    /// The text as it will be sent: trimmed, runs of blank lines folded, at most `maxCharacters`.
    static func clip(_ raw: String) -> (text: String, clipped: Bool) {
        var t = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        while t.contains("\n\n\n") { t = t.replacingOccurrences(of: "\n\n\n", with: "\n\n") }
        guard t.count > maxCharacters else { return (t, false) }
        return (String(t.prefix(maxCharacters)), true)
    }

    static func instruction(english: Bool) -> String {
        english
            ? "You are Tebyan, a calm educational companion. Explain the text the person shares in plain, simple language: what it means, its main idea, and a short example if it helps. At most 180 words. Do not invent facts; if the text is unclear, say so."
            : "أنت «تبيان»، رفيق تربوي هادئ. اشرح النص الذي شاركه المستخدم بلغة عربية بسيطة وواضحة: ما معناه، وما أهم فكرة فيه، ومثالاً قصيراً إن نفع. لا تتجاوز 180 كلمة. لا تختلق معلومات، وإن كان النص غامضاً فقل ذلك."
    }

    static func body(text: String, english: Bool) -> Data? {
        let prompt = (english ? "Explain this text to me:\n\n" : "اشرح لي هذا النص:\n\n") + clip(text).text
        let payload: [String: Any] = [
            "model": model,
            "contents": [["role": "user", "parts": [["text": prompt]]]],
            "config": ["systemInstruction": instruction(english: english), "temperature": 0.4],
        ]
        return try? JSONSerialization.data(withJSONObject: payload)
    }

    static func request(text: String, english: Bool) -> URLRequest? {
        guard !clip(text).text.isEmpty, let body = body(text: text, english: english) else { return nil }
        var r = URLRequest(url: site.appendingPathComponent("api/ai/generate"), cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 60)
        r.httpMethod = "POST"
        r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        r.httpBody = body
        return r
    }

    enum Outcome: Equatable { case answer(String), busy, failed }

    /// `{ "text": … }` on success; 429 (busy or too many requests) is its own message; anything else failed.
    static func outcome(status: Int, data: Data) -> Outcome {
        if status == 429 { return .busy }
        guard (200..<300).contains(status),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let text = (obj["text"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else { return .failed }
        return .answer(text)
    }
}

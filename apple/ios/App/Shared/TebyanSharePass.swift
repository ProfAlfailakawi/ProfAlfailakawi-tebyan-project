import Foundation
import Security

// MARK: - «اشرح لي في تبيان» (the Share extension): what the app tells it, and the one request it may make
//
// No App Group. The app and its extensions already share one keychain access group (TebyanShared.swift), so while
// someone is signed in to تبيان here and the app is in front, the app asks the page for that person's Firebase ID
// token (`getIdTokenResult()`, about an hour long) and leaves it there with its expiry and the language. The
// extension sends it as `Authorization: Bearer`; expired or missing → «افتح تبيان مرة ثم أعد المحاولة».
// The token is never logged: `description` hides it. Foundation and Security only, so the tests run it.

struct TebyanSharePass: Codable, Equatable, CustomStringConvertible, CustomDebugStringConvertible {
    var v = 2
    var english: Bool
    var idToken: String
    var exp: Date
    var at: Date

    /// Still good for one request (a minute's margin for the trip).
    func usable(now: Date = Date()) -> Bool { !idToken.isEmpty && exp.timeIntervalSince(now) > 60 }
    /// Close enough to its end that the app, while in front, should ask the page for a new one.
    func needsRefresh(now: Date = Date()) -> Bool { exp.timeIntervalSince(now) < TebyanShareKeychain.refreshMargin }

    var description: String { "TebyanSharePass(english: \(english), exp: \(exp), token: <redacted>)" }
    var debugDescription: String { description }
}

enum TebyanShareKeychain {
    static let service = "com.dralfailakawi.tebyan.ios.shared"
    static let account = "share-pass"
    /// Ask the page for a fresh token when less than this is left (Firebase itself renews within its last 5 minutes).
    static let refreshMargin: TimeInterval = 10 * 60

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
        guard let p = try? d.decode(TebyanSharePass.self, from: data), p.v == 2 else { return nil }
        return p
    }

    /// Whether the app should keep a pass at all, given what the page says: only for a real signed-in person (the demo
    /// answers locally and never reaches the AI service).
    static func wanted(authenticated: Bool, demo: Bool) -> Bool { authenticated && !demo }

    /// The pass from the page's answer (`{ idToken, exp }`, exp in seconds since 1970); nil for null, junk or an expired token.
    static func pass(fromPage any: Any?, english: Bool, now: Date = Date()) -> TebyanSharePass? {
        guard let d = any as? [String: Any], let token = d["idToken"] as? String, !token.isEmpty,
              let exp = (d["exp"] as? NSNumber)?.doubleValue else { return nil }
        let p = TebyanSharePass(english: english, idToken: token, exp: Date(timeIntervalSince1970: exp), at: now)
        return p.usable(now: now) ? p : nil
    }

    /// Runs inside the page (the app's own web view, on the site's host only) and returns `{ idToken, exp }` or null.
    static let pageScript = #"""
    if (location.hostname !== host) return null;
    const get = window.__tebyanShareToken;
    if (typeof get !== 'function') return null;
    const t = await get(force);
    return t ? { idToken: t.idToken, exp: t.exp } : null;
    """#
}

/// The one request the extension makes, built only after the person agreed and pressed «اشرح»: the shared text (clipped)
/// to the site's own AI endpoint (`/api/ai/generate`, the same one the site uses), which forwards it to Google Gemini.
enum TebyanExplain {
    static let site = URL(string: "https://tebyan.dr-alfailakawi.com")!
    static let model = "gemini-2.5-flash"
    /// Enough for a paragraph or a page; a whole book is not explained in a sheet.
    static let maxCharacters = 4000

    /// The text as it will be sent: cut to `maxCharacters` first (so the work below is bounded), then trimmed and runs
    /// of blank lines folded.
    static func clip(_ raw: String) -> (text: String, clipped: Bool) {
        let head = raw.prefix(maxCharacters + 1)
        let clipped = head.count > maxCharacters
        var t = String(head.prefix(maxCharacters)).trimmingCharacters(in: .whitespacesAndNewlines)
        while t.contains("\n\n\n") { t = t.replacingOccurrences(of: "\n\n\n", with: "\n\n") }
        return (t, clipped)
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

    static func request(text: String, english: Bool, idToken: String) -> URLRequest? {
        guard !idToken.isEmpty, !clip(text).text.isEmpty, let body = body(text: text, english: english) else { return nil }
        var r = URLRequest(url: site.appendingPathComponent("api/ai/generate"), cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 60)
        r.httpMethod = "POST"
        r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        r.setValue("Bearer \(idToken)", forHTTPHeaderField: "Authorization")
        r.httpBody = body
        return r
    }

    enum Outcome: Equatable { case answer(String), busy, expired, failed }

    /// `{ "text": … }` on success; 429 (busy or too many requests) and 401 (the token was refused) are their own
    /// messages; anything else failed.
    static func outcome(status: Int, data: Data) -> Outcome {
        if status == 429 { return .busy }
        if status == 401 { return .expired }
        guard (200..<300).contains(status),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let text = (obj["text"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else { return .failed }
        return .answer(text)
    }
}

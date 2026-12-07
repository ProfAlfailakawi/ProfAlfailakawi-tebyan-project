import Foundation
import Security
import SwiftUI

// MARK: - Shared between the app and its widget extension
//
// No App Group: that capability cannot be registered through the App Store Connect API. The app and the widget
// extension share one keychain access group instead; its `$(AppIdentifierPrefix)` form is covered by the team
// wildcard that every automatic profile already carries, so no portal registration is needed.

enum TebyanShared {
    static let account = "briefing"
    static let service = "com.dralfailakawi.tebyan.ios.shared"

    /// Resolved from Info.plist (`$(AppIdentifierPrefix)` is expanded at build time). Nil in unsigned builds.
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

    static func readBriefing() -> TebyanBriefing? {
        var q = query()
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var out: AnyObject?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let data = out as? Data else { return nil }
        let d = JSONDecoder(); d.dateDecodingStrategy = .secondsSince1970
        return try? d.decode(TebyanBriefing.self, from: data)
    }

    static func writeBriefing(_ b: TebyanBriefing) {
        let e = JSONEncoder(); e.dateEncodingStrategy = .secondsSince1970
        guard let data = try? e.encode(b) else { return }
        let update: [String: Any] = [kSecValueData as String: data]
        if SecItemUpdate(query() as CFDictionary, update as CFDictionary) == errSecItemNotFound {
            var add = query()
            add[kSecValueData as String] = data
            add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            SecItemAdd(add as CFDictionary, nil)
        }
    }

    static func clear() { SecItemDelete(query() as CFDictionary) }
}

#if canImport(ActivityKit) && os(iOS)
import ActivityKit

/// Shared by the app (which starts it) and the widget extension (which draws it).
@available(iOS 16.1, *)
struct TebyanLiveAttributes: ActivityAttributes {
    typealias ContentState = TebyanListenState
}
#endif

/// The app's own colours (the site's lapis and gold; the dark pair of serviceIdentity), not new ones.
enum TebyanPalette {
    static let lapis = Color(red: 53 / 255, green: 83 / 255, blue: 154 / 255)
    static let night = Color(red: 15 / 255, green: 22 / 255, blue: 48 / 255)
    static let gold = Color(red: 217 / 255, green: 178 / 255, blue: 90 / 255)

    static var field: LinearGradient {
        LinearGradient(colors: [lapis, night], startPoint: .topLeading, endPoint: .bottomTrailing)
    }
}

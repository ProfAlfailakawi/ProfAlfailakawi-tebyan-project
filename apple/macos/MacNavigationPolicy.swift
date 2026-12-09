import Foundation

// MARK: - Where the Mac app's web view may go (Foundation only, so the tests run it)
//
// The rule is about the *main frame* only: the page a person is looking at is always تبيان itself. What a page embeds
// (the reCAPTCHA of App Check, Firebase's own auth frame) is the page's business and is left alone, as in Safari.
// Hosts are matched exactly: no «ends with», so no look-alike subdomain and no blanket `googleapis.com`.

enum MacNavigation {
    enum Decision: Equatable {
        /// Shown inside the app.
        case allow
        /// Handed to the person's browser (or mail, phone): never shown inside the app.
        case external
        case cancel
        /// One of Firebase Hosting's other names for this very site: the page would load there without the shell's
        /// script and bridge (they answer the canonical host only), so the app goes to the same page on its own host.
        case redirect(URL)
    }

    /// Firebase Hosting's own names for the same site (its auth handler lives there).
    static let siteAliases: Set<String> = ["tebyan-app-2026.firebaseapp.com", "tebyan-app-2026.web.app"]
    static let externalSchemes: Set<String> = ["mailto", "tel", "sms", "facetime", "facetime-audio"]
    private static let embeddedSchemes: Set<String> = ["https", "about", "blob", "data"]

    static func isFirstParty(host: String?, site: URL) -> Bool {
        guard let host = host?.lowercased(), !host.isEmpty, let own = site.host?.lowercased() else { return false }
        return host == own || siteAliases.contains(host)
    }

    static func decide(url: URL?, isMainFrame: Bool, site: URL) -> Decision {
        guard let url, let scheme = url.scheme?.lowercased() else { return .cancel }
        if !isMainFrame { return embeddedSchemes.contains(scheme) ? .allow : .cancel }
        switch scheme {
        case "https":
            if let alias = canonical(url, site: site) { return .redirect(alias) }
            return isFirstParty(host: url.host, site: site) ? .allow : .external
        case "http":
            return .external
        case "about":
            let s = url.absoluteString.lowercased()
            return s == "about:blank" || s == "about:srcdoc" ? .allow : .cancel
        case "blob":
            // «blob:https://host/uuid»: a file the page itself made (a PDF, an export). Only the site's own.
            let inner = URL(string: String(url.absoluteString.dropFirst("blob:".count)))
            return inner?.scheme?.lowercased() == "https" && isFirstParty(host: inner?.host, site: site) ? .allow : .cancel
        default:
            return externalSchemes.contains(scheme) ? .external : .cancel
        }
    }

    /// The same address on the site's own host when `url` is on one of its Firebase aliases (path, query and fragment
    /// kept, any port or user info dropped); nil for every other address.
    static func canonical(_ url: URL, site: URL) -> URL? {
        guard let host = url.host?.lowercased(), siteAliases.contains(host), let own = site.host,
              var parts = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return nil }
        parts.scheme = "https"
        parts.host = own
        parts.port = nil
        parts.user = nil
        parts.password = nil
        return parts.url
    }

    /// The camera and the microphone are offered to تبيان's own pages only, never to a frame from elsewhere.
    static func allowsCapture(scheme: String, host: String, site: URL) -> Bool {
        scheme.lowercased() == "https" && host.lowercased() == site.host?.lowercased()
    }

    /// A download's name as the server (or the page) gave it, made safe for a save panel: no folders, no hidden file.
    static func safeFilename(_ suggested: String) -> String {
        var name = suggested.replacingOccurrences(of: "\\", with: "/").split(separator: "/").last.map(String.init) ?? ""
        name = name.replacingOccurrences(of: ":", with: "-").trimmingCharacters(in: .whitespacesAndNewlines)
        while name.hasPrefix(".") { name.removeFirst() }
        return name.isEmpty ? "tebyan-download" : String(name.prefix(180))
    }
}

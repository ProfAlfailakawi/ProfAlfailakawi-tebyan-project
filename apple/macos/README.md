# تبيان for macOS

A native Mac app (`TebyanMac`, SwiftUI, macOS 14+) around تبيان. Bundle ID `com.dralfailakawi.tebyan.ios`, the same as the iPhone and iPad app (universal purchase); marketing version follows the iOS app.

## What is native

- **Window**: `NavigationSplitView` with تبيان's own sections (the ones the page publishes in `window.__nativeNav`: الرئيسية، قول فصل، اسأل، مكتبتي، كل الخدمات), an ask field in the toolbar, the menu bar, appearance (تلقائي / نهاري / ليلي), RTL Arabic (LTR when the page is in English). macOS restores the window's size and place; the app restores the last section, the sidebar, and the page zoom.
- **Screens**: Qawl Fasl, Ask, My Library and All Services are the same SwiftUI files the iOS app compiles (`apple/ios/App/App/Screens`, `NativeKit`, `Shared`). They are referenced from this project, not copied. iOS-only API in them is guarded (`#if os(iOS)` / `canImport(UIKit)`).
- **Everything else** (the home search page, each service, sign-in, the account sheet) is the site's own page in the same window. The home page is not redrawn: it stays the search page it is.
- **Ask field** (⌘L or ⌘F): type, press Return to hand the question to «اسأل»; matching answers from the Qawl Fasl library appear under it as you type (↑ ↓ to choose).

## Files

| File | What |
|---|---|
| `TebyanMacApp.swift` | App entry, the single window, menu-bar commands |
| `MacShell.swift` | `ShellModel` (same contract as the iOS shell), the page script, the web view's slot |
| `MacWebHost.swift` | The web view: JS dialogs, file inputs, pop-ups, downloads, print, camera/microphone, load states |
| `MacNavigationPolicy.swift` | Where the main frame may go (Foundation only; tested in `apple/NativeTests`) |
| `MacWorkspace.swift` | Sidebar, toolbar, ask field and palette, opening / loading / no-connection states |

## How the page knows it is inside the app

The page asks one question (`src/lib/appleNativeShell.ts`: Capacitor, native, iOS). The Mac app answers it at document start, on تبيان's own host only, so the Mac gets exactly what Apple reviewed on iOS: email-and-password sign-in only (guideline 4.8; Google refuses embedded web views anyway), the native-screens bridge (`window.__nativeRequest`), and no purchase wording. No Capacitor plugin exists on the Mac, so every plugin lookup in the page takes its browser path. `window.print()` is routed to the Mac print panel.

## Shortcuts

⌘1…⌘9 sections · ⌘L / ⌘F ask field · ⌘K the page's quick search · ⌘[ ⌘] back / forward · ⌘R reload · ⌘+ ⌘- ⌘0 zoom · ⌘P print · ⇧⌘C copy link · ⇧⌘O open in browser · ⌘, account and settings · ⌃⌘S sidebar.

## Sandbox entitlements

Network client; user-selected files read-write (file inputs, the save panel for downloads); print; camera and microphone (the site's lab and AR tabs call `getUserMedia`; macOS asks the person first, and only تبيان's own pages may ask).

## Build (no signing)

```sh
xcodebuild -project apple/macos/TebyanMac.xcodeproj -scheme TebyanMac -destination 'platform=macOS' CODE_SIGNING_ALLOWED=NO build
cd apple/NativeTests && swift test
```

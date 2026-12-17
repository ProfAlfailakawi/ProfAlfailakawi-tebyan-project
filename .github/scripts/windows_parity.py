"""Evaluate Windows parity, including the documented Apple read-aloud exception."""
from pathlib import PurePosixPath

DOCS = {".md", ".png", ".jpg", ".jpeg", ".gif", ".svg", ".webp", ".icns", ".pdf"}
READ_ALOUD_FILES = {
    "apple/ios/App/Shared/TebyanBriefing.swift",
    "apple/NativeTests/Tests/NativeCoreTests/TebyanLiveStateTests.swift",
    "apple/LIVE_ACTIVITY.md",
    "apple/LiveActivityKit/Sources/LiveKitPatterns.swift",
    "apple/LiveActivityKit/Tests/LiveActivityKitTests/LiveKitPatternsTests.swift",
    "apple/LiveActivityKit/MANIFEST.sha256",
    ".github/workflows/windows-parity.yml",
    ".github/scripts/windows_parity.py",
    ".github/tests/test_windows_parity.py",
}


# Home Screen widgets have no Windows counterpart. Exactly the files of this widget change, with a written reason.
WIDGET_FILES = {
    "apple/NativeTests/Sources/TebyanLiveCard/TebyanManuscript.swift",
    "apple/NativeTests/Tests/NativeCoreTests/TebyanWidgetPlanTests.swift",
    "apple/NativeTests/Tests/TebyanLiveCardTests/TebyanWidgetGalleryTests.swift",
    "apple/ios/App/App.xcodeproj/project.pbxproj",
    "apple/ios/App/App/Screens/Logic/TebyanBriefingBuild.swift",
    "apple/ios/App/App/Screens/TebyanCompanion.swift",
    "apple/ios/App/Shared/TebyanBriefing.swift",
    "apple/ios/App/Shared/TebyanCardViews.swift",
    "apple/ios/App/Shared/TebyanManuscript.swift",
    "apple/ios/App/TebyanWidgets/TebyanWidgets.swift",
}
GUARD_FILES = {
    ".github/workflows/windows-parity.yml",
    ".github/scripts/windows_parity.py",
    ".github/tests/test_windows_parity.py",
}


def allowed(changed, body, author_association):
    native = [
        path for path in changed
        if path.startswith(("apple/", "android/", "google/", "play/"))
        and PurePosixPath(path).suffix.lower() not in DOCS
        and ".xcassets/" not in path
    ]
    windows = [
        path for path in changed
        if path.startswith("windows/") and PurePosixPath(path).suffix.lower() not in DOCS
    ]
    if not native or windows:
        return True
    widget = body.partition("## Windows exception")[2].split("\n## ", 1)[0]
    if (author_association == "OWNER" and "WidgetKit-only" in widget and len(widget.strip()) >= 60
            and all(p in WIDGET_FILES | GUARD_FILES or PurePosixPath(p).suffix.lower() in DOCS for p in changed)):
        return True
    # Only the native read-aloud Live Activity state and its tests qualify.
    # Require the owner to document why Windows has no corresponding surface.
    section = body.partition("## Windows parity exception")[2].split("\n## ", 1)[0]
    return (
        author_association == "OWNER"
        and set(changed) <= READ_ALOUD_FILES
        and "apple/ios/App/Shared/TebyanBriefing.swift" in native
        and "ActivityKit" in section
        and "Windows" in section
        and len(section.strip()) >= 100
    )

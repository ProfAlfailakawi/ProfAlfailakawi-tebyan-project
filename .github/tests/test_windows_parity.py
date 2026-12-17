import sys
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "scripts"))
from windows_parity import allowed

BODY = """## Windows parity exception
ActivityKit provides the iPhone Lock Screen and Dynamic Island read-aloud card.
Windows has no corresponding native Live Activity surface or read-aloud player.
"""


class WindowsParityTests(unittest.TestCase):
    def test_existing_rules(self):
        self.assertTrue(allowed(["apple/test.md"], "", "NONE"))
        self.assertTrue(allowed(["apple/a.swift", "windows/a.cs"], "", "NONE"))
        self.assertFalse(allowed(["apple/a.swift"], BODY, "OWNER"))

    def test_narrow_owner_exception(self):
        files = ["apple/ios/App/Shared/TebyanBriefing.swift"]
        self.assertTrue(allowed(files, BODY, "OWNER"))
        self.assertFalse(allowed(files, BODY, "CONTRIBUTOR"))
        self.assertFalse(allowed(files, "", "OWNER"))
        self.assertFalse(allowed(files + ["google/other.kt"], BODY, "OWNER"))
        self.assertFalse(allowed(files + ["server.ts"], BODY, "OWNER"))

    def test_widget_exception_is_scoped(self):
        body = "## Windows exception\nWidgetKit-only: Home Screen widgets have no counterpart in the Windows app at all."
        files = ["apple/ios/App/TebyanWidgets/TebyanWidgets.swift"]
        self.assertTrue(allowed(files, body, "OWNER"))
        self.assertFalse(allowed(files, body, "CONTRIBUTOR"))
        self.assertFalse(allowed(files, "", "OWNER"))
        self.assertFalse(allowed(files + ["apple/ios/App/App/NotPartOfThisChange.swift"], body, "OWNER"))


if __name__ == "__main__":
    unittest.main()

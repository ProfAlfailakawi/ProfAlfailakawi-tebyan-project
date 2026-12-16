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


if __name__ == "__main__":
    unittest.main()

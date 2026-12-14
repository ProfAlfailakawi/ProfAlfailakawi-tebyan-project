# Tebyan for Apple Watch

Tebyan's Watch companion is a quiet glance at the number of answers saved in the person's library. Its Arabic first interface uses
the app's lapis and gold palette, a single count, a clear update time, an open-on-iPhone handoff, a watch face complication, and a Smart
Stack card.

The iPhone sends only a fixed label, a count, and reading timestamps. The Watch has no login, session, network access, answer text,
question text, or personal record details. Its local reading is shared with complications through the device-only keychain group in
`WatchVault`. The handoff route is the fixed destination `mylibrary`.

Build the `TebyanWatch` scheme for `generic/platform=watchOS Simulator`. The shared data transfer and display rules live in
`apple/WatchKit`; run `node apple/WatchKit/verify.mjs` to check that copy against the family's source.

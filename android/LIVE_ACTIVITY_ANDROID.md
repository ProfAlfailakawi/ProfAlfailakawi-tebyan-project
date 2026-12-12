# Android audio notification — Tebyan

The Android shell currently has no native media notification. `LiveKit` is linked but creates no card and does not start playback. A useful audio card needs `MediaSession`, `MediaStyle`, background playback and controls that actually reach the player; those parts remain pending.

No lock-screen audio title is sent by this PR. No Android device or FCM delivery was tested. Rolling back this PR removes the unused shared module.

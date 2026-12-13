# Android audio notification — Tebyan

Status: implemented in PR #218; Android CI and real-device verification are pending.

## Surface and behavior

- The only eligible activity is audio playback of a generated quick answer in Qawl Fasl. The person requests the audio; the app does not start audio on its own.
- Android uses a low-importance ongoing `MediaStyle` notification backed by a platform `MediaSession` and a `mediaPlayback` foreground service.
- Controls: play/pause, seek back 15 seconds, seek forward 15 seconds, and sleep timer (15/30/60 minutes, end of this clip, off). There is no next clip in this player, so no Next action is shown.
- Playback remains owned by the existing WebView `<audio>` element. The service keeps a MediaSession and forwards controls to that element while the app process and WebView remain alive. Process death or WebView teardown stops control forwarding; this is not a durable native audio engine.
- On Android 13+, notification permission is requested only after the person chooses to play generated audio. Declining permission does not block playback; system visibility of the notification is then limited by Android.
- The feature does not use FCM. The previously existing LiveKit module remains a shared foundation; remote start/update/end through FCM is still not implemented for Tebyan.

## Lock-screen privacy

Private notification text and media-session metadata are fixed generic copy: “الصوت في تبيان” / “Tebyan audio”, plus playback state or a sleep timer. Public lock-screen version: “لديك تحديث” / “You have an update” and “الصوت في تبيان” / “Tebyan audio”. No question, answer, generated speech, account, or question identifier is sent to Android notification or media-session metadata. The bridge sends only fixed operation/source, duration, playback position, playback state, and language.

## Permissions and rollback

New manifest permissions: `POST_NOTIFICATIONS` (only for the user-requested media card), `FOREGROUND_SERVICE`, and `FOREGROUND_SERVICE_MEDIA_PLAYBACK` (to keep the active media session eligible for background playback on modern Android). The service and its action receiver are non-exported. Roll back by reverting PR #218 and restoring the prior app version; no server-side FCM switch is involved.

## Verification and limits

- `versionCode` 5 / `versionName` 1.0.4.
- Local `npm test`: 210 passed; `npm run lint`: passed. `tests/duo-widget-guard.cjs` could not run because the local Playwright WebKit executable is absent; no browser was installed. Android CI must pass lint, unit tests, debug APK, and release AAB before merge. No real Android device, lock-screen, AOD, Doze, process-death, notification-denial, or FCM-delivery test has been run for this change yet.
- No Android 16 promoted Live Update is requested: this is a media playback notification, and behavior is left to the system's media controls.
- The iPhone implementation uses the same user-started audio and generic content policy. The Qawl Fasl page adds invisible Android bridge hooks without changing layout; the local Duo widget guard was unavailable because the WebKit executable is missing (see above).

References checked 2026-12-13:

- [Background playback with MediaSessionService](https://developer.android.com/media/media3/session/background-playback)
- [Foreground service types: media playback](https://developer.android.com/develop/background-work/services/fgs/service-types)
- [Notification runtime permission](https://developer.android.com/develop/ui/views/notifications/notification-permission)

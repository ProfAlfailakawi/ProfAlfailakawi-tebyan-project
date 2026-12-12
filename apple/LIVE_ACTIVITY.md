# Live Activity: reading an answer aloud

Shared mechanics: `apple/LiveActivityKit/README.md` (copied from `ProfAlfailakawi/Order-New-2026`; change it there only).
This file says what Tebyan's card does.

## What it shows
The title «قول فصل», one line for the state, the time left, a progress track, the question's public category and «تبيان».

| State | Line | Time | Buttons (iOS 17+) |
|---|---|---|---|
| playing | يُقرأ الجواب | counts down by itself | إيقاف مؤقت، +15 ث، إخفاء |
| paused | القراءة متوقفة | frozen | تشغيل، +15 ث، إخفاء |
| finished | انتهى، اسأل سؤالاً جديداً | a check mark, never «0:00» | اسأل، إخفاء |
| stale (the app could not refresh it) | افتح التطبيق للمتابعة | a clock | افتح، إخفاء |

The Apple Watch Smart Stack and CarPlay get a designed small view (time left and the line). The Always-On display gets
quieter colours and a black ground. The whole card is one sentence to VoiceOver (state and time left; the category is never spoken). Text follows
Dynamic Type up to the first accessibility size, then the buttons become icons. The words and digits are laid out in the
card's own language on every region, with Latin digits.

Never shown: the question, the answer, any title, the question's id, anything of the person. A high-risk question carries
not even its category. The category is `privacySensitive`, so the system hides it while the phone is locked.

## When it starts, changes and ends
- Starts only when the person presses «استمع للجواب» on an answer and the audio is ready. Nothing starts by itself, and the
  buttons on the card steer a clip that is already loaded; none of them fetches or starts audio.
- Pause, resume and +15 s update the card in place. A paused card is dimmed by the system after 15 minutes and then reads «افتح التطبيق للمتابعة»; the app ends it after 15 minutes while its process runs, and in any case the next launch ends it (a timer cannot run while the app is suspended).
- The clip running to its end turns the card into «انتهى، اسأل سؤالاً جديداً» for 5 minutes (a final card is never ended
  again, so it keeps that time). The next clip removes it.
- Stopping, leaving the answer, a call or unplugged headphones, a failure, «إخفاء», a swipe, or switching Live Activities
  off in Settings end it. Hide and swipe cover that clip only; the next clip shows a card again.
- At launch every card that is still live is ended: nothing can be playing in a process that has just started (this runs
  from `didFinishLaunching`, so a link or Spotlight that plays a clip first is not cut).

## Why there is no server and no push
The player is `AVAudioPlayer` inside the app. Every change of this card (play, pause, skip, the end) happens on the device
at the moment the person acts, so a push could only arrive later than the app already knew. The system also forbids
starting an activity from the background, and there is nothing to start it for: no clip exists until the person asks for
one. So: no push-to-start, no update token sent anywhere (the kit's `registration` returns nil), no heartbeat, no
priority or relevance score, no alert, no wake route, no setup script, nothing in `server.ts` or `functions/`.
`tests/live-activity-tebyan.test.ts` pins this. The kit still hands the card a system update token; nobody sends it on.

## Audio in the background
The play/pause button also adopts `AudioPlaybackIntent` (iOS 17), the system's marker for an intent that plays audio. Skip and hide never start sound, so they stay plain `LiveActivityIntent`s. Whether it lets a Lock Screen press resume a suspended app has to be tried on a device; nothing here depends on it.

`UIBackgroundModes` now lists `audio`. Without it a clip stops as soon as the app leaves the screen, and the card's
buttons could not resume it from the Lock Screen. It is the only reason for the mode: the app plays a clip only when the
person presses the button. If App Review objects, remove the mode: the card then works while the app is open.

## Android
No Live Activity on Android, and nothing to mirror: «استمع للجواب» exists only in the Apple native screens
(`AnswerVoice`). The Android shell shows the website, whose own reading runs inside the WebView, where a media
notification needs a native service and a bridge from the page (foreground service of type media playback, its Play
declaration, a Capacitor plugin). That is a separate piece of work, deferred and listed in the PR.

## Tests
`cd apple/NativeTests && swift test` (state, modes, words, privacy keys, the contract fixture
`Tests/NativeCoreTests/tebyan-live-contract.json`), `cd apple/LiveActivityKit && swift test` and `node verify.mjs`,
`npm test` (`tests/live-activity-tebyan.test.ts`).

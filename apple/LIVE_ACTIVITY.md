# Live Activity: waiting for an answer, and reading it aloud

Shared mechanics: `apple/LiveActivityKit/README.md` (copied from `ProfAlfailakawi/Order-New-2026`; change it there only).
The calm charter and patterns are the kit's; this file says what Tebyan's card does and where it applies them.

One Live Activity for the person. Two kinds of moment can be that card (`TebyanCardKind`): `listen` (audio being made, then read,
paused, finished) and `answer` (an answer being made, then ready). If two happen together the better one is the card and the other is the
chip «و1 غيرها» / «+1 more». Order among live moments: playing, then waits, then a paused clip. A final state («الجواب جاهز», «انتهى…») never takes the card from a live moment and only becomes the card when nothing is live.

## Every string the Lock Screen and the island can show
| Mode | Title | Line | Time | Buttons (iOS 17+) |
|---|---|---|---|---|
| playing | قول فصل / Qawl Fasl | يُقرأ الجواب / The answer is being read | system countdown | إيقاف مؤقت, +15 ث, إخفاء |
| paused | same | القراءة متوقفة / Reading paused | frozen | تشغيل, +15 ث, إخفاء |
| finished | same | انتهى، اسأل سؤالاً جديداً / Finished. Ask a new question | none (one check mark) | اسأل, إخفاء |
| preparing audio | same | جارٍ تجهيز الصوت / Preparing the audio | system count-up | افتح, إخفاء |
| preparing answer | اسأل تبيان / Ask Tebyan | جارٍ تجهيز الجواب / Preparing your answer | system count-up | افتح, إخفاء |
| answer ready | اسأل تبيان / Ask Tebyan | الجواب جاهز / Your answer is ready | none | افتح, إخفاء |
| old | the mode's title | افتح التطبيق للمتابعة / Open the app to continue | none | افتح, إخفاء |

Also: detail line «السلوك · تبيان» (public category + app name; only for audio, never for an answer wait or a high-risk question; the
category is `privacySensitive`), «تبيان» otherwise, the chip, button accessibility labels, and one spoken sentence (never the category).
Never shown: the question, the answer, titles, ids, anything of the person. No button starts audio, pays or sends anything.

## When a card starts, changes and ends
- Every moment begins with the person's own action. Audio wait (up to 90 s) begins when the audio request starts (after consent); answer
  wait (up to 30 s) when the question is sent.
- A wait shows no card for its first 6 seconds, and shows one at once if the person leaves (the willResignActive observer says "inactive" itself, because `applicationState` still reads active inside it; nothing is ever requested once the app is in the background). A wait that ends in front of the
  screen, fails or is stopped removes its card. If the person had left, the answer card becomes «الجواب جاهز» for 5 minutes.
- «الجواب جاهز» ends as soon as the person is back in the app, and is dismissed at the next launch (its answer died with the process); other live cards are ended at launch.
- A paused clip ends after 15 minutes; a finished clip lingers 5 minutes. Hide, stop, swipe, call or Settings-off end it.
- A playing card past its expected end without an explicit completion becomes old and asks to open the app. The clock alone cannot confirm playback completed.
- Never a frozen 0:00: numbers are system timers; finished, ready and old cards show no number (this also fixes the simulator-found
  double check on the finished card: one mark per state).

## Calm charter as applied
No alert and no sound (nothing is decisive), so no quiet-hours or alert section; no standing card; «إخفاء» remembered per event
(`LiveHideMemory`, third hide asks once); one page «شاشة القفل» (the kit's `LiveScreenPage`: the real card, a main switch and the two kinds), reached from one row in «المزيد» and the sidebar
(no duplicate control; the Duo rail is untouched); the permission question asked once at the first worthy moment, never at launch, and
never to someone who already has cards; metrics are on-device counts only.

## Why there is no server and no push
Every change happens in the app at the moment the person acts or the request returns, and the system forbids background starts, so push
could only arrive later than the app already knew. No token is sent anywhere (`registration` returns nil); nothing in `server.ts` or
`functions/` (pinned by `tests/live-activity-tebyan.test.ts`). «Two devices» does not apply: the card belongs to the device in hand.

## Audio in the background
Play/pause adopts `AudioPlaybackIntent` (iOS 17); skip and hide are plain `LiveActivityIntent`s. `UIBackgroundModes` lists `audio`
only so a clip keeps playing off screen; remove it if App Review objects.

## Known limitations
- A card for a suspended app cannot change by itself (no server push is allowed): a wait that ends while the app is suspended stays until the next launch or foreground, then reads old or is removed.
- A brief inactive moment (pulling Control Center) during a wait shorter than 6 s can show the card and remove it on return; no debounce was added.
- The two one-time questions (stop after three hides; Live Activities off) that fall due while the app is away are shown when it becomes active (their asked flags are saved first, so they are never lost, only late).
- A refused `Activity.request` shows and counts nothing.

## Not built, and why
- Simulation session («الدور 4»), short quiz, plan progress: they run in the website in the web view, which is suspended with the app and
  cannot tell it; a truthful card needs server push, which is new infrastructure. Deferred.
- Supervisor bulk generation («12 من 40») and reports waiting: admin web page / admin queue needing push-to-start and tokens. Deferred
  (no new spending).
- Source count and sleep timer: no event to wait behind. Not built.
- Alerts and quiet hours: nothing is decisive. Section 8: nothing here depended on an owner decision. Android: deferred by the owner.

## Android
No Live Activity on Android and nothing to mirror: «استمع للجواب» exists only in the Apple native screens. Deferred (phase 11).

## Tests
`cd apple/NativeTests && swift test` (state, contract fixture `Tests/NativeCoreTests/tebyan-live-contract.json`, `TebyanLiveCardTests`:
calm rules and the section 10 scenarios with real UserDefaults keys, gallery smoke test), `cd apple/LiveActivityKit && swift test`,
`node apple/LiveActivityKit/verify.mjs`, `npm test`. Gallery: `LIVE_GALLERY_DIR=<scratch> ~/.appstoreconnect/rel/heavy.sh swift test
--filter TebyanGalleryTests` (never commit the pictures).

## Not verified
Nothing ran on a device or simulator; the card was compiled (App and widget for the iOS Simulator, and the Mac app) and drawn on the Mac with
`ImageRenderer`. Unverified: whether the system lets the app request a card while becoming inactive; how long iOS keeps the app alive to
receive an answer after the phone locks (a suspended app cannot turn the wait into «الجواب جاهز»; the card then goes stale and reads
«افتح التطبيق للمتابعة»); `AudioPlaybackIntent` resuming a suspended app; the real island chrome, tint and clear styles; whether the Ask
screen keeps its answer when the app returns from the background.

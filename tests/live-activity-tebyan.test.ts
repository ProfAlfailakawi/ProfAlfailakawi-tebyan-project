import { strict as assert } from 'node:assert';
import { readFileSync, existsSync } from 'node:fs';
import { test } from 'node:test';

import { manifestOf } from '../apple/LiveActivityKit/verify.mjs';

/*
 * The read-aloud Live Activity (apple/LIVE_ACTIVITY.md). The card lives on the device: the player is in the app, so there is no
 * server code, no wake route and no token store for it. These checks pin that, what the card may carry, and that
 * apple/LiveActivityKit has not drifted from its source (ProfAlfailakawi/Order-New-2026).
 */
const read = (p: string) => readFileSync(p, 'utf8');
const contract = JSON.parse(read('apple/NativeTests/Tests/NativeCoreTests/tebyan-live-contract.json'));

test('the kit matches its manifest and names no app', () => {
  assert.equal(manifestOf('apple/LiveActivityKit'), read('apple/LiveActivityKit/MANIFEST.sha256'));
  for (const line of read('apple/LiveActivityKit/MANIFEST.sha256').trim().split('\n')) {
    const file = line.split('  ')[1];
    if (!file.endsWith('.swift')) continue;
    assert.doesNotMatch(read(`apple/LiveActivityKit/${file}`), /Order(Live|Palette|Link|Config|Native)|alturath|Tebyan/, file);
  }
});

test('the card carries only the allow-listed keys, none of them the question or the person', () => {
  const source = read('apple/ios/App/Shared/TebyanBriefing.swift');
  const struct = source.slice(source.indexOf('struct TebyanListenState'), source.indexOf('/// The category is shown only'));
  const declared = [...struct.matchAll(/^\s{4}var (\w+): /gm)].map((m) => m[1]).sort();
  assert.deepEqual(declared, [...contract.allowedKeys].sort());
  for (const key of contract.forbiddenKeys) assert.ok(!declared.includes(key), key);
  for (const name of ['playing', 'paused', 'finished', 'preparingAudio', 'preparingAnswer', 'answerReady', 'playingWithChip']) {
    for (const key of Object.keys(contract[name])) assert.ok(contract.allowedKeys.includes(key), `${name}.${key}`);
  }
});

test('the Lock Screen views draw nothing but the card state, and mark the category privacy-sensitive', () => {
  const widget = read('apple/ios/App/TebyanWidgets/TebyanWidgets.swift');
  const live = widget.slice(widget.indexOf('// MARK: - Live Activity: an answer being prepared, read aloud and ready'));
  const views = read('apple/ios/App/Shared/TebyanCardViews.swift');
  assert.ok(live.length > 500, 'the widget still holds the card');
  for (const text of [live, views]) {
    assert.doesNotMatch(text, /\.question\b|QawlQuestion|\.summary\b|\.answerText/);
    assert.doesNotMatch(text, /"0:00"|clock\(0\)/, 'a finished, ready or stale card is a mark, never a frozen 0:00');
  }
  assert.match(views, /privacySensitive\(\)/);
  assert.match(live, /isLuminanceReduced/);
  assert.match(live, /context\.isStale/);
  assert.match(live, /liveSmallFamily\(\)/);
  assert.match(live, /liveSpoken\(/);
  assert.doesNotMatch(live, /Text\([^\n]*\.font\(\.system\(size:/, 'text follows Dynamic Type, not fixed point sizes');
  // One mark per state: a finished card is not a check beside a second check (the simulator-found double check).
  assert.match(views, /case \.finished, \.stale, \.answerReady:\s*EmptyView\(\)/);
});

test('the controller never swallows a failed request and keeps no server path', () => {
  const ctl = read('apple/ios/App/App/Screens/TebyanLiveController.swift');
  assert.doesNotMatch(ctl, /try\?\s+(await\s+)?Activity\.request/);
  assert.match(ctl, /registration\(.*\) -> \[String: String\]\? \{ nil \}/);
  assert.match(ctl, /TebyanLiveHub\.decide\(/, 'one card, picked by the calm rules (hide memory, switches, lifetime)');
  assert.match(ctl, /calm\.hidden\(eventKey:/);
  const facade = read('apple/ios/App/App/Screens/AnswerExtras.swift');
  assert.doesNotMatch(facade, /try\?\s+Activity\.request/);
  // The card is cleaned at launch from didFinishLaunching, not by the first library load (a link can play a clip before it).
  assert.match(read('apple/ios/App/App/AppDelegate.swift'), /TebyanLive\.shared\.launch\(\)/);
  assert.doesNotMatch(read('apple/ios/App/App/Screens/TebyanCompanion.swift'), /TebyanLive/);
});

test('there is no server side to the card: no live-activity route or token store', () => {
  for (const file of ['server.ts', 'functions/index.js']) {
    assert.doesNotMatch(read(file), /live-activity|liveActivit|LiveActivit|pushToStart/i, file);
  }
  assert.ok(!existsSync('scripts/setup-live-activity-events.sh'));
});

test('the buttons steer a clip and never start one; audio mode is declared for the Lock Screen controls', () => {
  const intents = read('apple/ios/App/Shared/TebyanAskIntent.swift');
  assert.match(intents, /struct ToggleTebyanLiveActivityIntent: AudioPlaybackIntent, LiveActivityIntent/);
  assert.doesNotMatch(intents, /struct (Skip|Hide)TebyanLiveActivityIntent: AudioPlaybackIntent/, 'only the button that can start sound adopts it');
  assert.match(intents, /struct SkipTebyanLiveActivityIntent: LiveActivityIntent/);
  assert.match(intents, /struct HideTebyanLiveActivityIntent: LiveActivityIntent/);
  const voice = read('apple/ios/App/App/Screens/AnswerExtras.swift');
  const toggle = voice.slice(voice.indexOf('func liveTogglePause() {'), voice.indexOf('func pause()'));
  assert.doesNotMatch(toggle, /toggle\(questionID|task = Task|api\.send/, 'a button must not fetch or start audio');
  assert.doesNotMatch(voice, /AVSpeechSynthesizer/);
  assert.match(read('apple/ios/App/App/Info.plist'), /<string>audio<\/string>/);
});

test('the waits start when the request starts, never while the consent sheet is open, and every end path ends the wait', () => {
  const voice = read('apple/ios/App/App/Screens/AnswerExtras.swift');
  const press = voice.slice(voice.indexOf('func toggle(questionID'), voice.indexOf('private func play('));
  assert.ok(press.indexOf('prepareAudio(') > press.indexOf('gate.ensure()'), 'the audio wait begins after the consent');
  assert.ok(press.indexOf('prepareAudio(') < press.indexOf('/native/qawl/audio'));
  assert.ok((press.match(/endPreparation\(\)/g) ?? []).length >= 3, 'cancel, failure and a bad clip each end the wait');
  assert.match(voice, /if phase == \.preparing \{ TebyanLive\.shared\.endPreparation\(\) \}/, 'a stop during the wait ends it');
  const ask = read('apple/ios/App/App/Screens/AskScreen.swift');
  assert.match(ask, /TebyanLive\.shared\.answerStarted\(\)[\s\S]{0,200}defer \{ TebyanLive\.shared\.answerEnded\(success: delivered\) \}/);
  assert.doesNotMatch(ask, /timeout: \d+, as: TOracleAnswer/, 'the request itself is unchanged');
  // The question and the answer never reach the card: nothing from the ask flow is passed to it.
  assert.doesNotMatch(ask.slice(ask.indexOf('TebyanLive.shared.answerStarted')), /answerStarted\([^)]+\)/);
});

test('the new files are in the targets that use them, the kit is untouched, and the settings page has one entry', () => {
  const pbx = read('apple/ios/App/App.xcodeproj/project.pbxproj');
  for (const f of ['TebyanLiveCalm.swift', 'TebyanCalmStore.swift', 'LiveKitCalm.swift', 'LiveKitCalmState.swift', 'LiveKitControlCenter.swift']) {
    assert.match(pbx, new RegExp(`${f.replace('.', '\\.')} in Sources`), f);
  }
  const widgetsPhase = pbx.slice(pbx.indexOf('83E81EB57D753719BD20CC83 /* Sources */ = {'), pbx.indexOf('F8C9D3632EB0080C4EF9A49A /* Sources */ = {'));
  assert.match(widgetsPhase, /TebyanCardViews\.swift in Sources/);
  assert.match(pbx, /LiveKitScreenPage\.swift in Sources/);
  // One entry: the «شاشة القفل» row of the shell (More and sidebar); no screen keeps the old row.
  const screens = ['AskScreen', 'QawlScreens', 'QawlDetail', 'LibraryScreen', 'ServicesScreen', 'TebyanNative'];
  for (const n of screens) assert.doesNotMatch(read(`apple/ios/App/App/Screens/${n}.swift`), /TebyanCardsRow|LiveScreenPage\(/, n);
  const shell = read('apple/ios/App/App/NativeShell.swift');
  assert.match(shell, /TebyanCardsScreen\(\)/, 'the shell mounts the page');
  const page = read('apple/ios/App/App/Screens/TebyanCalmStore.swift');
  assert.match(page, /LiveScreenPage\(/);
  assert.doesNotMatch(page, /quietEnabled|fallbackEnabled|alertBinding/, 'no dead alert, quiet-hours or fallback switch');
});

test('leaving the app asks for the card itself, and the questions that fell due while away are shown on return', () => {
  const ctl = read('apple/ios/App/App/Screens/TebyanLiveController.swift');
  const resign = ctl.slice(ctl.indexOf('willResignActiveNotification'), ctl.indexOf('didBecomeActiveNotification'));
  assert.match(resign, /resigned = true; self\?\.apply\(forceInactive: true\)/, 'the resign observer says inactive itself');
  assert.doesNotMatch(resign, /applicationState/, 'applicationState still reads active inside willResignActive');
  assert.match(ctl, /TebyanAppPresence\.inactive\(resigned: resigned, forced: forceInactive/);
  assert.doesNotMatch(ctl, /didEnterBackgroundNotification/, 'a card is never requested from the background');
  const active = ctl.slice(ctl.indexOf('private func becameActive()'), ctl.indexOf('// MARK: A clip'));
  assert.match(active, /TebyanCalmStore\.shared\.presentNext\(\)/, 'the one-time questions are flushed on activation');
  assert.match(active, /\.answerReady/, 'the ready card ends when the person is back');
  // A refused request is neither displayed nor counted.
  const req = ctl.slice(ctl.indexOf('coordinator.request('), ctl.indexOf('counted.insert'));
  assert.match(req, /guard !live\(\)\.isEmpty/);
});

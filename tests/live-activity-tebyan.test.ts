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
  for (const name of ['playing', 'paused', 'finished']) {
    for (const key of Object.keys(contract[name])) assert.ok(contract.allowedKeys.includes(key), `${name}.${key}`);
  }
});

test('the Lock Screen views draw nothing but the card state, and mark the category privacy-sensitive', () => {
  const widget = read('apple/ios/App/TebyanWidgets/TebyanWidgets.swift');
  const live = widget.slice(widget.indexOf('// MARK: - Live Activity: an answer being read aloud'));
  assert.doesNotMatch(live, /\.question\b|QawlQuestion|\.summary\b|\.answerText/);
  assert.doesNotMatch(live, /"0:00"|clock\(0\)/, 'a finished or stale card is a mark, never a frozen 0:00');
  assert.match(live, /privacySensitive\(\)/);
  assert.match(live, /isLuminanceReduced/);
  assert.match(live, /context\.isStale/);
  assert.match(live, /liveSmallFamily\(\)/);
  assert.match(live, /liveSpoken\(/);
  assert.doesNotMatch(live, /Text\([^\n]*\.font\(\.system\(size:/, 'text follows Dynamic Type, not fixed point sizes');
});

test('the controller never swallows a failed request and keeps no server path', () => {
  const ctl = read('apple/ios/App/App/Screens/TebyanLiveController.swift');
  assert.doesNotMatch(ctl, /try\?\s+(await\s+)?Activity\.request/);
  assert.match(ctl, /registration\(.*\) -> \[String: String\]\? \{ nil \}/);
  assert.match(ctl, /guard !hidden/);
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

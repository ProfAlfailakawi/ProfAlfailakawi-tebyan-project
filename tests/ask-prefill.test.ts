import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { ASK_MODE_MARK, ASK_PREFILL_MARK, readAskMode, readAskPrefill } from '../src/lib/askPrefill.ts';

test('a prefill is recognised and stripped; any other context is untouched', () => {
  assert.deepEqual(readAskPrefill('[PREFILL]ما معنى الصبر؟'), { text: 'ما معنى الصبر؟', prefillOnly: true });
  assert.deepEqual(readAskPrefill('سؤال من قول فصل'), { text: 'سؤال من قول فصل', prefillOnly: false });
  assert.deepEqual(readAskPrefill(undefined), { text: '', prefillOnly: false });
});

test('the mark matches the Mac app (TAskHandoff.prefillMark)', () => {
  const swift = readFileSync(new URL('../apple/ios/App/App/Screens/Logic/TebyanLogic.swift', import.meta.url), 'utf8');
  assert.ok(swift.includes(`static let prefillMark = "${ASK_PREFILL_MARK}"`));
});

test('a prefill never runs on its own: OracleTab only auto-runs when autoRun, the door passes !prefillOnly', () => {
  const door = readFileSync(new URL('../src/components/doors/AskTebyanDoor.tsx', import.meta.url), 'utf8');
  assert.match(door, /<OracleTab \{\.\.\.common\} initialValue=\{seed \|\| undefined\} autoRun=\{!prefillOnly\} \/>/);
  assert.match(door, /autoRun: !prefillOnly/);
  const oracle = readFileSync(new URL('../src/components/tabs/OracleTab.tsx', import.meta.url), 'utf8');
  assert.match(oracle, /if \(autoRun\) setTimeout\(/);
});

test('the native style picker: a mode mark opens the door on that style and is stripped', () => {
  assert.deepEqual(readAskMode('[MODE:story][PREFILL]قصة عن الصبر'), { mode: 'story', rest: '[PREFILL]قصة عن الصبر' });
  assert.deepEqual(readAskMode('[PREFILL]سؤال'), { rest: '[PREFILL]سؤال' });
  assert.deepEqual(readAskMode('[MODE:Bad-1]x'), { rest: '[MODE:Bad-1]x' });
  assert.deepEqual(readAskMode(undefined), { rest: undefined });
  const swift = readFileSync(new URL('../apple/ios/App/App/Screens/Logic/TebyanLogic.swift', import.meta.url), 'utf8');
  assert.ok(swift.includes(`static let modeMark = "${ASK_MODE_MARK}"`));
});

test('a prefilled style never asks the AI on its own: each auto-running tab waits for autoRun', () => {
  for (const [file, guard] of [
    ['ConceptsTab', /if \(autoRun\) handleSimplify\(/],
    ['MindMapTab', /if \(autoRun\) handleGenerate\(/],
    ['TruthManuscriptTab', /if \(!autoRun\) return;/],
  ] as const) {
    const src = readFileSync(new URL(`../src/components/tabs/${file}.tsx`, import.meta.url), 'utf8');
    assert.match(src, guard, file);
  }
});

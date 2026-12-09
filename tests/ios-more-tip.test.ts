import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';

// The «المزيد» hint is an inline row of the More list only: never an overlay on a tab (home stays a clean search page).
const shell = readFileSync(new URL('../apple/ios/App/App/NativeShell.swift', import.meta.url), 'utf8');

test('no tip overlays a tab page', () => {
  assert.doesNotMatch(shell, /AppQuickAccessTipModifier/);
  assert.doesNotMatch(shell, /overlay\(alignment: \.bottom\) \{\s*TipView/);
});

test('the tip is the first row of the More list, shown once', () => {
  assert.match(shell, /List \{\s*AppQuickAccessTipRow\(english: native\.english\)/);
  assert.match(shell, /Tips\.MaxDisplayCount\(1\)/);
});

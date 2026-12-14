import { strict as assert } from 'node:assert';
import { readFileSync } from 'node:fs';
import { test } from 'node:test';

// The native shell (DuoRail.attributeScript) sets data-duo-rail="1" when a web tab on iPhone Duo closed starts
// below the rail bar; the page must then drop its own top inset, and change nothing without the attribute.
const css = readFileSync(new URL('../src/index.css', import.meta.url), 'utf8');
const signature = readFileSync(new URL('../src/design/signature.css', import.meta.url), 'utf8');

test('data-duo-rail="1" zeroes the page top inset, after the native-regions rule', () => {
  const rail = css.indexOf('html[data-duo-rail="1"] { --tb-safe-top: 0px; }');
  const regions = css.indexOf('html[data-duo-native-regions="true"] {');
  assert.ok(rail > 0, 'the data-duo-rail rule is missing');
  assert.ok(regions > 0 && rail > regions, 'the rail rule must follow the native-regions rule to win');
});

test('the attribute is used for nothing else', () => {
  assert.equal(css.match(/data-duo-rail/g)?.length, 2); // the rule and its comment
});

test('the custom Duo navigation is hidden when the native shell already supplies the tabs', () => {
  assert.match(signature, /html\[data-native-shell\]\[data-device="duo"\] \.duo-dock\s*\{display:none!important\}/);
});

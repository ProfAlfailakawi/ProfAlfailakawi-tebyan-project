import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';

const src = fs.readFileSync('src/components/SmartGateway.tsx', 'utf8');
const css = fs.readFileSync('src/index.css', 'utf8') + fs.readFileSync('src/design/signature.css', 'utf8');
const only = (needle: string) => {
  const at = src.indexOf(needle);
  assert.ok(at > 0, `${needle} is missing`);
  assert.equal(src.indexOf(needle, at + 1), -1, `${needle} is shown twice`);
  return at;
};

test('home: the question box comes before today’s door and tomorrow’s question', () => {
  const box = only('"tour-search-input tebyan-gateway-ring');
  const form = src.indexOf('</form>', box);
  for (const card of ['"بابك اليوم: "', '"وقفنا عند:"', '"سؤال الغد"']) {
    assert.ok(only(card) > form, `${card} must follow the question form`);
  }
  assert.ok(only('"مثال: "') > src.indexOf('"سؤال الغد"'), 'examples stay last');
});

test('home: layouts that show the question box alone still hide the cards after the move', () => {
  assert.doesNotMatch(css, /form \+ \.tebyan-home-suggestions/);
  assert.match(css, /html\[data-device="duo"\] \.tebyan-home-search-ready :is\(\.tebyan-home-hero, \.tb-today, form ~ \.tebyan-home-suggestions\)/);
  assert.equal((css.match(/\.tebyan-home-search-ready \.tebyan-home-tomorrow/g) || []).length, 2);
});

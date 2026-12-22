import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import test from "node:test";

const read = (path: string) => readFileSync(new URL(`../${path}`, import.meta.url), "utf8");
const css = read("src/styles/refine.css");

test("the stage strip has its night colours on every page", () => {
  assert.match(css, /html\.theme-dark main \{\s*--dna-canvas:/);
  assert.doesNotMatch(css, /tebyan-route-qawlfasl \{\s*--dna-canvas:/);
});

test("rose buttons colour their own text at night, not only their children", () => {
  assert.match(css, /:is\(\[class\*="bg-rose-50"\], \[class\*="bg-red-50"\]\) \{ color: #fda4af !important; \}/);
});

test("the chosen lab option keeps a readable description", () => {
  assert.match(css, /\[aria-pressed="true"\][^{]*\[class\*="text-white\/"\] \{ color: #c9d3ef !important; \}/);
});

test("no colour class carries a stray digit after its bracket", () => {
  assert.doesNotMatch(read("src/components/tabs/RippleEffectTab.tsx"), /\)\]0[ "]/);
});

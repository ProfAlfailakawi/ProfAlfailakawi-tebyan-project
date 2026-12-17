import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import test from "node:test";

const app = readFileSync(new URL("../src/App.tsx", import.meta.url), "utf8");

test("a protected destination chosen before the session is restored is opened once it is", () => {
  assert.match(app, /awaitingAccountRef\.current =\s*!allowed && !authReady \?/);
  assert.match(
    app,
    /if \(!authReady \|\| !waiting\) return;\s*awaitingAccountRef\.current = null;[\s\S]{0,200}handleTabChange\(waiting\.tab/,
  );
});

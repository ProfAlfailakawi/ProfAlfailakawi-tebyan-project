import { test } from "node:test";
import assert from "node:assert/strict";
import { dayIndex, pickTodayDoor, TODAY_DOORS } from "../src/lib/todayDoor";

test("same local day gives the same door", () => {
  const all = [...TODAY_DOORS];
  assert.equal(pickTodayDoor(new Date(2026, 11, 9, 0, 5), all), pickTodayDoor(new Date(2026, 11, 9, 23, 55), all));
});

test("consecutive days rotate through the pool", () => {
  const all = [...TODAY_DOORS];
  assert.notEqual(pickTodayDoor(new Date(2026, 11, 9), all), pickTodayDoor(new Date(2026, 11, 10), all));
  assert.equal(dayIndex(new Date(2026, 0, 1)), 1);
});

test("only doors that exist are suggested", () => {
  assert.equal(pickTodayDoor(new Date(2026, 11, 9), ["ask"]), "ask");
  assert.equal(pickTodayDoor(new Date(2026, 11, 9), []), null);
});

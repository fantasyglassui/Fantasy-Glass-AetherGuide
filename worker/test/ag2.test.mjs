// AG2 in JavaScript (src/ag2.js) against the add-on's own Lua code.
// ag2_cases.txt is made by the add-on's RouteCodec.lua (run from the repo root):
//   lua5.1 worker/test/ag2_cases.lua > worker/test/ag2_cases.txt
// Run: node --test test/*.test.mjs
import test from "node:test";
import assert from "node:assert/strict";
import fs from "node:fs";
import { g17, parseGuide, exportGuide, validateGuide, decodeValue, encodeValue } from "../src/ag2.js";

const lines = fs.readFileSync(new URL("./ag2_cases.txt", import.meta.url), "utf8").split("\n").filter(Boolean);
const routes = lines.filter((l) => l.startsWith("AG2:"));
const nums = lines.filter((l) => l.startsWith("NUM ")).map((l) => l.slice(4));

test("numbers are written the way Lua's %.17g writes them", () => {
  const values = [0, 1, -1, 0.1, 1 / 3, 2 / 3, 48.17, 1e-05, 0.0001, 123456789012345678, 1e17, 1e16, 9007199254740993, -2.5e-7, 33.333333333333336, 99.999999];
  assert.equal(values.length, nums.length);
  values.forEach((v, i) => assert.equal(g17(v), nums[i], `g17(${v})`));
});

test("every route the add-on writes is read and written back byte for byte", () => {
  assert.ok(routes.length >= 4, "the starter routes and the tricky guide are in the cases");
  for (const r of routes) {
    const g = parseGuide(r);
    assert.ok(g.steps.length > 0);
    assert.equal(exportGuide(g), r, `round trip of ${g.id}`);
  }
});

test("the tricky guide keeps unicode, tabs, percent signs, floats and nested tables", () => {
  const g = parseGuide(routes.find((r) => r.includes("test_tricky")));
  assert.equal(g.title, "Ünïcode 100% — test\tline");
  assert.equal(g.steps[0].note, "Talk to Marshal McBride  (two spaces)");
  assert.deepEqual(g.steps[1].class, ["WARRIOR", "PALADIN"]);
  assert.deepEqual(g.steps[1].pre, [5, 6]);
  assert.equal(g.steps[2].x, 1e-05);
  assert.equal(g.steps[3].rep.factionId, 72);
  assert.deepEqual(g.steps[3].rewardByClass, { MAGE: 1, WARRIOR: 2 });
});

test("broken or tampered routes are refused with the add-on's message", () => {
  const r = routes[0];
  assert.throws(() => parseGuide("AG1:whatever"), /start with AG2/);
  assert.throws(() => parseGuide(r.replace(/^AG2:(\w{8})/, "AG2:00000000")), /checksum/);
  const body = r.split(":").slice(2).join(":");
  assert.throws(() => decodeValue(body + "x"), /Trailing/);
  assert.throws(() => decodeValue("s99:short"), /Truncated/);
  assert.throws(() => decodeValue("q"), /Unknown route token/);
  assert.throws(() => decodeValue("m2:s1:as1:bs1:as1:c"), /Duplicate key/);
  let deep = "s1:x"; for (let i = 0; i < 30; i++) deep = "m1:s1:k" + deep;
  assert.throws(() => decodeValue(deep), /complexity/);
});

test("the checks match the add-on's", () => {
  const ok = { id: "my_route", title: "My route", faction: "Alliance", minLevel: 10, maxLevel: 20,
    steps: [{ action: "ACCEPT", questId: 12, zoneMapId: 1436, x: 52, y: 47, note: "Hi" }] };
  assert.equal(validateGuide(structuredClone(ok)).id, "my_route");
  const bad = (patch, re) => assert.throws(() => validateGuide({ ...structuredClone(ok), ...patch }), re);
  bad({ id: "" }, /guide ID/);
  bad({ id: "a|b" }, /guide ID/);
  bad({ faction: "Scourge" }, /faction/);
  bad({ minLevel: 30, maxLevel: 20 }, /maximum level/);
  bad({ steps: [] }, /step array/);
  bad({ steps: [{ action: "DANCE", zoneMapId: 1, x: 1, y: 1 }] }, /Step 1: invalid action/);
  bad({ steps: [{ action: "ACCEPT", zoneMapId: 1436, x: 52, y: 47 }] }, /Step 1: invalid quest ID/);
  bad({ steps: [{ action: "TRAVEL", zoneMapId: 1436, x: 120, y: 47 }] }, /Step 1: invalid map or coordinates/);
  bad({ steps: [{ action: "GRIND", zoneMapId: 1436, x: 5, y: 5 }] }, /GRIND requires level/);
  bad({ steps: [ok.steps[0], { action: "TRAVEL", zoneMapId: 1436, x: 5, y: 5, choice: "nope" }] }, /Step 2: invalid choice/);
  assert.match(exportGuide(structuredClone(ok)), /^AG2:[0-9a-f]{8}:m/);
});

test("encoding is deterministic: keys in Lua's order whatever order they were set in", () => {
  const a = encodeValue({ b: 1, a: 2, steps: [1, 2] });
  const b = encodeValue({ steps: [1, 2], a: 2, b: 1 });
  assert.deepEqual(a, b);
});

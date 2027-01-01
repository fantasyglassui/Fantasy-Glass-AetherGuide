// Copied from worker/src/ag2.js by site-src/studio/build.py. Edit that file, not this one.
// AG2 route strings in JavaScript: the same format, checksum and checks as the
// add-on's RouteCodec.lua, so the website and the download service can read,
// check and write routes the add-on accepts. Kept byte-for-byte compatible:
// worker/test/ag2.test.mjs compares it with the Lua code.
//
// One copy, two users: the download service imports this file, and the website
// uses site/ag2.js, which site-src/studio/build.py copies from here.
//
// Values: a Lua table with keys 1..n is an Array; any other table is a plain
// object with string keys. Strings, finite numbers and booleans as usual.

const MAX_BYTES = 8 * 1024 * 1024, MAX_NODES = 400000, MAX_DEPTH = 24;
const enc = new TextEncoder(), dec = new TextDecoder("utf-8", { fatal: false });

const finite = (n) => typeof n === "number" && Number.isFinite(n);
const isInt = (v, lo, hi) => finite(v) && Number.isInteger(v) && v >= lo && v <= hi;

// Lua's ("%.17g"):format(n): 17 significant digits, trailing zeros dropped,
// exponent form when the exponent is below -4 or 17 and above.
export function g17(n) {
  if (n === 0) return Object.is(n, -0) ? "-0" : "0";
  const [m, xs] = n.toExponential(16).split("e");
  const x = parseInt(xs, 10);
  const trim = (t) => (t.includes(".") ? t.replace(/0+$/, "").replace(/\.$/, "") : t);
  if (x < -4 || x >= 17) return `${trim(m)}e${x < 0 ? "-" : "+"}${String(Math.abs(x)).padStart(2, "0")}`;
  return trim(n.toFixed(Math.max(0, 16 - x)));
}

function escapeBytes(bytes) {
  const out = [];
  for (const b of bytes) {
    if (b <= 32 || b === 37 || b === 127) {
      const h = b.toString(16).toUpperCase().padStart(2, "0");
      out.push(37, h.charCodeAt(0), h.charCodeAt(1));
    } else out.push(b);
  }
  return out;
}

function luaKeyOrder(a, b) {
  const ta = typeof a === "number" ? "number" : "string", tb = typeof b === "number" ? "number" : "string";
  if (ta !== tb) return ta < tb ? -1 : 1;
  if (ta === "number") return a - b;
  const ba = enc.encode(a), bb = enc.encode(b);         // Lua compares bytes
  for (let i = 0; i < Math.min(ba.length, bb.length); i++) if (ba[i] !== bb[i]) return ba[i] - bb[i];
  return ba.length - bb.length;
}

export function encodeValue(value) {
  const out = [];
  let nodes = 0;
  const seen = new Set();
  const pushAscii = (s) => { for (let i = 0; i < s.length; i++) out.push(s.charCodeAt(i)); };
  function put(v, d) {
    nodes++;
    if (nodes > MAX_NODES || d > MAX_DEPTH) throw new Error("Route complexity limit");
    if (typeof v === "string") {
      const b = escapeBytes(enc.encode(v));
      pushAscii(`s${b.length}:`); for (const x of b) out.push(x);
    } else if (typeof v === "number") {
      if (!finite(v)) throw new Error("Nonfinite number");
      const s = g17(v); pushAscii(`n${s.length}:${s}`);
    } else if (typeof v === "boolean") pushAscii(v ? "t" : "f");
    else if (v && typeof v === "object") {
      if (seen.has(v)) throw new Error("Cyclic route data");
      seen.add(v);
      let entries;
      if (Array.isArray(v)) entries = v.map((x, i) => [i + 1, x]).filter(([, x]) => x !== undefined && x !== null);
      else entries = Object.keys(v).filter((k) => v[k] !== undefined && v[k] !== null).map((k) => [k, v[k]]);
      entries.sort((a, b) => luaKeyOrder(a[0], b[0]));
      pushAscii(`m${entries.length}:`);
      for (const [k, x] of entries) { put(k, d + 1); put(x, d + 1); }
      seen.delete(v);
    } else throw new Error("Unsupported route value: " + typeof v);
  }
  put(value, 0);
  if (out.length > MAX_BYTES) throw new Error("Route too large");
  return Uint8Array.from(out);
}

export function decodeValue(body) {
  if (typeof body === "string") body = enc.encode(body);
  if (body.length > MAX_BYTES) throw new Error("Route too large");
  let pos = 0, nodes = 0;
  const ch = (i) => String.fromCharCode(body[i]);
  function length() {
    let stop = pos;
    while (stop < body.length && body[stop] !== 58) stop++;
    if (stop >= body.length || stop - pos > 9) throw new Error("Invalid length");
    const digits = dec.decode(body.subarray(pos, stop));
    if (!/^\d+$/.test(digits)) throw new Error("Invalid length");
    pos = stop + 1; return parseInt(digits, 10);
  }
  function get(d) {
    nodes++;
    if (nodes > MAX_NODES || d > MAX_DEPTH) throw new Error("Route complexity limit");
    const tag = ch(pos); pos++;
    if (tag === "t") return true;
    if (tag === "f") return false;
    if (tag === "s" || tag === "n") {
      const n = length();
      if (n > body.length - pos) throw new Error("Truncated route");
      const raw = body.subarray(pos, pos + n); pos += n;
      if (tag === "n") {
        const s = dec.decode(raw);
        if (!/^[-+]?(\d+\.?\d*|\.\d+)([eE][-+]?\d+)?$/.test(s.trim())) throw new Error("Invalid number");
        const v = Number(s); if (!finite(v)) throw new Error("Invalid number"); return v;
      }
      const bytes = [];
      for (let i = 0; i < raw.length; i++) {
        if (raw[i] === 37 && i + 2 < raw.length + 0 && /^[0-9A-Fa-f]{2}$/.test(String.fromCharCode(raw[i + 1] || 0, raw[i + 2] || 0))) {
          bytes.push(parseInt(String.fromCharCode(raw[i + 1], raw[i + 2]), 16)); i += 2;
        } else bytes.push(raw[i]);
      }
      return dec.decode(Uint8Array.from(bytes));
    }
    if (tag === "m") {
      const n = length();
      if (n > MAX_NODES) throw new Error("Too many fields");
      const pairs = [], keys = new Set();
      for (let i = 0; i < n; i++) {
        const k = get(d + 1);
        if (!(typeof k === "string" || finite(k))) throw new Error("Invalid key");
        const id = typeof k + ":" + k;
        if (keys.has(id)) throw new Error("Duplicate key");
        keys.add(id); pairs.push([k, get(d + 1)]);
      }
      const nums = pairs.filter(([k]) => typeof k === "number");
      if (nums.length === pairs.length && pairs.length > 0) {
        const sorted = nums.map(([k]) => k).sort((a, b) => a - b);
        if (sorted.every((k, i) => k === i + 1)) {
          const arr = new Array(pairs.length);
          for (const [k, v] of pairs) arr[k - 1] = v;
          return arr;
        }
      }
      const obj = {};
      for (const [k, v] of pairs) obj[String(k)] = v;
      if (pairs.length === 0) return [];                  // an empty table: treat as an empty list
      return obj;
    }
    throw new Error("Unknown route token");
  }
  const v = get(0);
  if (pos !== body.length) throw new Error("Trailing route data");
  return v;
}

export function checksum(bytes) {
  let a = 1, b = 0;
  for (const x of bytes) { a = (a + x) % 65521; b = (b + a) % 65521; }
  return b.toString(16).padStart(4, "0") + a.toString(16).padStart(4, "0");
}

// The add-on's checks (RouteCodec.lua validate). Throws "Step N: problem".
export const ACTIONS = ["ACCEPT", "COMPLETE", "TURNIN", "TRAVEL", "HEARTH", "FLY", "GRIND", "BUY", "TRAIN",
  "LEARN_PROFESSION", "TRAIN_RANK", "SKILL_TARGET", "GATHER_LOOP", "GATHER", "CRAFT", "LEARN_RECIPE", "EVENT_WAIT", "HANDIN",
  "CHECKLIST", "ACQUIRE", "EQUIP", "REPUTATION", "ATTUNE", "INSTANCE", "BOSS", "ENCHANT"];
const ADAPTIVE = new Set(["LEARN_PROFESSION", "TRAIN_RANK", "SKILL_TARGET", "GATHER_LOOP", "GATHER", "CRAFT", "LEARN_RECIPE", "EVENT_WAIT", "HANDIN"]);
const isArr = (t, limit) => Array.isArray(t) && t.length <= limit && t.every((x) => x !== undefined && x !== null);

export function validWaypoint(s) {
  const unit = s.coordUnit || "percent";
  if (unit !== "percent" && unit !== "normalized") return false;
  const max = unit === "percent" ? 100 : 1;
  if (s.x == null && s.y == null) {
    if (s.action === "BOSS" && isInt(s.bossIndex, 1, 1000) && s.zoneMapId == null && !s.gameWaypoint) return true;
    if (s.gameWaypoint === true && isInt(s.questId, 1, 2147483647)) return s.zoneMapId == null || isInt(s.zoneMapId, 1, 2147483647);
    return ADAPTIVE.has(s.action) && s.zoneMapId == null && !s.gameWaypoint;
  }
  return isInt(s.zoneMapId, 1, 2147483647) && finite(s.x) && finite(s.y) && s.x >= 0 && s.x <= max && s.y >= 0 && s.y <= max;
}

export function validateGuide(g) {
  const need = (ok, msg) => { if (!ok) throw new Error(msg); };
  need(g && typeof g === "object" && !Array.isArray(g), "Invalid guide");
  need(typeof g.id === "string" && g.id !== "" && enc.encode(g.id).length <= 200 && !/[\u0000-\u001f\u007f|]/.test(g.id), "Invalid guide ID");
  need(typeof g.title === "string" && g.title !== "" && enc.encode(g.title).length <= 2000, "Invalid title");
  need(isArr(g.steps, 20000) && g.steps.length > 0, "Invalid step array");
  need(g.faction == null || ["Alliance", "Horde", "Both"].includes(g.faction), "Invalid faction");
  for (const k of ["category", "nextGuideId", "kind", "pack", "purpose"]) need(g[k] == null || typeof g[k] === "string", "Invalid " + k);
  need(g.minLevel == null || isInt(g.minLevel, 1, 255), "Invalid minimum level");
  need(g.maxLevel == null || isInt(g.maxLevel, g.minLevel || 1, 255), "Invalid maximum level");
  const choices = new Set();
  if (g.choices != null) {
    need(isArr(g.choices, 100), "Invalid choices");
    const groups = new Set();
    for (const c of g.choices) {
      need(c && typeof c.group === "string" && !groups.has(c.group) && isArr(c.options, 100) && c.options.length > 0, "Invalid choice group");
      groups.add(c.group);
      for (const o of c.options) { need(o && typeof o.id === "string" && !choices.has(o.id), "Invalid choice option"); choices.add(o.id); }
    }
  }
  g.steps.forEach((s, i0) => {
    const i = i0 + 1;
    const check = (ok, msg) => { if (!ok) throw new Error(`Step ${i}: ${msg}`); };
    check(s && typeof s === "object" && ACTIONS.includes(s.action), "invalid action");
    check(s.stepId == null || (typeof s.stepId === "string" && s.stepId.length > 0 && enc.encode(s.stepId).length <= 200), "invalid stable step ID");
    const quest = ["ACCEPT", "COMPLETE", "TURNIN"].includes(s.action);
    check(!quest || isInt(s.questId, 1, 2147483647), "invalid quest ID");
    check(s.questId == null || isInt(s.questId, 0, 2147483647), "invalid quest ID");
    const unit = s.coordUnit || "percent"; check(unit === "percent" || unit === "normalized", "invalid coordinate unit");
    if (s.bossIndex != null) check(s.action === "BOSS" && g.kind === "walkthrough" && Array.isArray(g.bosses) && isInt(s.bossIndex, 1, g.bosses.length), "invalid walkthrough boss");
    check(validWaypoint(s), "invalid map or coordinates");
    check(s.stageTarget == null || (isInt(s.stageTarget, 1, 1000) && typeof s.skillName === "string" && s.skillName.length > 0), "invalid stage target");
    check(s.oneTime == null || typeof s.oneTime === "boolean", "invalid one-time marker");
    check(s.recipeId == null || isInt(s.recipeId, 1, 2147483647), "invalid recipe ID");
    if (ADAPTIVE.has(s.action)) {
      if (["LEARN_PROFESSION", "TRAIN_RANK", "SKILL_TARGET", "GATHER_LOOP"].includes(s.action)) check(typeof s.skillName === "string" && s.skillName.length > 0, "missing skill name");
      if (["SKILL_TARGET", "GATHER_LOOP"].includes(s.action)) check(isInt(s.skillTarget, 1, 1000), "invalid skill target");
      if (s.action === "TRAIN_RANK") check(isInt(s.skillCap, 1, 1000), "invalid skill cap");
      if (["GATHER", "CRAFT", "HANDIN"].includes(s.action)) check(isInt(s.itemId, 1, 2147483647), "missing item ID");
      if (s.action === "HANDIN") check(isInt(s.questId, 1, 2147483647), "missing hand-in quest");
      if (s.loopStart != null) check(isInt(s.loopStart, 1, i), "invalid loop start");
      if (s.eventQuests != null) {
        check(isArr(s.eventQuests, 100) && s.eventQuests.length > 0, "invalid event quests");
        for (const q of s.eventQuests) check(isInt(q, 1, 2147483647), "invalid event quest");
      }
    }
    for (const k of ["note", "title", "objective", "warn", "hearth", "dungeon", "itemName", "objectiveType", "objectName"]) check(s[k] == null || typeof s[k] === "string", "invalid " + k);
    for (const k of ["level", "minLevel", "itemId", "count", "objectiveSlot", "reward", "gossipOptionId", "groupSize", "item", "object", "minSkill"]) check(s[k] == null || isInt(s[k], 1, 2147483647), "invalid " + k);
    for (const k of ["class", "race", "faction", "choice"]) {
      const v = s[k];
      if (v != null) {
        const list = Array.isArray(v) ? v : (typeof v === "object" ? null : [v]);
        check(list && isArr(list, 100) && list.length > 0, "invalid " + k);
        for (const val of list) check(typeof val === "string" && (k !== "choice" || choices.has(val)), "invalid " + k);
      }
    }
    for (const k of ["pre", "excl"]) if (s[k] != null) { check(isArr(s[k], 1000), "invalid " + k); for (const q of s[k]) check(isInt(q, 1, 2147483647), "invalid prerequisite ID"); }
    for (const k of ["optional", "gameWaypoint"]) check(s[k] == null || typeof s[k] === "boolean", "invalid " + k);
    check(s.radius == null || (finite(s.radius) && s.radius >= 0), "invalid radius");
    if (s.rep != null) check(typeof s.rep === "object" && isInt(s.rep.factionId != null ? s.rep.factionId : (Array.isArray(s.rep) ? s.rep[0] : s.rep["1"]), 1, 2147483647), "invalid reputation");
    if (s.vendor != null) check(typeof s.vendor === "object", "invalid vendor");
    if (s.rewardByClass != null) {
      check(typeof s.rewardByClass === "object" && !Array.isArray(s.rewardByClass), "invalid rewards");
      for (const [k, v] of Object.entries(s.rewardByClass)) check(typeof k === "string" && isInt(v, 1, 100), "invalid class reward");
    }
    check(s.preNeed == null || (s.pre && isInt(s.preNeed, 0, s.pre.length)), "invalid prerequisite count");
    check(s.action !== "GRIND" || s.level != null, "GRIND requires level");
    check(s.action !== "BUY" || s.itemId != null, "BUY requires item ID");
    check((s.action !== "ACQUIRE" && s.action !== "EQUIP") || isInt(s.itemId, 1, 2147483647), "item action requires item ID");
    check(s.action !== "ATTUNE" || isInt(s.questId, 1, 2147483647), "ATTUNE requires quest ID");
    check(s.action !== "REPUTATION" || (isInt(s.factionId, 1, 2147483647) && (s.standing == null || isInt(s.standing, 1, 8))), "invalid reputation target");
    check(s.instanceId == null || isInt(s.instanceId, 1, 2147483647), "invalid instance ID");
  });
  return g;
}

// A guide as an AG2 string (checks it first, like ExportGuideToString).
export function exportGuide(g) {
  validateGuide(g);
  const body = encodeValue(g);
  return "AG2:" + checksum(body) + ":" + dec.decode(body);
}

// An AG2 string back to a guide; throws with the add-on's message when it's wrong.
export function parseGuide(raw) {
  if (typeof raw !== "string" || raw.length > MAX_BYTES + 32) throw new Error("Invalid or oversized guide string");
  raw = raw.replace(/^\s+/, "");
  const m = raw.match(/^AG2:([0-9A-Fa-f]{8}):([\s\S]*)$/);
  if (!m) throw new Error("Not an AG2 route: it should start with AG2:");
  const body = enc.encode(m[2]);
  if (checksum(body) !== m[1].toLowerCase()) throw new Error("Invalid AG2 checksum");
  return validateGuide(decodeValue(body));
}

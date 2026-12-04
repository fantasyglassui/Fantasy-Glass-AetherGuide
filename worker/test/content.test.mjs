// One AetherGuide_Content zip per buyer (content.js), with Stripe and GitHub stubbed out.
// Run: node --test worker/test/content.test.mjs
import { test } from "node:test";
import assert from "node:assert/strict";
import { deflateRawSync, inflateRawSync } from "node:zlib";
import worker from "../src/index.js";
import { crc32, stitch, partsOf } from "../src/content.js";

// Parts the way the campaign repo's tools/build_content.py writes them.
function makeParts(modules) {
  const enc = new TextEncoder();
  const chunks = [];
  let offset = 0;
  const entry = (path, text) => {
    const raw = enc.encode(text);
    const body = deflateRawSync(raw);
    const name = enc.encode(path);
    const head = Buffer.alloc(30);
    head.writeUInt32LE(0x04034b50, 0); head.writeUInt16LE(20, 4); head.writeUInt16LE(0x0800, 6);
    head.writeUInt16LE(8, 8); head.writeUInt16LE(0, 10); head.writeUInt16LE(0x5821, 12);
    head.writeUInt32LE(crc32(raw), 14); head.writeUInt32LE(body.length, 18); head.writeUInt32LE(raw.length, 22);
    head.writeUInt16LE(name.length, 26);
    const bytes = Buffer.concat([head, name, body]);
    const info = { path, crc: crc32(raw), csize: body.length, usize: raw.length, method: 8, time: 0, date: 0x5821, offset, length: bytes.length };
    chunks.push(bytes); offset += bytes.length;
    return info;
  };
  const base = [entry("AetherGuide_Content/Check.lua", "-- check\n")];
  const mods = modules.map(([item, name]) => ({
    name, item, toc: `Modules/${name}.lua`,
    entries: [entry(`AetherGuide_Content/Modules/${name}.lua`, `-- ${name}\n`.repeat(20))],
  }));
  const manifest = { folder: "AetherGuide_Content", version: "3.2.0", tocHeader: ["## Interface: 16001", "## Title: AetherGuide - Content", "Check.lua"],
    tocTime: 0, tocDate: 0x5821, base, modules: mods };
  return { manifest, bin: new Uint8Array(Buffer.concat(chunks)) };
}

// A small zip reader: name -> text.
function unzip(bytes) {
  const b = Buffer.from(bytes);
  const end = b.lastIndexOf(Buffer.from([0x50, 0x4b, 0x05, 0x06]));
  const count = b.readUInt16LE(end + 10);
  let p = b.readUInt32LE(end + 16);
  const files = {};
  for (let i = 0; i < count; i++) {
    assert.equal(b.readUInt32LE(p), 0x02014b50);
    const method = b.readUInt16LE(p + 10), crc = b.readUInt32LE(p + 16), csize = b.readUInt32LE(p + 20);
    const nlen = b.readUInt16LE(p + 28), off = b.readUInt32LE(p + 42);
    const name = b.subarray(p + 46, p + 46 + nlen).toString();
    assert.equal(b.readUInt32LE(off), 0x04034b50, name);
    const start = off + 30 + b.readUInt16LE(off + 26) + b.readUInt16LE(off + 28);
    const data = b.subarray(start, start + csize);
    const raw = method === 8 ? inflateRawSync(data) : data;
    assert.equal(crc32(raw), crc, `${name} CRC`);
    files[name] = raw.toString();
    p += 46 + nlen + b.readUInt16LE(p + 30) + b.readUInt16LE(p + 32);
  }
  return files;
}

const { manifest, bin } = makeParts([["campaign", "AetherGuide_Campaign"], ["campaign", "AetherGuide_Campaign_Speed"],
  ["AetherGuide_Gold", "AetherGuide_Gold"], ["AetherGuide_Professions", "AetherGuide_Professions"]]);

test("crc32 matches the standard check value", () => {
  assert.equal(crc32(new TextEncoder().encode("123456789")), 0xcbf43926);
});

test("a stitched zip holds the owned modules and a TOC that lists them", () => {
  const files = unzip(stitch(manifest, bin, new Set(["campaign", "AetherGuide_Gold"])));
  assert.deepEqual(Object.keys(files).sort(), [
    "AetherGuide_Content/AetherGuide_Content.toc", "AetherGuide_Content/Check.lua",
    "AetherGuide_Content/Modules/AetherGuide_Campaign.lua", "AetherGuide_Content/Modules/AetherGuide_Campaign_Speed.lua",
    "AetherGuide_Content/Modules/AetherGuide_Gold.lua"]);
  const toc = files["AetherGuide_Content/AetherGuide_Content.toc"].trim().split("\n");
  assert.deepEqual(toc.slice(-3), ["Modules/AetherGuide_Campaign.lua", "Modules/AetherGuide_Campaign_Speed.lua", "Modules/AetherGuide_Gold.lua"]);
});

test("partsOf finds the .json and .bin pair on a release", () => {
  const p = partsOf({ assets: [{ name: "content-parts-3.2.0.json", url: "j" }, { name: "content-parts-3.2.0.bin", url: "b" }] });
  assert.equal(p.version, "3.2.0");
  assert.equal(partsOf({ assets: [{ name: "content-parts-3.2.0.json" }] }), null, "needs both");
});

// The worker end to end: a campaign + Gold buyer.
const env = { STRIPE_SECRET_KEY: "rk_test_x", GITHUB_TOKEN: "ghp_x", GH_REPO: "o/r", PAYMENT_LINK_ID: "plink_123",
  PAYMENT_LINK_GOLD: "plink_gold", SITE_URL: "https://example.com", SUPPORT_EMAIL: "help@example.com" };
const GOOD = "cs_test_abcdefghijklmnop";
function stub({ parts = true } = {}) {
  const calls = [];
  globalThis.fetch = async (url) => {
    url = String(url); calls.push(url);
    if (url.startsWith("https://api.stripe.com/v1/checkout/sessions?")) {
      return Response.json({ data: [{ id: "cs_test_goldgoldgoldgold", status: "complete", payment_status: "paid", payment_link: "plink_gold",
        customer_details: { email: "a@b.c" } }], has_more: false });
    }
    if (url.startsWith("https://api.stripe.com/")) {
      return Response.json({ id: GOOD, status: "complete", payment_status: "paid", payment_link: "plink_123", customer_details: { email: "a@b.c" } });
    }
    if (url.endsWith("/releases/latest")) {
      const assets = [{ name: "AetherGuide_Campaign-v3.2.0.zip", url: "https://api.github.com/assets/1" },
        { name: "AetherGuide_Gold-v1.0.0.zip", url: "https://api.github.com/assets/2" }];
      if (parts) assets.push({ name: "content-parts-3.2.0.json", url: "https://api.github.com/assets/3" },
        { name: "content-parts-3.2.0.bin", url: "https://api.github.com/assets/4" });
      return Response.json({ tag_name: "v3.2.0", assets });
    }
    if (url.endsWith("/releases?per_page=100")) return Response.json([]);
    if (url === "https://api.github.com/assets/3") return new Response(null, { status: 302, headers: { Location: "https://objects.example/j" } });
    if (url === "https://api.github.com/assets/4") return new Response(null, { status: 302, headers: { Location: "https://objects.example/b" } });
    if (url === "https://objects.example/j") return Response.json(manifest);
    if (url === "https://objects.example/b") return new Response(bin);
    return new Response("unexpected " + url, { status: 500 });
  };
  return calls;
}

test("the download page offers one AetherGuide_Content download", async () => {
  stub();
  const res = await worker.fetch(new Request(`https://dl.example/download?session_id=${GOOD}`), env, {});
  const html = await res.text();
  assert.equal(res.status, 200);
  assert.match(html, /href="\/content\?session_id=cs_test_abcdefghijklmnop">Download AetherGuide_Content/);
  assert.match(html, /put the <code>AetherGuide_Content<\/code> folder/);
  assert.doesNotMatch(html, /\/file\?session_id/);
});

test("/content sends one zip with the campaign and the Gold pack", async () => {
  stub();
  const res = await worker.fetch(new Request(`https://dl.example/content?session_id=${GOOD}`), env, {});
  assert.equal(res.status, 200);
  assert.match(res.headers.get("Content-Disposition"), /AetherGuide_Content-3\.2\.0\.zip/);
  const files = unzip(new Uint8Array(await res.arrayBuffer()));
  assert.ok(files["AetherGuide_Content/Modules/AetherGuide_Gold.lua"], "Gold");
  assert.ok(files["AetherGuide_Content/Modules/AetherGuide_Campaign_Speed.lua"], "campaign family");
  assert.ok(!files["AetherGuide_Content/Modules/AetherGuide_Professions.lua"], "not owned");
});

test("without content parts the page keeps the separate zips", async () => {
  stub({ parts: false });
  const html = await (await worker.fetch(new Request(`https://dl.example/download?session_id=${GOOD}`), env, {})).text();
  assert.match(html, /\/file\?session_id=/);
  const res = await worker.fetch(new Request(`https://dl.example/content?session_id=${GOOD}`), env, {});
  assert.equal(res.status, 404);
});

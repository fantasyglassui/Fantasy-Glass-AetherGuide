// One AetherGuide_Content folder per buyer (AetherGuide 3.1 and newer).
//
// The campaign repo's release attaches two files (its tools/build_content.py):
//   content-parts-<v>.bin   every module file of AetherGuide_Content as a ready
//                           zip entry (local header + deflated data), back to back
//   content-parts-<v>.json  where each entry is, its CRC and sizes, which item
//                           (the campaign, or a pack's folder name) it belongs
//                           to, and the TOC's header lines
// For a buyer, the service copies the entries of the items they own, writes the
// TOC listing those modules, and adds the zip's central directory. Nothing is
// compressed here, so it stays well inside a Worker's CPU time.
// tools/stitch_content.py in the campaign repo does the same in Python.

const PARTS_JSON = /^content-parts-(v?\d+(?:\.\d+)*[A-Za-z0-9.-]*)\.json$/i;

// The release's parts: { version, json, bin } assets, or null if it has none.
export function partsOf(release) {
  const assets = (release && release.assets) || [];
  for (const a of assets) {
    const m = PARTS_JSON.exec(a.name);
    if (!m) continue;
    const bin = assets.find((b) => b.name === a.name.replace(/\.json$/i, ".bin"));
    if (bin) return { version: m[1], json: a, bin };
  }
  return null;
}

// Which manifest item an item from products.js is.
export const contentItem = (item) => (item.kind === "campaign" ? "campaign" : item.folder);

// Items from products.js that are in these parts.
export function itemsIn(manifest, items) {
  const have = new Set(manifest.modules.map((m) => m.item));
  return items.filter((i) => have.has(contentItem(i)));
}

let CRC_TABLE;
export function crc32(bytes) {
  if (!CRC_TABLE) {
    CRC_TABLE = new Uint32Array(256);
    for (let n = 0; n < 256; n++) {
      let c = n;
      for (let k = 0; k < 8; k++) c = c & 1 ? 0xedb88320 ^ (c >>> 1) : c >>> 1;
      CRC_TABLE[n] = c >>> 0;
    }
  }
  let crc = 0xffffffff;
  for (let i = 0; i < bytes.length; i++) crc = CRC_TABLE[(crc ^ bytes[i]) & 0xff] ^ (crc >>> 8);
  return (crc ^ 0xffffffff) >>> 0;
}

// The zip for these manifest items (a Set of "campaign" / pack folder names),
// built from the manifest and the .bin's bytes.
export function stitch(manifest, bin, owned) {
  const enc = new TextEncoder();
  const mods = manifest.modules.filter((m) => owned.has(m.item));
  const toc = enc.encode([...manifest.tocHeader, ...mods.map((m) => m.toc)].join("\n") + "\n");
  const tocName = enc.encode(`${manifest.folder}/${manifest.folder}.toc`);
  const tocInfo = { crc: crc32(toc), csize: toc.length, usize: toc.length, method: 0, time: manifest.tocTime, date: manifest.tocDate };
  const entries = [...manifest.base, ...mods.flatMap((m) => m.entries)];

  const tocLocal = 30 + tocName.length + toc.length;
  const names = entries.map((e) => enc.encode(e.path));
  const centralSize = names.reduce((n, b) => n + 46 + b.length, 0) + 46 + tocName.length;
  const dataSize = entries.reduce((n, e) => n + e.length, 0) + tocLocal;
  const out = new Uint8Array(dataSize + centralSize + 22);
  const dv = new DataView(out.buffer);
  let pos = 0;
  const offsets = [];
  for (const e of entries) {
    offsets.push(pos);
    out.set(bin.subarray(e.offset, e.offset + e.length), pos);
    pos += e.length;
  }
  // The TOC, stored.
  const tocOffset = pos;
  dv.setUint32(pos, 0x04034b50, true); dv.setUint16(pos + 4, 20, true); dv.setUint16(pos + 6, 0x0800, true);
  dv.setUint16(pos + 8, 0, true); dv.setUint16(pos + 10, tocInfo.time, true); dv.setUint16(pos + 12, tocInfo.date, true);
  dv.setUint32(pos + 14, tocInfo.crc, true); dv.setUint32(pos + 18, toc.length, true); dv.setUint32(pos + 22, toc.length, true);
  dv.setUint16(pos + 26, tocName.length, true); dv.setUint16(pos + 28, 0, true);
  out.set(tocName, pos + 30); out.set(toc, pos + 30 + tocName.length);
  pos += tocLocal;

  const cdStart = pos;
  const central = (info, name, offset) => {
    dv.setUint32(pos, 0x02014b50, true); dv.setUint16(pos + 4, 20, true); dv.setUint16(pos + 6, 20, true);
    dv.setUint16(pos + 8, 0x0800, true); dv.setUint16(pos + 10, info.method, true);
    dv.setUint16(pos + 12, info.time, true); dv.setUint16(pos + 14, info.date, true);
    dv.setUint32(pos + 16, info.crc, true); dv.setUint32(pos + 20, info.csize, true); dv.setUint32(pos + 24, info.usize, true);
    dv.setUint16(pos + 28, name.length, true);   // extra, comment, disk, attrs: 0
    dv.setUint32(pos + 42, offset, true);
    out.set(name, pos + 46);
    pos += 46 + name.length;
  };
  entries.forEach((e, i) => central(e, names[i], offsets[i]));
  central(tocInfo, tocName, tocOffset);
  const count = entries.length + 1;
  dv.setUint32(pos, 0x06054b50, true);
  dv.setUint16(pos + 8, count, true); dv.setUint16(pos + 10, count, true);
  dv.setUint32(pos + 12, centralSize, true); dv.setUint32(pos + 16, cdStart, true);
  return out;
}

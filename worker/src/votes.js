// "Vote on what's next": pack owners vote on which pack or fix comes first.
//
//   GET  /votes            -> the polls and their totals, as JSON (anyone can read them)
//   GET  /votes?poll=<id>  -> just that poll
//   POST /vote             -> cast or change a vote: JSON { poll, option, code }
//
// "code" is the buyer's purchase code (cs_...) or their whole download link.
// It's checked with Stripe exactly like a download (verifySession in index.js),
// so only paid, unrefunded purchases of the pack can vote. Knowing someone's
// email isn't enough: the purchase code is only in the buyer's own link and email.
//
// One vote per buyer per poll: the vote is stored under a hash of the buyer's
// email (or of the purchase code if Stripe has no email), so several purchases
// with one address still count once. Voting again changes the vote.
//
// Storage: the VOTES KV namespace if bound, otherwise DOWNLOADS. Each vote is
// "vote:<poll>:<buyer hash>" with the option in its metadata, so totals are
// counted by listing the keys (no shared counter to race on).
//
// The website (site/vote.html) calls these from another origin, so the
// answers carry CORS headers for SITE_URL's origin (and VOTE_ORIGINS, a
// comma-separated list, for testing).

import { POLLS, pollOpen } from "./polls.js";

const CODE = /cs_(?:test|live)_[A-Za-z0-9]{10,200}/;
const VOTES_PER_IP = 20; // vote attempts per visitor per hour

function store(env) {
  return env.VOTES || env.DOWNLOADS || null;
}

function allowedOrigins(env) {
  const list = [];
  try { if (env.SITE_URL) list.push(new URL(env.SITE_URL).origin); } catch (_) { /* not a URL */ }
  for (const o of String(env.VOTE_ORIGINS || "").split(",")) if (o.trim()) list.push(o.trim().replace(/\/$/, ""));
  return list;
}

function json(status, body, headers = {}) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { "Content-Type": "application/json; charset=utf-8", "Cache-Control": "no-store", ...headers },
  });
}

function corsFor(request, env, anyOrigin) {
  const origin = request.headers.get("Origin");
  const h = { Vary: "Origin" };
  if (anyOrigin) h["Access-Control-Allow-Origin"] = "*";
  else if (origin && allowedOrigins(env).includes(origin)) h["Access-Control-Allow-Origin"] = origin;
  return h;
}

// Pulls the purchase code out of whatever the buyer pasted.
export function extractCode(input) {
  const m = String(input || "").match(CODE);
  return m ? m[0] : null;
}

export async function buyerKey(session, code) {
  const email = ((session.customer_details && session.customer_details.email) || "").trim().toLowerCase();
  const who = email ? `email:${email}` : `session:${code}`;
  const digest = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(who));
  return [...new Uint8Array(digest)].map((b) => b.toString(16).padStart(2, "0")).join("").slice(0, 40);
}

// Every vote in a poll: Map of KV key -> option id.
async function readVotes(kv, pollId) {
  const votes = new Map();
  let cursor;
  do {
    const page = await kv.list({ prefix: `vote:${pollId}:`, cursor });
    for (const k of page.keys || []) {
      const option = k.metadata && k.metadata.option;
      if (option) votes.set(k.name, option);
    }
    cursor = page.list_complete ? undefined : page.cursor;
  } while (cursor);
  return votes;
}

function summary(poll, votes, now) {
  const counts = Object.fromEntries(poll.options.map((o) => [o.id, 0]));
  let total = 0;
  if (votes) {
    for (const option of votes.values()) {
      if (option in counts) { counts[option] += 1; total += 1; }
    }
  }
  return {
    id: poll.id,
    question: poll.question,
    opens: poll.opens,
    closes: poll.closes,
    open: pollOpen(poll, now),
    total,
    options: poll.options.map((o) => ({ id: o.id, text: o.text, note: o.note || "", votes: counts[o.id] })),
  };
}

export async function readTotals(request, url, env, now = new Date()) {
  const kv = store(env);
  const want = url.searchParams.get("poll");
  const polls = want ? POLLS.filter((p) => p.id === want) : POLLS;
  if (want && !polls.length) return json(404, { ok: false, error: "no-poll", message: "There's no poll with that name." }, corsFor(request, env, true));
  const out = [];
  for (const poll of polls) {
    if (Date.parse(poll.opens) > now.getTime()) continue; // not announced yet
    out.push(summary(poll, kv ? await readVotes(kv, poll.id) : null, now));
  }
  return json(200, { ok: true, polls: out }, { ...corsFor(request, env, true), "Cache-Control": "public, max-age=30" });
}

// Why verifySession refused, in words for the vote form.
const REFUSED = {
  400: ["bad-code", "That purchase code isn't complete. Paste the whole download link from your purchase email."],
  402: ["unpaid", "That purchase hasn't been paid yet."],
  403: ["not-a-pack", "That purchase isn't for an AetherGuide pack."],
  404: ["not-found", "We couldn't find that purchase. Check you pasted the whole download link."],
  410: ["refunded", "That purchase was refunded, so it can't vote."],
};

export async function castVote(request, url, env, deps, now = new Date()) {
  const cors = corsFor(request, env, false);
  const origin = request.headers.get("Origin");
  if (origin && !cors["Access-Control-Allow-Origin"]) {
    return json(403, { ok: false, error: "origin", message: "Vote from the AetherGuide website." }, cors);
  }
  const kv = store(env);
  if (!kv) return json(503, { ok: false, error: "not-set-up", message: "Voting isn't open yet. Check back soon." }, cors);

  let body = null;
  try { body = JSON.parse(await request.text()); } catch (_) { body = null; }
  if (!body || typeof body !== "object") {
    return json(400, { ok: false, error: "bad-request", message: "Something went wrong sending your vote. Reload the page and try again." }, cors);
  }
  const poll = POLLS.find((p) => p.id === body.poll);
  if (!poll) return json(404, { ok: false, error: "no-poll", message: "That poll doesn't exist any more. Reload the page." }, cors);
  if (!pollOpen(poll, now)) return json(409, { ok: false, error: "closed", message: "This poll isn't taking votes right now." }, cors);
  const option = poll.options.find((o) => o.id === body.option);
  if (!option) return json(400, { ok: false, error: "no-option", message: "Pick one of the options." }, cors);
  const code = extractCode(body.code);
  if (!code) return json(400, { ok: false, error: "bad-code", message: REFUSED[400][1] }, cors);

  const ip = request.headers.get("CF-Connecting-IP") || "unknown";
  if (await deps.overLimit(env, `vote-ip:${ip}`, VOTES_PER_IP)) {
    return json(429, { ok: false, error: "too-many", message: "That's a lot of tries in a short time. Wait an hour and try again." }, cors);
  }

  const session = await deps.verifySession(code, env);
  if (session instanceof Response) {
    const [error, message] = REFUSED[session.status] || ["refused", "That purchase can't vote."];
    return json(session.status === 400 ? 400 : 403, { ok: false, error, message }, cors);
  }

  const key = `vote:${poll.id}:${await buyerKey(session, code)}`;
  const before = await kv.get(key);
  await kv.put(key, option.id, { metadata: { option: option.id, at: now.toISOString() } });
  // A fresh write may not show up in a listing straight away, so count this
  // buyer's vote from what we just wrote.
  const votes = await readVotes(kv, poll.id);
  votes.set(key, option.id);
  const changed = before !== null && before !== option.id;
  const message = before === option.id
    ? `You've already voted for ${option.text}. Thanks!`
    : changed ? `Your vote is now ${option.text}. Thanks!` : `Thanks! Your vote for ${option.text} is in.`;
  return json(200, { ok: true, changed, message, voted: option.id, poll: summary(poll, votes, now) }, cors);
}

// CORS preflight for POST /vote.
export function votePreflight(request, env) {
  const cors = corsFor(request, env, false);
  if (!cors["Access-Control-Allow-Origin"]) return new Response(null, { status: 403, headers: cors });
  return new Response(null, {
    status: 204,
    headers: { ...cors, "Access-Control-Allow-Methods": "POST, OPTIONS", "Access-Control-Allow-Headers": "Content-Type", "Access-Control-Max-Age": "86400" },
  });
}

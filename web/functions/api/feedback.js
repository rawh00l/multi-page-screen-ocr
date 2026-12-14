/**
 * Cloudflare Pages Function: /api/feedback
 *
 * Collects visitor reviews, star ratings, bug reports, and upvotable feature requests.
 * Persists to Cloudflare KV (FEEDBACK_KV or RATE_LIMIT_KV) when bound, with edge cache fallback
 * and optional FEEDBACK_WEBHOOK_URL real-time owner alerts. Never exposes caller IPs.
 */

const FEEDBACK_KEY = "feedback:items:v1";
const CACHE_URL = "https://feedback.internal/items/v1";
const MAX_ITEMS = 150;
const ALLOWED_CATEGORIES = new Set(["Feature Request", "Review", "Bug Report"]);
const ALLOWED_PLATFORMS = new Set(["Web (rahool.me)", "Windows App", "Android App", "All Platforms"]);

function jsonResponse(payload, status = 200) {
  return new Response(JSON.stringify(payload), {
    status,
    headers: {
      "Content-Type": "application/json; charset=utf-8",
      "Cache-Control": "no-store",
    },
  });
}

function getKv(env) {
  return env?.FEEDBACK_KV || env?.RATE_LIMIT_KV || null;
}

function getClientIp(request) {
  return (
    request.headers.get("CF-Connecting-IP") ||
    request.headers.get("X-Forwarded-For")?.split(",")[0]?.trim() ||
    "0.0.0.0"
  );
}

function sanitizeText(value, maxLen) {
  return String(value || "")
    .replace(/[\u0000-\u0008\u000B\u000C\u000E-\u001F\u007F]/g, "")
    .replace(/\s+/g, " ")
    .trim()
    .slice(0, maxLen);
}

function computeStats(items) {
  const list = Array.isArray(items) ? items : [];
  const rated = list.filter((x) => Number.isInteger(x.rating) && x.rating >= 1 && x.rating <= 5);
  const sum = rated.reduce((acc, x) => acc + x.rating, 0);
  const avg = rated.length ? Math.round((sum / rated.length) * 10) / 10 : 0;
  return {
    count: list.length,
    ratedCount: rated.length,
    averageRating: avg,
    featureCount: list.filter((x) => x.category === "Feature Request").length,
    reviewCount: list.filter((x) => x.category === "Review").length,
  };
}

async function readFeedbackItems(env) {
  const kv = getKv(env);
  if (kv) {
    try {
      const raw = await kv.get(FEEDBACK_KEY);
      if (raw) {
        const parsed = JSON.parse(raw);
        if (Array.isArray(parsed)) return parsed;
      }
      return [];
    } catch {
      return [];
    }
  }
  try {
    const hit = await caches.default.match(new Request(CACHE_URL));
    if (hit) {
      const parsed = await hit.json();
      if (Array.isArray(parsed)) return parsed;
    }
  } catch {}
  return [];
}

async function writeFeedbackItems(env, items) {
  const trimmed = items.slice(0, MAX_ITEMS);
  const kv = getKv(env);
  if (kv) {
    await kv.put(FEEDBACK_KEY, JSON.stringify(trimmed));
    return trimmed;
  }
  await caches.default.put(
    new Request(CACHE_URL),
    new Response(JSON.stringify(trimmed), {
      headers: {
        "Content-Type": "application/json",
        "Cache-Control": "public, max-age=2592000",
      },
    })
  );
  return trimmed;
}

async function checkAndIncrementRateLimit(env, key, maxPerDay) {
  const kv = getKv(env);
  if (kv) {
    const count = parseInt((await kv.get(key)) || "0", 10) || 0;
    if (count >= maxPerDay) return false;
    await kv.put(key, String(count + 1), { expirationTtl: 86400 });
    return true;
  }
  const cacheReq = new Request(`https://feedback-rl.internal/${encodeURIComponent(key)}`);
  const hit = await caches.default.match(cacheReq);
  const count = hit ? parseInt(await hit.text(), 10) || 0 : 0;
  if (count >= maxPerDay) return false;
  await caches.default.put(
    cacheReq,
    new Response(String(count + 1), { headers: { "Cache-Control": "public, max-age=86400" } })
  );
  return true;
}

async function notifyWebhook(env, item) {
  const hook = (env?.FEEDBACK_WEBHOOK_URL || "").trim();
  if (!hook) return;
  try {
    const stars = item.rating ? `${"★".repeat(item.rating)}${"☆".repeat(5 - item.rating)}` : "No rating";
    const summary = `[MLPocr ${item.category}] (${item.platform}) ${stars} — ${item.name}: ${item.message}`;
    await fetch(hook, {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ content: summary, text: summary, item }),
    });
  } catch {}
}

export async function onRequestGet(context) {
  const { env } = context;
  const items = await readFeedbackItems(env);
  return jsonResponse({
    ok: true,
    persistentStorage: Boolean(getKv(env)),
    stats: computeStats(items),
    items,
  });
}

export async function onRequestPost(context) {
  const { request, env } = context;

  let body;
  try {
    body = await request.json();
  } catch {
    return jsonResponse({ ok: false, error: "Invalid JSON payload." }, 400);
  }

  // Silent bot trap
  if (body && typeof body.website === "string" && body.website.trim().length > 0) {
    const existing = await readFeedbackItems(env);
    return jsonResponse({ ok: true, stats: computeStats(existing), items: existing });
  }

  const ip = getClientIp(request);
  const today = new Date().toISOString().slice(0, 10);
  const action = body?.action === "upvote" ? "upvote" : "submit";

  if (action === "upvote") {
    const id = sanitizeText(body?.id, 64);
    if (!id) return jsonResponse({ ok: false, error: "Missing feedback item id." }, 400);

    const voteKey = `fbv:${today}:${ip}:${id}`;
    const allowedVote = await checkAndIncrementRateLimit(env, voteKey, 1);
    if (!allowedVote) {
      return jsonResponse({ ok: false, error: "You already upvoted this request today." }, 429);
    }

    const items = await readFeedbackItems(env);
    const target = items.find((x) => x.id === id);
    if (!target) return jsonResponse({ ok: false, error: "Feedback item not found." }, 404);

    target.votes = (parseInt(target.votes, 10) || 1) + 1;
    const saved = await writeFeedbackItems(env, items);
    return jsonResponse({ ok: true, item: target, stats: computeStats(saved), items: saved });
  }

  const allowedSubmit = await checkAndIncrementRateLimit(env, `fbs:${today}:${ip}`, 6);
  if (!allowedSubmit) {
    return jsonResponse({ ok: false, error: "Daily feedback limit reached for this network. Thank you!" }, 429);
  }

  const category = ALLOWED_CATEGORIES.has(body?.category) ? body.category : "Feature Request";
  const platform = ALLOWED_PLATFORMS.has(body?.platform) ? body.platform : "Web (rahool.me)";
  const name = sanitizeText(body?.name, 40) || "Anonymous User";
  const message = sanitizeText(body?.message, 600);
  const rawRating = body?.rating === null || body?.rating === undefined || body?.rating === "" ? null : Number(body.rating);
  const rating = Number.isInteger(rawRating) && rawRating >= 1 && rawRating <= 5 ? rawRating : (category === "Review" ? 5 : null);

  if (message.length < 8) {
    return jsonResponse({ ok: false, error: "Please write at least 8 characters so your feedback is clear." }, 400);
  }

  const item = {
    id: (globalThis.crypto && typeof globalThis.crypto.randomUUID === "function")
      ? globalThis.crypto.randomUUID()
      : `${Date.now()}-${Math.random().toString(36).slice(2, 8)}`,
    category,
    platform,
    rating,
    name,
    message,
    votes: 1,
    createdAt: new Date().toISOString(),
  };

  const current = await readFeedbackItems(env);
  const updated = await writeFeedbackItems(env, [item, ...current]);
  if (typeof context.waitUntil === "function") {
    context.waitUntil(notifyWebhook(env, item));
  }

  return jsonResponse({
    ok: true,
    persistentStorage: Boolean(getKv(env)),
    item,
    stats: computeStats(updated),
    items: updated,
  });
}

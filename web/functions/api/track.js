/**
 * Cloudflare Pages Function: /api/track
 * Privacy-safe aggregate click counters for downloads & Microsoft Store badge.
 * Stores ZERO IP addresses, ZERO cookies, and ZERO personally identifiable data.
 */
const ALLOWED_TARGETS = new Set(["store", "win", "win-zip", "arm64", "armv7", "x86_64", "ext"]);

export async function onRequestPost(context) {
  const { request, env } = context;
  let target = "";
  try {
    const raw = await request.text();
    if (raw) {
      const parsed = JSON.parse(raw);
      target = String(parsed?.target || "").trim().toLowerCase();
    }
  } catch {
    return new Response(JSON.stringify({ ok: false }), {
      status: 400,
      headers: { "Content-Type": "application/json", "Cache-Control": "no-store" },
    });
  }

  if (!ALLOWED_TARGETS.has(target)) {
    return new Response(JSON.stringify({ ok: false, error: "Invalid target" }), {
      status: 400,
      headers: { "Content-Type": "application/json", "Cache-Control": "no-store" },
    });
  }

  if (env.RATE_LIMIT_KV) {
    const day = new Date().toISOString().slice(0, 10);
    const totalKey = `dl:total:${target}`;
    const dayKey = `dl:day:${day}:${target}`;
    const [prevTotal, prevDay] = await Promise.all([
      env.RATE_LIMIT_KV.get(totalKey),
      env.RATE_LIMIT_KV.get(dayKey),
    ]);
    await Promise.all([
      env.RATE_LIMIT_KV.put(totalKey, String((parseInt(prevTotal || "0", 10) || 0) + 1)),
      env.RATE_LIMIT_KV.put(dayKey, String((parseInt(prevDay || "0", 10) || 0) + 1), {
        expirationTtl: 60 * 60 * 24 * 60,
      }),
    ]);
  }

  return new Response(JSON.stringify({ ok: true, target }), {
    status: 200,
    headers: { "Content-Type": "application/json", "Cache-Control": "no-store" },
  });
}

export async function onRequestGet(context) {
  const { env } = context;
  const totals = {};
  const today = new Date().toISOString().slice(0, 10);
  const todayCounts = {};
  if (env.RATE_LIMIT_KV) {
    for (const t of ALLOWED_TARGETS) {
      totals[t] = parseInt((await env.RATE_LIMIT_KV.get(`dl:total:${t}`)) || "0", 10) || 0;
      todayCounts[t] = parseInt((await env.RATE_LIMIT_KV.get(`dl:day:${today}:${t}`)) || "0", 10) || 0;
    }
  }
  return new Response(
    JSON.stringify({ ok: true, date: today, totals, today: todayCounts }),
    {
      status: 200,
      headers: { "Content-Type": "application/json; charset=utf-8", "Cache-Control": "no-store" },
    }
  );
}

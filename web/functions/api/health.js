/**
 * Cloudflare Pages Function: /api/health
 * Reports server-side AI readiness and caller's remaining free daily scans.
 * Never returns or exposes any API keys.
 */
export async function onRequestGet(context) {
  const { request, env } = context;
  const dailyLimit = Math.max(1, parseInt(env.FREE_DAILY_LIMIT || "5", 10) || 5);
  const ip =
    request.headers.get("CF-Connecting-IP") ||
    request.headers.get("X-Forwarded-For")?.split(",")[0]?.trim() ||
    "0.0.0.0";
  const key = `rl:${new Date().toISOString().slice(0, 10)}:${ip}`;

  let used = 0;
  if (env.RATE_LIMIT_KV) {
    used = parseInt((await env.RATE_LIMIT_KV.get(key)) || "0", 10) || 0;
  } else {
    const hit = await caches.default.match(
      new Request(`https://rate-limit.internal/${encodeURIComponent(key)}`)
    );
    if (hit) used = parseInt(await hit.text(), 10) || 0;
  }

  return new Response(
    JSON.stringify({
      ok: true,
      freeAiConfigured: Boolean((env.GEMINI_API_KEY || "").trim()),
      dailyLimit,
      remaining: Math.max(0, dailyLimit - used),
      googleClientId: (env.GOOGLE_CLIENT_ID || "").trim(),
      persistentAuth: Boolean(env.USERS_KV || env.RATE_LIMIT_KV || env.FEEDBACK_KV),
    }),
    {
      status: 200,
      headers: {
        "Content-Type": "application/json; charset=utf-8",
        "Cache-Control": "no-store",
      },
    }
  );
}

/**
 * Cloudflare Pages Function: /api/account
 *
 * Allows authenticated users to optionally save preferences and an encrypted
 * personal Gemini API key so they don't have to re-enter it on every session.
 */

import {
  encryptSecret,
  kvPutJson,
  maskApiKey,
  readAuthenticatedUser,
  sanitizeUserProfile,
  jsonResponse,
} from "./auth.js";

const VALID_FORMATS = new Set(["unicode", "markdown", "table", "latex"]);

export async function onRequestGet(context) {
  const { request, env } = context;
  const user = await readAuthenticatedUser(request, env);
  if (!user) {
    return jsonResponse({ ok: false, error: "Authentication required." }, 401);
  }
  return jsonResponse({ ok: true, user: sanitizeUserProfile(user) });
}

export async function onRequestPost(context) {
  const { request, env } = context;
  const user = await readAuthenticatedUser(request, env);
  if (!user) {
    return jsonResponse({ ok: false, error: "Please sign in first to save account settings." }, 401);
  }

  let body;
  try {
    body = await request.json();
  } catch {
    return jsonResponse({ ok: false, error: "Invalid JSON payload." }, 400);
  }

  if (typeof body?.name === "string") {
    const cleanedName = body.name
      .replace(/[\u0000-\u001F\u007F]/g, "")
      .replace(/\s+/g, " ")
      .trim()
      .slice(0, 48);
    if (cleanedName) user.name = cleanedName;
  }

  if (body?.clearKey === true) {
    user.encryptedGeminiKey = "";
    user.keyHint = "";
  } else if (typeof body?.geminiKey === "string" && body.geminiKey.trim().length > 0) {
    const rawKey = body.geminiKey.trim();
    if (rawKey.length < 16 || rawKey.length > 256 || /\s/.test(rawKey)) {
      return jsonResponse({ ok: false, error: "That Gemini API key looks invalid (contains spaces or wrong length)." }, 400);
    }
    user.encryptedGeminiKey = await encryptSecret(rawKey, env);
    user.keyHint = maskApiKey(rawKey);
  }

  if (body?.prefs && typeof body.prefs === "object") {
    const nextPrefs = { ...(user.prefs || {}) };
    if (VALID_FORMATS.has(body.prefs.outputFormat)) nextPrefs.outputFormat = body.prefs.outputFormat;
    if (typeof body.prefs.boostInk === "boolean") nextPrefs.boostInk = body.prefs.boostInk;
    if (typeof body.prefs.upscale === "boolean") nextPrefs.upscale = body.prefs.upscale;
    if (typeof body.prefs.pageLabels === "boolean") nextPrefs.pageLabels = body.prefs.pageLabels;
    user.prefs = nextPrefs;
  }

  user.updatedAt = new Date().toISOString();
  await kvPutJson(env, `user:${user.uid}`, user);

  return jsonResponse({
    ok: true,
    user: sanitizeUserProfile(user),
  });
}

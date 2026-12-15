/**
 * Cloudflare Pages Function: /api/auth
 *
 * Lightweight account auth (Email/Password + Google Identity Services ID token)
 * using Web Crypto (PBKDF2-SHA256 passwords, HMAC-SHA256 HttpOnly sessions,
 * and AES-GCM encrypted storage for optional saved personal Gemini keys).
 */

const SESSION_COOKIE = "mlpocr_session";
const SESSION_TTL_SEC = 60 * 60 * 24 * 30; // 30 days
const AUTH_KV_TTL_SEC = 60 * 60 * 24 * 365;

let fallbackEphemeralSecret = null;

export function getAuthKv(env) {
  return env?.USERS_KV || env?.RATE_LIMIT_KV || env?.FEEDBACK_KV || null;
}

export function jsonResponse(payload, status = 200, extraHeaders = {}) {
  return new Response(JSON.stringify(payload), {
    status,
    headers: {
      "Content-Type": "application/json; charset=utf-8",
      "Cache-Control": "no-store",
      ...extraHeaders,
    },
  });
}

function getClientIp(request) {
  return (
    request.headers.get("CF-Connecting-IP") ||
    request.headers.get("X-Forwarded-For")?.split(",")[0]?.trim() ||
    "0.0.0.0"
  );
}

function bytesToHex(bytes) {
  return Array.from(bytes, (b) => b.toString(16).padStart(2, "0")).join("");
}

function hexToBytes(hex) {
  const clean = String(hex || "").trim();
  const out = new Uint8Array(clean.length / 2);
  for (let i = 0; i < out.length; i++) {
    out[i] = parseInt(clean.slice(i * 2, i * 2 + 2), 16) || 0;
  }
  return out;
}

function toBase64Url(bytes) {
  let bin = "";
  const arr = bytes instanceof Uint8Array ? bytes : new Uint8Array(bytes);
  for (let i = 0; i < arr.length; i++) bin += String.fromCharCode(arr[i]);
  return btoa(bin).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/g, "");
}

function fromBase64Url(str) {
  const pad = str.length % 4 === 0 ? "" : "=".repeat(4 - (str.length % 4));
  const b64 = String(str || "").replace(/-/g, "+").replace(/_/g, "/") + pad;
  const bin = atob(b64);
  const bytes = new Uint8Array(bin.length);
  for (let i = 0; i < bin.length; i++) bytes[i] = bin.charCodeAt(i);
  return bytes;
}

function constantTimeEqual(a, b) {
  const sa = String(a || "");
  const sb = String(b || "");
  const len = Math.max(sa.length, sb.length);
  let diff = sa.length ^ sb.length;
  for (let i = 0; i < len; i++) {
    diff |= (sa.charCodeAt(i) || 0) ^ (sb.charCodeAt(i) || 0);
  }
  return diff === 0;
}

async function sha256Hex(text) {
  const data = new TextEncoder().encode(String(text || ""));
  const digest = await crypto.subtle.digest("SHA-256", data);
  return bytesToHex(new Uint8Array(digest));
}

export async function kvGetJson(env, key) {
  const kv = getAuthKv(env);
  if (kv) {
    try {
      const raw = await kv.get(key);
      return raw ? JSON.parse(raw) : null;
    } catch {
      return null;
    }
  }
  try {
    const hit = await caches.default.match(new Request(`https://auth-kv.internal/${encodeURIComponent(key)}`));
    if (!hit) return null;
    return await hit.json();
  } catch {
    return null;
  }
}

export async function kvPutJson(env, key, value, ttlSec = AUTH_KV_TTL_SEC) {
  const kv = getAuthKv(env);
  const serialized = JSON.stringify(value);
  if (kv) {
    await kv.put(key, serialized, { expirationTtl: ttlSec });
    return;
  }
  await caches.default.put(
    new Request(`https://auth-kv.internal/${encodeURIComponent(key)}`),
    new Response(serialized, {
      headers: {
        "Content-Type": "application/json",
        "Cache-Control": `public, max-age=${ttlSec}`,
      },
    })
  );
}

async function getAuthSecret(env) {
  const envSecret = (env?.AUTH_SECRET || "").trim();
  if (envSecret.length >= 16) return envSecret;

  const kv = getAuthKv(env);
  if (kv) {
    try {
      const existing = await kv.get("auth:master_secret:v1");
      if (existing && existing.length >= 32) return existing;
      const bytes = new Uint8Array(32);
      crypto.getRandomValues(bytes);
      const created = bytesToHex(bytes);
      await kv.put("auth:master_secret:v1", created);
      return created;
    } catch {}
  }

  if (!fallbackEphemeralSecret) {
    const bytes = new Uint8Array(32);
    crypto.getRandomValues(bytes);
    fallbackEphemeralSecret = bytesToHex(bytes);
  }
  return fallbackEphemeralSecret;
}

async function hashPassword(password, saltHexOverride = null) {
  const saltBytes = saltHexOverride ? hexToBytes(saltHexOverride) : crypto.getRandomValues(new Uint8Array(16));
  const keyMaterial = await crypto.subtle.importKey(
    "raw",
    new TextEncoder().encode(password),
    "PBKDF2",
    false,
    ["deriveBits"]
  );
  const bits = await crypto.subtle.deriveBits(
    { name: "PBKDF2", salt: saltBytes, iterations: 100000, hash: "SHA-256" },
    keyMaterial,
    256
  );
  return {
    saltHex: bytesToHex(saltBytes),
    hashHex: bytesToHex(new Uint8Array(bits)),
  };
}

async function getAesKey(env) {
  const secret = await getAuthSecret(env);
  const digest = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(`aes:${secret}`));
  return crypto.subtle.importKey("raw", digest, { name: "AES-GCM" }, false, ["encrypt", "decrypt"]);
}

export async function encryptSecret(plainText, env) {
  const clean = String(plainText || "").trim();
  if (!clean) return "";
  const iv = crypto.getRandomValues(new Uint8Array(12));
  const key = await getAesKey(env);
  const cipherBuf = await crypto.subtle.encrypt(
    { name: "AES-GCM", iv },
    key,
    new TextEncoder().encode(clean)
  );
  return `${toBase64Url(iv)}.${toBase64Url(new Uint8Array(cipherBuf))}`;
}

export async function decryptSecret(packed, env) {
  const s = String(packed || "").trim();
  if (!s || !s.includes(".")) return "";
  try {
    const [ivPart, cipherPart] = s.split(".");
    const iv = fromBase64Url(ivPart);
    const cipherBytes = fromBase64Url(cipherPart);
    const key = await getAesKey(env);
    const plainBuf = await crypto.subtle.decrypt({ name: "AES-GCM", iv }, key, cipherBytes);
    return new TextDecoder().decode(plainBuf);
  } catch {
    return "";
  }
}

export function maskApiKey(key) {
  const k = String(key || "").trim();
  if (!k) return "";
  if (k.length <= 10) return `${k.slice(0, 2)}...${k.slice(-2)}`;
  return `${k.slice(0, 4)}...${k.slice(-4)}`;
}

async function signSessionToken(payloadObj, env) {
  const secret = await getAuthSecret(env);
  const payloadBytes = new TextEncoder().encode(JSON.stringify(payloadObj));
  const payloadB64 = toBase64Url(payloadBytes);
  const hmacKey = await crypto.subtle.importKey(
    "raw",
    new TextEncoder().encode(`sess:${secret}`),
    { name: "HMAC", hash: "SHA-256" },
    false,
    ["sign"]
  );
  const sig = await crypto.subtle.sign("HMAC", hmacKey, new TextEncoder().encode(payloadB64));
  return `${payloadB64}.${toBase64Url(new Uint8Array(sig))}`;
}

async function verifySessionToken(token, env) {
  const raw = String(token || "").trim();
  if (!raw || !raw.includes(".")) return null;
  try {
    const [payloadB64, sigB64] = raw.split(".");
    const secret = await getAuthSecret(env);
    const hmacKey = await crypto.subtle.importKey(
      "raw",
      new TextEncoder().encode(`sess:${secret}`),
      { name: "HMAC", hash: "SHA-256" },
      false,
      ["sign"]
    );
    const expectedSig = await crypto.subtle.sign("HMAC", hmacKey, new TextEncoder().encode(payloadB64));
    if (!constantTimeEqual(sigB64, toBase64Url(new Uint8Array(expectedSig)))) return null;
    const payload = JSON.parse(new TextDecoder().decode(fromBase64Url(payloadB64)));
    if (!payload?.uid || !payload?.exp || Date.now() > payload.exp) return null;
    return payload;
  } catch {
    return null;
  }
}

function parseCookies(request) {
  const raw = request.headers.get("Cookie") || "";
  const out = {};
  for (const part of raw.split(";")) {
    const eq = part.indexOf("=");
    if (eq <= 0) continue;
    const k = part.slice(0, eq).trim();
    const v = part.slice(eq + 1).trim();
    out[k] = decodeURIComponent(v);
  }
  return out;
}

function buildSessionCookie(request, token, maxAge = SESSION_TTL_SEC) {
  const isLocal = /^http:\/\/(localhost|127\.0\.0\.1)(:|\/|$)/i.test(request.url || "");
  const secureFlag = isLocal ? "" : "; Secure";
  return `${SESSION_COOKIE}=${encodeURIComponent(token)}; Path=/; HttpOnly; SameSite=Lax; Max-Age=${maxAge}${secureFlag}`;
}

export function sanitizeUserProfile(user) {
  if (!user) return null;
  return {
    uid: user.uid,
    email: user.email,
    name: user.name || user.email.split("@")[0] || "MLPocr User",
    provider: user.provider || "email",
    hasSavedKey: Boolean(user.encryptedGeminiKey),
    keyHint: user.keyHint || "",
    prefs: {
      outputFormat: ["unicode", "markdown", "table", "latex"].includes(user.prefs?.outputFormat)
        ? user.prefs.outputFormat
        : "unicode",
      boostInk: user.prefs?.boostInk !== false,
      upscale: user.prefs?.upscale !== false,
      pageLabels: Boolean(user.prefs?.pageLabels),
    },
  };
}

export async function readAuthenticatedUser(request, env) {
  const cookies = parseCookies(request);
  const token = cookies[SESSION_COOKIE];
  if (!token) return null;
  const session = await verifySessionToken(token, env);
  if (!session?.uid) return null;
  const user = await kvGetJson(env, `user:${session.uid}`);
  if (!user || !user.uid) return null;
  return user;
}

async function checkAuthRateLimit(request, env) {
  const ip = getClientIp(request);
  const today = new Date().toISOString().slice(0, 10);
  const key = `auth_rl:${today}:${ip}`;
  const kv = getAuthKv(env);
  if (kv) {
    const count = parseInt((await kv.get(key)) || "0", 10) || 0;
    if (count >= 25) return false;
    await kv.put(key, String(count + 1), { expirationTtl: 86400 });
    return true;
  }
  return true;
}

function sanitizeName(raw, email) {
  const cleaned = String(raw || "")
    .replace(/[\u0000-\u001F\u007F]/g, "")
    .replace(/\s+/g, " ")
    .trim()
    .slice(0, 48);
  if (cleaned) return cleaned;
  return String(email || "user").split("@")[0].slice(0, 32) || "MLPocr User";
}

function normalizeEmail(raw) {
  return String(raw || "").trim().toLowerCase();
}

function isValidEmail(email) {
  return /^[^\s@]+@[^\s@]+\.[^\s@]{2,}$/.test(email) && email.length <= 120;
}

export async function onRequestGet(context) {
  const { request, env } = context;
  const user = await readAuthenticatedUser(request, env);
  return jsonResponse({
    ok: true,
    user: sanitizeUserProfile(user),
    persistentAuth: Boolean(getAuthKv(env)),
    googleClientId: (env?.GOOGLE_CLIENT_ID || "").trim(),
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

  const action = String(body?.action || "").toLowerCase();

  if (action === "logout") {
    return jsonResponse(
      { ok: true, user: null },
      200,
      { "Set-Cookie": buildSessionCookie(request, "", 0) }
    );
  }

  if (!(await checkAuthRateLimit(request, env))) {
    return jsonResponse({ ok: false, error: "Too many auth attempts today. Please try again tomorrow." }, 429);
  }

  if (action === "google") {
    const expectedClientId = (env?.GOOGLE_CLIENT_ID || "").trim();
    const credential = String(body?.credential || "").trim();
    if (!expectedClientId) {
      return jsonResponse({ ok: false, error: "Google Sign-In is not configured on this server yet." }, 503);
    }
    if (!credential) {
      return jsonResponse({ ok: false, error: "Missing Google credential token." }, 400);
    }

    let info;
    try {
      const gRes = await fetch(
        `https://oauth2.googleapis.com/tokeninfo?id_token=${encodeURIComponent(credential)}`
      );
      if (!gRes.ok) {
        return jsonResponse({ ok: false, error: "Google token verification failed. Please retry." }, 401);
      }
      info = await gRes.json();
    } catch {
      return jsonResponse({ ok: false, error: "Could not reach Google verification right now." }, 502);
    }

    const email = normalizeEmail(info?.email);
    const verified = info?.email_verified === true || info?.email_verified === "true";
    if (!info || info.aud !== expectedClientId || !verified || !isValidEmail(email)) {
      return jsonResponse({ ok: false, error: "Google account verification rejected or email unverified." }, 401);
    }

    const emailKey = `email:${await sha256Hex(email)}`;
    let idx = await kvGetJson(env, emailKey);
    let user = idx?.uid ? await kvGetJson(env, `user:${idx.uid}`) : null;

    if (!user) {
      const uid = crypto.randomUUID();
      user = {
        uid,
        email,
        name: sanitizeName(info.name, email),
        provider: "google",
        googleSub: String(info.sub || ""),
        passwordHash: "",
        passwordSalt: "",
        encryptedGeminiKey: "",
        keyHint: "",
        prefs: { outputFormat: "unicode", boostInk: true, upscale: true, pageLabels: false },
        createdAt: new Date().toISOString(),
      };
      await kvPutJson(env, `user:${uid}`, user);
      await kvPutJson(env, emailKey, { uid });
    } else if (!user.googleSub && info.sub) {
      user.googleSub = String(info.sub);
      if (!user.name && info.name) user.name = sanitizeName(info.name, email);
      await kvPutJson(env, `user:${user.uid}`, user);
    }

    const token = await signSessionToken(
      { uid: user.uid, exp: Date.now() + SESSION_TTL_SEC * 1000 },
      env
    );
    return jsonResponse(
      { ok: true, user: sanitizeUserProfile(user), persistentAuth: Boolean(getAuthKv(env)) },
      200,
      { "Set-Cookie": buildSessionCookie(request, token) }
    );
  }

  const email = normalizeEmail(body?.email);
  const password = String(body?.password || "");

  if (!isValidEmail(email)) {
    return jsonResponse({ ok: false, error: "Please enter a valid email address." }, 400);
  }
  if (password.length < 6 || password.length > 128) {
    return jsonResponse({ ok: false, error: "Password must be 6–128 characters." }, 400);
  }

  const emailKey = `email:${await sha256Hex(email)}`;
  const existingIdx = await kvGetJson(env, emailKey);

  if (action === "signup") {
    if (existingIdx?.uid) {
      return jsonResponse(
        { ok: false, error: "An account with this email already exists. Switch to Log In instead." },
        409
      );
    }
    const uid = crypto.randomUUID();
    const { saltHex, hashHex } = await hashPassword(password);
    const user = {
      uid,
      email,
      name: sanitizeName(body?.name, email),
      provider: "email",
      passwordSalt: saltHex,
      passwordHash: hashHex,
      encryptedGeminiKey: "",
      keyHint: "",
      prefs: { outputFormat: "unicode", boostInk: true, upscale: true, pageLabels: false },
      createdAt: new Date().toISOString(),
    };
    await kvPutJson(env, `user:${uid}`, user);
    await kvPutJson(env, emailKey, { uid });

    const token = await signSessionToken(
      { uid: user.uid, exp: Date.now() + SESSION_TTL_SEC * 1000 },
      env
    );
    return jsonResponse(
      { ok: true, user: sanitizeUserProfile(user), persistentAuth: Boolean(getAuthKv(env)) },
      200,
      { "Set-Cookie": buildSessionCookie(request, token) }
    );
  }

  if (action === "login") {
    if (!existingIdx?.uid) {
      return jsonResponse({ ok: false, error: "Incorrect email or password." }, 401);
    }
    const user = await kvGetJson(env, `user:${existingIdx.uid}`);
    if (!user) {
      return jsonResponse({ ok: false, error: "Incorrect email or password." }, 401);
    }
    if (!user.passwordHash || !user.passwordSalt) {
      return jsonResponse(
        { ok: false, error: "This email uses Google Sign-In. Click 'Continue with Google' above." },
        401
      );
    }
    const check = await hashPassword(password, user.passwordSalt);
    if (!constantTimeEqual(check.hashHex, user.passwordHash)) {
      return jsonResponse({ ok: false, error: "Incorrect email or password." }, 401);
    }

    const token = await signSessionToken(
      { uid: user.uid, exp: Date.now() + SESSION_TTL_SEC * 1000 },
      env
    );
    return jsonResponse(
      { ok: true, user: sanitizeUserProfile(user), persistentAuth: Boolean(getAuthKv(env)) },
      200,
      { "Set-Cookie": buildSessionCookie(request, token) }
    );
  }

  return jsonResponse({ ok: false, error: "Unsupported auth action." }, 400);
}

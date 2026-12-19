/**
 * Cloudflare Pages Function: /api/ocr
 *
 * Runs Handwriting / AI Vision OCR using the site owner's single server-side
 * GEMINI_API_KEY secret (never sent to or readable by the browser).
 */

import { decryptSecret, readAuthenticatedUser } from "./auth.js";

const OCR_PROMPT_UNICODE =
  "Transcribe EVERY line, heading, numbered item, branch, and handwritten label in this image completely from top to bottom. Include cursive and handwritten notes verbatim, preserving original script and language (English, Hindi, Tamil, or other Unicode characters) without translating. Preserve line breaks and list numbers. NEVER use LaTeX syntax, $ dollar signs, \\begin{bmatrix}, \\frac, or backslash commands — output ONLY pure plain Unicode text (e.g., write x², -36, |A|, ±, √, ∫, ∑, ≤, ≥, ≠, ÷, ×). For matrices and determinants, draw aligned multi-line Unicode box brackets (⎡ ... ⎤ / ⎢ ... ⎥ / ⎣ ... ⎦, or | ... | for determinants) with each row on its own line. Do not stop early, summarize, or omit lines. Output ONLY the transcribed text with no commentary or markdown code fences.";

const OCR_PROMPT_LATEX =
  "Transcribe EVERY line, heading, numbered item, branch, and handwritten label in this image completely from top to bottom. Include cursive and handwritten notes verbatim, preserving original script/language, line breaks, and MCQ options cleanly. Format ALL mathematical expressions, powers, fractions, roots, integrals, and matrices using clean standard LaTeX ($...$ inline and $$...$$ for display equations/matrices with \\begin{bmatrix}...\\end{bmatrix}, \\frac{...}{...}, \\pm, etc.) so it can be pasted directly into Microsoft Word, Notion, or Overleaf. Do not stop early, summarize, or omit lines. Output ONLY the transcribed text with no commentary or markdown code fences.";

const OCR_PROMPT_TABLE =
  "Transcribe EVERY line, heading, and table in this image completely from top to bottom. Represent EVERY table, marksheet, schedule, invoice, or multi-column grid as clean GitHub-Flavored Markdown tables using | Column 1 | Column 2 | rows with a | --- | --- | separator line and one row per line. Preserve empty cells as | | cleanly and keep original Unicode text (English, Hindi, Tamil, currency/math symbols). Output ONLY the transcribed text and Markdown tables with no commentary or markdown code fences.";

const OCR_PROMPT_MARKDOWN =
  "Transcribe EVERY line, heading, list, table, code snippet, and equation in this image completely from top to bottom as clean Notion/Obsidian-ready Markdown. Use # / ## headings for titles and section headers, - or 1. for bullet/numbered lists, fenced ``` code blocks for code, | Column 1 | Column 2 | GitHub-Flavored Markdown tables for any tables, and standard $...$ inline / $$...$$ display LaTeX for mathematical equations and matrices. Preserve original script/language (English, Hindi, Tamil, etc.) verbatim. Output ONLY the Markdown note itself with no conversational preamble and no outer ```markdown wrapper.";

export function getOcrPrompt(mathFormat = "unicode", sourceLang = "Auto", translateTo = "Off") {
  let base = OCR_PROMPT_UNICODE;
  if (mathFormat === "latex") base = OCR_PROMPT_LATEX;
  else if (mathFormat === "table") base = OCR_PROMPT_TABLE;
  else if (mathFormat === "markdown") base = OCR_PROMPT_MARKDOWN;

  const cleanSrc = String(sourceLang || "Auto").trim();
  const cleanTrans = String(translateTo || "Off").trim();
  const srcHint =
    cleanSrc && cleanSrc !== "Auto"
      ? ` The primary script/language in the image is ${cleanSrc} — recognize its characters accurately.`
      : "";
  const transHint =
    cleanTrans && cleanTrans !== "Off"
      ? ` After reading, TRANSLATE the entire extracted text naturally and accurately into ${cleanTrans}, keeping headings, bullet lists, tables, and mathematical equations intact. Output ONLY the ${cleanTrans} translation.`
      : "";
  return base + srcHint + transHint;
}

export function stripOuterMarkdownFence(text) {
  const s = String(text || "").trim();
  const m = /^```(?:markdown|md)?\s*\r?\n([\s\S]*?)\r?\n```$/i.exec(s);
  return m ? m[1].trim() : s;
}

export function convertLatexMathToUnicode(text) {
  let s = String(text || "");
  if (!s.trim()) return "";

  const formatInline = (expr) =>
    String(expr || "")
      .replace(/\\frac\{([A-Za-z0-9]+)\}\{([A-Za-z0-9]+)\}/g, "$1/$2")
      .replace(/\\frac\{([^{}]+)\}\{([^{}]+)\}/g, "($1)/($2)")
      .replace(/\\sqrt\{([^{}]+)\}/g, "√($1)")
      .replace(/\\pm\b/g, "±")
      .replace(/\\mp\b/g, "∓")
      .replace(/\\times\b/g, "×")
      .replace(/\\div\b/g, "÷")
      .replace(/\\cdot\b/g, "·")
      .replace(/\\leq?\b/g, "≤")
      .replace(/\\geq?\b/g, "≥")
      .replace(/\\neq?\b/g, "≠")
      .replace(/\\approx\b/g, "≈")
      .replace(/\\rightarrow\b|\\to\b/g, "→")
      .replace(/\\Rightarrow\b/g, "⇒")
      .replace(/\\infty\b/g, "∞")
      .replace(/\\int\b/g, "∫")
      .replace(/\\sum\b/g, "∑")
      .replace(/\\prod\b/g, "∏")
      .replace(/\\pi\b/g, "π")
      .replace(/\\theta\b/g, "θ")
      .replace(/\\alpha\b/g, "α")
      .replace(/\\beta\b/g, "β")
      .replace(/\\Delta\b/g, "Δ")
      .replace(/\^\{-1\}/g, "⁻¹")
      .replace(/\^\{?0\}?/g, "⁰")
      .replace(/\^\{?1\}?/g, "¹")
      .replace(/\^\{?2\}?/g, "²")
      .replace(/\^\{?3\}?/g, "³")
      .replace(/_\{?0\}?/g, "₀")
      .replace(/_\{?1\}?/g, "₁")
      .replace(/_\{?2\}?/g, "₂")
      .replace(/_\{?3\}?/g, "₃");

  s = s
    .replace(/\$\$([^$]{1,1200}?)\$\$/g, "$1")
    .replace(/\$([^$\r\n]{1,300}?)\$/g, "$1")
    .replace(/\$([^$]{1,600}?\\end\{[^}]+\}[^$\r\n]*)\$/g, "$1");

  const matRe = /\\begin\{(bmatrix|pmatrix|vmatrix|Bmatrix|matrix)\}([\s\S]*?)\\end\{\1\}/;
  let guard = 0;
  while (matRe.test(s) && guard++ < 12) {
    const m = matRe.exec(s);
    const kind = m[1];
    const rawRows = m[2].split(/\\\\/).map((r) => r.trim()).filter(Boolean);
    const parsedRows = rawRows.map((rr) => rr.split("&").map((c) => formatInline(c.trim()).trim()));
    const colCount = parsedRows.reduce((mx, r) => Math.max(mx, r.length), 0);
    const widths = Array(colCount).fill(0);
    for (const cells of parsedRows) {
      for (let c = 0; c < cells.length; c++) widths[c] = Math.max(widths[c], cells[c].length);
    }
    const lineStart = s.lastIndexOf("\n", Math.max(0, m.index - 1));
    const colOffset = lineStart >= 0 ? m.index - lineStart - 1 : m.index;
    const indent = " ".repeat(Math.max(0, Math.min(24, colOffset)));
    const rowTotal = parsedRows.length;
    const rendered = parsedRows.map((cells, r) => {
      const inner = Array.from({ length: colCount }, (_, c) => (cells[c] || "").padStart(widths[c])).join("  ");
      let lb = "[", rb = "]";
      if (kind === "vmatrix") { lb = "|"; rb = "|"; }
      else if (kind === "pmatrix") {
        if (rowTotal === 1) { lb = "("; rb = ")"; }
        else if (r === 0) { lb = "⎛"; rb = "⎞"; }
        else if (r === rowTotal - 1) { lb = "⎝"; rb = "⎠"; }
        else { lb = "⎜"; rb = "⎟"; }
      } else if (rowTotal > 1) {
        if (r === 0) { lb = "⎡"; rb = "⎤"; }
        else if (r === rowTotal - 1) { lb = "⎣"; rb = "⎦"; }
        else { lb = "⎢"; rb = "⎥"; }
      }
      return `${r === 0 ? "" : indent}${lb} ${inner} ${rb}`;
    });
    s = s.slice(0, m.index) + rendered.join("\n") + s.slice(m.index + m[0].length);
  }

  s = formatInline(s);
  return s.trim();
}

const ALLOWED_MIMES = new Set(["image/jpeg", "image/png", "image/webp"]);
const MAX_BASE64_CHARS = 9_500_000;
const MODEL_CACHE_TTL_MS = 6 * 60 * 60 * 1000;

let cachedModels = null;
let cachedModelsAt = 0;

function jsonResponse(data, status = 200) {
  return new Response(JSON.stringify(data), {
    status,
    headers: {
      "Content-Type": "application/json; charset=utf-8",
      "Cache-Control": "no-store",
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

function getUtcDayKey(ip) {
  const day = new Date().toISOString().slice(0, 10);
  return `rl:${day}:${ip}`;
}

async function readDailyCount(env, key) {
  if (env.RATE_LIMIT_KV) {
    const raw = await env.RATE_LIMIT_KV.get(key);
    return raw ? parseInt(raw, 10) || 0 : 0;
  }
  const cache = caches.default;
  const cacheReq = new Request(`https://rate-limit.internal/${encodeURIComponent(key)}`);
  const hit = await cache.match(cacheReq);
  if (!hit) return 0;
  const val = parseInt(await hit.text(), 10);
  return Number.isFinite(val) ? val : 0;
}

async function writeDailyCount(env, key, nextCount) {
  if (env.RATE_LIMIT_KV) {
    await env.RATE_LIMIT_KV.put(key, String(nextCount), { expirationTtl: 90000 });
    return;
  }
  const cache = caches.default;
  const cacheReq = new Request(`https://rate-limit.internal/${encodeURIComponent(key)}`);
  await cache.put(
    cacheReq,
    new Response(String(nextCount), {
      headers: { "Cache-Control": "max-age=86400" },
    })
  );
}

export function extractGeminiText(data) {
  const candidate = data?.candidates?.[0];
  const parts = candidate?.content?.parts;
  if (!Array.isArray(parts)) return "";
  return parts
    .filter((p) => !p?.thought && typeof p?.text === "string")
    .map((p) => p.text)
    .join("")
    .trim();
}

export function rankGeminiModels(availableIds) {
  const excluded =
    /(-tts|-image|nano-banana|lyria|robotics|computer-use|deep-research|transcribe|antigravity|embedding|aqa|imagen|veo)/i;
  const scored = [];

  for (const rawId of availableIds || []) {
    if (!rawId) continue;
    const id = String(rawId).replace(/^models\//, "").trim().toLowerCase();
    if (!id || excluded.test(id) || !/^(gemini|gemma)/.test(id)) continue;

    let verScore = 0;
    const verMatch = id.match(/(\d+)(?:\.(\d+))?/);
    if (verMatch) {
      verScore = parseInt(verMatch[1], 10) * 100 + (verMatch[2] ? parseInt(verMatch[2], 10) : 0);
    }

    let score = 0;
    if (id === "gemini-flash-lite-latest") score = 1_000_000;
    else if (id === "gemini-flash-latest") score = 990_000;
    else if (/^gemini-.*flash-lite/.test(id) && !/(preview|omni)/.test(id))
      score = 810_000 + verScore * 20;
    else if (/^gemini-.*flash/.test(id) && !/(preview|omni)/.test(id))
      score = 800_000 + verScore * 20;
    else if (/^gemini-.*flash/.test(id) && !/omni/.test(id))
      score = 600_000 + verScore * 20;
    else if (id === "gemini-pro-latest") score = 550_000;
    else if (/^gemini-.*pro/.test(id) && !/preview/.test(id))
      score = 500_000 + verScore * 20;
    else if (id.startsWith("gemini-")) score = 400_000 + verScore * 20;
    else if (id.startsWith("gemma-")) score = 200_000 + verScore * 20;

    if (score > 0) scored.push({ id, score });
  }

  scored.sort((a, b) => b.score - a.score || a.id.localeCompare(b.id));
  const unique = [];
  for (const item of scored) {
    if (!unique.includes(item.id)) unique.push(item.id);
  }
  for (const fb of [
    "gemini-flash-lite-latest",
    "gemini-flash-latest",
    "gemini-2.5-flash-lite",
    "gemini-2.5-flash",
  ]) {
    if (!unique.includes(fb)) unique.push(fb);
  }
  return unique.slice(0, 6);
}

export function buildGenerationConfig(modelId) {
  const cfg = {
    temperature: 0.1,
    maxOutputTokens: 8192,
  };
  const id = String(modelId || "").toLowerCase();
  if (id.includes("2.5")) {
    cfg.thinkingConfig = { thinkingBudget: 0 };
  } else if (/gemini-3\./.test(id)) {
    cfg.thinkingConfig = { thinkingLevel: "minimal" };
  }
  return cfg;
}

const FAST_DEFAULT_MODELS = ["gemini-flash-lite-latest", "gemini-flash-latest"];

async function discoverFallbackModels(apiKey) {
  const now = Date.now();
  if (cachedModels && now - cachedModelsAt < MODEL_CACHE_TTL_MS) {
    return cachedModels;
  }

  let discovered = [];
  try {
    const res = await fetch(
      `https://generativelanguage.googleapis.com/v1beta/models?key=${encodeURIComponent(apiKey)}`
    );
    if (res.ok) {
      const data = await res.json();
      discovered = (data.models || [])
        .filter((m) => (m.supportedGenerationMethods || []).includes("generateContent"))
        .map((m) => m.name);
    }
  } catch {
    // Fall back gracefully
  }

  cachedModels = rankGeminiModels(discovered);
  cachedModelsAt = now;
  return cachedModels;
}

async function verifyTurnstile(secret, token, ip) {
  const form = new URLSearchParams();
  form.set("secret", secret);
  form.set("response", token);
  form.set("remoteip", ip);

  const res = await fetch("https://challenges.cloudflare.com/turnstile/v0/siteverify", {
    method: "POST",
    body: form,
  });
  if (!res.ok) return false;
  const data = await res.json();
  return Boolean(data.success);
}

export async function onRequestPost(context) {
  const { request, env } = context;

  let body;
  try {
    body = await request.json();
  } catch {
    return jsonResponse({ error: "Invalid JSON request body." }, 400);
  }

  let userSavedKey = "";
  const useSavedAccountKey = Boolean(body?.useSavedAccountKey);
  if (useSavedAccountKey) {
    const authUser = await readAuthenticatedUser(request, env);
    if (authUser?.encryptedGeminiKey) {
      userSavedKey = (await decryptSecret(authUser.encryptedGeminiKey, env)).trim();
    }
  }

  const serverApiKey = (env.GEMINI_API_KEY || "").trim();
  const apiKey = userSavedKey || serverApiKey;
  const usingUserSavedKey = Boolean(userSavedKey);

  if (!apiKey) {
    return jsonResponse(
      {
        error:
          "Free server AI Vision is not configured yet on this deployment. You can still use Unlimited Printed/PDF OCR, or paste your own Gemini API key (stays in this tab only).",
        code: "SERVER_KEY_MISSING",
      },
      503
    );
  }

  const reqMode = String(body?.mode || "ocr").trim().toLowerCase();
  const sourceLang = String(body?.sourceLang || "Auto").trim().slice(0, 48);
  const translateTo = String(body?.translateTo || "Off").trim().slice(0, 48);
  const textToTranslate = reqMode === "translate" ? String(body?.textToTranslate || "").trim() : "";

  const imageBase64 = String(body?.imageBase64 || "").replace(/^data:[^;]+;base64,/, "").trim();
  const mimeType = String(body?.mimeType || "image/jpeg").trim().toLowerCase();
  const rawFormat = String(body?.mathFormat || "").trim().toLowerCase();
  const mathFormat =
    rawFormat === "latex"
      ? "latex"
      : rawFormat === "table"
      ? "table"
      : rawFormat === "markdown"
      ? "markdown"
      : "unicode";

  if (reqMode === "translate") {
    if (!textToTranslate || textToTranslate.length > 30000) {
      return jsonResponse({ error: "Please provide extracted text (under 30,000 characters) to translate." }, 400);
    }
    if (!translateTo || translateTo === "Off") {
      return jsonResponse({ error: "Please choose a target language to translate into." }, 400);
    }
  } else {
    if (!imageBase64 || !ALLOWED_MIMES.has(mimeType)) {
      return jsonResponse({ error: "Please upload a valid PNG, JPG, or WebP image." }, 400);
    }
    if (imageBase64.length > MAX_BASE64_CHARS) {
      return jsonResponse(
        { error: "Image is too large for web upload. Try cropping or reducing resolution." },
        413
      );
    }
  }

  const ip = getClientIp(request);

  if (!usingUserSavedKey && env.TURNSTILE_SECRET_KEY) {
    const token = String(body?.turnstileToken || "");
    if (!token || !(await verifyTurnstile(env.TURNSTILE_SECRET_KEY, token, ip))) {
      return jsonResponse(
        { error: "Human verification failed or expired. Please refresh and try again." },
        403
      );
    }
  }

  const dailyLimit = Math.max(1, parseInt(env.FREE_DAILY_LIMIT || "5", 10) || 5);
  const key = getUtcDayKey(ip);
  const currentCount = usingUserSavedKey ? 0 : await readDailyCount(env, key);

  if (!usingUserSavedKey && currentCount >= dailyLimit) {
    return jsonResponse(
      {
        error: `Daily free Handwriting AI limit reached (${dailyLimit} scans/day). Paste your own Gemini API key or sign in to use a saved key.`,
        code: "QUOTA_EXCEEDED",
        dailyLimit,
        remaining: 0,
      },
      429
    );
  }

  // Start directly with cached or fast rolling aliases in 1 HTTP hop (no ListModels cold-start delay)
  const initialModels =
    cachedModels && Date.now() - cachedModelsAt < MODEL_CACHE_TTL_MS
      ? cachedModels
      : FAST_DEFAULT_MODELS;

  const baseContents =
    reqMode === "translate"
      ? [
          {
            parts: [
              {
                text: `Translate the following extracted text naturally and accurately into ${translateTo}. Preserve headings, Markdown formatting, table columns, and math symbols cleanly. Output ONLY the ${translateTo} translation without commentary.\n\n${textToTranslate}`,
              },
            ],
          },
        ]
      : [
          {
            parts: [
              { text: getOcrPrompt(mathFormat, sourceLang, translateTo) },
              { inline_data: { mime_type: mimeType, data: imageBase64 } },
            ],
          },
        ];

  let lastStatus = 502;
  let lastMessage = "AI Vision service is temporarily busy. Please try again in a moment.";
  const tried = new Set();

  async function tryModelsList(modelsList) {
    for (const model of modelsList) {
      if (tried.has(model)) continue;
      tried.add(model);

      const endpoint = `https://generativelanguage.googleapis.com/v1beta/models/${encodeURIComponent(
        model
      )}:generateContent?key=${encodeURIComponent(apiKey)}`;

      try {
        const resp = await fetch(endpoint, {
          method: "POST",
          headers: { "Content-Type": "application/json" },
          body: JSON.stringify({
            contents: baseContents,
            generationConfig: buildGenerationConfig(model),
          }),
        });

        if (resp.ok) {
          const data = await resp.json();
          const rawText = extractGeminiText(data);
          const text =
            mathFormat === "latex"
              ? rawText
              : mathFormat === "markdown"
              ? stripOuterMarkdownFence(rawText)
              : convertLatexMathToUnicode(rawText);
          const finishReason = data?.candidates?.[0]?.finishReason || "";
          const nextCount = usingUserSavedKey ? currentCount : currentCount + 1;
          if (!usingUserSavedKey) {
            await writeDailyCount(env, key, nextCount);
          }
          return jsonResponse({
            text,
            modelUsed: model,
            finishReason,
            dailyLimit,
            remaining: usingUserSavedKey ? null : Math.max(0, dailyLimit - nextCount),
            usedAccountKey: usingUserSavedKey,
          });
        }

        lastStatus = resp.status;
        if (resp.status === 401 || resp.status === 403) {
          lastMessage =
            "Server AI key was declined by Google. Please notify the site owner or enter your own Gemini key for this tab.";
          return null;
        }
        if (resp.status === 429) {
          lastMessage =
            "Free AI server capacity is temporarily busy. Wait a minute, switch to Unlimited Printed/PDF OCR, or use your own Gemini key in this tab.";
        } else if (resp.status === 503) {
          lastMessage = "AI Vision servers are briefly overloaded. Retrying shortly usually works.";
        } else {
          const errJson = await resp.json().catch(() => null);
          if (errJson?.error?.message) {
            lastMessage = "AI Vision could not process this image cleanly right now.";
          }
        }
      } catch {
        lastStatus = 502;
        lastMessage = "Could not reach AI Vision servers. Please check your connection and retry.";
      }
    }
    return null;
  }

  const fastHit = await tryModelsList(initialModels);
  if (fastHit) return fastHit;

  if (apiKey.startsWith("AQ.")) {
    for (const vm of ["gemini-flash-lite-latest", "gemini-flash-latest", "gemini-2.5-flash"]) {
      const vUrl = `https://aiplatform.googleapis.com/v1/publishers/google/models/${encodeURIComponent(
        vm
      )}:generateContent?key=${encodeURIComponent(apiKey)}`;
      try {
        const resp = await fetch(vUrl, {
          method: "POST",
          headers: { "Content-Type": "application/json" },
          body: JSON.stringify({
            contents: baseContents,
            generationConfig: buildGenerationConfig(vm),
          }),
        });
        if (resp.ok) {
          const data = await resp.json();
          const rawText = extractGeminiText(data);
          const text =
            mathFormat === "latex"
              ? rawText
              : mathFormat === "markdown"
              ? stripOuterMarkdownFence(rawText)
              : convertLatexMathToUnicode(rawText);
          const finishReason = data?.candidates?.[0]?.finishReason || "";
          const nextCount = usingUserSavedKey ? currentCount : currentCount + 1;
          if (!usingUserSavedKey) {
            await writeDailyCount(env, key, nextCount);
          }
          return jsonResponse({
            text,
            modelUsed: vm,
            finishReason,
            dailyLimit,
            remaining: usingUserSavedKey ? null : Math.max(0, dailyLimit - nextCount),
            usedAccountKey: usingUserSavedKey,
          });
        }
        lastStatus = resp.status;
      } catch {}
    }
  }

  if (lastStatus !== 401 && lastStatus !== 403) {
    const discovered = await discoverFallbackModels(apiKey);
    const fbHit = await tryModelsList(discovered);
    if (fbHit) return fbHit;
  }

  return jsonResponse(
    {
      error: lastMessage,
      dailyLimit,
      remaining: Math.max(0, dailyLimit - currentCount),
    },
    lastStatus >= 400 && lastStatus < 600 ? lastStatus : 502
  );
}

/**
 * Cloudflare Pages Function: /api/download
 *
 * Prompts visitors with optional login benefits before downloading native apps,
 * while permitting explicit guest downloads (`?guest=1`).
 */

import { jsonResponse, readAuthenticatedUser } from "./auth.js";

const RELEASE_TAG = "v1.9.0";
const DOWNLOAD_TARGETS = {
  win: `https://github.com/rawh00l/multi-page-screen-ocr/releases/download/${RELEASE_TAG}/MLPocr-Setup.exe`,
  "win-zip": `https://github.com/rawh00l/multi-page-screen-ocr/releases/download/${RELEASE_TAG}/Multi-Page-Screen-OCR-win.zip`,
  arm64: `https://github.com/rawh00l/multi-page-screen-ocr/releases/download/${RELEASE_TAG}/MultiPageScreenOCR-arm64-v8a.apk`,
  armv7: `https://github.com/rawh00l/multi-page-screen-ocr/releases/download/${RELEASE_TAG}/MultiPageScreenOCR-armeabi-v7a.apk`,
  x86_64: `https://github.com/rawh00l/multi-page-screen-ocr/releases/download/${RELEASE_TAG}/MultiPageScreenOCR-x86_64.apk`,
  ext: `https://github.com/rawh00l/multi-page-screen-ocr/releases/download/${RELEASE_TAG}/MLPocr-Web-Clipper-Extension.zip`,
  release: `https://github.com/rawh00l/multi-page-screen-ocr/releases/tag/${RELEASE_TAG}`,
};

export async function onRequestGet(context) {
  const { request, env } = context;
  const reqUrl = new URL(request.url);
  const asset = String(reqUrl.searchParams.get("asset") || "win").trim().toLowerCase();
  const targetUrl = DOWNLOAD_TARGETS[asset] || DOWNLOAD_TARGETS.win;
  const allowGuest = reqUrl.searchParams.get("guest") === "1";
  const wantsJson =
    reqUrl.searchParams.get("format") === "json" ||
    (request.headers.get("Accept") || "").includes("application/json");

  const user = await readAuthenticatedUser(request, env);
  if (!user && !allowGuest) {
    if (wantsJson) {
      return jsonResponse(
        {
          ok: false,
          code: "AUTH_PROMPT",
          guestUrl: `/api/download?asset=${encodeURIComponent(asset)}&guest=1`,
          error: "Optional sign-in available, or download directly as Guest with ?guest=1.",
        },
        401
      );
    }
    return Response.redirect(
      `${reqUrl.origin}/?auth=prompt&asset=${encodeURIComponent(asset)}#downloads`,
      302
    );
  }

  if (wantsJson) {
    return jsonResponse({ ok: true, asset, guest: !user, url: targetUrl });
  }
  return Response.redirect(targetUrl, 302);
}

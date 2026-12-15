/**
 * Cloudflare Pages Function: /api/download
 *
 * Gates native desktop/Android installer downloads behind authenticated user accounts
 * while leaving Web OCR accessible without login.
 */

import { jsonResponse, readAuthenticatedUser } from "./auth.js";

const RELEASE_TAG = "v1.8.1";
const DOWNLOAD_TARGETS = {
  win: `https://github.com/rawh00l/multi-page-screen-ocr/releases/download/${RELEASE_TAG}/Multi-Page-Screen-OCR-win.zip`,
  arm64: `https://github.com/rawh00l/multi-page-screen-ocr/releases/download/${RELEASE_TAG}/MultiPageScreenOCR-arm64-v8a.apk`,
  armv7: `https://github.com/rawh00l/multi-page-screen-ocr/releases/download/${RELEASE_TAG}/MultiPageScreenOCR-armeabi-v7a.apk`,
  x86_64: `https://github.com/rawh00l/multi-page-screen-ocr/releases/download/${RELEASE_TAG}/MultiPageScreenOCR-x86_64.apk`,
  release: `https://github.com/rawh00l/multi-page-screen-ocr/releases/tag/${RELEASE_TAG}`,
};

export async function onRequestGet(context) {
  const { request, env } = context;
  const reqUrl = new URL(request.url);
  const asset = String(reqUrl.searchParams.get("asset") || "win").trim().toLowerCase();
  const targetUrl = DOWNLOAD_TARGETS[asset] || DOWNLOAD_TARGETS.win;
  const wantsJson =
    reqUrl.searchParams.get("format") === "json" ||
    (request.headers.get("Accept") || "").includes("application/json");

  const user = await readAuthenticatedUser(request, env);
  if (!user) {
    if (wantsJson) {
      return jsonResponse(
        {
          ok: false,
          code: "AUTH_REQUIRED",
          error: "Please create a free account or sign in (Google or Email) to download MLPocr apps.",
        },
        401
      );
    }
    return Response.redirect(
      `${reqUrl.origin}/?auth=required&asset=${encodeURIComponent(asset)}#downloads`,
      302
    );
  }

  if (wantsJson) {
    return jsonResponse({ ok: true, asset, url: targetUrl });
  }
  return Response.redirect(targetUrl, 302);
}

// Background Service Worker for MLPocr Web Clipper (MV3)

async function cropCapturedDataUrl(fullDataUrl, rect, dpr) {
  const resp = await fetch(fullDataUrl);
  const blob = await resp.blob();
  const bmp = await createImageBitmap(blob);

  const scale = Number(dpr) > 0 ? Number(dpr) : 1;
  const sx = Math.max(0, Math.min(bmp.width - 1, Math.round(rect.x * scale)));
  const sy = Math.max(0, Math.min(bmp.height - 1, Math.round(rect.y * scale)));
  const sw = Math.max(4, Math.min(bmp.width - sx, Math.round(rect.width * scale)));
  const sh = Math.max(4, Math.min(bmp.height - sy, Math.round(rect.height * scale)));

  const canvas = new OffscreenCanvas(sw, sh);
  const ctx = canvas.getContext("2d");
  ctx.drawImage(bmp, sx, sy, sw, sh, 0, 0, sw, sh);
  bmp.close();

  const outBlob = await canvas.convertToBlob({ type: "image/png" });
  const buf = await outBlob.arrayBuffer();
  const bytes = new Uint8Array(buf);
  let bin = "";
  const chunk = 0x8000;
  for (let i = 0; i < bytes.length; i += chunk) {
    bin += String.fromCharCode.apply(null, bytes.subarray(i, i + chunk));
  }
  return "data:image/png;base64," + btoa(bin);
}

async function openOrFocusStudio() {
  const existing = await chrome.tabs.query({ url: "https://rahool.me/*" });
  if (existing && existing.length > 0) {
    const tab = existing[0];
    await chrome.tabs.update(tab.id, { active: true });
    if (tab.windowId) await chrome.windows.update(tab.windowId, { focused: true });
    try {
      await chrome.tabs.sendMessage(tab.id, { type: "MLPOCR_DELIVER_PENDING" });
    } catch {
      // Content bridge will read chrome.storage.local on focus/reload
    }
    return tab;
  }
  return await chrome.tabs.create({ url: "https://rahool.me/#clip=1" });
}

chrome.runtime.onMessage.addListener((msg, sender, sendResponse) => {
  if (!msg || !msg.type) return false;

  if (msg.type === "MLPOCR_CAPTURE_RECT") {
    (async () => {
      try {
        const winId = sender?.tab?.windowId ?? null;
        const fullDataUrl = await chrome.tabs.captureVisibleTab(winId, { format: "png" });
        const dataUrl = msg.rect
          ? await cropCapturedDataUrl(fullDataUrl, msg.rect, msg.dpr || 1)
          : fullDataUrl;

        const stored = await chrome.storage.local.get(["clipPrefs"]);
        const prefs = stored.clipPrefs || {};
        const title = (sender?.tab?.title || "webpage").replace(/[^\w.-]+/g, "_").slice(0, 32);
        const clip = {
          id: "clip-" + Date.now(),
          name: `clip-${title}.png`,
          dataUrl,
          format: prefs.format || "unicode",
          lang: prefs.lang || "Auto",
          translateTo: prefs.translateTo || "Off",
          autoOpen: prefs.autoOpen !== false,
          ts: Date.now()
        };

        await chrome.storage.local.set({ pendingClip: clip, lastClip: clip });
        if (clip.autoOpen) {
          await openOrFocusStudio();
        }
        sendResponse({ ok: true });
      } catch (err) {
        sendResponse({ ok: false, error: err?.message || "Capture failed" });
      }
    })();
    return true;
  }

  if (msg.type === "MLPOCR_OPEN_STUDIO") {
    (async () => {
      await openOrFocusStudio();
      sendResponse({ ok: true });
    })();
    return true;
  }

  return false;
});

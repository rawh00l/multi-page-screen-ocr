document.addEventListener("DOMContentLoaded", async () => {
  const btnSnip = document.getElementById("btnSnipArea");
  const btnFull = document.getElementById("btnFullTab");
  const selFormat = document.getElementById("selFormat");
  const selTranslate = document.getElementById("selTranslate");
  const lastCard = document.getElementById("lastClipCard");
  const lastImg = document.getElementById("lastClipImg");
  const btnSend = document.getElementById("btnSendClip");
  const btnDownload = document.getElementById("btnDownloadClip");
  const statusEl = document.getElementById("statusMsg");

  const { clipPrefs, lastClip } = await chrome.storage.local.get(["clipPrefs", "lastClip"]);
  if (clipPrefs) {
    if (clipPrefs.format) selFormat.value = clipPrefs.format;
    if (clipPrefs.translateTo) selTranslate.value = clipPrefs.translateTo;
  }

  async function savePrefs() {
    await chrome.storage.local.set({
      clipPrefs: {
        format: selFormat.value,
        translateTo: selTranslate.value,
        autoOpen: true
      }
    });
  }

  selFormat.addEventListener("change", savePrefs);
  selTranslate.addEventListener("change", savePrefs);

  if (lastClip && lastClip.dataUrl) {
    lastImg.src = lastClip.dataUrl;
    lastCard.classList.remove("hidden");
  }

  btnSnip.addEventListener("click", async () => {
    await savePrefs();
    const [tab] = await chrome.tabs.query({ active: true, currentWindow: true });
    if (!tab || !tab.id || /^(chrome|edge|about):/i.test(tab.url || "")) {
      statusEl.textContent = "Cannot snip browser internal pages. Open a normal webpage or video tab.";
      return;
    }
    try {
      await chrome.scripting.executeScript({
        target: { tabId: tab.id },
        files: ["content-cropper.js"]
      });
      window.close();
    } catch (err) {
      statusEl.textContent = "Could not inject cropper on this page: " + (err?.message || "restricted");
    }
  });

  btnFull.addEventListener("click", async () => {
    await savePrefs();
    statusEl.textContent = "Capturing visible tab...";
    try {
      const [tab] = await chrome.tabs.query({ active: true, currentWindow: true });
      const dataUrl = await chrome.tabs.captureVisibleTab(tab?.windowId ?? null, { format: "png" });
      const title = (tab?.title || "webpage").replace(/[^\w.-]+/g, "_").slice(0, 32);
      const clip = {
        id: "clip-" + Date.now(),
        name: `tab-${title}.png`,
        dataUrl,
        format: selFormat.value,
        translateTo: selTranslate.value,
        autoOpen: true,
        ts: Date.now()
      };
      await chrome.storage.local.set({ pendingClip: clip, lastClip: clip });
      chrome.runtime.sendMessage({ type: "MLPOCR_OPEN_STUDIO" });
      window.close();
    } catch (err) {
      statusEl.textContent = "Capture blocked: " + (err?.message || "restricted tab");
    }
  });

  btnSend.addEventListener("click", async () => {
    if (!lastClip || !lastClip.dataUrl) return;
    await savePrefs();
    const updated = { ...lastClip, format: selFormat.value, translateTo: selTranslate.value };
    await chrome.storage.local.set({ pendingClip: updated });
    chrome.runtime.sendMessage({ type: "MLPOCR_OPEN_STUDIO" });
    window.close();
  });

  btnDownload.addEventListener("click", () => {
    if (!lastClip || !lastClip.dataUrl) return;
    const a = document.createElement("a");
    a.href = lastClip.dataUrl;
    a.download = lastClip.name || "mlpocr-clip.png";
    a.click();
  });
});

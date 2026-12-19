(() => {
  async function deliverPendingClip() {
    try {
      const { pendingClip } = await chrome.storage.local.get(["pendingClip"]);
      if (!pendingClip || !pendingClip.dataUrl) return;
      await chrome.storage.local.remove("pendingClip");
      window.postMessage(
        {
          type: "MLPOCR_CLIP_IMAGE",
          clip: pendingClip
        },
        "https://rahool.me"
      );
    } catch {
      // Ignore storage access errors
    }
  }

  deliverPendingClip();

  window.addEventListener("focus", () => {
    deliverPendingClip();
  });

  chrome.runtime.onMessage.addListener((msg) => {
    if (msg && msg.type === "MLPOCR_DELIVER_PENDING") {
      deliverPendingClip();
    }
  });
})();

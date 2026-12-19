(() => {
  if (window.__mlpocrCropperActive) return;
  window.__mlpocrCropperActive = true;

  const overlay = document.createElement("div");
  overlay.id = "mlpocr-clip-overlay";
  Object.assign(overlay.style, {
    position: "fixed",
    inset: "0",
    zIndex: "2147483647",
    background: "rgba(2, 6, 23, 0.36)",
    cursor: "crosshair",
    userSelect: "none"
  });

  const banner = document.createElement("div");
  banner.textContent = "MLPocr Web Clipper — Drag an area to OCR (Press Esc to cancel)";
  Object.assign(banner.style, {
    position: "fixed",
    top: "14px",
    left: "50%",
    transform: "translateX(-50%)",
    padding: "8px 14px",
    borderRadius: "999px",
    background: "#020617",
    color: "#f8fafc",
    border: "1px solid #38bdf8",
    fontFamily: "system-ui, -apple-system, Segoe UI, sans-serif",
    fontSize: "13px",
    fontWeight: "600",
    boxShadow: "0 8px 28px rgba(0,0,0,0.45)",
    pointerEvents: "none"
  });

  const box = document.createElement("div");
  Object.assign(box.style, {
    position: "fixed",
    border: "2px solid #38bdf8",
    background: "rgba(56, 189, 248, 0.14)",
    boxShadow: "0 0 0 9999px rgba(2, 6, 23, 0.25)",
    display: "none",
    pointerEvents: "none"
  });

  overlay.appendChild(banner);
  overlay.appendChild(box);
  document.documentElement.appendChild(overlay);

  let startX = 0;
  let startY = 0;
  let dragging = false;

  function cleanup() {
    window.__mlpocrCropperActive = false;
    window.removeEventListener("keydown", onKeyDown, true);
    overlay.remove();
  }

  function onKeyDown(e) {
    if (e.key === "Escape") {
      e.preventDefault();
      e.stopPropagation();
      cleanup();
    }
  }

  window.addEventListener("keydown", onKeyDown, true);

  overlay.addEventListener("mousedown", (e) => {
    if (e.button !== 0) return;
    dragging = true;
    startX = e.clientX;
    startY = e.clientY;
    box.style.left = startX + "px";
    box.style.top = startY + "px";
    box.style.width = "0px";
    box.style.height = "0px";
    box.style.display = "block";
  });

  overlay.addEventListener("mousemove", (e) => {
    if (!dragging) return;
    const x = Math.min(startX, e.clientX);
    const y = Math.min(startY, e.clientY);
    const w = Math.abs(e.clientX - startX);
    const h = Math.abs(e.clientY - startY);
    box.style.left = x + "px";
    box.style.top = y + "px";
    box.style.width = w + "px";
    box.style.height = h + "px";
    banner.textContent = `Selection: ${Math.round(w)} × ${Math.round(h)} px — Release to capture`;
  });

  overlay.addEventListener("mouseup", (e) => {
    if (!dragging) return;
    dragging = false;
    const x = Math.min(startX, e.clientX);
    const y = Math.min(startY, e.clientY);
    const width = Math.abs(e.clientX - startX);
    const height = Math.abs(e.clientY - startY);
    const dpr = window.devicePixelRatio || 1;
    cleanup();
    if (width < 8 || height < 8) return;

    requestAnimationFrame(() => {
      requestAnimationFrame(() => {
        chrome.runtime.sendMessage({
          type: "MLPOCR_CAPTURE_RECT",
          rect: { x, y, width, height },
          dpr
        });
      });
    });
  });
})();

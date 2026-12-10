(function () {
  const THEME_KEY = "mlpocr_theme";
  const root = document.documentElement;
  const themeBtn = document.getElementById("btnTheme");

  function resolveTheme(pref) {
    if (pref === "light" || pref === "dark") return pref;
    return window.matchMedia && window.matchMedia("(prefers-color-scheme: light)").matches
      ? "light"
      : "dark";
  }

  function applyTheme(pref) {
    const actual = resolveTheme(pref);
    root.setAttribute("data-theme", actual);
    if (themeBtn) {
      const labelMap = { auto: "Theme: Auto", light: "Theme: Light", dark: "Theme: Dark" };
      themeBtn.textContent = labelMap[pref] || "Theme: Auto";
    }
  }

  let currentPref = localStorage.getItem(THEME_KEY) || "auto";
  applyTheme(currentPref);

  if (themeBtn) {
    themeBtn.addEventListener("click", () => {
      const order = ["auto", "light", "dark"];
      currentPref = order[(order.indexOf(currentPref) + 1) % order.length];
      localStorage.setItem(THEME_KEY, currentPref);
      applyTheme(currentPref);
    });
  }

  // FAQ Accordions
  document.querySelectorAll(".faq-btn").forEach((btn) => {
    btn.addEventListener("click", () => {
      const item = btn.closest(".faq-item");
      if (!item) return;
      const open = item.classList.toggle("open");
      const icon = btn.querySelector(".faq-icon");
      if (icon) icon.textContent = open ? "−" : "+";
    });
  });

  // Smart OS Detection for Download Recommendation
  const recEl = document.getElementById("recommendedDownload");
  if (recEl) {
    const ua = navigator.userAgent || "";
    const isAndroid = /Android/i.test(ua);
    const isWin = /Windows/i.test(ua);
    const titleEl = recEl.querySelector("[data-rec-title]");
    const subEl = recEl.querySelector("[data-rec-sub]");
    const linkEl = recEl.querySelector("[data-rec-link]");

    if (isAndroid && titleEl && subEl && linkEl) {
      titleEl.textContent = "Recommended for Your Android Phone: MLPocr v1.6.0 (ARM64)";
      subEl.textContent =
        "Floating screen-capture bubble over any app, area crop, ML Kit offline print OCR & AI Vision (7.7 MB Play-Protect-safe release APK).";
      linkEl.href =
        "https://github.com/rawh00l/multi-page-screen-ocr/releases/download/v1.6.0/MultiPageScreenOCR-arm64-v8a.apk";
      linkEl.textContent = "Download Android APK (7.7 MB)";
    } else if (isWin && titleEl && subEl && linkEl) {
      titleEl.textContent = "Recommended for Your Windows PC: MLPocr v1.6.0 Desktop";
      subEl.textContent =
        "Auto-slide multi-page screen capture, region crop, clipboard paste, PDF queue & offline Windows OCR (143.4 KB portable ZIP).";
      linkEl.href =
        "https://github.com/rawh00l/multi-page-screen-ocr/releases/download/v1.6.0/Multi-Page-Screen-OCR-win.zip";
      linkEl.textContent = "Download Windows ZIP (143 KB)";
    }
  }
})();

(function () {
  const THEME_KEY = "mlpocr_theme";
  const root = document.documentElement;
  const themeBtn = document.getElementById("btnTheme");

  function resolveTheme(pref) {
    if (pref === "light" || pref === "dark") return pref;
    return window.matchMedia && window.matchMedia("(prefers-color-scheme: dark)").matches
      ? "dark"
      : "light";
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

  // Feature Switcher Tabs (Windows-inspired interactive workflow showcase)
  const tabBtns = document.querySelectorAll(".feature-tab");
  const tabStages = document.querySelectorAll(".feature-stage");
  tabBtns.forEach((btn) => {
    btn.addEventListener("click", () => {
      const target = btn.getAttribute("data-tab");
      tabBtns.forEach((b) => b.classList.toggle("active", b === btn));
      tabStages.forEach((st) => st.classList.toggle("active", st.id === target));
    });
  });

  // Optional Tab Key drawer toggle (keeps UI uncluttered until clicked)
  const toggleByokBtn = document.getElementById("btnToggleByokDrawer");
  const byokBar = document.getElementById("byokBar");
  if (toggleByokBtn && byokBar) {
    toggleByokBtn.addEventListener("click", () => {
      const hidden = byokBar.style.display === "none" || !byokBar.style.display;
      byokBar.style.display = hidden ? "flex" : "none";
      toggleByokBtn.textContent = hidden ? "Hide custom key" : "Use your own Gemini key";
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
      titleEl.textContent = "Built for your Android phone: MLPocr v1.6.0 (ARM64)";
      subEl.textContent =
        "Floating capture bubble over any reader app, area cropping, ML Kit offline print OCR, and AI Vision (7.7 MB release APK).";
      linkEl.href =
        "https://github.com/rawh00l/multi-page-screen-ocr/releases/download/v1.6.0/MultiPageScreenOCR-arm64-v8a.apk";
      linkEl.textContent = "Download APK (7.7 MB)";
    } else if (isWin && titleEl && subEl && linkEl) {
      titleEl.textContent = "Built for your Windows PC: MLPocr v1.6.0 Desktop";
      subEl.textContent =
        "Auto-slide multi-page screen capture, region selection, clipboard paste, PDF queue, and offline Windows OCR (143 KB portable ZIP).";
      linkEl.href =
        "https://github.com/rawh00l/multi-page-screen-ocr/releases/download/v1.6.0/Multi-Page-Screen-OCR-win.zip";
      linkEl.textContent = "Download Windows ZIP (143 KB)";
    }
  }
})();

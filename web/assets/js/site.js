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
      const order = ["auto", "dark", "light"];
      currentPref = order[(order.indexOf(currentPref) + 1) % order.length];
      localStorage.setItem(THEME_KEY, currentPref);
      applyTheme(currentPref);
    });
  }

  // Synchronized Workflow Tabs (Left editorial copy + Right pure-white contrast stage)
  const tabBtns = document.querySelectorAll(".feature-tab");
  const copyItems = document.querySelectorAll(".feature-copy-item");
  const stagePanels = document.querySelectorAll(".stage-panel");
  tabBtns.forEach((btn) => {
    btn.addEventListener("click", () => {
      const key = btn.getAttribute("data-tab");
      tabBtns.forEach((b) => b.classList.toggle("active", b === btn));
      copyItems.forEach((c) => c.classList.toggle("active", c.getAttribute("data-panel") === key));
      stagePanels.forEach((s) => s.classList.toggle("active", s.getAttribute("data-panel") === key));
    });
  });

  // Optional Tab Key drawer toggle
  const toggleByokBtn = document.getElementById("btnToggleByokDrawer");
  const byokBar = document.getElementById("byokBar");
  if (toggleByokBtn && byokBar) {
    toggleByokBtn.addEventListener("click", () => {
      const hidden = byokBar.style.display === "none" || !byokBar.style.display;
      byokBar.style.display = hidden ? "flex" : "none";
      toggleByokBtn.textContent = hidden ? "Hide custom key" : "Use your own Gemini key";
    });
  }

  // FAQ Accordions + Expand/Collapse All toggle (Microsoft FAQ pattern)
  const faqItems = Array.from(document.querySelectorAll(".faq-item"));
  const toggleAllBtn = document.getElementById("btnToggleAllFaq");

  function syncFaqToggleAllLabel() {
    if (!toggleAllBtn || faqItems.length === 0) return;
    const allOpen = faqItems.every((it) => it.classList.contains("open"));
    toggleAllBtn.textContent = allOpen ? "Collapse all −" : "Expand all +";
  }

  faqItems.forEach((item) => {
    const btn = item.querySelector(".faq-btn");
    if (!btn) return;
    btn.addEventListener("click", () => {
      const open = item.classList.toggle("open");
      const icon = btn.querySelector(".faq-icon");
      if (icon) icon.textContent = open ? "−" : "+";
      syncFaqToggleAllLabel();
    });
  });

  if (toggleAllBtn) {
    toggleAllBtn.addEventListener("click", () => {
      const shouldOpen = !faqItems.every((it) => it.classList.contains("open"));
      faqItems.forEach((item) => {
        item.classList.toggle("open", shouldOpen);
        const icon = item.querySelector(".faq-icon");
        if (icon) icon.textContent = shouldOpen ? "−" : "+";
      });
      syncFaqToggleAllLabel();
    });
  }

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
      titleEl.textContent = "Recommended for your Android phone — MLPocr v1.7.0 (ARM64)";
      subEl.textContent =
        "Obsidian Fluent UI, floating capture bubble over any reader app, area crop, ML Kit offline print OCR, and AI Vision (7.7 MB APK).";
      linkEl.href =
        "https://github.com/rawh00l/multi-page-screen-ocr/releases/download/v1.7.0/MultiPageScreenOCR-arm64-v8a.apk";
      linkEl.textContent = "Download APK (7.7 MB)";
    } else if (isWin && titleEl && subEl && linkEl) {
      titleEl.textContent = "Recommended for your Windows PC — MLPocr v1.7.0 Desktop";
      subEl.textContent =
        "Obsidian Fluent UI, auto-slide multi-page screen capture, region selection, clipboard paste, PDF queue, and offline Windows OCR.";
      linkEl.href =
        "https://github.com/rawh00l/multi-page-screen-ocr/releases/download/v1.7.0/Multi-Page-Screen-OCR-win.zip";
      linkEl.textContent = "Download Windows ZIP";
    }
  }
})();

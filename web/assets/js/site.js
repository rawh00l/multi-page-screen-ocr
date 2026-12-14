(function () {
  const THEME_KEY = "mlpocr_theme";
  const root = document.documentElement;
  const themeBtn = document.getElementById("btnTheme");

  // Keep top navigation active highlight synchronized with page path & hash
  const navLinks = Array.from(document.querySelectorAll(".nav-links a"));
  function syncActiveNav() {
    if (!navLinks.length) return;
    const path = (window.location.pathname || "/").replace(/\/index\.html$/, "/").replace(/\.html$/, "");
    const hash = window.location.hash || "";
    let matched = false;
    navLinks.forEach((a) => {
      let active = false;
      try {
        const u = new URL(a.href, window.location.origin);
        const linkPath = u.pathname.replace(/\/index\.html$/, "/").replace(/\.html$/, "");
        if (hash && u.hash === hash && linkPath === path) {
          active = true;
        } else if (!hash && !u.hash && linkPath === path) {
          active = true;
        }
      } catch {}
      if (active) matched = true;
      a.classList.toggle("active", active);
    });
    if (!matched && path === "/") {
      const homeLink = navLinks.find((a) => {
        try {
          const u = new URL(a.href, window.location.origin);
          return (u.pathname === "/" || u.pathname === "/index.html") && !u.hash;
        } catch {
          return false;
        }
      });
      if (homeLink) homeLink.classList.add("active");
    }
  }
  syncActiveNav();
  window.addEventListener("hashchange", syncActiveNav);
  navLinks.forEach((a) => a.addEventListener("click", () => setTimeout(syncActiveNav, 20)));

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
      titleEl.textContent = "Recommended for your Android phone — MLPocr v1.8.0 (ARM64)";
      subEl.textContent =
        "Obsidian Fluent UI, floating capture bubble, Table-to-CSV/Excel export, ML Kit offline print OCR, and AI Vision (7.7 MB APK).";
      linkEl.href =
        "https://github.com/rawh00l/multi-page-screen-ocr/releases/download/v1.8.0/MultiPageScreenOCR-arm64-v8a.apk";
      linkEl.textContent = "Download APK (7.7 MB)";
    } else if (isWin && titleEl && subEl && linkEl) {
      titleEl.textContent = "Recommended for your Windows PC — MLPocr v1.8.0 Desktop";
      subEl.textContent =
        "Terminal-free MLPocr.exe, auto-slide capture, Table-to-CSV/Excel export, animated OCR progress, PDF queue, and AI Vision.";
      linkEl.href =
        "https://github.com/rawh00l/multi-page-screen-ocr/releases/download/v1.8.0/Multi-Page-Screen-OCR-win.zip";
      linkEl.textContent = "Download Windows ZIP";
    }
  }

  // Reviews & Daily Feature Request Board (/api/feedback)
  const fbForm = document.getElementById("feedbackForm");
  const fbFeed = document.getElementById("feedbackFeedList");
  if (fbForm && fbFeed) {
    const starsWrap = document.getElementById("feedbackStars");
    const statsPill = document.getElementById("feedbackStatsPill");
    const statusEl = document.getElementById("fbStatus");
    const submitBtn = document.getElementById("fbSubmitBtn");
    const catEl = document.getElementById("fbCategory");
    const platEl = document.getElementById("fbPlatform");
    const nameEl = document.getElementById("fbName");
    const msgEl = document.getElementById("fbMessage");
    const hpEl = document.getElementById("fbWebsite");
    const filterBtns = Array.from(document.querySelectorAll("[data-fb-filter]"));
    const ideaBtns = Array.from(document.querySelectorAll("[data-fb-idea]"));

    let selectedRating = 0;
    let activeFilter = "All";
    let allItems = [];
    const votedLocal = new Set(JSON.parse(localStorage.getItem("mlpocr_fb_votes") || "[]"));

    function paintStars(val) {
      if (!starsWrap) return;
      starsWrap.querySelectorAll(".star-btn").forEach((b) => {
        const s = Number(b.getAttribute("data-star"));
        const on = s <= val;
        b.classList.toggle("active", on);
        b.setAttribute("aria-pressed", String(on));
      });
    }

    if (starsWrap) {
      starsWrap.querySelectorAll(".star-btn").forEach((b) => {
        b.addEventListener("click", () => {
          const clicked = Number(b.getAttribute("data-star")) || 0;
          selectedRating = selectedRating === clicked ? 0 : clicked;
          paintStars(selectedRating);
        });
      });
      paintStars(selectedRating);
    }

    ideaBtns.forEach((chip) => {
      chip.addEventListener("click", () => {
        const idea = chip.getAttribute("data-fb-idea") || "";
        if (catEl) catEl.value = "Feature Request";
        if (msgEl) {
          msgEl.value = idea;
          msgEl.focus();
        }
      });
    });

    filterBtns.forEach((btn) => {
      btn.addEventListener("click", () => {
        activeFilter = btn.getAttribute("data-fb-filter") || "All";
        filterBtns.forEach((x) => x.classList.toggle("active", x === btn));
        renderFeed();
      });
    });

    function formatShortDate(iso) {
      try {
        return new Date(iso).toLocaleDateString(undefined, { month: "short", day: "numeric" });
      } catch {
        return "";
      }
    }

    function updateStats(stats) {
      if (!statsPill) return;
      if (!stats || !stats.count) {
        statsPill.textContent = "Live Feedback • Be the first to rate or request";
        return;
      }
      const avgPart = stats.ratedCount ? `★ ${stats.averageRating} (${stats.ratedCount}) · ` : "";
      statsPill.textContent = `${avgPart}${stats.count} total post${stats.count === 1 ? "" : "s"}`;
    }

    function renderFeed() {
      fbFeed.textContent = "";
      const visible = activeFilter === "All" ? allItems : allItems.filter((it) => it.category === activeFilter);
      if (!visible.length) {
        const empty = document.createElement("div");
        empty.style.cssText = "color: var(--text-muted); font-size: 0.88rem; padding: 12px 0;";
        empty.textContent =
          activeFilter === "All"
            ? "No reviews or feature requests yet — submit the first one using the form!"
            : `No ${activeFilter.toLowerCase()} posts yet.`;
        fbFeed.appendChild(empty);
        return;
      }

      visible.forEach((item) => {
        const card = document.createElement("div");
        card.className = "feedback-item";

        const left = document.createElement("div");
        left.style.flex = "1";

        const meta = document.createElement("div");
        meta.className = "feedback-meta";

        const catBadge = document.createElement("span");
        catBadge.className = "feedback-badge";
        catBadge.textContent = item.category || "Feedback";
        meta.appendChild(catBadge);

        const platSpan = document.createElement("span");
        platSpan.textContent = item.platform || "Web";
        meta.appendChild(platSpan);

        if (item.rating >= 1 && item.rating <= 5) {
          const starsSpan = document.createElement("span");
          starsSpan.className = "feedback-stars";
          starsSpan.textContent = "★".repeat(item.rating) + "☆".repeat(5 - item.rating);
          meta.appendChild(starsSpan);
        }

        const authorSpan = document.createElement("span");
        authorSpan.textContent = `by ${item.name || "Anonymous User"} · ${formatShortDate(item.createdAt)}`;
        meta.appendChild(authorSpan);

        const msgP = document.createElement("p");
        msgP.style.cssText = "margin: 0; font-size: 0.9rem; color: var(--text); word-break: break-word;";
        msgP.textContent = item.message || "";

        left.appendChild(meta);
        left.appendChild(msgP);

        const upBtn = document.createElement("button");
        upBtn.type = "button";
        upBtn.className = "upvote-btn";
        const already = votedLocal.has(item.id);
        upBtn.disabled = already;
        upBtn.title = already ? "Already upvoted" : "Upvote this feedback";
        const arrow = document.createElement("span");
        arrow.textContent = "▲";
        const cnt = document.createElement("span");
        cnt.textContent = String(item.votes || 1);
        upBtn.appendChild(arrow);
        upBtn.appendChild(cnt);

        upBtn.addEventListener("click", async () => {
          upBtn.disabled = true;
          try {
            const res = await fetch("/api/feedback", {
              method: "POST",
              headers: { "Content-Type": "application/json" },
              body: JSON.stringify({ action: "upvote", id: item.id }),
            });
            const data = await res.json();
            if (res.ok && data.ok) {
              votedLocal.add(item.id);
              localStorage.setItem("mlpocr_fb_votes", JSON.stringify(Array.from(votedLocal).slice(-80)));
              allItems = Array.isArray(data.items) ? data.items : allItems;
              updateStats(data.stats);
              renderFeed();
            } else {
              if (statusEl) statusEl.textContent = data.error || "Could not upvote right now.";
            }
          } catch {
            upBtn.disabled = false;
          }
        });

        card.appendChild(left);
        card.appendChild(upBtn);
        fbFeed.appendChild(card);
      });
    }

    async function loadFeedback() {
      try {
        const res = await fetch("/api/feedback", { cache: "no-store" });
        const data = await res.json();
        if (res.ok && data.ok) {
          allItems = Array.isArray(data.items) ? data.items : [];
          updateStats(data.stats);
          renderFeed();
          return;
        }
      } catch {}
      updateStats({ count: 0, ratedCount: 0 });
      renderFeed();
    }

    fbForm.addEventListener("submit", async (e) => {
      e.preventDefault();
      const message = (msgEl?.value || "").trim();
      const category = catEl ? catEl.value : "Feature Request";
      if (category === "Review" && selectedRating < 1) {
        if (statusEl) statusEl.textContent = "Please choose a 1–5 star rating for a Review (or switch Category to Feature Request).";
        return;
      }
      if (message.length < 8) {
        if (statusEl) statusEl.textContent = "Please write at least 8 characters.";
        return;
      }
      if (submitBtn) submitBtn.disabled = true;
      if (statusEl) statusEl.textContent = "Submitting…";
      try {
        const res = await fetch("/api/feedback", {
          method: "POST",
          headers: { "Content-Type": "application/json" },
          body: JSON.stringify({
            action: "submit",
            category,
            platform: platEl ? platEl.value : "Web (rahool.me)",
            rating: selectedRating >= 1 ? selectedRating : null,
            name: nameEl ? nameEl.value.trim() : "",
            website: hpEl ? hpEl.value : "",
            message,
          }),
        });
        const data = await res.json();
        if (res.ok && data.ok) {
          allItems = Array.isArray(data.items) ? data.items : allItems;
          updateStats(data.stats);
          renderFeed();
          if (msgEl) msgEl.value = "";
          selectedRating = 0;
          paintStars(0);
          if (statusEl) statusEl.textContent = "Thank you! Your review / feature request is live.";
        } else {
          if (statusEl) statusEl.textContent = data.error || "Could not submit feedback.";
        }
      } catch {
        if (statusEl) statusEl.textContent = "Network error — please try again in a moment.";
      } finally {
        if (submitBtn) submitBtn.disabled = false;
      }
    });

    loadFeedback();
  }
})();

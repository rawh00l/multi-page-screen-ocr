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
    document.querySelectorAll("[data-flyout-theme]").forEach((b) => {
      b.classList.toggle("active", b.getAttribute("data-flyout-theme") === pref);
    });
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

  // Optional Tab Key drawer toggle (Sign-In Linked for BYOK Power Users)
  const toggleByokBtn = document.getElementById("btnToggleByokDrawer");
  const byokBar = document.getElementById("byokBar");
  if (toggleByokBtn && byokBar) {
    toggleByokBtn.addEventListener("click", () => {
      if (!authState.user) {
        openAuthModal({
          pendingOpenByok: true,
          gateMessage:
            "Sign in with Google or Email (3 sec) to use & save your own Gemini API key across sessions.",
        });
        return;
      }
      const hidden = byokBar.style.display === "none" || !byokBar.style.display;
      byokBar.style.display = hidden ? "flex" : "none";
      toggleByokBtn.textContent = hidden
        ? "Hide key panel"
        : authState.user?.hasSavedKey
        ? "Key Active (Manage)"
        : "Use your own Gemini key";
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
      titleEl.textContent = "Recommended for your Android phone — MLPocr v1.8.1 (ARM64)";
      subEl.textContent =
        "Markdown (.md) Notion/Obsidian export, floating capture bubble, Table-to-CSV/Excel, ML Kit offline print OCR, and AI Vision.";
      linkEl.href = "/api/download?asset=arm64";
      linkEl.setAttribute("data-download-asset", "arm64");
      linkEl.textContent = "Download APK (v1.8.1)";
    } else if (isWin && titleEl && subEl && linkEl) {
      titleEl.textContent = "Recommended for your Windows PC — MLPocr v1.8.1 Desktop";
      subEl.textContent =
        "Terminal-free MLPocr.exe, Markdown (.md) export, auto-slide capture, Table-to-CSV/Excel, animated OCR progress, PDF queue, and AI Vision.";
      linkEl.href = "/api/download?asset=win";
      linkEl.setAttribute("data-download-asset", "win");
      linkEl.textContent = "Download Windows v1.8.1";
    }
  }

  // Optional Account Auth (Minimal Signup/Login, Google Sign-In, App Download Gate & Saved Key Sync)
  const authState = {
    loaded: false,
    user: null,
    googleClientId: "",
    persistentAuth: true,
    pendingDownloadAsset: "",
    pendingOpenByok: false,
    isEditingKey: false,
    isEditingProfile: false,
    switchingAccount: false,
  };
  let authNavBtn = null;
  let authOverlay = null;
  let authModalCard = null;
  let gsiScriptLoading = false;

  function emitAuthChanged() {
    window.dispatchEvent(new CustomEvent("mlp:auth-changed", { detail: { ...authState } }));
  }

  function syncNavAuthLabel() {
    if (!authNavBtn) return;
    if (authState.user) {
      const shortName = String(authState.user.name || authState.user.email || "Account").slice(0, 14);
      authNavBtn.textContent = `Account: ${shortName}`;
      authNavBtn.classList.add("btn-primary");
    } else {
      authNavBtn.textContent = "Sign In";
      authNavBtn.classList.remove("btn-primary");
    }
  }

  const navContainer = document.querySelector(".nav-links");
  if (navContainer) {
    authNavBtn = document.createElement("button");
    authNavBtn.id = "btnAuthNav";
    authNavBtn.type = "button";
    authNavBtn.className = "btn btn-sm nav-auth-btn";
    authNavBtn.textContent = "Sign In";
    if (themeBtn && themeBtn.parentNode === navContainer) {
      navContainer.insertBefore(authNavBtn, themeBtn);
    } else {
      navContainer.appendChild(authNavBtn);
    }
    authNavBtn.addEventListener("click", () => openAuthModal({ tab: authState.user ? "account" : "signup" }));
  }

  function ensureAuthModalDom() {
    if (authOverlay) return;
    authOverlay = document.createElement("div");
    authOverlay.id = "mlpAuthOverlay";
    authOverlay.className = "auth-overlay";
    authOverlay.setAttribute("role", "dialog");
    authOverlay.setAttribute("aria-modal", "true");
    authOverlay.setAttribute("aria-labelledby", "authModalTitle");

    authOverlay.innerHTML = `
      <div class="auth-modal" id="mlpAuthModalCard">
        <div class="auth-modal-head">
          <div>
            <h2 id="authModalTitle">Save &amp; Sync with MLPocr</h2>
            <div id="authGateSub" class="auth-sub">Optional free account — skip anytime.</div>
          </div>
          <button type="button" class="auth-close" id="btnCloseAuthModal" aria-label="Close">×</button>
        </div>

        <div id="authGuestPane">
          <div id="authBackToAcctWrap" style="display:none;margin-bottom:8px;">
            <button type="button" id="btnBackToAcct" class="link-subtle">← Back to current account</button>
          </div>
          <ul id="authPerksList" class="auth-perks">
            <li>Save your Gemini API key once (AES-GCM encrypted)</li>
            <li>Keep Markdown, Table &amp; LaTeX settings across sessions</li>
            <li>Manage Web, Windows &amp; Android updates cleanly</li>
          </ul>

          <div id="authGoogleWrap" class="auth-google-wrap" style="display:none;"></div>
          <div id="authOrDivider" class="auth-divider" style="display:none;">or email</div>

          <div class="auth-tabs" role="tablist">
            <button type="button" class="auth-tab active" id="tabAuthSignup" data-auth-tab="signup">Create Account</button>
            <button type="button" class="auth-tab" id="tabAuthLogin" data-auth-tab="login">Log In</button>
          </div>

          <form id="authEmailForm" style="display:grid;gap:8px;">
            <div id="authNameWrap">
              <label class="sr-only" for="authInputName">Name (optional)</label>
              <input id="authInputName" type="text" maxlength="48" class="auth-input" placeholder="Name (optional)" autocomplete="name" />
            </div>
            <div>
              <label class="sr-only" for="authInputEmail">Email</label>
              <input id="authInputEmail" type="email" maxlength="120" required class="auth-input" placeholder="Email address" autocomplete="email" />
            </div>
            <div>
              <label class="sr-only" for="authInputPassword">Password</label>
              <input id="authInputPassword" type="password" minlength="6" maxlength="128" required class="auth-input" placeholder="Password (min 6 chars)" autocomplete="new-password" />
            </div>
            <div id="authFormStatus" class="auth-status"></div>
            <button id="authSubmitBtn" type="submit" class="btn btn-primary btn-sm" style="width:100%;">Create Free Account</button>
          </form>

          <div class="auth-footer-skip">
            <button type="button" id="btnAuthSkipGuest" class="btn btn-sm btn-quiet">Continue Without Login</button>
          </div>
        </div>

        <div id="authAccountPane" style="display:none;">
          <div class="account-card-row">
            <div class="account-avatar" id="acctAvatarInitials">U</div>
            <div style="flex:1;min-width:0;">
              <div style="display:flex;align-items:center;justify-content:space-between;gap:8px;">
                <div style="font-weight:700;font-size:0.94rem;overflow:hidden;text-overflow:ellipsis;white-space:nowrap;" id="acctDisplayName">User</div>
                <button type="button" id="btnEditProfileToggle" class="link-subtle">Edit name</button>
              </div>
              <div style="font-size:0.76rem;color:var(--text-muted);overflow:hidden;text-overflow:ellipsis;white-space:nowrap;" id="acctDisplayEmail"></div>
            </div>
          </div>

          <form id="acctProfileForm" style="display:none;gap:6px;margin-bottom:8px;" class="account-section">
            <label class="fb-label" for="acctNameInput" style="margin:0;">Display Name</label>
            <div style="display:flex;gap:6px;">
              <input id="acctNameInput" type="text" maxlength="48" class="auth-input" placeholder="Your name" />
              <button type="submit" class="btn btn-primary btn-sm">Save</button>
              <button type="button" id="btnCancelProfileEdit" class="btn btn-sm">Cancel</button>
            </div>
          </form>

          <form id="acctKeyForm" class="account-section" style="display:grid;gap:7px;">
            <div style="display:flex;justify-content:space-between;align-items:center;gap:8px;">
              <span style="font-size:0.8rem;font-weight:700;">Gemini API Key</span>
              <span id="acctKeyBadge" style="font-size:0.74rem;color:var(--accent);"></span>
            </div>
            <div style="font-size:0.75rem;color:var(--text-muted);" id="acctKeyHint">
              Save once so you don't need to re-paste across sessions.
            </div>
            <div id="acctKeyInputWrap">
              <input id="acctGeminiKey" type="password" class="auth-input" autocomplete="off" spellcheck="false" placeholder="AIza... or AQ... (encrypted)" />
            </div>
            <div style="display:flex;gap:6px;flex-wrap:wrap;">
              <button type="submit" class="btn btn-primary btn-sm" id="acctSaveKeyBtn">Save Key</button>
              <button type="button" class="btn btn-sm" id="acctCancelEditKeyBtn" style="display:none;">Cancel</button>
              <button type="button" class="btn btn-sm btn-danger-outline" id="acctClearKeyBtn" style="display:none;">Remove Key</button>
            </div>
            <div id="acctStatus" class="auth-status"></div>
          </form>

          <details class="account-section" style="padding:8px 12px;">
            <summary style="cursor:pointer;font-size:0.8rem;font-weight:700;list-style:none;display:flex;justify-content:space-between;align-items:center;">
              <span>Manage Preferences &amp; Sync</span>
              <span style="color:var(--text-muted);font-size:0.75rem;">▾</span>
            </summary>
            <form id="acctPrefsForm" style="display:grid;gap:7px;margin-top:8px;">
              <div>
                <label class="fb-label" for="acctPrefFormat">Default Output Format</label>
                <select id="acctPrefFormat" class="auth-input" style="padding:5px 8px;">
                  <option value="unicode">Normal Text</option>
                  <option value="markdown">Markdown (.md)</option>
                  <option value="table">Table (Excel/CSV)</option>
                  <option value="latex">LaTeX Math</option>
                </select>
              </div>
              <label style="font-size:0.78rem;display:flex;gap:6px;align-items:center;cursor:pointer;">
                <input type="checkbox" id="acctPrefBoost" /> Boost faded ink
              </label>
              <label style="font-size:0.78rem;display:flex;gap:6px;align-items:center;cursor:pointer;">
                <input type="checkbox" id="acctPrefUpscale" /> 2x Upscale (Print)
              </label>
              <label style="font-size:0.78rem;display:flex;gap:6px;align-items:center;cursor:pointer;">
                <input type="checkbox" id="acctPrefLabels" /> Include filenames
              </label>
              <button type="submit" class="btn btn-primary btn-sm">Save Preferences</button>
            </form>
          </details>

          <div class="account-actions-footer">
            <button type="button" id="btnAddSwitchAccount" class="btn btn-sm">+ Add / Switch Account</button>
            <button type="button" id="btnAuthLogout" class="btn btn-sm btn-danger-outline">Log Out</button>
          </div>
        </div>

        <div class="account-section" style="margin-top:10px;margin-bottom:0;display:grid;gap:8px;">
          <div style="display:flex;justify-content:space-between;align-items:center;gap:8px;">
            <span style="font-size:0.78rem;font-weight:700;">Theme</span>
            <div class="auth-tabs" style="margin:0;flex:0 0 auto;min-width:170px;" role="group" aria-label="Theme switcher">
              <button type="button" class="auth-tab" data-flyout-theme="auto">Auto</button>
              <button type="button" class="auth-tab" data-flyout-theme="dark">Dark</button>
              <button type="button" class="auth-tab" data-flyout-theme="light">Light</button>
            </div>
          </div>
          <div style="display:flex;gap:12px;flex-wrap:wrap;font-size:0.78rem;padding-top:6px;border-top:1px solid var(--border);">
            <a href="/guide">Guides</a>
            <a href="/about">About</a>
            <a href="/contact">Contact</a>
            <a href="/privacy">Privacy</a>
          </div>
        </div>
      </div>
    `;
    document.body.appendChild(authOverlay);
    authModalCard = document.getElementById("mlpAuthModalCard");

    authOverlay.querySelectorAll("[data-flyout-theme]").forEach((btn) => {
      btn.addEventListener("click", () => {
        currentPref = btn.getAttribute("data-flyout-theme") || "auto";
        localStorage.setItem(THEME_KEY, currentPref);
        applyTheme(currentPref);
      });
    });
    applyTheme(currentPref);

    let activeAuthTab = "signup";
    const closeBtn = document.getElementById("btnCloseAuthModal");
    const tabSignup = document.getElementById("tabAuthSignup");
    const tabLogin = document.getElementById("tabAuthLogin");
    const nameWrap = document.getElementById("authNameWrap");
    const passEl = document.getElementById("authInputPassword");
    const submitBtn = document.getElementById("authSubmitBtn");
    const formEl = document.getElementById("authEmailForm");
    const statusEl = document.getElementById("authFormStatus");
    const acctKeyForm = document.getElementById("acctKeyForm");
    const acctClearBtn = document.getElementById("acctClearKeyBtn");
    const acctCancelEditKeyBtn = document.getElementById("acctCancelEditKeyBtn");
    const acctStatusEl = document.getElementById("acctStatus");
    const acctProfileForm = document.getElementById("acctProfileForm");
    const btnEditProfileToggle = document.getElementById("btnEditProfileToggle");
    const btnCancelProfileEdit = document.getElementById("btnCancelProfileEdit");
    const acctPrefsForm = document.getElementById("acctPrefsForm");
    const btnAddSwitchAccount = document.getElementById("btnAddSwitchAccount");
    const btnBackToAcct = document.getElementById("btnBackToAcct");
    const logoutBtn = document.getElementById("btnAuthLogout");

    btnEditProfileToggle.addEventListener("click", () => {
      authState.isEditingProfile = !authState.isEditingProfile;
      if (authState.isEditingProfile && authState.user) {
        document.getElementById("acctNameInput").value = authState.user.name || "";
      }
      renderAuthModalView();
    });
    btnCancelProfileEdit.addEventListener("click", () => {
      authState.isEditingProfile = false;
      renderAuthModalView();
    });
    acctProfileForm.addEventListener("submit", async (e) => {
      e.preventDefault();
      const newName = document.getElementById("acctNameInput").value.trim();
      if (!newName) return;
      try {
        const res = await fetch("/api/account", {
          method: "POST",
          headers: { "Content-Type": "application/json" },
          body: JSON.stringify({ name: newName }),
        });
        const data = await res.json();
        if (res.ok && data.ok) {
          authState.user = data.user;
          authState.isEditingProfile = false;
          syncNavAuthLabel();
          renderAuthModalView();
          emitAuthChanged();
          acctStatusEl.className = "auth-status ok";
          acctStatusEl.textContent = "Display name updated!";
        }
      } catch {}
    });

    acctPrefsForm.addEventListener("submit", async (e) => {
      e.preventDefault();
      const prefs = {
        outputFormat: document.getElementById("acctPrefFormat").value,
        boostInk: document.getElementById("acctPrefBoost").checked,
        upscale: document.getElementById("acctPrefUpscale").checked,
        pageLabels: document.getElementById("acctPrefLabels").checked,
      };
      const updated = await window.MlpAuth.savePrefs(prefs);
      if (updated) {
        acctStatusEl.className = "auth-status ok";
        acctStatusEl.textContent = "Preferences synced across sessions!";
      }
    });

    acctCancelEditKeyBtn.addEventListener("click", () => {
      authState.isEditingKey = false;
      document.getElementById("acctGeminiKey").value = "";
      acctStatusEl.textContent = "";
      renderAuthModalView();
    });

    btnAddSwitchAccount.addEventListener("click", () => {
      authState.switchingAccount = true;
      setTab("login");
      renderAuthModalView();
    });
    btnBackToAcct.addEventListener("click", () => {
      authState.switchingAccount = false;
      renderAuthModalView();
    });

    function setTab(mode) {
      activeAuthTab = mode === "login" ? "login" : "signup";
      tabSignup.classList.toggle("active", activeAuthTab === "signup");
      tabLogin.classList.toggle("active", activeAuthTab === "login");
      nameWrap.style.display = activeAuthTab === "signup" ? "block" : "none";
      passEl.setAttribute("autocomplete", activeAuthTab === "signup" ? "new-password" : "current-password");
      submitBtn.textContent = activeAuthTab === "signup" ? "Create Free Account" : "Log In";
      statusEl.textContent = "";
      statusEl.className = "auth-status";
    }
    tabSignup.addEventListener("click", () => setTab("signup"));
    tabLogin.addEventListener("click", () => setTab("login"));

    closeBtn.addEventListener("click", closeAuthModal);
    authOverlay.addEventListener("click", (e) => {
      if (e.target === authOverlay) closeAuthModal();
    });
    document.addEventListener("keydown", (e) => {
      if (e.key === "Escape" && authOverlay.classList.contains("open")) closeAuthModal();
    });

    formEl.addEventListener("submit", async (e) => {
      e.preventDefault();
      const name = document.getElementById("authInputName").value.trim();
      const email = document.getElementById("authInputEmail").value.trim();
      const password = passEl.value;
      submitBtn.disabled = true;
      statusEl.className = "auth-status";
      statusEl.textContent = activeAuthTab === "signup" ? "Creating account…" : "Signing in…";
      try {
        const res = await fetch("/api/auth", {
          method: "POST",
          headers: { "Content-Type": "application/json" },
          body: JSON.stringify({ action: activeAuthTab, name, email, password }),
        });
        const data = await res.json();
        if (!res.ok || !data.ok) {
          statusEl.className = "auth-status err";
          statusEl.textContent = data.error || "Could not sign in.";
          return;
        }
        passEl.value = "";
        onAuthSuccess(data.user);
      } catch {
        statusEl.className = "auth-status err";
        statusEl.textContent = "Network error — please try again.";
      } finally {
        submitBtn.disabled = false;
      }
    });

    acctKeyForm.addEventListener("submit", async (e) => {
      e.preventDefault();
      if (authState.user?.hasSavedKey && !authState.isEditingKey) {
        authState.isEditingKey = true;
        renderAuthModalView();
        document.getElementById("acctGeminiKey")?.focus();
        return;
      }
      const rawKey = document.getElementById("acctGeminiKey").value.trim();
      if (!rawKey) {
        acctStatusEl.className = "auth-status err";
        acctStatusEl.textContent = "Paste your Gemini API key first.";
        return;
      }
      acctStatusEl.className = "auth-status";
      acctStatusEl.textContent = "Saving encrypted key…";
      try {
        const res = await fetch("/api/account", {
          method: "POST",
          headers: { "Content-Type": "application/json" },
          body: JSON.stringify({ geminiKey: rawKey }),
        });
        const data = await res.json();
        if (!res.ok || !data.ok) {
          acctStatusEl.className = "auth-status err";
          acctStatusEl.textContent = data.error || "Could not save key.";
          return;
        }
        document.getElementById("acctGeminiKey").value = "";
        authState.isEditingKey = false;
        authState.user = data.user;
        renderAuthModalView();
        syncNavAuthLabel();
        emitAuthChanged();
        acctStatusEl.className = "auth-status ok";
        acctStatusEl.textContent = "Updated & synced encrypted key!";
      } catch {
        acctStatusEl.className = "auth-status err";
        acctStatusEl.textContent = "Network error while saving key.";
      }
    });

    acctClearBtn.addEventListener("click", async () => {
      acctStatusEl.className = "auth-status";
      acctStatusEl.textContent = "Removing key…";
      try {
        const res = await fetch("/api/account", {
          method: "POST",
          headers: { "Content-Type": "application/json" },
          body: JSON.stringify({ clearKey: true }),
        });
        const data = await res.json();
        if (res.ok && data.ok) {
          authState.isEditingKey = false;
          authState.user = data.user;
          renderAuthModalView();
          syncNavAuthLabel();
          emitAuthChanged();
          acctStatusEl.className = "auth-status ok";
          acctStatusEl.textContent = "Saved Gemini key removed.";
        }
      } catch {}
    });

    logoutBtn.addEventListener("click", async () => {
      try {
        await fetch("/api/auth", {
          method: "POST",
          headers: { "Content-Type": "application/json" },
          body: JSON.stringify({ action: "logout" }),
        });
      } catch {}
      authState.user = null;
      authState.isEditingKey = false;
      authState.isEditingProfile = false;
      authState.switchingAccount = false;
      syncNavAuthLabel();
      emitAuthChanged();
      closeAuthModal();
    });
  }

  function triggerAuthenticatedDownload(asset, asGuest = false) {
    const clean = String(asset || "win").trim().toLowerCase();
    const guestParam = asGuest ? "&guest=1" : "";
    window.location.href = `/api/download?asset=${encodeURIComponent(clean)}${guestParam}`;
  }

  function positionAuthFlyout(anchorEl) {
    if (!authModalCard) return;
    const ref = anchorEl && typeof anchorEl.getBoundingClientRect === "function" ? anchorEl : authNavBtn;
    if (!ref || window.innerWidth < 440) {
      authModalCard.style.top = "56px";
      authModalCard.style.right = "12px";
      authModalCard.style.left = "12px";
      return;
    }
    const r = ref.getBoundingClientRect();
    const topPos = Math.max(10, Math.min(window.innerHeight - 260, Math.round(r.bottom + 8)));
    const rightPos = Math.max(12, Math.round(window.innerWidth - r.right));
    authModalCard.style.left = "auto";
    authModalCard.style.top = `${topPos}px`;
    authModalCard.style.right = `${rightPos}px`;
  }

  function onAuthSuccess(user) {
    authState.user = user || null;
    authState.isEditingKey = false;
    authState.isEditingProfile = false;
    authState.switchingAccount = false;
    syncNavAuthLabel();
    emitAuthChanged();
    const pending = authState.pendingDownloadAsset;
    const openByok = authState.pendingOpenByok;
    authState.pendingDownloadAsset = "";
    authState.pendingOpenByok = false;
    if (pending) {
      closeAuthModal();
      triggerAuthenticatedDownload(pending);
      return;
    }
    if (openByok) {
      closeAuthModal();
      if (byokBar) byokBar.style.display = "flex";
      if (toggleByokBtn) toggleByokBtn.textContent = user?.hasSavedKey ? "Hide key panel" : "Hide custom key";
      if (!user?.hasSavedKey) document.getElementById("inputTabKey")?.focus();
      return;
    }
    renderAuthModalView();
  }

  function renderGoogleSignInButton() {
    const wrap = document.getElementById("authGoogleWrap");
    const orDiv = document.getElementById("authOrDivider");
    if (!wrap) return;
    wrap.innerHTML = "";
    if (!authState.googleClientId) {
      wrap.style.display = "none";
      if (orDiv) orDiv.style.display = "none";
      return;
    }
    wrap.style.display = "flex";
    if (orDiv) orDiv.style.display = "flex";

    const slot = document.createElement("div");
    slot.style.cssText = "display:flex;justify-content:center;min-height:40px;";
    wrap.appendChild(slot);

    const mountGsi = () => {
      if (!window.google?.accounts?.id) return false;
      window.google.accounts.id.initialize({
        client_id: authState.googleClientId,
        callback: async (response) => {
          const statusEl = document.getElementById("authFormStatus");
          if (statusEl) {
            statusEl.className = "auth-status";
            statusEl.textContent = "Verifying Google sign-in…";
          }
          try {
            const res = await fetch("/api/auth", {
              method: "POST",
              headers: { "Content-Type": "application/json" },
              body: JSON.stringify({ action: "google", credential: response?.credential || "" }),
            });
            const data = await res.json();
            if (!res.ok || !data.ok) {
              if (statusEl) {
                statusEl.className = "auth-status err";
                statusEl.textContent = data.error || "Google sign-in failed.";
              }
              return;
            }
            onAuthSuccess(data.user);
          } catch {
            if (statusEl) {
              statusEl.className = "auth-status err";
              statusEl.textContent = "Network error during Google sign-in.";
            }
          }
        },
      });
      window.google.accounts.id.renderButton(slot, {
        theme: document.documentElement.getAttribute("data-theme") === "light" ? "outline" : "filled_black",
        size: "large",
        shape: "pill",
        width: 344,
        text: "continue_with",
      });
      return true;
    };

    if (!mountGsi() && !gsiScriptLoading) {
      gsiScriptLoading = true;
      const sc = document.createElement("script");
      sc.src = "https://accounts.google.com/gsi/client";
      sc.async = true;
      sc.defer = true;
      sc.onload = () => mountGsi();
      document.head.appendChild(sc);
    }
  }

  function renderAuthModalView() {
    ensureAuthModalDom();
    const guestPane = document.getElementById("authGuestPane");
    const acctPane = document.getElementById("authAccountPane");
    const titleEl = document.getElementById("authModalTitle");
    const skipBtn = document.getElementById("btnAuthSkipGuest");
    const backWrap = document.getElementById("authBackToAcctWrap");
    const perksList = document.getElementById("authPerksList");
    if (skipBtn) {
      skipBtn.textContent = authState.pendingDownloadAsset
        ? "Skip Login & Download as Guest →"
        : "Continue Without Login";
      skipBtn.onclick = () => {
        try { localStorage.setItem("mlpocr_welcome_seen_v1", "1"); } catch {}
        const pending = authState.pendingDownloadAsset;
        closeAuthModal();
        if (pending) triggerAuthenticatedDownload(pending, true);
      };
    }

    if (authState.user && !authState.switchingAccount) {
      if (titleEl) titleEl.textContent = "Your Account & Sync";
      guestPane.style.display = "none";
      acctPane.style.display = "block";
      const uName = authState.user.name || "MLPocr User";
      document.getElementById("acctDisplayName").textContent = uName;
      document.getElementById("acctDisplayEmail").textContent =
        `${authState.user.email} • ${authState.user.provider === "google" ? "Google" : "Email"}`;
      const avatarEl = document.getElementById("acctAvatarInitials");
      if (avatarEl) {
        avatarEl.textContent = uName
          .split(/\s+/)
          .map((w) => w[0] || "")
          .join("")
          .slice(0, 2)
          .toUpperCase() || "U";
      }

      document.getElementById("acctProfileForm").style.display = authState.isEditingProfile ? "grid" : "none";

      const badgeEl = document.getElementById("acctKeyBadge");
      const hintEl = document.getElementById("acctKeyHint");
      const inputWrap = document.getElementById("acctKeyInputWrap");
      const saveKeyBtn = document.getElementById("acctSaveKeyBtn");
      const cancelKeyBtn = document.getElementById("acctCancelEditKeyBtn");
      const clearBtn = document.getElementById("acctClearKeyBtn");

      if (authState.user.hasSavedKey && !authState.isEditingKey) {
        if (badgeEl) badgeEl.textContent = `Active (${authState.user.keyHint || "Saved"})`;
        hintEl.textContent = "Encrypted key saved — used automatically in AI Vision.";
        inputWrap.style.display = "none";
        saveKeyBtn.textContent = "Update Key";
        saveKeyBtn.className = "btn btn-sm";
        cancelKeyBtn.style.display = "none";
        clearBtn.style.display = "inline-flex";
      } else if (authState.user.hasSavedKey && authState.isEditingKey) {
        if (badgeEl) badgeEl.textContent = `Editing (${authState.user.keyHint || "Saved"})`;
        hintEl.textContent = "Paste a new Gemini API key to replace the saved key.";
        inputWrap.style.display = "block";
        saveKeyBtn.textContent = "Save New Key";
        saveKeyBtn.className = "btn btn-primary btn-sm";
        cancelKeyBtn.style.display = "inline-flex";
        clearBtn.style.display = "none";
      } else {
        if (badgeEl) badgeEl.textContent = "Not set";
        hintEl.textContent = "Save once so you never need to re-paste across sessions.";
        inputWrap.style.display = "block";
        saveKeyBtn.textContent = "Save Key & Sync";
        saveKeyBtn.className = "btn btn-primary btn-sm";
        cancelKeyBtn.style.display = "none";
        clearBtn.style.display = "none";
      }

      if (authState.user.prefs) {
        const pf = document.getElementById("acctPrefFormat");
        const pb = document.getElementById("acctPrefBoost");
        const pu = document.getElementById("acctPrefUpscale");
        const pl = document.getElementById("acctPrefLabels");
        if (pf) pf.value = authState.user.prefs.outputFormat || "unicode";
        if (pb) pb.checked = authState.user.prefs.boostInk !== false;
        if (pu) pu.checked = authState.user.prefs.upscale !== false;
        if (pl) pl.checked = Boolean(authState.user.prefs.pageLabels);
      }
    } else {
      if (titleEl) {
        titleEl.textContent = authState.switchingAccount
          ? "Add / Switch Account"
          : authState.pendingDownloadAsset
          ? "Download MLPocr App"
          : "Save & Sync with MLPocr";
      }
      if (backWrap) backWrap.style.display = authState.switchingAccount ? "block" : "none";
      if (perksList) perksList.style.display = authState.switchingAccount ? "none" : "grid";
      if (skipBtn?.parentElement) skipBtn.parentElement.style.display = authState.switchingAccount ? "none" : "flex";
      guestPane.style.display = "block";
      acctPane.style.display = "none";
      renderGoogleSignInButton();
    }
  }

  function openAuthModal(opts = {}) {
    ensureAuthModalDom();
    if (opts.pendingAsset) {
      authState.pendingDownloadAsset = opts.pendingAsset;
    }
    if (opts.pendingOpenByok) {
      authState.pendingOpenByok = true;
    }
    authState.switchingAccount = false;
    const subEl = document.getElementById("authGateSub");
    if (subEl) {
      if (authState.user) {
        subEl.textContent = "Manage profile, Gemini key & synced preferences.";
      } else if (opts.gateMessage) {
        subEl.textContent = opts.gateMessage;
      } else {
        subEl.textContent = "Optional free account — Web OCR stays open without login.";
      }
    }
    renderAuthModalView();
    authOverlay.classList.add("open");
    positionAuthFlyout(opts.anchorEl || authNavBtn);
  }

  function closeAuthModal() {
    if (authOverlay) authOverlay.classList.remove("open");
    authState.pendingDownloadAsset = "";
    authState.pendingOpenByok = false;
    authState.isEditingKey = false;
    authState.isEditingProfile = false;
    authState.switchingAccount = false;
    try { localStorage.setItem("mlpocr_welcome_seen_v1", "1"); } catch {}
  }

  window.addEventListener("resize", () => {
    if (authOverlay?.classList.contains("open")) positionAuthFlyout(authNavBtn);
  });

  document.addEventListener("click", (e) => {
    const trigger = e.target.closest("[data-download-asset], a[href*='/api/download']");
    if (!trigger) return;
    let asset = trigger.getAttribute("data-download-asset") || "";
    if (!asset && trigger.href) {
      try {
        asset = new URL(trigger.href, window.location.origin).searchParams.get("asset") || "win";
      } catch {
        asset = "win";
      }
    }
    if (!authState.user) {
      e.preventDefault();
      openAuthModal({
        pendingAsset: asset || "win",
        gateMessage:
          "Want your API key, updates & OCR preferences synced? Sign in quickly with Google or Email below — or click 'Skip Login & Download as Guest' anytime.",
      });
    }
  });

  async function loadAuthSession() {
    try {
      const res = await fetch("/api/auth", { cache: "no-store" });
      if (res.ok) {
        const data = await res.json();
        authState.user = data.user || null;
        authState.googleClientId = data.googleClientId || "";
        authState.persistentAuth = data.persistentAuth !== false;
      }
    } catch {}
    authState.loaded = true;
    syncNavAuthLabel();
    emitAuthChanged();

    try {
      const sp = new URLSearchParams(window.location.search || "");
      const authParam = sp.get("auth");
      if ((authParam === "required" || authParam === "prompt") && !authState.user) {
        openAuthModal({
          pendingAsset: sp.get("asset") || "win",
          gateMessage:
            "Sign in with Google or Email to sync your API key & settings — or click Skip Login & Download as Guest below.",
        });
        return;
      }
      const path = (window.location.pathname || "/").replace(/\/index\.html$/, "/").replace(/\.html$/, "");
      const isToolPage = ["/", "/image-to-text", "/handwriting-to-text", "/pdf-text-extractor", "/screenshot-ocr"].includes(path);
      const alreadySeen = localStorage.getItem("mlpocr_welcome_seen_v1") === "1";
      if (!authState.user && isToolPage && !alreadySeen) {
        setTimeout(() => {
          if (!authState.user && !authOverlay?.classList.contains("open")) {
            openAuthModal({
              gateMessage:
                "Welcome to MLPocr! Web OCR works immediately with zero login — or create a free account below to sync your Gemini key & preferences.",
            });
          }
        }, 1200);
      }
    } catch {}
  }

  window.MlpAuth = {
    getState: () => ({ ...authState }),
    openModal: openAuthModal,
    refresh: loadAuthSession,
    savePrefs: async (prefs) => {
      if (!authState.user) return null;
      try {
        const res = await fetch("/api/account", {
          method: "POST",
          headers: { "Content-Type": "application/json" },
          body: JSON.stringify({ prefs }),
        });
        const data = await res.json();
        if (res.ok && data.ok) {
          authState.user = data.user;
          emitAuthChanged();
          return data.user;
        }
      } catch {}
      return null;
    },
    saveGeminiKey: async (geminiKey) => {
      if (!authState.user) return { ok: false, error: "Sign in required." };
      const res = await fetch("/api/account", {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ geminiKey }),
      });
      const data = await res.json().catch(() => ({}));
      if (res.ok && data.ok) {
        authState.user = data.user;
        syncNavAuthLabel();
        emitAuthChanged();
      }
      return data;
    },
    clearGeminiKey: async () => {
      if (!authState.user) return { ok: false, error: "Sign in required." };
      const res = await fetch("/api/account", {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ clearKey: true }),
      });
      const data = await res.json().catch(() => ({}));
      if (res.ok && data.ok) {
        authState.user = data.user;
        syncNavAuthLabel();
        emitAuthChanged();
      }
      return data;
    },
  };

  loadAuthSession();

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

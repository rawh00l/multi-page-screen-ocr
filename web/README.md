# MLPocr Web (`https://rahool.me`) — Free Deployment & AdSense Guide

Host **MLPocr Web** for **\$0/month** on **Cloudflare Pages** with built-in server-side API key protection (`functions/api/ocr.js`), unlimited client-side PDF/Printed OCR (`Tesseract.js` + `PDF.js`), optional strictly tab-scoped user Gemini keys, and **Google AdSense** readiness.

---

## Architecture Highlights
- **Unlimited Free Standard OCR (`0` API cost):** Decodes multi-page `.pdf` files (`PDF.js`) and extracts printed text (`Tesseract.js` WebAssembly) 100% locally inside the visitor's browser.
- **Hidden Owner Gemini Key (`/api/ocr`):** Your single `GEMINI_API_KEY` stays encrypted inside Cloudflare Pages Environment Variables — **never sent to any browser**.
  - Enforces a hardcoded OCR-only prompt (cannot be abused for arbitrary chat).
  - Enforces per-IP UTC daily limits (`FREE_DAILY_LIMIT = "5"` default).
- **Tab-Only BYOK Mode:** Visitors who want unlimited handwriting batches can optionally enter their own Gemini key, which stays strictly in an ephemeral JS closure variable inside their active tab (wiped on tab close/refresh) and calls Google directly.
- **Desktop & Android App Funnel:** Direct `v1.6.0` download cards + smart OS detection for Windows (`.zip`) and Android (`arm64-v8a`, `armeabi-v7a`, `x86_64`).

---

## Step 1: Connect `rahool.me` to Cloudflare (`₹0`)
1. Create a free account at [dash.cloudflare.com](https://dash.cloudflare.com) (no credit card required).
2. Click **Add a site / Onboard a domain** → enter **`rahool.me`** → select the **Free (\$0)** plan.
3. Cloudflare gives you 2 nameservers (e.g., `alice.ns.cloudflare.com`, `bob.ns.cloudflare.com`).
4. Open **Namecheap Dashboard → Domain List → `rahool.me` → Manage → Nameservers**:
   - Switch from *Namecheap BasicDNS* to **Custom DNS**, paste the 2 Cloudflare nameservers, and save.
   - *(Tip: Also turn **Auto-Renew = OFF** in Namecheap if you don't want surprises after 1 year.)*

---

## Step 2: Deploy `web/` via Cloudflare Pages (`₹0`)
1. In Cloudflare Dashboard, open **Workers & Pages → Create → Pages → Connect to Git**.
2. Select **`rawh00l/multi-page-screen-ocr`** (`main` branch).
3. Configure build settings:
   - **Framework preset:** `None`
   - **Build command:** *(leave blank)*
   - **Build output directory:** `web`
   - **Root directory:** *(leave `/` — or set Root = `web` and Output = `.`)*
   > Note: Using Root directory = `web` and Build output = `.` automatically enables `web/functions/api/ocr.js` and `web/functions/api/health.js`!
4. Click **Save and Deploy**.
5. Inside your Pages project → **Custom domains → Set up a custom domain**:
   - Add **`rahool.me`** (and optionally **`www.rahool.me`** or **`ocr.rahool.me`**).
   - Cloudflare configures SSL automatically within ~2 minutes.

---

## Step 3: Add Your Secret Gemini Key (Hidden from Users)
1. Go to your Cloudflare Pages project → **Settings → Environment variables → Production**.
2. Add **Encrypted** variable:
   - `GEMINI_API_KEY` = your Gemini API key (Google AI Studio)
   - `FREE_DAILY_LIMIT` = `5` *(or `10` — daily free handwriting scans per IP)*
3. *(Optional strict global rate limiting across regions)*: Under **Workers & Pages → KV**, create a free namespace `RATE_LIMIT_KV` and bind it in Pages → **Settings → Functions → KV namespace bindings** as `RATE_LIMIT_KV`.
4. *(Optional anti-bot)*: Create a free **Cloudflare Turnstile** widget for `rahool.me` and add `TURNSTILE_SECRET_KEY`.
5. Trigger a **Retry deployment** so the new environment variables take effect!

---

## Step 4: Hosting Future Projects on `*.rahool.me`
When you build future tools (PDF compressor, notes app, campus projects):
- Create a new Cloudflare Pages project → **Custom domains** → enter **`pdf.rahool.me`** / **`notes.rahool.me`**.
- Cloudflare adds the `CNAME` DNS record automatically under `rahool.me` with free SSL.

---

## Step 5: Google Search Console & AdSense Checklist
1. **Google Search Console:** Verify `rahool.me` via Cloudflare DNS and submit `https://rahool.me/sitemap.xml`.
2. **Email Contact:** Optionally turn on free **Cloudflare Email Routing** (`support@rahool.me` → forwards to your Gmail) so the address on `contact.html` and `privacy.html` actively receives mail!
3. **Apply for Google AdSense (`rahool.me`):**
   - Wait 1–2 weeks after indexing + optionally add 2–3 more tutorials in `guide.html`.
   - Submit `https://rahool.me` in Google AdSense.
   - Replace the `<aside class="ad-slot">` placeholders in `index.html` and paste your AdSense publisher ID into `web/ads.txt`.
   - Once `rahool.me` is approved, all future `*.rahool.me` subdomains can display AdSense ads too!

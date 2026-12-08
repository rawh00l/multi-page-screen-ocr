# Downloads & Release History — Multi-Page Screen & Image OCR

Choose the package tailored for your device below. **All previous versions (`v1.0.0` – `v1.5.3`) remain permanently archived and downloadable on [GitHub Releases](https://github.com/rawh00l/multi-page-screen-ocr/releases)** for rollback, legacy hardware, or testing.

---

## 1. Windows Desktop (`.zip`)
**Compatibility:** Windows 10 & Windows 11 (`x64`) — Portable launcher (`Launch-MultiPageOCR.bat`) and 1-click installer (`Install-MultiPageOCR.bat`), powered by `Windows.Media.Ocr`, `Windows.Data.Pdf`, and optional offline **PP-OCRv5 Handwriting AI** (`%LOCALAPPDATA%\MultiPageScreenOCR\handwriting`).

| Version | Date | Download | Size | Highlights / Changelog |
|---|---|---|---|---|
| **v1.5.3 (Latest)** | 2026-12-08 | [Multi-Page-Screen-OCR-win.zip](https://github.com/rawh00l/multi-page-screen-ocr/releases/download/v1.5.3/Multi-Page-Screen-OCR-win.zip) | ~149 KB | Future-proof dynamic Gemini `ListModels` auto-selection + automatic failover across `503`/`404`/future model updates. |
| **v1.5.2** | 2026-12-08 | [Multi-Page-Screen-OCR-win.zip](https://github.com/rawh00l/multi-page-screen-ocr/releases/download/v1.5.2/Multi-Page-Screen-OCR-win.zip) | 149 KB | Fixed Gemini `403 Forbidden` by routing to `gemini-3.5-flash-lite` on `generativelanguage` (supporting new AI Studio `AQ.` & `AIza` keys + Vertex fallback) with detailed HTTP error messages. |
| **v1.5.1** | 2026-12-08 | [Multi-Page-Screen-OCR-win.zip](https://github.com/rawh00l/multi-page-screen-ocr/releases/download/v1.5.1/Multi-Page-Screen-OCR-win.zip) | 148 KB | Fixed `Save & Activate` button cut off in `AI Vision Setup` (pinned footer + DPI-safe sizing). |
| **v1.5.0** | 2026-12-08 | [Multi-Page-Screen-OCR-win.zip](https://github.com/rawh00l/multi-page-screen-ocr/releases/download/v1.5.0/Multi-Page-Screen-OCR-win.zip) | 147 KB | Fixed `Resolve-IsDarkTheme` AI Vision crash, EXIF camera photo rotation, long-path PNG save error, Auto-Updater `-Recurse`, ImageNet `PP-OCRv5` det norm + core-pixel check, and disabled ONNX spin-wait for 0% idle battery/CPU. |
| **v1.4.6** | 2026-12-03 | [Multi-Page-Screen-OCR-win.zip](https://github.com/rawh00l/multi-page-screen-ocr/releases/download/v1.4.6/Multi-Page-Screen-OCR-win.zip) | 145 KB | Tightened DBNet vertical line padding + added 24px right-edge strip padding + Bicubic interpolation so dense notebook lines don't overlap or drop words (`PP-OCRv5`). |
| **v1.4.5** | 2026-12-03 | [Multi-Page-Screen-OCR-win.zip](https://github.com/rawh00l/multi-page-screen-ocr/releases/download/v1.4.5/Multi-Page-Screen-OCR-win.zip) | 144 KB | Fixed `+ Paste Image` `Bitmap($null)` crash (`Get-ClipboardImages` multi-format decoder: file drops, PNG stream, WPF DIBv5, WinRT WebP fallback) + `Ctrl+V` shortcut. |
| **v1.4.4** | 2026-12-03 | [Multi-Page-Screen-OCR-win.zip](https://github.com/rawh00l/multi-page-screen-ocr/releases/download/v1.4.4/Multi-Page-Screen-OCR-win.zip) | 142 KB | Fixed single-page PowerShell array unwrap bug (`[System.Char].Trim()` / `'P'` only output) and wrapped Card 2 checkboxes cleanly. |
| **v1.4.3** | 2026-12-03 | [Multi-Page-Screen-OCR-win.zip](https://github.com/rawh00l/multi-page-screen-ocr/releases/download/v1.4.3/Multi-Page-Screen-OCR-win.zip) | 139 KB | Added live **Thumbnail Preview Strip + Selection Banner**, **clean text copy** (no `===== filename =====` details by default), and optional **AI Vision** (Free Gemini Key / Local Ollama). |
| **v1.4.2** | 2026-12-03 | [Multi-Page-Screen-OCR-win.zip](https://github.com/rawh00l/multi-page-screen-ocr/releases/download/v1.4.2/Multi-Page-Screen-OCR-win.zip) | 134 KB | Renamed displayed app & shortcuts to **MLPocr** and updated `app-icon.ico` (16–256px) to the **Viewfinder + Multi-Page Handwriting Scan** icon. |
| **v1.4.1** | 2026-12-03 | [Multi-Page-Screen-OCR-win.zip](https://github.com/rawh00l/multi-page-screen-ocr/releases/download/v1.4.1/Multi-Page-Screen-OCR-win.zip) | 38.5 KB | Fixed PC app crash (`OrtAsmResolver` pure C# assembly resolver + WPF dispatcher recovery), fixed `Boost Ink` erasing large handwriting, and improved single-word handwriting alignment. |
| **v1.4.0** | 2026-12-03 | [Multi-Page-Screen-OCR-win.zip](https://github.com/rawh00l/multi-page-screen-ocr/releases/download/v1.4.0/Multi-Page-Screen-OCR-win.zip) | 31 KB | Added offline **Pro Handwriting AI** (`PP-OCRv5 Mobile` via ONNX Runtime — English, Hindi/Devanagari, Latin), direct **`+ PDF File...`** loader (`Windows.Data.Pdf`), and **Boost faded ink** cleaner. |
| **v1.3.0** | 2026-12-02 | [Multi-Page-Screen-OCR-win.zip](https://github.com/rawh00l/multi-page-screen-ocr/releases/download/v1.3.0/Multi-Page-Screen-OCR-win.zip) | 23 KB | Cross-platform alignment release (`v1.3.0`) matching ABI-split Android release builds. |
| **v1.2.0** | 2026-12-02 | [Multi-Page-Screen-OCR-win.zip](https://github.com/rawh00l/multi-page-screen-ocr/releases/download/v1.2.0/Multi-Page-Screen-OCR-win.zip) | 23 KB | Added **GitHub Releases Auto-Updater** (`Menu -> Check for Updates`) with live replacement and auto-restart. |
| **v1.1.0** | 2026-11-30 | [Multi-Page-Screen-OCR-win.zip](https://github.com/rawh00l/multi-page-screen-ocr/releases/download/v1.1.0/Multi-Page-Screen-OCR-win.zip) | 22 KB | Fixed `SolidColorBrush` WPF startup crash, added **Auto / Light / Dark** themes synced to Windows registry, **Clean Formatting**, **Clear Text**, and subtle app icons. |
| **v1.0.0** | 2026-11-30 | [Multi-Page-Screen-OCR-v1.0.0-win.zip](https://github.com/rawh00l/multi-page-screen-ocr/releases/download/v1.0.0/Multi-Page-Screen-OCR-v1.0.0-win.zip) | 19 KB | Initial Windows 10/11 DPI-safe WPF batch OCR suite with 2x Bicubic upscaling, `(Y, X)` layout reconstruction, watermark removal, and 1-click installer. |

---

## 2. Android — Modern Phones (`arm64-v8a` Recommended)
**Compatibility:** Android **8.0+ (API 26+)** 64-bit ARM smartphones & tablets. Excludes 32-bit and x86_64 binaries for a lean download footprint; signed with a dedicated release keystore + R8 shrinking + Play-Protect-safe manifest.

| Version | Date | Download | Size | Highlights / Changelog |
|---|---|---|---|---|
| **v1.5.3 (Latest)** | 2026-12-08 | [MultiPageScreenOCR-arm64-v8a.apk](https://github.com/rawh00l/multi-page-screen-ocr/releases/download/v1.5.3/MultiPageScreenOCR-arm64-v8a.apk) | ~20.9 MB | Future-proof dynamic Gemini `ListModels` auto-selector + automatic failover on `503`/`404`/deprecations (`VisionOcrEngine`). |
| **v1.5.2** | 2026-12-08 | [MultiPageScreenOCR-arm64-v8a.apk](https://github.com/rawh00l/multi-page-screen-ocr/releases/download/v1.5.2/MultiPageScreenOCR-arm64-v8a.apk) | 20.9 MB | Fixed AI Vision Gemini `403`/`404` on new `AQ.` / `AIza` keys by switching to `gemini-3.5-flash-lite` + smart fallback (`VisionOcrEngine`). |
| **v1.5.1** | 2026-12-08 | [MultiPageScreenOCR-arm64-v8a.apk](https://github.com/rawh00l/multi-page-screen-ocr/releases/download/v1.5.1/MultiPageScreenOCR-arm64-v8a.apk) | 20.9 MB | Added automatic Vertex AI Express (`AQ.` key) endpoint routing in AI Vision (`VisionOcrEngine`). |
| **v1.5.0** | 2026-12-08 | [MultiPageScreenOCR-arm64-v8a.apk](https://github.com/rawh00l/multi-page-screen-ocr/releases/download/v1.5.0/MultiPageScreenOCR-arm64-v8a.apk) | 20.9 MB | Major battery & stability overhaul: 0-allocation idle screen capture, ImageNet `PP-OCRv5` det fix, exact full-screen Area coordinates + rotation support, 2200px photo OOM fix, 45s idle session unload, and local LAN Ollama HTTP fix. |
| **v1.4.6** | 2026-12-03 | [MultiPageScreenOCR-arm64-v8a.apk](https://github.com/rawh00l/multi-page-screen-ocr/releases/download/v1.4.6/MultiPageScreenOCR-arm64-v8a.apk) | 20.9 MB | Tightened `PP-OCRv5` vertical line padding + right-edge strip padding so dense handwritten notebook lines stay clean without bleeding together. |
| **v1.4.5** | 2026-12-03 | [MultiPageScreenOCR-arm64-v8a.apk](https://github.com/rawh00l/multi-page-screen-ocr/releases/download/v1.4.5/MultiPageScreenOCR-arm64-v8a.apk) | 20.9 MB | Version-alignment release (`v1.4.5`) matching Windows clipboard paste & WebP image decoder fix. |
| **v1.4.4** | 2026-12-03 | [MultiPageScreenOCR-arm64-v8a.apk](https://github.com/rawh00l/multi-page-screen-ocr/releases/download/v1.4.4/MultiPageScreenOCR-arm64-v8a.apk) | 20.9 MB | Version-alignment release (`v1.4.4`) matching Windows single-page extraction fix. |
| **v1.4.3** | 2026-12-03 | [MultiPageScreenOCR-arm64-v8a.apk](https://github.com/rawh00l/multi-page-screen-ocr/releases/download/v1.4.3/MultiPageScreenOCR-arm64-v8a.apk) | 20.9 MB | Added green **✓ Selected** banner + filename captions, **clean text copy** (no `===== Image 1 =====` clutter by default), and optional **AI Vision** (Gemini / Ollama). |
| **v1.4.2** | 2026-12-03 | [MultiPageScreenOCR-arm64-v8a.apk](https://github.com/rawh00l/multi-page-screen-ocr/releases/download/v1.4.2/MultiPageScreenOCR-arm64-v8a.apk) | 20.9 MB | Renamed launcher & app label to **MLPocr** and updated launcher/adaptive icon to Concept B (**Area Viewfinder + Multi-Page Handwriting Scan**). |
| **v1.4.1** | 2026-12-03 | [MultiPageScreenOCR-arm64-v8a.apk](https://github.com/rawh00l/multi-page-screen-ocr/releases/download/v1.4.1/MultiPageScreenOCR-arm64-v8a.apk) | 20.8 MB | Fixed `Boost Ink` contrast filter on shadowed handwriting and prevented PCA diagonal rotation on single handwritten words. |
| **v1.4.0** | 2026-12-03 | [MultiPageScreenOCR-arm64-v8a.apk](https://github.com/rawh00l/multi-page-screen-ocr/releases/download/v1.4.0/MultiPageScreenOCR-arm64-v8a.apk) | 20.8 MB | Added **Pro Handwriting AI (`PP-OCRv5 Mobile`)** via compressed ONNX Runtime (`English`, `Hindi/Devanagari`, `Latin` on-demand offline packs) and **Boost Ink** illumination cleaner. |
| **v1.3.0** | 2026-12-02 | [MultiPageScreenOCR-arm64-v8a.apk](https://github.com/rawh00l/multi-page-screen-ocr/releases/download/v1.3.0/MultiPageScreenOCR-arm64-v8a.apk) | 14.0 MB | First Play-Protect-safe Release-signed R8 per-ABI split build (removed `REQUEST_INSTALL_PACKAGES` & `BIND_ACCESSIBILITY_SERVICE`, switched to ABI-aware browser updates). |
| *Earlier (v1.0.0–v1.2.0)* | 2026-11-30 – 2026-12-02 | [All Releases Archive](https://github.com/rawh00l/multi-page-screen-ocr/releases) | ~53.8 MB | Shipped as unified fat APKs covering all ABIs (archived in Section 5 below). |

---

## 3. Android — Older 32-bit Phones (`armeabi-v7a`)
**Compatibility:** Legacy 32-bit ARM Android **8.0+ (API 26+)** devices (`armeabi-v7a`). *(For pre-`v1.3.0` versions, see Section 5.)*

| Version | Date | Download | Size | Highlights / Changelog |
|---|---|---|---|---|
| **v1.5.3 (Latest)** | 2026-12-08 | [MultiPageScreenOCR-armeabi-v7a.apk](https://github.com/rawh00l/multi-page-screen-ocr/releases/download/v1.5.3/MultiPageScreenOCR-armeabi-v7a.apk) | ~18.8 MB | Future-proof dynamic Gemini `ListModels` auto-selector + automatic failover on `503`/`404`/deprecations. |
| **v1.5.2** | 2026-12-08 | [MultiPageScreenOCR-armeabi-v7a.apk](https://github.com/rawh00l/multi-page-screen-ocr/releases/download/v1.5.2/MultiPageScreenOCR-armeabi-v7a.apk) | 18.8 MB | Fixed AI Vision Gemini `403`/`404` on new `AQ.` / `AIza` keys by switching to `gemini-3.5-flash-lite` + smart fallback. |
| **v1.5.1** | 2026-12-08 | [MultiPageScreenOCR-armeabi-v7a.apk](https://github.com/rawh00l/multi-page-screen-ocr/releases/download/v1.5.1/MultiPageScreenOCR-armeabi-v7a.apk) | 18.8 MB | Added automatic Vertex AI Express (`AQ.` key) endpoint routing in AI Vision (`VisionOcrEngine`). |
| **v1.5.0** | 2026-12-08 | [MultiPageScreenOCR-armeabi-v7a.apk](https://github.com/rawh00l/multi-page-screen-ocr/releases/download/v1.5.0/MultiPageScreenOCR-armeabi-v7a.apk) | 18.8 MB | Major battery & stability overhaul: 0-allocation idle screen capture, ImageNet `PP-OCRv5` det fix, exact Area coordinates, 2200px OOM fix, and idle session unload. |
| **v1.4.6** | 2026-12-03 | [MultiPageScreenOCR-armeabi-v7a.apk](https://github.com/rawh00l/multi-page-screen-ocr/releases/download/v1.4.6/MultiPageScreenOCR-armeabi-v7a.apk) | 18.8 MB | Tightened `PP-OCRv5` vertical line padding + right-edge strip padding for dense handwritten notebook lines. |
| **v1.4.5** | 2026-12-03 | [MultiPageScreenOCR-armeabi-v7a.apk](https://github.com/rawh00l/multi-page-screen-ocr/releases/download/v1.4.5/MultiPageScreenOCR-armeabi-v7a.apk) | 18.8 MB | Version-alignment release (`v1.4.5`) matching Windows clipboard paste & WebP image decoder fix. |
| **v1.4.4** | 2026-12-03 | [MultiPageScreenOCR-armeabi-v7a.apk](https://github.com/rawh00l/multi-page-screen-ocr/releases/download/v1.4.4/MultiPageScreenOCR-armeabi-v7a.apk) | 18.8 MB | Version-alignment release (`v1.4.4`) matching Windows single-page extraction fix. |
| **v1.4.3** | 2026-12-03 | [MultiPageScreenOCR-armeabi-v7a.apk](https://github.com/rawh00l/multi-page-screen-ocr/releases/download/v1.4.3/MultiPageScreenOCR-armeabi-v7a.apk) | 18.8 MB | Added green **✓ Selected** banner + filename captions, **clean text copy**, and optional **AI Vision** (Gemini / Ollama). |
| **v1.4.2** | 2026-12-03 | [MultiPageScreenOCR-armeabi-v7a.apk](https://github.com/rawh00l/multi-page-screen-ocr/releases/download/v1.4.2/MultiPageScreenOCR-armeabi-v7a.apk) | 18.8 MB | Renamed launcher & app label to **MLPocr** and updated launcher/adaptive icon to Concept B (**Area Viewfinder + Multi-Page Handwriting Scan**). |
| **v1.4.1** | 2026-12-03 | [MultiPageScreenOCR-armeabi-v7a.apk](https://github.com/rawh00l/multi-page-screen-ocr/releases/download/v1.4.1/MultiPageScreenOCR-armeabi-v7a.apk) | 18.7 MB | Fixed `Boost Ink` contrast filter on shadowed handwriting and prevented PCA diagonal rotation on single handwritten words. |
| **v1.4.0** | 2026-12-03 | [MultiPageScreenOCR-armeabi-v7a.apk](https://github.com/rawh00l/multi-page-screen-ocr/releases/download/v1.4.0/MultiPageScreenOCR-armeabi-v7a.apk) | 18.7 MB | Added **Pro Handwriting AI (`PP-OCRv5 Mobile`)** via compressed ONNX Runtime + **Boost Ink** contrast cleaner. |
| **v1.3.0** | 2026-12-02 | [MultiPageScreenOCR-armeabi-v7a.apk](https://github.com/rawh00l/multi-page-screen-ocr/releases/download/v1.3.0/MultiPageScreenOCR-armeabi-v7a.apk) | 9.9 MB | First Release-signed `armeabi-v7a` split build (Play-Protect-safe manifest & R8 shrinking). |
| *Earlier (v1.0.0–v1.2.0)* | 2026-11-30 – 2026-12-02 | [All Releases Archive](https://github.com/rawh00l/multi-page-screen-ocr/releases) | ~53.8 MB | Unified fat APKs (archived in Section 5 below). |

---

## 4. Android — Emulators & x86_64 Tablets (`x86_64`)
**Compatibility:** Android Studio / PC Android Emulators & `x86_64` devices running Android **8.0+ (API 26+)**.

| Version | Date | Download | Size | Highlights / Changelog |
|---|---|---|---|---|
| **v1.5.3 (Latest)** | 2026-12-08 | [MultiPageScreenOCR-x86_64.apk](https://github.com/rawh00l/multi-page-screen-ocr/releases/download/v1.5.3/MultiPageScreenOCR-x86_64.apk) | ~23.6 MB | Future-proof dynamic Gemini `ListModels` auto-selector + automatic failover on `503`/`404`/deprecations. |
| **v1.5.2** | 2026-12-08 | [MultiPageScreenOCR-x86_64.apk](https://github.com/rawh00l/multi-page-screen-ocr/releases/download/v1.5.2/MultiPageScreenOCR-x86_64.apk) | 23.6 MB | Fixed AI Vision Gemini `403`/`404` on new `AQ.` / `AIza` keys by switching to `gemini-3.5-flash-lite` + smart fallback. |
| **v1.5.1** | 2026-12-08 | [MultiPageScreenOCR-x86_64.apk](https://github.com/rawh00l/multi-page-screen-ocr/releases/download/v1.5.1/MultiPageScreenOCR-x86_64.apk) | 23.6 MB | Added automatic Vertex AI Express (`AQ.` key) endpoint routing in AI Vision (`VisionOcrEngine`). |
| **v1.5.0** | 2026-12-08 | [MultiPageScreenOCR-x86_64.apk](https://github.com/rawh00l/multi-page-screen-ocr/releases/download/v1.5.0/MultiPageScreenOCR-x86_64.apk) | 23.6 MB | Major battery & stability overhaul: 0-allocation idle screen capture, ImageNet `PP-OCRv5` det fix, exact Area coordinates, 2200px OOM fix, and idle session unload. |
| **v1.4.6** | 2026-12-03 | [MultiPageScreenOCR-x86_64.apk](https://github.com/rawh00l/multi-page-screen-ocr/releases/download/v1.4.6/MultiPageScreenOCR-x86_64.apk) | 23.6 MB | Tightened `PP-OCRv5` vertical line padding + right-edge strip padding for dense handwritten notebook lines. |
| **v1.4.5** | 2026-12-03 | [MultiPageScreenOCR-x86_64.apk](https://github.com/rawh00l/multi-page-screen-ocr/releases/download/v1.4.5/MultiPageScreenOCR-x86_64.apk) | 23.6 MB | Version-alignment release (`v1.4.5`) matching Windows clipboard paste & WebP image decoder fix. |
| **v1.4.4** | 2026-12-03 | [MultiPageScreenOCR-x86_64.apk](https://github.com/rawh00l/multi-page-screen-ocr/releases/download/v1.4.4/MultiPageScreenOCR-x86_64.apk) | 23.6 MB | Version-alignment release (`v1.4.4`) matching Windows single-page extraction fix. |
| **v1.4.3** | 2026-12-03 | [MultiPageScreenOCR-x86_64.apk](https://github.com/rawh00l/multi-page-screen-ocr/releases/download/v1.4.3/MultiPageScreenOCR-x86_64.apk) | 23.6 MB | Added green **✓ Selected** banner + filename captions, **clean text copy**, and optional **AI Vision** (Gemini / Ollama). |
| **v1.4.2** | 2026-12-03 | [MultiPageScreenOCR-x86_64.apk](https://github.com/rawh00l/multi-page-screen-ocr/releases/download/v1.4.2/MultiPageScreenOCR-x86_64.apk) | 23.6 MB | Renamed launcher & app label to **MLPocr** and updated launcher/adaptive icon to Concept B (**Area Viewfinder + Multi-Page Handwriting Scan**). |
| **v1.4.1** | 2026-12-03 | [MultiPageScreenOCR-x86_64.apk](https://github.com/rawh00l/multi-page-screen-ocr/releases/download/v1.4.1/MultiPageScreenOCR-x86_64.apk) | 23.5 MB | Fixed `Boost Ink` contrast filter on shadowed handwriting and prevented PCA diagonal rotation on single handwritten words. |
| **v1.4.0** | 2026-12-03 | [MultiPageScreenOCR-x86_64.apk](https://github.com/rawh00l/multi-page-screen-ocr/releases/download/v1.4.0/MultiPageScreenOCR-x86_64.apk) | 23.5 MB | Added **Pro Handwriting AI (`PP-OCRv5 Mobile`)** via compressed ONNX Runtime + **Boost Ink** illumination cleaner. |
| **v1.3.0** | 2026-12-02 | [MultiPageScreenOCR-x86_64.apk](https://github.com/rawh00l/multi-page-screen-ocr/releases/download/v1.3.0/MultiPageScreenOCR-x86_64.apk) | 14.5 MB | First Release-signed `x86_64` split build (Play-Protect-safe manifest & R8 shrinking). |
| *Earlier (v1.0.0–v1.2.0)* | 2026-11-30 – 2026-12-02 | [All Releases Archive](https://github.com/rawh00l/multi-page-screen-ocr/releases) | ~53.8 MB | Unified fat APKs (archived in Section 5 below). |

---

## 5. Archived Unified Android Releases (`v1.0.0` – `v1.2.0`)
Legacy single-APK builds containing all ABIs (`arm64-v8a`, `armeabi-v7a`, `x86`, `x86_64`). Preserved for historical rollback *(note: debug-signed prior to `v1.3.0`, so uninstall before upgrading to Release-signed `v1.3.0+`)*.

| Version | Date | Download | Size | Highlights / Changelog |
|---|---|---|---|---|
| **v1.2.0** | 2026-12-02 | [MultiPageScreenOCR-android.apk](https://github.com/rawh00l/multi-page-screen-ocr/releases/download/v1.2.0/MultiPageScreenOCR-android.apk) | 53.8 MB | Added custom Screen Area Crop Overlay (`Select Area`), timed Auto-capture (`1.5s / 2s / 3.5s`), and GitHub update checker. |
| **v1.1.0** | 2026-11-30 | [MultiPageScreenOCR-android.apk](https://github.com/rawh00l/multi-page-screen-ocr/releases/download/v1.1.0/MultiPageScreenOCR-android.apk) | 53.8 MB | Added **Auto / Light / Dark** themes, **Clear** / **Clean** output controls, **Reset All**, thumbnail strip with per-page remove, and adaptive app icon. |
| **v1.0.0** | 2026-11-30 | [MultiPageScreenOCR-v1.0.0-android.apk](https://github.com/rawh00l/multi-page-screen-ocr/releases/download/v1.0.0/MultiPageScreenOCR-v1.0.0-android.apk) | 53.7 MB | Initial Jetpack Compose Android release with ML Kit offline OCR, Floating Capture Bubble (`Snap` / `OCR`), Multi-Image picker, and PDF Renderer. |

# Changelog

All notable changes to **Multi-Page Screen & Image OCR Extractor** (Windows & Android) are documented here. All releases remain archived on [GitHub Releases](https://github.com/rawh00l/multi-page-screen-ocr/releases).

## [1.10.6] - 2026-12-26
### Added & Fixed (Windows PC — Real Exam PDF Upgrade)
- **Floating Pill Capture Exclusion (`ocr-tools.ps1`, `MultiPageOCR.ps1`):** Added Win32 `SetWindowDisplayAffinity(WDA_EXCLUDEFROMCAPTURE)` + collapse/restore guard during Auto-Capture & Snap so the Floating Pill never appears inside captured screenshots or OCR text.
- **Auto-Capture Overlap Crop & Line Deduplication:** Added `MlpBitmapTools.FindVerticalOverlapPx` + `Crop-BitmapTopPx` and `Remove-ConsecutivePageTextOverlap` to eliminate duplicated overlapping questions/lines during vertical scroll capture.
- **Watermark-Cleaning + 2.5× Upscale + Staged Batched AI Proofread (`ocr-tools.ps1`, `ocr-core.ps1`, `vision-ocr.ps1`):** Small PDF captures upscale up to `2.5×` with automatic light-watermark whitening retry (0 API cost). `Smart Auto` now queues noisy pages for **1 batched text-only AI proofread call** (up to 6 pages/request — dramatically lower API usage than per-page image calls).
- **Opt-In Inline Diagram Cropping & Rich View + Inline-Image PDF Export:** Added OFF-by-default **`Include diagram crops (images)`** checkbox (`ChkIncludeFigures`). Only when manually checked, non-text diagrams/circuits/K-maps are auto-cropped into **`Rich View (Images)`** inline inside the text flow (plus manual **`+ Image...`** insert) and embedded directly inside **`Save Text PDF...`**.
- **No More False-Positive `UPC_E` Barcodes:** Restricted automatic document barcode scanning to 2D formats (`QR_CODE`, `DATA_MATRIX`, `AZTEC`, `PDF_417`).
- **Desktop Shortcut Icon Cache Refresh:** Updated `Update-WindowsAppShortcuts` to use `app-icon-dark.ico,0` + `ie4uinit.exe -show` so Desktop shortcuts immediately show the new Fluent Layers icon.

## [1.10.5] - 2026-12-26
### Fixed & Improved
- **Theme-Adaptive Fluent Layers Branding Icon (Windows + Android):** New Microsoft Fluent 3D **Fluent Layers** icon suite (`app-icon.ico`, `app-icon-dark.ico`, `app-icon-light.ico`, Store PNGs, Android day/night adaptive icon + Android 13+ Material You monochrome layer + in-app header brand mark). Windows dynamically swaps the taskbar, titlebar, Alt-Tab, and system tray icons whenever the app or Windows `Auto` theme switches between Light and Dark.
- **Windows Settings Event Handler Scoping (`MultiPageOCR.ps1`):** Fixed `SelectedIndex` / `Text` property errors when changing Theme buttons, Volume slider, Checkboxes, or Update controls inside the non-modal Settings sub-page (`Initialize-SettingsSubPage`) by resolving controls directly via sender `$s` and `$window.FindName(...)` instead of expired local function variables.
- **Windows Taskbar Icon Handle Retention (`MultiPageOCR.ps1`):** Pinned `$script:WindowBigIcon` (48x48) and `$script:WindowSmallIcon` (16x16) in script scope until window close (plus froze the WPF `BitmapFrame`) so .NET GC never finalizes and destroys the `WM_SETICON` `HICON` handles while the window is open.
- **Android Light Theme Contrast & Full-Screen Settings (`Color.kt`, `Theme.kt`, `MainScreen.kt`):** Bound `MainScreen` theme explicitly to the user's `Dark / Light / Auto` preference, replaced washed-out chip colors with high-contrast bordered `MlpChoiceChip` styling, and upgraded Settings to a grouped full-screen Apple/Fluent Settings Hub with category drill-down.

## [1.10.4] - 2026-12-26
### Added & Improved (Windows + Android — Hardware-First Smart Routing, Multi-Key Failover, Streaming & Fluent Overhaul)
- **Multi-Key AI Failover (`vision-ocr.ps1`, `VisionOcrEngine.kt`):** Added multi-line API key storage (`Split-VisionApiKeys` / `splitApiKeys`) with automatic rotation across keys when `429` / quota / auth errors occur mid-batch.
- **Hardware-First Intelligent Auto-Detection (`ocr-tools.ps1`, `OcrEngineCore.kt`):** New **`Smart Auto`** default engine executes local OS OCR (`Windows.Media.Ocr` / ML Kit + QR scanner) first and escalates only complex handwriting, math, tables, or translations to AI Vision (`Test-ShouldEscalateToAiVision` / `shouldEscalateToAiVision`), saving API limits and cutting local latency.
- **Direct Image Capture Mode (Skip OCR) (`MultiPageOCR.ps1`, `FloatingCaptureService.kt`, `MainScreen.kt`):** Capture or auto-capture straight into **JPG** or **PNG** (`Save Images Only`) from the main toolbar or Floating Pill without running text extraction.
- **Live Page-by-Page Streaming Output + Built-in Text-to-PDF Export:** Pages stream immediately into the editable text output as each page completes, with direct **`Save Text PDF`** (`MlpTextPdfWriter.WriteTextPdf` / `OcrEngineCore.saveEditedTextToPdf`) compilation of edited text into A4 PDFs.
- **PC Webpage / Document Viewport Calibration:** Added **`Snap Window Viewport...`** (`Get-OpenAppWindows`, `Get-WindowCaptureRegion`) + safe focus activation in Auto-Capture so browser & PDF viewports capture cleanly without clipped margins.
- **Fluent / Apple Clean UI Redesign (Zero Emojis):** Replaced emoji glyphs with vector icons and refined card/surface hierarchy on both Windows Desktop and Android Compose.

## [1.10.3] - 2026-12-23
### Fixed & Improved
- **Non-Clipping Workspace & `Options ▴` Expansion (`MultiPageOCR.ps1`):**
  - Removed the `MaxHeight="395"` cap on Cards 1 & 2 and unified Cards 1, 2, and 3 (`Extracted Output`) inside a single responsive `MainWorkspaceScroll` container while pinning the bottom status/export bar inside the clamped display `WorkArea` so expanding `Options ▴` never hides behind `Extracted Output` or gets sliced off at the taskbar.
  - Added automatic `PanelAdvOptions.BringIntoView()` when toggling `Options ▴`.
- **Upgraded Floating Capture Pill & Global `Ctrl+Shift+F` Hotkey (`MultiPageOCR.ps1`, `ocr-core.ps1`):**
  - Added a prominent **`⊡ Float Pill`** toggle right in the top Header Bar (`BtnHeaderPill`) synced with Card 2 (`BtnFloatingPill`), registered `Ctrl+Shift+F` (`VK_F`) as a true Windows-wide global hotkey, spawned the pill cleanly at top-center without abruptly minimizing the main window, added a dedicated **`Min`** button on the pill itself + **`✓ Copied`** OCR feedback, and remembered dragged pill coordinates safely inside active screen bounds.

## [1.10.2] - 2026-12-23
### Added & Fixed
- **Windows Floating Capture Pill (`MultiPageOCR.ps1`):**
  - Added always-on-top draggable **Floating Capture Pill** (`Float Pill` button, `Ctrl+Shift+F`, and System Tray menu) mirroring the mobile capture bubble for PC: pick `Area` once, turn pages manually, tap **`+ Snap`** repeatedly with zero countdown delay (auto-hides pill cleanly during capture), and run **`OCR (N)`** to extract & copy cleanly.
- **Responsive Resizable Desktop UI (`MultiPageOCR.ps1`):**
  - Replaced rigid multi-column toolbar grids with wrapping `<WrapPanel>` bars, capped Card 1+2 inside a responsive `<ScrollViewer>`, wrapped `PanelOutputActions` buttons cleanly, lowered `MinWidth`/`MinHeight` (`660×560`), and wrapped Settings overlay inside `Viewbox StretchDirection="DownOnly"` so no buttons clip at any window size.

## [1.10.1] - 2026-12-22
### Fixed
- **Windows In-App Auto-Updater File Lock Fix (`MultiPageOCR.ps1`, `ocr-core.ps1`):**
  - Loaded `app-icon.ico` (`New-MemoryDrawingIcon` + `MemoryStream`) and `lib\zxing.dll` (`[Reflection.Assembly]::Load([byte[]])`) purely from RAM instead of holding OS file handles on disk.
  - Updated `Invoke-InstallUpdate` & `New-UpdateInstallScript` to skip byte-identical files (via SHA-256) and stage any locked file cleanly into `-PendingSwapDir` for post-exit replacement alongside `MLPocr.exe`.

## [1.10.0] - 2026-12-22
### Added & Improved (Dec 20–22 Bundle: Days 7–10 Cross-Platform Rollout)
- **Day 7 — Native Searchable PDF ("Sandwich PDF") Export (Windows + Android):**
  - **Windows (`ocr-core.ps1`, `MultiPageOCR.ps1`):** Replaced `Microsoft Print to PDF` in `Export-BitmapsToPdf` with a native pure-C# `MlpPdfWriter` embedding compressed JPEG pages + an invisible `Ctrl+F` selectable text layer (`3 Tr`) from `Windows.Media.Ocr` word coordinates — zero printer dependency.
  - **Android (`OcrEngineCore.kt`, `MainScreenViewModel.kt`):** Upgraded `savePagesToPdf` (`PdfDocument`) to render recognized ML Kit OCR word boxes invisibly behind every captured page so exported PDFs support search & copy on any PDF viewer.
- **Day 8 — Built-in Offline QR Code & Barcode Scanner (Web + Windows + Android):**
  - **Web (`web/assets/js/ocr-web.js`, `jsQR.min.js`):** Added offline `BarcodeDetector` + bundled `jsQR` scanning controlled by `Scan QR / Barcodes` under Options.
  - **Windows (`lib/zxing.dll`, `ocr-core.ps1`, `MultiPageOCR.ps1`):** Bundled `ZXing.Net` (`Invoke-BarcodeScanOnBitmap`) for offline QR, DataMatrix, Aztec, PDF417, EAN-13, UPC-A & Code 128 scanning in both Queue OCR & `Ctrl+Shift+O` Quick-Snap.
  - **Android (`OcrEngineCore.kt`, `MainScreenViewModel.kt`, `MainScreen.kt`):** Integrated `com.google.mlkit:barcode-scanning:17.3.0` (`scanBarcodesOffline`) with `Scan QR / Barcodes` toggle in Options.
- **Day 9 — Android Compare Photo Verify & Inline Edit (`MainScreen.kt`, `MainScreenViewModel.kt`):**
  - Cached extracted page bitmaps (`lastExtractedPages`) even when `Auto-reset` clears the queue, and added a collapsible **Compare Photo** (`<` / `>`) verify preview directly above the output editor.
- **Day 10 — Android Auto Border Trim & Offline Hindi/Devanagari Pack (`OcrEngineCore.kt`, `MainScreen.kt`):**
  - Added `autoTrimDocumentBorders` (`Auto Trim Borders`) to clean uniform margins around tilted/framed notebook photos, and added `com.google.mlkit:text-recognition-devanagari:16.0.1` (`Offline Hindi / Devanagari Pack (ML Kit)` toggle).
- **Web (`rahool.me`) Checksums & Release Parity:** Added expandable SHA-256 checksums in `#downloads` and updated `/api/download` to `v1.10.0`.

## [1.9.2] - 2026-12-19
### Fixed
- **Windows Installed Apps & Shortcuts Isolation (`MLPocrSetup.cs`, `MultiPageOCR.ps1`):**
  - Fixed `RunUninstall` in `MLPocrSetup.cs` so `--uninstall --dir=<custom_folder>` only deletes Desktop/Start Menu shortcuts and the `HKCU\Software\Microsoft\Windows\CurrentVersion\Uninstall\MultiPageScreenOCR` Installed Apps registry entry when uninstalling the real default installation directory (`%LocalAppData%\MultiPageScreenOCR`), never during custom-directory test runs.
  - Updated `Update-WindowsAppShortcuts` in `MultiPageOCR.ps1` to automatically create/repair the `HKCU` Installed Apps entry if missing.

## [1.9.1] - 2026-12-19
### Fixed
- **Windows Auto-Updater Release ZIP Filter (`ocr-core.ps1`, `MultiPageOCR.ps1`):**
  - Added `Select-WindowsReleaseZipAsset` filtering specifically for `win*.zip` (excluding Chrome/Edge Web Clipper extension archives) and renamed the browser extension release asset from `MLPocr-Web-Clipper-Extension.zip` to `WebClipper-Chrome-Edge.zip` so alphabetical GitHub asset sorting never breaks auto-updates from earlier PC versions (`v1.8.6` and earlier).

## [1.9.0] - 2026-12-19
### Added & Improved (Dec 17–19 Bundle: Days 4, 5 & 6 + PC In-Window Installing UX)
- **In-Window Animated Installing View (`MultiPageOCR.ps1`, `ocr-core.ps1`):**
  - Clicking **Install** in the header now switches the open MLPocr window cleanly into a centered **`PanelInstallingOverlay`** animated Installing view (pulsing MLPocr emblem, live progress bar, and 4-step live checklist) instead of hiding/closing the window prematurely — keeping the **Taskbar icon 100% visible with zero blackout** while copying updated scripts, refreshing Desktop/Start shortcuts, cleaning old update caches, and reloading seamlessly.
- **Day 4 — 1-Click OCR + Translate & Regional Language Switcher (Web, Windows & Android):**
  - **Web (`rahool.me`):** Added **`Language`** selector (`Auto`, English, Hindi, Tamil, Bengali, Telugu, Marathi, Arabic, Chinese, Japanese, Spanish, French, German) with dynamic `Tesseract.js` worker switching, **`Translate`** target language selector for single-pass AI Vision OCR + translation, and **`Translate Output`** button backed by `/api/ocr` (`mode: "translate"`).
  - **Windows (`MultiPageOCR.ps1`, `ocr-core.ps1`, `vision-ocr.ps1`):** Added dynamic installed Windows OCR language picker (`Get-AvailableWindowsOcrLanguages`) + AI script hint & `Translate` selector.
  - **Android (`v1.9.0`):** Added **`Translate`** selector chip row (`Original`, English, Hindi, Tamil, Bengali, Spanish, French, Japanese) wired into `VisionOcrEngine`.
- **Day 5 — Global Quick-Snap Hotkey (`Ctrl+Shift+O`) & Tray Quick-Snap (Windows):**
  - Added global Win32 `RegisterHotKey` (`Ctrl+Shift+O`) listener (`Sync-GlobalQuickSnapHotkey`) working from anywhere on Windows even when minimized to the System Tray, plus **`Quick-Snap & Copy (Ctrl+Shift+O)`** inside the System Tray menu and Settings -> Shortcuts / Application toggle (`ChkSetGlobalHotkey`).
- **Day 6 — `MLPocr Web Clipper` Chrome & Edge Browser Extension (MV3):**
  - Added `extensions/mlpocr-web-clipper/` (Manifest V3 extension with drag-cropper overlay, `OffscreenCanvas` exact cropper, full visible tab capture, format & translation prefs, and direct handoff to `https://rahool.me` via `content-bridge.js`) and `/api/download?asset=ext` download target (`MLPocr-Web-Clipper-Extension.zip`).

## [1.8.6] - 2026-12-16
### Added & Improved
- **Web (`rahool.me`) — Day 3 Feature: Searchable PDF ("Sandwich PDF") Maker (`/searchable-pdf`):**
  - Added client-side **Searchable PDF Maker** (`Save Searchable .pdf`) built with `pdf-lib` inside browser memory (`buildSearchablePdfBytes` in `ocr-web.js`), embedding an invisible selectable & `Ctrl+F` searchable coordinate-aligned text layer over scanned PDFs and image batches without server uploads.
  - Published dedicated `/searchable-pdf` SEO landing page, JSON-LD schema, and sitemap entry.
- **Windows Desktop (`v1.8.6`):**
  - **Subtle Fixed-Size Settings Sub-Page (`MultiPageOCR.ps1`):** Locked `PanelSettingsOverlay` to a consistent subtle `780 × 525` card size so switching between `General`, `Appearance`, `Application`, `Shortcuts`, and `Notifications` never resizes or jumps.
- **Android (`v1.8.6`) — Categorized Settings Sub-Page Parity:**
  - Replaced separate `Theme` + `Menu ▾` top bar actions with `What's New` + `⚙ Settings` opening a fixed-size 5-category Settings sub-page (`1. General`, `2. Appearance`, `3. Application`, `4. Shortcuts`, `5. Notifications`).
  - Added Editor Font Size (`12–17 sp`), Guided Step Highlights toggle, **Keep Screen Awake** (`FLAG_KEEP_SCREEN_ON`), 1-tap quick workflow shortcuts, completion notification + PCM `AudioTrack` chime sound with `0–100%` volume slider.

## [1.8.5] - 2026-12-16
### Added & Improved
- **Single-File Windows Installer (`MLPocr-Setup.exe` / `MLPocrSetup.cs`):**
  - Replaced the cluttered multi-file `.zip` download on `rahool.me` with a single self-contained **`MLPocr-Setup.exe`** installer (Obsidian Fluent UI, zero `.bat`/`.cs`/`.md` clutter in Downloads or install folder, extracts clean runtime files with no `Zone.Identifier` blocks, creates Start Menu/Desktop shortcuts, and registers native `Uninstall.exe`).
  - Stripped redundant `.bat`, `.cs`, and `.md` docs from `Multi-Page-Screen-OCR-win.zip` as well so background updates & portable archives stay lean.
- **Android (`v1.8.5`):** Version-aligned release build matching `v1.8.5`.

## [1.8.4] - 2026-12-16
### Fixed & Improved
- **Header Auto-Updater Reliability & Clean Progress UI (`MultiPageOCR.ps1`, `ocr-core.ps1`):**
  - Switched hidden self-updater execution to Base64 UTF-16LE `-EncodedCommand` (`New-UpdateInstallScript`) with explicit PID wait, retry file replacement, `updater.log`, automatic old update cleanup, shortcut/registry refresh, and reliable `MLPocr.exe` relaunch.
  - Changed header background download indicator to clean `"Downloading vX.Y.Z..."` (removed misleading `0%` readout) and removed the duplicate below-header `Install & Restart` banner so update controls live cleanly in the header.
- **Android (`v1.8.4`):** Version-aligned release build matching `v1.8.4`.

## [1.8.3] - 2026-12-16
### Improved
- **In-Window Settings Sub-Page & Dedicated `Appearance` Category (`MultiPageOCR.ps1`):**
  - Converted `Settings` (`⚙ Settings` / `Ctrl+,`) from a separate full OS window into a sleek centered **in-window sub-page overlay** (`PanelSettingsOverlay`) with `← Back`, `✕`, `Done`, `Esc`, and click-outside dismissal.
  - Added a dedicated **`2. Appearance`** category consolidating Theme Mode (`Auto`, `Light`, `Dark` + quick theme pills), Output Font Size (`12–17 pt`), Next-Step Guided Highlights toggle, and `Always on Top` (`Window.Topmost`).
  - Fixed `DispatcherTimer` null-reference crash on notification dismissal and `Remove-RepeatedWatermarks` empty-page array binding edge case.
- **Android (`v1.8.3`):** Version-aligned release build matching `v1.8.3`.

## [1.8.2] - 2026-12-16
### Added & Improved
- **Windows Desktop UI/UX Overhaul & Categorized Settings (`MultiPageOCR.ps1`, `ocr-core.ps1`, `MLPocr.exe`):**
  - Replaced separate header Theme & Menu buttons with a clean streamlined header: **`What's New v1.8.2`** + **`⚙ Settings`** (plus dynamic live **`Downloading...` / `Install vX.Y.Z ↻`** header pill).
  - Added 4-category **`Settings`** modal (`Show-SettingsDialog`):
    1. **General:** Theme switcher (`Auto` / `Light` / `Dark`), Default OCR Engine & AI Vision setup, Default Output Format, processing defaults (`Boost Ink`, `Headers`, `Strip Watermarks`, `Save PNGs`, `Auto-reset`, `Append`), Guide, What's New, Help & Privacy.
    2. **Application:** App About & version summary, **Keep PC awake while MLPocr is active** (`SetThreadExecutionState`), **Keep MLPocr in System Tray / Menu Bar when closed**, Update Push Notification toggle, and **Advanced Auto-Update** toggle.
    3. **Shortcuts:** 13 directly clickable quick-run workflow shortcuts (`Snap Area`, `Paste Clipboard`, `Run OCR`, `Auto-Capture`, `Select Region`, `Add Images`, `Add PDF`, `Cycle Format`, `Toggle Engine`, `Copy Output`, `Save Output`, `Clear`, `Guide`) with full keyboard hotkeys (`Ctrl+,`, `Ctrl+Shift+S/A/R/P/C/L`, `Ctrl+M/E/O/S/V/Enter`, `F1`), plus Desktop/Start Menu shortcut repair and folder openers.
    4. **Notifications:** Work completion Windows desktop notifications, completion sound chime toggle (`Invoke-PlayNotificationChime` harmonic WAV generator), `0–100%` volume slider, and **Test Sound & Notification** button.
  - **Seamless Header Background Auto-Updater & Old Update Cleanup (`Start-BackgroundUpdateDownload`, `Remove-OldUpdateArtifacts`):**
    - When Auto-Update is enabled, MLPocr quietly downloads newer releases on startup, displays live download percentage & a 1-click **`Install`** button in the top header, applies staged files cleanly, restarts `MLPocr.exe`, and automatically deletes old cached update archives and temp folders from the PC.
- **Android (`v1.8.2`):** Version-aligned release build matching `v1.8.2`.

## [1.8.1] - 2026-12-15
### Added & Improved
- **Day 2 Rollout — Markdown (`.md`) Export & Notion/Obsidian Formatter (Web, Windows & Android):**
  - Added **`Markdown (.md)`** output format (`MathFormat.MARKDOWN` / `OCR_PROMPT_MARKDOWN`) across `rahool.me`, Windows (`MultiPageOCR.ps1` + `vision-ocr.ps1` + `ocr-core.ps1`), and Android (`VisionOcrEngine.kt` + `OcrEngineCore.kt` + `MainScreen.kt`) to output structured `#` headings, `-` / `1.` lists, code fences, Markdown tables, and Notion/Obsidian `$...$` / `$$...$$` math.
  - Added 1-click **`Save .md`** / **`Save .md...`** export actions with automatic outer code-fence unwrapping and bullet normalization (`•` → `-`), plus glowing `EXPORT_MARKDOWN` guidance.
- **Optional Accounts, Google Sign-In, App Download Gate & Encrypted Saved Key Sync (`rahool.me`):**
  - Web OCR on `rahool.me` remains free with zero login required. Added optional lightweight sign-up/login (Minimal Email/Password + Google Identity Services `/api/auth`), encrypted saved personal Gemini API key & preferences sync (`/api/account`), and gated installer downloads via `/api/download`.

## [1.8.0] - 2026-12-14
### Added & Improved
- **Day 1 Rollout — Table to CSV / Excel-Paste (`TSV`) & Markdown Table Extractor (Web, Windows & Android):**
  - Added **`Table Mode (Excel/CSV)`** AI Vision extraction (`MathFormat.TABLE` / `OCR_PROMPT_TABLE`) across `rahool.me`, Windows (`MultiPageOCR.ps1` + `vision-ocr.ps1`), and Android (`VisionOcrEngine.kt`) to convert scanned tables, invoices, schedules, and marksheets directly into clean Markdown tables (`| Col | Col |`).
  - Added smart **Markdown / Tab / Column -> Delimited Parser** (`convertTextToDelimited`, `Convert-TableTextToDelimited`, `OcrEngineCore.convertTableTextToDelimited`) with 1-click **`Copy for Excel`** (TSV spreadsheet columns) and **`Save .csv`** (UTF-8 with BOM so Hindi/Tamil/math symbols open cleanly in Microsoft Excel).
- **Native Windows GUI Executable & Installed Apps Registration (`MLPocr.exe`, `Install-MultiPageOCR.bat`, `Uninstall-MultiPageOCR.bat`):**
  - Hosted the WPF desktop runtime directly inside native WinGUI **`MLPocr.exe`** (`System.Management.Automation` + `SetCurrentProcessExplicitAppUserModelID`), eliminating PowerShell terminal flashes and fixing the Taskbar icon to display `app-icon.ico`.
  - Registered **MLPocr** under `HKCU\Software\Microsoft\Windows\CurrentVersion\Uninstall\MultiPageScreenOCR` so it appears natively in Windows Settings **Installed apps** with quiet 1-click uninstall.

## [1.7.5] - 2026-12-14
### Fixed
- **Android Self-Capture Loop Fix (`MainScreen.kt`, `FloatingCaptureService.kt`):**
  - Used `MediaProjectionConfig.createConfigForDefaultDisplay()` on Android 14+ (API 34+) so screen recording defaults cleanly to capturing the entire display rather than locking onto the app's own single-app window.
  - Moved `MainActivity` to background (`moveTaskToBack(true)`) before starting the capture service and ignored initial transition frames (`minValidCaptureTimeMs = +650ms`) so our own app window is never cached as a fallback screenshot.
  - Drained stale queued `ImageReader` buffers on `Snap`, lifted the passive frame-throttle briefly during capture (`bypassFallbackThrottleUntilMs`), reset duplicate signature when queue is empty, and tore down `MediaProjection` immediately before bringing `MainActivity` back for OCR.

## [1.7.4] - 2026-12-12
### Fixed & Improved
- **Strict Pure-Unicode Matrix & Math Output (Web, Windows & Android):**
  - Updated default AI Vision prompt (`LaTeX Math` unchecked) to explicitly forbid `$` delimiters and `\begin{bmatrix}` syntax, enforcing aligned multi-line `⎡ ... ⎤ / ⎢ ... ⎥ / ⎣ ... ⎦` output directly.
  - Added automatic `Convert-LatexMathToUnicode` / `convertLatexMathToUnicode` safety post-processing whenever `LaTeX Math` is unchecked, converting any residual `$...$` or `\begin{bmatrix}...\end{bmatrix}` blocks into crisp column-aligned Unicode matrices cleanly.

## [1.7.3] - 2026-12-12
### Added & Improved
- **Mobile Screen Capture, Dark-Mode OCR & Clipboard Overhaul (`FloatingCaptureService.kt`, `OcrEngineCore.kt`, `MainScreenViewModel.kt`):**
  - Fixed `ImageReader` buffer rewinding + actual image stride handling, fixed notch/display-cutout `Area` crop coordinate offset, added 1-tap auto-snap when pressing **`OCR (0)`** directly from the floating bar, and scaled floating pill buttons with device density (`dp`).
  - Added automatic **Dark-Mode background inversion** (`isDarkBackgroundLuminance` + `invertBitmapForLightOcr`) and dynamic smart upscaling (`maxDim = 3600`) before on-device ML Kit OCR so dark-themed apps & small text extract cleanly.
  - Added Android 10+ window-focus settle delay + Main-thread `ClipboardManager` copy + visible Toast confirmation after OCR completes.
- **Save Screenshots as PNG or Multi-Page PDF (Android & Windows):**
  - **Android:** Added **`Save PNGs`** (`Pictures/MLPocr` via `MediaStore`), **`Save PDF`** (multi-page `PdfDocument` exporter), and an auto **`Save PNGs`** checkbox right on the queue card.
  - **Windows:** Added **`Save PNGs...`** and **`Save PDF...`** buttons (`Export-BitmapsToPdf` multi-page PDF 1.4 writer) alongside automatic `captures/` session PNG saving.

## [1.7.2] - 2026-12-12
### Added & Improved
- **Math & Matrix Extraction Suite (Web, Windows & Android):**
  - Upgraded **AI Vision** prompts across all three platforms (`ocr.js`, `ocr-web.js`, `vision-ocr.ps1`, `VisionOcrEngine.kt`) to preserve 2D matrices, determinants, fractions, roots, integrals, and raised powers using crisp **Visual Unicode** alignment (`⎡ ... ⎤`, `x²`, `±`, `∫`, `√`) by default.
  - Added optional **`LaTeX Math`** toggle (`$...$` / `$$...$$` with `\begin{bmatrix}...\end{bmatrix}`, `\frac`, `\pm`) across Web, Windows (`ChkMathLatex`), and Android (`LaTeX Math` checkbox) for direct pasting into MS Word, Notion, ChatGPT, and Overleaf.
  - Added zero-bloat **Offline Math Detection & Safe Cleanup**: protects aligned Unicode box-bracket spacing, normalizes `+-` globs to `±`, and pops a 1-click **"Math / Matrix Detected → Re-run with AI Vision / LaTeX"** prompt when Standard Offline Print OCR runs on mathematical images.

## [1.7.1] - 2026-12-10
### Added & Improved
- **Smooth Extracting Progress Animation (Windows — `MultiPageOCR.ps1`):**
  - Added an animated `#0078D4` WPF `ProgressBar` (`PbOcrProgress`) plus `Extracting...` button state and live elapsed timer while PDF rendering or OCR runs.
  - Moved Gemini/Ollama `Invoke-VisionOcrOnBitmap` calls onto a background `[PowerShell]` runspace (`Invoke-VisionAsyncWithProgress`) so the progress animation glides at 60fps without freezing the UI thread.
- **Website Real Handwriting Specimen & App Feature Showcase (`rahool.me`):**
  - Added real handwritten notebook photo + actual extracted transcription (`sample-handwriting.webp`) to the pure-white Before/After showcase and `"Try Sample Note"` 1-click button, plus detailed Windows & Android feature breakdowns.

## [1.7.0] - 2026-12-10
### Changed & Improved
- **Obsidian Fluent Design Overhaul (Windows, Android & Web (`rahool.me`)):**
  - Unified all three platforms around the **Obsidian (`#020202`) + Frosted Indigo-Slate (`#121622`) + Single Microsoft Fluent Blue (`#0078D4`)** visual language with clean pill controls, crisp hairline borders (`#273046`), and high-contrast light mode (`#F6F8FB`).
  - Removed competing rainbow button colors in both Windows (`MultiPageOCR.ps1`) and Android (`MainScreen.kt`, `Color.kt`) and polished dialogs (`Show-AiVisionConfigDialog`, `Show-MissingVisionKeyPrompt`, `Show-FormattedDialog`) to match.
- **Full-Page Handwriting AI Vision Fix (`vision-ocr.ps1` & `VisionOcrEngine.kt`):**
  - Joined all non-thought response `parts` (`!thought`), set `generationConfig` (`temperature: 0.1`, `maxOutputTokens: 8192`), raised bitmap upload clarity to `2048px` (`92` JPEG quality), and updated prompt instructions to transcribe dense handwritten notebooks completely top to bottom without mid-page truncation.

## [1.6.0] - 2026-12-10
### Removed
- **Removed Local `PP-OCRv5` ONNX Handwriting AI (Windows & Android):**
  - Removed `onnxruntime-android`, `HandwritingOcrEngine.kt`, `HandwritingOrt`, `CmbHwLang`, and local ~30 MB ONNX model pack dependencies.
  - Shrunk Android split APKs by over **63%** (`arm64-v8a` **7.7 MB**, `armeabi-v7a` **6.9 MB**, `x86_64` **7.8 MB**) while keeping the clean 2-engine architecture: **Standard (Offline Print)** (`Windows.Media.Ocr` / ML Kit) and **AI Vision (Handwriting — Gemini Auto-Latest / Local Ollama)**.
### Added & Improved
- **User-Friendly Actionable Alerts (Windows & Android):**
  - Replaced raw HTTP/stack-trace errors with clear plain-English guidance (`Format-FriendlyOcrError` / `FriendlyAlertState`):
    - Selecting **AI Vision** without a Gemini API key shows an actionable dialog offering **Setup API Key** or **Switch to Offline Print** in one click.
    - Maps `401`/`403` (invalid or restricted key), `429` (free-tier rate limit cooldown), `503` (temporary Gemini overload), `11434`/`UnknownHost` (Ollama offline or no internet), empty queue, and PDF/image load issues to helpful instructions.
    - Android **Overlay Permission Rationale Dialog** clearly explains why *Display over other apps* is requested before opening Android system settings.
- **Update Push Notifications & In-App Banner (Windows & Android):**
  - Added toggleable **Update Notifications: ON / OFF** in `Menu` (enabled by default).
  - Performs a lightweight, zero-battery startup check (throttled to at most once every **12 hours**, using async `WebClient` on Windows and cached HTTP on Android) and alerts you via both a **native push notification** (`NotificationCompat` channel `mlpocr_updates` on Android; auto-disposed `NotifyIcon` balloon toast on Windows) and a **dismissible top update banner**.

## [1.5.3] - 2026-12-08
### Added & Improved
- **Future-Proof Dynamic Gemini Model Auto-Selection (`ListModels` + Auto-Failover):**
  - Instead of relying on hardcoded model IDs that expire over time, Windows (`vision-ocr.ps1`) and Android (`VisionOcrEngine.kt`) now query Google's live `ListModels` API using the saved key, filter out non-OCR media models (`-tts`, `-image`, `lyria`, etc.), rank rolling `-latest` aliases (`gemini-flash-lite-latest`, `gemini-flash-latest`) + highest available Flash version dynamically, cache the working winner per session (0 extra calls during batches), and automatically fail over on `503`/`404`/`429` traffic spikes or deprecations.

## [1.5.2] - 2026-12-08
### Fixed
- **AI Vision `403 Forbidden` / New Google AI Studio `AQ.` Key Fix (Win & Android):**
  - Updated Gemini Vision in `vision-ocr.ps1` and `VisionOcrEngine.kt` to use **`gemini-3.5-flash-lite`** on `generativelanguage.googleapis.com` as the primary endpoint (Google deprecated `gemini-2.5-flash` for new keys/users and now issues `AQ.`-prefixed keys in AI Studio as well as Vertex Express), with automatic fallback to `gemini-2.5-flash` and Vertex Express `aiplatform.googleapis.com` when applicable.
  - Added full JSON HTTP error extraction (`Read-HttpErrorMessage`) on Windows so API diagnostics show Google's exact message cleanly.

## [1.5.1] - 2026-12-08
### Fixed
- **AI Vision Setup Dialog Button Visibility (Windows):** Fixed `Show-AiVisionConfigDialog` cropping `Save & Activate` and `Cancel` buttons under DPI scaling (`Height="360" ResizeMode="NoResize"`) by switching to a scrollable body with a pinned bottom action footer (`SizeToContent="Height"`, `MaxHeight="680"`, `IsDefault="True"` on `Save & Activate`).
- **Google Vertex AI Express Keys (`AQ.` Prefix) Support (Win & Android):** Added automatic routing in `vision-ocr.ps1` and `VisionOcrEngine.kt` so `AQ.` Express keys target `aiplatform.googleapis.com/v1/publishers/google/models/gemini-2.5-flash:generateContent` while `AIza...` keys target `generativelanguage.googleapis.com`.

## [1.5.0] - 2026-12-08
### Fixed & Optimized (Accuracy + Ultra-Low Battery & CPU)
- **Offline AI (`PP-OCRv5` Win & Android) Overhaul:**
  - Switched `det` preprocessing to official RGB ImageNet normalization (`mean=[0.485, 0.456, 0.406], std=[0.229, 0.224, 0.225]`) while keeping `rec` at `(x/127.5 - 1.0)`.
  - Replaced 3×3 dilation with horizontal 3×1 dilation (`mask`), computed component confidence strictly over core pixels (`prob > 0.30f`, avoiding zero-halo attenuation on thin pen strokes), raised vertical rotation guard (`ch >= cw * 2.2f && ch > 80`), and lowered min line rec confidence to `0.35f`.
- **Windows Desktop Bug Fixes:**
  - Fixed `AI Vision` crash (`CommandNotFoundException: Resolve-IsDarkTheme` in `Show-AiVisionConfigDialog`) by defining `Resolve-IsDarkTheme` in `ocr-core.ps1`.
  - Fixed `New-OpaqueBitmapFromImage` ignoring EXIF Orientation tags (`0x0112`, sideways mobile photos) and capped oversized photo dims at `2600px`.
  - Fixed `Save PNGs` `Parameter is not valid` crash on long filenames (capped safe label + non-fatal try/catch) and added `-Recurse` to in-app Auto-Updater.
  - Added explicit `$softBmp.Dispose()`, throttled `Select-ScreenRegion` mouse repaints to ~30fps, and disabled ONNX worker spin-waiting (`session.intra_op/inter_op.allow_spinning = 0`) + idle unload.
- **Android Bug Fixes & Battery Overhaul:**
  - **Floating Capture Battery Fix:** Eliminated 60–120 FPS continuous full-screen `Bitmap` allocations while idle; capture runs on a background `HandlerThread` throttling passive fallback frames to ≥600ms (0% CPU when screen is static).
  - Fixed `Area` crop coordinate mismatch (`maximumWindowMetrics`/`getRealMetrics` full physical bounds), added `onConfigurationChanged` orientation resize, tore down stale projections/bubbles on restart, and clamped bubble drag bounds.
  - Deferred `Bitmap.recycle()` in `CaptureRepository` by 400ms past Compose `LazyRow` draw frames; added `2200px` safe downsampling + pre-API-28 EXIF auto-rotation in `decodeUriBitmap` (eliminates OOM); reused shared ML Kit client; surfaced real OCR errors instead of silent `""`.
  - Fixed ModelScope chunked download progress bar jumping to 100% (`-1f` indeterminate), enabled cleartext HTTP in `AndroidManifest.xml` for local LAN Ollama AI Vision, and scheduled automatic 45s idle session unloading (`0` background ORT RAM/threads).

## [1.4.6] - 2026-12-03
### Improved
- **Dense Notebook Handwriting Recognition (`PP-OCRv5` Win & Android):**
  - Tightened DBNet vertical crop unclip padding (`padV = max(6, unclip * 0.70)` vs `max(10, 1.25x)`) so closely-spaced notebook lines no longer bleed into adjacent line crops (fixes dropped/garbled lines like `10 Bijective fun. (Invertible fun)` collapsing to `"B"` or `"ci"`, and keeps side branch labels like `Range` from merging into neighboring lines).
  - Switched crop scaling to high-quality Bicubic interpolation and added 24px right-edge paper-tone padding on `h=48` recognition strips so final characters/parentheses don't clip at the CNN border.

## [1.4.5] - 2026-12-03
### Fixed & Improved
- **Clipboard `+ Paste Image` Constructor Crash (`Bitmap($null)`):** Replaced unsafe `[System.Windows.Forms.Clipboard]::GetImage()` + `New-Object System.Drawing.Bitmap($img)` with `Get-ClipboardImages` + `ConvertTo-OpaqueBitmapFromStream` (tries copied image files, raw `"PNG"` stream, WPF `BitmapSource` for `CF_DIBV5`/transparent screenshots, and null-guarded WinForms fallback, plus WIC `BitmapDecoder` fallback for WebP/exotic formats).
- **Keyboard Paste Shortcut (`Ctrl+V`):** Added window-wide `Ctrl+V` shortcut to paste clipboard images directly into the OCR queue when not typing in a text box.

## [1.4.4] - 2026-12-03
### Fixed
- **Single-Page Array Unwrap Bug (The `'P'` / `Char.Trim()` Bug):** Fixed `Remove-RepeatedWatermarks` in `ocr-core.ps1` and `Run-OcrOnQueue` in `MultiPageOCR.ps1` so single-page OCR returns stay a 1-element `[string[]]` instead of PowerShell unwrapping to `[string]` (which caused `$rawPages[0]` to extract only the first character `'P'` and throw `[System.Char].Trim()`).
- **Responsive Checkbox Layout:** Wrapped Card 2 option checkboxes in a `WrapPanel` so all options remain visible when the selection thumbnail banner expands.

## [1.4.3] - 2026-12-03
### Added & Fixed
- **Clean Text Copy (No Unwanted Filename Headers):** Added **`Include page labels`** toggle (unchecked by default on both Windows and Android) so importing images copies pure extracted text cleanly instead of pasting `===== WhatsApp_Image_... =====`.
- **Visible Selection Banner & Thumbnail Preview Strip:** Added live thumbnail cards (`×` remove + short filename) and a green **`✓ Selected N item(s)`** confirmation banner on Windows (`PanelQueuePreview`) and Android (`MainScreen`).
- **Optional Pro AI Vision Mode (Free Gemini Key / Local Ollama):** Added a 3rd engine option for messy/cursive handwriting alongside zero-key Offline Standard & PP-OCRv5 modes.

## [1.4.2] - 2026-12-03
### Changed
- **Shortened Displayed Name (`MLPocr`)**: Updated Android home screen launcher label (`app_name`), TopAppBar, foreground notification, Windows title/header bar, and Desktop/Start Menu shortcuts (`MLPocr.lnk`) so names display cleanly without truncation.
- **Unified Permanent Concept B App Icon**: Replaced icons across Windows (`app-icon.ico`, 16–256px) and Android (adaptive vector foreground/background + `mdpi`–`xxxhdpi` `.webp`) with the custom **Area Viewfinder + Multi-Page Handwriting Scan** icon.

## [1.4.1] - 2026-12-03
### Fixed
- **Windows App Crash / Sudden Exit After Handwriting Setup**:
  - Replaced the PowerShell `ScriptBlock` delegate in `AppDomain.CurrentDomain.AssemblyResolve` (which crashed when Win32/COM background threads like File Open dialogs resolved assemblies without a PowerShell Runspace) with a compiled thread-safe C# resolver (`OrtAsmResolver`).
  - Added `Set-ClipboardSafe` retry handling and a WPF `Dispatcher.UnhandledException` recovery guard + `last-error.log` so errors never silently terminate the desktop app.
- **`Boost Ink` Erasing Large Handwriting & Single-Word Tilt Distortion**:
  - Replaced local grid shadow division (`w / 28`, which erased large pen words on shadowed notebook photos) with safe `1%–85%` luminance histogram Auto-Levels across both Windows and Android.
  - Guarded PCA rotation in `HandwritingOcrEngine` & `HandwritingOrt` so short/single handwritten words (`Priya`, `Patel`) stay upright with generous unclip padding instead of tilting diagonally.

## [1.4.0] - 2026-12-03
### Added
- **Offline Pro Handwriting AI (`PP-OCRv5 Mobile` via ONNX Runtime — Free, Zero API Keys)**:
  - Integrated `PP-OCRv5` detection + recognition pipeline natively in both Kotlin (`HandwritingOcrEngine.kt` + `onnxruntime-android`) and Windows PowerShell/C# (`HandwritingOrt` via `Microsoft.ML.OnnxRuntime`).
  - Supports **English (Handwriting)** (`4.6 MB det + 7.5 MB rec`), **Hindi / Devanagari** (`~7.6 MB`), and **Latin Multilingual** (`~7.5 MB`), downloaded on-demand once to local app storage.
- **Direct Windows `.pdf` Import (`+ PDF File...`)**:
  - Uses Windows 10/11 built-in `Windows.Data.Pdf.PdfDocument` to render multi-page PDFs locally with zero external dependencies.
- **Smart Faded Ink & Shadow Cleaner (`Boost Ink`)**:
  - Illumination-leveling contrast enhancer clears shadows and faint pencil/pen strokes on notebook scans on both Windows and Android.
- **Compressed Lightweight Split APKs (`useLegacyPackaging = true`)**:
  - Reduced `arm64-v8a` APK download size from 48.8 MB down to **20.8 MB** while bundling ONNX Runtime + ML Kit.

## [1.3.0] - 2026-12-02
### Changed & Fixed
- **Play-Protect-Safe Release Signing & R8 Optimization**:
  - Configured dedicated RSA 2048 release signing (`isDebuggable = false`, `isMinifyEnabled = true`, `isShrinkResources = true`).
  - Removed `REQUEST_INSTALL_PACKAGES` and `BIND_ACCESSIBILITY_SERVICE` manifest permissions that triggered Play Protect warnings on sideloaded builds; switched `Auto` capture to manual-scroll timed snapping (`1.5s / 2s / 3.5s`) and `AppUpdater` to ABI-matched browser downloads.
- **Per-ABI Split APKs**:
  - Enabled Android ABI splits (`arm64-v8a` 14.0 MB, `armeabi-v7a` 9.9 MB, `x86_64` 14.5 MB), cutting APK size by ~74% vs v1.2.0's 53.8 MB fat build.

## [1.2.0] - 2026-12-02
### Added
- **Android Area Crop Overlay (`Select Area`)**: Drag to select a custom capture rectangle over PDFs/slides to exclude toolbars and navigation chrome.
- **Auto-Capture Timer Controls & Max-Page Limits** on Android floating bubble (`1.5s / 2s / 3.5s`, duplicate-frame auto-stop).
- **In-App GitHub Releases Updater**: Added automatic update check & replacement on Windows (`Menu -> Check for Updates`) and release check dialog on Android.

## [1.1.0] - 2026-11-30
### Added & Fixed
- **Auto / Light / Dark Theme Support** across Windows (synced with Windows `AppsUseLightTheme`) and Android (synced with `isSystemInDarkTheme()`).
- **Output & Queue Ergonomics**: Added **Clear Text**, **Clean Formatting**, **Auto-reset queue after OCR**, **Append output**, Android thumbnail preview strip with `×` removal, and custom adaptive icons.
- **Windows Startup Fix (`SolidColorBrush`)**: Mutated theme brush colors in-place instead of replacing frozen dynamic resources so WPF launches reliably.

## [1.0.0] - 2026-11-30
### Added
- **Initial Cross-Platform Release (Windows & Android)**:
  - **Windows:** DPI-safe WPF batch screen & image OCR extractor powered by `Windows.Media.Ocr`, 2x Bicubic upscaling, `(Y, X)` coordinate layout reconstruction, 3+ page repeated watermark removal, and 1-click installer/uninstaller `.bat` scripts.
  - **Android:** Jetpack Compose offline OCR app with Floating Capture Bubble (`MediaProjection`), ML Kit Text Recognition v2, multi-image picker, and `PdfRenderer` PDF import.

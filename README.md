<div align="center">

# MLPocr (Multi-Page Screen & Image OCR)

**Offline multi-page screen, PDF, image & handwritten notes OCR suite for Windows & Android**

[![Release](https://img.shields.io/github/v/release/rawh00l/multi-page-screen-ocr?style=for-the-badge&color=0A84FF)](https://github.com/rawh00l/multi-page-screen-ocr/releases)
[![Windows](https://img.shields.io/badge/Windows-10%20%2F%2011-0078D6?style=for-the-badge&logo=windows)](DOWNLOADS.md#1-windows-desktop-zip)
[![Android ARM64](https://img.shields.io/badge/Android%20arm64-8.0%2B-3DDC84?style=for-the-badge&logo=android&logoColor=white)](DOWNLOADS.md#2-android--modern-phones-arm64-v8a-recommended)
[![Android ARMv7](https://img.shields.io/badge/Android%20armv7-32--bit-28CD41?style=for-the-badge&logo=android&logoColor=white)](DOWNLOADS.md#3-android--older-32-bit-phones-armeabi-v7a)
[![Android x86_64](https://img.shields.io/badge/Android%20x86__64-Emulators-64748B?style=for-the-badge&logo=android&logoColor=white)](DOWNLOADS.md#4-android--emulators--x86_64-tablets-x86_64)
[![License: MIT](https://img.shields.io/badge/License-MIT-34C759?style=for-the-badge)](LICENSE)

Extract text from **multi-page slides, scrolling web documents, local PDFs, image batches, and handwritten notebook scans** — 100% free, zero API keys, zero telemetry, with coordinate-aligned output auto-copied straight to your Clipboard.

[Downloads & Release History](DOWNLOADS.md) • [All GitHub Releases](https://github.com/rawh00l/multi-page-screen-ocr/releases) • [Privacy Policy](PRIVACY.md) • [Terms of Service](TERMS.md) • [Changelog](CHANGELOG.md) • [User Guide](GUIDE.md)

</div>

---

## Downloads & Version History

All previous releases (`v1.0.0`, `v1.1.0`, `v1.2.0`, `v1.3.0`, `v1.4.0`, `v1.4.1`, `v1.4.2`, `v1.4.3`, `v1.4.4`, `v1.4.5`, `v1.4.6`, `v1.5.0`, `v1.5.1`, `v1.5.2`, `v1.5.3`) remain archived and downloadable on GitHub. Choose your target platform:

### 1. Windows Desktop (`.zip`)
- **Latest (`v1.5.3`)**: [Multi-Page-Screen-OCR-win.zip](https://github.com/rawh00l/multi-page-screen-ocr/releases/download/v1.5.3/Multi-Page-Screen-OCR-win.zip) *(~149 KB)* — Windows 10/11 (`x64`), includes `Install-MultiPageOCR.bat` (`MLPocr` Desktop + Start Menu shortcuts) and portable `Launch-MultiPageOCR.bat`.
- **Full Windows History**: [View all Windows releases (`v1.0.0` – `v1.5.3`)](DOWNLOADS.md#1-windows-desktop-zip)

### 2. Android — Modern Phones (`arm64-v8a` Recommended)
- **Latest (`v1.5.3`)**: [MultiPageScreenOCR-arm64-v8a.apk](https://github.com/rawh00l/multi-page-screen-ocr/releases/download/v1.5.3/MultiPageScreenOCR-arm64-v8a.apk) *(20.9 MB)* — Android 8.0+ (API 26+), Release-signed R8 split build (`MLPocr`) for modern 64-bit ARM smartphones with bundled ML Kit + ONNX Runtime.
- **Full arm64-v8a History**: [View arm64-v8a releases & archive](DOWNLOADS.md#2-android--modern-phones-arm64-v8a-recommended)

### 3. Android — Older 32-bit Phones (`armeabi-v7a`)
- **Latest (`v1.5.3`)**: [MultiPageScreenOCR-armeabi-v7a.apk](https://github.com/rawh00l/multi-page-screen-ocr/releases/download/v1.5.3/MultiPageScreenOCR-armeabi-v7a.apk) *(18.8 MB)* — Android 8.0+ (API 26+), lean Release-signed split build (`MLPocr`) for older 32-bit ARM phones.
- **Full armeabi-v7a History**: [View armeabi-v7a releases & archive](DOWNLOADS.md#3-android--older-32-bit-phones-armeabi-v7a)

### 4. Android — Emulators & `x86_64` Tablets
- **Latest (`v1.5.3`)**: [MultiPageScreenOCR-x86_64.apk](https://github.com/rawh00l/multi-page-screen-ocr/releases/download/v1.5.3/MultiPageScreenOCR-x86_64.apk) *(23.6 MB)* — Android Studio / PC Android Emulators & `x86_64` devices.
- **Archived Pre-Split Builds (`v1.0.0` – `v1.2.0`)**: [View archived unified APKs](DOWNLOADS.md#5-archived-unified-android-releases-v100--v120)

---

## Key Features

- **Dual Offline OCR Engines (Free, Zero API Keys)**:
  - **Standard (Fast Print):** Instant printed text OCR using Microsoft `Windows.Media.Ocr` (Windows) and Google ML Kit Text Recognition (Android).
  - **Pro Handwriting AI (`PP-OCRv5 Mobile`):** On-demand offline neural detector + recognizer via ONNX Runtime supporting **English**, **Hindi / Devanagari**, and **Latin** handwritten notes without uploading a single byte to any server.
- **Boost Faded Ink & Shadows (`Boost Ink`)**: Illumination-flattening contrast filter removes shadows on notebook photos while preserving pen strokes cleanly.
- **Direct Multi-Page PDF & Batch Image Queue**: Render `.pdf` documents locally via `Windows.Data.Pdf` (Windows) and `PdfRenderer` (Android), or load up to 50 images in one batch.
- **Auto Multi-Page Screen Capture & Area Crop**:
  - **Windows:** Drag a region rectangle, set page count or **Auto-detect end**, pick a navigation trigger (`Page Down`, `Arrow`, `Space`, or `Scroll`), and auto-capture entire decks.
  - **Android:** **Floating Capture Bubble** (`Snap`, `Auto 1.5s / 2s / 3.5s`, `Area` crop overlay, `OCR`) using `MediaProjection` over any reader app.
- **Smart Formatting & Cleanup**: `(Y, X)` coordinate row reconstruction for aligned columns/questions, automatic 3+ page watermark/header removal, **Clean Formatting**, **Append Mode**, and **Auto-reset queue**.
- **Auto / Light / Dark Themes & GitHub Updates**: System-synced themes + built-in ABI/platform-aware GitHub Releases update checker.

---

## How It Works

### Windows Dual-Engine Batch Suite
1. **Capture & Import:** Grabs DPI-aware screen regions (`CopyFromScreen`), pastes Clipboard images, loads image batches, or renders local PDFs via WinRT `Windows.Data.Pdf.PdfDocument`.
2. **Preprocessing & OCR:** Optional **Boost Ink** (`LockBits` illumination normalization) + **2x Bicubic Upscaling**, processed locally via `Windows.Media.Ocr` or optional `HandwritingOrt` (`PP-OCRv5` ONNX via `Microsoft.ML.OnnxRuntime` stored in `%LOCALAPPDATA%\MultiPageScreenOCR\handwriting`).
3. **Layout & Export:** Clusters words by `(Y, X)` coordinates, strips headers repeated across 3+ pages, and copies formatted text to Clipboard.

### Android Floating Capture & Handwriting Suite
1. **Floating Overlay & Region Crop:** Uses `SYSTEM_ALERT_WINDOW` + `MediaProjection` (`FOREGROUND_SERVICE_MEDIA_PROJECTION`) to capture frames cleanly while you read/scroll any app, with optional region crop (`NormalizedRegion`).
2. **On-Device OCR Pipeline:** Processes bitmaps with ML Kit (`TextRecognition`) or on-demand **PP-OCRv5 ONNX** (`HandwritingOcrEngine.kt` using DBNet BFS + PCA deskew + CTC greedy decoding in pure Kotlin + `onnxruntime-android`).

---

## Project Structure

```text
multi-page-ocr/
├── MultiPageOCR.ps1             # Windows WPF GUI, region selector, PDF & batch OCR controller
├── ocr-core.ps1                 # WinRT Ocr/Pdf bridge, Boost Ink, PP-OCRv5 C# ONNX engine, updater
├── Install-MultiPageOCR.bat     # 1-click Windows installer (Desktop + Start Menu shortcuts)
├── Launch-MultiPageOCR.bat      # Portable 1-click Windows launcher
├── Uninstall-MultiPageOCR.bat   # Clean Windows uninstaller
├── app-icon.ico                 # Subtle custom Windows app icon
├── tests/
│   └── ocr.test.ps1             # Automated syntax, WPF XAML, OCR & watermark filter tests
├── android/                     # Native Kotlin + Jetpack Compose Android app
│   ├── app/build.gradle.kts     # minSdk 26, R8 minify, RSA release signing & per-ABI splits
│   ├── gradle/libs.versions.toml
│   └── app/src/main/kotlin/com/example/multipagescreenocr/
│       ├── capture/FloatingCaptureService.kt
│       ├── data/CaptureRepository.kt
│       ├── ocr/{OcrEngineCore,HandwritingOcrEngine}.kt
│       ├── ui/{main/MainScreen,MainScreenViewModel,theme}/
│       └── update/AppUpdater.kt
├── DOWNLOADS.md                 # Platform-separated downloads & full release history (v1.0.0–v1.4.0)
├── CHANGELOG.md                 # Detailed release changelog
├── PRIVACY.md                   # Offline privacy policy
├── TERMS.md                     # Terms of Service & user responsibility
├── GUIDE.md                     # Step-by-step usage guide
└── LICENSE                      # MIT License
```

---

## Running & Building From Source

### Windows (`PowerShell 5.1+`)
```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File ".\MultiPageOCR.ps1"
# Run automated Windows tests:
powershell -NoProfile -ExecutionPolicy Bypass -File ".\tests\ocr.test.ps1"
```

### Android (`Gradle / Split Release APKs`)
```powershell
cd android
.\gradlew.bat testDebugUnitTest assembleRelease --no-daemon
# Outputs:
#   app\build\outputs\apk\release\app-arm64-v8a-release.apk
#   app\build\outputs\apk\release\app-armeabi-v7a-release.apk
#   app\build\outputs\apk\release\app-x86_64-release.apk
```

---

## Support & License
- **Maintainer & Support:** Rahul Patel — `pr918120@gmail.com`
- Released under the [MIT License](LICENSE). See [PRIVACY.md](PRIVACY.md) and [TERMS.md](TERMS.md).

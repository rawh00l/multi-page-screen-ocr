# Multi-Page Screen & Image OCR Extractor (Windows)

[![CI](https://github.com/rawh00l/multi-page-screen-ocr/actions/workflows/ci.yml/badge.svg)](https://github.com/rawh00l/multi-page-screen-ocr/actions/workflows/ci.yml)
![Platform: Windows 10/11](https://img.shields.io/badge/Platform-Windows%2010%2F11-0078D6)
![Zero External Deps](https://img.shields.io/badge/OCR%20Engine-Windows%20Built--in%20WinRT-brightgreen)
![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)

A fast, offline, zero-dependency Windows desktop utility that overcomes the single-screen limitation of built-in screen text extractors by capturing **multiple slides, scrolling web pages, or batch image queues** and copying all extracted text to your Clipboard in one operation.

> **Privacy & Copyright Notice:** Runs 100% locally via Microsoft's built-in `Windows.Media.Ocr` API. No data leaves your computer. See [PRIVACY.md](PRIVACY.md).

---

## Key Features

- **Pro Handwriting AI (100% Free, Offline, Zero API Key):** Optional on-demand **PP-OCRv5 Mobile** engine via ONNX Runtime (`English`, `Hindi / Devanagari`, `Latin` scripts) on both Windows and Android, paired with **Boost Faded Ink** illumination cleaning for shadowed handwritten notebook scans & PDFs.
- **Direct Multi-Page PDF Support (Windows & Android):** Render `.pdf` documents locally via built-in `Windows.Data.Pdf` (Windows) and `PdfRenderer` (Android) in addition to screen capture and image batches.
- **Auto / Light / Dark Theme:** Follows Windows/Android system theme in `Auto` mode or lets you switch manually anytime (persisted across launches).
- **Clean & Clear Output Controls:** One-tap **Clear Text**, **Clean Formatting**, **Append Mode**, and **Auto-reset queue after OCR** so consecutive batches start cleanly.
- **Auto Multi-Page Capture:** Select a screen region once, set page count or enable **Auto-detect total pages (capture until end)**, choose a page-turn action (`Page Down`, `Right Arrow`, `Down Arrow`, `Spacebar`, or `Mouse Wheel Scroll Down`), and let the tool capture every page automatically.
- **Manual Multi-Snap & File Batch Queue:** Snap irregular pages manually, paste screenshots from Clipboard, or load multiple `.png` / `.jpg` / `.bmp` files and OCR them all in order.
- **2x Bicubic Upscaling:** Doubles image resolution before OCR for higher accuracy on small fonts, options, and subscripts.
- **Coordinate-Sorted Layout Reconstruction:** Groups OCR words by visual `(Y, X)` coordinates so numbered questions and multi-column tables stay properly aligned.
- **Auto-Watermark / Footer Filter:** Automatically strips lines repeated identically across 3 or more pages.
- **Local PNG Archiving:** Optionally saves clean page PNGs under `captures/` for reviewing visual diagrams and equations.
- **In-App Help & Legal Dialogs:** Built-in *About*, *How to Use*, *Help & Support*, and *Privacy & Terms* dialogs inside `Menu ▾`.

---

## Download & Quick Start (Windows & Android)

### Option A: Windows 10/11 — Direct Download & 1-Click Install
1. Download **[Multi-Page-Screen-OCR-win.zip](https://github.com/rawh00l/multi-page-screen-ocr/releases/latest/download/Multi-Page-Screen-OCR-win.zip)** from [GitHub Releases](https://github.com/rawh00l/multi-page-screen-ocr/releases/latest).
2. Extract the ZIP folder.
3. Double-click **`Install-MultiPageOCR.bat`** to install to `%LOCALAPPDATA%\MultiPageScreenOCR` and add **Desktop + Start Menu** shortcuts *(or double-click **`Launch-MultiPageOCR.bat`** to run portably without installing)*.

### Option B: Android 8.0+ — Lightweight Per-ABI APK Downloads
Choose the APK matching your device *(split APKs remove unused architectures while bundling offline ML Kit + ONNX Runtime for on-demand PP-OCRv5 Handwriting AI)*:
- **Modern Phones (64-bit ARM — Recommended):** **[MultiPageScreenOCR-arm64-v8a.apk](https://github.com/rawh00l/multi-page-screen-ocr/releases/latest/download/MultiPageScreenOCR-arm64-v8a.apk)**
- **Older 32-bit Phones:** **[MultiPageScreenOCR-armeabi-v7a.apk](https://github.com/rawh00l/multi-page-screen-ocr/releases/latest/download/MultiPageScreenOCR-armeabi-v7a.apk)**
- **Android Emulators / x86_64:** **[MultiPageScreenOCR-x86_64.apk](https://github.com/rawh00l/multi-page-screen-ocr/releases/latest/download/MultiPageScreenOCR-x86_64.apk)**

**Android Capabilities:**
   - **Select Capture Area Overlay:** Tap *Select Area* (or `Area` on the floating bubble) and drag over your PDF/slide region to exclude browser toolbars, or reset to Full Screen anytime.
   - **Floating Capture Bubble:** Tap `Snap` per page with haptic feedback, or `Auto` (`1.5s / 2s / 3.5s`) while scrolling manually, with automatic duplicate-page stopping.
   - **Thumbnail Queue Strip** with individual `×` remove, **Multi-Image Batch Picker** (`PickMultipleVisualMedia`), and **Built-in Multi-Page PDF Renderer** (`PdfRenderer`).
   - **100% Offline On-Device OCR** via Google ML Kit + Auto/Light/Dark theme + Clean/Clear/Append/Auto-reset + **ABI-aware Update Checker** (`Menu -> Check for Updates`) + Copy All / Share / Save `.txt`.

### Option C: Run Windows Version From Source
- Windows 10 or Windows 11 with PowerShell 5.1+ (built-in)
- English (or user profile) Windows OCR language pack installed (default on Windows 10/11)

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File ".\MultiPageOCR.ps1"
```

---

## Project Structure

```text
multi-page-ocr/
├── MultiPageOCR.ps1             # WinForms/WPF GUI, region selector overlay & batch queue
├── ocr-core.ps1                 # WinRT OcrEngine bridge, 2x upscale, layout sort & watermark filter
├── Install-MultiPageOCR.bat     # 1-click Windows installer (Desktop + Start Menu shortcuts)
├── Launch-MultiPageOCR.bat      # Portable 1-click launcher
├── Uninstall-MultiPageOCR.bat   # Clean uninstaller
├── android/                     # Jetpack Compose Android app (ML Kit offline OCR + Floating Bubble + PDF)
├── tests/
│   └── ocr.test.ps1             # Automated syntax, OCR & watermark filter verification
├── README.md
├── GUIDE.md                     # Step-by-step usage guide for browsers, slides & images
├── PRIVACY.md                   # Offline privacy policy, copyright notice & MIT disclaimer
└── LICENSE                      # MIT License
```

---

## Running Tests

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File ".\tests\ocr.test.ps1"
```

---

## Support, Privacy & License
- **Support / Contact:** Rahul Patel — `pr918120@gmail.com`
- **[User Guide](GUIDE.md)** • **[Privacy Policy & Legal Disclaimer](PRIVACY.md)** • **[MIT License](LICENSE)**

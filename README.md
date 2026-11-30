# Multi-Page Screen & Image OCR Extractor (Windows)

[![CI](https://github.com/USERNAME/multi-page-screen-ocr/actions/workflows/ci.yml/badge.svg)](https://github.com/USERNAME/multi-page-screen-ocr/actions/workflows/ci.yml)
![Platform: Windows 10/11](https://img.shields.io/badge/Platform-Windows%2010%2F11-0078D6)
![Zero External Deps](https://img.shields.io/badge/OCR%20Engine-Windows%20Built--in%20WinRT-brightgreen)
![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)

A fast, offline, zero-dependency Windows desktop utility that overcomes the single-screen limitation of built-in screen text extractors by capturing **multiple slides, scrolling web pages, or batch image queues** and copying all extracted text to your Clipboard in one operation.

> **Privacy & Copyright Notice:** Runs 100% locally via Microsoft's built-in `Windows.Media.Ocr` API. No data leaves your computer. See [PRIVACY.md](PRIVACY.md).

---

## Key Features

- **Auto Multi-Page Capture:** Select a screen region once, set page count or enable **Auto-detect total pages (capture until end)**, choose a page-turn action (`Page Down`, `Right Arrow`, `Down Arrow`, `Spacebar`, or `Mouse Wheel Scroll Down`), and let the tool capture every page automatically.
- **Manual Multi-Snap & File Batch Queue:** Snap irregular pages manually, paste screenshots from Clipboard, or load multiple `.png` / `.jpg` / `.bmp` files and OCR them all in order.
- **2x Bicubic Upscaling:** Doubles image resolution before OCR for higher accuracy on small fonts, options, and subscripts.
- **Coordinate-Sorted Layout Reconstruction:** Groups OCR words by visual `(Y, X)` coordinates so numbered questions and multi-column tables stay properly aligned.
- **Auto-Watermark / Footer Filter:** Automatically strips lines repeated identically across 3 or more pages.
- **Local PNG Archiving:** Optionally saves clean page PNGs under `captures/` for reviewing visual diagrams and equations.
- **In-App Help & Legal Dialogs:** Built-in *About*, *How to Use*, and *Privacy & Terms* dialogs directly inside the GUI.

---

## Quick Start

### Requirements
- Windows 10 or Windows 11 with PowerShell 5.1+ (built-in)
- English (or user profile) Windows OCR language pack installed (default on Windows 10/11)

### Launch
```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File ".\MultiPageOCR.ps1"
```

---

## Project Structure

```text
multi-page-ocr/
├── MultiPageOCR.ps1             # WinForms GUI, region selector overlay & batch queue
├── ocr-core.ps1                 # WinRT OcrEngine bridge, 2x upscale, layout sort & watermark filter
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

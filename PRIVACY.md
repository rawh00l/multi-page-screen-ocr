# Privacy Policy — Multi-Page Screen & Image OCR

**Effective Date:** December 3, 2026

## 1. Privacy Policy (100% Local & Offline)

**Multi-Page Screen & Image OCR Extractor** operates strictly locally on your Windows PC or Android device:

- **Offline Dual-Engine OCR:**
  - **Windows:** Uses Microsoft's native `Windows.Media.Ocr` API and `Windows.Data.Pdf.PdfDocument`, plus optional on-device **PP-OCRv5 Mobile** models via ONNX Runtime (`%LOCALAPPDATA%\MultiPageScreenOCR\handwriting`).
  - **Android:** Uses Google ML Kit's on-device Text Recognition v2 model and Android `PdfRenderer`, plus optional on-device **PP-OCRv5 Mobile** models (`filesDir/handwriting_models`).
- **Zero Telemetry / Explicit Network Actions Only:** Neither app uploads screenshots, PDFs, handwritten notes, or extracted text to any server or cloud AI API, and neither collects analytics. Network access is used **only** when you explicitly choose **Check for Updates** (GitHub Releases) or **Download Handwriting Pack** (public model files).
- **Local Files & Android Permissions:** On Windows, optional PNGs in `captures/` and `.txt` exports stay locally on your PC. On Android, Screen Capture (`MediaProjection`) and Overlay (`SYSTEM_ALERT_WINDOW`) operate strictly while the Floating Capture notification is active and stop immediately when you tap `OCR` or `Close`.

For full usage terms and disclaimers, see [TERMS.md](TERMS.md) and the [MIT License](LICENSE).

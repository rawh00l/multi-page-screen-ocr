# Privacy Policy, Copyright Notice & Legal Disclaimer

**Effective Date:** November 30, 2026

## 1. Privacy Policy (100% Local & Offline)

**Multi-Page Screen & Image OCR Extractor** operates exclusively on your local Windows machine:

- **Offline Built-in OCR:** Windows uses Microsoft's native `Windows.Media.Ocr` WinRT API; Android uses Google ML Kit's on-device offline Text Recognition model.
- **Zero Telemetry / Optional Update Check Only:** Neither app uploads screenshots, documents, or extracted text, and neither collects analytics or telemetry. Network access is used **only** when you explicitly tap/click **Check for Updates** to fetch public release metadata/installers from GitHub Releases.
- **Local Files & Android Permissions:** On Windows, optional PNGs in `captures/` and `.txt` exports stay locally on your PC. On Android, Screen Capture (`MediaProjection`) and Overlay (`SYSTEM_ALERT_WINDOW`) operate strictly while the Floating Capture notification is active, and the optional Accessibility Service (`Auto-Scroll Helper`) is used solely to dispatch scroll/swipe gestures during active Auto-Capture (it never reads screen text or keystrokes).

---

## 2. User Responsibility & Copyright Compliance

- This tool is a general-purpose accessibility and productivity utility.
- Users are solely responsible for ensuring they have the necessary rights, licenses, or permissions to capture, extract text from, or store any documents, slides, or images.
- Do not use this tool to circumvent digital rights management (DRM) or to redistribute copyrighted third-party materials without authorization.

---

## 3. Disclaimer of Warranties & Limitation of Liability

This software is provided **"AS IS"** under the [MIT License](LICENSE), without warranty of any kind. OCR accuracy varies depending on screen DPI, fonts, watermarks, and mathematical formatting. In no event shall the author(s) or contributor(s) be liable for any claim, damages, or liability arising from use of this software.

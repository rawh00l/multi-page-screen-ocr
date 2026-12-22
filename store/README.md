# Microsoft Store (MSIX) Publishing Guide — MLPocr

Publishing MLPocr as an MSIX package in the **Microsoft Store** lets Windows trust Microsoft's Store signature automatically — removing SmartScreen warnings on install, auto-update, and uninstall cleanly for every user.

## 1. Register Free Developer Account
1. Open **https://storedeveloper.microsoft.com** and sign in with your personal Microsoft Account (individual registration fee is **Free**).
2. Complete quick identity verification (Govt ID + selfie).
3. In Partner Center → **Apps and games** → **New product** → **MSIX or PWA app** → reserve name **`MLPocr`** (or `MLPocr — Multi-Page Screen & PDF OCR`).

## 2. Copy Your Product Identity
In Partner Center → **Product management** → **Product Identity**, copy these 3 exact fields:
- **Package/Identity/Name** (example: `12345RahulPatel.MLPocr`)
- **Package/Identity/Publisher** (example: `CN=XXXXXXXX-XXXX-XXXX-XXXX-XXXXXXXXXXXX`)
- **Package/Properties/PublisherDisplayName**

## 3. Build Your Store `.msix` Package
Run this single PowerShell command from the repo root (replacing the 3 values from Step 2):

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File ".\store\Build-Msix.ps1" `
  -IdentityName "YOUR_IDENTITY_NAME" `
  -Publisher "CN=YOUR_PUBLISHER_GUID" `
  -PublisherDisplayName "Rahul Patel" `
  -Version "1.10.1.0"
```

The script automatically locates Windows SDK `makeappx.exe` (or downloads `Microsoft.Windows.SDK.BuildTools` cleanly), stages the MSIX-compliant runtime (`MultiPageOCR.ps1`, `ocr-core.ps1`, `vision-ocr.ps1`, `MLPocr.exe`, `lib\zxing.dll`, `Assets\*.png`), and writes `dist\MLPocr-1.10.1.0-x64.msix`.

> **Note:** No local code-signing certificate is needed for Store submission — Microsoft Store signs your `.msix` upon certification.

## 4. Upload to Partner Center
1. Go to your Partner Center submission → **Packages** → upload `dist\MLPocr-1.10.1.0-x64.msix`.
2. Fill **Store listings** (short description, screenshots, Privacy Policy URL `https://rahool.me/privacy`), **Age ratings**, and **Properties** (`Utilities & tools`), then click **Submit to the Store**.

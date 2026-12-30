# Core Windows Built-in OCR & Screen Capture helpers (Smart v2)
# Uses 2x Bicubic upscaling + Y/X word-coordinate layout reconstruction + repeated-watermark removal.

Add-Type -AssemblyName System.Drawing
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Runtime.WindowsRuntime

Add-Type @"
using System;
using System.Runtime.InteropServices;

public class NativeInput {
    [DllImport("user32.dll")]
    public static extern bool SetProcessDPIAware();

    [DllImport("user32.dll")]
    public static extern void mouse_event(uint dwFlags, int dx, int dy, int dwData, UIntPtr dwExtraInfo);

    [DllImport("user32.dll")]
    public static extern bool SetCursorPos(int X, int Y);

    [DllImport("user32.dll", CharSet = CharSet.Auto)]
    public static extern IntPtr SendMessage(IntPtr hWnd, uint Msg, IntPtr wParam, IntPtr lParam);

    [DllImport("user32.dll", SetLastError = true)]
    public static extern bool RegisterHotKey(IntPtr hWnd, int id, uint fsModifiers, uint vk);

    [DllImport("user32.dll", SetLastError = true)]
    public static extern bool UnregisterHotKey(IntPtr hWnd, int id);

    [DllImport("kernel32.dll", SetLastError = true)]
    public static extern uint SetThreadExecutionState(uint esFlags);

    public const uint ES_CONTINUOUS = 0x80000000;
    public const uint ES_SYSTEM_REQUIRED = 0x00000001;
    public const uint ES_DISPLAY_REQUIRED = 0x00000002;
    public const uint WM_SETICON = 0x0080;
    public const int  WM_HOTKEY = 0x0312;
    public const uint MOD_CONTROL = 0x0002;
    public const uint MOD_SHIFT = 0x0004;
    public const uint MOD_NOREPEAT = 0x4000;
    public const uint VK_O = 0x4F;
    public const uint VK_F = 0x46;
    public const uint MOUSEEVENTF_WHEEL = 0x0800;
    public const uint MOUSEEVENTF_LEFTDOWN = 0x0002;
    public const uint MOUSEEVENTF_LEFTUP = 0x0004;

    public static void ScrollDown(int x, int y, int wheelSteps) {
        SetCursorPos(x, y);
        mouse_event(MOUSEEVENTF_WHEEL, 0, 0, -120 * wheelSteps, UIntPtr.Zero);
    }

    public static void ClickAt(int x, int y) {
        SetCursorPos(x, y);
        mouse_event(MOUSEEVENTF_LEFTDOWN, 0, 0, 0, UIntPtr.Zero);
        mouse_event(MOUSEEVENTF_LEFTUP, 0, 0, 0, UIntPtr.Zero);
    }

    public static void KeepAwake(bool enable) {
        if (enable) {
            SetThreadExecutionState(ES_CONTINUOUS | ES_SYSTEM_REQUIRED | ES_DISPLAY_REQUIRED);
        } else {
            SetThreadExecutionState(ES_CONTINUOUS);
        }
    }
}
"@

Add-Type -ReferencedAssemblies System.Drawing @"
using System;
using System.Collections.Generic;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Drawing.Imaging;
using System.Globalization;
using System.IO;
using System.Text;

public sealed class MlpPdfWord {
    public string Text;
    public double X;
    public double Y;
    public double Width;
    public double Height;
}

public static class MlpPdfWriter {
    private static byte[] EncodeOpaqueJpeg(Bitmap src, out int width, out int height) {
        width = Math.Max(1, src.Width);
        height = Math.Max(1, src.Height);
        using (var flat = new Bitmap(width, height, PixelFormat.Format24bppRgb)) {
            using (var g = Graphics.FromImage(flat)) {
                g.Clear(Color.White);
                g.InterpolationMode = InterpolationMode.HighQualityBicubic;
                g.DrawImage(src, 0, 0, width, height);
            }
            using (var ms = new MemoryStream()) {
                ImageCodecInfo jpgCodec = null;
                foreach (var c in ImageCodecInfo.GetImageEncoders()) {
                    if (c.MimeType == "image/jpeg") { jpgCodec = c; break; }
                }
                if (jpgCodec != null) {
                    using (var ep = new EncoderParameters(1)) {
                        ep.Param[0] = new EncoderParameter(System.Drawing.Imaging.Encoder.Quality, 90L);
                        flat.Save(ms, jpgCodec, ep);
                    }
                } else {
                    flat.Save(ms, ImageFormat.Jpeg);
                }
                return ms.ToArray();
            }
        }
    }

    private static string EscapePdfWinAnsi(string s) {
        if (string.IsNullOrEmpty(s)) return "";
        var sb = new StringBuilder(s.Length);
        foreach (char ch in s) {
            if (ch == '\\') sb.Append("\\\\");
            else if (ch == '(') sb.Append("\\(");
            else if (ch == ')') sb.Append("\\)");
            else if (ch >= 32 && ch <= 126) sb.Append(ch);
            else if (ch >= 160 && ch <= 255) sb.Append("\\" + Convert.ToString((int)ch, 8).PadLeft(3, '0'));
            else sb.Append(' ');
        }
        return sb.ToString();
    }

    public static void WriteSearchablePdf(string outputPath, Bitmap[] pages, MlpPdfWord[][] wordsPerPage) {
        if (pages == null || pages.Length == 0) throw new ArgumentException("No images provided for PDF export.");
        var objs = new List<byte[]>();
        Action<byte[]> addObj = (b) => objs.Add(b);
        Func<string, byte[]> ascii = (s) => Encoding.ASCII.GetBytes(s);

        // Object 1: Catalog, Object 2: Pages (placeholders filled below), Object 3: Font Helvetica
        addObj(null);
        addObj(null);
        addObj(ascii("<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica /Encoding /WinAnsiEncoding >>"));

        var pageObjIds = new List<int>();
        for (int i = 0; i < pages.Length; i++) {
            int w, h;
            byte[] jpg = EncodeOpaqueJpeg(pages[i], out w, out h);
            int imgObjId = objs.Count + 1;
            using (var imgStream = new MemoryStream()) {
                byte[] hdr = ascii(string.Format(CultureInfo.InvariantCulture,
                    "<< /Type /XObject /Subtype /Image /Width {0} /Height {1} /ColorSpace /DeviceRGB /BitsPerComponent 8 /Filter /DCTDecode /Length {2} >>\nstream\n",
                    w, h, jpg.Length));
                imgStream.Write(hdr, 0, hdr.Length);
                imgStream.Write(jpg, 0, jpg.Length);
                byte[] ftr = ascii("\nendstream");
                imgStream.Write(ftr, 0, ftr.Length);
                addObj(imgStream.ToArray());
            }

            var contentSb = new StringBuilder();
            var words = (wordsPerPage != null && i < wordsPerPage.Length) ? wordsPerPage[i] : null;
            if (words != null && words.Length > 0) {
                contentSb.Append("BT\n3 Tr\n");
                foreach (var wd in words) {
                    if (wd == null || string.IsNullOrWhiteSpace(wd.Text)) continue;
                    string esc = EscapePdfWinAnsi(wd.Text.Trim());
                    if (string.IsNullOrWhiteSpace(esc)) continue;
                    double fs = Math.Max(6.0, wd.Height * 0.85);
                    double pdfY = Math.Max(0.0, h - (wd.Y + wd.Height * 0.85));
                    double estWidth = Math.Max(1.0, wd.Text.Trim().Length * fs * 0.52);
                    double hScale = Math.Max(40.0, Math.Min(260.0, (wd.Width / estWidth) * 100.0));
                    contentSb.AppendFormat(CultureInfo.InvariantCulture,
                        "/F1 {0:F2} Tf {1:F1} Tz 1 0 0 1 {2:F2} {3:F2} Tm ({4}) Tj\n",
                        fs, hScale, wd.X, pdfY, esc);
                }
                contentSb.Append("100 Tz\nET\n");
            }
            contentSb.AppendFormat(CultureInfo.InvariantCulture, "q {0} 0 0 {1} 0 0 cm /Im0 Do Q\n", w, h);

            byte[] contentBytes = ascii(contentSb.ToString());
            int contentObjId = objs.Count + 1;
            using (var cs = new MemoryStream()) {
                byte[] hdr = ascii(string.Format(CultureInfo.InvariantCulture, "<< /Length {0} >>\nstream\n", contentBytes.Length));
                cs.Write(hdr, 0, hdr.Length);
                cs.Write(contentBytes, 0, contentBytes.Length);
                byte[] ftr = ascii("\nendstream");
                cs.Write(ftr, 0, ftr.Length);
                addObj(cs.ToArray());
            }

            int pageObjId = objs.Count + 1;
            addObj(ascii(string.Format(CultureInfo.InvariantCulture,
                "<< /Type /Page /Parent 2 0 R /MediaBox [0 0 {0} {1}] /Resources << /XObject << /Im0 {2} 0 R >> /Font << /F1 3 0 R >> >> /Contents {3} 0 R >>",
                w, h, imgObjId, contentObjId)));
            pageObjIds.Add(pageObjId);
        }

        objs[0] = ascii("<< /Type /Catalog /Pages 2 0 R >>");
        var kids = new StringBuilder();
        foreach (int id in pageObjIds) kids.Append(id).Append(" 0 R ");
        objs[1] = ascii(string.Format(CultureInfo.InvariantCulture, "<< /Type /Pages /Kids [{0}] /Count {1} >>", kids.ToString().Trim(), pageObjIds.Count));

        using (var fs = new FileStream(outputPath, FileMode.Create, FileAccess.Write, FileShare.None)) {
            byte[] header = new byte[] { (byte)'%', (byte)'P', (byte)'D', (byte)'F', (byte)'-', (byte)'1', (byte)'.', (byte)'4', (byte)'\n', (byte)'%', 0xE2, 0xE3, 0xCF, 0xD3, (byte)'\n' };
            fs.Write(header, 0, header.Length);

            var offsets = new long[objs.Count + 1];
            for (int i = 0; i < objs.Count; i++) {
                offsets[i + 1] = fs.Position;
                byte[] prefix = ascii((i + 1).ToString(CultureInfo.InvariantCulture) + " 0 obj\n");
                fs.Write(prefix, 0, prefix.Length);
                fs.Write(objs[i], 0, objs[i].Length);
                byte[] suffix = ascii("\nendobj\n");
                fs.Write(suffix, 0, suffix.Length);
            }

            long xrefPos = fs.Position;
            byte[] xrefHdr = ascii(string.Format(CultureInfo.InvariantCulture, "xref\n0 {0}\n0000000000 65535 f \n", objs.Count + 1));
            fs.Write(xrefHdr, 0, xrefHdr.Length);
            for (int i = 1; i <= objs.Count; i++) {
                byte[] entry = ascii(string.Format(CultureInfo.InvariantCulture, "{0:D10} 00000 n \n", offsets[i]));
                fs.Write(entry, 0, entry.Length);
            }
            byte[] trailer = ascii(string.Format(CultureInfo.InvariantCulture, "trailer\n<< /Size {0} /Root 1 0 R >>\nstartxref\n{1}\n%%EOF\n", objs.Count + 1, xrefPos));
            fs.Write(trailer, 0, trailer.Length);
        }
    }
}
"@

$null = [Windows.Storage.Streams.InMemoryRandomAccessStream, Windows.Storage.Streams, ContentType = WindowsRuntime]
$null = [Windows.Storage.StorageFile, Windows.Storage, ContentType = WindowsRuntime]
$null = [Windows.Data.Pdf.PdfDocument, Windows.Data.Pdf, ContentType = WindowsRuntime]
$null = [Windows.Data.Pdf.PdfPageRenderOptions, Windows.Data.Pdf, ContentType = WindowsRuntime]
$null = [Windows.Graphics.Imaging.BitmapDecoder, Windows.Graphics.Imaging, ContentType = WindowsRuntime]
$null = [Windows.Graphics.Imaging.BitmapEncoder, Windows.Graphics.Imaging, ContentType = WindowsRuntime]
$null = [Windows.Graphics.Imaging.SoftwareBitmap, Windows.Graphics.Imaging, ContentType = WindowsRuntime]
$null = [Windows.Media.Ocr.OcrEngine, Windows.Media.Ocr, ContentType = WindowsRuntime]
$null = [Windows.Media.Ocr.OcrResult, Windows.Media.Ocr, ContentType = WindowsRuntime]

function Await-WinRT {
    param(
        [Parameter(Mandatory)]$WinRtTask,
        [Parameter(Mandatory)][Type]$ResultType
    )
    $asTaskGeneric = ([System.WindowsRuntimeSystemExtensions].GetMethods() | Where-Object {
        $_.Name -eq 'AsTask' -and $_.GetParameters().Count -eq 1 -and $_.GetParameters()[0].ParameterType.Name -eq 'IAsyncOperation`1'
    })[0]
    $asTask = $asTaskGeneric.MakeGenericMethod($ResultType)
    $netTask = $asTask.Invoke($null, @($WinRtTask))
    $netTask.Wait(-1) | Out-Null
    return $netTask.Result
}

function Await-WinRTAction {
    param([Parameter(Mandatory)]$WinRtAction)
    $asTask = ([System.WindowsRuntimeSystemExtensions].GetMethods() | Where-Object {
        $_.Name -eq 'AsTask' -and $_.GetParameters().Count -eq 1 -and $_.GetParameters()[0].ParameterType.Name -eq 'IAsyncAction'
    })[0]
    $netTask = $asTask.Invoke($null, @($WinRtAction))
    $netTask.Wait(-1) | Out-Null
}

function Get-AvailableWindowsOcrLanguages {
    $list = New-Object System.Collections.Generic.List[hashtable]
    try {
        foreach ($lang in [Windows.Media.Ocr.OcrEngine]::AvailableRecognizerLanguages) {
            if ($lang -and -not [string]::IsNullOrWhiteSpace($lang.LanguageTag)) {
                $list.Add(@{
                    Tag         = [string]$lang.LanguageTag
                    DisplayName = [string]$lang.DisplayName
                })
            }
        }
    } catch {}
    return ,([hashtable[]]$list.ToArray())
}

function Get-WindowsOcrEngine {
    param([string]$LanguageTag = "Auto")
    $engine = $null
    if (-not [string]::IsNullOrWhiteSpace($LanguageTag) -and $LanguageTag -ne "Auto") {
        try {
            $lang = [Windows.Globalization.Language]::new($LanguageTag)
            if ([Windows.Media.Ocr.OcrEngine]::IsLanguageSupported($lang)) {
                $engine = [Windows.Media.Ocr.OcrEngine]::TryCreateFromLanguage($lang)
            }
        } catch {}
    }
    if (-not $engine) {
        $engine = [Windows.Media.Ocr.OcrEngine]::TryCreateFromUserProfileLanguages()
    }
    if (-not $engine) {
        $lang = [Windows.Globalization.Language]::new("en-US")
        $engine = [Windows.Media.Ocr.OcrEngine]::TryCreateFromLanguage($lang)
    }
    return $engine
}

function Scale-BitmapForOcr {
    param([System.Drawing.Bitmap]$Bitmap, [double]$Scale = 2.0)
    $newW = [Math]::Max(1, [int]($Bitmap.Width * $Scale))
    $newH = [Math]::Max(1, [int]($Bitmap.Height * $Scale))
    # Cap max dimension to keep OCR fast & within WinRT limits
    if ($newW -gt 4200 -or $newH -gt 4200) {
        return $null
    }
    $scaled = New-Object System.Drawing.Bitmap($newW, $newH)
    $g = [System.Drawing.Graphics]::FromImage($scaled)
    try {
        $g.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
        $g.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::HighQuality
        $g.PixelOffsetMode = [System.Drawing.Drawing2D.PixelOffsetMode]::HighQuality
        $g.DrawImage($Bitmap, 0, 0, $newW, $newH)
    } finally {
        $g.Dispose()
    }
    return $scaled
}

function Format-OcrResultByLayout {
    param([Parameter(Mandatory)]$OcrResult)
    if (-not $OcrResult -or $OcrResult.Lines.Count -eq 0) { return "" }

    # Collect every word with its visual bounding box (Y center, X left, height)
    $words = New-Object System.Collections.Generic.List[object]
    foreach ($line in $OcrResult.Lines) {
        foreach ($w in $line.Words) {
            $rect = $w.BoundingRect
            $words.Add([PSCustomObject]@{
                Text = $w.Text
                X = $rect.X
                Right = $rect.X + $rect.Width
                YCenter = $rect.Y + ($rect.Height / 2.0)
                Height = [Math]::Max(8.0, $rect.Height)
            })
        }
    }
    if ($words.Count -eq 0) { return "" }

    # Sort top-to-bottom, then cluster words whose vertical centers are within half a line height
    $sorted = $words | Sort-Object YCenter, X
    $rows = New-Object System.Collections.Generic.List[object]
    $currentRow = New-Object System.Collections.Generic.List[object]
    $rowAnchorY = $sorted[0].YCenter
    $rowTol = $sorted[0].Height * 0.65

    foreach ($w in $sorted) {
        if ([Math]::Abs($w.YCenter - $rowAnchorY) -le $rowTol) {
            $currentRow.Add($w)
        } else {
            $rows.Add($currentRow)
            $currentRow = New-Object System.Collections.Generic.List[object]
            $currentRow.Add($w)
            $rowAnchorY = $w.YCenter
            $rowTol = $w.Height * 0.65
        }
    }
    if ($currentRow.Count -gt 0) { $rows.Add($currentRow) }

    # Reconstruct each row left-to-right, adding wider gap for columns/tables
    $outLines = New-Object System.Collections.Generic.List[string]
    foreach ($row in $rows) {
        $ordered = $row | Sort-Object X
        $sb = New-Object System.Text.StringBuilder
        $prevRight = $null
        foreach ($w in $ordered) {
            if ($null -ne $prevRight) {
                $gap = $w.X - $prevRight
                if ($gap -gt ($w.Height * 1.8)) {
                    $null = $sb.Append("    ")
                } else {
                    $null = $sb.Append(" ")
                }
            }
            $null = $sb.Append($w.Text)
            $prevRight = $w.Right
        }
        $outLines.Add($sb.ToString())
    }
    return ($outLines -join [Environment]::NewLine)
}

function Invoke-OcrDetailedOnBitmap {
    param(
        [Parameter(Mandatory)][System.Drawing.Bitmap]$Bitmap,
        [Parameter(Mandatory)]$OcrEngine,
        [bool]$Upscale2x = $true,
        [bool]$BoostInk = $false
    )
    $boostedBmp = $null
    $workBmp = $Bitmap
    if ($BoostInk) {
        if (Get-Command ConvertTo-CleanOcrBitmap -ErrorAction SilentlyContinue) {
            $boostedBmp = ConvertTo-CleanOcrBitmap -Bitmap $Bitmap
        } else {
            $boostedBmp = Enhance-BitmapInk -Bitmap $Bitmap
        }
        $workBmp = $boostedBmp
    }
    $targetBmp = $workBmp
    $createdScaled = $null
    $appliedScale = 1.0
    if ($Upscale2x) {
        $maxSideNow = [Math]::Max($workBmp.Width, $workBmp.Height)
        $scaleFactor = if ($maxSideNow -ge 2000) { 1.0 } elseif ($maxSideNow -ge 1400) { 1.5 } elseif ($maxSideNow -ge 1150) { 2.0 } else { 2.5 }
        if ($scaleFactor -gt 1.05) {
            if (($workBmp.Width * $scaleFactor) -gt 3800 -or ($workBmp.Height * $scaleFactor) -gt 3800) {
                $scaleFactor = [Math]::Min(3800.0 / [Math]::Max(1, $workBmp.Width), 3800.0 / [Math]::Max(1, $workBmp.Height))
            }
            if ($scaleFactor -gt 1.05) {
                $createdScaled = Scale-BitmapForOcr -Bitmap $workBmp -Scale $scaleFactor
                if ($createdScaled) {
                    $targetBmp = $createdScaled
                    $appliedScale = $scaleFactor
                }
            }
        }
    }

    $ms = New-Object System.IO.MemoryStream
    $ras = New-Object Windows.Storage.Streams.InMemoryRandomAccessStream
    $softBmp = $null
    try {
        $targetBmp.Save($ms, [System.Drawing.Imaging.ImageFormat]::Png)
        $bytes = $ms.ToArray()

        $writer = New-Object Windows.Storage.Streams.DataWriter($ras.GetOutputStreamAt(0))
        $writer.WriteBytes($bytes)
        $storeOp = $writer.StoreAsync()
        $null = Await-WinRT -WinRtTask $storeOp -ResultType ([uint32])
        $null = $writer.DetachStream()
        $writer.Dispose()

        $decoder = Await-WinRT -WinRtTask ([Windows.Graphics.Imaging.BitmapDecoder]::CreateAsync($ras)) -ResultType ([Windows.Graphics.Imaging.BitmapDecoder])
        $softBmp = Await-WinRT -WinRtTask ($decoder.GetSoftwareBitmapAsync()) -ResultType ([Windows.Graphics.Imaging.SoftwareBitmap])
        $ocrResult = Await-WinRT -WinRtTask ($OcrEngine.RecognizeAsync($softBmp)) -ResultType ([Windows.Media.Ocr.OcrResult])

        $wordList = New-Object System.Collections.Generic.List[MlpPdfWord]
        if ($ocrResult -and $ocrResult.Lines) {
            foreach ($line in $ocrResult.Lines) {
                foreach ($w in $line.Words) {
                    $r = $w.BoundingRect
                    $pw = New-Object MlpPdfWord
                    $pw.Text = [string]$w.Text
                    $pw.X = $r.X / $appliedScale
                    $pw.Y = $r.Y / $appliedScale
                    $pw.Width = [Math]::Max(2.0, $r.Width / $appliedScale)
                    $pw.Height = [Math]::Max(6.0, $r.Height / $appliedScale)
                    $wordList.Add($pw)
                }
            }
        }
        $cleanText = Normalize-MathGlitches -Text (Format-OcrResultByLayout -OcrResult $ocrResult)
        return @{
            Text  = $cleanText
            Words = $wordList.ToArray()
        }
    } finally {
        if ($softBmp) { try { $softBmp.Dispose() } catch {} }
        $ms.Dispose()
        $ras.Dispose()
        if ($createdScaled) { $createdScaled.Dispose() }
        if ($boostedBmp) { $boostedBmp.Dispose() }
    }
}

function Invoke-OcrOnBitmap {
    param(
        [Parameter(Mandatory)][System.Drawing.Bitmap]$Bitmap,
        [Parameter(Mandatory)]$OcrEngine,
        [bool]$Upscale2x = $true,
        [bool]$BoostInk = $false
    )
    $res = Invoke-OcrDetailedOnBitmap -Bitmap $Bitmap -OcrEngine $OcrEngine -Upscale2x $Upscale2x -BoostInk $BoostInk
    return [string]$res.Text
}

$script:ZXingLoaded = $false
function Ensure-BarcodeDecoderLoaded {
    if ($script:ZXingLoaded) { return $true }
    try {
        $candidates = @(
            (Join-Path $PSScriptRoot "lib\zxing.dll"),
            (Join-Path $PSScriptRoot "zxing.dll")
        )
        foreach ($cand in $candidates) {
            if (Test-Path $cand) {
                # Load from RAM bytes so updating lib\zxing.dll never hits an OS file lock
                [byte[]]$dllBytes = [System.IO.File]::ReadAllBytes($cand)
                $null = [System.Reflection.Assembly]::Load($dllBytes)
                $script:ZXingLoaded = $true
                return $true
            }
        }
    } catch {}
    return $false
}

function New-MemoryDrawingIcon {
    param(
        [Parameter(Mandatory)][string]$Path,
        [int]$Width = 0,
        [int]$Height = 0
    )
    if (-not (Test-Path $Path)) { return $null }
    [byte[]]$bytes = [System.IO.File]::ReadAllBytes($Path)
    $ms = New-Object System.IO.MemoryStream(, $bytes)
    try {
        if ($Width -gt 0 -and $Height -gt 0) {
            return (New-Object System.Drawing.Icon($ms, $Width, $Height))
        }
        return (New-Object System.Drawing.Icon($ms))
    } finally {
        $ms.Dispose()
    }
}

function Test-IsPackagedStoreApp {
    param([string]$ScriptRoot = $PSScriptRoot)
    try {
        $pkgType = [Type]::GetType("Windows.ApplicationModel.Package, Windows, ContentType=WindowsRuntime")
        if ($pkgType) {
            $cur = $pkgType.GetProperty("Current").GetValue($null, $null)
            if ($cur) { return $true }
        }
    } catch {}
    if (-not [string]::IsNullOrWhiteSpace($ScriptRoot)) {
        if ($ScriptRoot -match '(?i)\\WindowsApps\\') { return $true }
    }
    return $false
}

function Invoke-BarcodeScanOnBitmap {
    param([Parameter(Mandatory)][System.Drawing.Bitmap]$Bitmap)
    if (-not (Ensure-BarcodeDecoderLoaded)) { return @() }
    $flat = $null
    try {
        $flat = New-Object System.Drawing.Bitmap($Bitmap.Width, $Bitmap.Height, [System.Drawing.Imaging.PixelFormat]::Format24bppRgb)
        $g = [System.Drawing.Graphics]::FromImage($flat)
        try {
            $g.Clear([System.Drawing.Color]::White)
            $g.DrawImage($Bitmap, 0, 0, $Bitmap.Width, $Bitmap.Height)
        } finally {
            $g.Dispose()
        }
        $reader = New-Object ZXing.BarcodeReader
        $reader.AutoRotate = $true
        $reader.Options.TryHarder = $true
        # Restrict automatic document barcode detection to 2D formats to avoid false UPC_E hits on dense exam text/lines
        $fmtList = New-Object 'System.Collections.Generic.List[ZXing.BarcodeFormat]'
        foreach ($bfName in @("QR_CODE", "DATA_MATRIX", "AZTEC", "PDF_417")) {
            try { $fmtList.Add([ZXing.BarcodeFormat]::$bfName) } catch {}
        }
        if ($fmtList.Count -gt 0) { $reader.Options.PossibleFormats = $fmtList }
        $results = $reader.DecodeMultiple($flat)
        if (-not $results -or $results.Count -eq 0) {
            $single = $reader.Decode($flat)
            if ($single) { $results = @($single) }
        }
        $out = New-Object System.Collections.Generic.List[string]
        $seen = @{}
        foreach ($r in @($results)) {
            if ($r -and -not [string]::IsNullOrWhiteSpace($r.Text)) {
                $fmt = [string]$r.BarcodeFormat
                $val = [string]$r.Text.Trim()
                $key = "$fmt|$val"
                if (-not $seen.ContainsKey($key)) {
                    $seen[$key] = $true
                    $out.Add("[$fmt] $val")
                }
            }
        }
        return $out.ToArray()
    } catch {
        return @()
    } finally {
        if ($flat) { $flat.Dispose() }
    }
}

function Remove-RepeatedWatermarks {
    param(
        [Parameter(Mandatory)][AllowEmptyString()][AllowEmptyCollection()][string[]]$PageTexts,
        [int]$MinPageOccurrences = 3
    )
    if ($PageTexts.Count -lt $MinPageOccurrences) { return ,([string[]]$PageTexts) }

    $linePageCounts = @{}
    foreach ($p in $PageTexts) {
        $seenOnPage = @{}
        foreach ($rawLine in ($p -split "\r?\n")) {
            $norm = ($rawLine.Trim() -replace "\s+", " ")
            if ($norm.Length -ge 8 -and -not ($norm -match "^(\(a\)|\(b\)|\(c\)|\(d\)|[0-9]+\.)")) {
                if (-not $seenOnPage.ContainsKey($norm)) {
                    $seenOnPage[$norm] = $true
                    $linePageCounts[$norm] = [int]$linePageCounts[$norm] + 1
                }
            }
        }
    }

    $noise = @{}
    foreach ($k in $linePageCounts.Keys) {
        if ($linePageCounts[$k] -ge $MinPageOccurrences) {
            $noise[$k] = $true
        }
    }

    $cleaned = @()
    foreach ($p in $PageTexts) {
        $kept = foreach ($rawLine in ($p -split "\r?\n")) {
            $norm = ($rawLine.Trim() -replace "\s+", " ")
            if (-not $noise.ContainsKey($norm)) { $rawLine }
        }
        $cleaned += ($kept -join [Environment]::NewLine)
    }
    return ,([string[]]$cleaned)
}

function Normalize-MathGlitches {
    param([string]$Text)
    if ([string]::IsNullOrEmpty($Text)) { return "" }
    $out = [regex]::Replace($Text, '(^|[\s=(,])\+\-(\s*(?:\d|[a-zA-Z(]))', '$1' + [char]0x00B1 + '$2')
    # Repair bullet symbols misread as leading apostrophes near real bullet lines
    if ($out.Contains([char]0x2022)) {
        $lines = $out -split "\r?\n"
        for ($i = 0; $i -lt $lines.Count; $i++) {
            if ($lines[$i] -match "^'\s+\S") {
                $prevBul = ($i -gt 0 -and $lines[$i - 1].TrimStart().StartsWith([char]0x2022))
                $nextBul = ($i -lt ($lines.Count - 1) -and $lines[$i + 1].TrimStart().StartsWith([char]0x2022))
                if ($prevBul -or $nextBul) {
                    $lines[$i] = [char]0x2022 + $lines[$i].Substring(1)
                }
            }
        }
        $out = $lines -join [Environment]::NewLine
    }
    return $out
}

function Test-LikelyMathOrMatrixContent {
    param([string]$Text)
    if ([string]::IsNullOrWhiteSpace($Text)) { return $false }
    if ($Text -match '[\u222B\u2211\u220F\u221A\u00B1\u2264\u2265\u2260\u221E\u2202\u2207]') { return $true }
    if ($Text -match '(^|[\s=])\+\-\s*[0-9a-zA-Z(]') { return $true }
    $lines = @($Text -split "\r?\n" | ForEach-Object { $_.Trim() } | Where-Object { $_ -ne "" })
    $hasSplitBracket = $false
    $shortMathRows = 0
    foreach ($l in $lines) {
        $opens = ([regex]::Matches($l, '\[')).Count
        $closes = ([regex]::Matches($l, '\]')).Count
        if ($opens -ne $closes) { $hasSplitBracket = $true }
        if ($l -match '^[0-9a-zA-Z+\-*/=^()\[\]|\s]{1,18}$' -and $l -match '\d') { $shortMathRows++ }
    }
    $mathKeyword = ($Text -match '(?i)\b(matrix|determinant|integral|derivative|equation|evaluate|value of x)\b')
    return (($hasSplitBracket -and ($mathKeyword -or $shortMathRows -ge 1)) -or ($mathKeyword -and $shortMathRows -ge 2))
}

function Clean-ExtractedText {
    param([string]$Text)
    if ([string]::IsNullOrWhiteSpace($Text)) { return "" }
    $normalized = Normalize-MathGlitches -Text $Text
    $lines = $normalized -split "\r?\n"
    $out = New-Object System.Collections.Generic.List[string]
    $blankRun = 0
    foreach ($raw in $lines) {
        $keepSpacing = ($raw -match '[\u23A1\u23A2\u23A3\u23A4\u23A5\u23A6]|\\begin\{')
        $t = if ($keepSpacing) { $raw.TrimEnd() } else { ($raw -replace "[ \t]{2,}", " ").Trim() }
        if ([string]::IsNullOrWhiteSpace($t)) {
            $blankRun++
            if ($blankRun -le 1 -and $out.Count -gt 0) { $out.Add("") }
        } else {
            $blankRun = 0
            $out.Add($t)
        }
    }
    return (($out -join [Environment]::NewLine).Trim())
}

function Get-WindowsSystemDarkMode {
    try {
        $val = Get-ItemPropertyValue -Path "HKCU:\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize" -Name "AppsUseLightTheme" -ErrorAction Stop
        return ($val -eq 0)
    } catch {
        return $false
    }
}

function Resolve-IsDarkTheme {
    param([string]$Mode = $script:ThemeMode)
    switch ($Mode) {
        "Dark"  { return $true }
        "Light" { return $false }
        default { return (Get-WindowsSystemDarkMode) }
    }
}

function Test-IsNewerVersion {
    param([string]$Current, [string]$Latest)
    $cur = ($Current -replace '^[vV]', '').Split('.') | ForEach-Object { [int]($_ -replace '[^0-9]', '') }
    $lat = ($Latest -replace '^[vV]', '').Split('.') | ForEach-Object { [int]($_ -replace '[^0-9]', '') }
    $max = [Math]::Max($cur.Count, $lat.Count)
    for ($i = 0; $i -lt $max; $i++) {
        $c = if ($i -lt $cur.Count) { $cur[$i] } else { 0 }
        $l = if ($i -lt $lat.Count) { $lat[$i] } else { 0 }
        if ($l -gt $c) { return $true }
        if ($l -lt $c) { return $false }
    }
    return $false
}

function Select-WindowsReleaseZipAsset {
    param([Parameter(Mandatory)]$Assets)
    $arr = @($Assets)
    $winZip = $arr | Where-Object { $_.name -match 'win.*\.zip$' } | Select-Object -First 1
    if (-not $winZip) {
        $winZip = $arr | Where-Object { $_.name -match '\.zip$' -and $_.name -notmatch '(clipper|extension|chrome|edge)' } | Select-Object -First 1
    }
    return $winZip
}

function Get-LatestGitHubRelease {
    param([string]$Repo = "rawh00l/multi-page-screen-ocr")
    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
    $url = "https://api.github.com/repos/$Repo/releases/latest"
    $headers = @{ "Accept" = "application/vnd.github+json"; "User-Agent" = "MultiPageScreenOCR-Win" }
    $resp = Invoke-RestMethod -Uri $url -Headers $headers -TimeoutSec 10
    $zipAsset = Select-WindowsReleaseZipAsset -Assets $resp.assets
    return @{
        Version = [string]$resp.tag_name
        Notes   = [string]$resp.body
        ZipUrl  = if ($zipAsset) { [string]$zipAsset.browser_download_url } else { $null }
        HtmlUrl = [string]$resp.html_url
    }
}

function Capture-ScreenRegion {
    param([System.Drawing.Rectangle]$Rect)
    $bmp = New-Object System.Drawing.Bitmap($Rect.Width, $Rect.Height)
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    try {
        $g.CopyFromScreen($Rect.Location, [System.Drawing.Point]::Empty, $Rect.Size)
    } finally {
        $g.Dispose()
    }
    return $bmp
}

function Get-BitmapSignature {
    param([System.Drawing.Bitmap]$Bitmap)
    $thumb = New-Object System.Drawing.Bitmap(16, 16)
    $g = [System.Drawing.Graphics]::FromImage($thumb)
    try {
        $g.DrawImage($Bitmap, 0, 0, 16, 16)
        $sb = New-Object System.Text.StringBuilder
        for ($y = 0; $y -lt 16; $y++) {
            for ($x = 0; $x -lt 16; $x++) {
                $p = $thumb.GetPixel($x, $y)
                $gray = [int](($p.R + $p.G + $p.B) / 48)
                $null = $sb.Append($gray.ToString("X"))
            }
        }
        return $sb.ToString()
    } finally {
        $g.Dispose()
        $thumb.Dispose()
    }
}

function Enhance-BitmapInk {
    param([Parameter(Mandatory)][System.Drawing.Bitmap]$Bitmap)
    $w = $Bitmap.Width
    $h = $Bitmap.Height

    $src24 = New-Object System.Drawing.Bitmap($w, $h, [System.Drawing.Imaging.PixelFormat]::Format24bppRgb)
    $gSrc = [System.Drawing.Graphics]::FromImage($src24)
    try {
        $gSrc.DrawImage($Bitmap, (New-Object System.Drawing.Rectangle(0, 0, $w, $h)), 0, 0, $w, $h, [System.Drawing.GraphicsUnit]::Pixel)
    } finally { $gSrc.Dispose() }

    $outBmp = New-Object System.Drawing.Bitmap($w, $h, [System.Drawing.Imaging.PixelFormat]::Format24bppRgb)
    $rect = New-Object System.Drawing.Rectangle(0, 0, $w, $h)
    $dSrc = $src24.LockBits($rect, [System.Drawing.Imaging.ImageLockMode]::ReadOnly, [System.Drawing.Imaging.PixelFormat]::Format24bppRgb)
    $dOut = $outBmp.LockBits($rect, [System.Drawing.Imaging.ImageLockMode]::WriteOnly, [System.Drawing.Imaging.PixelFormat]::Format24bppRgb)
    try {
        $bytes = [Math]::Abs($dSrc.Stride) * $h
        $bSrc = New-Object byte[] $bytes
        $bOut = New-Object byte[] $bytes
        [System.Runtime.InteropServices.Marshal]::Copy($dSrc.Scan0, $bSrc, 0, $bytes)
        $stride = [Math]::Abs($dSrc.Stride)

        # Build 256-bin luminance histogram (1% black ink -> 85% paper white stretch)
        $hist = New-Object int[] 256
        $totalPx = $w * $h
        for ($y = 0; $y -lt $h; $y++) {
            $row = $y * $stride
            for ($x = 0; $x -lt $w; $x++) {
                $i = $row + ($x * 3)
                $lum = [int](0.114 * $bSrc[$i] + 0.587 * $bSrc[$i + 1] + 0.299 * $bSrc[$i + 2])
                if ($lum -gt 255) { $lum = 255 }
                $hist[$lum]++
            }
        }
        $tLo = [int]($totalPx * 0.01)
        $tHi = [int]($totalPx * 0.85)
        $cum = 0; $lo = 0; $hi = 255; $foundLo = $false
        for ($k = 0; $k -lt 256; $k++) {
            $cum += $hist[$k]
            if (-not $foundLo -and $cum -ge $tLo) { $lo = $k; $foundLo = $true }
            if ($cum -ge $tHi) { $hi = $k; break }
        }
        $span = $hi - $lo
        if ($span -lt 25) {
            [System.Array]::Copy($bSrc, $bOut, $bytes)
        } else {
            $scale = 255.0 / $span
            $lut = New-Object byte[] 256
            for ($k = 0; $k -lt 256; $k++) {
                $v = [int](($k - $lo) * $scale)
                if ($v -lt 0) { $v = 0 } elseif ($v -gt 255) { $v = 255 }
                $lut[$k] = [byte]$v
            }
            for ($y = 0; $y -lt $h; $y++) {
                $row = $y * $stride
                for ($x = 0; $x -lt $w; $x++) {
                    $i = $row + ($x * 3)
                    $bOut[$i]     = $lut[$bSrc[$i]]
                    $bOut[$i + 1] = $lut[$bSrc[$i + 1]]
                    $bOut[$i + 2] = $lut[$bSrc[$i + 2]]
                }
            }
        }
        [System.Runtime.InteropServices.Marshal]::Copy($bOut, 0, $dOut.Scan0, $bytes)
    } finally {
        $src24.UnlockBits($dSrc); $src24.Dispose()
        $outBmp.UnlockBits($dOut)
    }
    return $outBmp
}

function New-OpaqueBitmapFromImage {
    param(
        [Parameter(Mandatory)][System.Drawing.Image]$Image,
        [int]$MaxSide = 2600
    )
    # Honor EXIF Orientation tag (0x0112) so portrait mobile camera photos aren't fed sideways
    try {
        if ($Image.PropertyIdList -contains 0x0112) {
            $prop = $Image.GetPropertyItem(0x0112)
            $orient = if ($prop.Value.Length -ge 2) { [BitConverter]::ToUInt16($prop.Value, 0) } else { [int]$prop.Value[0] }
            $rot = switch ($orient) {
                2 { [System.Drawing.RotateFlipType]::RotateNoneFlipX }
                3 { [System.Drawing.RotateFlipType]::Rotate180FlipNone }
                4 { [System.Drawing.RotateFlipType]::Rotate180FlipX }
                5 { [System.Drawing.RotateFlipType]::Rotate90FlipX }
                6 { [System.Drawing.RotateFlipType]::Rotate90FlipNone }
                7 { [System.Drawing.RotateFlipType]::Rotate270FlipX }
                8 { [System.Drawing.RotateFlipType]::Rotate270FlipNone }
                default { [System.Drawing.RotateFlipType]::RotateNoneFlipNone }
            }
            if ($rot -ne [System.Drawing.RotateFlipType]::RotateNoneFlipNone) {
                $Image.RotateFlip($rot)
            }
            try { $Image.RemovePropertyItem(0x0112) } catch {}
        }
    } catch {}

    $origW = [Math]::Max(1, [int]$Image.Width)
    $origH = [Math]::Max(1, [int]$Image.Height)
    $maxDim = [Math]::Max($origW, $origH)
    $scale = if ($MaxSide -gt 0 -and $maxDim -gt $MaxSide) { $MaxSide / [double]$maxDim } else { 1.0 }
    $w = [Math]::Max(1, [int][Math]::Round($origW * $scale))
    $h = [Math]::Max(1, [int][Math]::Round($origH * $scale))

    $bmp = New-Object System.Drawing.Bitmap($w, $h, [System.Drawing.Imaging.PixelFormat]::Format24bppRgb)
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    try {
        $g.Clear([System.Drawing.Color]::White)
        if ($scale -lt 0.999) {
            $g.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
        }
        $g.DrawImage($Image, 0, 0, $w, $h)
    } finally {
        $g.Dispose()
    }
    return $bmp
}

function ConvertTo-OpaqueBitmapFromStream {
    param([Parameter(Mandatory)][System.IO.Stream]$Stream)
    if ($Stream.CanSeek) { $Stream.Position = 0 }
    try {
        $img = [System.Drawing.Image]::FromStream($Stream)
        try {
            return (New-OpaqueBitmapFromImage -Image $img)
        } finally {
            $img.Dispose()
        }
    } catch {
        # Fallback to WinRT WIC BitmapDecoder (handles WebP, HEIF, exotic PNGs)
        if ($Stream.CanSeek) { $Stream.Position = 0 }
        $ras = New-Object Windows.Storage.Streams.InMemoryRandomAccessStream
        $encMs = New-Object System.IO.MemoryStream
        try {
            $netWrite = [System.IO.WindowsRuntimeStreamExtensions]::AsStreamForWrite($ras)
            $Stream.CopyTo($netWrite)
            $netWrite.Flush()
            $ras.Seek(0)
            $dec = Await-WinRT -WinRtTask ([Windows.Graphics.Imaging.BitmapDecoder]::CreateAsync($ras)) -ResultType ([Windows.Graphics.Imaging.BitmapDecoder])
            $sb = Await-WinRT -WinRtTask ($dec.GetSoftwareBitmapAsync()) -ResultType ([Windows.Graphics.Imaging.SoftwareBitmap])
            $outRas = New-Object Windows.Storage.Streams.InMemoryRandomAccessStream
            try {
                $enc = Await-WinRT -WinRtTask ([Windows.Graphics.Imaging.BitmapEncoder]::CreateAsync([Windows.Graphics.Imaging.BitmapEncoder]::PngEncoderId, $outRas)) -ResultType ([Windows.Graphics.Imaging.BitmapEncoder])
                $enc.SetSoftwareBitmap($sb)
                Await-WinRTAction -WinRtAction ($enc.FlushAsync())
                $outRead = [System.IO.WindowsRuntimeStreamExtensions]::AsStreamForRead($outRas)
                $outRead.Position = 0
                $img2 = [System.Drawing.Image]::FromStream($outRead)
                try {
                    return (New-OpaqueBitmapFromImage -Image $img2)
                } finally {
                    $img2.Dispose()
                    $outRead.Dispose()
                }
            } finally {
                $sb.Dispose()
                $outRas.Dispose()
            }
        } finally {
            $encMs.Dispose()
            $ras.Dispose()
        }
    }
}

function Get-ClipboardImages {
    $results = New-Object System.Collections.Generic.List[hashtable]

    # 1. Copied image files from File Explorer / desktop apps (Ctrl+C on files)
    try {
        if ([System.Windows.Forms.Clipboard]::ContainsFileDropList()) {
            $exts = @(".png", ".jpg", ".jpeg", ".bmp", ".webp", ".gif", ".tif", ".tiff")
            foreach ($p in [System.Windows.Forms.Clipboard]::GetFileDropList()) {
                if (-not [string]::IsNullOrWhiteSpace($p) -and (Test-Path $p -PathType Leaf)) {
                    $ext = [System.IO.Path]::GetExtension($p).ToLowerInvariant()
                    if ($exts -contains $ext) {
                        $fs = [System.IO.File]::OpenRead($p)
                        try {
                            $bmp = ConvertTo-OpaqueBitmapFromStream -Stream $fs
                            $results.Add(@{ Label = [System.IO.Path]::GetFileName($p); Bitmap = $bmp })
                        } finally {
                            $fs.Dispose()
                        }
                    }
                }
            }
            if ($results.Count -gt 0) {
                return ,([object[]]$results.ToArray())
            }
        }
    } catch {}

    # 2. Lossless PNG stream (Chrome, Edge, WhatsApp, Snipping Tool)
    foreach ($fmt in @("PNG", "image/png")) {
        try {
            if ([System.Windows.Forms.Clipboard]::ContainsData($fmt)) {
                $data = [System.Windows.Forms.Clipboard]::GetData($fmt)
                if ($data -is [System.IO.Stream]) {
                    try {
                        $bmp = ConvertTo-OpaqueBitmapFromStream -Stream $data
                        $results.Add(@{ Label = "Clipboard"; Bitmap = $bmp })
                        return ,([object[]]$results.ToArray())
                    } finally {
                        $data.Dispose()
                    }
                } elseif ($data -is [byte[]]) {
                    $ms = New-Object System.IO.MemoryStream(,([byte[]]$data))
                    try {
                        $bmp = ConvertTo-OpaqueBitmapFromStream -Stream $ms
                        $results.Add(@{ Label = "Clipboard"; Bitmap = $bmp })
                        return ,([object[]]$results.ToArray())
                    } finally {
                        $ms.Dispose()
                    }
                }
            }
        } catch {}
    }

    # 3. WPF Clipboard BitmapSource (handles CF_DIBV5 & alpha screenshots where WinForms returns $null)
    try {
        if (-not ("System.Windows.Clipboard" -as [type])) {
            Add-Type -AssemblyName PresentationCore
        }
        if ([System.Windows.Clipboard]::ContainsImage()) {
            $src = [System.Windows.Clipboard]::GetImage()
            if ($null -ne $src) {
                $enc = New-Object System.Windows.Media.Imaging.PngBitmapEncoder
                $enc.Frames.Add([System.Windows.Media.Imaging.BitmapFrame]::Create($src))
                $ms = New-Object System.IO.MemoryStream
                try {
                    $enc.Save($ms)
                    $bmp = ConvertTo-OpaqueBitmapFromStream -Stream $ms
                    $results.Add(@{ Label = "Clipboard"; Bitmap = $bmp })
                    return ,([object[]]$results.ToArray())
                } finally {
                    $ms.Dispose()
                }
            }
        }
    } catch {}

    # 4. WinForms Clipboard.GetImage fallback (explicit null guard so Bitmap($null) never throws)
    try {
        if ([System.Windows.Forms.Clipboard]::ContainsImage()) {
            $img = [System.Windows.Forms.Clipboard]::GetImage()
            if ($null -ne $img) {
                try {
                    $bmp = New-OpaqueBitmapFromImage -Image $img
                    $results.Add(@{ Label = "Clipboard"; Bitmap = $bmp })
                    return ,([object[]]$results.ToArray())
                } finally {
                    $img.Dispose()
                }
            }
        }
    } catch {}

    return ,([object[]]@())
}

function Convert-PdfToBitmaps {
    param(
        [Parameter(Mandatory)][string]$PdfPath,
        [int]$MaxPages = 50
    )
    $results = New-Object System.Collections.Generic.List[hashtable]
    $file = Await-WinRT -WinRtTask ([Windows.Storage.StorageFile]::GetFileFromPathAsync($PdfPath)) -ResultType ([Windows.Storage.StorageFile])
    $pdfDoc = Await-WinRT -WinRtTask ([Windows.Data.Pdf.PdfDocument]::LoadFromFileAsync($file)) -ResultType ([Windows.Data.Pdf.PdfDocument])
    $count = [Math]::Min([int]$pdfDoc.PageCount, $MaxPages)
    for ($i = 0; $i -lt $count; $i++) {
        $page = $pdfDoc.GetPage([uint32]$i)
        $ras = New-Object Windows.Storage.Streams.InMemoryRandomAccessStream
        try {
            $opts = New-Object Windows.Data.Pdf.PdfPageRenderOptions
            $targetW = [Math]::Max(1600, [Math]::Min(2600, [int]($page.Size.Width * 2.2)))
            $opts.DestinationWidth = [uint32]$targetW
            Await-WinRTAction -WinRtAction ($page.RenderToStreamAsync($ras, $opts))
            $netStream = [System.IO.WindowsRuntimeStreamExtensions]::AsStreamForRead($ras)
            try {
                $bmp = ConvertTo-OpaqueBitmapFromStream -Stream $netStream
            } finally {
                $netStream.Dispose()
            }
            $results.Add(@{ Label = "PDF Page $($i + 1)"; Bitmap = $bmp })
        } finally {
            $ras.Dispose()
            $page.Dispose()
        }
    }
    return $results
}

function Export-BitmapsToPdf {
    param(
        [Parameter(Mandatory)][System.Drawing.Bitmap[]]$Bitmaps,
        [Parameter(Mandatory)][string]$OutputPath,
        $OcrEngine = $null,
        [bool]$Searchable = $true,
        [bool]$BoostInk = $false
    )
    if ($Bitmaps.Count -eq 0) { throw "No images provided for PDF export." }
    $wordPages = New-Object System.Collections.Generic.List[MlpPdfWord[]]
    $engineToUse = $OcrEngine
    if ($Searchable -and -not $engineToUse) {
        try { $engineToUse = Get-WindowsOcrEngine } catch {}
    }
    foreach ($bmp in $Bitmaps) {
        if ($Searchable -and $engineToUse) {
            try {
                $det = Invoke-OcrDetailedOnBitmap -Bitmap $bmp -OcrEngine $engineToUse -Upscale2x $true -BoostInk $BoostInk
                $wordPages.Add([MlpPdfWord[]]$det.Words)
            } catch {
                $wordPages.Add([MlpPdfWord[]]@())
            }
        } else {
            $wordPages.Add([MlpPdfWord[]]@())
        }
    }
    [MlpPdfWriter]::WriteSearchablePdf($OutputPath, $Bitmaps, $wordPages.ToArray())
}


function Convert-TableTextToDelimited {
    param(
        [string]$Text,
        [ValidateSet("csv", "tsv")][string]$Format = "csv"
    )
    if ([string]::IsNullOrWhiteSpace($Text)) { return "" }
    $lines = @($Text -split "\r?\n")
    $mdRows = New-Object System.Collections.Generic.List[string[]]

    foreach ($raw in $lines) {
        $t = $raw.Trim()
        if ([string]::IsNullOrWhiteSpace($t) -or ($t -notmatch '\|')) { continue }
        if ($t -match '^\|?\s*:?-{2,}:?\s*(\|\s*:?-{2,}:?\s*)+\|?$') { continue }
        $inner = $t
        if ($inner.StartsWith("|")) { $inner = $inner.Substring(1) }
        if ($inner.EndsWith("|")) { $inner = $inner.Substring(0, $inner.Length - 1) }
        $cells = @($inner -split '\|' | ForEach-Object { $_.Trim() })
        if ($cells.Count -ge 2 -or ($cells | Where-Object { $_.Length -gt 0 }).Count -gt 0) {
            $mdRows.Add([string[]]$cells)
        }
    }

    $rows = $null
    if ($mdRows.Count -ge 2) {
        $rows = $mdRows
    } else {
        $rows = New-Object System.Collections.Generic.List[string[]]
        $nonEmpty = @($lines | ForEach-Object { $_.TrimEnd() } | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
        $hasTabs = @($nonEmpty | Where-Object { $_ -match "`t" }).Count -gt 0
        $multiSpaceCount = @($nonEmpty | Where-Object { $_ -match '\S\s{2,}\S' }).Count
        foreach ($l in $nonEmpty) {
            if ($hasTabs) {
                $rows.Add([string[]]@($l -split "`t" | ForEach-Object { $_.Trim() }))
            } elseif ($multiSpaceCount -ge 2) {
                $rows.Add([string[]]@($l.Trim() -split '\s{2,}' | ForEach-Object { $_.Trim() }))
            } else {
                $rows.Add([string[]]@($l.Trim()))
            }
        }
    }

    if ($rows.Count -eq 0) { return "" }
    $outLines = New-Object System.Collections.Generic.List[string]
    foreach ($row in $rows) {
        if ($Format -eq "tsv") {
            $cells = @($row | ForEach-Object { ([string]$_) -replace "[\t\r\n]+", " " })
            $outLines.Add(($cells -join "`t"))
        } else {
            $cells = @($row | ForEach-Object {
                $v = [string]$_
                if ($v -match '[",\r\n]') { '"' + ($v -replace '"', '""') + '"' } else { $v }
            })
            $outLines.Add(($cells -join ","))
        }
    }
    return ($outLines -join "`r`n")
}

function Convert-TextToMarkdownNote {
    param([string]$Text)
    if ([string]::IsNullOrWhiteSpace($Text)) { return "" }
    $s = $Text.Trim()
    if ($s -match '(?is)^```(?:markdown|md)?\s*\r?\n([\s\S]*?)\r?\n```$') {
        $s = $Matches[1].Trim()
    }
    $lines = $s -split "\r?\n"
    $out = New-Object System.Collections.Generic.List[string]
    $blankRun = 0
    foreach ($raw in $lines) {
        $t = $raw.Trim()
        if ([string]::IsNullOrEmpty($t)) {
            $blankRun++
            if ($blankRun -le 1 -and $out.Count -gt 0) { $out.Add("") }
            continue
        }
        $blankRun = 0
        if ($t -match '^[•◦▪●]\s+(.+)$') {
            $out.Add("- $($Matches[1].Trim())")
        } else {
            $out.Add($raw.TrimEnd())
        }
    }
    return ($out -join "`r`n").Trim()
}

function Format-FriendlyOcrError {
    param([string]$RawMessage)
    if ([string]::IsNullOrWhiteSpace($RawMessage)) {
        return "Something went wrong while reading the image. Please try again."
    }
    $m = $RawMessage.Trim()
    if ($m -match "Enter your free Google|API key first|API_KEY_INVALID|API key not valid") {
        return "Your Gemini API key is missing or invalid. Click 'Setup API Key' to paste a valid free key from aistudio.google.com, or switch to 'Standard (Offline Print)'."
    }
    if ($m -match "401|403|Forbidden|PERMISSION_DENIED|Unauthorized") {
        return "Access denied for your API key (403). Please check that your Gemini API key is active in Google AI Studio, or generate a fresh free key."
    }
    if ($m -match "429|RESOURCE_EXHAUSTED|quota|rate limit") {
        return "Free API rate limit reached for a moment. Wait 15-30 seconds and try again, or switch to Local Ollama / Offline Print."
    }
    if ($m -match "503|UNAVAILABLE|overloaded|high demand") {
        return "Google AI servers are temporarily busy. Please try again in a few seconds."
    }
    if ($m -match "11434|Unable to connect|connection|timed out|No such host|NameResolutionFailure|network") {
        return "Could not connect to AI Vision. Check your internet connection — or if using Local Ollama, make sure Ollama is running."
    }
    if ($m -match "No readable|Could not decode|Parameter is not valid|corrupt|invalid") {
        return "This file or image could not be opened cleanly. Try re-saving it as PNG or JPG and importing again."
    }
    return "Could not complete OCR: $m"
}

function Set-PreventSleepState {
    param([bool]$Enabled)
    try {
        [NativeInput]::KeepAwake($Enabled)
    } catch {}
}

function New-ChimeWavBytes {
    param([int]$VolumePercent = 75)
    $vol = [Math]::Max(0, [Math]::Min(100, $VolumePercent))
    $sampleRate = 22050
    $durationSec = 0.42
    $numSamples = [int]($sampleRate * $durationSec)
    $dataBytes = $numSamples * 2
    $totalBytes = 44 + $dataBytes
    $buf = New-Object byte[] $totalBytes

    # RIFF PCM header
    $enc = [System.Text.Encoding]::ASCII
    [Array]::Copy($enc.GetBytes("RIFF"), 0, $buf, 0, 4)
    [Array]::Copy([BitConverter]::GetBytes([int]($totalBytes - 8)), 0, $buf, 4, 4)
    [Array]::Copy($enc.GetBytes("WAVE"), 0, $buf, 8, 4)
    [Array]::Copy($enc.GetBytes("fmt "), 0, $buf, 12, 4)
    [Array]::Copy([BitConverter]::GetBytes([int]16), 0, $buf, 16, 4)
    [Array]::Copy([BitConverter]::GetBytes([int16]1), 0, $buf, 20, 2)
    [Array]::Copy([BitConverter]::GetBytes([int16]1), 0, $buf, 22, 2)
    [Array]::Copy([BitConverter]::GetBytes([int]$sampleRate), 0, $buf, 24, 4)
    [Array]::Copy([BitConverter]::GetBytes([int]($sampleRate * 2)), 0, $buf, 28, 4)
    [Array]::Copy([BitConverter]::GetBytes([int16]2), 0, $buf, 32, 2)
    [Array]::Copy([BitConverter]::GetBytes([int16]16), 0, $buf, 34, 2)
    [Array]::Copy($enc.GetBytes("data"), 0, $buf, 36, 4)
    [Array]::Copy([BitConverter]::GetBytes([int]$dataBytes), 0, $buf, 40, 4)

    $gain = if ($vol -le 0) { 0.0 } else { [Math]::Pow($vol / 100.0, 1.35) * 0.48 }
    $twoPi = 2.0 * [Math]::PI
    for ($i = 0; $i -lt $numSamples; $i++) {
        $t = $i / [double]$sampleRate
        $s = 0.0
        if ($gain -gt 0.0) {
            # Pleasant soft two-tone Fluent completion chime (D5 -> A5)
            $env1 = if ($t -lt 0.01) { $t / 0.01 } else { [Math]::Exp(-($t - 0.01) * 11.0) }
            $tone1 = [Math]::Sin($twoPi * 587.33 * $t) * $env1 * 0.55
            $tone2 = 0.0
            if ($t -ge 0.11) {
                $t2 = $t - 0.11
                $env2 = if ($t2 -lt 0.01) { $t2 / 0.01 } else { [Math]::Exp(-($t2 - 0.01) * 9.0) }
                $tone2 = [Math]::Sin($twoPi * 880.0 * $t2) * $env2 * 0.72
            }
            $s = ($tone1 + $tone2) * $gain
        }
        $pcm = [int16][Math]::Max(-32767, [Math]::Min(32767, [int][Math]::Round($s * 32767.0)))
        [Array]::Copy([BitConverter]::GetBytes($pcm), 0, $buf, 44 + ($i * 2), 2)
    }
    return ,$buf
}

function Invoke-PlayNotificationChime {
    param([int]$VolumePercent = 75)
    if ($VolumePercent -le 0) { return }
    try {
        $wavBytes = New-ChimeWavBytes -VolumePercent $VolumePercent
        $ms = New-Object System.IO.MemoryStream (,$wavBytes)
        $player = New-Object System.Media.SoundPlayer $ms
        $player.Play()
    } catch {}
}

function Remove-OldUpdateArtifacts {
    param(
        [string]$UpdatesRoot = (Join-Path $env:LOCALAPPDATA "MultiPageScreenOCR\updates"),
        [string]$KeepVersion = "",
        [string]$CurrentVersion = ""
    )
    $removed = 0
    try {
        foreach ($tmpFile in @((Join-Path $env:TEMP "MultiPageOCR-update.zip"), (Join-Path $env:TEMP "MultiPageOCR-update-dir"))) {
            if (Test-Path $tmpFile) {
                Remove-Item $tmpFile -Recurse -Force -ErrorAction SilentlyContinue
                $removed++
            }
        }
        if (Test-Path $UpdatesRoot) {
            $keepNorm = if ($KeepVersion) { $KeepVersion.TrimStart('v','V') } else { "" }
            foreach ($entry in (Get-ChildItem -Path $UpdatesRoot -Force -ErrorAction SilentlyContinue)) {
                $verMatch = [regex]::Match($entry.Name, 'v?(\d+\.\d+\.\d+)')
                $verStr = if ($verMatch.Success) { $verMatch.Groups[1].Value } else { "" }
                $isActiveStaged = ($keepNorm -and $verStr -eq $keepNorm -and $entry.PSIsContainer -and $entry.Name -like "staged-*")
                if (-not $isActiveStaged) {
                    $shouldRemove = $true
                    if ($CurrentVersion -and $verStr -and (Test-IsNewerVersion -Current $CurrentVersion -Latest $verStr) -and $entry.PSIsContainer -and $entry.Name -like "staged-*") {
                        # Keep already-staged newer version unless explicitly superseded
                        if ($keepNorm -and $verStr -ne $keepNorm) { $shouldRemove = $true } else { $shouldRemove = $false }
                    }
                    if ($shouldRemove) {
                        Remove-Item $entry.FullName -Recurse -Force -ErrorAction SilentlyContinue
                        $removed++
                    }
                }
            }
        }
    } catch {}
    return $removed
}

function New-UpdateInstallScript {
    param(
        [Parameter(Mandatory)][string]$SourceDir,
        [Parameter(Mandatory)][string]$TargetDir,
        [string]$UpdatesRoot = "",
        [string]$TempZip = "",
        [string]$TempDir = "",
        [Parameter(Mandatory)][string]$NewVersion,
        [int]$WaitProcessId = 0,
        [string]$LogPath = "",
        [string]$PendingExePath = "",
        [string]$PendingSwapDir = "",
        [switch]$FilesAlreadyCopied,
        [switch]$NoLaunch
    )
    $escSrc = $SourceDir -replace "'", "''"
    $escDst = $TargetDir -replace "'", "''"
    $escUpd = $UpdatesRoot -replace "'", "''"
    $escZip = $TempZip -replace "'", "''"
    $escTmp = $TempDir -replace "'", "''"
    $escVer = $NewVersion.TrimStart("v", "V") -replace "'", "''"
    $escLog = $LogPath -replace "'", "''"
    $escExe = $PendingExePath -replace "'", "''"
    $escSwap = $PendingSwapDir -replace "'", "''"
    $alreadyFlag = if ($FilesAlreadyCopied) { '$true' } else { '$false' }
    $launchFlag = if ($NoLaunch) { '$false' } else { '$true' }

    return @"
`$ErrorActionPreference = 'Continue'
`$logFile = '$escLog'
function Write-UpdLog([string]`$msg) {
    if ([string]::IsNullOrWhiteSpace(`$logFile)) { return }
    try { "[`$(Get-Date -Format s)] `$msg" | Add-Content -Path `$logFile -Encoding UTF8 } catch {}
}
Write-UpdLog "Updater started (waitPid=$WaitProcessId, src='$escSrc', dst='$escDst', ver='$escVer', preCopied=$alreadyFlag, swap='$escSwap')"
if ($WaitProcessId -gt 0) {
    1..80 | ForEach-Object {
        if (-not (Get-Process -Id $WaitProcessId -ErrorAction SilentlyContinue)) { return }
        Start-Sleep -Milliseconds 60
    }
    try {
        if (Get-Process -Id $WaitProcessId -ErrorAction SilentlyContinue) {
            Stop-Process -Id $WaitProcessId -Force -ErrorAction SilentlyContinue
        }
    } catch {}
}
foreach (`$proc in (Get-Process -Name 'MLPocr' -ErrorAction SilentlyContinue)) {
    try {
        if (`$proc.Path -and (`$proc.Path -like '$escDst*')) {
            Stop-Process -Id `$proc.Id -Force -ErrorAction SilentlyContinue
        }
    } catch {}
}
Start-Sleep -Milliseconds 90

`$copiedOk = `$true
if (-not $alreadyFlag) {
    `$copiedOk = `$false
    for (`$try = 1; `$try -le 6; `$try++) {
        try {
            Copy-Item -Path '$escSrc\*' -Destination '$escDst' -Recurse -Force -ErrorAction Stop
            `$copiedOk = `$true
            break
        } catch {
            Write-UpdLog "Copy attempt `$try failed: `$(`$_.Exception.Message)"
            Start-Sleep -Milliseconds 200
        }
    }
} else {
    if (-not [string]::IsNullOrWhiteSpace('$escSwap') -and (Test-Path '$escSwap')) {
        `$copiedOk = `$false
        for (`$try = 1; `$try -le 8; `$try++) {
            try {
                Copy-Item -Path '$escSwap\*' -Destination '$escDst' -Recurse -Force -ErrorAction Stop
                `$copiedOk = `$true
                break
            } catch {
                Write-UpdLog "Pending swap attempt `$try failed: `$(`$_.Exception.Message)"
                Start-Sleep -Milliseconds 140
            }
        }
    }
    if (`$copiedOk -and -not [string]::IsNullOrWhiteSpace('$escExe') -and (Test-Path '$escExe')) {
        `$copiedOk = `$false
        `$dstExe = Join-Path '$escDst' 'MLPocr.exe'
        for (`$try = 1; `$try -le 8; `$try++) {
            try {
                Copy-Item -Path '$escExe' -Destination `$dstExe -Force -ErrorAction Stop
                `$copiedOk = `$true
                break
            } catch {
                Write-UpdLog "Exe swap attempt `$try failed: `$(`$_.Exception.Message)"
                Start-Sleep -Milliseconds 120
            }
        }
    }
}
Write-UpdLog "Copy result: `$copiedOk"

if (`$copiedOk) {
    foreach (`$old in @('$escUpd', '$escZip', '$escTmp', '$escSwap')) {
        if (-not [string]::IsNullOrWhiteSpace(`$old) -and (Test-Path `$old)) {
            Remove-Item `$old -Recurse -Force -ErrorAction SilentlyContinue
        }
    }
    try {
        `$exe = Join-Path '$escDst' 'MLPocr.exe'
        `$ico = Join-Path '$escDst' 'app-icon.ico'
        if (Test-Path `$exe) {
            `$ws = New-Object -ComObject WScript.Shell
            foreach (`$lnk in @(
                (Join-Path ([Environment]::GetFolderPath('Desktop')) 'MLPocr.lnk'),
                (Join-Path (Join-Path ([Environment]::GetFolderPath('Programs')) 'MLPocr') 'MLPocr.lnk')
            )) {
                if (Test-Path `$lnk) {
                    `$s = `$ws.CreateShortcut(`$lnk)
                    `$s.TargetPath = `$exe
                    `$s.Arguments = ''
                    `$s.WorkingDirectory = '$escDst'
                    if (Test-Path `$ico) { `$s.IconLocation = `$ico }
                    `$s.Save()
                }
            }
        }
        `$reg = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\MultiPageScreenOCR'
        if (Test-Path `$reg) {
            Set-ItemProperty -Path `$reg -Name 'DisplayVersion' -Value '$escVer' -ErrorAction SilentlyContinue
        }
    } catch {
        Write-UpdLog "Shortcut/Reg update warning: `$(`$_.Exception.Message)"
    }
}

if ($launchFlag) {
    `$exe = Join-Path '$escDst' 'MLPocr.exe'
    `$ps1 = Join-Path '$escDst' 'MultiPageOCR.ps1'
    if (Test-Path `$exe) {
        `$sp = New-Object System.Diagnostics.ProcessStartInfo
        `$sp.FileName = `$exe
        `$sp.WorkingDirectory = '$escDst'
        `$sp.UseShellExecute = `$true
        [void][System.Diagnostics.Process]::Start(`$sp)
        Write-UpdLog "Relaunched `$exe"
    } elseif (Test-Path `$ps1) {
        Start-Process powershell.exe -ArgumentList @('-NoProfile','-ExecutionPolicy','Bypass','-WindowStyle','Hidden','-File',"`$ps1") -WindowStyle Hidden
        Write-UpdLog "Relaunched `$ps1"
    }
}
"@
}

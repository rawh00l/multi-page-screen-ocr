# Companion local hardware routing, window calibration, JPG/PNG image export & edited Text-to-PDF writer

Add-Type -AssemblyName System.Drawing
Add-Type -AssemblyName UIAutomationClient -ErrorAction SilentlyContinue
Add-Type -AssemblyName UIAutomationTypes -ErrorAction SilentlyContinue

Add-Type -ReferencedAssemblies System.Drawing @"
using System;
using System.Collections.Generic;
using System.Globalization;
using System.IO;
using System.Text;

public static class MlpTextPdfWriter {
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

    public static void WriteTextPdf(string outputPath, string text, string title = "MLPocr Exported Text") {
        if (string.IsNullOrWhiteSpace(text)) throw new ArgumentException("No text provided for PDF export.");
        var objs = new List<byte[]>();
        Action<byte[]> addObj = (b) => objs.Add(b);
        Func<string, byte[]> ascii = (s) => Encoding.ASCII.GetBytes(s);

        addObj(null);
        addObj(null);
        addObj(ascii("<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica /Encoding /WinAnsiEncoding >>"));
        addObj(ascii("<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica-Bold /Encoding /WinAnsiEncoding >>"));

        const int pageW = 595;
        const int pageH = 842;
        const double marginX = 48.0;
        const double topY = 786.0;
        const double bottomY = 52.0;
        const double fontSize = 10.5;
        const double lineHeight = 14.5;
        const int maxCharsPerLine = 86;

        var wrappedLines = new List<Tuple<string, bool>>();
        string[] rawParas = text.Replace("\r\n", "\n").Replace("\r", "\n").Split('\n');
        foreach (string rawLine in rawParas) {
            string trimmedEnd = rawLine.TrimEnd();
            if (string.IsNullOrWhiteSpace(trimmedEnd)) {
                wrappedLines.Add(Tuple.Create("", false));
                continue;
            }
            bool isHeading = (trimmedEnd.StartsWith("=====") && trimmedEnd.EndsWith("=====")) || trimmedEnd.StartsWith("# ");
            string work = trimmedEnd;
            while (work.Length > maxCharsPerLine) {
                int splitAt = work.LastIndexOf(' ', maxCharsPerLine);
                if (splitAt <= 24) splitAt = maxCharsPerLine;
                wrappedLines.Add(Tuple.Create(work.Substring(0, splitAt).TrimEnd(), isHeading));
                work = work.Substring(splitAt).TrimStart();
                isHeading = false;
            }
            wrappedLines.Add(Tuple.Create(work, isHeading));
        }

        int linesPerPage = Math.Max(20, (int)((topY - bottomY - 22.0) / lineHeight));
        int totalPages = Math.Max(1, (int)Math.Ceiling(wrappedLines.Count / (double)linesPerPage));
        var pageObjIds = new List<int>();

        for (int p = 0; p < totalPages; p++) {
            var sb = new StringBuilder();
            string hdrLeft = EscapePdfWinAnsi(string.IsNullOrWhiteSpace(title) ? "MLPocr Extracted Document" : title);
            string hdrRight = string.Format(CultureInfo.InvariantCulture, "Page {0} of {1}", p + 1, totalPages);
            sb.Append("BT\n/F2 8.5 Tf 0.42 0.46 0.55 rg ");
            sb.AppendFormat(CultureInfo.InvariantCulture, "1 0 0 1 {0:F1} {1:F1} Tm ({2}) Tj ", marginX, 810.0, hdrLeft);
            sb.AppendFormat(CultureInfo.InvariantCulture, "1 0 0 1 {0:F1} {1:F1} Tm ({2}) Tj\nET\n", pageW - marginX - 58.0, 810.0, hdrRight);
            sb.AppendFormat(CultureInfo.InvariantCulture, "0.86 0.89 0.94 RG 0.6 w {0:F1} 802 m {1:F1} 802 l S\n", marginX, pageW - marginX);

            sb.Append("BT\n0.08 0.10 0.14 rg\n");
            double curY = topY;
            int startIdx = p * linesPerPage;
            int endIdx = Math.Min(wrappedLines.Count, startIdx + linesPerPage);
            for (int li = startIdx; li < endIdx; li++) {
                var item = wrappedLines[li];
                if (!string.IsNullOrEmpty(item.Item1)) {
                    string safe = EscapePdfWinAnsi(item.Item1);
                    if (item.Item2) {
                        sb.AppendFormat(CultureInfo.InvariantCulture, "/F2 {0:F1} Tf 1 0 0 1 {1:F1} {2:F1} Tm ({3}) Tj\n", fontSize + 1.0, marginX, curY, safe);
                    } else {
                        sb.AppendFormat(CultureInfo.InvariantCulture, "/F1 {0:F1} Tf 1 0 0 1 {1:F1} {2:F1} Tm ({3}) Tj\n", fontSize, marginX, curY, safe);
                    }
                }
                curY -= lineHeight;
            }
            sb.Append("ET\n");

            byte[] contentBytes = ascii(sb.ToString());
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
                "<< /Type /Page /Parent 2 0 R /MediaBox [0 0 {0} {1}] /Resources << /Font << /F1 3 0 R /F2 4 0 R >> >> /Contents {2} 0 R >>",
                pageW, pageH, contentObjId)));
            pageObjIds.Add(pageObjId);
        }

        objs[0] = ascii("<< /Type /Catalog /Pages 2 0 R >>");
        var kids = new StringBuilder();
        foreach (int id in pageObjIds) kids.Append(id).Append(" 0 R ");
        objs[1] = ascii(string.Format(CultureInfo.InvariantCulture, "<< /Type /Pages /Kids [{0}] /Count {1} >>", kids.ToString().Trim(), pageObjIds.Count));

        using (var fs = new FileStream(outputPath, FileMode.Create, FileAccess.Write, FileShare.None)) {
            byte[] header = new byte[] { (byte)'%', (byte)'P', (byte)'D', (byte)'F', (byte)'-', (byte)'1', (byte)'.', (byte)'4', (byte)'\n' };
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

function Export-EditedTextToPdf {
    param(
        [Parameter(Mandatory)][string]$Text,
        [Parameter(Mandatory)][string]$OutputPath,
        [string]$Title = "MLPocr Exported Text"
    )
    [MlpTextPdfWriter]::WriteTextPdf($OutputPath, $Text, $Title)
}

function Export-BitmapsToImages {
    param(
        [Parameter(Mandatory)][object[]]$Items,
        [Parameter(Mandatory)][string]$TargetDir,
        [ValidateSet("png", "jpg")][string]$Format = "png",
        [int]$JpegQuality = 92
    )
    if (-not (Test-Path $TargetDir)) { New-Item -ItemType Directory -Path $TargetDir -Force | Out-Null }
    $saved = New-Object System.Collections.Generic.List[string]
    $jpgCodec = if ($Format -eq "jpg") {
        [System.Drawing.Imaging.ImageCodecInfo]::GetImageEncoders() | Where-Object { $_.MimeType -eq "image/jpeg" } | Select-Object -First 1
    } else { $null }

    for ($i = 0; $i -lt $Items.Count; $i++) {
        $entry = $Items[$i]
        $bmp = if ($entry -is [System.Drawing.Bitmap]) { $entry } else { $entry.Bitmap }
        $lbl = if ($entry -is [System.Drawing.Bitmap]) { "page" } else { [string]$entry.Label }
        if ($null -eq $bmp) { continue }
        $safe = ($lbl -replace "[^a-zA-Z0-9_-]", "_").Trim("_")
        if ([string]::IsNullOrEmpty($safe)) { $safe = "page" }
        if ($safe.Length -gt 48) { $safe = $safe.Substring(0, 48) }
        $ext = if ($Format -eq "jpg") { "jpg" } else { "png" }
        $outPath = Join-Path $TargetDir ("{0:D2}-{1}.{2}" -f ($i + 1), $safe, $ext)
        if ($Format -eq "jpg") {
            $flat = New-Object System.Drawing.Bitmap($bmp.Width, $bmp.Height, [System.Drawing.Imaging.PixelFormat]::Format24bppRgb)
            $gf = [System.Drawing.Graphics]::FromImage($flat)
            try {
                $gf.Clear([System.Drawing.Color]::White)
                $gf.DrawImage($bmp, 0, 0, $bmp.Width, $bmp.Height)
                if ($jpgCodec) {
                    $ep = New-Object System.Drawing.Imaging.EncoderParameters(1)
                    $ep.Param[0] = New-Object System.Drawing.Imaging.EncoderParameter([System.Drawing.Imaging.Encoder]::Quality, [long]$JpegQuality)
                    try { $flat.Save($outPath, $jpgCodec, $ep) } finally { $ep.Dispose() }
                } else {
                    $flat.Save($outPath, [System.Drawing.Imaging.ImageFormat]::Jpeg)
                }
            } finally {
                $gf.Dispose()
                $flat.Dispose()
            }
        } else {
            $bmp.Save($outPath, [System.Drawing.Imaging.ImageFormat]::Png)
        }
        $saved.Add($outPath)
    }
    return ,([string[]]$saved.ToArray())
}

function Test-BitmapHasVisualContentFast {
    param([Parameter(Mandatory)][System.Drawing.Bitmap]$Bitmap)
    try {
        $w = [Math]::Max(1, $Bitmap.Width)
        $h = [Math]::Max(1, $Bitmap.Height)
        $stepX = [Math]::Max(1, [int]($w / 20))
        $stepY = [Math]::Max(1, [int]($h / 20))
        $minLum = 255
        $maxLum = 0
        for ($y = [int]($stepY / 2); $y -lt $h; $y += $stepY) {
            for ($x = [int]($stepX / 2); $x -lt $w; $x += $stepX) {
                $p = $Bitmap.GetPixel($x, $y)
                $lum = [int]((299 * $p.R + 587 * $p.G + 114 * $p.B) / 1000)
                if ($lum -lt $minLum) { $minLum = $lum }
                if ($lum -gt $maxLum) { $maxLum = $lum }
            }
        }
        return (($maxLum - $minLum) -ge 28)
    } catch {
        return $true
    }
}

function Test-ShouldEscalateToAiVision {
    param(
        [string]$LocalText = "",
        [System.Drawing.Bitmap]$Bitmap = $null,
        [string]$MathFormat = "unicode",
        [string]$TranslateTo = "Off",
        [bool]$HasAiVisionConfigured = $false
    )
    if (-not $HasAiVisionConfigured) {
        return [PSCustomObject]@{ Escalate = $false; Reason = "Local Hardware Only" }
    }
    if (-not [string]::IsNullOrWhiteSpace($TranslateTo) -and $TranslateTo -ne "Off") {
        return [PSCustomObject]@{ Escalate = $true; Reason = "Translation requested ($TranslateTo)" }
    }
    if ($MathFormat -eq "latex" -or $MathFormat -eq "table") {
        return [PSCustomObject]@{ Escalate = $true; Reason = "Structured $MathFormat formatting" }
    }
    $trimmed = if ($LocalText) { $LocalText.Trim() } else { "" }
    if ($trimmed.Length -lt 12) {
        $hasInk = if ($Bitmap) { Test-BitmapHasVisualContentFast -Bitmap $Bitmap } else { $true }
        if ($hasInk) {
            return [PSCustomObject]@{ Escalate = $true; Reason = "Low local text density (likely handwriting/diagram)" }
        }
        return [PSCustomObject]@{ Escalate = $false; Reason = "Blank frame" }
    }
    if (Test-LikelyMathOrMatrixContent -Text $trimmed) {
        return [PSCustomObject]@{ Escalate = $true; Reason = "Math or matrix notation detected" }
    }
    $tokens = @($trimmed -split '\s+' | Where-Object { $_ -ne '' })
    if ($tokens.Count -ge 6) {
        $singleCharCount = @($tokens | Where-Object { $_.Length -eq 1 -and $_ -notmatch '^[aAI0-9.,;:?!]$' }).Count
        $garbledCount = @($tokens | Where-Object { $_ -match '[^\w\s.,;:!?()\-\/+*=%@#$&\u0900-\u097F\u0B80-\u0BFF\u0980-\u09FF\u00B1\u221A\u00D7\u00F7\u00B2\u00B3]' }).Count
        if (($singleCharCount / [double]$tokens.Count) -gt 0.42 -or ($garbledCount / [double]$tokens.Count) -gt 0.25) {
            return [PSCustomObject]@{ Escalate = $true; Reason = "Noisy/handwritten tokens detected" }
        }
    }
    return [PSCustomObject]@{ Escalate = $false; Reason = "Clean printed text (Hardware OCR)" }
}

function Get-OpenAppWindows {
    param([IntPtr]$IgnoreHandle = [IntPtr]::Zero)
    $list = New-Object System.Collections.Generic.List[object]
    foreach ($p in (Get-Process -ErrorAction SilentlyContinue)) {
        try {
            if ($p.MainWindowHandle -eq [IntPtr]::Zero -or $p.MainWindowHandle -eq $IgnoreHandle) { continue }
            $title = [string]$p.MainWindowTitle
            if ([string]::IsNullOrWhiteSpace($title)) { continue }
            $ae = [System.Windows.Automation.AutomationElement]::FromHandle($p.MainWindowHandle)
            if (-not $ae) { continue }
            $rect = $ae.Current.BoundingRectangle
            $w = [int]$rect.Width
            $h = [int]$rect.Height
            if ($w -ge 260 -and $h -ge 180) {
                $list.Add([PSCustomObject]@{
                    Handle    = $p.MainWindowHandle
                    ProcessId = $p.Id
                    Title     = $title.Trim()
                    X         = [int]$rect.X
                    Y         = [int]$rect.Y
                    Width     = $w
                    Height    = $h
                })
            }
        } catch {}
    }
    return ,$list.ToArray()
}

function Get-WindowCaptureRegion {
    param(
        [IntPtr]$Handle,
        [int]$TopChromeInset = 0,
        [int]$RightScrollbarInset = 18
    )
    $ae = [System.Windows.Automation.AutomationElement]::FromHandle($Handle)
    $r = $ae.Current.BoundingRectangle
    $dwmMargin = 8
    $x = [int]$r.X + $dwmMargin
    $y = [int]$r.Y + [Math]::Max($dwmMargin, $TopChromeInset)
    $w = [Math]::Max(80, [int]$r.Width - ($dwmMargin * 2) - [Math]::Max(0, $RightScrollbarInset))
    $h = [Math]::Max(80, [int]$r.Height - [Math]::Max($dwmMargin, $TopChromeInset) - $dwmMargin)
    return (New-Object System.Drawing.Rectangle($x, $y, $w, $h))
}

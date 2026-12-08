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

function Get-WindowsOcrEngine {
    $engine = [Windows.Media.Ocr.OcrEngine]::TryCreateFromUserProfileLanguages()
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

function Invoke-OcrOnBitmap {
    param(
        [Parameter(Mandatory)][System.Drawing.Bitmap]$Bitmap,
        [Parameter(Mandatory)]$OcrEngine,
        [bool]$Upscale2x = $true,
        [bool]$BoostInk = $false
    )
    $boostedBmp = $null
    $workBmp = $Bitmap
    if ($BoostInk) {
        $boostedBmp = Enhance-BitmapInk -Bitmap $Bitmap
        $workBmp = $boostedBmp
    }
    $targetBmp = $workBmp
    $createdScaled = $null
    if ($Upscale2x) {
        $createdScaled = Scale-BitmapForOcr -Bitmap $workBmp -Scale 2.0
        if ($createdScaled) { $targetBmp = $createdScaled }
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

        return (Format-OcrResultByLayout -OcrResult $ocrResult)
    } finally {
        if ($softBmp) { try { $softBmp.Dispose() } catch {} }
        $ms.Dispose()
        $ras.Dispose()
        if ($createdScaled) { $createdScaled.Dispose() }
        if ($boostedBmp) { $boostedBmp.Dispose() }
    }
}

function Remove-RepeatedWatermarks {
    param(
        [Parameter(Mandatory)][string[]]$PageTexts,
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

function Clean-ExtractedText {
    param([string]$Text)
    if ([string]::IsNullOrWhiteSpace($Text)) { return "" }
    $lines = $Text -split "\r?\n"
    $out = New-Object System.Collections.Generic.List[string]
    $blankRun = 0
    foreach ($raw in $lines) {
        $t = ($raw -replace "[ \t]{2,}", " ").Trim()
        if ($t -eq "") {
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

function Get-LatestGitHubRelease {
    param([string]$Repo = "rawh00l/multi-page-screen-ocr")
    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
    $url = "https://api.github.com/repos/$Repo/releases/latest"
    $headers = @{ "Accept" = "application/vnd.github+json"; "User-Agent" = "MultiPageScreenOCR-Win" }
    $resp = Invoke-RestMethod -Uri $url -Headers $headers -TimeoutSec 10
    $zipAsset = $resp.assets | Where-Object { $_.name -match '\.zip$' } | Select-Object -First 1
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

# ==================== OFFLINE PRO HANDWRITING AI (PP-OCRv5 ONNX) ====================
function Get-HandwritingDataDir {
    $dir = Join-Path $env:LOCALAPPDATA "MultiPageScreenOCR\handwriting"
    if (-not (Test-Path $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
    return $dir
}

function Get-HandwritingLangConfig {
    param([string]$LangId = "en")
    switch ($LangId) {
        "devanagari" {
            return @{
                Id = "devanagari"
                Label = "Hindi / Devanagari"
                RecFile = "devanagari_PP-OCRv5_rec_mobile.onnx"
                RecUrl = "https://www.modelscope.cn/models/RapidAI/RapidOCR/resolve/v3.10.0/onnx/PP-OCRv5/rec/devanagari_PP-OCRv5_rec_mobile.onnx"
            }
        }
        "latin" {
            return @{
                Id = "latin"
                Label = "Latin Multilingual"
                RecFile = "latin_PP-OCRv5_rec_mobile.onnx"
                RecUrl = "https://www.modelscope.cn/models/RapidAI/RapidOCR/resolve/v3.10.0/onnx/PP-OCRv5/rec/latin_PP-OCRv5_rec_mobile.onnx"
            }
        }
        default {
            return @{
                Id = "en"
                Label = "English (Handwriting)"
                RecFile = "en_PP-OCRv5_rec_mobile.onnx"
                RecUrl = "https://www.modelscope.cn/models/RapidAI/RapidOCR/resolve/v3.10.0/onnx/PP-OCRv5/rec/en_PP-OCRv5_rec_mobile.onnx"
            }
        }
    }
}

function Test-HandwritingPackInstalled {
    param([string]$LangId = "en")
    $dir = Get-HandwritingDataDir
    $cfg = Get-HandwritingLangConfig -LangId $LangId
    $req = @(
        (Join-Path $dir "Microsoft.ML.OnnxRuntime.dll"),
        (Join-Path $dir "onnxruntime.dll"),
        (Join-Path $dir "System.Memory.dll"),
        (Join-Path $dir "ch_PP-OCRv5_det_mobile.onnx"),
        (Join-Path $dir $cfg.RecFile)
    )
    foreach ($f in $req) {
        if (-not (Test-Path $f)) { return $false }
        if ((Get-Item $f).Length -lt 10240) { return $false }
    }
    return $true
}

function Install-HandwritingPack {
    param(
        [string]$LangId = "en",
        [scriptblock]$OnProgress
    )
    $dir = Get-HandwritingDataDir
    $cfg = Get-HandwritingLangConfig -LangId $LangId
    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
    Add-Type -AssemblyName System.IO.Compression.FileSystem

    $report = { param($msg) if ($OnProgress) { & $OnProgress $msg } }

    # 1. Extract ONNX Runtime win-x64 + netstandard2.0 managed DLLs if missing
    if (-not (Test-Path (Join-Path $dir "onnxruntime.dll"))) {
        & $report "Downloading ONNX Runtime for Windows x64 (~12 MB)..."
        $dmlPkg = Join-Path $env:TEMP "ort_dml_1244.nupkg"
        Invoke-WebRequest -Uri "https://api.nuget.org/v3-flatcontainer/microsoft.ml.onnxruntime.directml/1.24.4/microsoft.ml.onnxruntime.directml.1.24.4.nupkg" -OutFile $dmlPkg -UseBasicParsing
        $z = [System.IO.Compression.ZipFile]::OpenRead($dmlPkg)
        try {
            foreach ($fn in @("runtimes/win-x64/native/onnxruntime.dll", "runtimes/win-x64/native/onnxruntime_providers_shared.dll")) {
                $e = $z.GetEntry($fn)
                if ($e) { [System.IO.Compression.ZipFileExtensions]::ExtractToFile($e, (Join-Path $dir (Split-Path $fn -Leaf)), $true) }
            }
        } finally { $z.Dispose(); Remove-Item $dmlPkg -Force -ErrorAction SilentlyContinue }
    }

    if (-not (Test-Path (Join-Path $dir "Microsoft.ML.OnnxRuntime.dll"))) {
        & $report "Downloading ONNX Managed Runtime (~230 KB)..."
        $mPkg = Join-Path $env:TEMP "ort_man_1244.nupkg"
        Invoke-WebRequest -Uri "https://api.nuget.org/v3-flatcontainer/microsoft.ml.onnxruntime.managed/1.24.4/microsoft.ml.onnxruntime.managed.1.24.4.nupkg" -OutFile $mPkg -UseBasicParsing
        $z = [System.IO.Compression.ZipFile]::OpenRead($mPkg)
        try {
            $e = $z.GetEntry("lib/netstandard2.0/Microsoft.ML.OnnxRuntime.dll")
            [System.IO.Compression.ZipFileExtensions]::ExtractToFile($e, (Join-Path $dir "Microsoft.ML.OnnxRuntime.dll"), $true)
        } finally { $z.Dispose(); Remove-Item $mPkg -Force -ErrorAction SilentlyContinue }
    }

    $shimMap = @{
        "System.Memory" = @{ Ver = "4.5.5"; Pattern = "lib/netstandard2\.0/System\.Memory\.dll$" }
        "System.Buffers" = @{ Ver = "4.5.1"; Pattern = "lib/netstandard2\.0/System\.Buffers\.dll$" }
        "System.Numerics.Vectors" = @{ Ver = "4.5.0"; Pattern = "lib/netstandard2\.0/System\.Numerics\.Vectors\.dll$" }
        "System.Runtime.CompilerServices.Unsafe" = @{ Ver = "4.5.3"; Pattern = "lib/net461/System\.Runtime\.CompilerServices\.Unsafe\.dll$" }
    }
    foreach ($k in $shimMap.Keys) {
        $dest = Join-Path $dir "$k.dll"
        if (-not (Test-Path $dest)) {
            $v = $shimMap[$k].Ver
            $pkg = Join-Path $env:TEMP "$k.nupkg"
            Invoke-WebRequest -Uri "https://api.nuget.org/v3-flatcontainer/$($k.ToLower())/$v/$($k.ToLower()).$v.nupkg" -OutFile $pkg -UseBasicParsing
            $z = [System.IO.Compression.ZipFile]::OpenRead($pkg)
            try {
                $e = $z.Entries | Where-Object { $_.FullName -match $shimMap[$k].Pattern } | Select-Object -First 1
                if (-not $e) { $e = $z.Entries | Where-Object { $_.FullName -match "/$k\.dll$" } | Select-Object -First 1 }
                [System.IO.Compression.ZipFileExtensions]::ExtractToFile($e, $dest, $true)
            } finally { $z.Dispose(); Remove-Item $pkg -Force -ErrorAction SilentlyContinue }
        }
    }

    # 2. Download PP-OCRv5 Mobile Detection + Language Recognition models
    $detPath = Join-Path $dir "ch_PP-OCRv5_det_mobile.onnx"
    if (-not (Test-Path $detPath) -or (Get-Item $detPath).Length -lt 1000000) {
        & $report "Downloading PP-OCRv5 text detector (4.6 MB)..."
        Invoke-WebRequest -Uri "https://www.modelscope.cn/models/RapidAI/RapidOCR/resolve/v3.10.0/onnx/PP-OCRv5/det/ch_PP-OCRv5_det_mobile.onnx" -OutFile $detPath -UseBasicParsing
    }

    $recPath = Join-Path $dir $cfg.RecFile
    if (-not (Test-Path $recPath) -or (Get-Item $recPath).Length -lt 1000000) {
        & $report "Downloading PP-OCRv5 $($cfg.Label) recognizer (~7.5 MB)..."
        Invoke-WebRequest -Uri $cfg.RecUrl -OutFile $recPath -UseBasicParsing
    }

    & $report "Handwriting AI Pack ready!"
}

$script:_OrtInitialized = $false
$script:_OrtLoadedLang = ""

function Initialize-HandwritingOrtEngine {
    param([string]$LangId = "en")
    $dir = Get-HandwritingDataDir
    $cfg = Get-HandwritingLangConfig -LangId $LangId
    if (-not (Test-HandwritingPackInstalled -LangId $LangId)) {
        throw "Handwriting AI Pack ($($cfg.Label)) is not installed yet."
    }

    if (-not $script:_OrtInitialized) {
        $env:PATH = "$dir;$env:PATH"
        if (-not ("OrtAsmResolver" -as [type])) {
            Add-Type -TypeDefinition @"
using System;
using System.Collections.Generic;
using System.IO;
using System.Reflection;

public static class OrtAsmResolver {
    private static string _dir;
    private static bool _installed;
    [ThreadStatic]
    private static HashSet<string> _busy;

    public static void Install(string dir) {
        _dir = dir;
        if (_installed) return;
        _installed = true;
        AppDomain.CurrentDomain.AssemblyResolve += Resolve;
    }

    private static Assembly Resolve(object sender, ResolveEventArgs args) {
        try {
            if (string.IsNullOrEmpty(_dir) || string.IsNullOrEmpty(args.Name)) return null;
            string shortName = args.Name.Split(',')[0].Trim();
            if (shortName.EndsWith(".resources", StringComparison.OrdinalIgnoreCase)) return null;
            if (_busy == null) _busy = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
            if (_busy.Contains(shortName)) return null;
            string path = Path.Combine(_dir, shortName + ".dll");
            if (!File.Exists(path)) return null;
            _busy.Add(shortName);
            try { return Assembly.LoadFrom(path); }
            finally { _busy.Remove(shortName); }
        } catch { return null; }
    }
}
"@
        }
        [OrtAsmResolver]::Install($dir)
        Add-Type -Path (Join-Path $dir "Microsoft.ML.OnnxRuntime.dll")

        if (-not ("HandwritingOrt" -as [type])) {
            $cs = @"
using System;
using System.Collections.Generic;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Drawing.Imaging;
using System.Linq;
using System.Runtime.InteropServices;
using System.Text;
using Microsoft.ML.OnnxRuntime;
using Microsoft.ML.OnnxRuntime.Tensors;

public class HandwritingOrt {
    private static InferenceSession _det;
    private static InferenceSession _rec;
    private static List<string> _vocab = new List<string>();
    private static string _loadedRec = "";

    private class WordBox {
        public string Text;
        public float Left, Right, YCenter, Height;
    }

    private static SessionOptions CreateLowPowerOpts() {
        var opts = new SessionOptions();
        opts.GraphOptimizationLevel = GraphOptimizationLevel.ORT_ENABLE_ALL;
        opts.IntraOpNumThreads = Math.Max(1, Math.Min(3, Environment.ProcessorCount));
        opts.InterOpNumThreads = 1;
        // Disable busy-wait spinning so laptop battery stays near 0% idle
        opts.AddSessionConfigEntry("session.intra_op.allow_spinning", "0");
        opts.AddSessionConfigEntry("session.inter_op.allow_spinning", "0");
        return opts;
    }

    public static void Unload() {
        if (_det != null) { try { _det.Dispose(); } catch {} _det = null; }
        if (_rec != null) { try { _rec.Dispose(); } catch {} _rec = null; }
        _loadedRec = "";
    }

    public static void Load(string detPath, string recPath) {
        if (_det == null) {
            using (var opts = CreateLowPowerOpts()) { _det = new InferenceSession(detPath, opts); }
        }
        if (_rec == null || _loadedRec != recPath) {
            if (_rec != null) { _rec.Dispose(); _rec = null; }
            using (var opts = CreateLowPowerOpts()) { _rec = new InferenceSession(recPath, opts); }
            _loadedRec = recPath;
            string rawMeta = "";
            _rec.ModelMetadata.CustomMetadataMap.TryGetValue("character", out rawMeta);
            _vocab = ParseVocab(rawMeta ?? "");
        }
    }

    private static List<string> ParseVocab(string raw) {
        var v = new List<string> { "blank" };
        var lines = raw.Replace("\r\n", "\n").Split('\n');
        int end = lines.Length;
        while (end > 0 && string.IsNullOrEmpty(lines[end - 1])) end--;
        for (int i = 0; i < end; i++) v.Add(lines[i]);
        v.Add(" ");
        return v;
    }

    private static float[] BitmapToDetChw(Bitmap bmp) {
        int w = bmp.Width, h = bmp.Height, plane = w * h;
        var b24 = (bmp.PixelFormat == PixelFormat.Format24bppRgb) ? bmp : new Bitmap(w, h, PixelFormat.Format24bppRgb);
        if (b24 != bmp) { using (var g = Graphics.FromImage(b24)) g.DrawImage(bmp, 0, 0, w, h); }
        var outArr = new float[3 * plane];
        var rect = new Rectangle(0, 0, w, h);
        var bd = b24.LockBits(rect, ImageLockMode.ReadOnly, PixelFormat.Format24bppRgb);
        try {
            int stride = Math.Abs(bd.Stride);
            var raw = new byte[stride * h];
            Marshal.Copy(bd.Scan0, raw, 0, raw.Length);
            float inv255 = 1.0f / 255.0f;
            float invS0 = 1.0f / 0.229f, invS1 = 1.0f / 0.224f, invS2 = 1.0f / 0.225f;
            for (int y = 0; y < h; y++) {
                int rOff = y * stride, pOff = y * w;
                for (int x = 0; x < w; x++) {
                    int s = rOff + x * 3, dst = pOff + x;
                    // Official RapidOCR/PaddleOCR det normalization: RGB ImageNet mean/std
                    outArr[dst] = (raw[s + 2] * inv255 - 0.485f) * invS0;
                    outArr[plane + dst] = (raw[s + 1] * inv255 - 0.456f) * invS1;
                    outArr[2 * plane + dst] = (raw[s] * inv255 - 0.406f) * invS2;
                }
            }
        } finally {
            b24.UnlockBits(bd);
            if (b24 != bmp) b24.Dispose();
        }
        return outArr;
    }

    private static float[] BitmapToBgrChw(Bitmap bmp) {
        int w = bmp.Width, h = bmp.Height, plane = w * h;
        var b24 = (bmp.PixelFormat == PixelFormat.Format24bppRgb) ? bmp : new Bitmap(w, h, PixelFormat.Format24bppRgb);
        if (b24 != bmp) { using (var g = Graphics.FromImage(b24)) g.DrawImage(bmp, 0, 0, w, h); }
        var outArr = new float[3 * plane];
        var rect = new Rectangle(0, 0, w, h);
        var bd = b24.LockBits(rect, ImageLockMode.ReadOnly, PixelFormat.Format24bppRgb);
        try {
            int stride = Math.Abs(bd.Stride);
            var raw = new byte[stride * h];
            Marshal.Copy(bd.Scan0, raw, 0, raw.Length);
            float inv = 1.0f / 127.5f;
            for (int y = 0; y < h; y++) {
                int rOff = y * stride, pOff = y * w;
                for (int x = 0; x < w; x++) {
                    int s = rOff + x * 3, dst = pOff + x;
                    outArr[dst] = raw[s] * inv - 1.0f;
                    outArr[plane + dst] = raw[s + 1] * inv - 1.0f;
                    outArr[2 * plane + dst] = raw[s + 2] * inv - 1.0f;
                }
            }
        } finally {
            b24.UnlockBits(bd);
            if (b24 != bmp) b24.Dispose();
        }
        return outArr;
    }

    private static PointF[] OrderQuad(PointF[] pts) {
        var xSorted = pts.OrderBy(p => p.X).ToArray();
        var left = xSorted.Take(2).OrderBy(p => p.Y).ToArray();
        var right = xSorted.Skip(2).OrderBy(p => p.Y).ToArray();
        return new[] { left[0], right[0], right[1], left[1] };
    }

    public static string Recognize(Bitmap bmp) {
        int w = bmp.Width, h = bmp.Height;
        int minSide = Math.Min(w, h);
        float ratio = (minSide < 736) ? (736f / Math.Max(1, minSide)) : 1f;
        if (Math.Max(w * ratio, h * ratio) > 1600f) ratio = 1600f / Math.Max(1, Math.Max(w, h));
        int rw = Math.Max(32, (int)Math.Round(w * ratio / 32f) * 32);
        int rh = Math.Max(32, (int)Math.Round(h * ratio / 32f) * 32);

        float[] prob;
        using (var res = new Bitmap(rw, rh, PixelFormat.Format24bppRgb)) {
            using (var g = Graphics.FromImage(res)) {
                g.InterpolationMode = InterpolationMode.HighQualityBicubic;
                g.DrawImage(bmp, new Rectangle(0, 0, rw, rh), 0, 0, w, h, GraphicsUnit.Pixel);
            }
            var chw = BitmapToDetChw(res);
            var tensor = new DenseTensor<float>(chw, new[] { 1, 3, rh, rw });
            var inName = _det.InputMetadata.Keys.First();
            using (var resOut = _det.Run(new[] { NamedOnnxValue.CreateFromTensor(inName, tensor) })) {
                prob = resOut.First().AsEnumerable<float>().ToArray();
            }
        }

        int total = rw * rh;
        // Horizontal 3x1 dilation bridges tiny character gaps within a line without merging stacked lines vertically
        var dil = new bool[total];
        for (int y = 0; y < rh; y++) {
            int rowOff = y * rw;
            for (int x = 0; x < rw; x++) {
                if (prob[rowOff + x] > 0.30f) {
                    for (int dx = -1; dx <= 1; dx++) {
                        int nx = x + dx; if (nx >= 0 && nx < rw) dil[rowOff + nx] = true;
                    }
                }
            }
        }

        var visited = new bool[total];
        var q = new int[total];
        var comp = new int[total];
        var words = new List<WordBox>();
        var recInName = _rec.InputMetadata.Keys.First();

        for (int start = 0; start < total; start++) {
            if (!dil[start] || visited[start]) continue;
            int qh = 0, qt = 0, csz = 0, coreCnt = 0;
            float coreSum = 0f;
            visited[start] = true;
            q[qt++] = start;
            while (qh < qt) {
                int cur = q[qh++];
                comp[csz++] = cur;
                int cy = cur / rw, cx = cur % rw;
                float pVal = prob[cur];
                if (pVal > 0.30f) { coreSum += pVal; coreCnt++; }
                for (int dy = -1; dy <= 1; dy++) {
                    int ny = cy + dy; if (ny < 0 || ny >= rh) continue;
                    for (int dx = -1; dx <= 1; dx++) {
                        if (dy == 0 && dx == 0) continue;
                        int nx = cx + dx; if (nx < 0 || nx >= rw) continue;
                        int ni = ny * rw + nx;
                        if (dil[ni] && !visited[ni]) { visited[ni] = true; q[qt++] = ni; }
                    }
                }
            }
            // Average confidence over CORE pixels only so 1px halo never drops thin pen strokes
            if (coreCnt < 6 || (coreSum / coreCnt) < 0.45f) continue;

            float sx = 0f, sy = 0f;
            int minPxX = rw, maxPxX = 0, minPxY = rh, maxPxY = 0;
            for (int k = 0; k < csz; k++) {
                int pxX = comp[k] % rw, pxY = comp[k] / rw;
                sx += pxX; sy += pxY;
                if (pxX < minPxX) minPxX = pxX; if (pxX > maxPxX) maxPxX = pxX;
                if (pxY < minPxY) minPxY = pxY; if (pxY > maxPxY) maxPxY = pxY;
            }
            float mx = sx / csz, my = sy / csz;
            float cxx = 0f, cyy = 0f, cxy = 0f;
            for (int k = 0; k < csz; k++) {
                float dx = (comp[k] % rw) - mx, dy = (comp[k] / rw) - my;
                cxx += dx * dx; cyy += dy * dy; cxy += dx * dy;
            }
            double ang = 0.5 * Math.Atan2(2.0 * cxy, cxx - cyy);
            double deg = ang * (180.0 / Math.PI);
            float rawBoxW = (maxPxX - minPxX + 1), rawBoxH = (maxPxY - minPxY + 1);
            if (rawBoxW < rawBoxH * 2.5f || Math.Abs(deg) < 4.0 || Math.Abs(deg) > 35.0) ang = 0.0;
            float ca = (float)Math.Cos(ang), sa = (float)Math.Sin(ang);
            float uMin = float.MaxValue, uMax = float.MinValue, vMin = float.MaxValue, vMax = float.MinValue;
            for (int k = 0; k < csz; k++) {
                float dx = (comp[k] % rw) - mx, dy = (comp[k] / rw) - my;
                float u = dx * ca + dy * sa, v = -dx * sa + dy * ca;
                if (u < uMin) uMin = u; if (u > uMax) uMax = u;
                if (v < vMin) vMin = v; if (v > vMax) vMax = v;
            }
            float bw = uMax - uMin, bh = vMax - vMin;
            if (Math.Min(bw, bh) < 3f) continue;
            float unclip = (bw * bh) * 1.5f / Math.Max(2f * (bw + bh), 1e-4f);
            float padU = Math.Max(10f, unclip * 1.00f);
            float padV = Math.Max(6f, unclip * 0.80f);
            float u0 = uMin - padU, u1 = uMax + padU, v0 = vMin - padV, v1 = vMax + padV;
            var pts = new[] {
                new PointF(Math.Max(0, Math.Min(w, (mx + u0 * ca - v0 * sa) / rw * w)), Math.Max(0, Math.Min(h, (my + u0 * sa + v0 * ca) / rh * h))),
                new PointF(Math.Max(0, Math.Min(w, (mx + u1 * ca - v0 * sa) / rw * w)), Math.Max(0, Math.Min(h, (my + u1 * sa + v0 * ca) / rh * h))),
                new PointF(Math.Max(0, Math.Min(w, (mx + u1 * ca - v1 * sa) / rw * w)), Math.Max(0, Math.Min(h, (my + u1 * sa + v1 * ca) / rh * h))),
                new PointF(Math.Max(0, Math.Min(w, (mx + u0 * ca - v1 * sa) / rw * w)), Math.Max(0, Math.Min(h, (my + u0 * sa + v1 * ca) / rh * h)))
            };
            var ord = OrderQuad(pts);
            int cw = (int)Math.Round(Math.Max(
                Math.Sqrt(Math.Pow(ord[1].X - ord[0].X, 2) + Math.Pow(ord[1].Y - ord[0].Y, 2)),
                Math.Sqrt(Math.Pow(ord[2].X - ord[3].X, 2) + Math.Pow(ord[2].Y - ord[3].Y, 2))));
            int ch = (int)Math.Round(Math.Max(
                Math.Sqrt(Math.Pow(ord[3].X - ord[0].X, 2) + Math.Pow(ord[3].Y - ord[0].Y, 2)),
                Math.Sqrt(Math.Pow(ord[2].X - ord[1].X, 2) + Math.Pow(ord[2].Y - ord[1].Y, 2))));
            if (cw < 8 || ch < 8) continue;

            using (var crop = new Bitmap(cw, ch, PixelFormat.Format24bppRgb)) {
                using (var g = Graphics.FromImage(crop)) {
                    g.Clear(Color.White);
                    g.InterpolationMode = InterpolationMode.HighQualityBicubic;
                    using (var mat = new Matrix(new RectangleF(0, 0, cw, ch), new[] { ord[0], ord[1], ord[3] })) {
                        mat.Invert();
                        g.Transform = mat;
                        g.DrawImage(bmp, new Rectangle(0, 0, w, h), 0, 0, w, h, GraphicsUnit.Pixel);
                    }
                }
                Bitmap recSrc = crop;
                bool rotDis = false;
                if (ch >= cw * 2.2f && ch > 80) {
                    recSrc = (Bitmap)crop.Clone();
                    recSrc.RotateFlip(RotateFlipType.Rotate90FlipNone);
                    rotDis = true;
                }
                try {
                    int rrw = Math.Max(16, (int)Math.Ceiling(48.0 * recSrc.Width / Math.Max(1, recSrc.Height)));
                    int tw = rrw + 24;
                    using (var rc = new Bitmap(tw, 48, PixelFormat.Format24bppRgb)) {
                        using (var gr = Graphics.FromImage(rc)) {
                            Color edgeCol = recSrc.GetPixel(Math.Max(0, recSrc.Width - 1), recSrc.Height / 2);
                            gr.Clear(edgeCol);
                            gr.InterpolationMode = InterpolationMode.HighQualityBicubic;
                            gr.DrawImage(recSrc, new Rectangle(0, 0, rrw, 48), 0, 0, recSrc.Width, recSrc.Height, GraphicsUnit.Pixel);
                        }
                        var rChw = BitmapToBgrChw(rc);
                        var rTen = new DenseTensor<float>(rChw, new[] { 1, 3, 48, tw });
                        using (var rOut = _rec.Run(new[] { NamedOnnxValue.CreateFromTensor(recInName, rTen) })) {
                            var rFlat = rOut.First().AsEnumerable<float>().ToArray();
                            int vocabSz = Math.Max(1, _vocab.Count);
                            int seqLen = rFlat.Length / vocabSz;
                            var sb = new StringBuilder();
                            float pTotal = 0f; int cnt = 0, prev = -1;
                            for (int t = 0; t < seqLen; t++) {
                                int baseOff = t * vocabSz;
                                int bestI = 0; float bestV = float.NegativeInfinity;
                                for (int j = 0; j < vocabSz; j++) {
                                    float v = rFlat[baseOff + j];
                                    if (v > bestV) { bestV = v; bestI = j; }
                                }
                                if (bestI != 0 && bestI != prev && bestI < _vocab.Count) {
                                    sb.Append(_vocab[bestI]);
                                    pTotal += Math.Max(0f, Math.Min(1f, bestV));
                                    cnt++;
                                }
                                prev = bestI;
                            }
                            string txt = sb.ToString().Trim();
                            float avgC = (cnt > 0) ? (pTotal / cnt) : 0f;
                            if (!string.IsNullOrEmpty(txt) && avgC >= 0.35f) {
                                words.Add(new WordBox {
                                    Text = txt,
                                    Left = Math.Min(ord[0].X, ord[3].X),
                                    Right = Math.Max(ord[1].X, ord[2].X),
                                    YCenter = (ord[0].Y + ord[1].Y + ord[2].Y + ord[3].Y) * 0.25f,
                                    Height = Math.Max(8f, ch)
                                });
                            }
                        }
                    }
                } finally {
                    if (rotDis) recSrc.Dispose();
                }
            }
        }

        if (words.Count == 0) return "";
        var sorted = words.OrderBy(x => x.YCenter).ThenBy(x => x.Left).ToList();
        var rows = new List<List<WordBox>>();
        var curRow = new List<WordBox>();
        float anchorY = sorted[0].YCenter, tol = sorted[0].Height * 0.42f;
        foreach (var wb in sorted) {
            if (Math.Abs(wb.YCenter - anchorY) <= tol) curRow.Add(wb);
            else {
                rows.Add(curRow);
                curRow = new List<WordBox> { wb };
                anchorY = wb.YCenter; tol = wb.Height * 0.42f;
            }
        }
        if (curRow.Count > 0) rows.Add(curRow);

        var outLines = new List<string>();
        foreach (var r in rows) {
            var ordRow = r.OrderBy(x => x.Left).ToList();
            var lineSb = new StringBuilder();
            float? prevR = null;
            foreach (var wb in ordRow) {
                if (prevR.HasValue) {
                    float gap = wb.Left - prevR.Value;
                    lineSb.Append((gap > wb.Height * 1.8f) ? "    " : " ");
                }
                lineSb.Append(wb.Text);
                prevR = wb.Right;
            }
            outLines.Add(lineSb.ToString());
        }
        return string.Join(Environment.NewLine, outLines);
    }
}
"@
            $netstandardLoc = ([System.Reflection.Assembly]::Load("netstandard, Version=2.0.0.0, Culture=neutral, PublicKeyToken=cc7b13ffcd2ddd51")).Location
            Add-Type -TypeDefinition $cs -ReferencedAssemblies @("System.Drawing", $netstandardLoc, (Join-Path $dir "Microsoft.ML.OnnxRuntime.dll"), (Join-Path $dir "System.Memory.dll"))
        }
        $script:_OrtInitialized = $true
    }

    if ($script:_OrtLoadedLang -ne $LangId) {
        [HandwritingOrt]::Load((Join-Path $dir "ch_PP-OCRv5_det_mobile.onnx"), (Join-Path $dir $cfg.RecFile))
        $script:_OrtLoadedLang = $LangId
    }
}

function Invoke-HandwritingOcrOnBitmap {
    param(
        [Parameter(Mandatory)][System.Drawing.Bitmap]$Bitmap,
        [string]$LangId = "en",
        [bool]$BoostInk = $false
    )
    Initialize-HandwritingOrtEngine -LangId $LangId
    $work = $Bitmap
    $boosted = $null
    if ($BoostInk) {
        $boosted = Enhance-BitmapInk -Bitmap $Bitmap
        $work = $boosted
    }
    try {
        return ([HandwritingOrt]::Recognize($work))
    } finally {
        if ($boosted) { $boosted.Dispose() }
    }
}

function Unload-HandwritingOrtEngine {
    if ("HandwritingOrt" -as [type]) {
        try { [HandwritingOrt]::Unload() } catch {}
    }
    $script:_OrtLoadedLang = ""
}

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
$null = [Windows.Graphics.Imaging.BitmapDecoder, Windows.Graphics.Imaging, ContentType = WindowsRuntime]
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
        [bool]$Upscale2x = $true
    )
    $targetBmp = $Bitmap
    $createdScaled = $null
    if ($Upscale2x) {
        $createdScaled = Scale-BitmapForOcr -Bitmap $Bitmap -Scale 2.0
        if ($createdScaled) { $targetBmp = $createdScaled }
    }

    $ms = New-Object System.IO.MemoryStream
    $ras = New-Object Windows.Storage.Streams.InMemoryRandomAccessStream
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
        $ms.Dispose()
        $ras.Dispose()
        if ($createdScaled) { $createdScaled.Dispose() }
    }
}

function Remove-RepeatedWatermarks {
    param(
        [Parameter(Mandatory)][string[]]$PageTexts,
        [int]$MinPageOccurrences = 3
    )
    if ($PageTexts.Count -lt $MinPageOccurrences) { return $PageTexts }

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
    return $cleaned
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

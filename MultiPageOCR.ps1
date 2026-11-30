# Multi-Page Screen & Image OCR Extractor
# Captures multiple pages/slides from screen (auto page-turn or manual queue) + image files,
# extracts text using Windows Built-in OCR, and copies combined text to Clipboard.

$ErrorActionPreference = "Stop"
. (Join-Path $PSScriptRoot "ocr-core.ps1")

[NativeInput]::SetProcessDPIAware() | Out-Null
[System.Windows.Forms.Application]::EnableVisualStyles()

$script:OcrEngine = Get-WindowsOcrEngine
if (-not $script:OcrEngine) {
    [System.Windows.Forms.MessageBox]::Show("Windows OCR Engine could not be initialized on this system.", "Error", "OK", "Error") | Out-Null
    exit 1
}

# Captured bitmap queue: List of @{ Label = "..."; Bitmap = [System.Drawing.Bitmap] }
$script:Queue = New-Object System.Collections.Generic.List[hashtable]
$script:SelectedRegion = [System.Windows.Forms.Screen]::PrimaryScreen.Bounds

# ==================== REGION SNIP OVERLAY ====================
function Select-ScreenRegion {
    $bounds = [System.Windows.Forms.SystemInformation]::VirtualScreen
    $overlay = New-Object System.Windows.Forms.Form
    $overlay.FormBorderStyle = "None"
    $overlay.StartPosition = "Manual"
    $overlay.Bounds = $bounds
    $overlay.TopMost = $true
    $overlay.BackColor = [System.Drawing.Color]::Black
    $overlay.Opacity = 0.28
    $overlay.Cursor = [System.Windows.Forms.Cursors]::Cross
    $overlay.ShowInTaskbar = $false

    $script:dragStart = $null
    $script:dragRect = [System.Drawing.Rectangle]::Empty
    $script:picked = $null

    $hint = New-Object System.Windows.Forms.Label
    $hint.Text = "Drag a rectangle over the Slide / PDF area (Press ESC to cancel)"
    $hint.ForeColor = [System.Drawing.Color]::Yellow
    $hint.BackColor = [System.Drawing.Color]::Black
    $hint.Font = New-Object System.Drawing.Font("Segoe UI", 13, [System.Drawing.FontStyle]::Bold)
    $hint.AutoSize = $true
    $hint.Location = New-Object System.Drawing.Point(30, 30)
    $overlay.Controls.Add($hint)

    $overlay.Add_KeyDown({
        param($s, $e)
        if ($e.KeyCode -eq [System.Windows.Forms.Keys]::Escape) {
            $overlay.Close()
        }
    })

    $overlay.Add_MouseDown({
        param($s, $e)
        if ($e.Button -eq [System.Windows.Forms.MouseButtons]::Left) {
            $script:dragStart = $e.Location
            $script:dragRect = New-Object System.Drawing.Rectangle($e.X, $e.Y, 0, 0)
        }
    })

    $overlay.Add_MouseMove({
        param($s, $e)
        if ($script:dragStart) {
            $x = [Math]::Min($script:dragStart.X, $e.X)
            $y = [Math]::Min($script:dragStart.Y, $e.Y)
            $w = [Math]::Abs($e.X - $script:dragStart.X)
            $h = [Math]::Abs($e.Y - $script:dragStart.Y)
            $script:dragRect = New-Object System.Drawing.Rectangle($x, $y, $w, $h)
            $overlay.Invalidate()
        }
    })

    $overlay.Add_Paint({
        param($s, $e)
        if ($script:dragRect.Width -gt 4 -and $script:dragRect.Height -gt 4) {
            $pen = New-Object System.Drawing.Pen([System.Drawing.Color]::Lime, 3)
            $fill = New-Object System.Drawing.SolidBrush([System.Drawing.Color]::FromArgb(70, 0, 255, 120))
            $e.Graphics.FillRectangle($fill, $script:dragRect)
            $e.Graphics.DrawRectangle($pen, $script:dragRect)
            $pen.Dispose()
            $fill.Dispose()
        }
    })

    $overlay.Add_MouseUp({
        param($s, $e)
        if ($script:dragStart) {
            $script:dragStart = $null
            if ($script:dragRect.Width -gt 20 -and $script:dragRect.Height -gt 20) {
                $script:picked = New-Object System.Drawing.Rectangle(
                    ($bounds.X + $script:dragRect.X),
                    ($bounds.Y + $script:dragRect.Y),
                    $script:dragRect.Width,
                    $script:dragRect.Height
                )
            }
            $overlay.Close()
        }
    })

    $overlay.ShowDialog() | Out-Null
    $overlay.Dispose()
    return $script:picked
}

# ==================== MAIN WINDOW ====================
$form = New-Object System.Windows.Forms.Form
$form.Text = "Multi-Page Screen & Image OCR Extractor (Windows Built-in OCR)"
$form.Size = New-Object System.Drawing.Size(920, 680)
$form.StartPosition = "CenterScreen"
$form.Font = New-Object System.Drawing.Font("Segoe UI", 9.5)

$lblHeader = New-Object System.Windows.Forms.Label
$lblHeader.Text = "Capture multiple slides / online PDF pages or batch images and copy all text at once"
$lblHeader.Location = New-Object System.Drawing.Point(16, 12)
$lblHeader.Size = New-Object System.Drawing.Size(570, 22)
$lblHeader.Font = New-Object System.Drawing.Font("Segoe UI", 10, [System.Drawing.FontStyle]::Bold)
$lblHeader.ForeColor = [System.Drawing.Color]::FromArgb(30, 58, 95)
$form.Controls.Add($lblHeader)

$btnAbout = New-Object System.Windows.Forms.Button
$btnAbout.Text = "About"
$btnAbout.Location = New-Object System.Drawing.Point(600, 8)
$btnAbout.Size = New-Object System.Drawing.Size(72, 26)
$btnAbout.Anchor = "Top,Right"
$form.Controls.Add($btnAbout)

$btnGuide = New-Object System.Windows.Forms.Button
$btnGuide.Text = "How to Use"
$btnGuide.Location = New-Object System.Drawing.Point(678, 8)
$btnGuide.Size = New-Object System.Drawing.Size(92, 26)
$btnGuide.Anchor = "Top,Right"
$form.Controls.Add($btnGuide)

$btnPrivacy = New-Object System.Windows.Forms.Button
$btnPrivacy.Text = "Privacy & Terms"
$btnPrivacy.Location = New-Object System.Drawing.Point(776, 8)
$btnPrivacy.Size = New-Object System.Drawing.Size(112, 26)
$btnPrivacy.Anchor = "Top,Right"
$form.Controls.Add($btnPrivacy)

function Show-InfoDialog {
    param([string]$Title, [string]$BodyText)
    $dlg = New-Object System.Windows.Forms.Form
    $dlg.Text = $Title
    $dlg.Size = New-Object System.Drawing.Size(640, 440)
    $dlg.StartPosition = "CenterParent"
    $dlg.Font = New-Object System.Drawing.Font("Segoe UI", 9.5)
    $box = New-Object System.Windows.Forms.TextBox
    $box.Multiline = $true
    $box.ReadOnly = $true
    $box.ScrollBars = "Vertical"
    $box.BackColor = [System.Drawing.Color]::White
    $box.Location = New-Object System.Drawing.Point(14, 14)
    $box.Size = New-Object System.Drawing.Size(596, 336)
    $box.Anchor = "Top,Bottom,Left,Right"
    $box.Text = $BodyText
    $dlg.Controls.Add($box)
    $ok = New-Object System.Windows.Forms.Button
    $ok.Text = "Close"
    $ok.Location = New-Object System.Drawing.Point(515, 360)
    $ok.Size = New-Object System.Drawing.Size(95, 30)
    $ok.Anchor = "Bottom,Right"
    $ok.Add_Click({ $dlg.Close() })
    $dlg.Controls.Add($ok)
    [void]$dlg.ShowDialog($form)
    $dlg.Dispose()
}

$btnAbout.Add_Click({
    Show-InfoDialog -Title "About Multi-Page Screen & Image OCR Extractor" -BodyText (@"
Multi-Page Screen & Image OCR Extractor (Windows 10/11)

What it does:
Unlike built-in single-screen text extractors that only read the currently visible frame, this utility captures multi-page slides, scrolling web documents, or image queues in one batch and copies all extracted text to your Clipboard.

Key Capabilities:
- Native Windows Built-in OCR (Windows.Media.Ocr) — zero external downloads.
- 2x High-Quality Bicubic Upscaling for sharper math & small option text.
- Coordinate-Sorted Layout Reconstruction (keeps line numbers and columns aligned).
- Auto-Detect End mode (stops automatically when the page stops changing).
- Automatic Repeated-Watermark / Footer Filter across multi-page captures.
- Optional PNG archiving in captures/ for reviewing diagrams & equations.

License: MIT License (Open Source)
"@)
})

$btnGuide.Add_Click({
    Show-InfoDialog -Title "How to Use — Multi-Page Screen & Image OCR" -BodyText (@"
METHOD 1: Auto Multi-Page Capture (Browser PDFs / Slides)
1. Open your document/slides in a browser and zoom out slightly (Ctrl + -) so one full page fits comfortably.
2. Click 'Select Slide / PDF Area' and drag a rectangle over the content area.
3. Set 'Pages' (or tick 'Auto-detect total pages') and choose 'Next-Page Action' (Page Down, Right Arrow, Spacebar, or Mouse Wheel Scroll Down).
4. Click 'Start Auto-Capture + OCR (3s delay)' and switch to your browser window within 3 seconds.
5. Wait until capture + OCR completes. All text is automatically copied to your Clipboard.

METHOD 2: Manual Multi-Snap / Image Files Queue
- Use '+ Snap Area (3s delay)' repeatedly while scrolling manually.
- Or use '+ Paste Clipboard Image' / '+ Load Image Files...' to batch-OCR existing screenshots.
- Click 'OCR Queue & Copy' to combine all pages into Clipboard.

Tip: Complex diagrams and equations are preserved as PNGs in captures/ when 'Also save captured page PNGs' is checked.
"@)
})

$btnPrivacy.Add_Click({
    Show-InfoDialog -Title "Privacy Policy, Copyright & Legal Disclaimer" -BodyText (@"
1. PRIVACY POLICY (100% OFFLINE & LOCAL)
- This tool executes strictly on your local Windows computer.
- It uses Microsoft's built-in Windows.Media.Ocr API offline.
- Zero network requests, zero telemetry, zero analytics, and zero cloud uploads.
- Any screenshots saved in captures/ and extracted text remain exclusively on your machine.

2. USER RESPONSIBILITY & COPYRIGHT NOTICE
- You are solely responsible for ensuring you have the legal right or permission to capture, OCR, or reproduce any documents, slides, or images you process with this tool.
- Do not bypass DRM or distribute copyrighted third-party materials without authorization.

3. DISCLAIMER OF WARRANTY (MIT LICENSE)
- Provided 'AS IS', without warranty of any kind. OCR accuracy depends on screen resolution, fonts, and visual complexity. In no event shall the author(s) be liable for any claim or damages arising from use of this software.
"@)
})

# Group 1: Auto Multi-Page Capture
$grpAuto = New-Object System.Windows.Forms.GroupBox
$grpAuto.Text = "1. Auto Multi-Page Capture (For Online PDFs, Slides & Protected Viewers)"
$grpAuto.Location = New-Object System.Drawing.Point(16, 40)
$grpAuto.Size = New-Object System.Drawing.Size(872, 130)
$form.Controls.Add($grpAuto)

$btnRegion = New-Object System.Windows.Forms.Button
$btnRegion.Text = "Select Slide / PDF Area"
$btnRegion.Location = New-Object System.Drawing.Point(14, 28)
$btnRegion.Size = New-Object System.Drawing.Size(170, 32)
$btnRegion.BackColor = [System.Drawing.Color]::FromArgb(37, 99, 235)
$btnRegion.ForeColor = [System.Drawing.Color]::White
$btnRegion.FlatStyle = "Flat"
$grpAuto.Controls.Add($btnRegion)

$lblRegion = New-Object System.Windows.Forms.Label
$lblRegion.Text = "Area: Full Primary Screen ($($script:SelectedRegion.Width)x$($script:SelectedRegion.Height))"
$lblRegion.Location = New-Object System.Drawing.Point(195, 35)
$lblRegion.Size = New-Object System.Drawing.Size(430, 20)
$grpAuto.Controls.Add($lblRegion)

$chkDuplicateStop = New-Object System.Windows.Forms.CheckBox
$chkDuplicateStop.Text = "Auto-stop at end (when page stops changing)"
$chkDuplicateStop.Checked = $true
$chkDuplicateStop.Location = New-Object System.Drawing.Point(565, 22)
$chkDuplicateStop.Size = New-Object System.Drawing.Size(295, 22)
$grpAuto.Controls.Add($chkDuplicateStop)

$chkAutoDetectEnd = New-Object System.Windows.Forms.CheckBox
$chkAutoDetectEnd.Text = "Auto-detect total pages (capture until end, max 50)"
$chkAutoDetectEnd.Checked = $false
$chkAutoDetectEnd.Location = New-Object System.Drawing.Point(565, 44)
$chkAutoDetectEnd.Size = New-Object System.Drawing.Size(295, 22)
$grpAuto.Controls.Add($chkAutoDetectEnd)

$lblPages = New-Object System.Windows.Forms.Label
$lblPages.Text = "Pages:"
$lblPages.Location = New-Object System.Drawing.Point(14, 78)
$lblPages.Size = New-Object System.Drawing.Size(50, 22)
$grpAuto.Controls.Add($lblPages)

$numPages = New-Object System.Windows.Forms.NumericUpDown
$numPages.Minimum = 1
$numPages.Maximum = 100
$numPages.Value = 5
$numPages.Location = New-Object System.Drawing.Point(66, 75)
$numPages.Size = New-Object System.Drawing.Size(58, 25)
$grpAuto.Controls.Add($numPages)

$lblAction = New-Object System.Windows.Forms.Label
$lblAction.Text = "Next-Page Action:"
$lblAction.Location = New-Object System.Drawing.Point(138, 78)
$lblAction.Size = New-Object System.Drawing.Size(115, 22)
$grpAuto.Controls.Add($lblAction)

$cmbAction = New-Object System.Windows.Forms.ComboBox
$cmbAction.DropDownStyle = "DropDownList"
$cmbAction.Location = New-Object System.Drawing.Point(254, 75)
$cmbAction.Size = New-Object System.Drawing.Size(195, 25)
[void]$cmbAction.Items.AddRange(@(
    "Page Down ({PGDN})",
    "Right Arrow ({RIGHT})",
    "Down Arrow ({DOWN})",
    "Spacebar ( )",
    "Mouse Wheel Scroll Down"
))
$cmbAction.SelectedIndex = 0
$grpAuto.Controls.Add($cmbAction)

$lblDelay = New-Object System.Windows.Forms.Label
$lblDelay.Text = "Wait (ms):"
$lblDelay.Location = New-Object System.Drawing.Point(462, 78)
$lblDelay.Size = New-Object System.Drawing.Size(65, 22)
$grpAuto.Controls.Add($lblDelay)

$numDelay = New-Object System.Windows.Forms.NumericUpDown
$numDelay.Minimum = 300
$numDelay.Maximum = 10000
$numDelay.Increment = 100
$numDelay.Value = 1200
$numDelay.Location = New-Object System.Drawing.Point(528, 75)
$numDelay.Size = New-Object System.Drawing.Size(72, 25)
$grpAuto.Controls.Add($numDelay)

$btnAutoCapture = New-Object System.Windows.Forms.Button
$btnAutoCapture.Text = "Start Auto-Capture + OCR (3s delay)"
$btnAutoCapture.Location = New-Object System.Drawing.Point(615, 70)
$btnAutoCapture.Size = New-Object System.Drawing.Size(245, 35)
$btnAutoCapture.BackColor = [System.Drawing.Color]::FromArgb(22, 163, 74)
$btnAutoCapture.ForeColor = [System.Drawing.Color]::White
$btnAutoCapture.FlatStyle = "Flat"
$grpAuto.Controls.Add($btnAutoCapture)

# Group 2: Manual Multi-Page / Image Batch Queue
$grpManual = New-Object System.Windows.Forms.GroupBox
$grpManual.Text = "2. Manual Queue & Smart Options (2x Upscale + Layout Sorting + Watermark Filter)"
$grpManual.Location = New-Object System.Drawing.Point(16, 178)
$grpManual.Size = New-Object System.Drawing.Size(872, 102)
$form.Controls.Add($grpManual)

$btnSnapAdd = New-Object System.Windows.Forms.Button
$btnSnapAdd.Text = "+ Snap Area (3s delay)"
$btnSnapAdd.Location = New-Object System.Drawing.Point(14, 24)
$btnSnapAdd.Size = New-Object System.Drawing.Size(165, 32)
$grpManual.Controls.Add($btnSnapAdd)

$btnPasteAdd = New-Object System.Windows.Forms.Button
$btnPasteAdd.Text = "+ Paste Clipboard Image"
$btnPasteAdd.Location = New-Object System.Drawing.Point(188, 24)
$btnPasteAdd.Size = New-Object System.Drawing.Size(170, 32)
$grpManual.Controls.Add($btnPasteAdd)

$btnLoadFiles = New-Object System.Windows.Forms.Button
$btnLoadFiles.Text = "+ Load Image Files..."
$btnLoadFiles.Location = New-Object System.Drawing.Point(366, 24)
$btnLoadFiles.Size = New-Object System.Drawing.Size(150, 32)
$grpManual.Controls.Add($btnLoadFiles)

$lblQueue = New-Object System.Windows.Forms.Label
$lblQueue.Text = "Queued: 0"
$lblQueue.Location = New-Object System.Drawing.Point(528, 31)
$lblQueue.Size = New-Object System.Drawing.Size(95, 22)
$lblQueue.Font = New-Object System.Drawing.Font("Segoe UI", 9.5, [System.Drawing.FontStyle]::Bold)
$grpManual.Controls.Add($lblQueue)

$btnRunQueue = New-Object System.Windows.Forms.Button
$btnRunQueue.Text = "OCR Queue & Copy"
$btnRunQueue.Location = New-Object System.Drawing.Point(625, 24)
$btnRunQueue.Size = New-Object System.Drawing.Size(150, 32)
$btnRunQueue.BackColor = [System.Drawing.Color]::FromArgb(15, 118, 110)
$btnRunQueue.ForeColor = [System.Drawing.Color]::White
$btnRunQueue.FlatStyle = "Flat"
$grpManual.Controls.Add($btnRunQueue)

$btnClearQueue = New-Object System.Windows.Forms.Button
$btnClearQueue.Text = "Clear"
$btnClearQueue.Location = New-Object System.Drawing.Point(784, 24)
$btnClearQueue.Size = New-Object System.Drawing.Size(74, 32)
$grpManual.Controls.Add($btnClearQueue)

$chkStripWatermarks = New-Object System.Windows.Forms.CheckBox
$chkStripWatermarks.Text = "Auto-remove repeated headers/watermarks across pages"
$chkStripWatermarks.Checked = $true
$chkStripWatermarks.Location = New-Object System.Drawing.Point(14, 66)
$chkStripWatermarks.Size = New-Object System.Drawing.Size(375, 24)
$grpManual.Controls.Add($chkStripWatermarks)

$chkSavePngs = New-Object System.Windows.Forms.CheckBox
$chkSavePngs.Text = "Also save captured page PNGs (for diagrams/math review)"
$chkSavePngs.Checked = $true
$chkSavePngs.Location = New-Object System.Drawing.Point(405, 66)
$chkSavePngs.Size = New-Object System.Drawing.Size(385, 24)
$grpManual.Controls.Add($chkSavePngs)

# Group 3: Extracted Text Output
$txtOut = New-Object System.Windows.Forms.TextBox
$txtOut.Multiline = $true
$txtOut.ScrollBars = "Both"
$txtOut.WordWrap = $true
$txtOut.Location = New-Object System.Drawing.Point(16, 290)
$txtOut.Size = New-Object System.Drawing.Size(872, 292)
$txtOut.Font = New-Object System.Drawing.Font("Consolas", 10)
$txtOut.Anchor = "Top,Bottom,Left,Right"
$form.Controls.Add($txtOut)

# Footer Actions
$lblStatus = New-Object System.Windows.Forms.Label
$lblStatus.Text = "Ready. Tip: Select your PDF/slide region, set page count, and click Start Auto-Capture."
$lblStatus.Location = New-Object System.Drawing.Point(16, 594)
$lblStatus.Size = New-Object System.Drawing.Size(550, 26)
$lblStatus.Anchor = "Bottom,Left"
$form.Controls.Add($lblStatus)

$btnCopyAll = New-Object System.Windows.Forms.Button
$btnCopyAll.Text = "Copy All Text"
$btnCopyAll.Location = New-Object System.Drawing.Point(575, 590)
$btnCopyAll.Size = New-Object System.Drawing.Size(145, 34)
$btnCopyAll.Anchor = "Bottom,Right"
$btnCopyAll.BackColor = [System.Drawing.Color]::FromArgb(30, 58, 95)
$btnCopyAll.ForeColor = [System.Drawing.Color]::White
$btnCopyAll.FlatStyle = "Flat"
$form.Controls.Add($btnCopyAll)

$btnSaveTxt = New-Object System.Windows.Forms.Button
$btnSaveTxt.Text = "Save .txt..."
$btnSaveTxt.Location = New-Object System.Drawing.Point(730, 590)
$btnSaveTxt.Size = New-Object System.Drawing.Size(158, 34)
$btnSaveTxt.Anchor = "Bottom,Right"
$form.Controls.Add($btnSaveTxt)

# ==================== LOGIC ====================
function Update-QueueLabel {
    $lblQueue.Text = "Queued: $($script:Queue.Count)"
}

function Run-OcrOnQueue {
    if ($script:Queue.Count -eq 0) { return }
    $total = $script:Queue.Count
    $rawPages = @()

    $sessionDir = $null
    if ($chkSavePngs.Checked) {
        $sessionDir = Join-Path $PSScriptRoot ("captures\session-" + (Get-Date -Format "yyyyMMdd-HHmmss"))
        New-Item -ItemType Directory -Path $sessionDir -Force | Out-Null
    }

    for ($i = 0; $i -lt $total; $i++) {
        $item = $script:Queue[$i]
        $lblStatus.Text = "Running 2x Smart OCR on $($item.Label) ($($i + 1)/$total)..."
        [System.Windows.Forms.Application]::DoEvents()
        if ($sessionDir) {
            $safeName = ($item.Label -replace "[^a-zA-Z0-9_-]", "_")
            $item.Bitmap.Save((Join-Path $sessionDir "$('{0:D2}' -f ($i + 1))-$safeName.png"), [System.Drawing.Imaging.ImageFormat]::Png)
        }
        $text = Invoke-OcrOnBitmap -Bitmap $item.Bitmap -OcrEngine $script:OcrEngine -Upscale2x $true
        $rawPages += $text
    }

    if ($chkStripWatermarks.Checked) {
        $rawPages = Remove-RepeatedWatermarks -PageTexts $rawPages -MinPageOccurrences 3
    }

    $sb = New-Object System.Text.StringBuilder
    for ($i = 0; $i -lt $total; $i++) {
        $null = $sb.AppendLine("===== $($script:Queue[$i].Label) =====")
        if ([string]::IsNullOrWhiteSpace($rawPages[$i])) {
            $null = $sb.AppendLine("[No text detected]")
        } else {
            $null = $sb.AppendLine($rawPages[$i])
        }
        $null = $sb.AppendLine("")
    }
    $combined = $sb.ToString().Trim()
    $txtOut.Text = $combined
    if (-not [string]::IsNullOrWhiteSpace($combined)) {
        [System.Windows.Forms.Clipboard]::SetText($combined)
        $extra = if ($sessionDir) { " PNGs saved in captures/." } else { "" }
        $lblStatus.Text = "Done! Extracted $total page(s) & copied ALL text to Clipboard.$extra"
    } else {
        $lblStatus.Text = "Finished OCR on $total page(s), but no text was detected."
    }
}

$chkAutoDetectEnd.Add_CheckedChanged({
    $numPages.Enabled = -not $chkAutoDetectEnd.Checked
    if ($chkAutoDetectEnd.Checked) { $chkDuplicateStop.Checked = $true }
})

$btnRegion.Add_Click({
    $form.WindowState = "Minimized"
    Start-Sleep -Milliseconds 250
    $rect = Select-ScreenRegion
    $form.WindowState = "Normal"
    $form.Activate()
    if ($rect) {
        $script:SelectedRegion = $rect
        $lblRegion.Text = "Area: X=$($rect.X), Y=$($rect.Y) ($($rect.Width)x$($rect.Height))"
    }
})

$btnAutoCapture.Add_Click({
    $pages = if ($chkAutoDetectEnd.Checked) { 50 } else { [int]$numPages.Value }
    $delayMs = [int]$numDelay.Value
    $mode = $cmbAction.SelectedIndex
    $rect = $script:SelectedRegion

    # Clear old queue bitmaps
    foreach ($q in $script:Queue) { $q.Bitmap.Dispose() }
    $script:Queue.Clear()
    Update-QueueLabel

    $form.WindowState = "Minimized"
    for ($sec = 3; $sec -ge 1; $sec--) {
        $lblStatus.Text = "Switch to your PDF / Slide window... starting in $sec s"
        Start-Sleep -Seconds 1
    }

    # Click center of selected region once so browser/PDF viewer has focus
    $cx = $rect.X + [int]($rect.Width / 2)
    $cy = $rect.Y + [int]($rect.Height / 2)
    [NativeInput]::ClickAt($cx, $cy)
    Start-Sleep -Milliseconds 250

    $prevSig = $null
    for ($p = 1; $p -le $pages; $p++) {
        $bmp = Capture-ScreenRegion -Rect $rect
        $sig = Get-BitmapSignature -Bitmap $bmp
        if ($chkDuplicateStop.Checked -and $prevSig -and ($sig -eq $prevSig)) {
            $bmp.Dispose()
            break
        }
        $prevSig = $sig
        $script:Queue.Add(@{ Label = "Page $p"; Bitmap = $bmp })

        if ($p -lt $pages) {
            switch ($mode) {
                0 { [System.Windows.Forms.SendKeys]::SendWait("{PGDN}") }
                1 { [System.Windows.Forms.SendKeys]::SendWait("{RIGHT}") }
                2 { [System.Windows.Forms.SendKeys]::SendWait("{DOWN}") }
                3 { [System.Windows.Forms.SendKeys]::SendWait(" ") }
                4 { [NativeInput]::ScrollDown($cx, $cy, 6) }
            }
            Start-Sleep -Milliseconds $delayMs
        }
    }

    $form.WindowState = "Normal"
    $form.Activate()
    Update-QueueLabel
    Run-OcrOnQueue
})

$btnSnapAdd.Add_Click({
    $form.WindowState = "Minimized"
    Start-Sleep -Seconds 3
    $bmp = Capture-ScreenRegion -Rect $script:SelectedRegion
    $form.WindowState = "Normal"
    $form.Activate()
    $idx = $script:Queue.Count + 1
    $script:Queue.Add(@{ Label = "Snap $idx"; Bitmap = $bmp })
    Update-QueueLabel
    $lblStatus.Text = "Added Snap $idx to queue. Switch page & snap again, or click 'OCR Queue & Copy'."
})

$btnPasteAdd.Add_Click({
    if ([System.Windows.Forms.Clipboard]::ContainsImage()) {
        $img = [System.Windows.Forms.Clipboard]::GetImage()
        $bmp = New-Object System.Drawing.Bitmap($img)
        $img.Dispose()
        $idx = $script:Queue.Count + 1
        $script:Queue.Add(@{ Label = "Clipboard $idx"; Bitmap = $bmp })
        Update-QueueLabel
        $lblStatus.Text = "Added Clipboard image #$idx to queue."
    } else {
        [System.Windows.Forms.MessageBox]::Show("Clipboard does not currently contain an image.", "No Image", "OK", "Information") | Out-Null
    }
})

$btnLoadFiles.Add_Click({
    $dlg = New-Object System.Windows.Forms.OpenFileDialog
    $dlg.Multiselect = $true
    $dlg.Filter = "Images (*.png;*.jpg;*.jpeg;*.bmp;*.webp)|*.png;*.jpg;*.jpeg;*.bmp;*.webp"
    if ($dlg.ShowDialog() -eq "OK") {
        foreach ($file in ($dlg.FileNames | Sort-Object)) {
            $fs = [System.IO.File]::OpenRead($file)
            $img = [System.Drawing.Image]::FromStream($fs)
            $bmp = New-Object System.Drawing.Bitmap($img)
            $img.Dispose()
            $fs.Dispose()
            $script:Queue.Add(@{ Label = [System.IO.Path]::GetFileName($file); Bitmap = $bmp })
        }
        Update-QueueLabel
        $lblStatus.Text = "Loaded $($dlg.FileNames.Count) image(s) into queue. Click 'OCR Queue & Copy'."
    }
    $dlg.Dispose()
})

$btnRunQueue.Add_Click({
    Run-OcrOnQueue
})

$btnClearQueue.Add_Click({
    foreach ($q in $script:Queue) { $q.Bitmap.Dispose() }
    $script:Queue.Clear()
    Update-QueueLabel
    $lblStatus.Text = "Queue cleared."
})

$btnCopyAll.Add_Click({
    if (-not [string]::IsNullOrWhiteSpace($txtOut.Text)) {
        [System.Windows.Forms.Clipboard]::SetText($txtOut.Text)
        $lblStatus.Text = "Copied all extracted text to Clipboard!"
    }
})

$btnSaveTxt.Add_Click({
    $dlg = New-Object System.Windows.Forms.SaveFileDialog
    $dlg.Filter = "Text File (*.txt)|*.txt"
    $dlg.FileName = "extracted-pages.txt"
    if ($dlg.ShowDialog() -eq "OK") {
        [System.IO.File]::WriteAllText($dlg.FileName, $txtOut.Text, [System.Text.Encoding]::UTF8)
        $lblStatus.Text = "Saved to $($dlg.FileName)"
    }
    $dlg.Dispose()
})

$form.Add_FormClosing({
    foreach ($q in $script:Queue) { $q.Bitmap.Dispose() }
})

[void]$form.ShowDialog()

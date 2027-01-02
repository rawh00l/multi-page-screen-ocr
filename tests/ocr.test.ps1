$ErrorActionPreference = "Stop"

$rootDir = Split-Path -Parent $PSScriptRoot
$multiPagePath = Join-Path $rootDir "MultiPageOCR.ps1"
$ocrCorePath = Join-Path $rootDir "ocr-core.ps1"
$ocrToolsPath = Join-Path $rootDir "ocr-tools.ps1"

# 1. Syntax check both PowerShell scripts
foreach ($file in @($multiPagePath, $ocrCorePath, $ocrToolsPath)) {
    $errors = $null
    $null = [System.Management.Automation.Language.Parser]::ParseFile($file, [ref]$null, [ref]$errors)
    if ($errors.Count -gt 0) {
        throw "Syntax error in $file : $($errors[0].Message)"
    }
}

# 1b. Validate WPF XAML block & dialog XAML (including '&' characters in titles)
Add-Type -AssemblyName PresentationFramework
$scriptText = Get-Content -Raw -Path $multiPagePath
if ($scriptText -match '(?s)\[xml\]\$xaml\s*=\s*@[''"]\r?\n(.*?)\r?\n[''"]@') {
    [xml]$parsedXaml = $Matches[1]
    $wpfWin = [Windows.Markup.XamlReader]::Load((New-Object System.Xml.XmlNodeReader $parsedXaml))
    foreach ($ctrlName in @("BtnAutoCapture","BtnPickWindow","CmbCaptureGoal","CmbImageFormat","BtnSaveImagesNow","BtnSaveQueueJpg","BtnSaveTextPdf","BadgeLiveStream","TxtHeaderPillLabel","BtnWhatsNew","BtnSettings","BtnHeaderUpdate","PanelSettingsOverlay","TabGeneral","TabAppearance","TabApplication","TabShortcuts","TabNotifications","CmbSetTheme","CmbSetFontSize","ChkSetGuided","ChkSetTopmost","BtnSetThemeAuto","ChkSetPreventSleep","ChkSetKeepTray","ChkSetAutoUpdate","BtnSetCheckUpd","BtnSetInstallNow","BtnSetCleanUpd","PanelShortcutRows","ChkSetWorkNotify","ChkSetWorkSound","SldSetVolume","BtnSetTestSound","BtnClearText","BtnLoadPdf","CmbOcrEngine","BtnSetupVision","PanelUpdateBanner","ChkBoostInk","ChkIncludeHeaders","ChkScanQr","BtnFloatingPill","BtnFmtNormal","BtnFmtMarkdown","BtnFmtTable","BtnFmtLatex","BtnToggleAdvOpts","PanelAdvOptions","PanelOutputActions","BtnToggleCompare","BtnCopyExcel","BtnSaveCsv","BtnSaveMd","LblNextStep","BtnSaveQueuePng","BtnSaveQueuePdf","PanelQueuePreview","PbOcrProgress")) {
        if (-not $wpfWin.FindName($ctrlName)) {
            $wpfWin.Close()
            throw "Missing expected WPF control: $ctrlName"
        }
    }
    $wpfWin.Close()
} else {
    throw "WPF XAML block not found in MultiPageOCR.ps1"
}

# 1c. Load core OCR module before testing WPF helper dialogs
. $ocrCorePath
. $ocrToolsPath

if ($scriptText -match '(?s)(function Show-FormattedDialog \{.*?\r?\n\})') {
    Invoke-Expression $Matches[1]
    $testDlg = Show-FormattedDialog -Title "About Multi-Page Screen & Image OCR" -Subtitle "Test & Support <ok>" -Sections @(@{ Heading = "H1"; Body = "Body" }) -NoShow
    if ($testDlg.Title -ne "About Multi-Page Screen & Image OCR") {
        throw "Dialog title assignment failed."
    }
    $testDlg.Close()
} else {
    throw "Show-FormattedDialog function not found."
}

# 2. Verify Windows OCR Engine
$engine = Get-WindowsOcrEngine
if (-not $engine) {
    throw "Windows OCR Engine unavailable."
}

# 3. Verify 2x upscale + coordinate-sorted layout OCR
$bmp = New-Object System.Drawing.Bitmap(700, 140)
$g = [System.Drawing.Graphics]::FromImage($bmp)
$g.Clear([System.Drawing.Color]::White)
$font = New-Object System.Drawing.Font("Arial", 16)
$g.DrawString("1.", $font, [System.Drawing.Brushes]::Black, 15, 20)
$g.DrawString("Multi page OCR test", $font, [System.Drawing.Brushes]::Black, 85, 20)
$g.DrawString("2.", $font, [System.Drawing.Brushes]::Black, 15, 70)
$g.DrawString("Second line output", $font, [System.Drawing.Brushes]::Black, 85, 70)
$g.Dispose()
$font.Dispose()

$ocrText = Invoke-OcrOnBitmap -Bitmap $bmp -OcrEngine $engine -Upscale2x $true
$sig = Get-BitmapSignature -Bitmap $bmp
$bmp.Dispose()

if ([string]::IsNullOrWhiteSpace($sig)) {
    throw "Bitmap signature returned empty."
}
if ($ocrText -notmatch "Multi page OCR" -or $ocrText -notmatch "Second line") {
    throw "OCR output mismatch: $ocrText"
}

# 4. Verify repeated watermark cleaner across 3+ pages
$cleaned = Remove-RepeatedWatermarks -PageTexts @(
    "Question 1`nInstitute Footer 12345",
    "Question 2`nInstitute Footer 12345",
    "Question 3`nInstitute Footer 12345"
) -MinPageOccurrences 3

if (($cleaned -join "`n") -match "Institute Footer") {
    throw "Repeated watermark was not removed."
}

# 4b. Regression test: 1-page input and empty-string pages to Remove-RepeatedWatermarks
$singleOut = Remove-RepeatedWatermarks -PageTexts @("Priya Patel") -MinPageOccurrences 3
if ($singleOut.Count -ne 1 -or $singleOut[0] -ne "Priya Patel" -or ($singleOut[0] -isnot [string])) {
    throw "Single-page Remove-RepeatedWatermarks unwrapped array!"
}
$emptyOut = Remove-RepeatedWatermarks -PageTexts @("", "Page 2") -MinPageOccurrences 3
if ($emptyOut.Count -ne 2 -or $emptyOut[0] -ne "" -or $emptyOut[1] -ne "Page 2") {
    throw "Empty-string page in Remove-RepeatedWatermarks failed!"
}

# 5. Verify Clean-ExtractedText helper
$dirty = "Line   one`n`n`n`nLine   two   "
$tidy = Clean-ExtractedText -Text $dirty
if ($tidy -ne "Line one`r`n`r`nLine two" -and $tidy -ne "Line one`n`nLine two") {
    throw "Clean-ExtractedText failed: [$tidy]"
}

# 6. Verify Test-IsNewerVersion helper
if (-not (Test-IsNewerVersion -Current "1.1.0" -Latest "v1.2.0")) {
    throw "Test-IsNewerVersion expected true for 1.1.0 -> v1.2.0"
}
if (Test-IsNewerVersion -Current "1.2.0" -Latest "v1.2.0") {
    throw "Test-IsNewerVersion expected false for equal versions"
}

# 7. Verify Enhance-BitmapInk & Friendly Error formatting
$rawInkBmp = New-Object System.Drawing.Bitmap(120, 60)
$gInk = [System.Drawing.Graphics]::FromImage($rawInkBmp)
$gInk.Clear([System.Drawing.Color]::FromArgb(200, 195, 180))
$gInk.DrawLine([System.Drawing.Pens]::DarkBlue, 10, 30, 100, 30)
$gInk.Dispose()
$enhBmp = Enhance-BitmapInk -Bitmap $rawInkBmp
if ($enhBmp.Width -ne 120 -or $enhBmp.Height -ne 60) { throw "Enhance-BitmapInk dimension mismatch." }
$enhBmp.Dispose()
$rawInkBmp.Dispose()

if ((Format-FriendlyOcrError -RawMessage "API key not valid") -notmatch "Setup API Key|aistudio\.google\.com") {
    throw "Friendly API key error mismatch."
}
if ((Format-FriendlyOcrError -RawMessage "The remote server returned an error: (429) Too Many Requests") -notmatch "rate limit|Wait") {
    throw "Friendly 429 error mismatch."
}
if ((Format-FriendlyOcrError -RawMessage "Unable to connect to 11434") -notmatch "Ollama|internet") {
    throw "Friendly connection error mismatch."
}

# 8. Verify ConvertTo-OpaqueBitmapFromStream (transparent PNG -> opaque 24bppRgb white) & Get-ClipboardImages safety
$transBmp = New-Object System.Drawing.Bitmap(40, 20, [System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
$gTr = [System.Drawing.Graphics]::FromImage($transBmp)
$gTr.Clear([System.Drawing.Color]::Transparent)
$gTr.Dispose()
$msPng = New-Object System.IO.MemoryStream
$transBmp.Save($msPng, [System.Drawing.Imaging.ImageFormat]::Png)
$transBmp.Dispose()
$opaque = ConvertTo-OpaqueBitmapFromStream -Stream $msPng
$msPng.Dispose()
$px = $opaque.GetPixel(0, 0)
if ($opaque.PixelFormat -ne [System.Drawing.Imaging.PixelFormat]::Format24bppRgb -or $px.R -ne 255 -or $px.G -ne 255 -or $px.B -ne 255) {
    $opaque.Dispose()
    throw "ConvertTo-OpaqueBitmapFromStream did not flatten transparent PNG onto white 24bppRgb."
}
$opaque.Dispose()

$clipImgs = @(Get-ClipboardImages)
if ($null -eq $clipImgs) { throw "Get-ClipboardImages returned null." }

# 9. Verify EXIF orientation (tag 0x0112 = 6 -> 90 deg CW auto-rotate) + static missing-function audit
$upBmp = New-Object System.Drawing.Bitmap(120, 40)
$sideBmp = [System.Drawing.Bitmap]$upBmp.Clone()
$sideBmp.RotateFlip([System.Drawing.RotateFlipType]::Rotate270FlipNone)
$prop = [System.Drawing.Imaging.PropertyItem][System.Runtime.Serialization.FormatterServices]::GetUninitializedObject([System.Drawing.Imaging.PropertyItem])
$prop.Id = 0x0112; $prop.Type = 3; $prop.Len = 2; $prop.Value = [byte[]]@(6, 0)
$sideBmp.SetPropertyItem($prop)
$msExif = New-Object System.IO.MemoryStream
$sideBmp.Save($msExif, [System.Drawing.Imaging.ImageFormat]::Jpeg)
$sideBmp.Dispose(); $upBmp.Dispose()
$fixedBmp = ConvertTo-OpaqueBitmapFromStream -Stream $msExif
$msExif.Dispose()
if ($fixedBmp.Width -ne 120 -or $fixedBmp.Height -ne 40) {
    $wBad = $fixedBmp.Width; $hBad = $fixedBmp.Height; $fixedBmp.Dispose()
    throw "EXIF Orientation 6 was not auto-rotated cleanly ($($wBad)x$($hBad))"
}
$fixedBmp.Dispose()

$mainText = Get-Content -Raw (Join-Path $rootDir "MultiPageOCR.ps1")
$coreText = Get-Content -Raw (Join-Path $rootDir "ocr-core.ps1")
if ($mainText -match "Resolve-IsDarkTheme" -and ($mainText + "`n" + $coreText) -notmatch "(?m)^function\s+Resolve-IsDarkTheme\b") {
    throw "Resolve-IsDarkTheme called without definition!"
}

# Also test Show-AiVisionConfigDialog XAML / Resolve-IsDarkTheme parses cleanly
if (-not (Get-Command Resolve-IsDarkTheme -ErrorAction SilentlyContinue)) {
    throw "Resolve-IsDarkTheme is not loaded!"
}
$null = Resolve-IsDarkTheme -Mode "Auto"

# 10. Verify AI Vision Setup dialog footer, dynamic ListModels ranking & endpoint routing
. (Join-Path $rootDir "vision-ocr.ps1")
$aqDefaultUrl = Get-GeminiVisionUrl -ApiKey "AQ.testKey123"
if ($aqDefaultUrl -notmatch "^https://generativelanguage\.googleapis\.com/v1beta/models/gemini-flash-lite-latest:generateContent\?key=") {
    throw "Default AQ AI Studio Gemini URL mismatch: $aqDefaultUrl"
}
$vertexUrl = Get-GeminiVisionUrl -ApiKey "AQ.testKey123" -Model "gemini-2.5-flash" -UseVertexExpress
if ($vertexUrl -notmatch "^https://aiplatform\.googleapis\.com/v1/publishers/google/models/gemini-2\.5-flash:generateContent\?key=") {
    throw "Vertex Express URL mismatch: $vertexUrl"
}
$ranked = Get-RankedGeminiModels -AvailableModelIds @(
    "models/gemini-2.5-flash-preview-tts",
    "models/gemini-3.5-flash-lite",
    "models/gemini-4.2-flash",
    "models/gemini-flash-latest",
    "models/gemini-flash-lite-latest",
    "models/lyria-3.5",
    "models/antigravity-preview-latest"
)
if ($ranked[0] -ne "gemini-flash-lite-latest" -or $ranked[1] -ne "gemini-flash-latest" -or $ranked[2] -ne "gemini-4.2-flash") {
    throw "Get-RankedGeminiModels order unexpected: $($ranked -join ', ')"
}
if (($ranked -join ",") -match "tts|lyria|antigravity") {
    throw "Non-OCR models leaked into Get-RankedGeminiModels: $($ranked -join ', ')"
}
if ($mainText -notmatch 'BtnVSave.*IsDefault="True"') {
    throw "AI Vision dialog Save button should be inside pinned footer with IsDefault=True."
}

# 11. Verify Math prompts, matrix spacing preservation, +- -> ± cleanup, and offline math detection
$unicodePrompt = Get-VisionOcrPrompt -MathFormat "unicode"
$latexPrompt = Get-VisionOcrPrompt -MathFormat "latex"
if ($unicodePrompt -notmatch "matrices" -or $unicodePrompt -notmatch "NEVER use LaTeX" -or $latexPrompt -notmatch "\\begin\{bmatrix\}") {
    throw "Get-VisionOcrPrompt missing expected matrix / LaTeX instructions."
}
$residualLatex = 'If $A = \begin{bmatrix} 3 & -4 & 7 \\ 0 & -2 & 5 \\ 0 & 0 & 6 \end{bmatrix}$, then:' + "`n(B) `$-36`$"
$convertedMath = Convert-LatexMathToUnicode -Text $residualLatex
if ($convertedMath -match '\$' -or $convertedMath -match '\\begin' -or $convertedMath -notmatch '-36' -or $convertedMath -notmatch ([char]0x23A1)) {
    throw "Convert-LatexMathToUnicode failed on matrix/dollar cleanup: [$convertedMath]"
}
$matrixSample = ([char]0x23A1) + " x" + ([char]0x00B2) + " - 1    4 " + ([char]0x23A4) + "`nx = +-2"
$matrixCleaned = Clean-ExtractedText -Text $matrixSample
if ($matrixCleaned -notmatch "    4 " -or $matrixCleaned -notmatch ([char]0x00B1 + "2")) {
    throw "Clean-ExtractedText altered matrix spacing or failed +- normalization: [$matrixCleaned]"
}
$brokenMatrix = "For what value of x does the matrix equality [`nx2 - 1  4`n0  x+2`n] hold?`n(C) x = +-2"
if (-not (Test-LikelyMathOrMatrixContent -Text $brokenMatrix)) {
    throw "Test-LikelyMathOrMatrixContent failed to detect broken matrix sample."
}
if (Test-LikelyMathOrMatrixContent -Text "1. Multi page OCR test`n2. Second line output") {
    throw "Test-LikelyMathOrMatrixContent false-triggered on normal text."
}

# 12. Verify Windows multi-page PDF exporter (Export-BitmapsToPdf)
$pdfBmp1 = New-Object System.Drawing.Bitmap(200, 120)
$pdfBmp2 = New-Object System.Drawing.Bitmap(200, 160)
$pdfTmp = Join-Path $env:TEMP ("mlpocr_test_" + [Guid]::NewGuid().ToString("N") + ".pdf")
try {
    Export-BitmapsToPdf -Bitmaps @($pdfBmp1, $pdfBmp2) -OutputPath $pdfTmp
    if (-not (Test-Path $pdfTmp) -or (Get-Item $pdfTmp).Length -lt 500) {
        throw "Export-BitmapsToPdf did not create a valid non-empty PDF."
    }
    $hdrBytes = New-Object byte[] 4
    $fsRead = [System.IO.File]::OpenRead($pdfTmp)
    try { $null = $fsRead.Read($hdrBytes, 0, 4) } finally { $fsRead.Dispose() }
    if ([System.Text.Encoding]::ASCII.GetString($hdrBytes) -ne "%PDF") {
        throw "Export-BitmapsToPdf file missing %PDF signature."
    }
} finally {
    $pdfBmp1.Dispose()
    $pdfBmp2.Dispose()
    if (Test-Path $pdfTmp) { Remove-Item $pdfTmp -Force }
}

# 13. Verify GUI-subsystem MLPocr.exe (no console/terminal window on launch)
$exePath = Join-Path $rootDir "MLPocr.exe"
if (-not (Test-Path $exePath)) {
    throw "MLPocr.exe missing from repository root."
}
$exeBytes = [System.IO.File]::ReadAllBytes($exePath)
$peOffset = [BitConverter]::ToInt32($exeBytes, 0x3C)
$subsystem = [BitConverter]::ToUInt16($exeBytes, $peOffset + 0x5C)
if ($subsystem -ne 2) {
    throw "MLPocr.exe PE subsystem must be 2 (Windows GUI), found $subsystem"
}

# 14. Verify Table Markdown -> CSV / Excel TSV exporter (v1.8.0)
$mdTableSample = "| Name | Score, Total | Note |`n| --- | --- | --- |`n| Rahul | 95,5 | Top |`n| Priya | 88 | `"A+`" |"
$csvOut = Convert-TableTextToDelimited -Text $mdTableSample -Format "csv"
$tsvOut = Convert-TableTextToDelimited -Text $mdTableSample -Format "tsv"
if ($csvOut -notmatch '"Score, Total"' -or $csvOut -notmatch '"""A\+"""' -or ($csvOut -split "`r?`n").Count -ne 3) {
    throw "Convert-TableTextToDelimited CSV escaping failed: [$csvOut]"
}
if ($tsvOut -notmatch "Rahul`t95,5`tTop") {
    throw "Convert-TableTextToDelimited TSV output failed: [$tsvOut]"
}

# 15. Verify Markdown Note formatter (v1.8.1)
$mdSample = "``````markdown`n# Lecture 1`n• First bullet`n`n`n• Second bullet`n``````"
$mdOut = Convert-TextToMarkdownNote -Text $mdSample
if ($mdOut -notmatch "^# Lecture 1" -or $mdOut -notmatch "- First bullet" -or $mdOut -match "``````") {
    throw "Convert-TextToMarkdownNote failed: [$mdOut]"
}

# 16. Verify Sound Chime WAV generator, Sleep Helper, and Old Update Cleanup (v1.8.2/v1.8.3)
if ($scriptText -notmatch "function Initialize-SettingsSubPage" -or $scriptText -notmatch "TabAppearance") {
    throw "In-window Settings sub-page or Appearance category missing from MultiPageOCR.ps1"
}

$wav80 = New-ChimeWavBytes -VolumePercent 80
$wav0 = New-ChimeWavBytes -VolumePercent 0
if ([System.Text.Encoding]::ASCII.GetString($wav80, 0, 4) -ne "RIFF" -or [System.Text.Encoding]::ASCII.GetString($wav80, 8, 4) -ne "WAVE" -or $wav80.Length -le 100) {
    throw "New-ChimeWavBytes did not generate valid RIFF WAVE header."
}
$zeroSamplesNonZero = $false
for ($k = 44; $k -lt $wav0.Length; $k++) { if ($wav0[$k] -ne 0) { $zeroSamplesNonZero = $true; break } }
if ($zeroSamplesNonZero) {
    throw "New-ChimeWavBytes with 0% volume must emit silence."
}

$tmpUpdRoot = Join-Path $env:TEMP ("mlpocr_upd_test_" + [Guid]::NewGuid().ToString("N"))
New-Item -ItemType Directory -Path (Join-Path $tmpUpdRoot "staged-v1.8.0") -Force | Out-Null
New-Item -ItemType Directory -Path (Join-Path $tmpUpdRoot "staged-v1.8.3") -Force | Out-Null
Set-Content -Path (Join-Path $tmpUpdRoot "update-v1.8.0.zip") -Value "old"
$removedCnt = Remove-OldUpdateArtifacts -UpdatesRoot $tmpUpdRoot -KeepVersion "1.8.3" -CurrentVersion "1.8.2"
if ($removedCnt -lt 2 -or (Test-Path (Join-Path $tmpUpdRoot "staged-v1.8.0")) -or -not (Test-Path (Join-Path $tmpUpdRoot "staged-v1.8.3"))) {
    Remove-Item $tmpUpdRoot -Recurse -Force -ErrorAction SilentlyContinue
    throw "Remove-OldUpdateArtifacts failed to purge old updates cleanly."
}
Remove-Item $tmpUpdRoot -Recurse -Force -ErrorAction SilentlyContinue

# 17. Real isolated integration test for New-UpdateInstallScript + Base64 EncodedCommand execution
$updTestBase = Join-Path $env:TEMP ("mlpocr_inst_test_" + [Guid]::NewGuid().ToString("N"))
$updSrc = Join-Path $updTestBase "staged-v1.8.4"
$updDst = Join-Path $updTestBase "app"
$updRoot = Join-Path $updTestBase "updates"
New-Item -ItemType Directory -Path $updSrc,$updDst,$updRoot -Force | Out-Null
Set-Content -Path (Join-Path $updDst "MultiPageOCR.ps1") -Value '$script:AppVersion = "1.8.3"'
Set-Content -Path (Join-Path $updSrc "MultiPageOCR.ps1") -Value '$script:AppVersion = "1.8.4"'
Set-Content -Path (Join-Path $updRoot "dummy.txt") -Value "cleanup-me"
$updScript = New-UpdateInstallScript -SourceDir $updSrc -TargetDir $updDst -UpdatesRoot $updRoot -NewVersion "1.8.4" -WaitProcessId 0 -NoLaunch
$updEnc = [Convert]::ToBase64String([System.Text.Encoding]::Unicode.GetBytes($updScript))
$pTest = Start-Process powershell.exe -ArgumentList @("-NoProfile","-ExecutionPolicy","Bypass","-WindowStyle","Hidden","-EncodedCommand",$updEnc) -Wait -PassThru
$dstContent = Get-Content -Raw (Join-Path $updDst "MultiPageOCR.ps1")
if ($pTest.ExitCode -ne 0 -or $dstContent -notmatch '1\.8\.4' -or (Test-Path $updRoot)) {
    Remove-Item $updTestBase -Recurse -Force -ErrorAction SilentlyContinue
    throw "EncodedCommand updater integration test failed (exit=$($pTest.ExitCode), rootExists=$(Test-Path $updRoot))."
}
Remove-Item $updTestBase -Recurse -Force -ErrorAction SilentlyContinue

# 18. Verify Single-File MLPocr-Setup.exe compile, silent install (clean runtime-only layout), & silent uninstall (v1.8.5)
$setupCsPath = Join-Path $rootDir "MLPocrSetup.cs"
if (-not (Test-Path $setupCsPath)) {
    throw "MLPocrSetup.cs missing from repository root."
}
$sTestDir = Join-Path $env:TEMP ("mlpocr_setup_test_" + [Guid]::NewGuid().ToString("N"))
$sPayStage = Join-Path $sTestDir "stage"
$sTarget   = Join-Path $sTestDir "installed"
New-Item -ItemType Directory -Path $sPayStage -Force | Out-Null
foreach ($rf in @("MLPocr.exe","MultiPageOCR.ps1","ocr-core.ps1","vision-ocr.ps1","app-icon.ico","LICENSE")) {
    $rfPath = Join-Path $rootDir $rf
    if (Test-Path $rfPath) { Copy-Item $rfPath -Destination $sPayStage -Force }
}
$sPayZip = Join-Path $sTestDir "MLPocr.payload.zip"
Compress-Archive -Path "$sPayStage\*" -DestinationPath $sPayZip -Force
$sExeTemp = Join-Path $sTestDir "MLPocr-Setup.exe"
$fwDir = "$env:WINDIR\Microsoft.NET\Framework64\v4.0.30319"
$cscPath = Join-Path $fwDir "csc.exe"
& $cscPath /nologo /target:winexe /platform:anycpu /optimize+ /win32icon:"$(Join-Path $rootDir 'app-icon.ico')" /r:"$(Join-Path $fwDir 'System.IO.Compression.dll')" /r:"$(Join-Path $fwDir 'System.IO.Compression.FileSystem.dll')" /resource:"$sPayZip,MLPocr.payload.zip" /out:"$sExeTemp" "$setupCsPath" | Out-Null
if ($LASTEXITCODE -ne 0 -or -not (Test-Path $sExeTemp)) {
    Remove-Item $sTestDir -Recurse -Force -ErrorAction SilentlyContinue
    throw "Failed to compile MLPocrSetup.cs in test."
}
try {
    $sExeBytes = [System.IO.File]::ReadAllBytes($sExeTemp)
    $sPeOffset = [BitConverter]::ToInt32($sExeBytes, 0x3C)
    $sSubsystem = [BitConverter]::ToUInt16($sExeBytes, $sPeOffset + 0x5C)
    if ($sSubsystem -ne 2) {
        throw "MLPocr-Setup.exe PE subsystem must be 2 (Windows GUI), found $sSubsystem"
    }
    $pInst = Start-Process $sExeTemp -ArgumentList @("--silent","--dir=$sTarget") -Wait -PassThru
    if ($pInst.ExitCode -ne 0 -or -not (Test-Path (Join-Path $sTarget "MLPocr.exe")) -or -not (Test-Path (Join-Path $sTarget "MultiPageOCR.ps1")) -or -not (Test-Path (Join-Path $sTarget "Uninstall.exe"))) {
        throw "MLPocr-Setup.exe silent install failed (exit=$($pInst.ExitCode))."
    }
    if ((Test-Path (Join-Path $sTarget "Install-MultiPageOCR.bat")) -or (Test-Path (Join-Path $sTarget "README.md"))) {
        throw "MLPocr-Setup.exe extracted unwanted .bat/.md clutter into install directory."
    }
    $pUninst = Start-Process $sExeTemp -ArgumentList @("--uninstall","--silent","--dir=$sTarget") -Wait -PassThru
    if ($pUninst.ExitCode -ne 0 -or (Test-Path (Join-Path $sTarget "MLPocr.exe"))) {
        throw "MLPocr-Setup.exe silent uninstall failed (exit=$($pUninst.ExitCode))."
    }
} finally {
    if (Test-Path $sTestDir) { Remove-Item $sTestDir -Recurse -Force -ErrorAction SilentlyContinue }
}

# 19. Verify PanelSettingsOverlay uses fixed Height="525" (no dynamic resize across category tabs)
$guiText = Get-Content -Raw (Join-Path $rootDir "MultiPageOCR.ps1")
if ($guiText -notmatch 'PanelSettingsOverlay[\s\S]{0,300}Width="780"\s+Height="525"') {
    throw "PanelSettingsOverlay must use fixed Width=780 Height=525 to prevent tab resize jumps."
}

# 20. Verify v1.9.0 In-Window Installing Overlay, Global Hotkey, Language Picker & Browser Extension
if ($guiText -notmatch 'PanelInstallingOverlay' -or $guiText -notmatch 'FilesAlreadyCopied') {
    throw "MultiPageOCR.ps1 must contain PanelInstallingOverlay + FilesAlreadyCopied for Taskbar-safe animated updates."
}
if ($guiText -notmatch 'Sync-GlobalQuickSnapHotkey' -or $guiText -notmatch 'Invoke-GlobalQuickSnap') {
    throw "MultiPageOCR.ps1 missing Global Quick-Snap Hotkey handlers."
}
$winLangs = @(Get-AvailableWindowsOcrLanguages)
if ($winLangs.Count -eq 0) {
    throw "Get-AvailableWindowsOcrLanguages returned 0 languages on Windows."
}
$manifestPath = Join-Path $rootDir "extensions\mlpocr-web-clipper\manifest.json"
if (-not (Test-Path $manifestPath)) {
    throw "MLPocr Web Clipper extension manifest.json missing."
}
$manifestObj = Get-Content -Raw $manifestPath | ConvertFrom-Json
if ($manifestObj.manifest_version -ne 3) {
    throw "Web Clipper extension must be Manifest V3."
}

# 21. Verify Select-WindowsReleaseZipAsset ignores browser extension ZIPs
$mockAssets = @(
    [PSCustomObject]@{ name = "MLPocr-Setup.exe"; browser_download_url = "https://ex/setup.exe" },
    [PSCustomObject]@{ name = "MLPocr-Web-Clipper-Extension.zip"; browser_download_url = "https://ex/ext.zip" },
    [PSCustomObject]@{ name = "Multi-Page-Screen-OCR-win.zip"; browser_download_url = "https://ex/win.zip" },
    [PSCustomObject]@{ name = "WebClipper-Chrome-Edge.zip"; browser_download_url = "https://ex/webclipper.zip" }
)
$pickedZip = Select-WindowsReleaseZipAsset -Assets $mockAssets
if (-not $pickedZip -or $pickedZip.name -ne "Multi-Page-Screen-OCR-win.zip") {
    throw "Select-WindowsReleaseZipAsset picked wrong ZIP: $($pickedZip.name)"
}

# 22. Verify custom-dir silent uninstall does NOT delete user's global Uninstall registry or shortcuts
$setupSrcText = Get-Content -Raw $setupCsPath
if ($setupSrcText -notmatch 'isDefaultLocation' -or $setupSrcText -notmatch 'RunUninstall\([^\)]*isDefaultLocation') {
    throw "MLPocrSetup.cs must isolate custom-dir uninstall from deleting global Installed Apps registry/shortcuts."
}

# 23. Verify v1.10.0 Native Searchable PDF Export & QR/Barcode Scanner
$pdfTestBmp = New-Object System.Drawing.Bitmap(640, 140)
$gPdf = [System.Drawing.Graphics]::FromImage($pdfTestBmp)
$gPdf.Clear([System.Drawing.Color]::White)
$fPdf = New-Object System.Drawing.Font("Arial", 18)
$gPdf.DrawString("Searchable PDF Layer Test 42", $fPdf, [System.Drawing.Brushes]::Black, 24, 42)
$gPdf.Dispose()
$fPdf.Dispose()
$testPdfPath = Join-Path $env:TEMP "mlpocr_test_searchable.pdf"
if (Test-Path $testPdfPath) { Remove-Item $testPdfPath -Force }
Export-BitmapsToPdf -Bitmaps @($pdfTestBmp) -OutputPath $testPdfPath -OcrEngine $engine -Searchable $true
$pdfTestBmp.Dispose()
if (-not (Test-Path $testPdfPath)) { throw "Export-BitmapsToPdf did not create PDF file." }
$pdfBytes = [System.IO.File]::ReadAllBytes($testPdfPath)
$pdfAscii = [System.Text.Encoding]::ASCII.GetString($pdfBytes)
Remove-Item $testPdfPath -Force -ErrorAction SilentlyContinue
if (-not $pdfAscii.StartsWith("%PDF-1.4") -or $pdfAscii -notmatch "3 Tr" -or ($pdfAscii -notmatch "Searchable" -and $pdfAscii -notmatch "Layer")) {
    throw "Exported PDF missing Searchable invisible text layer (3 Tr / recognized text)."
}

if (-not (Ensure-BarcodeDecoderLoaded)) {
    throw "lib\zxing.dll could not be loaded."
}
$qrWriter = New-Object ZXing.BarcodeWriter
$qrWriter.Format = [ZXing.BarcodeFormat]::QR_CODE
$qrOpts = New-Object ZXing.Common.EncodingOptions
$qrOpts.Width = 220; $qrOpts.Height = 220; $qrOpts.Margin = 4
$qrWriter.Options = $qrOpts
$qrBmp = $qrWriter.Write("https://rahool.me")
$qrHits = @(Invoke-BarcodeScanOnBitmap -Bitmap $qrBmp)
$qrBmp.Dispose()
if (($qrHits -join "`n") -notmatch "https://rahool\.me") {
    throw "Invoke-BarcodeScanOnBitmap failed to decode QR code: $($qrHits -join '; ')"
}

# 24. Verify v1.10.1 lock-free icon/DLL loading & post-exit PendingSwapDir staging
$icoPathTest = Join-Path $rootDir "app-icon.ico"
$memIco = New-MemoryDrawingIcon -Path $icoPathTest -Width 32 -Height 32
if (-not $memIco) { throw "New-MemoryDrawingIcon returned null." }
$fsLockCheck = [System.IO.File]::Open($icoPathTest, [System.IO.FileMode]::Open, [System.IO.FileAccess]::ReadWrite, [System.IO.FileShare]::None)
$fsLockCheck.Dispose()
$memIco.Dispose()
$updScriptText = New-UpdateInstallScript -SourceDir "C:\src" -TargetDir "C:\dst" -NewVersion "v1.10.1" -PendingSwapDir "C:\swap" -FilesAlreadyCopied
if ($updScriptText -notmatch "Pending swap attempt" -or $updScriptText -notmatch "C:\\swap") {
    throw "New-UpdateInstallScript missing PendingSwapDir post-exit swap logic."
}

# 25. Verify Microsoft Store (MSIX) readiness: Store detection, writable capture path & valid manifest template
if (-not (Test-IsPackagedStoreApp -ScriptRoot "C:\Program Files\WindowsApps\RahulPatel.MLPocr_1.10.1.0_x64__abc\")) {
    throw "Test-IsPackagedStoreApp failed to detect WindowsApps packaged path."
}
if (Test-IsPackagedStoreApp -ScriptRoot "C:\Users\pr918\AppData\Local\MultiPageScreenOCR") {
    throw "Test-IsPackagedStoreApp falsely matched unpacked LocalAppData path."
}
$manifestTplPath = Join-Path $rootDir "store\AppxManifest.template.xml"
if (-not (Test-Path $manifestTplPath)) { throw "store\AppxManifest.template.xml missing." }
[xml]$parsedStoreManifest = Get-Content -Raw $manifestTplPath
$capNames = @($parsedStoreManifest.Package.Capabilities.ChildNodes | Where-Object { $_.NodeType -eq [System.Xml.XmlNodeType]::Element } | ForEach-Object { $_.GetAttribute("Name") })
if ($capNames -notcontains "runFullTrust") {
    throw "AppxManifest.template.xml missing runFullTrust capability (found: $($capNames -join ', '))."
}
foreach ($reqPng in @("StoreLogo.png","Square44x44Logo.png","Square150x150Logo.png","Wide310x150Logo.png","Square310x310Logo.png")) {
    if (-not (Test-Path (Join-Path $rootDir "store\Assets\$reqPng"))) {
        throw "Missing Store PNG asset: $reqPng"
    }
}

# 26. Verify v1.10.3 Floating Capture Pill XAML & Non-Clipping Scrollable Workspace
if ($guiText -match '(?s)(function Get-FloatingPillXaml \{.*?\r?\n\})') {
    Invoke-Expression $Matches[1]
    [xml]$pillXml = Get-FloatingPillXaml
    $pillWin = [Windows.Markup.XamlReader]::Load((New-Object System.Xml.XmlNodeReader $pillXml))
    foreach ($pCtrl in @("PillDragGrip","LblPillArea","BtnPillArea","BtnPillSnap","BtnPillSaveImgs","BtnPillOcr","BtnPillMin","BtnPillOpen","BtnPillClose")) {
        if (-not $pillWin.FindName($pCtrl)) {
            $pillWin.Close()
            throw "Floating Capture Pill missing control: $pCtrl"
        }
    }
    $pillWin.Close()
} else {
    throw "Get-FloatingPillXaml function not found."
}
if ($guiText -notmatch 'MinWidth="660"' -or $guiText -notmatch '<WrapPanel x:Name="PanelOutputActions"' -or $guiText -notmatch 'MainWorkspaceScroll' -or $guiText -match 'MaxHeight="395"' -or $guiText -notmatch 'BtnHeaderPill' -or $guiText -notmatch 'PanelAdvOptions" Grid\.Column="1"') {
    throw "MultiPageOCR.ps1 responsive workspace / Floating Pill header / Options side-by-side check failed."
}
if ($guiText -match '=\s*if\s*\([^\r\n]*\)\s*\{\s*\$script:(LastSnapshots|Queue)') {
    throw "Regression: expression-assigned if returning List[hashtable] unrolls 1-item lists in PowerShell 5.1!"
}

# 27. Verify v1.10.4 Multi-Key Failover, Smart Hardware Routing, JPG/PNG Export & Text-to-PDF Writer
. (Join-Path $rootDir "vision-ocr.ps1")
$parsedKeys = @(Split-VisionApiKeys -RawKeys "keyA, keyB`nkeyC;keyA")
if ($parsedKeys.Count -ne 3 -or $parsedKeys[0] -ne "keyA" -or $parsedKeys[2] -ne "keyC") {
    throw "Split-VisionApiKeys failed to deduplicate/split keys: $($parsedKeys -join ',')"
}
if (-not (Test-IsVisionRetryableKeyError -Message "HTTP 429 RESOURCE_EXHAUSTED quota exceeded")) {
    throw "Test-IsVisionRetryableKeyError failed to match 429 quota error."
}
$routeClean = Test-ShouldEscalateToAiVision -LocalText "The quick brown fox jumps over the lazy dog across three clean lines." -MathFormat "unicode" -TranslateTo "Off" -HasAiVisionConfigured $true
if ($routeClean.Escalate) {
    throw "Smart Auto escalated clean printed English unnecessarily."
}
$routeTranslate = Test-ShouldEscalateToAiVision -LocalText "Hello world" -MathFormat "unicode" -TranslateTo "Hindi" -HasAiVisionConfigured $true
if (-not $routeTranslate.Escalate) {
    throw "Smart Auto failed to escalate when translation was requested."
}

$tmpTestDir = Join-Path ([System.IO.Path]::GetTempPath()) ("mlpocr-v1104-" + [guid]::NewGuid().ToString("N"))
try {
    $sampleBmp = New-Object System.Drawing.Bitmap(120, 80)
    $sg = [System.Drawing.Graphics]::FromImage($sampleBmp)
    $sg.Clear([System.Drawing.Color]::White)
    $sg.DrawString("Test Export", (New-Object System.Drawing.Font("Arial", 12)), [System.Drawing.Brushes]::Black, 10, 20)
    $sg.Dispose()

    $jpgPaths = @(Export-BitmapsToImages -Items @(@{ Label = "Sample Slide"; Bitmap = $sampleBmp }) -TargetDir $tmpTestDir -Format "jpg")
    if ($jpgPaths.Count -ne 1 -or -not (Test-Path $jpgPaths[0]) -or -not $jpgPaths[0].EndsWith(".jpg")) {
        throw "Export-BitmapsToImages JPG export failed."
    }
    $textPdfPath = Join-Path $tmpTestDir "edited-text.pdf"
    Export-EditedTextToPdf -Text "===== Page 1 =====`nEdited user paragraph with clean wrapping.`n`nLine 2 after edit." -OutputPath $textPdfPath -Title "Test Doc"
    if (-not (Test-Path $textPdfPath) -or (Get-Item $textPdfPath).Length -lt 250) {
        throw "Export-EditedTextToPdf failed to write valid PDF."
    }
    $pdfHeaderBytes = [System.IO.File]::ReadAllBytes($textPdfPath)
    if ([System.Text.Encoding]::ASCII.GetString($pdfHeaderBytes, 0, 5) -ne "%PDF-") {
        throw "Exported text PDF lacks %PDF- header."
    }
    $sampleBmp.Dispose()
} finally {
    if (Test-Path $tmpTestDir) { Remove-Item $tmpTestDir -Recurse -Force -ErrorAction SilentlyContinue }
}

# 28. Verify v1.10.5 Settings callback scoping fix, persistent Taskbar HICON handles & theme-adaptive icons
foreach ($reqIco in @("app-icon.ico","app-icon-dark.ico","app-icon-light.ico")) {
    $pIco = Join-Path $rootDir $reqIco
    if (-not (Test-Path $pIco) -or (Get-Item $pIco).Length -lt 10000) {
        throw "Missing or invalid themed icon file: $reqIco"
    }
}
if ($guiText -notmatch 'function Sync-WindowThemeIcon' -or $guiText -notmatch 'UserPreferenceChanged') {
    throw "MultiPageOCR.ps1 missing Sync-WindowThemeIcon or live Auto theme listener."
}
if ($guiText -notmatch '\$script:WindowBigIcon' -or $guiText -notmatch '\$script:WindowSmallIcon') {
    throw "MultiPageOCR.ps1 must pin WindowBigIcon/WindowSmallIcon in script scope so GC never destroys WM_SETICON handles."
}
$settingsMatch = [regex]::Match($guiText, '(?s)function Initialize-SettingsSubPage \{.*?\r?\n\}')
if (-not $settingsMatch.Success) {
    throw "Initialize-SettingsSubPage function not found."
}
$settingsFn = $settingsMatch.Value
foreach ($forbiddenLocal in @('$cmbTheme.', '$lblVol.', '$lblUpdSt.', '$chkBoost.', '$chkStayTray.', '$chkNoSleep.', '$chkNotify.', '$chkSound.', '$chkAutoUpd.')) {
    if ($settingsFn.Contains($forbiddenLocal)) {
        throw "Initialize-SettingsSubPage still captures expired local variable inside event closure: $forbiddenLocal"
    }
}
$persistBig = New-MemoryDrawingIcon -Path $icoPathTest -Width 48 -Height 48
$persistSmall = New-MemoryDrawingIcon -Path $icoPathTest -Width 16 -Height 16
try {
    [GC]::Collect(); [GC]::WaitForPendingFinalizers(); [GC]::Collect()
    $persistInfoType = 'IcoTestProbe' + [guid]::NewGuid().ToString('N').Substring(0,8)
    Add-Type -TypeDefinition "using System; using System.Runtime.InteropServices; public static class $persistInfoType { [DllImport(`"user32.dll`")] public static extern bool GetIconInfo(IntPtr h, out ICONINFO i); [StructLayout(LayoutKind.Sequential)] public struct ICONINFO { public bool fIcon; public int x; public int y; public IntPtr hbmMask; public IntPtr hbmColor; } }"
    $ii1 = New-Object "$persistInfoType+ICONINFO"
    $ii2 = New-Object "$persistInfoType+ICONINFO"
    $okBig = (Invoke-Expression "[$persistInfoType]::GetIconInfo(`$persistBig.Handle, [ref]`$ii1)")
    $okSml = (Invoke-Expression "[$persistInfoType]::GetIconInfo(`$persistSmall.Handle, [ref]`$ii2)")
    if (-not $okBig -or -not $okSml) {
        throw "Persistent HICON handle became invalid after GC (big=$okBig small=$okSml)."
    }
} finally {
    if ($persistBig) { $persistBig.Dispose() }
    if ($persistSmall) { $persistSmall.Dispose() }
}

# 29. Verify v1.10.6 watermark cleaner, noise score, overlap crop/dedupe, opt-in figure cropping & rich inline-image PDF
if ($guiText -notmatch 'x:Name="ChkIncludeFigures"[^>]*IsChecked="False"') {
    throw "ChkIncludeFigures must be present and default to IsChecked=False (explicit opt-in)."
}
if ($guiText -notmatch 'RtbRichOut' -or $guiText -notmatch 'BtnEditorRich' -or $guiText -notmatch 'BtnInsertImage' -or $guiText -notmatch 'ExcludeFromCapture' -or $guiText -notmatch 'ie4uinit\.exe') {
    throw "MultiPageOCR.ps1 missing Rich View / Pill capture exclusion / Desktop icon cache refresh."
}
if (-not (Get-Command Invoke-VisionTextProofread -ErrorAction SilentlyContinue)) {
    throw "Invoke-VisionTextProofread missing from vision-ocr.ps1."
}
$noisySample = "1. Md&l Lis-I with Lis-II equdion of pa±ola Ct•ooæ the corred asswer bdow RüN iUTOk1ALS"
$noiseVal = Measure-OcrNoiseScore -Text $noisySample
if ($noiseVal -lt 0.25) {
    throw "Measure-OcrNoiseScore failed to flag heavily garbled exam sample (got $noiseVal)."
}
$cleanSample = "1. Match List-I with List-II. Choose the correct answer from the options given below."
if ((Measure-OcrNoiseScore -Text $cleanSample) -gt 0.05) {
    throw "Measure-OcrNoiseScore falsely flagged clean printed English."
}
$dedupedText = Remove-ConsecutivePageTextOverlap -PrevText "5. A bag contains 3 Red balls.`na 35/68 b. 7/38 c. 14/37 d. 34/43" -CurrText "a 35/68 b. 7/38 c. 14/37 d. 34/43`n6. Match List-I with List-II"
if ($dedupedText -match "35/68" -or $dedupedText -notmatch "6\. Match List-I") {
    throw "Remove-ConsecutivePageTextOverlap failed to trim duplicate line: $dedupedText"
}

$tmpV1106 = Join-Path ([System.IO.Path]::GetTempPath()) ("mlpocr-v1106-" + [guid]::NewGuid().ToString("N"))
try {
    New-Item -ItemType Directory -Path $tmpV1106 -Force | Out-Null
    # Test watermark whitening
    $wmBmp = New-Object System.Drawing.Bitmap(120, 60)
    $wg = [System.Drawing.Graphics]::FromImage($wmBmp)
    $wg.Clear([System.Drawing.Color]::FromArgb(218, 218, 218))
    $wg.FillRectangle([System.Drawing.Brushes]::Black, 10, 10, 20, 20)
    $wg.Dispose()
    $cleanBmp = ConvertTo-CleanOcrBitmap -Bitmap $wmBmp
    if ($cleanBmp.GetPixel(100, 30).R -lt 250 -or $cleanBmp.GetPixel(15, 15).R -gt 10) {
        throw "ConvertTo-CleanOcrBitmap did not whiten watermark / preserve black ink."
    }
    $cleanBmp.Dispose(); $wmBmp.Dispose()

    # Test vertical overlap detection & crop
    $fullCanvas = New-Object System.Drawing.Bitmap(240, 420)
    $fg = [System.Drawing.Graphics]::FromImage($fullCanvas)
    $fg.Clear([System.Drawing.Color]::White)
    $fnt = New-Object System.Drawing.Font("Arial", 14, [System.Drawing.FontStyle]::Bold)
    for ($ln = 0; $ln -lt 12; $ln++) {
        $fg.DrawString("Question line #$ln unique text $ln", $fnt, [System.Drawing.Brushes]::Black, 12, ($ln * 34 + 6))
    }
    $fnt.Dispose(); $fg.Dispose()
    $p1Bmp = $fullCanvas.Clone((New-Object System.Drawing.Rectangle(0, 0, 240, 260)), $fullCanvas.PixelFormat)
    $p2Bmp = $fullCanvas.Clone((New-Object System.Drawing.Rectangle(0, 160, 240, 260)), $fullCanvas.PixelFormat)
    $ovPx = Get-VerticalImageOverlapPx -PreviousBitmap $p1Bmp -CurrentBitmap $p2Bmp
    if ([Math]::Abs($ovPx - 100) -gt 4) {
        throw "Get-VerticalImageOverlapPx expected ~100px overlap, got $ovPx"
    }
    $croppedP2 = Crop-BitmapTopPx -Bitmap $p2Bmp -CropTopPx $ovPx
    if ($croppedP2.Height -ne (260 - $ovPx)) {
        throw "Crop-BitmapTopPx returned unexpected height: $($croppedP2.Height)"
    }
    $croppedP2.Dispose(); $p1Bmp.Dispose(); $p2Bmp.Dispose(); $fullCanvas.Dispose()

    # Test non-text figure detection & inline-image PDF embedding
    $diagBmp = New-Object System.Drawing.Bitmap(360, 280)
    $dg = [System.Drawing.Graphics]::FromImage($diagBmp)
    $dg.Clear([System.Drawing.Color]::White)
    $pen = New-Object System.Drawing.Pen([System.Drawing.Color]::Black, 3)
    $dg.DrawPolygon($pen, @([System.Drawing.Point]::new(80, 220), [System.Drawing.Point]::new(180, 60), [System.Drawing.Point]::new(280, 220)))
    $dg.DrawLine($pen, 130, 140, 230, 140)
    $pen.Dispose(); $dg.Dispose()
    $figRes = Invoke-AutoCropFiguresFromPage -Bitmap $diagBmp -Words @() -OutputDir $tmpV1106 -PageNumber 1 -RawText "Q7. Find number of triangles.`na. 36 b. 44"
    $diagBmp.Dispose()
    if ($figRes.FigurePaths.Count -lt 1 -or $figRes.Text -notmatch '\[\[FIGURE:') {
        throw "Invoke-AutoCropFiguresFromPage failed to crop drawn triangle diagram."
    }
    $richPdf = Join-Path $tmpV1106 "rich-with-figure.pdf"
    Export-EditedTextToPdf -Text $figRes.Text -OutputPath $richPdf -Title "Rich Diagram Test"
    $pdfAscii = [System.Text.Encoding]::ASCII.GetString([System.IO.File]::ReadAllBytes($richPdf))
    if ($pdfAscii -notmatch '/Subtype /Image' -or $pdfAscii -notmatch '/DCTDecode') {
        throw "Export-EditedTextToPdf did not embed inline JPEG figure XObject."
    }
} finally {
    if (Test-Path $tmpV1106) { Remove-Item $tmpV1106 -Recurse -Force -ErrorAction SilentlyContinue }
}

Set-PreventSleepState -Enabled $false

Write-Output "ALL MULTI-PAGE OCR TESTS PASSED"

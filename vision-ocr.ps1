$script:_CachedVisionModelsByKey = @{}
$script:_CachedVisionModelByKey = @{}
$script:_PreferredVisionKeyIndex = 0
$script:LastVisionKeyUsedIndex = 0
$script:LastVisionKeyCount = 0

function Split-VisionApiKeys {
    param([string]$RawKeys)
    if ([string]::IsNullOrWhiteSpace($RawKeys)) { return @() }
    $seen = New-Object 'System.Collections.Generic.HashSet[string]' ([System.StringComparer]::Ordinal)
    $list = New-Object 'System.Collections.Generic.List[string]'
    foreach ($part in ($RawKeys -split '[\r\n,;]+')) {
        $k = $part.Trim()
        if (-not [string]::IsNullOrWhiteSpace($k) -and $seen.Add($k)) {
            $list.Add($k)
        }
    }
    return [string[]]$list.ToArray()
}

function Test-IsVisionRetryableKeyError {
    param([string]$Message)
    if ([string]::IsNullOrWhiteSpace($Message)) { return $false }
    return ($Message -match '(?i)(429|403|401|RESOURCE_EXHAUSTED|quota|rate[\s_-]*limit|too many requests|API_KEY_INVALID|API key not valid|API key expired|PERMISSION_DENIED|suspended|billing|exceeded)')
}

function Get-GeminiVisionUrl {
    param(
        [Parameter(Mandatory)][string]$ApiKey,
        [string]$Model = "gemini-flash-lite-latest",
        [switch]$UseVertexExpress
    )
    $esc = [Uri]::EscapeDataString($ApiKey.Trim())
    $cleanModel = ($Model -replace '^models/', '').Trim()
    if ($UseVertexExpress) {
        return "https://aiplatform.googleapis.com/v1/publishers/google/models/${cleanModel}:generateContent?key=$esc"
    }
    return "https://generativelanguage.googleapis.com/v1beta/models/${cleanModel}:generateContent?key=$esc"
}

function Get-RankedGeminiModels {
    param([string[]]$AvailableModelIds)

    $excluded = '(-tts|-image|nano-banana|lyria|robotics|computer-use|deep-research|transcribe|antigravity|embedding|aqa|imagen|veo)'
    $scored = New-Object System.Collections.Generic.List[object]

    foreach ($rawId in $AvailableModelIds) {
        if ([string]::IsNullOrWhiteSpace($rawId)) { continue }
        $id = ($rawId -replace '^models/', '').Trim().ToLowerInvariant()
        if ($id -match $excluded) { continue }
        if ($id -notmatch '^(gemini|gemma)') { continue }

        $verScore = 0
        if ($id -match '(\d+)(?:\.(\d+))?') {
            $maj = [int]$Matches[1]
            $min = if ($Matches[2]) { [int]$Matches[2] } else { 0 }
            $verScore = ($maj * 100) + $min
        }

        $score = 0
        if ($id -eq 'gemini-flash-lite-latest') { $score = 1000000 }
        elseif ($id -eq 'gemini-flash-latest') { $score = 990000 }
        elseif ($id -match '^gemini-.*flash-lite' -and $id -notmatch 'preview|omni') { $score = 800000 + ($verScore * 20) + 5 }
        elseif ($id -match '^gemini-.*flash' -and $id -notmatch 'preview|omni') { $score = 800000 + ($verScore * 20) }
        elseif ($id -match '^gemini-.*flash' -and $id -notmatch 'omni') { $score = 600000 + ($verScore * 20) }
        elseif ($id -eq 'gemini-pro-latest') { $score = 550000 }
        elseif ($id -match '^gemini-.*pro' -and $id -notmatch 'preview') { $score = 500000 + ($verScore * 20) }
        elseif ($id -match '^gemini-') { $score = 400000 + ($verScore * 20) }
        elseif ($id -match '^gemma-') { $score = 200000 + ($verScore * 20) }

        if ($score -gt 0) {
            $scored.Add([PSCustomObject]@{ Id = $id; Score = $score })
        }
    }

    $ordered = @($scored | Sort-Object @{ Expression = 'Score'; Descending = $true }, @{ Expression = 'Id'; Descending = $false } | ForEach-Object { $_.Id } | Select-Object -Unique)
    foreach ($fb in @('gemini-flash-lite-latest', 'gemini-flash-latest', 'gemini-3.5-flash-lite', 'gemini-pro-latest')) {
        if ($ordered -notcontains $fb) { $ordered += $fb }
    }
    return ,([string[]]($ordered | Select-Object -First 8))
}

function Resolve-GeminiCandidateModels {
    param([Parameter(Mandatory)][string]$ApiKey)
    $trimmed = $ApiKey.Trim()
    if ($script:_CachedVisionModelsByKey.ContainsKey($trimmed)) {
        $cachedList = @($script:_CachedVisionModelsByKey[$trimmed])
        if ($cachedList.Count -gt 0) {
            $list = New-Object System.Collections.Generic.List[string]
            $bestModel = if ($script:_CachedVisionModelByKey.ContainsKey($trimmed)) { [string]$script:_CachedVisionModelByKey[$trimmed] } else { "" }
            if (-not [string]::IsNullOrWhiteSpace($bestModel)) {
                $list.Add($bestModel)
            }
            foreach ($m in $cachedList) {
                if (-not $list.Contains($m)) { $list.Add($m) }
            }
            return ,([string[]]$list.ToArray())
        }
    }

    $discovered = @()
    try {
        [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
        $listUrl = "https://generativelanguage.googleapis.com/v1beta/models?key=$([Uri]::EscapeDataString($trimmed))"
        $resp = Invoke-RestMethod -Uri $listUrl -Method Get -TimeoutSec 8
        if ($resp -and $resp.models) {
            $discovered = @($resp.models | Where-Object { $_.supportedGenerationMethods -contains "generateContent" } | ForEach-Object { [string]$_.name })
        }
    } catch {}

    $ranked = Get-RankedGeminiModels -AvailableModelIds $discovered
    $script:_CachedVisionModelsByKey[$trimmed] = $ranked
    $script:_CachedVisionModelByKey[$trimmed] = ""
    return ,([string[]]$ranked)
}

function Read-HttpErrorMessage {
    param($Exception)
    try {
        if ($Exception.Response) {
            $sr = New-Object System.IO.StreamReader($Exception.Response.GetResponseStream())
            try {
                $raw = $sr.ReadToEnd()
                if (-not [string]::IsNullOrWhiteSpace($raw)) {
                    $j = $raw | ConvertFrom-Json
                    if ($j.error -and $j.error.message) { return [string]$j.error.message }
                    return $raw.Substring(0, [Math]::Min(240, $raw.Length))
                }
            } finally { $sr.Dispose() }
        }
    } catch {}
    return [string]$Exception.Message
}

function Get-GeminiResponseText {
    param($Resp)
    try {
        $parts = $Resp.candidates[0].content.parts
        if ($parts) {
            $chunks = @()
            foreach ($p in $parts) {
                if ($p.thought -eq $true) { continue }
                if (-not [string]::IsNullOrEmpty($p.text)) {
                    $chunks += [string]$p.text
                }
            }
            if ($chunks.Count -gt 0) {
                return ($chunks -join "").Trim()
            }
        }
    } catch {}
    return ([string]$Resp.candidates[0].content.parts[0].text).Trim()
}

function Get-VisionOcrPrompt {
    param(
        [string]$MathFormat = "unicode",
        [string]$SourceLanguage = "Auto",
        [string]$TranslateTo = "Off"
    )
    $langHint = if (-not [string]::IsNullOrWhiteSpace($SourceLanguage) -and $SourceLanguage -ne "Auto") {
        " The primary language/script in the image is $SourceLanguage — recognize its characters accurately."
    } else { "" }
    $transHint = if (-not [string]::IsNullOrWhiteSpace($TranslateTo) -and $TranslateTo -ne "Off") {
        " After reading, TRANSLATE the entire extracted text naturally and accurately into $TranslateTo, preserving headings, bullet points, table columns, and math symbols/equations cleanly. Output ONLY the $TranslateTo translation."
    } else { "" }

    if ($MathFormat -eq "latex") {
        return ('Start from the VERY FIRST line at the top edge of the image (including greetings, titles, and short headers) and transcribe EVERY line, heading, numbered item, branch, and handwritten label completely from top to bottom. Include cursive and handwritten notes verbatim, preserving line breaks and MCQ options cleanly. Format ONLY genuine mathematical expressions, powers, fractions, roots, integrals, and matrices using clean standard LaTeX ($...$ inline and $$...$$ for display equations/matrices with \begin{bmatrix}...\end{bmatrix}, \frac{...}{...}, \pm, etc.). Never convert smileys, doodles, or plain text into LaTeX commands — use plain Unicode (like ☺) for smileys. Do not skip the top line, stop early, summarize, or omit lines. Output ONLY the transcribed text with no commentary or markdown code fences.' + $langHint + $transHint)
    }
    if ($MathFormat -eq "table") {
        return ('Transcribe EVERY line, heading, and table in this image completely from top to bottom. Represent EVERY table, marksheet, schedule, invoice, or multi-column grid as clean GitHub-Flavored Markdown tables using | Column 1 | Column 2 | rows with a | --- | --- | separator line and one row per line. Preserve empty cells as | | cleanly and keep original Unicode text (English, Hindi, Tamil, currency/math symbols). Output ONLY the transcribed text and Markdown tables with no commentary or markdown code fences.' + $langHint + $transHint)
    }
    if ($MathFormat -eq "markdown") {
        return ('Transcribe EVERY line, heading, list, table, code snippet, and equation in this image completely from top to bottom as clean Notion/Obsidian-ready Markdown. Use # / ## headings for titles and section headers, - or 1. for bullet/numbered lists, fenced ``` code blocks for code, | Column 1 | Column 2 | GitHub-Flavored Markdown tables for any tables, and standard $...$ inline / $$...$$ display LaTeX for mathematical equations and matrices. Preserve original script/language (English, Hindi, Tamil, etc.) verbatim unless translating. Output ONLY the Markdown note itself with no conversational preamble and no outer ```markdown wrapper.' + $langHint + $transHint)
    }
    return ('Start from the VERY FIRST line at the top edge of the image (including greetings, titles, and short headers) and transcribe EVERY line, heading, numbered item, branch, and handwritten label completely from top to bottom. Include cursive and handwritten notes verbatim. Preserve line breaks and list numbers. NEVER use LaTeX syntax, $ dollar signs, \begin{bmatrix}, \frac, or backslash commands — output ONLY pure plain Unicode text (e.g., write x², -36, |A|, ±, √, ∫, ∑, ≤, ≥, ≠, ÷, ×). For matrices and determinants, draw aligned multi-line Unicode box brackets (⎡ ... ⎤ / ⎢ ... ⎥ / ⎣ ... ⎦, or | ... | for determinants) with each row on its own line. Do not skip the top line, stop early, summarize, or omit lines. Output ONLY the transcribed text with no commentary or markdown code fences.' + $langHint + $transHint)
}

function Convert-LatexMathToUnicode {
    param([string]$Text)
    if ([string]::IsNullOrWhiteSpace($Text)) { return "" }
    $s = $Text

    $formatInlineTokens = {
        param([string]$expr)
        $r = $expr
        $r = [regex]::Replace($r, '\\frac\{([A-Za-z0-9]+)\}\{([A-Za-z0-9]+)\}', '$1/$2')
        $r = [regex]::Replace($r, '\\frac\{([^{}]+)\}\{([^{}]+)\}', '($1)/($2)')
        $r = [regex]::Replace($r, '\\sqrt\{([^{}]+)\}', ([char]0x221A + '($1)'))
        $r = $r -replace '\\pm\b', [char]0x00B1
        $r = $r -replace '\\mp\b', [char]0x2213
        $r = $r -replace '\\times\b', [char]0x00D7
        $r = $r -replace '\\div\b', [char]0x00F7
        $r = $r -replace '\\cdot\b', [char]0x00B7
        $r = $r -replace '\\leq?\b', [char]0x2264
        $r = $r -replace '\\geq?\b', [char]0x2265
        $r = $r -replace '\\neq?\b', [char]0x2260
        $r = $r -replace '\\approx\b', [char]0x2248
        $r = $r -replace '\\rightarrow\b|\\to\b', [char]0x2192
        $r = $r -replace '\\Rightarrow\b', [char]0x21D2
        $r = $r -replace '\\infty\b', [char]0x221E
        $r = $r -replace '\\int\b', [char]0x222B
        $r = $r -replace '\\sum\b', [char]0x2211
        $r = $r -replace '\\prod\b', [char]0x220F
        $r = $r -replace '\\pi\b', [char]0x03C0
        $r = $r -replace '\\theta\b', [char]0x03B8
        $r = $r -replace '\\alpha\b', [char]0x03B1
        $r = $r -replace '\\beta\b', [char]0x03B2
        $r = $r -replace '\\Delta\b', [char]0x0394
        $r = $r -replace '\^\{-1\}', ([string][char]0x207B + [char]0x00B9)
        $r = $r -replace '\^\{?0\}?', [char]0x2070
        $r = $r -replace '\^\{?1\}?', [char]0x00B9
        $r = $r -replace '\^\{?2\}?', [char]0x00B2
        $r = $r -replace '\^\{?3\}?', [char]0x00B3
        $r = $r -replace '_\{?0\}?', [char]0x2080
        $r = $r -replace '_\{?1\}?', [char]0x2081
        $r = $r -replace '_\{?2\}?', [char]0x2082
        $r = $r -replace '_\{?3\}?', [char]0x2083
        return $r
    }

    # 1. Strip balanced $ / $$ math wrappers first so $A = \begin{bmatrix}...\end{bmatrix}$ won't leave orphaned $
    $s = [regex]::Replace($s, '(?s)\$\$([^$]{1,1200}?)\$\$', '$1')
    $s = [regex]::Replace($s, '\$([^$\r\n]{1,300}?)\$', '$1')
    $s = [regex]::Replace($s, '(?s)\$([^$]{1,600}?\\end\{[^}]+\}[^$\r\n]*)\$', '$1')

    # 2. Expand \begin{bmatrix|pmatrix|vmatrix} blocks into aligned multi-line Unicode matrices
    $matPattern = '(?s)\\begin\{(bmatrix|pmatrix|vmatrix|Bmatrix|matrix)\}(.*?)\\end\{\1\}'
    while ($s -match $matPattern) {
        $m = [regex]::Match($s, $matPattern)
        $kind = $m.Groups[1].Value
        $body = $m.Groups[2].Value
        $rawRows = @($body -split '\\\\' | ForEach-Object { $_.Trim() } | Where-Object { $_ -ne '' })
        $parsedRows = New-Object System.Collections.Generic.List[string[]]
        $colCount = 0
        foreach ($rr in $rawRows) {
            $cells = @($rr -split '&' | ForEach-Object { (& $formatInlineTokens $_.Trim()).Trim() })
            if ($cells.Count -gt $colCount) { $colCount = $cells.Count }
            $parsedRows.Add([string[]]$cells)
        }
        $widths = New-Object int[] $colCount
        foreach ($cells in $parsedRows) {
            for ($c = 0; $c -lt $cells.Count; $c++) {
                if ($cells[$c].Length -gt $widths[$c]) { $widths[$c] = $cells[$c].Length }
            }
        }
        $lineStart = $s.LastIndexOf("`n", [Math]::Max(0, $m.Index - 1))
        $colOffset = if ($lineStart -ge 0) { $m.Index - $lineStart - 1 } else { $m.Index }
        $indent = ' ' * [Math]::Max(0, [Math]::Min(24, $colOffset))

        $renderedLines = New-Object System.Collections.Generic.List[string]
        $rowTotal = $parsedRows.Count
        for ($r = 0; $r -lt $rowTotal; $r++) {
            $cells = $parsedRows[$r]
            $padded = @()
            for ($c = 0; $c -lt $colCount; $c++) {
                $val = if ($c -lt $cells.Count) { $cells[$c] } else { '' }
                $padded += $val.PadLeft($widths[$c])
            }
            $inner = $padded -join '  '
            $lBracket = '['; $rBracket = ']'
            if ($kind -eq 'vmatrix') { $lBracket = '|'; $rBracket = '|' }
            elseif ($kind -eq 'pmatrix') {
                if ($rowTotal -eq 1) { $lBracket = '('; $rBracket = ')' }
                elseif ($r -eq 0) { $lBracket = [string][char]0x239B; $rBracket = [string][char]0x239E }
                elseif ($r -eq ($rowTotal - 1)) { $lBracket = [string][char]0x239D; $rBracket = [string][char]0x23A0 }
                else { $lBracket = [string][char]0x239C; $rBracket = [string][char]0x239F }
            } elseif ($rowTotal -gt 1) {
                if ($r -eq 0) { $lBracket = [string][char]0x23A1; $rBracket = [string][char]0x23A4 }
                elseif ($r -eq ($rowTotal - 1)) { $lBracket = [string][char]0x23A3; $rBracket = [string][char]0x23A6 }
                else { $lBracket = [string][char]0x23A2; $rBracket = [string][char]0x23A5 }
            }
            $prefix = if ($r -eq 0) { '' } else { $indent }
            $renderedLines.Add("$prefix$lBracket $inner $rBracket")
        }
        $rep = ($renderedLines -join "`n")
        $s = $s.Substring(0, $m.Index) + $rep + $s.Substring($m.Index + $m.Length)
    }

    $s = & $formatInlineTokens $s
    return $s.Trim()
}

# Optional AI Vision OCR helper (Google Gemini or Local Ollama / OpenAI-compatible)
function Invoke-VisionOcrOnBitmap {
    param(
        [Parameter(Mandatory)][System.Drawing.Bitmap]$Bitmap,
        [string]$Provider = "Gemini",
        [string]$ApiKey = "",
        [string[]]$ApiKeys = @(),
        [int]$StartKeyIndex = -1,
        [string]$CustomEndpoint = "http://localhost:11434/v1/chat/completions",
        [string]$CustomModel = "llama3.2-vision",
        [string]$MathFormat = "unicode",
        [string]$SourceLanguage = "Auto",
        [string]$TranslateTo = "Off",
        [int]$MaxImageSide = 1600
    )
    $w = $Bitmap.Width
    $h = $Bitmap.Height
    $maxSide = [Math]::Max(800, $MaxImageSide)
    $scale = if ([Math]::Max($w, $h) -gt $maxSide) { $maxSide / [double][Math]::Max($w, $h) } else { 1.0 }
    $tw = [Math]::Max(1, [int]($w * $scale))
    $th = [Math]::Max(1, [int]($h * $scale))

    $target = $Bitmap
    $resized = $null
    if ($scale -lt 0.999) {
        $resized = New-Object System.Drawing.Bitmap($tw, $th)
        $g = [System.Drawing.Graphics]::FromImage($resized)
        try {
            $g.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
            $g.DrawImage($Bitmap, 0, 0, $tw, $th)
        } finally { $g.Dispose() }
        $target = $resized
    }

    $ms = New-Object System.IO.MemoryStream
    try {
        $jpgCodec = [System.Drawing.Imaging.ImageCodecInfo]::GetImageEncoders() | Where-Object { $_.MimeType -eq 'image/jpeg' } | Select-Object -First 1
        if ($jpgCodec) {
            $encParams = New-Object System.Drawing.Imaging.EncoderParameters(1)
            $encParams.Param[0] = New-Object System.Drawing.Imaging.EncoderParameter([System.Drawing.Imaging.Encoder]::Quality, 88L)
            try {
                $target.Save($ms, $jpgCodec, $encParams)
            } finally {
                $encParams.Dispose()
            }
        } else {
            $target.Save($ms, [System.Drawing.Imaging.ImageFormat]::Jpeg)
        }
        $b64 = [Convert]::ToBase64String($ms.ToArray())
    } finally {
        $ms.Dispose()
        if ($resized) { $resized.Dispose() }
    }

    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
    $prompt = Get-VisionOcrPrompt -MathFormat $MathFormat -SourceLanguage $SourceLanguage -TranslateTo $TranslateTo

    $keyPool = New-Object 'System.Collections.Generic.List[string]'
    if ($ApiKeys -and $ApiKeys.Count -gt 0) {
        foreach ($item in $ApiKeys) {
            foreach ($k in (Split-VisionApiKeys -RawKeys $item)) {
                if (-not $keyPool.Contains($k)) { $keyPool.Add($k) }
            }
        }
    }
    foreach ($k in (Split-VisionApiKeys -RawKeys $ApiKey)) {
        if (-not $keyPool.Contains($k)) { $keyPool.Add($k) }
    }
    $script:LastVisionKeyCount = $keyPool.Count

    if ($Provider -eq "Gemini") {
        if ($keyPool.Count -eq 0) {
            throw "Enter your free Google AI Studio or Vertex Express Gemini API key first."
        }
        $body = @{
            contents = @(@{
                parts = @(
                    @{ text = $prompt },
                    @{ inline_data = @{ mime_type = "image/jpeg"; data = $b64 } }
                )
            })
            generationConfig = @{
                temperature = 0.1
                maxOutputTokens = 8192
            }
        } | ConvertTo-Json -Depth 8 -Compress

        $startIdx = if ($StartKeyIndex -ge 0) { $StartKeyIndex % $keyPool.Count } else { $script:_PreferredVisionKeyIndex % $keyPool.Count }
        $lastErr = ""
        $lastModelsTried = @()

        for ($offset = 0; $offset -lt $keyPool.Count; $offset++) {
            $kIdx = ($startIdx + $offset) % $keyPool.Count
            $currentKey = $keyPool[$kIdx]
            $models = Resolve-GeminiCandidateModels -ApiKey $currentKey
            $lastModelsTried = $models
            $keyBlocked = $false

            foreach ($m in $models) {
                $url = Get-GeminiVisionUrl -ApiKey $currentKey -Model $m
                try {
                    $resp = Invoke-RestMethod -Uri $url -Method Post -ContentType "application/json" -Body $body -TimeoutSec 28
                    $script:_CachedVisionModelByKey[$currentKey] = $m
                    $script:_PreferredVisionKeyIndex = $kIdx
                    $script:LastVisionKeyUsedIndex = $kIdx
                    $rawText = Get-GeminiResponseText -Resp $resp
                    if ($MathFormat -eq "markdown") { return (Convert-TextToMarkdownNote -Text $rawText) }
                    if ($MathFormat -ne "latex") { return (Convert-LatexMathToUnicode -Text $rawText) }
                    return $rawText
                } catch {
                    $lastErr = Read-HttpErrorMessage -Exception $_.Exception
                    if ($script:_CachedVisionModelByKey.ContainsKey($currentKey) -and $m -eq $script:_CachedVisionModelByKey[$currentKey]) {
                        $script:_CachedVisionModelByKey[$currentKey] = ""
                    }
                    # If this key hit rate limit/quota or auth rejection and we have other keys, fail over immediately to next key!
                    if (($keyPool.Count - $offset) -gt 1 -and (Test-IsVisionRetryableKeyError -Message $lastErr)) {
                        $keyBlocked = $true
                        break
                    }
                }
            }

            if (-not $keyBlocked -and $currentKey.Trim().StartsWith("AQ.")) {
                foreach ($vm in @("gemini-flash-lite-latest", "gemini-flash-latest", "gemini-2.5-flash")) {
                    try {
                        $vUrl = Get-GeminiVisionUrl -ApiKey $currentKey -Model $vm -UseVertexExpress
                        $resp = Invoke-RestMethod -Uri $vUrl -Method Post -ContentType "application/json" -Body $body -TimeoutSec 28
                        $script:_PreferredVisionKeyIndex = $kIdx
                        $script:LastVisionKeyUsedIndex = $kIdx
                        $rawText = Get-GeminiResponseText -Resp $resp
                        if ($MathFormat -eq "markdown") { return (Convert-TextToMarkdownNote -Text $rawText) }
                        if ($MathFormat -ne "latex") { return (Convert-LatexMathToUnicode -Text $rawText) }
                        return $rawText
                    } catch {
                        $lastErr = Read-HttpErrorMessage -Exception $_.Exception
                        if (($keyPool.Count - $offset) -gt 1 -and (Test-IsVisionRetryableKeyError -Message $lastErr)) {
                            break
                        }
                    }
                }
            }
        }
        $keySummary = if ($keyPool.Count -gt 1) { "$($keyPool.Count) API keys + failover " } else { "" }
        throw "Gemini API failed across ${keySummary}models ($($lastModelsTried -join ', ')): $lastErr"
    }

    $ep = if ([string]::IsNullOrWhiteSpace($CustomEndpoint)) { "http://localhost:11434/v1/chat/completions" } else { $CustomEndpoint.Trim() }
    $mdl = if ([string]::IsNullOrWhiteSpace($CustomModel)) { "llama3.2-vision" } else { $CustomModel.Trim() }
    $body = @{
        model = $mdl
        messages = @(@{
            role = "user"
            content = @(
                @{ type = "text"; text = $prompt },
                @{ type = "image_url"; image_url = @{ url = "data:image/jpeg;base64,$b64" } }
            )
        })
    } | ConvertTo-Json -Depth 8 -Compress

    $attempts = if ($keyPool.Count -gt 0) { $keyPool.Count } else { 1 }
    $startIdx = if ($keyPool.Count -gt 0) { (if ($StartKeyIndex -ge 0) { $StartKeyIndex } else { $script:_PreferredVisionKeyIndex }) % $keyPool.Count } else { 0 }
    $lastCustomErr = ""
    for ($offset = 0; $offset -lt $attempts; $offset++) {
        $headers = @{ "Content-Type" = "application/json" }
        $kIdx = if ($keyPool.Count -gt 0) { ($startIdx + $offset) % $keyPool.Count } else { 0 }
        if ($keyPool.Count -gt 0 -and -not [string]::IsNullOrWhiteSpace($keyPool[$kIdx])) {
            $headers["Authorization"] = "Bearer $($keyPool[$kIdx].Trim())"
        }
        try {
            $resp = Invoke-RestMethod -Uri $ep -Method Post -Headers $headers -Body $body -TimeoutSec 60
            $script:LastVisionKeyUsedIndex = $kIdx
            if ($keyPool.Count -gt 0) { $script:_PreferredVisionKeyIndex = $kIdx }
            $rawText = ([string]$resp.choices[0].message.content).Trim()
            if ($MathFormat -eq "markdown") { return (Convert-TextToMarkdownNote -Text $rawText) }
            if ($MathFormat -ne "latex") { return (Convert-LatexMathToUnicode -Text $rawText) }
            return $rawText
        } catch {
            $lastCustomErr = Read-HttpErrorMessage -Exception $_.Exception
            if (($attempts - $offset) -le 1 -or -not (Test-IsVisionRetryableKeyError -Message $lastCustomErr)) {
                throw "Vision API failed: $lastCustomErr"
            }
        }
    }
    throw "Vision API failed: $lastCustomErr"
}

function Invoke-VisionTextProofread {
    param(
        [Parameter(Mandatory)][string[]]$PageTexts,
        [string]$Provider = "Gemini",
        [string]$ApiKey = "",
        [string[]]$ApiKeys = @(),
        [string]$CustomEndpoint = "",
        [string]$CustomModel = ""
    )
    if (-not $PageTexts -or $PageTexts.Count -eq 0) { return ,([string[]]@()) }
    $keyPool = New-Object 'System.Collections.Generic.List[string]'
    if ($ApiKeys -and $ApiKeys.Count -gt 0) {
        foreach ($item in $ApiKeys) {
            foreach ($k in (Split-VisionApiKeys -RawKeys $item)) {
                if (-not $keyPool.Contains($k)) { $keyPool.Add($k) }
            }
        }
    }
    foreach ($k in (Split-VisionApiKeys -RawKeys $ApiKey)) {
        if (-not $keyPool.Contains($k)) { $keyPool.Add($k) }
    }
    if ($Provider -eq "Gemini" -and $keyPool.Count -eq 0) {
        return ,([string[]]$PageTexts)
    }

    $sbIn = New-Object System.Text.StringBuilder
    for ($i = 0; $i -lt $PageTexts.Count; $i++) {
        $null = $sbIn.AppendLine("<<<PAGE_$($i + 1)>>>")
        $null = $sbIn.AppendLine([string]$PageTexts[$i])
        $null = $sbIn.AppendLine("<<<END_PAGE_$($i + 1)>>>")
    }
    $proofPrompt = "Fix obvious OCR typos, garbled symbols, broken word spacing, and remove stray diagonal watermark text fragments in the pages below. Preserve every question number, option label, math formula, and any [[FIGURE:...]] marker verbatim. Do NOT add commentary or answers. Return strictly the same <<<PAGE_n>>> ... <<<END_PAGE_n>>> blocks:`n`n" + $sbIn.ToString()

    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
    $rawOut = ""
    if ($Provider -eq "Gemini") {
        $body = @{
            contents = @(@{ parts = @( @{ text = $proofPrompt } ) })
            generationConfig = @{ temperature = 0.05; maxOutputTokens = 8192 }
        } | ConvertTo-Json -Depth 6 -Compress
        $startIdx = $script:_PreferredVisionKeyIndex % $keyPool.Count
        $lastErr = ""
        $ok = $false
        for ($offset = 0; $offset -lt $keyPool.Count; $offset++) {
            $kIdx = ($startIdx + $offset) % $keyPool.Count
            $currentKey = $keyPool[$kIdx]
            $models = Resolve-GeminiCandidateModels -ApiKey $currentKey
            foreach ($m in $models) {
                $url = Get-GeminiVisionUrl -ApiKey $currentKey -Model $m
                try {
                    $resp = Invoke-RestMethod -Uri $url -Method Post -ContentType "application/json" -Body $body -TimeoutSec 30
                    $script:_CachedVisionModelByKey[$currentKey] = $m
                    $script:_PreferredVisionKeyIndex = $kIdx
                    $script:LastVisionKeyUsedIndex = $kIdx
                    $rawOut = Get-GeminiResponseText -Resp $resp
                    $ok = $true
                    break
                } catch {
                    $lastErr = Read-HttpErrorMessage -Exception $_.Exception
                    if (($keyPool.Count - $offset) -gt 1 -and (Test-IsVisionRetryableKeyError -Message $lastErr)) { break }
                }
            }
            if ($ok) { break }
        }
        if (-not $ok) { return ,([string[]]$PageTexts) }
    } else {
        $ep = if ([string]::IsNullOrWhiteSpace($CustomEndpoint)) { "http://localhost:11434/v1/chat/completions" } else { $CustomEndpoint.Trim() }
        $mdl = if ([string]::IsNullOrWhiteSpace($CustomModel)) { "llama3.2-vision" } else { $CustomModel.Trim() }
        $body = @{
            model = $mdl
            messages = @(@{ role = "user"; content = $proofPrompt })
        } | ConvertTo-Json -Depth 6 -Compress
        $headers = @{ "Content-Type" = "application/json" }
        if ($keyPool.Count -gt 0 -and -not [string]::IsNullOrWhiteSpace($keyPool[0])) {
            $headers["Authorization"] = "Bearer $($keyPool[0].Trim())"
        }
        try {
            $resp = Invoke-RestMethod -Uri $ep -Method Post -Headers $headers -Body $body -TimeoutSec 45
            $rawOut = ([string]$resp.choices[0].message.content).Trim()
        } catch {
            return ,([string[]]$PageTexts)
        }
    }

    if ([string]::IsNullOrWhiteSpace($rawOut)) { return ,([string[]]$PageTexts) }
    $outArr = New-Object string[] $PageTexts.Count
    for ($i = 0; $i -lt $PageTexts.Count; $i++) {
        $pat = "(?s)<<<PAGE_$($i + 1)>>>\s*(.*?)\s*<<<END_PAGE_$($i + 1)>>>"
        $mm = [regex]::Match($rawOut, $pat)
        if ($mm.Success -and -not [string]::IsNullOrWhiteSpace($mm.Groups[1].Value)) {
            $outArr[$i] = $mm.Groups[1].Value.Trim()
        } else {
            $outArr[$i] = [string]$PageTexts[$i]
        }
    }
    return ,$outArr
}

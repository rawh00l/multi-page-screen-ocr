$script:_CachedVisionKey = ""
$script:_CachedVisionModel = ""
$script:_CachedVisionModelsList = @()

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
    if ($script:_CachedVisionKey -eq $trimmed -and $script:_CachedVisionModelsList.Count -gt 0) {
        $list = New-Object System.Collections.Generic.List[string]
        if (-not [string]::IsNullOrWhiteSpace($script:_CachedVisionModel)) {
            $list.Add($script:_CachedVisionModel)
        }
        foreach ($m in $script:_CachedVisionModelsList) {
            if (-not $list.Contains($m)) { $list.Add($m) }
        }
        return ,([string[]]$list.ToArray())
    }

    $discovered = @()
    try {
        [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
        $listUrl = "https://generativelanguage.googleapis.com/v1beta/models?key=$([Uri]::EscapeDataString($trimmed))"
        $resp = Invoke-RestMethod -Uri $listUrl -Method Get -TimeoutSec 10
        if ($resp -and $resp.models) {
            $discovered = @($resp.models | Where-Object { $_.supportedGenerationMethods -contains "generateContent" } | ForEach-Object { [string]$_.name })
        }
    } catch {}

    $ranked = Get-RankedGeminiModels -AvailableModelIds $discovered
    $script:_CachedVisionKey = $trimmed
    $script:_CachedVisionModelsList = $ranked
    $script:_CachedVisionModel = ""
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
    param([string]$MathFormat = "unicode")
    if ($MathFormat -eq "latex") {
        return 'Transcribe EVERY line, heading, numbered item, branch, and handwritten label in this image completely from top to bottom. Include cursive and handwritten notes verbatim, preserving line breaks and MCQ options cleanly. Format ALL mathematical expressions, powers, fractions, roots, integrals, and matrices using clean standard LaTeX ($...$ inline and $$...$$ for display equations/matrices with \begin{bmatrix}...\end{bmatrix}, \frac{...}{...}, \pm, etc.) so it can be pasted directly into Microsoft Word, Notion, or Overleaf. Do not stop early, summarize, or omit lines. Output ONLY the transcribed text with no commentary or markdown code fences.'
    }
    return 'Transcribe EVERY line, heading, numbered item, branch, and handwritten label in this image completely from top to bottom. Include cursive and handwritten notes verbatim. Preserve line breaks and list numbers. For mathematical expressions, use crisp Unicode symbols and superscripts/subscripts (e.g., x², x₁, ±, √, ∫, ∑, ≤, ≥, ≠, ÷, ×, →, θ, π); for matrices and determinants, align rows cleanly using Unicode box brackets (⎡ ... ⎤, ⎢ ... ⎥, ⎣ ... ⎦) or parentheses/bars so the 2D layout matches the image. Do not stop early, summarize, or omit lines. Output ONLY the transcribed text with no commentary or markdown code fences.'
}

# Optional AI Vision OCR helper (Google Gemini or Local Ollama / OpenAI-compatible)
function Invoke-VisionOcrOnBitmap {
    param(
        [Parameter(Mandatory)][System.Drawing.Bitmap]$Bitmap,
        [string]$Provider = "Gemini",
        [string]$ApiKey = "",
        [string]$CustomEndpoint = "http://localhost:11434/v1/chat/completions",
        [string]$CustomModel = "llama3.2-vision",
        [string]$MathFormat = "unicode"
    )
    $w = $Bitmap.Width
    $h = $Bitmap.Height
    $maxSide = 2048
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
        $target.Save($ms, [System.Drawing.Imaging.ImageFormat]::Jpeg)
        $b64 = [Convert]::ToBase64String($ms.ToArray())
    } finally {
        $ms.Dispose()
        if ($resized) { $resized.Dispose() }
    }

    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
    $prompt = Get-VisionOcrPrompt -MathFormat $MathFormat

    if ($Provider -eq "Gemini") {
        if ([string]::IsNullOrWhiteSpace($ApiKey)) {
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

        $models = Resolve-GeminiCandidateModels -ApiKey $ApiKey
        $lastErr = $null
        $triedVertex = $false
        foreach ($m in $models) {
            $url = Get-GeminiVisionUrl -ApiKey $ApiKey -Model $m
            try {
                $resp = Invoke-RestMethod -Uri $url -Method Post -ContentType "application/json" -Body $body -TimeoutSec 28
                $script:_CachedVisionModel = $m
                return (Get-GeminiResponseText -Resp $resp)
            } catch {
                $lastErr = Read-HttpErrorMessage -Exception $_.Exception
                if ($m -eq $script:_CachedVisionModel) { $script:_CachedVisionModel = "" }
            }
        }
        if ($ApiKey.Trim().StartsWith("AQ.") -and -not $triedVertex) {
            foreach ($vm in @("gemini-flash-lite-latest", "gemini-flash-latest", "gemini-2.5-flash")) {
                try {
                    $vUrl = Get-GeminiVisionUrl -ApiKey $ApiKey -Model $vm -UseVertexExpress
                    $resp = Invoke-RestMethod -Uri $vUrl -Method Post -ContentType "application/json" -Body $body -TimeoutSec 28
                    return (Get-GeminiResponseText -Resp $resp)
                } catch {
                    $lastErr = Read-HttpErrorMessage -Exception $_.Exception
                }
            }
        }
        throw "Gemini API failed across live models ($($models -join ', ')): $lastErr"
    }

    $ep = if ([string]::IsNullOrWhiteSpace($CustomEndpoint)) { "http://localhost:11434/v1/chat/completions" } else { $CustomEndpoint.Trim() }
    $mdl = if ([string]::IsNullOrWhiteSpace($CustomModel)) { "llama3.2-vision" } else { $CustomModel.Trim() }
    $headers = @{ "Content-Type" = "application/json" }
    if (-not [string]::IsNullOrWhiteSpace($ApiKey)) { $headers["Authorization"] = "Bearer $($ApiKey.Trim())" }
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
    try {
        $resp = Invoke-RestMethod -Uri $ep -Method Post -Headers $headers -Body $body -TimeoutSec 60
        return ([string]$resp.choices[0].message.content).Trim()
    } catch {
        throw "Vision API failed: $(Read-HttpErrorMessage -Exception $_.Exception)"
    }
}

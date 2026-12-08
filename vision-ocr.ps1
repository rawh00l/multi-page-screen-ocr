function Get-GeminiVisionUrl {
    param(
        [Parameter(Mandatory)][string]$ApiKey,
        [string]$Model = "gemini-3.5-flash-lite",
        [switch]$UseVertexExpress
    )
    $esc = [Uri]::EscapeDataString($ApiKey.Trim())
    if ($UseVertexExpress) {
        return "https://aiplatform.googleapis.com/v1/publishers/google/models/${Model}:generateContent?key=$esc"
    }
    return "https://generativelanguage.googleapis.com/v1beta/models/${Model}:generateContent?key=$esc"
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

# Optional AI Vision OCR helper (Google Gemini or Local Ollama / OpenAI-compatible)
function Invoke-VisionOcrOnBitmap {
    param(
        [Parameter(Mandatory)][System.Drawing.Bitmap]$Bitmap,
        [string]$Provider = "Gemini",
        [string]$ApiKey = "",
        [string]$CustomEndpoint = "http://localhost:11434/v1/chat/completions",
        [string]$CustomModel = "llama3.2-vision"
    )
    $w = $Bitmap.Width
    $h = $Bitmap.Height
    $maxSide = 1600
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
    $prompt = "Transcribe all text in this image verbatim, including cursive and handwritten notes. Preserve line breaks. Output ONLY the extracted text with no commentary or markdown code fences."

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
        } | ConvertTo-Json -Depth 8 -Compress

        $candidates = @(
            (Get-GeminiVisionUrl -ApiKey $ApiKey -Model "gemini-3.5-flash-lite"),
            (Get-GeminiVisionUrl -ApiKey $ApiKey -Model "gemini-2.5-flash")
        )
        if ($ApiKey.Trim().StartsWith("AQ.")) {
            $candidates += (Get-GeminiVisionUrl -ApiKey $ApiKey -Model "gemini-2.5-flash" -UseVertexExpress)
        }

        $lastErr = $null
        foreach ($url in $candidates) {
            try {
                $resp = Invoke-RestMethod -Uri $url -Method Post -ContentType "application/json" -Body $body -TimeoutSec 45
                return ([string]$resp.candidates[0].content.parts[0].text).Trim()
            } catch {
                $lastErr = Read-HttpErrorMessage -Exception $_.Exception
            }
        }
        throw "Gemini API failed: $lastErr"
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

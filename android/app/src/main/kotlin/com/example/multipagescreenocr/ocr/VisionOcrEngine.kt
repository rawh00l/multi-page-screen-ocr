package com.example.multipagescreenocr.ocr

import android.graphics.Bitmap
import android.util.Base64
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import org.json.JSONArray
import org.json.JSONObject
import java.io.ByteArrayOutputStream
import java.net.HttpURLConnection
import java.net.URL
import java.net.URLEncoder
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.atomic.AtomicInteger
import kotlin.math.max

data class VisionOcrResult(
  val text: String,
  val keyUsedIndex: Int,
  val keyCount: Int
)

enum class VisionProvider(val label: String) {
  GEMINI("Google Gemini (Auto-Latest Live Model)"),
  CUSTOM("Local Ollama / OpenAI-Compatible")
}

enum class MathFormat {
  UNICODE,
  MARKDOWN,
  LATEX,
  TABLE
}

object VisionOcrEngine {

  private const val OCR_PROMPT_UNICODE =
    "Transcribe EVERY line, heading, numbered item, branch, and handwritten label in this image completely from top to bottom. Include cursive and handwritten notes verbatim. Preserve line breaks and list numbers. NEVER use LaTeX syntax, $ dollar signs, \\begin{bmatrix}, \\frac, or backslash commands — output ONLY pure plain Unicode text (e.g., write x², -36, |A|, ±, √, ∫, ∑, ≤, ≥, ≠, ÷, ×). For matrices and determinants, draw aligned multi-line Unicode box brackets (⎡ ... ⎤ / ⎢ ... ⎥ / ⎣ ... ⎦, or | ... | for determinants) with each row on its own line. Do not stop early, summarize, or omit lines. Output ONLY the transcribed text with no commentary or markdown code fences."

  private const val OCR_PROMPT_LATEX =
    "Transcribe EVERY line, heading, numbered item, branch, and handwritten label in this image completely from top to bottom. Include cursive and handwritten notes verbatim, preserving line breaks and MCQ options cleanly. Format ALL mathematical expressions, powers, fractions, roots, integrals, and matrices using clean standard LaTeX (\$...\$ inline and \$\$...\$\$ for display equations/matrices with \\begin{bmatrix}...\\end{bmatrix}, \\frac{...}{...}, \\pm, etc.) so it can be pasted directly into Microsoft Word, Notion, or Overleaf. Do not stop early, summarize, or omit lines. Output ONLY the transcribed text with no commentary or markdown code fences."

  private const val OCR_PROMPT_TABLE =
    "Transcribe EVERY line, heading, and table in this image completely from top to bottom. Represent EVERY table, marksheet, schedule, invoice, or multi-column grid as clean GitHub-Flavored Markdown tables using | Column 1 | Column 2 | rows with a | --- | --- | separator line and one row per line. Preserve empty cells as | | cleanly and keep original Unicode text (English, Hindi, Tamil, currency/math symbols). Output ONLY the transcribed text and Markdown tables with no commentary or markdown code fences."

  private const val OCR_PROMPT_MARKDOWN =
    "Transcribe EVERY line, heading, list, table, code snippet, and equation in this image completely from top to bottom as clean Notion/Obsidian-ready Markdown. Use # / ## headings for titles and section headers, - or 1. for bullet/numbered lists, fenced ``` code blocks for code, | Column 1 | Column 2 | GitHub-Flavored Markdown tables for any tables, and standard \$...\$ inline / \$\$...\$\$ display LaTeX for mathematical equations and matrices. Preserve original script/language (English, Hindi, Tamil, etc.) verbatim. Output ONLY the Markdown note itself with no conversational preamble and no outer ```markdown wrapper."

  fun buildOcrPrompt(mathFormat: MathFormat = MathFormat.UNICODE, translateTo: String = "Off"): String {
    val base = when (mathFormat) {
      MathFormat.LATEX -> OCR_PROMPT_LATEX
      MathFormat.TABLE -> OCR_PROMPT_TABLE
      MathFormat.MARKDOWN -> OCR_PROMPT_MARKDOWN
      MathFormat.UNICODE -> OCR_PROMPT_UNICODE
    }
    val cleanTrans = translateTo.trim()
    return if (cleanTrans.isNotEmpty() && !cleanTrans.equals("Off", ignoreCase = true)) {
      "$base After reading, TRANSLATE the entire extracted text naturally and accurately into $cleanTrans, keeping headings, bullet points, tables, and equations intact. Output ONLY the $cleanTrans translation."
    } else {
      base
    }
  }

  private fun formatInlineTokens(expr: String): String {
    return expr
      .replace(Regex("""\\frac\{([A-Za-z0-9]+)\}\{([A-Za-z0-9]+)\}"""), "$1/$2")
      .replace(Regex("""\\frac\{([^{}]+)\}\{([^{}]+)\}"""), "($1)/($2)")
      .replace(Regex("""\\sqrt\{([^{}]+)\}"""), "√($1)")
      .replace(Regex("""\\pm\b"""), "±")
      .replace(Regex("""\\mp\b"""), "∓")
      .replace(Regex("""\\times\b"""), "×")
      .replace(Regex("""\\div\b"""), "÷")
      .replace(Regex("""\\cdot\b"""), "·")
      .replace(Regex("""\\leq?\b"""), "≤")
      .replace(Regex("""\\geq?\b"""), "≥")
      .replace(Regex("""\\neq?\b"""), "≠")
      .replace(Regex("""\\approx\b"""), "≈")
      .replace(Regex("""\\rightarrow\b|\\to\b"""), "→")
      .replace(Regex("""\\Rightarrow\b"""), "⇒")
      .replace(Regex("""\\infty\b"""), "∞")
      .replace(Regex("""\\int\b"""), "∫")
      .replace(Regex("""\\sum\b"""), "∑")
      .replace(Regex("""\\prod\b"""), "∏")
      .replace(Regex("""\\pi\b"""), "π")
      .replace(Regex("""\\theta\b"""), "θ")
      .replace(Regex("""\\alpha\b"""), "α")
      .replace(Regex("""\\beta\b"""), "β")
      .replace(Regex("""\\Delta\b"""), "Δ")
      .replace(Regex("""\^\{-1\}"""), "⁻¹")
      .replace(Regex("""\^\{?0\}?"""), "⁰")
      .replace(Regex("""\^\{?1\}?"""), "¹")
      .replace(Regex("""\^\{?2\}?"""), "²")
      .replace(Regex("""\^\{?3\}?"""), "³")
      .replace(Regex("""_\{?0\}?"""), "₀")
      .replace(Regex("""_\{?1\}?"""), "₁")
      .replace(Regex("""_\{?2\}?"""), "₂")
      .replace(Regex("""_\{?3\}?"""), "₃")
  }

  fun convertLatexMathToUnicode(text: String): String {
    var s = text
    if (s.isBlank()) return ""
    s = s
      .replace(Regex("""\$\$([^$]{1,1200}?)\$\$""", RegexOption.DOT_MATCHES_ALL), "$1")
      .replace(Regex("""\$([^$\r\n]{1,300}?)\$"""), "$1")
      .replace(Regex("""\$([^$]{1,600}?\\end\{[^}]+\}[^$\r\n]*)\$""", RegexOption.DOT_MATCHES_ALL), "$1")
    val matRe = Regex("""\\begin\{(bmatrix|pmatrix|vmatrix|Bmatrix|matrix)\}([\s\S]*?)\\end\{\1\}""")
    var guard = 0
    while (guard++ < 12) {
      val m = matRe.find(s) ?: break
      val kind = m.groupValues[1]
      val rawRows = m.groupValues[2].split("""\\""").map { it.trim() }.filter { it.isNotEmpty() }
      val parsedRows = rawRows.map { rr -> rr.split("&").map { formatInlineTokens(it.trim()).trim() } }
      val colCount = parsedRows.maxOfOrNull { it.size } ?: 0
      val widths = IntArray(colCount)
      for (cells in parsedRows) {
        for (c in cells.indices) {
          if (cells[c].length > widths[c]) widths[c] = cells[c].length
        }
      }
      val lineStart = s.lastIndexOf('\n', startIndex = max(0, m.range.first - 1))
      val colOffset = if (lineStart >= 0) m.range.first - lineStart - 1 else m.range.first
      val indent = " ".repeat(colOffset.coerceIn(0, 24))
      val rowTotal = parsedRows.size
      val rendered = parsedRows.mapIndexed { r, cells ->
        val inner = (0 until colCount).joinToString("  ") { c ->
          val v = cells.getOrNull(c).orEmpty()
          v.padStart(widths[c])
        }
        val (lb, rb) = when {
          kind == "vmatrix" -> "|" to "|"
          kind == "pmatrix" && rowTotal == 1 -> "(" to ")"
          kind == "pmatrix" && r == 0 -> "⎛" to "⎞"
          kind == "pmatrix" && r == rowTotal - 1 -> "⎝" to "⎠"
          kind == "pmatrix" -> "⎜" to "⎟"
          rowTotal > 1 && r == 0 -> "⎡" to "⎤"
          rowTotal > 1 && r == rowTotal - 1 -> "⎣" to "⎦"
          rowTotal > 1 -> "⎢" to "⎥"
          else -> "[" to "]"
        }
        "${if (r == 0) "" else indent}$lb $inner $rb"
      }
      s = s.substring(0, m.range.first) + rendered.joinToString("\n") + s.substring(m.range.last + 1)
    }
    s = formatInlineTokens(s)
    return s.trim()
  }

  private val cachedWorkingModelByKey = ConcurrentHashMap<String, String>()
  private val cachedModelListByKey = ConcurrentHashMap<String, List<String>>()
  private val preferredKeyIndex = AtomicInteger(0)

  fun splitApiKeys(rawKeys: String): List<String> {
    if (rawKeys.isBlank()) return emptyList()
    val seen = LinkedHashSet<String>()
    for (part in rawKeys.split(Regex("""[\r\n,;]+"""))) {
      val trimmed = part.trim()
      if (trimmed.isNotEmpty()) seen.add(trimmed)
    }
    return seen.toList()
  }

  fun isRetryableKeyError(message: String?): Boolean {
    val m = message.orEmpty()
    if (m.isBlank()) return false
    return Regex("""(429|403|401|RESOURCE_EXHAUSTED|quota|rate[\s_-]*limit|too many requests|API_KEY_INVALID|API key not valid|API key expired|PERMISSION_DENIED|suspended|billing|exceeded)""", RegexOption.IGNORE_CASE)
      .containsMatchIn(m)
  }

  private val excludedModelRegex =
    Regex("(-tts|-image|nano-banana|lyria|robotics|computer-use|deep-research|transcribe|antigravity|embedding|aqa|imagen|veo)")
  private val versionRegex = Regex("""(\d+)(?:\.(\d+))?""")

  fun rankGeminiModels(availableIds: List<String>): List<String> {
    val scored = mutableListOf<Pair<String, Int>>()
    for (rawId in availableIds) {
      val id = rawId.removePrefix("models/").trim().lowercase()
      if (id.isEmpty() || excludedModelRegex.containsMatchIn(id)) continue
      if (!id.startsWith("gemini") && !id.startsWith("gemma")) continue

      val verMatch = versionRegex.find(id)
      val verScore = if (verMatch != null) {
        val maj = verMatch.groupValues[1].toIntOrNull() ?: 0
        val min = verMatch.groupValues.getOrNull(2)?.toIntOrNull() ?: 0
        maj * 100 + min
      } else {
        0
      }

      val score = when {
        id == "gemini-flash-lite-latest" -> 1_000_000
        id == "gemini-flash-latest" -> 990_000
        id.contains("flash-lite") && !id.contains("preview") && !id.contains("omni") -> 800_000 + (verScore * 20) + 5
        id.contains("flash") && !id.contains("preview") && !id.contains("omni") -> 800_000 + (verScore * 20)
        id.contains("flash") && !id.contains("omni") -> 600_000 + (verScore * 20)
        id == "gemini-pro-latest" -> 550_000
        id.contains("pro") && !id.contains("preview") -> 500_000 + (verScore * 20)
        id.startsWith("gemini-") -> 400_000 + (verScore * 20)
        id.startsWith("gemma-") -> 200_000 + (verScore * 20)
        else -> 0
      }
      if (score > 0) scored.add(id to score)
    }

    val out = scored
      .sortedWith(compareByDescending<Pair<String, Int>> { it.second }.thenBy { it.first })
      .map { it.first }
      .distinct()
      .toMutableList()
    for (fallback in listOf("gemini-flash-lite-latest", "gemini-flash-latest", "gemini-3.5-flash-lite", "gemini-pro-latest")) {
      if (fallback !in out) out.add(fallback)
    }
    return out.take(8)
  }

  private fun resolveGeminiCandidates(key: String): List<String> {
    val existing = cachedModelListByKey[key]
    if (!existing.isNullOrEmpty()) {
      val working = cachedWorkingModelByKey[key].orEmpty()
      return buildList {
        if (working.isNotEmpty()) add(working)
        existing.forEach { if (it !in this) add(it) }
      }
    }
    val discovered = mutableListOf<String>()
    runCatching {
      val url = "https://generativelanguage.googleapis.com/v1beta/models?key=${URLEncoder.encode(key, "UTF-8")}"
      val conn = (URL(url).openConnection() as HttpURLConnection).apply {
        requestMethod = "GET"
        connectTimeout = 8_000
        readTimeout = 8_000
      }
      try {
        if (conn.responseCode in 200..299) {
          val raw = conn.inputStream.bufferedReader(Charsets.UTF_8).use { it.readText() }
          val models = JSONObject(raw).optJSONArray("models") ?: JSONArray()
          for (i in 0 until models.length()) {
            val m = models.getJSONObject(i)
            val methods = m.optJSONArray("supportedGenerationMethods") ?: continue
            var supportsGen = false
            for (j in 0 until methods.length()) {
              if (methods.optString(j) == "generateContent") { supportsGen = true; break }
            }
            if (supportsGen) discovered.add(m.optString("name", ""))
          }
        }
      } finally {
        conn.disconnect()
      }
    }
    val ranked = rankGeminiModels(discovered)
    cachedModelListByKey[key] = ranked
    return ranked
  }

  private fun bitmapToJpegBase64(bitmap: Bitmap, maxSide: Int = 1600): String {
    val maxDim = max(bitmap.width, bitmap.height)
    val scaled = if (maxDim > maxSide) {
      val scale = maxSide.toFloat() / maxDim.toFloat()
      Bitmap.createScaledBitmap(
        bitmap,
        max(1, (bitmap.width * scale).toInt()),
        max(1, (bitmap.height * scale).toInt()),
        true
      )
    } else {
      bitmap
    }
    return try {
      val baos = ByteArrayOutputStream()
      scaled.compress(Bitmap.CompressFormat.JPEG, 88, baos)
      Base64.encodeToString(baos.toByteArray(), Base64.NO_WRAP)
    } finally {
      if (scaled !== bitmap) scaled.recycle()
    }
  }

  private fun extractGeminiResponseText(rawJson: String): String {
    val root = JSONObject(rawJson)
    val parts = root.optJSONArray("candidates")
      ?.optJSONObject(0)
      ?.optJSONObject("content")
      ?.optJSONArray("parts")
      ?: return ""
    val sb = StringBuilder()
    for (i in 0 until parts.length()) {
      val part = parts.optJSONObject(i) ?: continue
      if (part.optBoolean("thought", false)) continue
      val t = part.optString("text", "")
      if (t.isNotEmpty()) sb.append(t)
    }
    return sb.toString().trim()
  }

  suspend fun recognizeBitmapVision(
    bitmap: Bitmap,
    provider: VisionProvider,
    apiKey: String,
    customEndpoint: String,
    customModel: String,
    mathFormat: MathFormat = MathFormat.UNICODE,
    translateTo: String = "Off"
  ): String = recognizeBitmapVisionDetailed(
    bitmap = bitmap,
    provider = provider,
    apiKey = apiKey,
    customEndpoint = customEndpoint,
    customModel = customModel,
    mathFormat = mathFormat,
    translateTo = translateTo
  ).text

  suspend fun recognizeBitmapVisionDetailed(
    bitmap: Bitmap,
    provider: VisionProvider,
    apiKey: String,
    customEndpoint: String,
    customModel: String,
    mathFormat: MathFormat = MathFormat.UNICODE,
    translateTo: String = "Off"
  ): VisionOcrResult = withContext(Dispatchers.IO) {
    val b64 = bitmapToJpegBase64(bitmap)
    val prompt = buildOcrPrompt(mathFormat, translateTo)
    val keyPool = splitApiKeys(apiKey)

    when (provider) {
      VisionProvider.GEMINI -> {
        if (keyPool.isEmpty()) throw IllegalStateException("Enter your free Google AI Studio or Vertex Express Gemini key first.")
        val payload = JSONObject()
          .put(
            "contents",
            JSONArray().put(
              JSONObject().put(
                "parts",
                JSONArray()
                  .put(JSONObject().put("text", prompt))
                  .put(
                    JSONObject().put(
                      "inline_data",
                      JSONObject()
                        .put("mime_type", "image/jpeg")
                        .put("data", b64)
                    )
                  )
              )
            )
          )
          .put(
            "generationConfig",
            JSONObject()
              .put("temperature", 0.1)
              .put("maxOutputTokens", 8192)
          )
        val payloadJson = payload.toString()
        val startIdx = (preferredKeyIndex.get().coerceAtLeast(0)) % keyPool.size
        var lastError: Throwable? = null

        for (offset in keyPool.indices) {
          val kIdx = (startIdx + offset) % keyPool.size
          val currentKey = keyPool[kIdx]
          val encoded = URLEncoder.encode(currentKey, "UTF-8")
          val models = resolveGeminiCandidates(currentKey)
          var keyBlocked = false

          for (modelId in models) {
            val ep = "https://generativelanguage.googleapis.com/v1beta/models/$modelId:generateContent?key=$encoded"
            val attempt = runCatching { postJson(ep, payloadJson, null) }
            if (attempt.isSuccess) {
              cachedWorkingModelByKey[currentKey] = modelId
              preferredKeyIndex.set(kIdx)
              val rawText = extractGeminiResponseText(attempt.getOrThrow())
              val formatted = when (mathFormat) {
                MathFormat.LATEX -> rawText
                MathFormat.MARKDOWN -> OcrEngineCore.formatAsMarkdownNote(rawText)
                else -> convertLatexMathToUnicode(rawText)
              }
              return@withContext VisionOcrResult(formatted, kIdx, keyPool.size)
            }
            if (modelId == cachedWorkingModelByKey[currentKey]) cachedWorkingModelByKey.remove(currentKey)
            lastError = attempt.exceptionOrNull()
            if ((keyPool.size - offset) > 1 && isRetryableKeyError(lastError?.message)) {
              keyBlocked = true
              break
            }
          }

          if (!keyBlocked && currentKey.startsWith("AQ.")) {
            for (vm in listOf("gemini-flash-lite-latest", "gemini-flash-latest", "gemini-2.5-flash")) {
              val vEp = "https://aiplatform.googleapis.com/v1/publishers/google/models/$vm:generateContent?key=$encoded"
              val attempt = runCatching { postJson(vEp, payloadJson, null) }
              if (attempt.isSuccess) {
                preferredKeyIndex.set(kIdx)
                val rawText = extractGeminiResponseText(attempt.getOrThrow())
                val formatted = when (mathFormat) {
                  MathFormat.LATEX -> rawText
                  MathFormat.MARKDOWN -> OcrEngineCore.formatAsMarkdownNote(rawText)
                  else -> convertLatexMathToUnicode(rawText)
                }
                return@withContext VisionOcrResult(formatted, kIdx, keyPool.size)
              }
              lastError = attempt.exceptionOrNull()
              if ((keyPool.size - offset) > 1 && isRetryableKeyError(lastError?.message)) {
                break
              }
            }
          }
        }
        throw (lastError ?: IllegalStateException("All ${keyPool.size} Gemini API key(s) failed."))
      }

      VisionProvider.CUSTOM -> {
        val endpoint = customEndpoint.trim().ifEmpty { "http://127.0.0.1:11434/v1/chat/completions" }
        val model = customModel.trim().ifEmpty { "llama3.2-vision" }
        val payload = JSONObject()
          .put("model", model)
          .put(
            "messages",
            JSONArray().put(
              JSONObject()
                .put("role", "user")
                .put(
                  "content",
                  JSONArray()
                    .put(JSONObject().put("type", "text").put("text", prompt))
                    .put(
                      JSONObject()
                        .put("type", "image_url")
                        .put("image_url", JSONObject().put("url", "data:image/jpeg;base64,$b64"))
                    )
                )
            )
          )
        val payloadJson = payload.toString()
        val attempts = max(1, keyPool.size)
        val startIdx = if (keyPool.isNotEmpty()) (preferredKeyIndex.get().coerceAtLeast(0)) % keyPool.size else 0
        var lastError: Throwable? = null
        for (offset in 0 until attempts) {
          val kIdx = if (keyPool.isNotEmpty()) (startIdx + offset) % keyPool.size else 0
          val bearer = keyPool.getOrNull(kIdx)?.takeIf { it.isNotBlank() }
          val attempt = runCatching { postJson(endpoint, payloadJson, bearer) }
          if (attempt.isSuccess) {
            if (keyPool.isNotEmpty()) preferredKeyIndex.set(kIdx)
            val root = JSONObject(attempt.getOrThrow())
            val msgText = root.getJSONArray("choices")
              .getJSONObject(0)
              .getJSONObject("message")
              .optString("content", "")
              .trim()
            val formatted = when (mathFormat) {
              MathFormat.LATEX -> msgText
              MathFormat.MARKDOWN -> OcrEngineCore.formatAsMarkdownNote(msgText)
              else -> convertLatexMathToUnicode(msgText)
            }
            return@withContext VisionOcrResult(formatted, kIdx, keyPool.size)
          }
          lastError = attempt.exceptionOrNull()
          if ((attempts - offset) <= 1 || !isRetryableKeyError(lastError?.message)) {
            throw (lastError ?: IllegalStateException("Custom Vision API failed."))
          }
        }
        throw (lastError ?: IllegalStateException("Custom Vision API failed."))
      }
    }
  }

  private fun postJson(urlStr: String, jsonBody: String, bearerToken: String?): String {
    val conn = (URL(urlStr).openConnection() as HttpURLConnection).apply {
      requestMethod = "POST"
      connectTimeout = 20_000
      readTimeout = 50_000
      doOutput = true
      setRequestProperty("Content-Type", "application/json")
      if (!bearerToken.isNullOrBlank()) {
        setRequestProperty("Authorization", "Bearer $bearerToken")
      }
    }
    return try {
      conn.outputStream.use { it.write(jsonBody.toByteArray(Charsets.UTF_8)) }
      val code = conn.responseCode
      val stream = if (code in 200..299) conn.inputStream else conn.errorStream
      val text = stream?.bufferedReader(Charsets.UTF_8)?.use { it.readText() }.orEmpty()
      if (code !in 200..299) {
        throw IllegalStateException("HTTP $code: ${text.take(220)}")
      }
      text
    } finally {
      conn.disconnect()
    }
  }
}

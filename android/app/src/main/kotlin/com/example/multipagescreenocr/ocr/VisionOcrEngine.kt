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
import kotlin.math.max

enum class VisionProvider(val label: String) {
  GEMINI("Google Gemini 3.5 Flash Lite (Free Key)"),
  CUSTOM("Local Ollama / OpenAI-Compatible")
}

object VisionOcrEngine {

  private const val OCR_PROMPT =
    "Transcribe all text in this image verbatim, including cursive and handwritten notes. Preserve line breaks. Output ONLY the extracted text with no commentary or markdown code fences."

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

  suspend fun recognizeBitmapVision(
    bitmap: Bitmap,
    provider: VisionProvider,
    apiKey: String,
    customEndpoint: String,
    customModel: String
  ): String = withContext(Dispatchers.IO) {
    val b64 = bitmapToJpegBase64(bitmap)
    when (provider) {
      VisionProvider.GEMINI -> {
        val key = apiKey.trim()
        if (key.isEmpty()) throw IllegalStateException("Enter your free Google AI Studio or Vertex Express Gemini key first.")
        val encoded = URLEncoder.encode(key, "UTF-8")
        val payload = JSONObject().put(
          "contents",
          JSONArray().put(
            JSONObject().put(
              "parts",
              JSONArray()
                .put(JSONObject().put("text", OCR_PROMPT))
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
        val candidates = buildList {
          add("https://generativelanguage.googleapis.com/v1beta/models/gemini-3.5-flash-lite:generateContent?key=$encoded")
          add("https://generativelanguage.googleapis.com/v1beta/models/gemini-2.5-flash:generateContent?key=$encoded")
          if (key.startsWith("AQ.")) {
            add("https://aiplatform.googleapis.com/v1/publishers/google/models/gemini-2.5-flash:generateContent?key=$encoded")
          }
        }
        var lastError: Throwable? = null
        var raw = ""
        for (ep in candidates) {
          val attempt = runCatching { postJson(ep, payload.toString(), null) }
          if (attempt.isSuccess) {
            raw = attempt.getOrThrow()
            lastError = null
            break
          }
          lastError = attempt.exceptionOrNull()
        }
        if (lastError != null) throw lastError
        val root = JSONObject(raw)
        root.getJSONArray("candidates")
          .getJSONObject(0)
          .getJSONObject("content")
          .getJSONArray("parts")
          .getJSONObject(0)
          .optString("text", "")
          .trim()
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
                    .put(JSONObject().put("type", "text").put("text", OCR_PROMPT))
                    .put(
                      JSONObject()
                        .put("type", "image_url")
                        .put("image_url", JSONObject().put("url", "data:image/jpeg;base64,$b64"))
                    )
                )
            )
          )
        val bearer = apiKey.trim().takeIf { it.isNotEmpty() }
        val raw = postJson(endpoint, payload.toString(), bearer)
        val root = JSONObject(raw)
        root.getJSONArray("choices")
          .getJSONObject(0)
          .getJSONObject("message")
          .optString("content", "")
          .trim()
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

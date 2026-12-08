package com.example.multipagescreenocr.ocr

import ai.onnxruntime.OnnxTensor
import ai.onnxruntime.OrtEnvironment
import ai.onnxruntime.OrtSession
import android.content.Context
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Matrix
import android.graphics.Paint
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import java.io.File
import java.io.FileOutputStream
import java.net.HttpURLConnection
import java.net.URL
import java.nio.FloatBuffer
import kotlin.math.abs
import kotlin.math.atan2
import kotlin.math.ceil
import kotlin.math.cos
import kotlin.math.hypot
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt
import kotlin.math.sin

enum class HandwritingLang(
  val id: String,
  val label: String,
  val recFileName: String,
  val recUrl: String,
  val approxSizeMb: String
) {
  ENGLISH(
    id = "en",
    label = "English (Handwriting)",
    recFileName = "en_PP-OCRv5_rec_mobile.onnx",
    recUrl = "https://www.modelscope.cn/models/RapidAI/RapidOCR/resolve/v3.10.0/onnx/PP-OCRv5/rec/en_PP-OCRv5_rec_mobile.onnx",
    approxSizeMb = "7.5 MB"
  ),
  DEVANAGARI(
    id = "devanagari",
    label = "Hindi / Devanagari",
    recFileName = "devanagari_PP-OCRv5_rec_mobile.onnx",
    recUrl = "https://www.modelscope.cn/models/RapidAI/RapidOCR/resolve/v3.10.0/onnx/PP-OCRv5/rec/devanagari_PP-OCRv5_rec_mobile.onnx",
    approxSizeMb = "7.6 MB"
  ),
  LATIN(
    id = "latin",
    label = "Latin Multilingual",
    recFileName = "latin_PP-OCRv5_rec_mobile.onnx",
    recUrl = "https://www.modelscope.cn/models/RapidAI/RapidOCR/resolve/v3.10.0/onnx/PP-OCRv5/rec/latin_PP-OCRv5_rec_mobile.onnx",
    approxSizeMb = "7.5 MB"
  )
}

data class DetectedLineBox(
  val tlX: Float, val tlY: Float,
  val trX: Float, val trY: Float,
  val brX: Float, val brY: Float,
  val blX: Float, val blY: Float,
  val height: Float
)

object HandwritingOcrEngine {

  private const val DET_FILE_NAME = "ch_PP-OCRv5_det_mobile.onnx"
  private const val DET_URL =
    "https://www.modelscope.cn/models/RapidAI/RapidOCR/resolve/v3.10.0/onnx/PP-OCRv5/det/ch_PP-OCRv5_det_mobile.onnx"
  private const val MIN_VALID_MODEL_BYTES = 1_000_000L

  private val sessionMutex = Mutex()
  private var ortEnv: OrtEnvironment? = null
  private var detSession: OrtSession? = null
  private var recSession: OrtSession? = null
  private var loadedLang: HandwritingLang? = null
  private var loadedVocab: List<String> = emptyList()

  private fun modelDir(context: Context): File =
    File(context.filesDir, "handwriting_models").apply { mkdirs() }

  fun isPackInstalled(context: Context, lang: HandwritingLang): Boolean {
    val dir = modelDir(context)
    val det = File(dir, DET_FILE_NAME)
    val rec = File(dir, lang.recFileName)
    return det.isFile && det.length() > MIN_VALID_MODEL_BYTES &&
      rec.isFile && rec.length() > MIN_VALID_MODEL_BYTES
  }

  fun installedSizeMb(context: Context): Float {
    val dir = modelDir(context)
    val total = dir.listFiles()?.filter { it.isFile && it.name.endsWith(".onnx") }?.sumOf { it.length() } ?: 0L
    return total / (1024f * 1024f)
  }

  suspend fun deleteAllModels(context: Context) = withContext(Dispatchers.IO) {
    sessionMutex.withLock {
      closeSessionsLocked()
      modelDir(context).listFiles()?.forEach { it.delete() }
    }
  }

  suspend fun downloadModelPack(
    context: Context,
    lang: HandwritingLang,
    onProgress: (stepLabel: String, fraction: Float) -> Unit
  ) = withContext(Dispatchers.IO) {
    val dir = modelDir(context)
    val detFile = File(dir, DET_FILE_NAME)
    if (!detFile.isFile || detFile.length() <= MIN_VALID_MODEL_BYTES) {
      downloadFileAtomic(DET_URL, detFile) { f ->
        onProgress("Downloading text detector (4.6 MB)...", f * 0.45f)
      }
    }
    val recFile = File(dir, lang.recFileName)
    if (!recFile.isFile || recFile.length() <= MIN_VALID_MODEL_BYTES) {
      downloadFileAtomic(lang.recUrl, recFile) { f ->
        onProgress("Downloading ${lang.label} (${lang.approxSizeMb})...", 0.45f + f * 0.55f)
      }
    }
    onProgress("Ready", 1f)
  }

  private fun downloadFileAtomic(urlStr: String, target: File, onFraction: (Float) -> Unit) {
    val part = File(target.parentFile, "${target.name}.part")
    if (part.exists()) part.delete()

    val conn = (URL(urlStr).openConnection() as HttpURLConnection).apply {
      instanceFollowRedirects = true
      connectTimeout = 25_000
      readTimeout = 60_000
      setRequestProperty("User-Agent", "MultiPageScreenOCR-Android")
    }
    try {
      val code = conn.responseCode
      if (code !in 200..299) {
        throw IllegalStateException("HTTP $code downloading ${target.name}")
      }
      val total = conn.contentLengthLong
      conn.inputStream.use { input ->
        FileOutputStream(part).use { out ->
          val buf = ByteArray(16 * 1024)
          var copied = 0L
          while (true) {
            val read = input.read(buf)
            if (read <= 0) break
            out.write(buf, 0, read)
            copied += read
            if (total > 0L) {
              onFraction((copied.toFloat() / total.toFloat()).coerceIn(0f, 1f))
            } else {
              onFraction(-1f)
            }
          }
          out.fd.sync()
        }
      }
      if (part.length() <= MIN_VALID_MODEL_BYTES) {
        throw IllegalStateException("Downloaded file ${target.name} is incomplete.")
      }
      if (target.exists()) target.delete()
      if (!part.renameTo(target)) {
        part.copyTo(target, overwrite = true)
        part.delete()
      }
    } finally {
      conn.disconnect()
      if (part.exists()) part.delete()
    }
  }

  private fun closeSessionsLocked() {
    runCatching { detSession?.close() }
    runCatching { recSession?.close() }
    detSession = null
    recSession = null
    loadedLang = null
    loadedVocab = emptyList()
  }

  suspend fun releaseIdleSessions() = withContext(Dispatchers.IO) {
    sessionMutex.withLock {
      closeSessionsLocked()
    }
  }

  private fun createLowPowerSessionOptions(): OrtSession.SessionOptions {
    return OrtSession.SessionOptions().apply {
      setOptimizationLevel(OrtSession.SessionOptions.OptLevel.ALL_OPT)
      setIntraOpNumThreads(max(1, min(3, Runtime.getRuntime().availableProcessors())))
      setInterOpNumThreads(1)
      // Disable busy-wait spinning so threads consume ~0% CPU when idle
      addConfigEntry("session.intra_op.allow_spinning", "0")
      addConfigEntry("session.inter_op.allow_spinning", "0")
    }
  }

  private fun ensureSessionsLocked(context: Context, lang: HandwritingLang) {
    if (!isPackInstalled(context, lang)) {
      throw IllegalStateException("Handwriting AI pack for ${lang.label} is not downloaded yet.")
    }
    val env = ortEnv ?: OrtEnvironment.getEnvironment().also { ortEnv = it }
    if (detSession == null) {
      createLowPowerSessionOptions().use { detOpts ->
        detSession = env.createSession(File(modelDir(context), DET_FILE_NAME).absolutePath, detOpts)
      }
    }
    if (recSession == null || loadedLang != lang) {
      runCatching { recSession?.close() }
      val rec = createLowPowerSessionOptions().use { recOpts ->
        env.createSession(File(modelDir(context), lang.recFileName).absolutePath, recOpts)
      }
      val charMeta = rec.metadata.customMetadata["character"] ?: ""
      loadedVocab = parseVocabFromMetadata(charMeta)
      recSession = rec
      loadedLang = lang
    }
  }

  suspend fun recognizeBitmapHandwriting(
    context: Context,
    bitmap: Bitmap,
    lang: HandwritingLang
  ): String = withContext(Dispatchers.Default) {
    sessionMutex.withLock {
      ensureSessionsLocked(context, lang)
      val env = ortEnv!!
      val det = detSession!!
      val rec = recSession!!
      val vocab = loadedVocab

      val rawBoxes = detectTextBoxes(env, det, bitmap)
      if (rawBoxes.isEmpty()) return@withLock ""

      val wordBoxes = mutableListOf<OcrWordBox>()
      for (box in rawBoxes) {
        val crop = cropQuadBitmap(bitmap, box) ?: continue
        try {
          val (txt, conf) = recognizeLineCrop(env, rec, vocab, crop)
          if (txt.isNotBlank() && conf >= 0.35f) {
            val left = min(box.tlX, box.blX)
            val right = max(box.trX, box.brX)
            val yCenter = (box.tlY + box.trY + box.blY + box.brY) / 4f
            wordBoxes.add(
              OcrWordBox(
                text = txt,
                left = left,
                right = right,
                yCenter = yCenter,
                height = max(8f, box.height * 0.6f)
              )
            )
          }
        } finally {
          crop.recycle()
        }
      }
      if (wordBoxes.isEmpty()) "" else OcrEngineCore.reconstructLayoutByCoordinates(wordBoxes)
    }
  }

  private fun detectTextBoxes(
    env: OrtEnvironment,
    det: OrtSession,
    bitmap: Bitmap
  ): List<DetectedLineBox> {
    val w = bitmap.width
    val h = bitmap.height
    val minSide = min(w, h)
    var ratio = if (minSide < 736) 736f / max(1, minSide) else 1f
    if (max(w * ratio, h * ratio) > 1600f) {
      ratio = 1600f / max(1, max(w, h))
    }
    val rw = max(32, ((w * ratio) / 32f).roundToInt() * 32)
    val rh = max(32, ((h * ratio) / 32f).roundToInt() * 32)

    val resized = Bitmap.createScaledBitmap(bitmap, rw, rh, true)
    val pixels = IntArray(rw * rh)
    try {
      resized.getPixels(pixels, 0, rw, 0, 0, rw, rh)
    } finally {
      if (resized !== bitmap) resized.recycle()
    }

    val chw = bitmapPixelsToDetRgbChw(pixels, rw, rh)
    val inputName = det.inputNames.first()
    val shape = longArrayOf(1L, 3L, rh.toLong(), rw.toLong())
    val probMap = OnnxTensor.createTensor(env, FloatBuffer.wrap(chw), shape).use { tensor ->
      det.run(mapOf(inputName to tensor)).use { results ->
        @Suppress("UNCHECKED_CAST")
        val outArr = results[0].value as Array<Array<Array<FloatArray>>>
        outArr[0][0]
      }
    }

    // Horizontal 3x1 dilation bridges tiny character gaps within a line without merging stacked lines vertically
    val total = rw * rh
    val dil = BooleanArray(total)
    for (y in 0 until rh) {
      val row = probMap[y]
      val rowOff = y * rw
      for (x in 0 until rw) {
        if (row[x] > 0.30f) {
          for (dx in -1..1) {
            val nx = x + dx
            if (nx in 0 until rw) dil[rowOff + nx] = true
          }
        }
      }
    }

    val visited = BooleanArray(total)
    val queue = IntArray(total)
    val compCoords = IntArray(total)
    val boxes = mutableListOf<DetectedLineBox>()

    for (start in 0 until total) {
      if (!dil[start] || visited[start]) continue
      var qHead = 0
      var qTail = 0
      var compSize = 0
      var coreCount = 0
      var coreProbSum = 0f
      visited[start] = true
      queue[qTail++] = start

      while (qHead < qTail) {
        val cur = queue[qHead++]
        compCoords[compSize++] = cur
        val cy = cur / rw
        val cx = cur % rw
        val pVal = probMap[cy][cx]
        if (pVal > 0.30f) {
          coreProbSum += pVal
          coreCount++
        }

        for (dy in -1..1) {
          val ny = cy + dy
          if (ny < 0 || ny >= rh) continue
          val nyOff = ny * rw
          for (dx in -1..1) {
            if (dy == 0 && dx == 0) continue
            val nx = cx + dx
            if (nx < 0 || nx >= rw) continue
            val nIdx = nyOff + nx
            if (dil[nIdx] && !visited[nIdx]) {
              visited[nIdx] = true
              queue[qTail++] = nIdx
            }
          }
        }
      }

      // Average probability over core pixels only so halo pixels never drop thin pen strokes
      if (coreCount < 6 || (coreProbSum / coreCount) < 0.45f) continue

      var sumX = 0f
      var sumY = 0f
      var minPxX = rw
      var maxPxX = 0
      var minPxY = rh
      var maxPxY = 0
      for (k in 0 until compSize) {
        val idx = compCoords[k]
        val pxX = idx % rw
        val pxY = idx / rw
        sumX += pxX.toFloat()
        sumY += pxY.toFloat()
        if (pxX < minPxX) minPxX = pxX
        if (pxX > maxPxX) maxPxX = pxX
        if (pxY < minPxY) minPxY = pxY
        if (pxY > maxPxY) maxPxY = pxY
      }
      val mx = sumX / compSize
      val my = sumY / compSize

      var covXX = 0f
      var covYY = 0f
      var covXY = 0f
      for (k in 0 until compSize) {
        val idx = compCoords[k]
        val dx = (idx % rw) - mx
        val dy = (idx / rw) - my
        covXX += dx * dx
        covYY += dy * dy
        covXY += dx * dy
      }
      var angle = 0.5 * atan2((2f * covXY).toDouble(), (covXX - covYY).toDouble())
      val deg = Math.toDegrees(angle)
      val rawBoxW = (maxPxX - minPxX + 1).toFloat()
      val rawBoxH = (maxPxY - minPxY + 1).toFloat()
      if (rawBoxW < rawBoxH * 2.5f || abs(deg) < 4.0 || abs(deg) > 35.0) {
        angle = 0.0
      }
      val ca = cos(angle).toFloat()
      val sa = sin(angle).toFloat()

      var uMin = Float.MAX_VALUE
      var uMax = -Float.MAX_VALUE
      var vMin = Float.MAX_VALUE
      var vMax = -Float.MAX_VALUE
      for (k in 0 until compSize) {
        val idx = compCoords[k]
        val dx = (idx % rw) - mx
        val dy = (idx / rw) - my
        val u = dx * ca + dy * sa
        val v = -dx * sa + dy * ca
        if (u < uMin) uMin = u
        if (u > uMax) uMax = u
        if (v < vMin) vMin = v
        if (v > vMax) vMax = v
      }

      val bw = uMax - uMin
      val bh = vMax - vMin
      if (min(bw, bh) < 3f) continue

      val unclip = (bw * bh) * 1.5f / max(2f * (bw + bh), 1e-4f)
      val padU = max(10f, unclip * 1.00f)
      val padV = max(6f, unclip * 0.80f)
      val u0 = uMin - padU
      val u1 = uMax + padU
      val v0 = vMin - padV
      val v1 = vMax + padV

      val rawPts = arrayOf(
        Pair(mx + u0 * ca - v0 * sa, my + u0 * sa + v0 * ca),
        Pair(mx + u1 * ca - v0 * sa, my + u1 * sa + v0 * ca),
        Pair(mx + u1 * ca - v1 * sa, my + u1 * sa + v1 * ca),
        Pair(mx + u0 * ca - v1 * sa, my + u0 * sa + v1 * ca)
      )
      val scaledPts = rawPts.map { (ox, oy) ->
        Pair(
          (ox / rw * w).coerceIn(0f, w.toFloat()),
          (oy / rh * h).coerceIn(0f, h.toFloat())
        )
      }
      val ordered = orderQuadPoints(scaledPts)
      val boxH = hypot((ordered[3].first - ordered[0].first).toDouble(), (ordered[3].second - ordered[0].second).toDouble()).toFloat()
      boxes.add(
        DetectedLineBox(
          tlX = ordered[0].first, tlY = ordered[0].second,
          trX = ordered[1].first, trY = ordered[1].second,
          brX = ordered[2].first, brY = ordered[2].second,
          blX = ordered[3].first, blY = ordered[3].second,
          height = boxH
        )
      )
    }
    return boxes
  }

  private fun cropQuadBitmap(source: Bitmap, box: DetectedLineBox): Bitmap? {
    val cw = max(
      hypot((box.trX - box.tlX).toDouble(), (box.trY - box.tlY).toDouble()),
      hypot((box.brX - box.blX).toDouble(), (box.brY - box.blY).toDouble())
    ).roundToInt()
    val ch = max(
      hypot((box.blX - box.tlX).toDouble(), (box.blY - box.tlY).toDouble()),
      hypot((box.brX - box.trX).toDouble(), (box.brY - box.trY).toDouble())
    ).roundToInt()
    if (cw < 8 || ch < 8) return null

    val srcPoly = floatArrayOf(
      box.tlX, box.tlY,
      box.trX, box.trY,
      box.brX, box.brY,
      box.blX, box.blY
    )
    val dstPoly = floatArrayOf(
      0f, 0f,
      cw.toFloat(), 0f,
      cw.toFloat(), ch.toFloat(),
      0f, ch.toFloat()
    )
    val matrix = Matrix()
    if (!matrix.setPolyToPoly(srcPoly, 0, dstPoly, 0, 4)) return null

    val out = Bitmap.createBitmap(cw, ch, Bitmap.Config.ARGB_8888)
    val canvas = Canvas(out)
    canvas.drawColor(android.graphics.Color.WHITE)
    val paint = Paint(Paint.FILTER_BITMAP_FLAG)
    canvas.drawBitmap(source, matrix, paint)

    if (ch >= cw * 2.2f && ch > 80) {
      val rot = Matrix().apply { postRotate(90f) }
      val rotated = Bitmap.createBitmap(out, 0, 0, cw, ch, rot, true)
      out.recycle()
      return rotated
    }
    return out
  }

  private fun recognizeLineCrop(
    env: OrtEnvironment,
    rec: OrtSession,
    vocab: List<String>,
    crop: Bitmap
  ): Pair<String, Float> {
    val rw = max(16, ceil(48.0 * crop.width / max(1, crop.height)).toInt())
    val tw = rw + 24
    val resized = Bitmap.createScaledBitmap(crop, rw, 48, true)
    val padded = Bitmap.createBitmap(tw, 48, Bitmap.Config.ARGB_8888)
    val edgeColor = crop.getPixel((crop.width - 1).coerceAtLeast(0), crop.height / 2)
    Canvas(padded).apply {
      drawColor(edgeColor)
      drawBitmap(resized, 0f, 0f, Paint(Paint.FILTER_BITMAP_FLAG))
    }
    if (resized !== crop) resized.recycle()
    val pixels = IntArray(tw * 48)
    try {
      padded.getPixels(pixels, 0, tw, 0, 0, tw, 48)
    } finally {
      padded.recycle()
    }

    val chw = bitmapPixelsToBgrChw(pixels, tw, 48)
    val inputName = rec.inputNames.first()
    val shape = longArrayOf(1L, 3L, 48L, tw.toLong())
    val logits = OnnxTensor.createTensor(env, FloatBuffer.wrap(chw), shape).use { tensor ->
      rec.run(mapOf(inputName to tensor)).use { results ->
        @Suppress("UNCHECKED_CAST")
        val arr = results[0].value as Array<Array<FloatArray>>
        arr[0]
      }
    }
    return ctcGreedyDecode(logits, vocab)
  }

  private fun bitmapPixelsToDetRgbChw(pixels: IntArray, w: Int, h: Int): FloatArray {
    val plane = w * h
    val out = FloatArray(3 * plane)
    val inv255 = 1f / 255f
    val invS0 = 1f / 0.229f
    val invS1 = 1f / 0.224f
    val invS2 = 1f / 0.225f
    for (i in 0 until plane) {
      val px = pixels[i]
      val r = ((px ushr 16) and 0xFF) * inv255
      val g = ((px ushr 8) and 0xFF) * inv255
      val b = (px and 0xFF) * inv255
      // Official RapidOCR/PaddleOCR det normalization: RGB ImageNet mean/std
      out[i] = (r - 0.485f) * invS0
      out[plane + i] = (g - 0.456f) * invS1
      out[2 * plane + i] = (b - 0.406f) * invS2
    }
    return out
  }

  private fun bitmapPixelsToBgrChw(pixels: IntArray, w: Int, h: Int): FloatArray {
    val plane = w * h
    val out = FloatArray(3 * plane)
    val inv127 = 1f / 127.5f
    for (i in 0 until plane) {
      val px = pixels[i]
      val r = (px ushr 16) and 0xFF
      val g = (px ushr 8) and 0xFF
      val b = px and 0xFF
      // OpenCV BGR order normalized to [-1, 1] matching (x / 255 - 0.5) / 0.5
      out[i] = b * inv127 - 1f
      out[plane + i] = g * inv127 - 1f
      out[2 * plane + i] = r * inv127 - 1f
    }
    return out
  }

  // ==================== TESTABLE PURE HELPERS ====================

  fun orderQuadPoints(pts: List<Pair<Float, Float>>): List<Pair<Float, Float>> {
    require(pts.size == 4) { "Quad must contain exactly 4 points" }
    val xSorted = pts.sortedBy { it.first }
    val left = xSorted.subList(0, 2).sortedBy { it.second }
    val right = xSorted.subList(2, 4).sortedBy { it.second }
    return listOf(left[0], right[0], right[1], left[1])
  }

  fun parseVocabFromMetadata(rawCharacterMeta: String): List<String> {
    if (rawCharacterMeta.isBlank()) return emptyList()
    val lines = rawCharacterMeta.replace("\r\n", "\n").split("\n").dropLastWhile { it.isEmpty() }
    val vocab = ArrayList<String>(lines.size + 2)
    vocab.add("blank")
    vocab.addAll(lines)
    vocab.add(" ")
    return vocab
  }

  fun ctcGreedyDecode(timeSteps: Array<FloatArray>, vocab: List<String>): Pair<String, Float> {
    if (timeSteps.isEmpty() || vocab.isEmpty()) return "" to 0f
    val sb = StringBuilder()
    var probSum = 0f
    var count = 0
    var prevIdx = -1

    for (probs in timeSteps) {
      var bestIdx = 0
      var bestVal = Float.NEGATIVE_INFINITY
      for (j in probs.indices) {
        if (probs[j] > bestVal) {
          bestVal = probs[j]
          bestIdx = j
        }
      }
      if (bestIdx != 0 && bestIdx != prevIdx && bestIdx < vocab.size) {
        sb.append(vocab[bestIdx])
        probSum += bestVal.coerceIn(0f, 1f)
        count++
      }
      prevIdx = bestIdx
    }
    val text = sb.toString().trim()
    val avgConf = if (count > 0) probSum / count else 0f
    return text to avgConf
  }
}

package com.example.multipagescreenocr.ocr

import android.content.ContentValues
import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.ImageDecoder
import android.graphics.Matrix
import android.graphics.pdf.PdfDocument
import android.graphics.pdf.PdfRenderer
import android.media.ExifInterface
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.provider.MediaStore
import com.google.mlkit.vision.common.InputImage
import com.google.mlkit.vision.text.Text
import com.google.mlkit.vision.text.TextRecognition
import com.google.mlkit.vision.text.TextRecognizer
import com.google.mlkit.vision.text.latin.TextRecognizerOptions
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.tasks.await
import kotlinx.coroutines.withContext
import java.io.File
import java.io.FileOutputStream
import java.io.OutputStream
import kotlin.math.abs
import kotlin.math.max
import kotlin.math.min

data class OcrWordBox(
  val text: String,
  val left: Float,
  val right: Float,
  val yCenter: Float,
  val height: Float
)

data class CapturedPage(
  val label: String,
  val bitmap: Bitmap
)

data class NormalizedRegion(
  val left: Float,
  val top: Float,
  val right: Float,
  val bottom: Float
) {
  fun widthPercent(): Int = ((right - left) * 100).toInt().coerceIn(1, 100)
  fun heightPercent(): Int = ((bottom - top) * 100).toInt().coerceIn(1, 100)
}

object OcrEngineCore {

  fun reconstructLayoutByCoordinates(words: List<OcrWordBox>): String {
    if (words.isEmpty()) return ""
    val sorted = words.sortedWith(compareBy<OcrWordBox> { it.yCenter }.thenBy { it.left })

    val rows = mutableListOf<MutableList<OcrWordBox>>()
    var currentRow = mutableListOf<OcrWordBox>()
    var anchorY = sorted[0].yCenter
    var tol = max(8f, sorted[0].height) * 0.65f

    for (w in sorted) {
      if (abs(w.yCenter - anchorY) <= tol) {
        currentRow.add(w)
      } else {
        rows.add(currentRow)
        currentRow = mutableListOf(w)
        anchorY = w.yCenter
        tol = max(8f, w.height) * 0.65f
      }
    }
    if (currentRow.isNotEmpty()) rows.add(currentRow)

    return rows.joinToString(separator = "\n") { row ->
      val ordered = row.sortedBy { it.left }
      val sb = StringBuilder()
      var prevRight: Float? = null
      for (w in ordered) {
        if (prevRight != null) {
          val gap = w.left - prevRight
          if (gap > max(8f, w.height) * 1.8f) {
            sb.append("    ")
          } else {
            sb.append(" ")
          }
        }
        sb.append(w.text)
        prevRight = w.right
      }
      sb.toString()
    }
  }

  fun mlKitTextToWordBoxes(result: Text): List<OcrWordBox> {
    val words = mutableListOf<OcrWordBox>()
    for (block in result.textBlocks) {
      for (line in block.lines) {
        for (el in line.elements) {
          val box = el.boundingBox ?: continue
          words.add(
            OcrWordBox(
              text = el.text,
              left = box.left.toFloat(),
              right = box.right.toFloat(),
              yCenter = (box.top + box.bottom) / 2f,
              height = max(8f, box.height().toFloat())
            )
          )
        }
      }
    }
    return words
  }

  fun removeRepeatedWatermarks(pageTexts: List<String>, minPageOccurrences: Int = 3): List<String> {
    if (pageTexts.size < minPageOccurrences) return pageTexts

    val lineCounts = mutableMapOf<String, Int>()
    val optionOrNumberRegex = Regex("""^(\([a-dA-D]\)|[0-9]+\.)""")

    for (page in pageTexts) {
      val seenOnPage = HashSet<String>()
      for (rawLine in page.lines()) {
        val norm = rawLine.trim().replace(Regex("""\s+"""), " ")
        if (norm.length >= 8 && !optionOrNumberRegex.containsMatchIn(norm)) {
          if (seenOnPage.add(norm)) {
            lineCounts[norm] = (lineCounts[norm] ?: 0) + 1
          }
        }
      }
    }

    val noiseLines = lineCounts.filterValues { it >= minPageOccurrences }.keys
    if (noiseLines.isEmpty()) return pageTexts

    return pageTexts.map { page ->
      page.lines()
        .filter { rawLine ->
          val norm = rawLine.trim().replace(Regex("""\s+"""), " ")
          norm !in noiseLines
        }
        .joinToString("\n")
    }
  }

  fun formatCombinedOutput(
    labels: List<String>,
    pageTexts: List<String>,
    includeHeaders: Boolean = true
  ): String {
    val sb = StringBuilder()
    if (!includeHeaders) {
      for (i in labels.indices) {
        val body = pageTexts.getOrNull(i).orEmpty().trim()
        if (body.isNotEmpty()) {
          if (sb.isNotEmpty()) sb.append("\n\n")
          sb.append(body)
        }
      }
      return sb.toString().trim()
    }
    for (i in labels.indices) {
      sb.appendLine("===== ${labels[i]} =====")
      val body = pageTexts.getOrNull(i).orEmpty().trim()
      sb.appendLine(if (body.isEmpty()) "[No text detected]" else body)
      sb.appendLine()
    }
    return sb.toString().trim()
  }

  fun normalizeMathGlitches(text: String): String {
    if (text.isEmpty()) return ""
    return text.replace(Regex("""(^|[\s=(,])\+\-(\s*(?:\d|[a-zA-Z(]))"""), "$1±$2")
  }

  fun looksLikeMathOrMatrix(text: String): Boolean {
    if (text.isBlank()) return false
    if (Regex("[∫∑∏√±≤≥≠∞∂∇]").containsMatchIn(text)) return true
    if (Regex("""(^|[\s=])\+\-\s*[0-9a-zA-Z(]""").containsMatchIn(text)) return true
    val lines = text.lines().map { it.trim() }.filter { it.isNotEmpty() }
    var hasSplitBracket = false
    var shortMathRows = 0
    for (l in lines) {
      val opens = l.count { it == '[' }
      val closes = l.count { it == ']' }
      if (opens != closes) hasSplitBracket = true
      if (Regex("""^[0-9a-zA-Z+\-*/=^()\[\]|\s]{1,18}$""").matches(l) && l.any { it.isDigit() }) {
        shortMathRows++
      }
    }
    val mathKeyword = Regex("""\b(matrix|determinant|integral|derivative|equation|evaluate|value of x)\b""", RegexOption.IGNORE_CASE).containsMatchIn(text)
    return (hasSplitBracket && (mathKeyword || shortMathRows >= 1)) || (mathKeyword && shortMathRows >= 2)
  }

  fun cleanExtractedText(text: String): String {
    if (text.isBlank()) return ""
    val normalized = normalizeMathGlitches(text)
    val out = mutableListOf<String>()
    var blankRun = 0
    for (raw in normalized.lines()) {
      val keepSpacing = raw.any { it in "⎡⎢⎣⎤⎥⎦" } || raw.contains("\\begin{")
      val t = if (keepSpacing) raw.trimEnd() else raw.trim().replace(Regex("""[ \t]{2,}"""), " ")
      if (t.isBlank()) {
        blankRun++
        if (blankRun <= 1 && out.isNotEmpty()) out.add("")
      } else {
        blankRun = 0
        out.add(t)
      }
    }
    return out.joinToString("\n").trim()
  }

  fun upscaleForOcr(bitmap: Bitmap, scale: Float = 2f, maxDim: Int = 3600): Bitmap {
    val maxCurr = max(bitmap.width, bitmap.height)
    if (maxCurr <= 0 || maxCurr >= maxDim) return bitmap
    val effectiveScale = min(scale, maxDim.toFloat() / maxCurr.toFloat())
    if (effectiveScale <= 1.05f) return bitmap
    val newW = max(1, (bitmap.width * effectiveScale).toInt())
    val newH = max(1, (bitmap.height * effectiveScale).toInt())
    return Bitmap.createScaledBitmap(bitmap, newW, newH, true)
  }

  fun isDarkBackgroundLuminance(bitmap: Bitmap): Boolean {
    val w = max(1, bitmap.width)
    val h = max(1, bitmap.height)
    var sumLum = 0L
    var samples = 0
    val stepX = max(1, w / 16)
    val stepY = max(1, h / 16)
    var y = stepY / 2
    while (y < h) {
      var x = stepX / 2
      while (x < w) {
        val p = bitmap.getPixel(x, y)
        val lum = (299 * Color.red(p) + 587 * Color.green(p) + 114 * Color.blue(p)) / 1000
        sumLum += lum
        samples++
        x += stepX
      }
      y += stepY
    }
    return samples > 0 && (sumLum / samples) < 105L
  }

  fun invertBitmapForLightOcr(bitmap: Bitmap): Bitmap {
    val w = bitmap.width
    val h = bitmap.height
    val total = w * h
    val px = IntArray(total)
    bitmap.getPixels(px, 0, w, 0, 0, w, h)
    for (i in 0 until total) {
      val c = px[i]
      px[i] = (0xFF shl 24) or ((255 - Color.red(c)) shl 16) or ((255 - Color.green(c)) shl 8) or (255 - Color.blue(c))
    }
    return Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888).apply {
      setPixels(px, 0, w, 0, 0, w, h)
    }
  }

  fun cropBitmapToRegion(bitmap: Bitmap, region: NormalizedRegion?): Bitmap {
    if (region == null) return bitmap
    val x = (region.left.coerceIn(0f, 0.95f) * bitmap.width).toInt()
    val y = (region.top.coerceIn(0f, 0.95f) * bitmap.height).toInt()
    val r = (region.right.coerceIn(region.left + 0.05f, 1f) * bitmap.width).toInt()
    val b = (region.bottom.coerceIn(region.top + 0.05f, 1f) * bitmap.height).toInt()
    val w = (r - x).coerceAtLeast(20).coerceAtMost(bitmap.width - x)
    val h = (b - y).coerceAtLeast(20).coerceAtMost(bitmap.height - y)
    if (x == 0 && y == 0 && w == bitmap.width && h == bitmap.height) return bitmap
    val cropped = Bitmap.createBitmap(bitmap, x, y, w, h)
    if (cropped !== bitmap) bitmap.recycle()
    return cropped
  }

  fun bitmapSignature(bitmap: Bitmap): String {
    val thumb = Bitmap.createScaledBitmap(bitmap, 16, 16, false)
    return try {
      val sb = StringBuilder(256)
      for (y in 0 until 16) {
        for (x in 0 until 16) {
          val p = thumb.getPixel(x, y)
          val gray = (Color.red(p) + Color.green(p) + Color.blue(p)) / 48
          sb.append(gray.toString(16).uppercase())
        }
      }
      sb.toString()
    } finally {
      thumb.recycle()
    }
  }

  fun enhanceNoteContrast(bitmap: Bitmap): Bitmap {
    val w = bitmap.width
    val h = bitmap.height
    val total = w * h
    val srcPx = IntArray(total)
    bitmap.getPixels(srcPx, 0, w, 0, 0, w, h)

    // Safe 1%-85% luminance histogram stretch: darkens ink cleanly without erasing large strokes
    val hist = IntArray(256)
    for (i in 0 until total) {
      val sp = srcPx[i]
      val lum = ((299 * Color.red(sp) + 587 * Color.green(sp) + 114 * Color.blue(sp)) / 1000).coerceIn(0, 255)
      hist[lum]++
    }
    val tLo = (total * 0.01f).toInt()
    val tHi = (total * 0.85f).toInt()
    var cum = 0
    var lo = 0
    var hi = 255
    var foundLo = false
    for (k in 0 until 256) {
      cum += hist[k]
      if (!foundLo && cum >= tLo) {
        lo = k
        foundLo = true
      }
      if (cum >= tHi) {
        hi = k
        break
      }
    }
    val span = hi - lo
    if (span < 25) return bitmap.copy(Bitmap.Config.ARGB_8888, false)

    val scale = 255f / span
    val lut = IntArray(256) { k -> ((k - lo) * scale).toInt().coerceIn(0, 255) }
    val outPx = IntArray(total)
    for (i in 0 until total) {
      val sp = srcPx[i]
      val r = lut[Color.red(sp)]
      val g = lut[Color.green(sp)]
      val b = lut[Color.blue(sp)]
      outPx[i] = (0xFF shl 24) or (r shl 16) or (g shl 8) or b
    }
    val out = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888)
    out.setPixels(outPx, 0, w, 0, 0, w, h)
    return out
  }

  @Volatile
  private var sharedMlKitClient: TextRecognizer? = null

  private fun getSharedClient(): TextRecognizer {
    return sharedMlKitClient ?: synchronized(this) {
      sharedMlKitClient ?: TextRecognition.getClient(TextRecognizerOptions.DEFAULT_OPTIONS).also {
        sharedMlKitClient = it
      }
    }
  }

  fun releaseIdle() {
    synchronized(this) {
      runCatching { sharedMlKitClient?.close() }
      sharedMlKitClient = null
    }
  }

  suspend fun recognizeBitmapOffline(
    bitmap: Bitmap,
    upscale2x: Boolean,
    boostInk: Boolean = false
  ): String =
    withContext(Dispatchers.Default) {
      val lightAdapted = if (isDarkBackgroundLuminance(bitmap)) invertBitmapForLightOcr(bitmap) else bitmap
      val boosted = if (boostInk) enhanceNoteContrast(lightAdapted) else lightAdapted
      val target = if (upscale2x) upscaleForOcr(boosted, scale = 2f, maxDim = 3600) else boosted
      try {
        val recognizer = getSharedClient()
        val image = InputImage.fromBitmap(target, 0)
        val result = recognizer.process(image).await()
        val words = mlKitTextToWordBoxes(result)
        val rawText = if (words.isNotEmpty()) reconstructLayoutByCoordinates(words) else result.text
        normalizeMathGlitches(rawText)
      } finally {
        if (target !== boosted) target.recycle()
        if (boosted !== lightAdapted) boosted.recycle()
        if (lightAdapted !== bitmap) lightAdapted.recycle()
      }
    }

  suspend fun savePagesAsPngToGallery(context: Context, pages: List<CapturedPage>): Int =
    withContext(Dispatchers.IO) {
      if (pages.isEmpty()) return@withContext 0
      val stamp = System.currentTimeMillis() / 1000L
      var savedCount = 0
      pages.forEachIndexed { idx, page ->
        if (page.bitmap.isRecycled) return@forEachIndexed
        val safeBase = page.label.replace(Regex("""[^a-zA-Z0-9_-]"""), "_").trim('_').ifEmpty { "capture" }.take(36)
        val fileName = "MLPocr_${stamp}_${String.format("%02d", idx + 1)}_$safeBase.png"
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
          val values = ContentValues().apply {
            put(MediaStore.Images.Media.DISPLAY_NAME, fileName)
            put(MediaStore.Images.Media.MIME_TYPE, "image/png")
            put(MediaStore.Images.Media.RELATIVE_PATH, "${Environment.DIRECTORY_PICTURES}/MLPocr")
            put(MediaStore.Images.Media.IS_PENDING, 1)
          }
          val resolver = context.contentResolver
          val uri = resolver.insert(MediaStore.Images.Media.EXTERNAL_CONTENT_URI, values) ?: return@forEachIndexed
          try {
            resolver.openOutputStream(uri)?.use { os ->
              page.bitmap.compress(Bitmap.CompressFormat.PNG, 100, os)
            }
            values.clear()
            values.put(MediaStore.Images.Media.IS_PENDING, 0)
            resolver.update(uri, values, null, null)
            savedCount++
          } catch (_: Throwable) {
            runCatching { resolver.delete(uri, null, null) }
          }
        } else {
          val baseDir = context.getExternalFilesDir(Environment.DIRECTORY_PICTURES) ?: context.filesDir
          val outDir = File(baseDir, "MLPocr").apply { mkdirs() }
          runCatching {
            FileOutputStream(File(outDir, fileName)).use { os ->
              page.bitmap.compress(Bitmap.CompressFormat.PNG, 100, os)
            }
            savedCount++
          }
        }
      }
      savedCount
    }

  suspend fun savePagesToPdf(pages: List<CapturedPage>, outputStream: OutputStream): Boolean =
    withContext(Dispatchers.IO) {
      val valid = pages.filter { !it.bitmap.isRecycled }
      if (valid.isEmpty()) return@withContext false
      val doc = PdfDocument()
      try {
        valid.forEachIndexed { idx, page ->
          val src = page.bitmap
          val maxW = 1240
          val scale = if (src.width > maxW) maxW.toFloat() / max(1, src.width).toFloat() else 1f
          val pageW = max(1, (src.width * scale).toInt())
          val pageH = max(1, (src.height * scale).toInt())
          val info = PdfDocument.PageInfo.Builder(pageW, pageH, idx + 1).create()
          val pdfPage = doc.startPage(info)
          val destRect = android.graphics.Rect(0, 0, pageW, pageH)
          pdfPage.canvas.drawBitmap(src, null, destRect, null)
          doc.finishPage(pdfPage)
        }
        doc.writeTo(outputStream)
        true
      } finally {
        doc.close()
      }
    }

  suspend fun decodeUriBitmap(context: Context, uri: Uri, maxSide: Int = 2200): Bitmap =
    withContext(Dispatchers.IO) {
      val raw = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
        val src = ImageDecoder.createSource(context.contentResolver, uri)
        ImageDecoder.decodeBitmap(src) { decoder, info, _ ->
          decoder.allocator = ImageDecoder.ALLOCATOR_SOFTWARE
          val origW = info.size.width
          val origH = info.size.height
          val maxDim = max(origW, origH)
          if (maxDim > maxSide && maxDim > 0) {
            val scale = maxSide.toFloat() / maxDim.toFloat()
            decoder.setTargetSize(max(1, (origW * scale).toInt()), max(1, (origH * scale).toInt()))
          }
        }
      } else {
        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        context.contentResolver.openInputStream(uri)?.use { BitmapFactory.decodeStream(it, null, bounds) }
        var inSample = 1
        var halfW = bounds.outWidth / 2
        var halfH = bounds.outHeight / 2
        while (halfW / inSample >= maxSide || halfH / inSample >= maxSide) {
          inSample *= 2
        }
        val opts = BitmapFactory.Options().apply { inSampleSize = inSample }
        val decoded = context.contentResolver.openInputStream(uri)?.use {
          BitmapFactory.decodeStream(it, null, opts)
        } ?: throw IllegalStateException("Could not decode selected image")
        val exifRot = context.contentResolver.openInputStream(uri)?.use { ins ->
          runCatching {
            when (ExifInterface(ins).getAttributeInt(ExifInterface.TAG_ORIENTATION, ExifInterface.ORIENTATION_NORMAL)) {
              ExifInterface.ORIENTATION_ROTATE_90 -> 90f
              ExifInterface.ORIENTATION_ROTATE_180 -> 180f
              ExifInterface.ORIENTATION_ROTATE_270 -> 270f
              else -> 0f
            }
          }.getOrDefault(0f)
        } ?: 0f
        if (exifRot != 0f) {
          val mat = Matrix().apply { postRotate(exifRot) }
          val rotated = Bitmap.createBitmap(decoded, 0, 0, decoded.width, decoded.height, mat, true)
          if (rotated !== decoded) decoded.recycle()
          rotated
        } else {
          decoded
        }
      }
      if (raw.config != Bitmap.Config.ARGB_8888) {
        val copy = raw.copy(Bitmap.Config.ARGB_8888, false)
        raw.recycle()
        copy
      } else {
        raw
      }
    }

  suspend fun renderPdfPages(context: Context, pdfUri: Uri, maxPages: Int = 50): List<CapturedPage> =
    withContext(Dispatchers.IO) {
      val out = mutableListOf<CapturedPage>()
      context.contentResolver.openFileDescriptor(pdfUri, "r")?.use { pfd ->
        PdfRenderer(pfd).use { renderer ->
          val count = min(renderer.pageCount, maxPages)
          for (i in 0 until count) {
            renderer.openPage(i).use { page ->
              val scale = max(2f, 1600f / max(1, page.width))
              val w = (page.width * scale).toInt().coerceIn(800, 2400)
              val h = (page.height * scale).toInt().coerceIn(800, 3200)
              val bmp = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888)
              val canvas = Canvas(bmp)
              canvas.drawColor(Color.WHITE)
              page.render(bmp, null, null, PdfRenderer.Page.RENDER_MODE_FOR_DISPLAY)
              out.add(CapturedPage("PDF Page ${i + 1}", bmp))
            }
          }
        }
      }
      out
    }

  fun convertTableTextToDelimited(text: String, tsv: Boolean = false): String {
    if (text.isBlank()) return ""
    val lines = text.lines()
    val mdRows = mutableListOf<List<String>>()
    val sepRegex = Regex("""^\|?\s*:?-{2,}:?\s*(\|\s*:?-{2,}:?\s*)+\|?$""")

    for (raw in lines) {
      val trimmed = raw.trim()
      if (trimmed.isEmpty() || !trimmed.contains('|')) continue
      if (sepRegex.matches(trimmed)) continue
      var inner = trimmed
      if (inner.startsWith("|")) inner = inner.drop(1)
      if (inner.endsWith("|")) inner = inner.dropLast(1)
      val cells = inner.split('|').map { it.trim() }
      if (cells.size >= 2 || cells.any { it.isNotEmpty() }) {
        mdRows.add(cells)
      }
    }

    val rows: List<List<String>> = if (mdRows.size >= 2) {
      mdRows
    } else {
      val nonEmpty = lines.map { it.trimEnd() }.filter { it.isNotBlank() }
      val hasTabs = nonEmpty.any { it.contains('\t') }
      val multiSpaceRegex = Regex("""\S\s{2,}\S""")
      val multiSpaceSplit = Regex("""\s{2,}""")
      val multiSpaceCount = nonEmpty.count { multiSpaceRegex.containsMatchIn(it) }
      nonEmpty.map { line ->
        when {
          hasTabs -> line.split('\t').map { it.trim() }
          multiSpaceCount >= 2 -> line.trim().split(multiSpaceSplit).map { it.trim() }
          else -> listOf(line.trim())
        }
      }
    }

    if (rows.isEmpty()) return ""
    val newline = "\r\n"
    return rows.joinToString(newline) { row ->
      if (tsv) {
        row.joinToString("\t") { cell -> cell.replace(Regex("""[\t\r\n]+"""), " ") }
      } else {
        row.joinToString(",") { cell ->
          if (cell.contains(',') || cell.contains('"') || cell.contains('\n') || cell.contains('\r')) {
            "\"${cell.replace("\"", "\"\"")}\""
          } else {
            cell
          }
        }
      }
    }
  }

  fun formatAsMarkdownNote(text: String): String {
    if (text.isBlank()) return ""
    var s = text.trim()
    val fenceMatch = Regex("""(?is)^```(?:markdown|md)?\s*\r?\n([\s\S]*?)\r?\n```$""").matchEntire(s)
    if (fenceMatch != null) s = fenceMatch.groupValues[1].trim()
    val out = mutableListOf<String>()
    var blankRun = 0
    for (raw in s.lines()) {
      val t = raw.trim()
      if (t.isEmpty()) {
        blankRun++
        if (blankRun <= 1 && out.isNotEmpty()) out.add("")
        continue
      }
      blankRun = 0
      val bullet = Regex("""^[•◦▪●]\s+(.+)$""").matchEntire(t)
      if (bullet != null) {
        out.add("- ${bullet.groupValues[1].trim()}")
      } else {
        out.add(raw.trimEnd())
      }
    }
    return out.joinToString("\n").trim()
  }
}

package com.example.multipagescreenocr

import com.example.multipagescreenocr.ocr.HandwritingOcrEngine
import com.example.multipagescreenocr.ocr.OcrEngineCore
import com.example.multipagescreenocr.ocr.OcrWordBox
import com.example.multipagescreenocr.ocr.VisionOcrEngine
import com.example.multipagescreenocr.update.AppUpdater
import com.example.multipagescreenocr.update.ReleaseAsset
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class OcrEngineCoreTest {

  @Test
  fun reconstructLayout_alignsRowsLeftToRight() {
    val words = listOf(
      OcrWordBox("Question", left = 90f, right = 180f, yCenter = 20f, height = 16f),
      OcrWordBox("1.", left = 10f, right = 30f, yCenter = 21f, height = 16f),
      OcrWordBox("Answer", left = 90f, right = 160f, yCenter = 60f, height = 16f),
      OcrWordBox("2.", left = 10f, right = 30f, yCenter = 59f, height = 16f)
    )
    val text = OcrEngineCore.reconstructLayoutByCoordinates(words)
    val lines = text.lines()
    assertEquals(2, lines.size)
    assertTrue(lines[0].startsWith("1.") && lines[0].contains("Question"))
    assertTrue(lines[1].startsWith("2.") && lines[1].contains("Answer"))
  }

  @Test
  fun removeRepeatedWatermarks_stripsFooterAcrossThreePages() {
    val pages = listOf(
      "Q1 content here\nCoaching Footer 99999",
      "Q2 content here\nCoaching Footer 99999",
      "Q3 content here\nCoaching Footer 99999"
    )
    val cleaned = OcrEngineCore.removeRepeatedWatermarks(pages, minPageOccurrences = 3)
    assertFalse(cleaned.joinToString("\n").contains("Coaching Footer"))
    assertTrue(cleaned[0].contains("Q1 content here"))
  }

  @Test
  fun formatCombinedOutput_formatsPagesWithHeaders() {
    val out = OcrEngineCore.formatCombinedOutput(
      labels = listOf("Page 1", "Page 2"),
      pageTexts = listOf("Hello", "")
    )
    assertTrue(out.contains("===== Page 1 =====\nHello"))
    assertTrue(out.contains("===== Page 2 =====\n[No text detected]"))

    val cleanOut = OcrEngineCore.formatCombinedOutput(
      labels = listOf("WhatsApp_Image.jpg"),
      pageTexts = listOf("Priya Patel"),
      includeHeaders = false
    )
    assertEquals("Priya Patel", cleanOut)
    assertFalse(cleanOut.contains("WhatsApp"))
  }

  @Test
  fun cleanExtractedText_normalizesSpacesAndBlankLines() {
    val dirty = "Line   one\n\n\n\nLine   two   "
    assertEquals("Line one\n\nLine two", OcrEngineCore.cleanExtractedText(dirty))
  }

  @Test
  fun isNewerVersion_comparesSemverCorrectly() {
    assertTrue(AppUpdater.isNewerVersion("1.1.0", "v1.3.0"))
    assertFalse(AppUpdater.isNewerVersion("1.3.0", "v1.3.0"))
    assertFalse(AppUpdater.isNewerVersion("1.3.0", "1.2.9"))
  }

  @Test
  fun pickApkUrlForAbis_selectsMatchingAbi() {
    val assets = listOf(
      ReleaseAsset("MultiPageScreenOCR-armeabi-v7a.apk", "https://ex/v7a.apk"),
      ReleaseAsset("MultiPageScreenOCR-arm64-v8a.apk", "https://ex/arm64.apk"),
      ReleaseAsset("MultiPageScreenOCR-x86_64.apk", "https://ex/x86_64.apk")
    )
    assertEquals("https://ex/arm64.apk", AppUpdater.pickApkUrlForAbis(assets, listOf("arm64-v8a", "armeabi-v7a")))
    assertEquals("https://ex/x86_64.apk", AppUpdater.pickApkUrlForAbis(assets, listOf("x86_64")))
  }

  @Test
  fun parseVocabFromMetadata_addsBlankFirstAndSpaceLast() {
    val vocab = HandwritingOcrEngine.parseVocabFromMetadata("a\nb\nc\n")
    assertEquals(listOf("blank", "a", "b", "c", " "), vocab)
  }

  @Test
  fun ctcGreedyDecode_collapsesRepeatsAndBlanks() {
    val vocab = HandwritingOcrEngine.parseVocabFromMetadata("h\ni\n")
    // indices: 0=blank, 1='h', 2='i', 3=' '
    val logits = arrayOf(
      floatArrayOf(0.05f, 0.90f, 0.03f, 0.02f), // h
      floatArrayOf(0.05f, 0.85f, 0.05f, 0.05f), // h (collapsed)
      floatArrayOf(0.92f, 0.03f, 0.03f, 0.02f), // blank
      floatArrayOf(0.02f, 0.03f, 0.91f, 0.04f)  // i
    )
    val (text, conf) = HandwritingOcrEngine.ctcGreedyDecode(logits, vocab)
    assertEquals("hi", text)
    assertTrue(conf > 0.85f)
  }

  @Test
  fun orderQuadPoints_ordersClockwiseTopLeftFirst() {
    val pts = listOf(Pair(100f, 50f), Pair(10f, 10f), Pair(100f, 12f), Pair(12f, 52f))
    val ordered = HandwritingOcrEngine.orderQuadPoints(pts)
    assertEquals(Pair(10f, 10f), ordered[0])
    assertEquals(Pair(100f, 12f), ordered[1])
    assertEquals(Pair(100f, 50f), ordered[2])
    assertEquals(Pair(12f, 52f), ordered[3])
  }

  @Test
  fun rankGeminiModels_prefersLatestAliasesAndExcludesTtsMedia() {
    val ranked = VisionOcrEngine.rankGeminiModels(
      listOf(
        "models/gemini-2.5-flash-preview-tts",
        "models/gemini-3.5-flash-lite",
        "models/gemini-4.2-flash",
        "models/gemini-flash-latest",
        "models/gemini-flash-lite-latest",
        "models/lyria-3.5",
        "models/nano-banana-pro-preview"
      )
    )
    assertEquals("gemini-flash-lite-latest", ranked[0])
    assertEquals("gemini-flash-latest", ranked[1])
    assertEquals("gemini-4.2-flash", ranked[2])
    assertFalse(ranked.any { it.contains("tts") || it.contains("lyria") || it.contains("nano-banana") })
  }
}

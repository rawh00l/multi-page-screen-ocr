package com.example.multipagescreenocr

import com.example.multipagescreenocr.ocr.MathFormat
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

  @Test
  fun buildOcrPrompt_supportsUnicodeLatexMarkdownAndTableModes() {
    val unicodePrompt = VisionOcrEngine.buildOcrPrompt(MathFormat.UNICODE)
    val latexPrompt = VisionOcrEngine.buildOcrPrompt(MathFormat.LATEX)
    val tablePrompt = VisionOcrEngine.buildOcrPrompt(MathFormat.TABLE)
    val mdPrompt = VisionOcrEngine.buildOcrPrompt(MathFormat.MARKDOWN)
    assertTrue(unicodePrompt.contains("matrices") && unicodePrompt.contains("NEVER use LaTeX") && unicodePrompt.contains("⎡"))
    assertTrue(latexPrompt.contains("\\begin{bmatrix}") && latexPrompt.contains("$$"))
    assertTrue(tablePrompt.contains("Markdown tables") && tablePrompt.contains("| Column 1 |"))
    assertTrue(mdPrompt.contains("Notion/Obsidian") && mdPrompt.contains("headings"))
  }

  @Test
  fun formatAsMarkdownNote_stripsOuterFenceAndNormalizesBullets() {
    val raw = "```markdown\n# Notes\n• First item\n\n\n• Second item\n```"
    val md = OcrEngineCore.formatAsMarkdownNote(raw)
    assertTrue(md.startsWith("# Notes"))
    assertTrue(md.contains("- First item") && md.contains("- Second item"))
    assertFalse(md.contains("```"))
  }

  @Test
  fun convertTableTextToDelimited_exportsCsvAndExcelTsvCleanly() {
    val md = "| Name | Score, Total | Note |\n| --- | --- | --- |\n| Rahul | 95,5 | Top |"
    val csv = OcrEngineCore.convertTableTextToDelimited(md, tsv = false)
    val tsv = OcrEngineCore.convertTableTextToDelimited(md, tsv = true)
    assertTrue(csv.contains("\"Score, Total\"") && csv.lines().size == 2)
    assertTrue(tsv.contains("Rahul\t95,5\tTop"))
  }

  @Test
  fun convertLatexMathToUnicode_expandsMatrixAndStripsDollars() {
    val raw = "If \$A = \\begin{bmatrix} 3 & -4 & 7 \\\\ 0 & -2 & 5 \\\\ 0 & 0 & 6 \\end{bmatrix}\$, value is:\n(B) \$-36\$"
    val out = VisionOcrEngine.convertLatexMathToUnicode(raw)
    assertFalse(out.contains("$"))
    assertFalse(out.contains("\\begin"))
    assertTrue(out.contains("⎡") && out.contains("⎣") && out.contains("-36"))
  }

  @Test
  fun cleanExtractedText_preservesMatrixAlignmentAndNormalizesPlusMinus() {
    val matrix = "⎡ x² - 1    4 ⎤\nx = +-2"
    val cleaned = OcrEngineCore.cleanExtractedText(matrix)
    assertTrue(cleaned.contains("    4 ⎤"))
    assertTrue(cleaned.contains("±2"))
  }

  @Test
  fun looksLikeMathOrMatrix_detectsBrokenMatricesWithoutFalsePositives() {
    val brokenMatrix = "For what value of x does the matrix equality [\nx2 - 1  4\n0  x+2\n] hold?\n(C) x = +-2"
    assertTrue(OcrEngineCore.looksLikeMathOrMatrix(brokenMatrix))
    assertFalse(OcrEngineCore.looksLikeMathOrMatrix("1. Multi page OCR test\n2. Second line output"))
  }

  @Test
  fun splitApiKeys_deduplicatesAndHandlesDelimiters() {
    val parsed = VisionOcrEngine.splitApiKeys("keyA, keyB\nkeyC;keyA\n  ")
    assertEquals(listOf("keyA", "keyB", "keyC"), parsed)
    assertTrue(VisionOcrEngine.isRetryableKeyError("HTTP 429: RESOURCE_EXHAUSTED quota exceeded"))
    assertFalse(VisionOcrEngine.isRetryableKeyError("Bad image bytes"))
  }

  @Test
  fun shouldEscalateToAiVision_keepsCleanPrintLocalAndEscalatesComplexContent() {
    val clean = OcrEngineCore.shouldEscalateToAiVision(
      localText = "The quick brown fox jumps over the lazy dog across multiple clean printed lines.",
      bitmap = null,
      mathFormat = MathFormat.UNICODE,
      translateTo = "Off",
      hasAiVisionConfigured = true
    )
    assertFalse(clean.escalate)

    val translated = OcrEngineCore.shouldEscalateToAiVision(
      localText = "Hello world",
      bitmap = null,
      mathFormat = MathFormat.UNICODE,
      translateTo = "Hindi",
      hasAiVisionConfigured = true
    )
    assertTrue(translated.escalate)

    val noAiKey = OcrEngineCore.shouldEscalateToAiVision(
      localText = "x",
      bitmap = null,
      mathFormat = MathFormat.LATEX,
      translateTo = "Hindi",
      hasAiVisionConfigured = false
    )
    assertFalse(noAiKey.escalate)
  }
}

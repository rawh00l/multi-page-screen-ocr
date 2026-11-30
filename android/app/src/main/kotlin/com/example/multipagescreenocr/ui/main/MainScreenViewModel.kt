package com.example.multipagescreenocr.ui.main

import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import android.net.Uri
import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import com.example.multipagescreenocr.data.CaptureRepository
import com.example.multipagescreenocr.ocr.CapturedPage
import com.example.multipagescreenocr.ocr.OcrEngineCore
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.stateIn
import kotlinx.coroutines.launch

data class OcrUiState(
  val queueCount: Int = 0,
  val isProcessing: Boolean = false,
  val progressText: String = "",
  val statusText: String = "Ready. Start Floating Capture over any app, or pick Images / PDF.",
  val outputText: String = "",
  val upscale2x: Boolean = true,
  val stripWatermarks: Boolean = true,
  val skipDuplicates: Boolean = true
)

class MainScreenViewModel : ViewModel() {

  private val _isProcessing = MutableStateFlow(false)
  private val _progressText = MutableStateFlow("")
  private val _statusText = MutableStateFlow("Ready. Start Floating Capture over any app, or pick Images / PDF.")
  private val _outputText = MutableStateFlow("")
  private val _upscale2x = MutableStateFlow(true)
  private val _stripWatermarks = MutableStateFlow(true)
  private val _skipDuplicates = MutableStateFlow(true)

  val uiState: StateFlow<OcrUiState> = combine(
    CaptureRepository.pages,
    _isProcessing,
    _progressText,
    _statusText,
    _outputText,
    _upscale2x,
    _stripWatermarks,
    _skipDuplicates
  ) { arr ->
    @Suppress("UNCHECKED_CAST")
    val pages = arr[0] as List<CapturedPage>
    OcrUiState(
      queueCount = pages.size,
      isProcessing = arr[1] as Boolean,
      progressText = arr[2] as String,
      statusText = arr[3] as String,
      outputText = arr[4] as String,
      upscale2x = arr[5] as Boolean,
      stripWatermarks = arr[6] as Boolean,
      skipDuplicates = arr[7] as Boolean
    )
  }.stateIn(viewModelScope, SharingStarted.WhileSubscribed(5000), OcrUiState())

  init {
    viewModelScope.launch {
      CaptureRepository.triggerBatchOcr.collect { shouldRun ->
        if (shouldRun) {
          CaptureRepository.consumeBatchOcrTrigger()
          // Run OCR automatically when user taps Done in floating bubble
        }
      }
    }
  }

  fun setUpscale2x(enabled: Boolean) { _upscale2x.value = enabled }
  fun setStripWatermarks(enabled: Boolean) { _stripWatermarks.value = enabled }
  fun setSkipDuplicates(enabled: Boolean) { _skipDuplicates.value = enabled }
  fun updateOutputText(text: String) { _outputText.value = text }

  fun clearQueue() {
    CaptureRepository.clearPages()
    _statusText.value = "Queue cleared."
  }

  fun addImages(context: Context, uris: List<Uri>) {
    if (uris.isEmpty()) return
    viewModelScope.launch {
      _isProcessing.value = true
      _statusText.value = "Loading ${uris.size} image(s)..."
      try {
        val loaded = mutableListOf<CapturedPage>()
        val base = CaptureRepository.pages.value.size
        uris.forEachIndexed { idx, uri ->
          _progressText.value = "Loading ${idx + 1}/${uris.size}"
          val bmp = OcrEngineCore.decodeUriBitmap(context, uri)
          loaded.add(CapturedPage("Image ${base + idx + 1}", bmp))
        }
        CaptureRepository.addPages(loaded)
        _statusText.value = "Added ${loaded.size} image(s) to queue. Tap 'OCR All & Copy'."
      } catch (t: Throwable) {
        _statusText.value = "Error loading images: ${t.message}"
      } finally {
        _isProcessing.value = false
        _progressText.value = ""
      }
    }
  }

  fun addPdfAndRunOcr(context: Context, pdfUri: Uri) {
    viewModelScope.launch {
      _isProcessing.value = true
      _statusText.value = "Rendering PDF pages..."
      try {
        val pages = OcrEngineCore.renderPdfPages(context, pdfUri, maxPages = 50)
        if (pages.isEmpty()) {
          _statusText.value = "Could not render pages from this PDF."
          return@launch
        }
        CaptureRepository.addPages(pages)
        runBatchOcrInternal(context)
      } catch (t: Throwable) {
        _statusText.value = "PDF error: ${t.message}"
      } finally {
        _isProcessing.value = false
        _progressText.value = ""
      }
    }
  }

  fun runBatchOcr(context: Context) {
    if (CaptureRepository.pages.value.isEmpty() || _isProcessing.value) return
    viewModelScope.launch {
      _isProcessing.value = true
      try {
        runBatchOcrInternal(context)
      } finally {
        _isProcessing.value = false
        _progressText.value = ""
      }
    }
  }

  private suspend fun runBatchOcrInternal(context: Context) {
    val pages = CaptureRepository.pages.value
    if (pages.isEmpty()) return
    val rawTexts = mutableListOf<String>()
    val labels = pages.map { it.label }

    for (i in pages.indices) {
      _progressText.value = "OCR ${i + 1}/${pages.size}"
      _statusText.value = "Running offline ML Kit OCR on ${pages[i].label} (${i + 1}/${pages.size})..."
      val txt = runCatching {
        OcrEngineCore.recognizeBitmapOffline(pages[i].bitmap, _upscale2x.value)
      }.getOrElse { "" }
      rawTexts.add(txt)
    }

    val cleaned = if (_stripWatermarks.value) {
      OcrEngineCore.removeRepeatedWatermarks(rawTexts, minPageOccurrences = 3)
    } else {
      rawTexts
    }

    val combined = OcrEngineCore.formatCombinedOutput(labels, cleaned)
    _outputText.value = combined
    if (combined.isNotBlank()) {
      copyToClipboard(context, combined)
      _statusText.value = "Done! Extracted ${pages.size} page(s) and copied ALL text to Clipboard."
    } else {
      _statusText.value = "Finished OCR on ${pages.size} page(s), but no text was detected."
    }
  }

  fun copyToClipboard(context: Context, text: String = _outputText.value) {
    if (text.isBlank()) return
    val cm = context.getSystemService(Context.CLIPBOARD_SERVICE) as ClipboardManager
    cm.setPrimaryClip(ClipData.newPlainText("Extracted OCR Text", text))
    _statusText.value = "Copied all extracted text to Clipboard!"
  }
}

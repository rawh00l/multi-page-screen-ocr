package com.example.multipagescreenocr.ui.main

import android.app.Application
import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import android.net.Uri
import androidx.lifecycle.AndroidViewModel
import androidx.lifecycle.viewModelScope
import com.example.multipagescreenocr.BuildConfig
import com.example.multipagescreenocr.data.CaptureRepository
import com.example.multipagescreenocr.ocr.CapturedPage
import com.example.multipagescreenocr.ocr.HandwritingLang
import com.example.multipagescreenocr.ocr.HandwritingOcrEngine
import com.example.multipagescreenocr.ocr.NormalizedRegion
import com.example.multipagescreenocr.ocr.OcrEngineCore
import com.example.multipagescreenocr.update.AppUpdater
import com.example.multipagescreenocr.update.ReleaseInfo
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.stateIn
import kotlinx.coroutines.launch

enum class AppThemeMode(val label: String) {
  AUTO("Auto"),
  LIGHT("Light"),
  DARK("Dark")
}

enum class OcrEngineMode(val label: String) {
  STANDARD_PRINT("Standard (Fast Print)"),
  PRO_HANDWRITING("Handwriting AI (PP-OCRv5)")
}

data class UpdateDialogState(
  val checking: Boolean = false,
  val availableRelease: ReleaseInfo? = null,
  val message: String? = null
)

data class OcrUiState(
  val pages: List<CapturedPage> = emptyList(),
  val selectedRegion: NormalizedRegion? = null,
  val isProcessing: Boolean = false,
  val progressText: String = "",
  val statusText: String = "Ready. Start Floating Capture over any app, or pick Images / PDF.",
  val outputText: String = "",
  val upscale2x: Boolean = true,
  val boostInk: Boolean = false,
  val stripWatermarks: Boolean = true,
  val skipDuplicates: Boolean = true,
  val autoResetQueue: Boolean = true,
  val appendOutput: Boolean = false,
  val autoIntervalMs: Long = 2000L,
  val maxAutoPages: Int = 15,
  val themeMode: AppThemeMode = AppThemeMode.AUTO,
  val ocrMode: OcrEngineMode = OcrEngineMode.STANDARD_PRINT,
  val handwritingLang: HandwritingLang = HandwritingLang.ENGLISH,
  val isHandwritingPackReady: Boolean = false,
  val isDownloadingPack: Boolean = false,
  val downloadProgress: Float = 0f,
  val updateState: UpdateDialogState = UpdateDialogState()
)

private data class CoreFlags(
  val upscale2x: Boolean,
  val boostInk: Boolean,
  val stripWatermarks: Boolean,
  val skipDuplicates: Boolean,
  val autoResetQueue: Boolean,
  val appendOutput: Boolean
)

private data class EnginePrefs(
  val ocrMode: OcrEngineMode,
  val handwritingLang: HandwritingLang,
  val isPackReady: Boolean,
  val isDownloading: Boolean,
  val downloadProgress: Float
)

class MainScreenViewModel(application: Application) : AndroidViewModel(application) {

  private val prefs = application.getSharedPreferences("ocr_prefs", Context.MODE_PRIVATE)

  private val initialLang = runCatching {
    HandwritingLang.valueOf(prefs.getString("hw_lang", "ENGLISH") ?: "ENGLISH")
  }.getOrDefault(HandwritingLang.ENGLISH)

  private val _isProcessing = MutableStateFlow(false)
  private val _progressText = MutableStateFlow("")
  private val _statusText = MutableStateFlow("Ready. Start Floating Capture over any app, or pick Images / PDF.")
  private val _outputText = MutableStateFlow("")
  private val _upscale2x = MutableStateFlow(true)
  private val _boostInk = MutableStateFlow(prefs.getBoolean("boost_ink", false))
  private val _stripWatermarks = MutableStateFlow(true)
  private val _skipDuplicates = MutableStateFlow(true)
  private val _autoResetQueue = MutableStateFlow(true)
  private val _appendOutput = MutableStateFlow(false)
  private val _autoIntervalMs = MutableStateFlow(2000L)
  private val _maxAutoPages = MutableStateFlow(15)
  private val _themeMode = MutableStateFlow(
    runCatching { AppThemeMode.valueOf(prefs.getString("theme", "AUTO") ?: "AUTO") }
      .getOrDefault(AppThemeMode.AUTO)
  )
  private val _ocrMode = MutableStateFlow(
    runCatching { OcrEngineMode.valueOf(prefs.getString("ocr_mode", "STANDARD_PRINT") ?: "STANDARD_PRINT") }
      .getOrDefault(OcrEngineMode.STANDARD_PRINT)
  )
  private val _handwritingLang = MutableStateFlow(initialLang)
  private val _isPackReady = MutableStateFlow(HandwritingOcrEngine.isPackInstalled(application, initialLang))
  private val _isDownloadingPack = MutableStateFlow(false)
  private val _downloadProgress = MutableStateFlow(0f)
  private val _updateState = MutableStateFlow(UpdateDialogState())

  private val coreFlagsFlow = combine(
    listOf(_upscale2x, _boostInk, _stripWatermarks, _skipDuplicates, _autoResetQueue, _appendOutput)
  ) { arr ->
    CoreFlags(
      upscale2x = arr[0],
      boostInk = arr[1],
      stripWatermarks = arr[2],
      skipDuplicates = arr[3],
      autoResetQueue = arr[4],
      appendOutput = arr[5]
    )
  }

  private val capturePrefsFlow = combine(
    _autoIntervalMs,
    _maxAutoPages,
    _themeMode
  ) { interval, maxP, theme -> Triple(interval, maxP, theme) }

  private val enginePrefsFlow = combine(
    _ocrMode,
    _handwritingLang,
    _isPackReady,
    _isDownloadingPack,
    _downloadProgress
  ) { mode, lang, ready, dl, prog ->
    EnginePrefs(mode, lang, ready, dl, prog)
  }

  val uiState: StateFlow<OcrUiState> = combine(
    listOf(
      CaptureRepository.pages,
      CaptureRepository.selectedRegion,
      _isProcessing,
      _progressText,
      _statusText,
      _outputText,
      coreFlagsFlow,
      capturePrefsFlow,
      enginePrefsFlow,
      _updateState
    )
  ) { arr ->
    @Suppress("UNCHECKED_CAST")
    val pages = arr[0] as List<CapturedPage>
    val region = arr[1] as NormalizedRegion?
    val isProc = arr[2] as Boolean
    val prog = arr[3] as String
    val status = arr[4] as String
    val out = arr[5] as String
    val flags = arr[6] as CoreFlags
    @Suppress("UNCHECKED_CAST")
    val cap = arr[7] as Triple<Long, Int, AppThemeMode>
    val eng = arr[8] as EnginePrefs
    val upd = arr[9] as UpdateDialogState

    OcrUiState(
      pages = pages,
      selectedRegion = region,
      isProcessing = isProc,
      progressText = prog,
      statusText = status,
      outputText = out,
      upscale2x = flags.upscale2x,
      boostInk = flags.boostInk,
      stripWatermarks = flags.stripWatermarks,
      skipDuplicates = flags.skipDuplicates,
      autoResetQueue = flags.autoResetQueue,
      appendOutput = flags.appendOutput,
      autoIntervalMs = cap.first,
      maxAutoPages = cap.second,
      themeMode = cap.third,
      ocrMode = eng.ocrMode,
      handwritingLang = eng.handwritingLang,
      isHandwritingPackReady = eng.isPackReady,
      isDownloadingPack = eng.isDownloading,
      downloadProgress = eng.downloadProgress,
      updateState = upd
    )
  }.stateIn(viewModelScope, SharingStarted.WhileSubscribed(5000), OcrUiState())

  fun setUpscale2x(enabled: Boolean) { _upscale2x.value = enabled }
  fun setBoostInk(enabled: Boolean) {
    _boostInk.value = enabled
    prefs.edit().putBoolean("boost_ink", enabled).apply()
  }
  fun setStripWatermarks(enabled: Boolean) { _stripWatermarks.value = enabled }
  fun setSkipDuplicates(enabled: Boolean) { _skipDuplicates.value = enabled }
  fun setAutoResetQueue(enabled: Boolean) { _autoResetQueue.value = enabled }
  fun setAppendOutput(enabled: Boolean) { _appendOutput.value = enabled }
  fun setAutoIntervalMs(ms: Long) { _autoIntervalMs.value = ms }
  fun setMaxAutoPages(pages: Int) { _maxAutoPages.value = pages.coerceIn(1, 100) }
  fun clearSelectedRegion() { CaptureRepository.setSelectedRegion(null) }
  fun updateOutputText(text: String) { _outputText.value = text }

  fun setOcrMode(context: Context, mode: OcrEngineMode) {
    _ocrMode.value = mode
    prefs.edit().putString("ocr_mode", mode.name).apply()
    val installed = HandwritingOcrEngine.isPackInstalled(context, _handwritingLang.value)
    _isPackReady.value = installed
    if (mode == OcrEngineMode.PRO_HANDWRITING && !installed) {
      _statusText.value = "Tap 'Download Handwriting Pack' (~12 MB) for offline handwritten note OCR."
    } else if (mode == OcrEngineMode.PRO_HANDWRITING) {
      _statusText.value = "Handwriting AI (PP-OCRv5 ${_handwritingLang.value.label}) active — 100% offline."
    } else {
      _statusText.value = "Standard (ML Kit) engine active."
    }
  }

  fun setHandwritingLang(context: Context, lang: HandwritingLang) {
    _handwritingLang.value = lang
    prefs.edit().putString("hw_lang", lang.name).apply()
    _isPackReady.value = HandwritingOcrEngine.isPackInstalled(context, lang)
  }

  fun downloadHandwritingPack(context: Context) {
    if (_isDownloadingPack.value) return
    val lang = _handwritingLang.value
    viewModelScope.launch {
      _isDownloadingPack.value = true
      _downloadProgress.value = 0f
      _statusText.value = "Downloading offline PP-OCRv5 Handwriting Pack (${lang.label})..."
      runCatching {
        HandwritingOcrEngine.downloadModelPack(context, lang) { step, fraction ->
          _statusText.value = step
          _downloadProgress.value = fraction
        }
      }.onSuccess {
        _isPackReady.value = true
        _ocrMode.value = OcrEngineMode.PRO_HANDWRITING
        prefs.edit().putString("ocr_mode", OcrEngineMode.PRO_HANDWRITING.name).apply()
        _statusText.value = "Handwriting AI (${lang.label}) ready! Zero API key, 100% offline."
      }.onFailure { err ->
        _isPackReady.value = HandwritingOcrEngine.isPackInstalled(context, lang)
        _statusText.value = "Model download failed: ${err.message}"
      }
      _isDownloadingPack.value = false
    }
  }

  fun removeHandwritingModels(context: Context) {
    viewModelScope.launch {
      HandwritingOcrEngine.deleteAllModels(context)
      _isPackReady.value = false
      if (_ocrMode.value == OcrEngineMode.PRO_HANDWRITING) {
        _ocrMode.value = OcrEngineMode.STANDARD_PRINT
        prefs.edit().putString("ocr_mode", OcrEngineMode.STANDARD_PRINT.name).apply()
      }
      _statusText.value = "Removed downloaded handwriting models from app storage."
    }
  }

  fun cycleThemeMode() {
    val next = when (_themeMode.value) {
      AppThemeMode.AUTO -> AppThemeMode.LIGHT
      AppThemeMode.LIGHT -> AppThemeMode.DARK
      AppThemeMode.DARK -> AppThemeMode.AUTO
    }
    _themeMode.value = next
    prefs.edit().putString("theme", next.name).apply()
  }

  fun removePageAt(index: Int) {
    CaptureRepository.removePageAt(index)
    _statusText.value = "Removed page. Remaining in queue: ${CaptureRepository.pages.value.size}"
  }

  fun clearQueue() {
    CaptureRepository.clearPages()
    _statusText.value = "Queue cleared."
  }

  fun clearOutputText() {
    _outputText.value = ""
    _statusText.value = "Output text cleared."
  }

  fun cleanOutputText() {
    if (_outputText.value.isBlank()) return
    _outputText.value = OcrEngineCore.cleanExtractedText(_outputText.value)
    _statusText.value = "Cleaned extra spaces and blank lines."
  }

  fun resetSession() {
    CaptureRepository.clearPages()
    _outputText.value = ""
    _progressText.value = ""
    _statusText.value = "Session reset. Ready for new pages!"
  }

  fun checkForUpdates() {
    viewModelScope.launch {
      _updateState.value = UpdateDialogState(checking = true, message = "Checking GitHub Releases...")
      runCatching { AppUpdater.fetchLatestRelease() }
        .onSuccess { rel ->
          val newer = AppUpdater.isNewerVersion(BuildConfig.VERSION_NAME, rel.version)
          if (newer) {
            _updateState.value = UpdateDialogState(
              availableRelease = rel,
              message = "New version ${rel.version} is available (current: v${BuildConfig.VERSION_NAME})."
            )
          } else {
            _updateState.value = UpdateDialogState(
              message = "You are on the latest version (v${BuildConfig.VERSION_NAME})."
            )
          }
        }
        .onFailure { err ->
          _updateState.value = UpdateDialogState(
            message = "Update check failed: ${err.message}"
          )
        }
    }
  }

  fun openUpdateDownload(context: Context, url: String) {
    AppUpdater.openDownloadInBrowser(context, url)
    _updateState.value = UpdateDialogState()
  }

  fun dismissUpdateDialog() {
    _updateState.value = UpdateDialogState()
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
          val cropped = OcrEngineCore.cropBitmapToRegion(bmp, CaptureRepository.selectedRegion.value)
          loaded.add(CapturedPage("Image ${base + idx + 1}", cropped))
        }
        CaptureRepository.addPages(loaded)
        _statusText.value = "Added ${loaded.size} image(s) to queue. Tap 'OCR Queue & Copy'."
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

    var useProHandwriting = _ocrMode.value == OcrEngineMode.PRO_HANDWRITING
    val lang = _handwritingLang.value
    if (useProHandwriting && !HandwritingOcrEngine.isPackInstalled(context, lang)) {
      _isDownloadingPack.value = true
      _downloadProgress.value = 0f
      val dlOk = runCatching {
        HandwritingOcrEngine.downloadModelPack(context, lang) { step, fraction ->
          _statusText.value = step
          _downloadProgress.value = fraction
        }
      }.isSuccess
      _isDownloadingPack.value = false
      _isPackReady.value = dlOk
      if (!dlOk) {
        useProHandwriting = false
        _statusText.value = "Could not download Handwriting AI pack; falling back to Standard ML Kit..."
      }
    }

    val rawTexts = mutableListOf<String>()
    val labels = pages.map { it.label }

    for (i in pages.indices) {
      _progressText.value = "OCR ${i + 1}/${pages.size}"
      val txt = if (useProHandwriting) {
        _statusText.value = "Running PP-OCRv5 Handwriting AI on ${pages[i].label} (${i + 1}/${pages.size})..."
        val src = pages[i].bitmap
        val target = if (_boostInk.value) OcrEngineCore.enhanceNoteContrast(src) else src
        try {
          val hw = runCatching {
            HandwritingOcrEngine.recognizeBitmapHandwriting(context, target, lang)
          }.getOrElse { "" }
          if (hw.isNotBlank()) hw
          else runCatching { OcrEngineCore.recognizeBitmapOffline(src, _upscale2x.value, _boostInk.value) }.getOrElse { "" }
        } finally {
          if (target !== src) target.recycle()
        }
      } else {
        _statusText.value = "Running offline ML Kit OCR on ${pages[i].label} (${i + 1}/${pages.size})..."
        runCatching {
          OcrEngineCore.recognizeBitmapOffline(pages[i].bitmap, _upscale2x.value, _boostInk.value)
        }.getOrElse { "" }
      }
      rawTexts.add(txt)
    }

    val cleaned = if (_stripWatermarks.value) {
      OcrEngineCore.removeRepeatedWatermarks(rawTexts, minPageOccurrences = 3)
    } else {
      rawTexts
    }

    val newCombined = OcrEngineCore.formatCombinedOutput(labels, cleaned)
    val finalOutput = if (_appendOutput.value && _outputText.value.isNotBlank()) {
      "${_outputText.value.trimEnd()}\n\n$newCombined"
    } else {
      newCombined
    }
    _outputText.value = finalOutput

    if (_autoResetQueue.value) {
      CaptureRepository.clearPages()
    }

    if (finalOutput.isNotBlank()) {
      copyToClipboard(context, finalOutput)
      _statusText.value = "Done! Extracted ${pages.size} page(s) & copied to Clipboard."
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

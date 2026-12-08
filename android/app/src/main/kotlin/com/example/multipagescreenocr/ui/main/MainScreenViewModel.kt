package com.example.multipagescreenocr.ui.main

import android.app.Application
import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import android.net.Uri
import android.provider.OpenableColumns
import androidx.lifecycle.AndroidViewModel
import androidx.lifecycle.viewModelScope
import com.example.multipagescreenocr.BuildConfig
import com.example.multipagescreenocr.data.CaptureRepository
import com.example.multipagescreenocr.ocr.CapturedPage
import com.example.multipagescreenocr.ocr.HandwritingLang
import com.example.multipagescreenocr.ocr.HandwritingOcrEngine
import com.example.multipagescreenocr.ocr.NormalizedRegion
import com.example.multipagescreenocr.ocr.OcrEngineCore
import com.example.multipagescreenocr.ocr.VisionOcrEngine
import com.example.multipagescreenocr.ocr.VisionProvider
import com.example.multipagescreenocr.update.AppUpdater
import com.example.multipagescreenocr.update.ReleaseInfo
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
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
  PRO_HANDWRITING("Handwriting AI (PP-OCRv5)"),
  AI_VISION("AI Vision (Gemini/Ollama)")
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
  val includePageHeaders: Boolean = false,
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
  val visionProvider: VisionProvider = VisionProvider.GEMINI,
  val visionApiKey: String = "",
  val visionEndpoint: String = "http://127.0.0.1:11434/v1/chat/completions",
  val visionModel: String = "llama3.2-vision",
  val showVisionDialog: Boolean = false,
  val updateState: UpdateDialogState = UpdateDialogState()
)

private data class CoreFlags(
  val upscale2x: Boolean,
  val boostInk: Boolean,
  val includePageHeaders: Boolean,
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

private data class VisionPrefs(
  val provider: VisionProvider,
  val apiKey: String,
  val endpoint: String,
  val model: String,
  val showDialog: Boolean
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
  private val _includePageHeaders = MutableStateFlow(prefs.getBoolean("include_headers", false))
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

  private val _visionProvider = MutableStateFlow(
    runCatching { VisionProvider.valueOf(prefs.getString("vision_provider", "GEMINI") ?: "GEMINI") }
      .getOrDefault(VisionProvider.GEMINI)
  )
  private val _visionApiKey = MutableStateFlow(prefs.getString("vision_key", "") ?: "")
  private val _visionEndpoint = MutableStateFlow(
    prefs.getString("vision_endpoint", "http://127.0.0.1:11434/v1/chat/completions")
      ?: "http://127.0.0.1:11434/v1/chat/completions"
  )
  private val _visionModel = MutableStateFlow(prefs.getString("vision_model", "llama3.2-vision") ?: "llama3.2-vision")
  private val _showVisionDialog = MutableStateFlow(false)

  private val _updateState = MutableStateFlow(UpdateDialogState())
  private var idleReleaseJob: Job? = null

  private fun scheduleIdleEngineRelease() {
    idleReleaseJob?.cancel()
    idleReleaseJob = viewModelScope.launch {
      delay(45_000L)
      HandwritingOcrEngine.releaseIdleSessions()
      OcrEngineCore.releaseIdle()
    }
  }

  override fun onCleared() {
    idleReleaseJob?.cancel()
    OcrEngineCore.releaseIdle()
    kotlinx.coroutines.runBlocking { HandwritingOcrEngine.releaseIdleSessions() }
    super.onCleared()
  }

  private val coreFlagsFlow = combine(
    listOf(_upscale2x, _boostInk, _includePageHeaders, _stripWatermarks, _skipDuplicates, _autoResetQueue, _appendOutput)
  ) { arr ->
    CoreFlags(
      upscale2x = arr[0],
      boostInk = arr[1],
      includePageHeaders = arr[2],
      stripWatermarks = arr[3],
      skipDuplicates = arr[4],
      autoResetQueue = arr[5],
      appendOutput = arr[6]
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

  private val visionPrefsFlow = combine(
    _visionProvider,
    _visionApiKey,
    _visionEndpoint,
    _visionModel,
    _showVisionDialog
  ) { p, k, e, m, s ->
    VisionPrefs(p, k, e, m, s)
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
      visionPrefsFlow,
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
    val vis = arr[9] as VisionPrefs
    val upd = arr[10] as UpdateDialogState

    OcrUiState(
      pages = pages,
      selectedRegion = region,
      isProcessing = isProc,
      progressText = prog,
      statusText = status,
      outputText = out,
      upscale2x = flags.upscale2x,
      boostInk = flags.boostInk,
      includePageHeaders = flags.includePageHeaders,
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
      visionProvider = vis.provider,
      visionApiKey = vis.apiKey,
      visionEndpoint = vis.endpoint,
      visionModel = vis.model,
      showVisionDialog = vis.showDialog,
      updateState = upd
    )
  }.stateIn(viewModelScope, SharingStarted.WhileSubscribed(5000), OcrUiState())

  fun setUpscale2x(enabled: Boolean) { _upscale2x.value = enabled }
  fun setBoostInk(enabled: Boolean) {
    _boostInk.value = enabled
    prefs.edit().putBoolean("boost_ink", enabled).apply()
  }
  fun setIncludePageHeaders(enabled: Boolean) {
    _includePageHeaders.value = enabled
    prefs.edit().putBoolean("include_headers", enabled).apply()
  }
  fun setStripWatermarks(enabled: Boolean) { _stripWatermarks.value = enabled }
  fun setSkipDuplicates(enabled: Boolean) { _skipDuplicates.value = enabled }
  fun setAutoResetQueue(enabled: Boolean) { _autoResetQueue.value = enabled }
  fun setAppendOutput(enabled: Boolean) { _appendOutput.value = enabled }
  fun setAutoIntervalMs(ms: Long) { _autoIntervalMs.value = ms }
  fun setMaxAutoPages(pages: Int) { _maxAutoPages.value = pages.coerceIn(1, 100) }
  fun clearSelectedRegion() { CaptureRepository.setSelectedRegion(null) }
  fun updateOutputText(text: String) { _outputText.value = text }

  fun openVisionDialog() { _showVisionDialog.value = true }
  fun dismissVisionDialog() { _showVisionDialog.value = false }
  fun saveVisionConfig(provider: VisionProvider, apiKey: String, endpoint: String, model: String) {
    _visionProvider.value = provider
    _visionApiKey.value = apiKey.trim()
    _visionEndpoint.value = endpoint.trim()
    _visionModel.value = model.trim()
    _ocrMode.value = OcrEngineMode.AI_VISION
    _showVisionDialog.value = false
    prefs.edit()
      .putString("vision_provider", provider.name)
      .putString("vision_key", apiKey.trim())
      .putString("vision_endpoint", endpoint.trim())
      .putString("vision_model", model.trim())
      .putString("ocr_mode", OcrEngineMode.AI_VISION.name)
      .apply()
    _statusText.value = "AI Vision (${provider.label}) active!"
  }

  fun setOcrMode(context: Context, mode: OcrEngineMode) {
    _ocrMode.value = mode
    prefs.edit().putString("ocr_mode", mode.name).apply()
    val installed = HandwritingOcrEngine.isPackInstalled(context, _handwritingLang.value)
    _isPackReady.value = installed
    when (mode) {
      OcrEngineMode.PRO_HANDWRITING -> {
        _statusText.value = if (!installed) {
          "Tap 'Download Handwriting Pack' (~12 MB) for offline handwritten note OCR."
        } else {
          "Handwriting AI (PP-OCRv5 ${_handwritingLang.value.label}) active — 100% offline."
        }
      }
      OcrEngineMode.AI_VISION -> {
        viewModelScope.launch { HandwritingOcrEngine.releaseIdleSessions() }
        if (_visionProvider.value == VisionProvider.GEMINI && _visionApiKey.value.isBlank()) {
          _showVisionDialog.value = true
          _statusText.value = "Enter your free Gemini key or Local Ollama endpoint."
        } else {
          _statusText.value = "AI Vision (${_visionProvider.value.label}) active — pro-level cursive OCR."
        }
      }
      OcrEngineMode.STANDARD_PRINT -> {
        viewModelScope.launch { HandwritingOcrEngine.releaseIdleSessions() }
        _statusText.value = "Standard (ML Kit) engine active."
      }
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

  private fun queryDisplayName(context: Context, uri: Uri, fallback: String): String {
    return runCatching {
      context.contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use { c ->
        if (c.moveToFirst()) c.getString(0)?.takeIf { it.isNotBlank() } else null
      }
    }.getOrNull() ?: fallback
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
          val label = queryDisplayName(context, uri, "Image ${base + idx + 1}")
          val bmp = OcrEngineCore.decodeUriBitmap(context, uri)
          val cropped = OcrEngineCore.cropBitmapToRegion(bmp, CaptureRepository.selectedRegion.value)
          loaded.add(CapturedPage(label, cropped))
        }
        CaptureRepository.addPages(loaded)
        _statusText.value = "✓ Selected ${loaded.size} image(s) — Tap 'OCR Queue & Copy' below!"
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

    var mode = _ocrMode.value
    val lang = _handwritingLang.value
    if (mode == OcrEngineMode.PRO_HANDWRITING && !HandwritingOcrEngine.isPackInstalled(context, lang)) {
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
        mode = OcrEngineMode.STANDARD_PRINT
        _statusText.value = "Could not download Handwriting AI pack; falling back to Standard ML Kit..."
      }
    }

    if (mode == OcrEngineMode.AI_VISION && _visionProvider.value == VisionProvider.GEMINI && _visionApiKey.value.isBlank()) {
      _showVisionDialog.value = true
      _statusText.value = "Please enter your free Gemini API key or switch engine."
      return
    }

    val rawTexts = mutableListOf<String>()
    val labels = pages.map { it.label }
    var lastOcrError: String? = null
    idleReleaseJob?.cancel()

    for (i in pages.indices) {
      _progressText.value = "OCR ${i + 1}/${pages.size}"
      val txt = when (mode) {
        OcrEngineMode.AI_VISION -> {
          _statusText.value = "Running AI Vision on ${pages[i].label} (${i + 1}/${pages.size})..."
          runCatching {
            VisionOcrEngine.recognizeBitmapVision(
              bitmap = pages[i].bitmap,
              provider = _visionProvider.value,
              apiKey = _visionApiKey.value,
              customEndpoint = _visionEndpoint.value,
              customModel = _visionModel.value
            )
          }.getOrElse { err ->
            lastOcrError = "AI Vision error: ${err.message}"
            ""
          }
        }
        OcrEngineMode.PRO_HANDWRITING -> {
          _statusText.value = "Running PP-OCRv5 Handwriting AI on ${pages[i].label} (${i + 1}/${pages.size})..."
          val src = pages[i].bitmap
          val target = if (_boostInk.value) OcrEngineCore.enhanceNoteContrast(src) else src
          try {
            var hwErr: String? = null
            val hw = runCatching {
              HandwritingOcrEngine.recognizeBitmapHandwriting(context, target, lang)
            }.getOrElse { err ->
              hwErr = err.message
              lastOcrError = "Handwriting AI error: ${err.message}"
              ""
            }
            if (hw.isNotBlank()) {
              hw
            } else if (lang != HandwritingLang.DEVANAGARI) {
              // ML Kit is Latin-script only; skip fallback when Devanagari was explicitly chosen
              runCatching {
                OcrEngineCore.recognizeBitmapOffline(src, _upscale2x.value, _boostInk.value)
              }.getOrElse { err ->
                if (hwErr != null) lastOcrError = "Handwriting AI error: $hwErr"
                else lastOcrError = "Fallback OCR error: ${err.message}"
                ""
              }
            } else {
              ""
            }
          } finally {
            if (target !== src) target.recycle()
          }
        }
        OcrEngineMode.STANDARD_PRINT -> {
          _statusText.value = "Running offline ML Kit OCR on ${pages[i].label} (${i + 1}/${pages.size})..."
          runCatching {
            OcrEngineCore.recognizeBitmapOffline(pages[i].bitmap, _upscale2x.value, _boostInk.value)
          }.getOrElse { err ->
            lastOcrError = "ML Kit OCR error: ${err.message}"
            ""
          }
        }
      }
      rawTexts.add(txt)
    }
    scheduleIdleEngineRelease()

    val cleaned = if (_stripWatermarks.value) {
      OcrEngineCore.removeRepeatedWatermarks(rawTexts, minPageOccurrences = 3)
    } else {
      rawTexts
    }

    val newCombined = OcrEngineCore.formatCombinedOutput(
      labels = labels,
      pageTexts = cleaned,
      includeHeaders = _includePageHeaders.value
    )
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
      _statusText.value = lastOcrError ?: "No text detected on ${pages.size} page(s). Try Handwriting AI or AI Vision!"
    }
  }

  fun copyToClipboard(context: Context, text: String = _outputText.value) {
    if (text.isBlank()) return
    val cm = context.getSystemService(Context.CLIPBOARD_SERVICE) as ClipboardManager
    cm.setPrimaryClip(ClipData.newPlainText("Extracted OCR Text", text))
    _statusText.value = "Copied all extracted text to Clipboard!"
  }
}

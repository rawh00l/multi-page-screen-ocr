package com.example.multipagescreenocr.ui.main

import android.app.Application
import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import android.net.Uri
import androidx.lifecycle.AndroidViewModel
import androidx.lifecycle.viewModelScope
import com.example.multipagescreenocr.BuildConfig
import com.example.multipagescreenocr.capture.AutoScrollAccessibilityService
import com.example.multipagescreenocr.capture.PageTurnMode
import com.example.multipagescreenocr.data.CaptureRepository
import com.example.multipagescreenocr.ocr.CapturedPage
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

data class UpdateDialogState(
  val checking: Boolean = false,
  val downloading: Boolean = false,
  val downloadProgress: Int = 0,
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
  val stripWatermarks: Boolean = true,
  val skipDuplicates: Boolean = true,
  val autoResetQueue: Boolean = true,
  val appendOutput: Boolean = false,
  val autoIntervalMs: Long = 2000L,
  val pageTurnMode: PageTurnMode = PageTurnMode.SCROLL_DOWN,
  val maxAutoPages: Int = 10,
  val accessibilityConnected: Boolean = false,
  val themeMode: AppThemeMode = AppThemeMode.AUTO,
  val updateState: UpdateDialogState = UpdateDialogState()
)

class MainScreenViewModel(application: Application) : AndroidViewModel(application) {

  private val prefs = application.getSharedPreferences("ocr_prefs", Context.MODE_PRIVATE)

  private val _isProcessing = MutableStateFlow(false)
  private val _progressText = MutableStateFlow("")
  private val _statusText = MutableStateFlow("Ready. Start Floating Capture over any app, or pick Images / PDF.")
  private val _outputText = MutableStateFlow("")
  private val _upscale2x = MutableStateFlow(true)
  private val _stripWatermarks = MutableStateFlow(true)
  private val _skipDuplicates = MutableStateFlow(true)
  private val _autoResetQueue = MutableStateFlow(true)
  private val _appendOutput = MutableStateFlow(false)
  private val _autoIntervalMs = MutableStateFlow(2000L)
  private val _pageTurnMode = MutableStateFlow(PageTurnMode.SCROLL_DOWN)
  private val _maxAutoPages = MutableStateFlow(10)
  private val _accessibilityConnected = MutableStateFlow(AutoScrollAccessibilityService.isServiceConnected())
  private val _themeMode = MutableStateFlow(
    runCatching { AppThemeMode.valueOf(prefs.getString("theme", "AUTO") ?: "AUTO") }
      .getOrDefault(AppThemeMode.AUTO)
  )
  private val _updateState = MutableStateFlow(UpdateDialogState())

  private val coreFlagsFlow = combine(
    _upscale2x,
    _stripWatermarks,
    _skipDuplicates,
    _autoResetQueue,
    _appendOutput
  ) { u, s, d, r, a -> listOf(u, s, d, r, a) }

  private val capturePrefsFlow = combine(
    _autoIntervalMs,
    _pageTurnMode,
    _maxAutoPages,
    _accessibilityConnected,
    _themeMode
  ) { interval, mode, maxP, acc, theme ->
    arrayOf<Any>(interval, mode, maxP, acc, theme)
  }

  val uiState: StateFlow<OcrUiState> = combine(
    CaptureRepository.pages,
    CaptureRepository.selectedRegion,
    _isProcessing,
    _progressText,
    _statusText,
    _outputText,
    coreFlagsFlow,
    capturePrefsFlow,
    _updateState
  ) { arr ->
    @Suppress("UNCHECKED_CAST")
    val pages = arr[0] as List<CapturedPage>
    val region = arr[1] as NormalizedRegion?
    val isProc = arr[2] as Boolean
    val prog = arr[3] as String
    val status = arr[4] as String
    val out = arr[5] as String
    @Suppress("UNCHECKED_CAST")
    val flags = arr[6] as List<Boolean>
    @Suppress("UNCHECKED_CAST")
    val cap = arr[7] as Array<Any>
    val upd = arr[8] as UpdateDialogState

    OcrUiState(
      pages = pages,
      selectedRegion = region,
      isProcessing = isProc,
      progressText = prog,
      statusText = status,
      outputText = out,
      upscale2x = flags[0],
      stripWatermarks = flags[1],
      skipDuplicates = flags[2],
      autoResetQueue = flags[3],
      appendOutput = flags[4],
      autoIntervalMs = cap[0] as Long,
      pageTurnMode = cap[1] as PageTurnMode,
      maxAutoPages = cap[2] as Int,
      accessibilityConnected = cap[3] as Boolean,
      themeMode = cap[4] as AppThemeMode,
      updateState = upd
    )
  }.stateIn(viewModelScope, SharingStarted.WhileSubscribed(5000), OcrUiState())

  fun refreshAccessibilityStatus() {
    _accessibilityConnected.value = AutoScrollAccessibilityService.isServiceConnected()
  }

  fun setUpscale2x(enabled: Boolean) { _upscale2x.value = enabled }
  fun setStripWatermarks(enabled: Boolean) { _stripWatermarks.value = enabled }
  fun setSkipDuplicates(enabled: Boolean) { _skipDuplicates.value = enabled }
  fun setAutoResetQueue(enabled: Boolean) { _autoResetQueue.value = enabled }
  fun setAppendOutput(enabled: Boolean) { _appendOutput.value = enabled }
  fun setAutoIntervalMs(ms: Long) { _autoIntervalMs.value = ms }
  fun setPageTurnMode(mode: PageTurnMode) { _pageTurnMode.value = mode }
  fun setMaxAutoPages(pages: Int) { _maxAutoPages.value = pages.coerceIn(1, 100) }
  fun clearSelectedRegion() { CaptureRepository.setSelectedRegion(null) }
  fun updateOutputText(text: String) { _outputText.value = text }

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

  fun checkForUpdates(silentIfUpToDate: Boolean = false) {
    viewModelScope.launch {
      if (!silentIfUpToDate) {
        _updateState.value = UpdateDialogState(checking = true, message = "Checking GitHub Releases...")
      }
      runCatching { AppUpdater.fetchLatestRelease() }
        .onSuccess { rel ->
          val newer = AppUpdater.isNewerVersion(BuildConfig.VERSION_NAME, rel.version)
          if (newer) {
            _updateState.value = UpdateDialogState(
              availableRelease = rel,
              message = "New version ${rel.version} is available (current: v${BuildConfig.VERSION_NAME})."
            )
          } else if (!silentIfUpToDate) {
            _updateState.value = UpdateDialogState(
              message = "You are on the latest version (v${BuildConfig.VERSION_NAME})."
            )
          }
        }
        .onFailure { err ->
          if (!silentIfUpToDate) {
            _updateState.value = UpdateDialogState(
              message = "Update check failed: ${err.message}"
            )
          }
        }
    }
  }

  fun downloadAndInstallUpdate(context: Context, apkUrl: String) {
    viewModelScope.launch {
      _updateState.value = _updateState.value.copy(downloading = true, downloadProgress = 0, message = "Downloading APK...")
      runCatching {
        AppUpdater.downloadAndInstallApk(context, apkUrl) { pct ->
          _updateState.value = _updateState.value.copy(downloadProgress = pct, message = "Downloading APK... $pct%")
        }
      }.onSuccess {
        _updateState.value = UpdateDialogState()
      }.onFailure { err ->
        _updateState.value = _updateState.value.copy(
          downloading = false,
          message = "Download failed: ${err.message}"
        )
      }
    }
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

package com.example.multipagescreenocr.ui.main

import android.app.Application
import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import android.media.AudioAttributes
import android.media.AudioFormat
import android.media.AudioTrack
import android.net.Uri
import android.provider.OpenableColumns
import android.widget.Toast
import androidx.lifecycle.AndroidViewModel
import androidx.lifecycle.viewModelScope
import kotlin.math.PI
import kotlin.math.exp
import kotlin.math.roundToInt
import kotlin.math.sin
import com.example.multipagescreenocr.BuildConfig
import com.example.multipagescreenocr.data.CaptureRepository
import com.example.multipagescreenocr.ocr.CapturedPage
import com.example.multipagescreenocr.ocr.ImageSaveFormat
import com.example.multipagescreenocr.ocr.NormalizedRegion
import com.example.multipagescreenocr.ocr.MathFormat
import com.example.multipagescreenocr.ocr.OfflineScriptMode
import com.example.multipagescreenocr.ocr.OcrEngineCore
import com.example.multipagescreenocr.ocr.VisionOcrEngine
import com.example.multipagescreenocr.ocr.VisionProvider
import com.example.multipagescreenocr.update.AppUpdater
import com.example.multipagescreenocr.update.ReleaseInfo
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.stateIn
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.io.File

enum class AppThemeMode(val label: String) {
  AUTO("Auto"),
  LIGHT("Light"),
  DARK("Dark")
}

enum class OcrEngineMode(val label: String) {
  SMART_AUTO("Smart Auto (Hardware First)"),
  STANDARD_PRINT("Local Hardware Only"),
  AI_VISION("AI Vision Always")
}

enum class CaptureGoal(val label: String) {
  OCR("Extract Text (OCR)"),
  IMAGES_ONLY("Save Images Only")
}

enum class FriendlyAlertAction {
  DISMISS,
  OPEN_VISION_SETUP,
  SWITCH_TO_OFFLINE,
  SWITCH_TO_VISION,
  SWITCH_TO_VISION_LATEX
}

data class FriendlyAlertState(
  val title: String,
  val message: String,
  val primaryLabel: String = "OK",
  val primaryAction: FriendlyAlertAction = FriendlyAlertAction.DISMISS,
  val secondaryLabel: String? = null,
  val secondaryAction: FriendlyAlertAction? = null
)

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
  val streamingStatus: String = "",
  val outputText: String = "",
  val upscale2x: Boolean = true,
  val boostInk: Boolean = false,
  val includePageHeaders: Boolean = false,
  val stripWatermarks: Boolean = true,
  val skipDuplicates: Boolean = true,
  val autoResetQueue: Boolean = true,
  val appendOutput: Boolean = false,
  val mathLatex: Boolean = false,
  val tableMode: Boolean = false,
  val markdownMode: Boolean = false,
  val savePngs: Boolean = false,
  val captureGoal: CaptureGoal = CaptureGoal.OCR,
  val imageSaveFormat: ImageSaveFormat = ImageSaveFormat.PNG,
  val autoIntervalMs: Long = 2000L,
  val maxAutoPages: Int = 15,
  val themeMode: AppThemeMode = AppThemeMode.AUTO,
  val ocrMode: OcrEngineMode = OcrEngineMode.SMART_AUTO,
  val visionProvider: VisionProvider = VisionProvider.GEMINI,
  val visionApiKey: String = "",
  val visionEndpoint: String = "http://127.0.0.1:11434/v1/chat/completions",
  val visionModel: String = "llama3.2-vision",
  val showVisionDialog: Boolean = false,
  val friendlyAlert: FriendlyAlertState? = null,
  val updateNotificationsEnabled: Boolean = true,
  val showWhatsNewBadge: Boolean = false,
  val bannerUpdateRelease: ReleaseInfo? = null,
  val updateState: UpdateDialogState = UpdateDialogState(),
  val editorFontSp: Float = 13.5f,
  val showGuidedHighlights: Boolean = true,
  val keepScreenAwake: Boolean = false,
  val workNotifyEnabled: Boolean = true,
  val workSoundEnabled: Boolean = true,
  val workSoundVolume: Int = 75,
  val translateTo: String = "Off",
  val scanQrBarcodes: Boolean = true,
  val offlineDevanagari: Boolean = false,
  val autoBorderCrop: Boolean = false,
  val lastExtractedPages: List<CapturedPage> = emptyList()
)

private data class CoreFlags(
  val upscale2x: Boolean,
  val boostInk: Boolean,
  val includePageHeaders: Boolean,
  val stripWatermarks: Boolean,
  val skipDuplicates: Boolean,
  val autoResetQueue: Boolean,
  val appendOutput: Boolean,
  val mathLatex: Boolean,
  val tableMode: Boolean,
  val markdownMode: Boolean,
  val savePngs: Boolean
)

private data class VisionPrefs(
  val provider: VisionProvider,
  val apiKey: String,
  val endpoint: String,
  val model: String,
  val showDialog: Boolean
)

private data class UpdatePrefs(
  val notifyEnabled: Boolean,
  val showWhatsNewBadge: Boolean,
  val bannerRelease: ReleaseInfo?,
  val dialogState: UpdateDialogState,
  val friendlyAlert: FriendlyAlertState?
)

private data class ExtraSettingsPrefs(
  val editorFontSp: Float,
  val showGuidedHighlights: Boolean,
  val keepScreenAwake: Boolean,
  val workNotifyEnabled: Boolean,
  val workSoundEnabled: Boolean,
  val workSoundVolume: Int,
  val translateTo: String,
  val scanQrBarcodes: Boolean,
  val offlineDevanagari: Boolean,
  val autoBorderCrop: Boolean,
  val captureGoal: CaptureGoal,
  val imageSaveFormat: ImageSaveFormat,
  val streamingStatus: String
)

class MainScreenViewModel(application: Application) : AndroidViewModel(application) {

  private val prefs = application.getSharedPreferences("ocr_prefs", Context.MODE_PRIVATE)

  private val savedKeyInit = prefs.getString("vision_key", "") ?: ""
  private val rawSavedMode = prefs.getString("ocr_mode", "SMART_AUTO") ?: "SMART_AUTO"
  private val initialOcrMode = when (rawSavedMode) {
    "SMART_AUTO" -> OcrEngineMode.SMART_AUTO
    "AI_VISION" -> OcrEngineMode.AI_VISION
    "PRO_HANDWRITING" -> if (savedKeyInit.isNotBlank()) OcrEngineMode.AI_VISION else OcrEngineMode.SMART_AUTO
    "STANDARD_PRINT" -> OcrEngineMode.STANDARD_PRINT
    else -> OcrEngineMode.SMART_AUTO
  }

  private val _isProcessing = MutableStateFlow(false)
  private val _progressText = MutableStateFlow("")
  private val _streamingStatus = MutableStateFlow("")
  private val _statusText = MutableStateFlow("Ready. Start Floating Capture over any app, or pick Images / PDF.")
  private val _outputText = MutableStateFlow("")
  private val _upscale2x = MutableStateFlow(true)
  private val _boostInk = MutableStateFlow(prefs.getBoolean("boost_ink", false))
  private val _includePageHeaders = MutableStateFlow(prefs.getBoolean("include_headers", false))
  private val _stripWatermarks = MutableStateFlow(true)
  private val _skipDuplicates = MutableStateFlow(true)
  private val _autoResetQueue = MutableStateFlow(true)
  private val _appendOutput = MutableStateFlow(false)
  private val _mathLatex = MutableStateFlow(prefs.getBoolean("math_latex", false))
  private val _tableMode = MutableStateFlow(prefs.getBoolean("table_mode", false))
  private val _markdownMode = MutableStateFlow(prefs.getBoolean("markdown_mode", false))
  private val _savePngs = MutableStateFlow(prefs.getBoolean("save_pngs", false))
  private val _autoIntervalMs = MutableStateFlow(2000L)
  private val _maxAutoPages = MutableStateFlow(15)
  private val _themeMode = MutableStateFlow(
    runCatching { AppThemeMode.valueOf(prefs.getString("theme", "AUTO") ?: "AUTO") }
      .getOrDefault(AppThemeMode.AUTO)
  )
  private val _ocrMode = MutableStateFlow(initialOcrMode)

  private val _visionProvider = MutableStateFlow(
    runCatching { VisionProvider.valueOf(prefs.getString("vision_provider", "GEMINI") ?: "GEMINI") }
      .getOrDefault(VisionProvider.GEMINI)
  )
  private val _visionApiKey = MutableStateFlow(savedKeyInit)
  private val _visionEndpoint = MutableStateFlow(
    prefs.getString("vision_endpoint", "http://127.0.0.1:11434/v1/chat/completions")
      ?: "http://127.0.0.1:11434/v1/chat/completions"
  )
  private val _visionModel = MutableStateFlow(prefs.getString("vision_model", "llama3.2-vision") ?: "llama3.2-vision")
  private val _showVisionDialog = MutableStateFlow(false)
  private val _friendlyAlert = MutableStateFlow<FriendlyAlertState?>(null)
  private val _updateNotificationsEnabled = MutableStateFlow(prefs.getBoolean("update_notify", true))
  private val _showWhatsNewBadge = MutableStateFlow(
    (prefs.getString("last_seen_version", "") ?: "") != com.example.multipagescreenocr.BuildConfig.VERSION_NAME
  )
  private val _bannerUpdateRelease = MutableStateFlow<ReleaseInfo?>(null)
  private val _updateState = MutableStateFlow(UpdateDialogState())
  private val _editorFontSp = MutableStateFlow(prefs.getFloat("editor_font_sp", 13.5f).coerceIn(11f, 20f))
  private val _showGuidedHighlights = MutableStateFlow(prefs.getBoolean("show_guided_highlights", true))
  private val _keepScreenAwake = MutableStateFlow(prefs.getBoolean("keep_screen_awake", false))
  private val _workNotifyEnabled = MutableStateFlow(prefs.getBoolean("work_notify", true))
  private val _workSoundEnabled = MutableStateFlow(prefs.getBoolean("work_sound", true))
  private val _workSoundVolume = MutableStateFlow(prefs.getInt("work_sound_vol", 75).coerceIn(0, 100))
  private val _translateTo = MutableStateFlow(prefs.getString("translate_to", "Off") ?: "Off")
  private val _scanQrBarcodes = MutableStateFlow(prefs.getBoolean("scan_qr", true))
  private val _offlineDevanagari = MutableStateFlow(prefs.getBoolean("offline_devanagari", false))
  private val _autoBorderCrop = MutableStateFlow(prefs.getBoolean("auto_border_crop", false))
  private val _captureGoal = MutableStateFlow(
    runCatching { CaptureGoal.valueOf(prefs.getString("capture_goal", "OCR") ?: "OCR") }.getOrDefault(CaptureGoal.OCR)
  )
  private val _imageSaveFormat = MutableStateFlow(
    runCatching { ImageSaveFormat.valueOf(prefs.getString("image_save_format", "PNG") ?: "PNG") }.getOrDefault(ImageSaveFormat.PNG)
  )
  private val _lastExtractedPages = MutableStateFlow<List<CapturedPage>>(emptyList())
  private var idleReleaseJob: Job? = null

  init {
    // Reclaim any legacy downloaded PP-OCRv5 models automatically from prior builds
    viewModelScope.launch(Dispatchers.IO) {
      runCatching {
        File(application.filesDir, "handwriting_models").takeIf { it.exists() }?.deleteRecursively()
      }
    }
  }

  private fun scheduleIdleEngineRelease() {
    idleReleaseJob?.cancel()
    idleReleaseJob = viewModelScope.launch {
      delay(45_000L)
      OcrEngineCore.releaseIdle()
    }
  }

  private fun clearLastExtractedSnapshots() {
    val old = _lastExtractedPages.value
    _lastExtractedPages.value = emptyList()
    old.forEach { if (!it.bitmap.isRecycled) runCatching { it.bitmap.recycle() } }
  }

  override fun onCleared() {
    idleReleaseJob?.cancel()
    clearLastExtractedSnapshots()
    OcrEngineCore.releaseIdle()
    super.onCleared()
  }

  private val coreFlagsFlow = combine(
    listOf(_upscale2x, _boostInk, _includePageHeaders, _stripWatermarks, _skipDuplicates, _autoResetQueue, _appendOutput, _mathLatex, _tableMode, _markdownMode, _savePngs)
  ) { arr ->
    CoreFlags(
      upscale2x = arr[0],
      boostInk = arr[1],
      includePageHeaders = arr[2],
      stripWatermarks = arr[3],
      skipDuplicates = arr[4],
      autoResetQueue = arr[5],
      appendOutput = arr[6],
      mathLatex = arr[7],
      tableMode = arr[8],
      markdownMode = arr[9],
      savePngs = arr[10]
    )
  }

  private val capturePrefsFlow = combine(
    _autoIntervalMs,
    _maxAutoPages,
    _themeMode,
    _ocrMode
  ) { interval, maxP, theme, mode ->
    arrayOf<Any>(interval, maxP, theme, mode)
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

  private val updatePrefsFlow = combine(
    _updateNotificationsEnabled,
    _showWhatsNewBadge,
    _bannerUpdateRelease,
    _updateState,
    _friendlyAlert
  ) { notify, whatsNew, banner, upd, alert ->
    UpdatePrefs(notify, whatsNew, banner, upd, alert)
  }

  private val extraSettingsFlow = combine<Any, ExtraSettingsPrefs>(
    listOf(_editorFontSp, _showGuidedHighlights, _keepScreenAwake, _workNotifyEnabled, _workSoundEnabled, _workSoundVolume, _translateTo, _scanQrBarcodes, _offlineDevanagari, _autoBorderCrop, _captureGoal, _imageSaveFormat, _streamingStatus)
  ) { arr ->
    ExtraSettingsPrefs(
      editorFontSp = arr[0] as Float,
      showGuidedHighlights = arr[1] as Boolean,
      keepScreenAwake = arr[2] as Boolean,
      workNotifyEnabled = arr[3] as Boolean,
      workSoundEnabled = arr[4] as Boolean,
      workSoundVolume = arr[5] as Int,
      translateTo = arr[6] as String,
      scanQrBarcodes = arr[7] as Boolean,
      offlineDevanagari = arr[8] as Boolean,
      autoBorderCrop = arr[9] as Boolean,
      captureGoal = arr[10] as CaptureGoal,
      imageSaveFormat = arr[11] as ImageSaveFormat,
      streamingStatus = arr[12] as String
    )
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
      visionPrefsFlow,
      updatePrefsFlow,
      extraSettingsFlow,
      _lastExtractedPages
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
    val cap = arr[7] as Array<Any>
    val vis = arr[8] as VisionPrefs
    val upd = arr[9] as UpdatePrefs
    val ext = arr[10] as ExtraSettingsPrefs
    @Suppress("UNCHECKED_CAST")
    val lastSnaps = arr[11] as List<CapturedPage>

    OcrUiState(
      pages = pages,
      selectedRegion = region,
      isProcessing = isProc,
      progressText = prog,
      statusText = status,
      streamingStatus = ext.streamingStatus,
      outputText = out,
      upscale2x = flags.upscale2x,
      boostInk = flags.boostInk,
      includePageHeaders = flags.includePageHeaders,
      stripWatermarks = flags.stripWatermarks,
      skipDuplicates = flags.skipDuplicates,
      autoResetQueue = flags.autoResetQueue,
      appendOutput = flags.appendOutput,
      mathLatex = flags.mathLatex,
      tableMode = flags.tableMode,
      markdownMode = flags.markdownMode,
      savePngs = flags.savePngs,
      captureGoal = ext.captureGoal,
      imageSaveFormat = ext.imageSaveFormat,
      autoIntervalMs = cap[0] as Long,
      maxAutoPages = cap[1] as Int,
      themeMode = cap[2] as AppThemeMode,
      ocrMode = cap[3] as OcrEngineMode,
      visionProvider = vis.provider,
      visionApiKey = vis.apiKey,
      visionEndpoint = vis.endpoint,
      visionModel = vis.model,
      showVisionDialog = vis.showDialog,
      friendlyAlert = upd.friendlyAlert,
      updateNotificationsEnabled = upd.notifyEnabled,
      showWhatsNewBadge = upd.showWhatsNewBadge,
      bannerUpdateRelease = upd.bannerRelease,
      updateState = upd.dialogState,
      editorFontSp = ext.editorFontSp,
      showGuidedHighlights = ext.showGuidedHighlights,
      keepScreenAwake = ext.keepScreenAwake,
      workNotifyEnabled = ext.workNotifyEnabled,
      workSoundEnabled = ext.workSoundEnabled,
      workSoundVolume = ext.workSoundVolume,
      translateTo = ext.translateTo,
      scanQrBarcodes = ext.scanQrBarcodes,
      offlineDevanagari = ext.offlineDevanagari,
      autoBorderCrop = ext.autoBorderCrop,
      lastExtractedPages = lastSnaps
    )
  }.stateIn(viewModelScope, SharingStarted.WhileSubscribed(5000), OcrUiState())

  fun markWhatsNewSeen() {
    _showWhatsNewBadge.value = false
    prefs.edit().putString("last_seen_version", com.example.multipagescreenocr.BuildConfig.VERSION_NAME).apply()
  }

  fun setUpscale2x(enabled: Boolean) { _upscale2x.value = enabled }
  fun setBoostInk(enabled: Boolean) {
    _boostInk.value = enabled
    prefs.edit().putBoolean("boost_ink", enabled).apply()
  }
  fun setIncludePageHeaders(enabled: Boolean) {
    _includePageHeaders.value = enabled
    prefs.edit().putBoolean("include_headers", enabled).apply()
  }
  fun setMathLatex(enabled: Boolean) {
    _mathLatex.value = enabled
    prefs.edit().putBoolean("math_latex", enabled).apply()
    if (enabled) {
      if (_tableMode.value) {
        _tableMode.value = false
        prefs.edit().putBoolean("table_mode", false).apply()
      }
      if (_markdownMode.value) {
        _markdownMode.value = false
        prefs.edit().putBoolean("markdown_mode", false).apply()
      }
      if (_ocrMode.value == OcrEngineMode.STANDARD_PRINT) {
        setOcrMode(OcrEngineMode.SMART_AUTO)
      }
    }
  }
  fun setTableMode(enabled: Boolean) {
    _tableMode.value = enabled
    prefs.edit().putBoolean("table_mode", enabled).apply()
    if (enabled) {
      if (_mathLatex.value) {
        _mathLatex.value = false
        prefs.edit().putBoolean("math_latex", false).apply()
      }
      if (_markdownMode.value) {
        _markdownMode.value = false
        prefs.edit().putBoolean("markdown_mode", false).apply()
      }
      if (_ocrMode.value == OcrEngineMode.STANDARD_PRINT) {
        setOcrMode(OcrEngineMode.SMART_AUTO)
      }
    }
  }
  fun setMarkdownMode(enabled: Boolean) {
    _markdownMode.value = enabled
    prefs.edit().putBoolean("markdown_mode", enabled).apply()
    if (enabled) {
      if (_mathLatex.value) {
        _mathLatex.value = false
        prefs.edit().putBoolean("math_latex", false).apply()
      }
      if (_tableMode.value) {
        _tableMode.value = false
        prefs.edit().putBoolean("table_mode", false).apply()
      }
      if (_ocrMode.value == OcrEngineMode.STANDARD_PRINT) {
        setOcrMode(OcrEngineMode.SMART_AUTO)
      }
    }
  }
  fun setSavePngs(enabled: Boolean) {
    _savePngs.value = enabled
    prefs.edit().putBoolean("save_pngs", enabled).apply()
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
  fun setCaptureGoal(goal: CaptureGoal) {
    _captureGoal.value = goal
    prefs.edit().putString("capture_goal", goal.name).apply()
    _statusText.value = if (goal == CaptureGoal.IMAGES_ONLY) {
      "Images-Only mode active: Captures save as ${_imageSaveFormat.value.label} without running OCR."
    } else {
      "Extract Text mode active: Captures stream straight into OCR."
    }
  }

  fun setImageSaveFormat(format: ImageSaveFormat) {
    _imageSaveFormat.value = format
    prefs.edit().putString("image_save_format", format.name).apply()
  }

  fun saveVisionConfig(provider: VisionProvider, apiKey: String, endpoint: String, model: String) {
    val normalizedKeys = VisionOcrEngine.splitApiKeys(apiKey).joinToString("\n")
    _visionProvider.value = provider
    _visionApiKey.value = normalizedKeys
    _visionEndpoint.value = endpoint.trim()
    _visionModel.value = model.trim()
    if (_ocrMode.value == OcrEngineMode.STANDARD_PRINT) {
      _ocrMode.value = OcrEngineMode.SMART_AUTO
      prefs.edit().putString("ocr_mode", OcrEngineMode.SMART_AUTO.name).apply()
    }
    _showVisionDialog.value = false
    prefs.edit()
      .putString("vision_provider", provider.name)
      .putString("vision_key", normalizedKeys)
      .putString("vision_endpoint", endpoint.trim())
      .putString("vision_model", model.trim())
      .apply()
    val kCount = VisionOcrEngine.splitApiKeys(normalizedKeys).size
    _statusText.value = "AI Vision saved ($kCount key(s), auto-failover ready)!"
  }

  fun setOcrMode(mode: OcrEngineMode) {
    _ocrMode.value = mode
    prefs.edit().putString("ocr_mode", mode.name).apply()
    when (mode) {
      OcrEngineMode.SMART_AUTO -> {
        _statusText.value = "Smart Auto active: executes Local Hardware ML Kit first, calling AI only when needed."
      }
      OcrEngineMode.AI_VISION -> {
        val kCount = VisionOcrEngine.splitApiKeys(_visionApiKey.value).size
        if (_visionProvider.value == VisionProvider.GEMINI && kCount == 0) {
          _statusText.value = "AI Vision selected. Tap 'AI Keys' to add your Gemini key(s) or Ollama URL."
        } else {
          _statusText.value = "AI Vision Always active ($kCount key(s) with failover)."
        }
      }
      OcrEngineMode.STANDARD_PRINT -> {
        _statusText.value = "Local Hardware Only active (100% offline, zero AI quota)."
      }
    }
  }

  fun dismissFriendlyAlert() {
    _friendlyAlert.value = null
  }

  fun showAlert(title: String, message: String) {
    _friendlyAlert.value = FriendlyAlertState(title = title, message = message)
  }

  fun handleFriendlyAlertAction(context: Context, action: FriendlyAlertAction) {
    _friendlyAlert.value = null
    when (action) {
      FriendlyAlertAction.OPEN_VISION_SETUP -> _showVisionDialog.value = true
      FriendlyAlertAction.SWITCH_TO_OFFLINE -> {
        _ocrMode.value = OcrEngineMode.STANDARD_PRINT
        prefs.edit().putString("ocr_mode", OcrEngineMode.STANDARD_PRINT.name).apply()
        if (CaptureRepository.pages.value.isNotEmpty()) {
          runBatchOcr(context)
        }
      }
      FriendlyAlertAction.SWITCH_TO_VISION -> {
        _mathLatex.value = false
        prefs.edit().putBoolean("math_latex", false).apply()
        setOcrMode(OcrEngineMode.AI_VISION)
        if (CaptureRepository.pages.value.isNotEmpty()) {
          runBatchOcr(context)
        }
      }
      FriendlyAlertAction.SWITCH_TO_VISION_LATEX -> {
        _mathLatex.value = true
        prefs.edit().putBoolean("math_latex", true).apply()
        setOcrMode(OcrEngineMode.AI_VISION)
        if (CaptureRepository.pages.value.isNotEmpty()) {
          runBatchOcr(context)
        }
      }
      FriendlyAlertAction.DISMISS -> Unit
    }
  }

  fun toggleUpdateNotifications(): Boolean {
    val next = !_updateNotificationsEnabled.value
    _updateNotificationsEnabled.value = next
    prefs.edit().putBoolean("update_notify", next).apply()
    _statusText.value = if (next) "Update push notifications enabled." else "Update push notifications turned off."
    return next
  }

  fun dismissUpdateBanner() {
    _bannerUpdateRelease.value = null
  }

  fun checkForUpdatesOnLaunch(context: Context) {
    if (!_updateNotificationsEnabled.value) return
    val nowMs = System.currentTimeMillis()
    val lastCheckMs = prefs.getLong("last_update_check_ms", 0L)
    if (nowMs - lastCheckMs < 12L * 60L * 60L * 1000L) return

    viewModelScope.launch {
      runCatching { AppUpdater.fetchLatestRelease() }.onSuccess { rel ->
        prefs.edit().putLong("last_update_check_ms", System.currentTimeMillis()).apply()
        if (AppUpdater.isNewerVersion(BuildConfig.VERSION_NAME, rel.version)) {
          _bannerUpdateRelease.value = rel
          val lastNotified = prefs.getString("last_notified_version", "") ?: ""
          if (rel.version != lastNotified) {
            prefs.edit().putString("last_notified_version", rel.version).apply()
            AppUpdater.showUpdateNotification(context, rel)
          }
        }
      }
    }
  }

  fun cycleThemeMode() {
    val next = when (_themeMode.value) {
      AppThemeMode.AUTO -> AppThemeMode.LIGHT
      AppThemeMode.LIGHT -> AppThemeMode.DARK
      AppThemeMode.DARK -> AppThemeMode.AUTO
    }
    setThemeMode(next)
  }

  fun setThemeMode(mode: AppThemeMode) {
    _themeMode.value = mode
    prefs.edit().putString("theme", mode.name).apply()
  }

  fun setEditorFontSp(sp: Float) {
    val clamped = sp.coerceIn(11f, 20f)
    _editorFontSp.value = clamped
    prefs.edit().putFloat("editor_font_sp", clamped).apply()
  }

  fun setShowGuidedHighlights(enabled: Boolean) {
    _showGuidedHighlights.value = enabled
    prefs.edit().putBoolean("show_guided_highlights", enabled).apply()
  }

  fun setKeepScreenAwake(enabled: Boolean) {
    _keepScreenAwake.value = enabled
    prefs.edit().putBoolean("keep_screen_awake", enabled).apply()
  }

  fun setWorkNotifyEnabled(enabled: Boolean) {
    _workNotifyEnabled.value = enabled
    prefs.edit().putBoolean("work_notify", enabled).apply()
  }

  fun setWorkSoundEnabled(enabled: Boolean) {
    _workSoundEnabled.value = enabled
    prefs.edit().putBoolean("work_sound", enabled).apply()
  }

  fun setWorkSoundVolume(volume: Int) {
    val clamped = volume.coerceIn(0, 100)
    _workSoundVolume.value = clamped
    prefs.edit().putInt("work_sound_vol", clamped).apply()
  }

  fun setTranslateTo(target: String) {
    val clean = target.trim().ifEmpty { "Off" }
    _translateTo.value = clean
    prefs.edit().putString("translate_to", clean).apply()
    if (!clean.equals("Off", ignoreCase = true) && _ocrMode.value != OcrEngineMode.AI_VISION) {
      setOcrMode(OcrEngineMode.AI_VISION)
    }
  }

  fun setScanQrBarcodes(enabled: Boolean) {
    _scanQrBarcodes.value = enabled
    prefs.edit().putBoolean("scan_qr", enabled).apply()
  }

  fun setOfflineDevanagari(enabled: Boolean) {
    _offlineDevanagari.value = enabled
    prefs.edit().putBoolean("offline_devanagari", enabled).apply()
  }

  fun setAutoBorderCrop(enabled: Boolean) {
    _autoBorderCrop.value = enabled
    prefs.edit().putBoolean("auto_border_crop", enabled).apply()
  }

  fun clearOutputFormatToNormal() {
    _mathLatex.value = false
    _tableMode.value = false
    _markdownMode.value = false
    prefs.edit()
      .putBoolean("math_latex", false)
      .putBoolean("table_mode", false)
      .putBoolean("markdown_mode", false)
      .apply()
  }

  fun cycleOutputFormat() {
    when {
      !_markdownMode.value && !_tableMode.value && !_mathLatex.value -> setMarkdownMode(true)
      _markdownMode.value -> setTableMode(true)
      _tableMode.value -> setMathLatex(true)
      else -> clearOutputFormatToNormal()
    }
  }

  fun playCompletionChime(volumePercent: Int = _workSoundVolume.value) {
    val vol = volumePercent.coerceIn(0, 100)
    if (vol <= 0) return
    viewModelScope.launch(Dispatchers.Default) {
      runCatching {
        val sampleRate = 22050
        val numSamples = (sampleRate * 0.42).toInt()
        val pcm = ShortArray(numSamples)
        val gain = Math.pow(vol / 100.0, 1.35) * 0.48
        val twoPi = 2.0 * PI
        for (i in 0 until numSamples) {
          val t = i / sampleRate.toDouble()
          val env1 = if (t < 0.01) t / 0.01 else exp(-(t - 0.01) * 11.0)
          val tone1 = sin(twoPi * 587.33 * t) * env1 * 0.55
          var tone2 = 0.0
          if (t >= 0.11) {
            val t2 = t - 0.11
            val env2 = if (t2 < 0.01) t2 / 0.01 else exp(-(t2 - 0.01) * 9.0)
            tone2 = sin(twoPi * 880.0 * t2) * env2 * 0.72
          }
          val sample = ((tone1 + tone2) * gain * 32767.0).roundToInt().coerceIn(-32767, 32767)
          pcm[i] = sample.toShort()
        }
        val minBuf = AudioTrack.getMinBufferSize(
          sampleRate,
          AudioFormat.CHANNEL_OUT_MONO,
          AudioFormat.ENCODING_PCM_16BIT
        ).coerceAtLeast(numSamples * 2)
        val track = AudioTrack.Builder()
          .setAudioAttributes(
            AudioAttributes.Builder()
              .setUsage(AudioAttributes.USAGE_NOTIFICATION)
              .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
              .build()
          )
          .setAudioFormat(
            AudioFormat.Builder()
              .setEncoding(AudioFormat.ENCODING_PCM_16BIT)
              .setSampleRate(sampleRate)
              .setChannelMask(AudioFormat.CHANNEL_OUT_MONO)
              .build()
          )
          .setBufferSizeInBytes(minBuf)
          .setTransferMode(AudioTrack.MODE_STATIC)
          .build()
        track.write(pcm, 0, pcm.size)
        track.play()
        delay(480L)
        runCatching { track.stop() }
        track.release()
      }
    }
  }

  fun testSoundAndNotify(context: Context) {
    if (_workSoundEnabled.value && _workSoundVolume.value > 0) {
      playCompletionChime(_workSoundVolume.value)
    }
    if (_workNotifyEnabled.value) {
      runCatching {
        Toast.makeText(context, "MLPocr notification & volume (${_workSoundVolume.value}%) active!", Toast.LENGTH_SHORT).show()
      }
    }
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
    clearLastExtractedSnapshots()
    _outputText.value = ""
    _progressText.value = ""
    _statusText.value = "Session reset. Ready for new pages!"
  }

  fun saveQueueAsPngs(context: Context) {
    saveQueueAsImages(context, ImageSaveFormat.PNG)
  }

  fun saveQueueAsImages(context: Context, format: ImageSaveFormat = _imageSaveFormat.value) {
    val pages = CaptureRepository.pages.value
    if (pages.isEmpty()) return
    viewModelScope.launch {
      _statusText.value = "Saving ${pages.size} ${format.label} file(s)..."
      val count = runCatching { OcrEngineCore.savePagesAsImagesToGallery(context, pages, format) }.getOrDefault(0)
      val msg = if (count > 0) "Saved $count ${format.label}(s) to Pictures/MLPocr" else "Could not save ${format.label} images."
      _statusText.value = msg
      runCatching { Toast.makeText(context, msg, Toast.LENGTH_SHORT).show() }
    }
  }

  fun saveEditedTextAsPdfToUri(context: Context, uri: Uri) {
    val text = _outputText.value
    if (text.isBlank()) return
    viewModelScope.launch {
      _statusText.value = "Creating A4 Text PDF..."
      val ok = runCatching {
        context.contentResolver.openOutputStream(uri)?.use { os ->
          OcrEngineCore.saveEditedTextToPdf(text, os, "MLPocr Extracted Document")
        } ?: false
      }.getOrDefault(false)
      val msg = if (ok) "Saved edited text directly as PDF!" else "Could not create Text PDF file."
      _statusText.value = msg
      runCatching { Toast.makeText(context, msg, Toast.LENGTH_SHORT).show() }
    }
  }

  fun saveQueueAsPdfToUri(context: Context, uri: Uri) {
    val pages = CaptureRepository.pages.value
    if (pages.isEmpty()) return
    viewModelScope.launch {
      _statusText.value = "Creating Searchable PDF (${pages.size} page(s))..."
      val scriptMode = if (_offlineDevanagari.value) OfflineScriptMode.DEVANAGARI else OfflineScriptMode.LATIN
      val ok = runCatching {
        context.contentResolver.openOutputStream(uri)?.use { os ->
          OcrEngineCore.savePagesToPdf(pages, os, searchable = true, scriptMode = scriptMode)
        } ?: false
      }.getOrDefault(false)
      val msg = if (ok) "Saved ${pages.size}-page Searchable PDF (Ctrl+F text layer)!" else "Could not create PDF file."
      _statusText.value = msg
      runCatching { Toast.makeText(context, msg, Toast.LENGTH_SHORT).show() }
    }
  }

  fun checkForUpdates() {
    viewModelScope.launch {
      _updateState.value = UpdateDialogState(checking = true, message = "Checking GitHub Releases...")
      runCatching { AppUpdater.fetchLatestRelease() }
        .onSuccess { rel ->
          prefs.edit().putLong("last_update_check_ms", System.currentTimeMillis()).apply()
          val newer = AppUpdater.isNewerVersion(BuildConfig.VERSION_NAME, rel.version)
          if (newer) {
            _bannerUpdateRelease.value = rel
            _updateState.value = UpdateDialogState(
              availableRelease = rel,
              message = "New version ${rel.version} is available (current: v${BuildConfig.VERSION_NAME})."
            )
          } else {
            _bannerUpdateRelease.value = null
            _updateState.value = UpdateDialogState(
              message = "You are on the latest version (v${BuildConfig.VERSION_NAME})."
            )
          }
        }
        .onFailure {
          _updateState.value = UpdateDialogState(
            message = "Could not check for updates right now. Please check your internet connection and try again."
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
        val msg = "Could not open one of the selected images. Try choosing a standard JPG or PNG photo."
        _statusText.value = msg
        _friendlyAlert.value = FriendlyAlertState(title = "Could Not Load Image", message = msg)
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
          val msg = "No readable pages were found in this PDF. Make sure the file isn't password-locked or damaged."
          _statusText.value = msg
          _friendlyAlert.value = FriendlyAlertState(title = "Could Not Read PDF", message = msg)
          return@launch
        }
        CaptureRepository.addPages(pages)
        runBatchOcrInternal(context)
      } catch (t: Throwable) {
        val msg = "Could not open this PDF file. Check if it is password-protected or corrupted."
        _statusText.value = msg
        _friendlyAlert.value = FriendlyAlertState(title = "PDF Error", message = msg)
      } finally {
        _isProcessing.value = false
        _progressText.value = ""
      }
    }
  }

  fun runBatchOcr(context: Context) {
    if (_isProcessing.value) return
    if (CaptureRepository.pages.value.isEmpty()) {
      _friendlyAlert.value = FriendlyAlertState(
        title = "Queue Empty",
        message = "Nothing is queued yet! Tap '+ Pick Images', '+ Pick PDF', or start the Floating Capture Bubble first."
      )
      return
    }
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

  private fun formatFriendlyError(raw: String?): String {
    val m = raw.orEmpty()
    return when {
      m.contains("Enter your free Google", ignoreCase = true) ||
        m.contains("API_KEY_INVALID", ignoreCase = true) ||
        m.contains("API key not valid", ignoreCase = true) ->
        "Your Gemini API key is missing or invalid. Tap 'Setup Key' and paste a valid free key from aistudio.google.com, or switch to Standard (Offline Print)."

      m.contains("401") || m.contains("403") || m.contains("PERMISSION_DENIED", ignoreCase = true) ->
        "Access denied for your API key (403). Please verify your key in Google AI Studio or generate a new free key."

      m.contains("429") || m.contains("RESOURCE_EXHAUSTED", ignoreCase = true) || m.contains("quota", ignoreCase = true) ->
        "Free API rate limit reached for a moment. Wait 15-30 seconds and try again, or switch to Offline Print."

      m.contains("503") || m.contains("UNAVAILABLE", ignoreCase = true) ->
        "Google AI servers are temporarily busy right now. Please try again in a few seconds."

      m.contains("UnknownHost", ignoreCase = true) ||
        m.contains("ConnectException", ignoreCase = true) ||
        m.contains("timeout", ignoreCase = true) ||
        m.contains("Failed to connect", ignoreCase = true) ->
        "Could not connect to AI Vision. Check your internet connection — or if using Local Ollama from your PC, make sure Ollama is running and use your PC's Wi-Fi IP."

      else -> "Could not extract text right now. Please check your image and try again."
    }
  }

  private suspend fun runBatchOcrInternal(context: Context) {
    val pages = CaptureRepository.pages.value
    if (pages.isEmpty()) return

    val mode = _ocrMode.value
    val keyPool = VisionOcrEngine.splitApiKeys(_visionApiKey.value)
    val hasAiConfigured = (_visionProvider.value == VisionProvider.CUSTOM) || keyPool.isNotEmpty()
    if (mode == OcrEngineMode.AI_VISION && _visionProvider.value == VisionProvider.GEMINI && keyPool.isEmpty()) {
      _statusText.value = "API Key needed for AI Vision."
      _friendlyAlert.value = FriendlyAlertState(
        title = "API Key Needed for AI Vision",
        message = "AI Vision needs at least 1 free Google Gemini API key (add multiple keys for auto-failover) or a Local Ollama server.\n\nNo key is saved yet. What would you like to do?",
        primaryLabel = "Setup API Keys",
        primaryAction = FriendlyAlertAction.OPEN_VISION_SETUP,
        secondaryLabel = "Use Local Hardware",
        secondaryAction = FriendlyAlertAction.SWITCH_TO_OFFLINE
      )
      return
    }

    val rawTexts = mutableListOf<String>()
    val labels = pages.map { it.label }
    var lastOcrError: String? = null
    idleReleaseJob?.cancel()

    clearLastExtractedSnapshots()
    val snapCopies = pages.mapNotNull { p ->
      if (p.bitmap.isRecycled) null
      else runCatching {
        val cfg = p.bitmap.config ?: android.graphics.Bitmap.Config.ARGB_8888
        CapturedPage(p.label, p.bitmap.copy(cfg, false))
      }.getOrNull()
    }
    _lastExtractedPages.value = snapCopies

    val scriptMode = if (_offlineDevanagari.value) OfflineScriptMode.DEVANAGARI else OfflineScriptMode.LATIN
    val mathFormat = when {
      _tableMode.value -> MathFormat.TABLE
      _markdownMode.value -> MathFormat.MARKDOWN
      _mathLatex.value -> MathFormat.LATEX
      else -> MathFormat.UNICODE
    }
    val appendBase = if (_appendOutput.value && _outputText.value.isNotBlank()) _outputText.value.trimEnd() else ""
    if (!_appendOutput.value) _outputText.value = ""

    var localCount = 0
    var aiCount = 0

    try {
      for (i in pages.indices) {
        _progressText.value = "OCR ${i + 1}/${pages.size}"
        val pageLabel = pages[i].label
        var baseTxt = ""

        when (mode) {
          OcrEngineMode.AI_VISION -> {
            _streamingStatus.value = "Streaming ${i + 1}/${pages.size} (AI Vision)"
            _statusText.value = "AI Vision on $pageLabel (${i + 1}/${pages.size})..."
            val visAttempt = runCatching {
              VisionOcrEngine.recognizeBitmapVisionDetailed(
                bitmap = pages[i].bitmap,
                provider = _visionProvider.value,
                apiKey = _visionApiKey.value,
                customEndpoint = _visionEndpoint.value,
                customModel = _visionModel.value,
                mathFormat = mathFormat,
                translateTo = _translateTo.value
              )
            }
            if (visAttempt.isSuccess) {
              val res = visAttempt.getOrThrow()
              baseTxt = res.text
              aiCount++
              if (res.keyCount > 1) {
                _streamingStatus.value = "Streaming ${i + 1}/${pages.size} (AI Key ${res.keyUsedIndex + 1}/${res.keyCount})"
              }
            } else {
              lastOcrError = formatFriendlyError(visAttempt.exceptionOrNull()?.message)
            }
          }

          OcrEngineMode.SMART_AUTO -> {
            _streamingStatus.value = "Streaming ${i + 1}/${pages.size} (Hardware Fast)"
            _statusText.value = "Local Hardware OCR on $pageLabel (${i + 1}/${pages.size})..."
            val localAttempt = runCatching {
              OcrEngineCore.recognizeBitmapOffline(
                bitmap = pages[i].bitmap,
                upscale2x = _upscale2x.value,
                boostInk = _boostInk.value,
                scriptMode = scriptMode,
                autoCropBorders = _autoBorderCrop.value
              )
            }
            val localText = localAttempt.getOrElse { "" }
            val route = OcrEngineCore.shouldEscalateToAiVision(
              localText = localText,
              bitmap = pages[i].bitmap,
              mathFormat = mathFormat,
              translateTo = _translateTo.value,
              hasAiVisionConfigured = hasAiConfigured
            )
            if (route.escalate) {
              _streamingStatus.value = "Streaming ${i + 1}/${pages.size} (Smart AI: ${route.reason})"
              _statusText.value = "Escalating $pageLabel to AI Vision (${route.reason})..."
              val visAttempt = runCatching {
                VisionOcrEngine.recognizeBitmapVisionDetailed(
                  bitmap = pages[i].bitmap,
                  provider = _visionProvider.value,
                  apiKey = _visionApiKey.value,
                  customEndpoint = _visionEndpoint.value,
                  customModel = _visionModel.value,
                  mathFormat = mathFormat,
                  translateTo = _translateTo.value
                )
              }
              if (visAttempt.isSuccess) {
                val res = visAttempt.getOrThrow()
                baseTxt = res.text
                aiCount++
              } else {
                baseTxt = localText
                if (localText.isBlank()) lastOcrError = formatFriendlyError(visAttempt.exceptionOrNull()?.message)
                localCount++
              }
            } else {
              baseTxt = localText
              localCount++
              if (localAttempt.isFailure && localText.isBlank()) {
                lastOcrError = formatFriendlyError(localAttempt.exceptionOrNull()?.message)
              }
            }
          }

          OcrEngineMode.STANDARD_PRINT -> {
            _streamingStatus.value = "Streaming ${i + 1}/${pages.size} (Local Offline)"
            _statusText.value = "Local Hardware OCR on $pageLabel (${i + 1}/${pages.size})..."
            baseTxt = runCatching {
              OcrEngineCore.recognizeBitmapOffline(
                bitmap = pages[i].bitmap,
                upscale2x = _upscale2x.value,
                boostInk = _boostInk.value,
                scriptMode = scriptMode,
                autoCropBorders = _autoBorderCrop.value
              )
            }.getOrElse { err ->
              lastOcrError = formatFriendlyError(err.message)
              ""
            }
            localCount++
          }
        }

        val txtWithQr = if (_scanQrBarcodes.value) {
          val qrHits = runCatching { OcrEngineCore.scanBarcodesOffline(pages[i].bitmap) }.getOrDefault(emptyList())
          if (qrHits.isNotEmpty()) {
            val qrBlock = "[QR / Barcode Detected]\n" + qrHits.joinToString("\n")
            if (baseTxt.isBlank()) qrBlock else "${baseTxt.trimEnd()}\n\n$qrBlock"
          } else baseTxt
        } else {
          baseTxt
        }
        rawTexts.add(txtWithQr)

        // Live page-by-page streaming: immediately show completed pages in the editor
        val liveChunk = OcrEngineCore.formatCombinedOutput(
          labels = labels.take(rawTexts.size),
          pageTexts = rawTexts,
          includeHeaders = _includePageHeaders.value
        )
        _outputText.value = if (appendBase.isNotEmpty() && liveChunk.isNotEmpty()) {
          "$appendBase\n\n$liveChunk"
        } else if (appendBase.isNotEmpty()) {
          appendBase
        } else {
          liveChunk
        }
      }
    } finally {
      _streamingStatus.value = ""
    }
    scheduleIdleEngineRelease()

    val cleaned = if (_stripWatermarks.value && rawTexts.size >= 3) {
      OcrEngineCore.removeRepeatedWatermarks(rawTexts, minPageOccurrences = 3)
    } else {
      rawTexts
    }

    val newCombined = OcrEngineCore.formatCombinedOutput(
      labels = labels,
      pageTexts = cleaned,
      includeHeaders = _includePageHeaders.value
    )
    val finalOutput = if (appendBase.isNotEmpty() && newCombined.isNotEmpty()) {
      "$appendBase\n\n$newCombined"
    } else if (appendBase.isNotEmpty()) {
      appendBase
    } else {
      newCombined
    }
    _outputText.value = finalOutput

    val mathDetected = mode == OcrEngineMode.STANDARD_PRINT && finalOutput.isNotBlank() && OcrEngineCore.looksLikeMathOrMatrix(newCombined)
    var savedImgCount = 0
    if (_savePngs.value && pages.isNotEmpty()) {
      savedImgCount = runCatching { OcrEngineCore.savePagesAsImagesToGallery(context, pages, _imageSaveFormat.value) }.getOrDefault(0)
    }
    if (_autoResetQueue.value && !mathDetected) {
      CaptureRepository.clearPages()
    }

    if (finalOutput.isNotBlank()) {
      withContext(Dispatchers.Main) {
        copyToClipboard(context, finalOutput, showToast = _workNotifyEnabled.value)
      }
      if (_workSoundEnabled.value && _workSoundVolume.value > 0) {
        playCompletionChime(_workSoundVolume.value)
      }
      val routeInfo = if (mode == OcrEngineMode.SMART_AUTO) " [Local: $localCount, AI: $aiCount]" else ""
      val imgNote = if (savedImgCount > 0) " • Saved $savedImgCount ${_imageSaveFormat.value.label}s" else ""
      _statusText.value = "Done! Streamed ${pages.size} page(s) & copied$routeInfo$imgNote."
      if (mathDetected) {
        _friendlyAlert.value = FriendlyAlertState(
          title = "Math / Matrix Detected",
          message = "Local Hardware OCR cannot preserve 2D matrices, fractions, or raised powers cleanly. Re-run this queue with AI Vision for exact Visual Unicode or LaTeX output?",
          primaryLabel = "Re-run AI Vision",
          primaryAction = FriendlyAlertAction.SWITCH_TO_VISION,
          secondaryLabel = "LaTeX Mode",
          secondaryAction = FriendlyAlertAction.SWITCH_TO_VISION_LATEX
        )
      }
    } else {
      val errMsg = lastOcrError
      if (errMsg != null) {
        _statusText.value = errMsg
        _friendlyAlert.value = FriendlyAlertState(
          title = "Could Not Complete OCR",
          message = errMsg,
          primaryLabel = if (mode == OcrEngineMode.AI_VISION) "Setup API Keys" else "OK",
          primaryAction = if (mode == OcrEngineMode.AI_VISION) FriendlyAlertAction.OPEN_VISION_SETUP else FriendlyAlertAction.DISMISS,
          secondaryLabel = if (mode == OcrEngineMode.AI_VISION) "Use Local Hardware" else null,
          secondaryAction = if (mode == OcrEngineMode.AI_VISION) FriendlyAlertAction.SWITCH_TO_OFFLINE else null
        )
      } else {
        val noTextTip = if (mode == OcrEngineMode.AI_VISION) {
          "No readable text was found in the selected image(s)."
        } else {
          "No text found locally.\n\nTip: For handwritten notes, add Gemini API key(s) and keep 'Smart Auto' selected."
        }
        _statusText.value = "No text detected."
        _friendlyAlert.value = FriendlyAlertState(title = "No Text Detected", message = noTextTip)
      }
    }
  }

  fun copyToClipboard(context: Context, text: String = _outputText.value, showToast: Boolean = true) {
    if (text.isBlank()) return
    runCatching {
      val cm = context.getSystemService(Context.CLIPBOARD_SERVICE) as ClipboardManager
      cm.setPrimaryClip(ClipData.newPlainText("Extracted OCR Text", text))
      if (showToast) {
        Toast.makeText(context, "Copied ${text.length} chars to Clipboard!", Toast.LENGTH_SHORT).show()
      }
    }
    _statusText.value = "Copied all extracted text to Clipboard!"
  }

  fun copyExcelTsvToClipboard(context: Context) {
    val tsv = OcrEngineCore.convertTableTextToDelimited(_outputText.value, tsv = true)
    if (tsv.isBlank()) return
    runCatching {
      val cm = context.getSystemService(Context.CLIPBOARD_SERVICE) as ClipboardManager
      cm.setPrimaryClip(ClipData.newPlainText("MLPocr Table TSV", tsv))
      Toast.makeText(context, "Copied Excel/Sheets table columns!", Toast.LENGTH_SHORT).show()
    }
    _statusText.value = "Copied spreadsheet columns (TSV) to Clipboard!"
  }
}

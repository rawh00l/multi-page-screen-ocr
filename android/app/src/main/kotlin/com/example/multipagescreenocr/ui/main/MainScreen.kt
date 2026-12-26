package com.example.multipagescreenocr.ui.main

import android.Manifest
import android.app.Activity
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.media.projection.MediaProjectionConfig
import android.media.projection.MediaProjectionManager
import android.net.Uri
import android.os.Build
import android.provider.Settings
import android.view.WindowManager
import androidx.activity.compose.BackHandler
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.PickVisualMediaRequest
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.Card
import androidx.compose.material3.CardDefaults
import androidx.compose.material3.Checkbox
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.FilterChip
import androidx.compose.material3.FilterChipDefaults
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.OutlinedTextFieldDefaults
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Slider
import androidx.compose.material3.Surface
import androidx.compose.material3.Switch
import androidx.compose.material3.SwitchDefaults
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.TopAppBar
import androidx.compose.material3.TopAppBarDefaults
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import androidx.core.content.ContextCompat
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.viewmodel.compose.viewModel
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.foundation.Canvas
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.drawscope.Stroke
import com.example.multipagescreenocr.BuildConfig
import com.example.multipagescreenocr.R
import com.example.multipagescreenocr.capture.FloatingCaptureService
import com.example.multipagescreenocr.data.CaptureRepository
import com.example.multipagescreenocr.ocr.ImageSaveFormat
import com.example.multipagescreenocr.ocr.VisionOcrEngine
import com.example.multipagescreenocr.ocr.VisionProvider
import com.example.multipagescreenocr.ui.theme.MultiPageScreenOCRTheme

private enum class InfoDialogType { ABOUT, WHATS_NEW, GUIDE, HELP, PRIVACY }

private enum class SettingsTab(val label: String, val subtitle: String, val accentHex: Long) {
  GENERAL("OCR & Capture Defaults", "Engine routing, output formats, ink & image behavior", 0xFF0067C0),
  APPEARANCE("Appearance & Display", "Light/Dark/Auto theme, text size & guided highlights", 0xFF0F766E),
  APPLICATION("App, Power & Updates", "Screen wake, duplicate detection, version & updates", 0xFF1D4ED8),
  SHORTCUTS("Quick Actions", "1-tap tools for capture, import, PDF & reset", 0xFF6D28D9),
  NOTIFICATIONS("Notifications & Sound", "Completion chime, volume slider & update alerts", 0xFFB45309)
}

private enum class GuidedNextStep {
  IDLE,
  START_CAPTURE_BUBBLE,
  SETUP_VISION_KEY,
  RUN_OCR_QUEUE,
  EXPORT_TABLE,
  EXPORT_MARKDOWN,
  EXPORT_TEXT
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun MainScreen(
  modifier: Modifier = Modifier,
  viewModel: MainScreenViewModel = viewModel()
) {
  val context = LocalContext.current
  val uiState by viewModel.uiState.collectAsStateWithLifecycle()
  val triggerFromOverlay by CaptureRepository.triggerBatchOcr.collectAsStateWithLifecycle()
  val triggerSaveImgs by CaptureRepository.triggerSaveImagesOnly.collectAsStateWithLifecycle()

  val isDark = when (uiState.themeMode) {
    AppThemeMode.DARK -> true
    AppThemeMode.LIGHT -> false
    AppThemeMode.AUTO -> isSystemInDarkTheme()
  }

  val bgColor = if (isDark) Color(0xFF0D1117) else Color(0xFFF3F5F8)
  val cardColor = if (isDark) Color(0xFF161B22) else Color.White
  val textPrimary = if (isDark) Color(0xFFF0F6FC) else Color(0xFF0F172A)
  val textHeading = if (isDark) Color(0xFF58A6FF) else Color(0xFF0067C0)
  val textMuted = if (isDark) Color(0xFF8B949E) else Color(0xFF5B6577)
  val borderColor = if (isDark) Color(0xFF30363D) else Color(0xFFE2E8F0)
  val badgeBg = if (isDark) Color(0xFF12263F) else Color(0xFFEAF3FC)
  val badgeFg = if (isDark) Color(0xFF79C0FF) else Color(0xFF0067C0)
  val brandBlue = if (isDark) Color(0xFF2F81F7) else Color(0xFF0067C0)

  var showSettingsSubPage by remember { mutableStateOf(false) }
  var activeSettingsTab by remember { mutableStateOf<SettingsTab?>(null) }
  var activeDialog by remember { mutableStateOf<InfoDialogType?>(null) }
  var pendingOpenAreaPicker by remember { mutableStateOf(false) }
  var showOverlayRationale by remember { mutableStateOf(false) }
  var showAdvancedOptions by remember { mutableStateOf(false) }
  var showComparePhoto by remember { mutableStateOf(false) }
  var comparePhotoIdx by remember { mutableStateOf(0) }
  val subBg = if (isDark) Color(0xFF1C222B) else Color(0xFFF8FAFC)
  val chipSelectedBg = if (isDark) Color(0xFF122B4A) else Color(0xFFE3F0FC)
  val chipSelectedFg = if (isDark) Color(0xFFFFFFFF) else Color(0xFF004585)
  val chipSelectedBorder = if (isDark) Color(0xFF58A6FF) else Color(0xFF0067C0)
  val chipUnselectedBg = if (isDark) Color(0xFF1C222B) else Color(0xFFFFFFFF)
  val chipUnselectedFg = if (isDark) Color(0xFFE6EDF3) else Color(0xFF0F172A)
  val chipUnselectedBorder = if (isDark) Color(0xFF334155) else Color(0xFFCBD5E1)
  val topBarBg = if (isDark) Color(0xFF11161E) else Color(0xFFFFFFFF)
  val topBarTitleFg = if (isDark) Color.White else Color(0xFF0F172A)
  val topBarSubFg = if (isDark) Color(0xFF9CA3AF) else Color(0xFF475569)
  val topBarActionFg = if (isDark) Color(0xFF79C0FF) else Color(0xFF0067C0)

  @Composable
  fun MlpChoiceChip(
    selected: Boolean,
    onClick: () -> Unit,
    label: String,
    fontSizeSp: Float = 11.5f
  ) {
    FilterChip(
      selected = selected,
      onClick = onClick,
      label = {
        Text(
          label,
          fontSize = fontSizeSp.sp,
          fontWeight = if (selected) FontWeight.SemiBold else FontWeight.Medium,
          color = if (selected) chipSelectedFg else chipUnselectedFg
        )
      },
      colors = FilterChipDefaults.filterChipColors(
        containerColor = chipUnselectedBg,
        labelColor = chipUnselectedFg,
        selectedContainerColor = chipSelectedBg,
        selectedLabelColor = chipSelectedFg
      ),
      border = FilterChipDefaults.filterChipBorder(
        enabled = true,
        selected = selected,
        borderColor = chipUnselectedBorder,
        selectedBorderColor = chipSelectedBorder,
        borderWidth = 1.dp,
        selectedBorderWidth = 1.5.dp
      ),
      shape = RoundedCornerShape(10.dp)
    )
  }

  DisposableEffect(uiState.keepScreenAwake) {
    val act = context as? Activity
    if (uiState.keepScreenAwake) {
      act?.window?.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
    } else {
      act?.window?.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
    }
    onDispose {
      act?.window?.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
    }
  }

  LaunchedEffect(Unit) {
    viewModel.checkForUpdatesOnLaunch(context)
  }

  LaunchedEffect(triggerFromOverlay) {
    if (triggerFromOverlay) {
      CaptureRepository.consumeBatchOcrTrigger()
      // Give MainActivity 160ms to gain window focus after overlay launch so Android 10+ ClipboardManager succeeds
      kotlinx.coroutines.delay(160L)
      viewModel.runBatchOcr(context)
    }
  }

  LaunchedEffect(triggerSaveImgs) {
    val fmt = triggerSaveImgs
    if (fmt != null) {
      CaptureRepository.consumeSaveImagesTrigger()
      viewModel.saveQueueAsImages(context, fmt)
    }
  }

  val multiImagePicker = rememberLauncherForActivityResult(
    contract = ActivityResultContracts.PickMultipleVisualMedia(50)
  ) { uris ->
    if (uris.isNotEmpty()) viewModel.addImages(context, uris)
  }

  val pdfPicker = rememberLauncherForActivityResult(
    contract = ActivityResultContracts.OpenDocument()
  ) { uri ->
    if (uri != null) viewModel.addPdfAndRunOcr(context, uri)
  }

  val saveTxtLauncher = rememberLauncherForActivityResult(
    contract = ActivityResultContracts.CreateDocument("text/plain")
  ) { uri ->
    if (uri != null) {
      runCatching {
        context.contentResolver.openOutputStream(uri)?.use { os ->
          os.write(uiState.outputText.toByteArray(Charsets.UTF_8))
        }
      }
    }
  }

  val saveCsvLauncher = rememberLauncherForActivityResult(
    contract = ActivityResultContracts.CreateDocument("text/csv")
  ) { uri ->
    if (uri != null) {
      runCatching {
        val csv = com.example.multipagescreenocr.ocr.OcrEngineCore.convertTableTextToDelimited(uiState.outputText, tsv = false)
        context.contentResolver.openOutputStream(uri)?.use { os ->
          os.write(byteArrayOf(0xEF.toByte(), 0xBB.toByte(), 0xBF.toByte()))
          os.write(csv.toByteArray(Charsets.UTF_8))
        }
      }
    }
  }

  val saveMdLauncher = rememberLauncherForActivityResult(
    contract = ActivityResultContracts.CreateDocument("text/markdown")
  ) { uri ->
    if (uri != null) {
      runCatching {
        val md = com.example.multipagescreenocr.ocr.OcrEngineCore.formatAsMarkdownNote(uiState.outputText)
        context.contentResolver.openOutputStream(uri)?.use { os ->
          os.write(md.toByteArray(Charsets.UTF_8))
        }
      }
    }
  }

  val savePdfLauncher = rememberLauncherForActivityResult(
    contract = ActivityResultContracts.CreateDocument("application/pdf")
  ) { uri ->
    if (uri != null) {
      viewModel.saveQueueAsPdfToUri(context, uri)
    }
  }

  val saveTextPdfLauncher = rememberLauncherForActivityResult(
    contract = ActivityResultContracts.CreateDocument("application/pdf")
  ) { uri ->
    if (uri != null) {
      viewModel.saveEditedTextAsPdfToUri(context, uri)
    }
  }

  val projectionLauncher = rememberLauncherForActivityResult(
    contract = ActivityResultContracts.StartActivityForResult()
  ) { result ->
    val openArea = pendingOpenAreaPicker
    pendingOpenAreaPicker = false
    if (result.resultCode == Activity.RESULT_OK && result.data != null) {
      (context as? Activity)?.moveTaskToBack(true)
      val svcIntent = Intent(context, FloatingCaptureService::class.java).apply {
        putExtra(FloatingCaptureService.EXTRA_RESULT_CODE, result.resultCode)
        putExtra(FloatingCaptureService.EXTRA_DATA, result.data)
        putExtra(FloatingCaptureService.EXTRA_SKIP_DUPLICATES, uiState.skipDuplicates)
        putExtra(FloatingCaptureService.EXTRA_INTERVAL_MS, uiState.autoIntervalMs)
        putExtra(FloatingCaptureService.EXTRA_MAX_PAGES, uiState.maxAutoPages)
        putExtra(FloatingCaptureService.EXTRA_OPEN_AREA_PICKER, openArea)
        putExtra(FloatingCaptureService.EXTRA_IMAGES_ONLY, uiState.captureGoal == CaptureGoal.IMAGES_ONLY)
        putExtra(FloatingCaptureService.EXTRA_IMAGE_FORMAT, uiState.imageSaveFormat.name)
      }
      ContextCompat.startForegroundService(context, svcIntent)
    }
  }

  fun launchScreenCapturePrompt() {
    val mgr = context.getSystemService(Context.MEDIA_PROJECTION_SERVICE) as MediaProjectionManager
    val captureIntent = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
      mgr.createScreenCaptureIntent(MediaProjectionConfig.createConfigForDefaultDisplay())
    } else {
      mgr.createScreenCaptureIntent()
    }
    projectionLauncher.launch(captureIntent)
  }

  val notifPermLauncher = rememberLauncherForActivityResult(
    contract = ActivityResultContracts.RequestPermission()
  ) {
    launchScreenCapturePrompt()
  }

  val updateNotifPermLauncher = rememberLauncherForActivityResult(
    contract = ActivityResultContracts.RequestPermission()
  ) { }

  fun startFloatingCaptureFlow(openAreaPicker: Boolean = false) {
    pendingOpenAreaPicker = openAreaPicker
    if (!Settings.canDrawOverlays(context)) {
      showOverlayRationale = true
      return
    }
    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU &&
      ContextCompat.checkSelfPermission(context, Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED
    ) {
      notifPermLauncher.launch(Manifest.permission.POST_NOTIFICATIONS)
      return
    }
    launchScreenCapturePrompt()
  }

  MultiPageScreenOCRTheme(darkTheme = isDark) {
  Scaffold(
    modifier = modifier.fillMaxSize(),
    containerColor = bgColor,
    topBar = {
      Column {
        TopAppBar(
          colors = TopAppBarDefaults.topAppBarColors(
            containerColor = topBarBg,
            titleContentColor = topBarTitleFg
          ),
          title = {
            Row(
              verticalAlignment = Alignment.CenterVertically,
              horizontalArrangement = Arrangement.spacedBy(10.dp)
            ) {
              Image(
                painter = painterResource(
                  id = if (isDark) R.drawable.mlpocr_brand_dark else R.drawable.mlpocr_brand_light
                ),
                contentDescription = "MLPocr logo",
                modifier = Modifier
                  .size(32.dp)
                  .clip(RoundedCornerShape(8.dp)),
                contentScale = ContentScale.Fit
              )
              Column {
                Text("MLPocr", fontWeight = FontWeight.Bold, fontSize = 18.sp, color = topBarTitleFg)
                Text(
                  "v${BuildConfig.VERSION_NAME} • Smart Hardware & AI Vision",
                  color = topBarSubFg,
                  fontSize = 11.sp
                )
              }
            }
          },
          actions = {
            TextButton(onClick = { viewModel.markWhatsNewSeen(); activeDialog = InfoDialogType.WHATS_NEW }) {
              Text(
                if (uiState.showWhatsNewBadge) "Release Notes *" else "Release Notes",
                color = if (uiState.showWhatsNewBadge) Color(0xFF059669) else topBarActionFg,
                fontWeight = FontWeight.SemiBold,
                fontSize = 12.sp
              )
            }
            TextButton(onClick = { activeSettingsTab = null; showSettingsSubPage = true }) {
              Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(5.dp)) {
                Canvas(modifier = Modifier.size(14.dp)) {
                  val c = Offset(size.width / 2f, size.height / 2f)
                  drawCircle(color = topBarTitleFg, radius = size.minDimension * 0.28f, center = c, style = Stroke(width = 3f))
                  val rOut = size.minDimension * 0.48f
                  val rIn = size.minDimension * 0.34f
                  for (deg in 0 until 360 step 45) {
                    val rad = Math.toRadians(deg.toDouble())
                    val p1 = Offset(c.x + (kotlin.math.cos(rad) * rIn).toFloat(), c.y + (kotlin.math.sin(rad) * rIn).toFloat())
                    val p2 = Offset(c.x + (kotlin.math.cos(rad) * rOut).toFloat(), c.y + (kotlin.math.sin(rad) * rOut).toFloat())
                    drawLine(color = topBarTitleFg, start = p1, end = p2, strokeWidth = 2.6f, cap = StrokeCap.Round)
                  }
                }
                Text("Settings", color = topBarTitleFg, fontWeight = FontWeight.SemiBold, fontSize = 12.5.sp)
              }
            }
          }
        )
        HorizontalDivider(color = borderColor)
      }
    }
  ) { innerPadding ->
    Column(
      modifier = Modifier
        .padding(innerPadding)
        .fillMaxSize()
        .verticalScroll(rememberScrollState())
        .padding(14.dp),
      verticalArrangement = Arrangement.spacedBy(12.dp)
    ) {
      uiState.bannerUpdateRelease?.let { newRel ->
        Surface(
          color = badgeBg,
          border = BorderStroke(1.dp, Color(0xFF3B82F6)),
          shape = RoundedCornerShape(10.dp),
          modifier = Modifier.fillMaxWidth()
        ) {
          Row(
            modifier = Modifier.padding(horizontal = 12.dp, vertical = 8.dp),
            horizontalArrangement = Arrangement.SpaceBetween,
            verticalAlignment = Alignment.CenterVertically
          ) {
            Text(
              "Update ${newRel.version} available",
              color = badgeFg,
              fontWeight = FontWeight.SemiBold,
              fontSize = 12.5.sp,
              modifier = Modifier.weight(1f)
            )
            TextButton(onClick = { viewModel.dismissUpdateBanner() }) {
              Text("Later", fontSize = 12.sp, color = textMuted)
            }
            Button(
              onClick = { viewModel.openUpdateDownload(context, newRel.apkDownloadUrl ?: newRel.htmlUrl) },
              colors = ButtonDefaults.buttonColors(containerColor = brandBlue),
              contentPadding = PaddingValues(horizontal = 14.dp, vertical = 4.dp),
              shape = RoundedCornerShape(999.dp)
            ) {
              Text("Update", fontSize = 12.sp, color = Color.White)
            }
          }
        }
      }

      val isVisionReady = uiState.visionProvider == VisionProvider.CUSTOM || uiState.visionApiKey.isNotBlank()
      val outTrimmed = uiState.outputText.trim()
      val hasTableOut = uiState.tableMode || (outTrimmed.contains("|") && Regex("(?m)^\\|?\\s*-{2,}").containsMatchIn(outTrimmed))
      val isMarkdownOut = uiState.markdownMode && !hasTableOut
      val nextStep = if (!uiState.showGuidedHighlights) null else when {
        uiState.pages.isNotEmpty() && uiState.ocrMode == OcrEngineMode.AI_VISION && !isVisionReady -> GuidedNextStep.SETUP_VISION_KEY
        uiState.pages.isNotEmpty() -> GuidedNextStep.RUN_OCR_QUEUE
        outTrimmed.isNotEmpty() && hasTableOut -> GuidedNextStep.EXPORT_TABLE
        outTrimmed.isNotEmpty() && isMarkdownOut -> GuidedNextStep.EXPORT_MARKDOWN
        outTrimmed.isNotEmpty() -> GuidedNextStep.EXPORT_TEXT
        uiState.selectedRegion != null -> GuidedNextStep.START_CAPTURE_BUBBLE
        else -> GuidedNextStep.IDLE
      }
      val glowStroke = BorderStroke(2.2.dp, Color(0xFF38BDF8))
      if (nextStep != null) {
        val nextStepText = when (nextStep) {
          GuidedNextStep.IDLE -> "Step 1: Pick Images / PDF, or Select Area + Start Floating Capture"
          GuidedNextStep.START_CAPTURE_BUBBLE -> "Area calibrated. Next: Tap 'Start Floating Capture'"
          GuidedNextStep.SETUP_VISION_KEY -> "Next: Tap 'AI Keys' or switch to Smart Auto / Local Hardware"
          GuidedNextStep.RUN_OCR_QUEUE -> "Ready (${uiState.pages.size} queued): Tap 'OCR Queue & Copy' or 'Save ${uiState.imageSaveFormat.label}s'"
          GuidedNextStep.EXPORT_TABLE -> "Table ready. Next: Tap 'Copy Excel' or 'Save .csv'"
          GuidedNextStep.EXPORT_MARKDOWN -> "Markdown ready. Next: Tap 'Save .md' or 'Save Text PDF'"
          GuidedNextStep.EXPORT_TEXT -> "Done. Edit text below, then 'Copy All' or 'Save Text PDF'"
        }

        Surface(
          color = badgeBg,
          border = BorderStroke(1.dp, Color(0xFF38BDF8)),
          shape = RoundedCornerShape(10.dp),
          modifier = Modifier.fillMaxWidth()
        ) {
          Text(
            text = nextStepText,
            color = badgeFg,
            fontSize = 12.sp,
            fontWeight = FontWeight.SemiBold,
            modifier = Modifier.padding(horizontal = 12.dp, vertical = 8.dp)
          )
        }
      }

      // Card 1: Floating Screen Capture + Custom Area Crop
      Card(
        colors = CardDefaults.cardColors(containerColor = cardColor),
        border = BorderStroke(1.dp, borderColor),
        shape = RoundedCornerShape(16.dp),
        modifier = Modifier.fillMaxWidth()
      ) {
        Column(modifier = Modifier.padding(14.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
          Text(
            "1. Screen Capture & Custom Area Select",
            fontWeight = FontWeight.Bold,
            fontSize = 14.sp,
            color = textHeading
          )

          Row(
            modifier = Modifier.fillMaxWidth(),
            horizontalArrangement = Arrangement.SpaceBetween,
            verticalAlignment = Alignment.CenterVertically
          ) {
            val reg = uiState.selectedRegion
            Text(
              if (reg == null) "Area: Full Screen" else "Area: Custom (${reg.widthPercent()}% × ${reg.heightPercent()}%)",
              fontSize = 12.5.sp,
              color = textMuted,
              fontWeight = FontWeight.Medium
            )
            Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
              if (reg != null) {
                TextButton(onClick = viewModel::clearSelectedRegion) {
                  Text("Full Screen", fontSize = 12.sp)
                }
              }
              OutlinedButton(
                onClick = { startFloatingCaptureFlow(openAreaPicker = true) },
                shape = RoundedCornerShape(999.dp),
                border = BorderStroke(1.dp, borderColor),
                contentPadding = PaddingValues(horizontal = 12.dp, vertical = 4.dp)
              ) {
                Text("Select Area", fontSize = 12.sp, color = textPrimary)
              }
            }
          }

          Row(
            modifier = Modifier.horizontalScroll(rememberScrollState()),
            horizontalArrangement = Arrangement.spacedBy(6.dp),
            verticalAlignment = Alignment.CenterVertically
          ) {
            Text("Max Auto:", fontSize = 12.sp, color = textPrimary, fontWeight = FontWeight.Medium)
            listOf(5, 10, 20, 40).forEach { count ->
              MlpChoiceChip(
                selected = uiState.maxAutoPages == count,
                onClick = { viewModel.setMaxAutoPages(count) },
                label = "$count"
              )
            }
            Spacer(modifier = Modifier.width(6.dp))
            Text("Wait:", fontSize = 12.sp, color = textPrimary, fontWeight = FontWeight.Medium)
            listOf(1500L to "1.5s", 2000L to "2s", 3500L to "3.5s").forEach { (ms, lbl) ->
              MlpChoiceChip(
                selected = uiState.autoIntervalMs == ms,
                onClick = { viewModel.setAutoIntervalMs(ms) },
                label = lbl
              )
            }
          }

          Row(verticalAlignment = Alignment.CenterVertically) {
            Checkbox(checked = uiState.skipDuplicates, onCheckedChange = viewModel::setSkipDuplicates)
            Text("Auto-stop / skip when page stops changing", fontSize = 12.5.sp, color = textPrimary)
          }

          Row(
            modifier = Modifier.horizontalScroll(rememberScrollState()),
            horizontalArrangement = Arrangement.spacedBy(6.dp),
            verticalAlignment = Alignment.CenterVertically
          ) {
            Text("Action:", fontSize = 12.sp, color = textPrimary, fontWeight = FontWeight.SemiBold)
            CaptureGoal.entries.forEach { goal ->
              MlpChoiceChip(
                selected = uiState.captureGoal == goal,
                onClick = { viewModel.setCaptureGoal(goal) },
                label = goal.label
              )
            }
            Text("Save as:", fontSize = 12.sp, color = textPrimary, fontWeight = FontWeight.SemiBold)
            ImageSaveFormat.entries.forEach { fmt ->
              MlpChoiceChip(
                selected = uiState.imageSaveFormat == fmt,
                onClick = { viewModel.setImageSaveFormat(fmt) },
                label = fmt.label
              )
            }
          }

          Button(
            onClick = { startFloatingCaptureFlow(openAreaPicker = false) },
            colors = ButtonDefaults.buttonColors(
              containerColor = if (nextStep == GuidedNextStep.START_CAPTURE_BUBBLE) Color(0xFF0284C7) else brandBlue
            ),
            border = if (nextStep == GuidedNextStep.START_CAPTURE_BUBBLE) glowStroke else null,
            shape = RoundedCornerShape(999.dp),
            modifier = Modifier.fillMaxWidth()
          ) {
            Text(
              if (uiState.captureGoal == CaptureGoal.IMAGES_ONLY) "Start Floating Capture (${uiState.imageSaveFormat.label})" else "Start Floating Capture Bubble",
              color = Color.White,
              fontWeight = FontWeight.SemiBold
            )
          }
        }
      }

      // Card 2: Batch Images & Multi-Page PDF Queue + Thumbnail Preview
      Card(
        colors = CardDefaults.cardColors(containerColor = cardColor),
        border = BorderStroke(1.dp, borderColor),
        shape = RoundedCornerShape(16.dp),
        modifier = Modifier.fillMaxWidth()
      ) {
        Column(modifier = Modifier.padding(14.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
          Row(
            modifier = Modifier.fillMaxWidth(),
            horizontalArrangement = Arrangement.SpaceBetween,
            verticalAlignment = Alignment.CenterVertically
          ) {
            Text(
              "2. Batch Images & Multi-Page PDF",
              fontWeight = FontWeight.Bold,
              fontSize = 14.sp,
              color = textHeading
            )
            Surface(color = badgeBg, shape = RoundedCornerShape(99.dp)) {
              Text(
                "Queued: ${uiState.pages.size}",
                color = badgeFg,
                fontWeight = FontWeight.Bold,
                fontSize = 12.sp,
                modifier = Modifier.padding(horizontal = 10.dp, vertical = 4.dp)
              )
            }
          }

          Row(horizontalArrangement = Arrangement.spacedBy(8.dp), modifier = Modifier.fillMaxWidth()) {
            OutlinedButton(
              onClick = {
                multiImagePicker.launch(
                  PickVisualMediaRequest(ActivityResultContracts.PickVisualMedia.ImageOnly)
                )
              },
              modifier = Modifier.weight(1f),
              border = if (nextStep == GuidedNextStep.IDLE) glowStroke else BorderStroke(1.dp, borderColor),
              shape = RoundedCornerShape(999.dp)
            ) {
              Text("+ Pick Images", color = textPrimary)
            }
            OutlinedButton(
              onClick = { pdfPicker.launch(arrayOf("application/pdf")) },
              modifier = Modifier.weight(1f),
              border = BorderStroke(1.dp, borderColor),
              shape = RoundedCornerShape(999.dp)
            ) {
              Text("+ Pick PDF", color = textPrimary)
            }
          }

          if (uiState.pages.isNotEmpty()) {
            Surface(
              color = if (isDark) Color(0xFF064E3B) else Color(0xFFECFDF5),
              border = BorderStroke(1.dp, Color(0x5510B981)),
              shape = RoundedCornerShape(10.dp),
              modifier = Modifier.fillMaxWidth()
            ) {
              Column(modifier = Modifier.padding(10.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                val namesPreview = uiState.pages.take(2).joinToString(", ") { it.label } +
                  if (uiState.pages.size > 2) " +${uiState.pages.size - 2} more" else ""
                Text(
                  "✓ Selected ${uiState.pages.size} item(s): $namesPreview — Tap 'OCR Queue & Copy'",
                  color = if (isDark) Color(0xFF6EE7B7) else Color(0xFF047857),
                  fontWeight = FontWeight.Bold,
                  fontSize = 12.sp
                )
                LazyRow(
                  horizontalArrangement = Arrangement.spacedBy(8.dp),
                  contentPadding = PaddingValues(vertical = 2.dp)
                ) {
                  itemsIndexed(uiState.pages) { idx, page ->
                    Column(modifier = Modifier.width(80.dp), horizontalAlignment = Alignment.CenterHorizontally) {
                      Box(
                        modifier = Modifier
                          .width(80.dp)
                          .height(92.dp)
                          .clip(RoundedCornerShape(6.dp))
                          .background(Color(0xFF0F172A))
                      ) {
                        if (!page.bitmap.isRecycled) {
                          Image(
                            bitmap = page.bitmap.asImageBitmap(),
                            contentDescription = page.label,
                            contentScale = ContentScale.Crop,
                            modifier = Modifier.fillMaxSize()
                          )
                        }
                        Text(
                          "${idx + 1}",
                          color = Color.White,
                          fontSize = 10.sp,
                          fontWeight = FontWeight.Bold,
                          modifier = Modifier
                            .align(Alignment.BottomStart)
                            .background(Color(0xAA0F172A), RoundedCornerShape(topEnd = 4.dp))
                            .padding(horizontal = 5.dp, vertical = 2.dp)
                        )
                        Surface(
                          onClick = { viewModel.removePageAt(idx) },
                          color = Color(0xCCDC2626),
                          shape = CircleShape,
                          modifier = Modifier
                            .align(Alignment.TopEnd)
                            .padding(3.dp)
                            .size(20.dp)
                        ) {
                          Box(contentAlignment = Alignment.Center) {
                            Text("×", color = Color.White, fontSize = 12.sp, fontWeight = FontWeight.Bold)
                          }
                        }
                      }
                      Text(
                        page.label,
                        fontSize = 10.sp,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                        color = textMuted,
                        modifier = Modifier.padding(top = 2.dp)
                      )
                    }
                  }
                }
              }
            }
          }

          // OCR Engine Mode: Smart Auto vs Local Hardware vs AI Vision
          Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
            Text(
              "OCR Engine",
              fontSize = 12.sp,
              fontWeight = FontWeight.SemiBold,
              color = textPrimary
            )
            Row(
              modifier = Modifier.horizontalScroll(rememberScrollState()),
              horizontalArrangement = Arrangement.spacedBy(6.dp)
            ) {
              OcrEngineMode.entries.forEach { mode ->
                MlpChoiceChip(
                  selected = uiState.ocrMode == mode,
                  onClick = { viewModel.setOcrMode(mode) },
                  label = mode.label
                )
              }
            }

            if (uiState.ocrMode != OcrEngineMode.STANDARD_PRINT) {
              Row(
                modifier = Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.SpaceBetween,
                verticalAlignment = Alignment.CenterVertically
              ) {
                val keysCount = remember(uiState.visionApiKey) { VisionOcrEngine.splitApiKeys(uiState.visionApiKey).size }
                val configured = uiState.visionProvider == VisionProvider.CUSTOM || keysCount > 0
                Text(
                  when {
                    uiState.visionProvider == VisionProvider.CUSTOM -> "Ollama / Custom endpoint ready"
                    keysCount > 1 -> "$keysCount Gemini API keys configured (auto-failover)"
                    keysCount == 1 -> "1 Gemini API key ready"
                    uiState.ocrMode == OcrEngineMode.SMART_AUTO -> "Optional: add Gemini key(s) for handwriting / math"
                    else -> "API key needed — tap 'AI Keys' or use Smart Auto"
                  },
                  fontSize = 11.5.sp,
                  color = if (configured) Color(0xFF16A34A) else Color(0xFFD97706),
                  fontWeight = FontWeight.Medium,
                  modifier = Modifier.weight(1f)
                )
                OutlinedButton(
                  onClick = viewModel::openVisionDialog,
                  border = if (nextStep == GuidedNextStep.SETUP_VISION_KEY) glowStroke else BorderStroke(1.dp, borderColor),
                  shape = RoundedCornerShape(999.dp),
                  contentPadding = PaddingValues(horizontal = 12.dp, vertical = 4.dp)
                ) {
                  Text(if (keysCount > 0) "AI Keys ($keysCount)" else "Add AI Keys", fontSize = 11.5.sp, color = textPrimary)
                }
              }
            }
          }

          Row(
            modifier = Modifier.fillMaxWidth(),
            horizontalArrangement = Arrangement.SpaceBetween,
            verticalAlignment = Alignment.CenterVertically
          ) {
            Text("Output Format", fontSize = 12.sp, fontWeight = FontWeight.SemiBold, color = textMuted)
            TextButton(
              onClick = { showAdvancedOptions = !showAdvancedOptions },
              contentPadding = PaddingValues(horizontal = 8.dp, vertical = 2.dp)
            ) {
              Text(if (showAdvancedOptions) "Options ▴" else "Options ▾", fontSize = 12.sp, color = textHeading)
            }
          }

          Row(
            modifier = Modifier.horizontalScroll(rememberScrollState()),
            horizontalArrangement = Arrangement.spacedBy(6.dp)
          ) {
            MlpChoiceChip(
              selected = !uiState.tableMode && !uiState.mathLatex && !uiState.markdownMode,
              onClick = {
                viewModel.setTableMode(false)
                viewModel.setMarkdownMode(false)
                viewModel.setMathLatex(false)
              },
              label = "Normal Text"
            )
            MlpChoiceChip(
              selected = uiState.markdownMode,
              onClick = { viewModel.setMarkdownMode(true) },
              label = "Markdown (.md)"
            )
            MlpChoiceChip(
              selected = uiState.tableMode,
              onClick = { viewModel.setTableMode(true) },
              label = "Table (CSV/Excel)"
            )
            MlpChoiceChip(
              selected = uiState.mathLatex,
              onClick = { viewModel.setMathLatex(true) },
              label = "LaTeX Math"
            )
          }

          Row(
            modifier = Modifier.horizontalScroll(rememberScrollState()),
            horizontalArrangement = Arrangement.spacedBy(6.dp),
            verticalAlignment = Alignment.CenterVertically
          ) {
            Text("Translate:", fontSize = 11.5.sp, fontWeight = FontWeight.SemiBold, color = textPrimary)
            listOf("Off", "English", "Hindi", "Tamil", "Bengali", "Spanish", "French", "Japanese").forEach { lang ->
              MlpChoiceChip(
                selected = uiState.translateTo == lang,
                onClick = { viewModel.setTranslateTo(lang) },
                label = if (lang == "Off") "Original" else lang,
                fontSizeSp = 11f
              )
            }
          }

          if (showAdvancedOptions) {
            Surface(
              color = subBg,
              shape = RoundedCornerShape(10.dp),
              modifier = Modifier.fillMaxWidth()
            ) {
              Column(modifier = Modifier.padding(horizontal = 10.dp, vertical = 6.dp), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                Row(modifier = Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                  Checkbox(checked = uiState.boostInk, onCheckedChange = viewModel::setBoostInk)
                  Text("Boost Ink", fontSize = 12.sp, color = textPrimary, modifier = Modifier.weight(1f))
                  Checkbox(checked = uiState.upscale2x, onCheckedChange = viewModel::setUpscale2x)
                  Text("2x Upscale", fontSize = 12.sp, color = textPrimary, modifier = Modifier.weight(1f))
                }
                Row(modifier = Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                  Checkbox(checked = uiState.includePageHeaders, onCheckedChange = viewModel::setIncludePageHeaders)
                  Text("Page labels", fontSize = 12.sp, color = textPrimary, modifier = Modifier.weight(1f))
                  Checkbox(checked = uiState.stripWatermarks, onCheckedChange = viewModel::setStripWatermarks)
                  Text("Strip headers", fontSize = 12.sp, color = textPrimary, modifier = Modifier.weight(1f))
                }
                Row(modifier = Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                  Checkbox(checked = uiState.autoResetQueue, onCheckedChange = viewModel::setAutoResetQueue)
                  Text("Auto-reset", fontSize = 12.sp, color = textPrimary, modifier = Modifier.weight(1f))
                  Checkbox(checked = uiState.appendOutput, onCheckedChange = viewModel::setAppendOutput)
                  Text("Append", fontSize = 12.sp, color = textPrimary, modifier = Modifier.weight(1f))
                }
                Row(modifier = Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                  Checkbox(checked = uiState.scanQrBarcodes, onCheckedChange = viewModel::setScanQrBarcodes)
                  Text("Scan QR / Barcodes", fontSize = 12.sp, color = textPrimary, modifier = Modifier.weight(1f))
                  Checkbox(checked = uiState.autoBorderCrop, onCheckedChange = viewModel::setAutoBorderCrop)
                  Text("Auto Trim Borders", fontSize = 12.sp, color = textPrimary, modifier = Modifier.weight(1f))
                }
                Row(verticalAlignment = Alignment.CenterVertically) {
                  Checkbox(checked = uiState.offlineDevanagari, onCheckedChange = viewModel::setOfflineDevanagari)
                  Text("Offline Hindi / Devanagari Pack (ML Kit)", fontSize = 12.sp, color = textPrimary)
                }
                Row(verticalAlignment = Alignment.CenterVertically) {
                  Checkbox(checked = uiState.savePngs, onCheckedChange = viewModel::setSavePngs)
                  Text("Auto-save captured pages to Gallery (PNG)", fontSize = 12.sp, color = textPrimary)
                }
              }
            }
          }

          Row(horizontalArrangement = Arrangement.spacedBy(8.dp), modifier = Modifier.fillMaxWidth()) {
            Button(
              onClick = { viewModel.runBatchOcr(context) },
              enabled = uiState.pages.isNotEmpty() && !uiState.isProcessing,
              colors = ButtonDefaults.buttonColors(
                containerColor = if (nextStep == GuidedNextStep.RUN_OCR_QUEUE) Color(0xFF0F766E) else brandBlue
              ),
              border = if (nextStep == GuidedNextStep.RUN_OCR_QUEUE) glowStroke else null,
              shape = RoundedCornerShape(999.dp),
              modifier = Modifier.weight(1f)
            ) {
              Text("OCR Queue & Copy", color = Color.White, fontWeight = FontWeight.SemiBold)
            }
            OutlinedButton(
              onClick = viewModel::clearQueue,
              enabled = uiState.pages.isNotEmpty() && !uiState.isProcessing,
              border = BorderStroke(1.dp, borderColor),
              shape = RoundedCornerShape(999.dp)
            ) {
              Text("Clear Queue", color = textPrimary)
            }
          }

          if (uiState.pages.isNotEmpty()) {
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp), modifier = Modifier.fillMaxWidth()) {
              OutlinedButton(
                onClick = { viewModel.saveQueueAsImages(context, ImageSaveFormat.PNG) },
                enabled = !uiState.isProcessing,
                modifier = Modifier.weight(1f),
                border = BorderStroke(1.dp, borderColor),
                shape = RoundedCornerShape(999.dp)
              ) {
                Text("Save PNGs", color = textPrimary, fontSize = 12.sp)
              }
              OutlinedButton(
                onClick = { viewModel.saveQueueAsImages(context, ImageSaveFormat.JPG) },
                enabled = !uiState.isProcessing,
                modifier = Modifier.weight(1f),
                border = BorderStroke(1.dp, borderColor),
                shape = RoundedCornerShape(999.dp)
              ) {
                Text("Save JPGs", color = textPrimary, fontSize = 12.sp)
              }
              OutlinedButton(
                onClick = { savePdfLauncher.launch("mlpocr-captures.pdf") },
                enabled = !uiState.isProcessing,
                modifier = Modifier.weight(1f),
                border = BorderStroke(1.dp, borderColor),
                shape = RoundedCornerShape(999.dp)
              ) {
                Text("Images PDF", color = textPrimary, fontSize = 12.sp)
              }
            }
          }
        }
      }

      if (uiState.isProcessing) {
        LinearProgressIndicator(modifier = Modifier.fillMaxWidth())
      }

      Row(
        modifier = Modifier.fillMaxWidth(),
        horizontalArrangement = Arrangement.SpaceBetween,
        verticalAlignment = Alignment.CenterVertically
      ) {
        Text(
          uiState.statusText + if (uiState.progressText.isNotEmpty()) " (${uiState.progressText})" else "",
          fontSize = 12.sp,
          color = textMuted,
          fontWeight = FontWeight.Medium,
          modifier = Modifier.weight(1f)
        )
        if (uiState.pages.isNotEmpty() || uiState.outputText.isNotEmpty()) {
          TextButton(onClick = viewModel::resetSession) {
            Text("Reset All", color = Color(0xFFEF4444), fontSize = 12.sp, fontWeight = FontWeight.SemiBold)
          }
        }
      }

      // Card 3: Output Editor & Export
      Card(
        colors = CardDefaults.cardColors(containerColor = cardColor),
        border = BorderStroke(1.dp, borderColor),
        shape = RoundedCornerShape(16.dp),
        modifier = Modifier.fillMaxWidth()
      ) {
        Column(modifier = Modifier.padding(14.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
          val lineCount = if (uiState.outputText.isEmpty()) 0 else uiState.outputText.lines().size
          val compareSource = remember(uiState.pages, uiState.lastExtractedPages) {
            (if (uiState.pages.isNotEmpty()) uiState.pages else uiState.lastExtractedPages)
              .filter { !it.bitmap.isRecycled }
          }
          val safeCompareIdx = if (compareSource.isEmpty()) 0 else comparePhotoIdx.coerceIn(0, compareSource.lastIndex)
          Row(
            modifier = Modifier.fillMaxWidth(),
            horizontalArrangement = Arrangement.SpaceBetween,
            verticalAlignment = Alignment.CenterVertically
          ) {
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
              Text(
                "Live Text Editor",
                fontWeight = FontWeight.Bold,
                fontSize = 13.5.sp,
                color = textHeading
              )
              if (uiState.streamingStatus.isNotBlank()) {
                Surface(color = Color(0xFF0F766E), shape = RoundedCornerShape(999.dp)) {
                  Text(
                    uiState.streamingStatus,
                    color = Color.White,
                    fontSize = 10.5.sp,
                    fontWeight = FontWeight.SemiBold,
                    modifier = Modifier.padding(horizontal = 8.dp, vertical = 2.dp)
                  )
                }
              }
              if (compareSource.isNotEmpty()) {
                OutlinedButton(
                  onClick = { showComparePhoto = !showComparePhoto },
                  border = BorderStroke(1.dp, if (showComparePhoto) brandBlue else borderColor),
                  shape = RoundedCornerShape(999.dp),
                  contentPadding = PaddingValues(horizontal = 10.dp, vertical = 2.dp),
                  modifier = Modifier.height(28.dp)
                ) {
                  Text(
                    if (showComparePhoto) "Hide Photo" else "Compare Photo",
                    fontSize = 11.sp,
                    color = if (showComparePhoto) brandBlue else textPrimary
                  )
                }
              }
            }
            Text("${uiState.outputText.length} chars • $lineCount lines", fontSize = 11.5.sp, color = textMuted)
          }

          if (showComparePhoto && compareSource.isNotEmpty()) {
            val activeSnap = compareSource[safeCompareIdx]
            Surface(
              color = subBg,
              shape = RoundedCornerShape(10.dp),
              border = BorderStroke(1.dp, borderColor),
              modifier = Modifier.fillMaxWidth()
            ) {
              Column(modifier = Modifier.padding(8.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                Row(
                  modifier = Modifier.fillMaxWidth(),
                  horizontalArrangement = Arrangement.SpaceBetween,
                  verticalAlignment = Alignment.CenterVertically
                ) {
                  Text(
                    "Photo (${safeCompareIdx + 1}/${compareSource.size}): ${activeSnap.label}",
                    fontSize = 11.5.sp,
                    fontWeight = FontWeight.SemiBold,
                    color = textMuted,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                    modifier = Modifier.weight(1f)
                  )
                  Row(horizontalArrangement = Arrangement.spacedBy(4.dp)) {
                    OutlinedButton(
                      onClick = { comparePhotoIdx = (safeCompareIdx - 1).coerceAtLeast(0) },
                      enabled = safeCompareIdx > 0,
                      contentPadding = PaddingValues(horizontal = 10.dp, vertical = 2.dp),
                      modifier = Modifier.height(28.dp)
                    ) { Text("‹", fontSize = 13.sp, color = textPrimary) }
                    OutlinedButton(
                      onClick = { comparePhotoIdx = (safeCompareIdx + 1).coerceAtMost(compareSource.lastIndex) },
                      enabled = safeCompareIdx < compareSource.lastIndex,
                      contentPadding = PaddingValues(horizontal = 10.dp, vertical = 2.dp),
                      modifier = Modifier.height(28.dp)
                    ) { Text("›", fontSize = 13.sp, color = textPrimary) }
                  }
                }
                Image(
                  bitmap = activeSnap.bitmap.asImageBitmap(),
                  contentDescription = "Captured reference photo",
                  contentScale = ContentScale.Fit,
                  modifier = Modifier
                    .fillMaxWidth()
                    .heightIn(max = 220.dp)
                    .clip(RoundedCornerShape(8.dp))
                )
              }
            }
          }

          OutlinedTextField(
            value = uiState.outputText,
            onValueChange = viewModel::updateOutputText,
            modifier = Modifier
              .fillMaxWidth()
              .heightIn(min = 210.dp, max = 360.dp),
            textStyle = TextStyle(fontFamily = FontFamily.Monospace, fontSize = uiState.editorFontSp.sp, color = textPrimary),
            colors = OutlinedTextFieldDefaults.colors(
              focusedBorderColor = Color(0xFF3B82F6),
              unfocusedBorderColor = borderColor,
              focusedTextColor = textPrimary,
              unfocusedTextColor = textPrimary
            ),
            placeholder = { Text("Extracted text from all pages will appear here...", color = textMuted) }
          )

          if (uiState.outputText.isBlank()) {
            Text(
              "Capture a screen or pick Images / PDF above — Copy, Excel/CSV, and Share tools appear once text is ready.",
              fontSize = 11.5.sp,
              color = textMuted
            )
          } else {
            if (hasTableOut) {
              Row(horizontalArrangement = Arrangement.spacedBy(8.dp), modifier = Modifier.fillMaxWidth()) {
                Button(
                  onClick = { viewModel.copyExcelTsvToClipboard(context) },
                  colors = ButtonDefaults.buttonColors(containerColor = brandBlue),
                  border = if (nextStep == GuidedNextStep.EXPORT_TABLE) glowStroke else null,
                  shape = RoundedCornerShape(999.dp),
                  modifier = Modifier.weight(1f)
                ) {
                  Text("Copy Excel", color = Color.White, fontWeight = FontWeight.SemiBold)
                }
                OutlinedButton(
                  onClick = { saveCsvLauncher.launch("mlpocr-table.csv") },
                  modifier = Modifier.weight(1f),
                  border = BorderStroke(1.dp, borderColor),
                  shape = RoundedCornerShape(999.dp)
                ) {
                  Text("Save .csv", color = textPrimary)
                }
              }
              Row(horizontalArrangement = Arrangement.spacedBy(8.dp), modifier = Modifier.fillMaxWidth()) {
                OutlinedButton(
                  onClick = { viewModel.copyToClipboard(context) },
                  modifier = Modifier.weight(1f),
                  border = BorderStroke(1.dp, borderColor),
                  shape = RoundedCornerShape(999.dp)
                ) {
                  Text("Copy All", color = textPrimary)
                }
                OutlinedButton(
                  onClick = { saveTxtLauncher.launch("extracted-pages.txt") },
                  modifier = Modifier.weight(1f),
                  border = BorderStroke(1.dp, borderColor),
                  shape = RoundedCornerShape(999.dp)
                ) {
                  Text("Save .txt", color = textPrimary)
                }
              }
            } else {
              Row(horizontalArrangement = Arrangement.spacedBy(8.dp), modifier = Modifier.fillMaxWidth()) {
                Button(
                  onClick = { viewModel.copyToClipboard(context) },
                  colors = ButtonDefaults.buttonColors(containerColor = brandBlue),
                  border = if (nextStep == GuidedNextStep.EXPORT_TEXT) glowStroke else null,
                  shape = RoundedCornerShape(999.dp),
                  modifier = Modifier.weight(1f)
                ) {
                  Text("Copy All", color = Color.White, fontWeight = FontWeight.SemiBold)
                }
                OutlinedButton(
                  onClick = { saveTextPdfLauncher.launch("mlpocr-edited-text.pdf") },
                  modifier = Modifier.weight(1f),
                  border = BorderStroke(1.dp, borderColor),
                  shape = RoundedCornerShape(999.dp)
                ) {
                  Text("Save Text PDF", color = textPrimary, fontSize = 12.sp)
                }
              }
              Row(horizontalArrangement = Arrangement.spacedBy(8.dp), modifier = Modifier.fillMaxWidth()) {
                OutlinedButton(
                  onClick = { saveTxtLauncher.launch("extracted-pages.txt") },
                  modifier = Modifier.weight(1f),
                  border = BorderStroke(1.dp, borderColor),
                  shape = RoundedCornerShape(999.dp)
                ) {
                  Text("Save .txt", color = textPrimary)
                }
                OutlinedButton(
                  onClick = { viewModel.copyExcelTsvToClipboard(context) },
                  modifier = Modifier.weight(1f),
                  border = BorderStroke(1.dp, borderColor),
                  shape = RoundedCornerShape(999.dp)
                ) {
                  Text("Copy Excel", color = textPrimary)
                }
                OutlinedButton(
                  onClick = { saveCsvLauncher.launch("mlpocr-table.csv") },
                  modifier = Modifier.weight(1f),
                  border = BorderStroke(1.dp, borderColor),
                  shape = RoundedCornerShape(999.dp)
                ) {
                  Text("Save .csv", color = textPrimary)
                }
              }
            }

            Row(horizontalArrangement = Arrangement.spacedBy(8.dp), modifier = Modifier.fillMaxWidth()) {
              if (nextStep == GuidedNextStep.EXPORT_MARKDOWN) {
                Button(
                  onClick = { saveMdLauncher.launch("mlpocr-note.md") },
                  colors = ButtonDefaults.buttonColors(containerColor = brandBlue),
                  border = glowStroke,
                  shape = RoundedCornerShape(999.dp),
                  modifier = Modifier.weight(1f)
                ) {
                  Text("Save .md", color = Color.White, fontWeight = FontWeight.SemiBold)
                }
              } else {
                OutlinedButton(
                  onClick = { saveMdLauncher.launch("mlpocr-note.md") },
                  modifier = Modifier.weight(1f),
                  border = BorderStroke(1.dp, borderColor),
                  shape = RoundedCornerShape(999.dp)
                ) {
                  Text("Save .md", color = textPrimary)
                }
              }
              OutlinedButton(
                onClick = {
                  val share = Intent(Intent.ACTION_SEND).apply {
                    type = "text/plain"
                    putExtra(Intent.EXTRA_TEXT, uiState.outputText)
                  }
                  context.startActivity(Intent.createChooser(share, "Share Extracted Text"))
                },
                modifier = Modifier.weight(1f),
                border = BorderStroke(1.dp, borderColor),
                shape = RoundedCornerShape(999.dp)
              ) {
                Text("Share", color = textPrimary)
              }
              OutlinedButton(
                onClick = viewModel::cleanOutputText,
                border = BorderStroke(1.dp, borderColor),
                shape = RoundedCornerShape(999.dp)
              ) {
                Text("Clean", color = textPrimary)
              }
              TextButton(onClick = viewModel::clearOutputText) {
                Text("Clear", color = Color(0xFFEF4444), fontWeight = FontWeight.SemiBold)
              }
            }
          }
        }
      }
      Spacer(modifier = Modifier.height(12.dp))
    }
  }

  if (showSettingsSubPage) {
    SettingsSubPageDialog(
      uiState = uiState,
      activeTab = activeSettingsTab,
      isDark = isDark,
      bgColor = bgColor,
      cardColor = cardColor,
      subBg = subBg,
      borderColor = borderColor,
      textPrimary = textPrimary,
      textHeading = textHeading,
      textMuted = textMuted,
      brandBlue = brandBlue,
      topBarBg = topBarBg,
      topBarTitleFg = topBarTitleFg,
      onSelectTab = { activeSettingsTab = it },
      onDismiss = { activeSettingsTab = null; showSettingsSubPage = false },
      onOpenInfo = { activeSettingsTab = null; showSettingsSubPage = false; if (it == InfoDialogType.WHATS_NEW) viewModel.markWhatsNewSeen(); activeDialog = it },
      onOpenVisionSetup = { activeSettingsTab = null; showSettingsSubPage = false; viewModel.openVisionDialog() },
      onSelectTheme = viewModel::setThemeMode,
      onSelectFontSp = viewModel::setEditorFontSp,
      onToggleGuided = viewModel::setShowGuidedHighlights,
      onToggleKeepAwake = viewModel::setKeepScreenAwake,
      onToggleSkipDuplicates = viewModel::setSkipDuplicates,
      onSelectEngine = viewModel::setOcrMode,
      onSelectFormat = { fmt ->
        when (fmt) {
          "markdown" -> viewModel.setMarkdownMode(true)
          "table" -> viewModel.setTableMode(true)
          "latex" -> viewModel.setMathLatex(true)
          else -> viewModel.clearOutputFormatToNormal()
        }
      },
      onToggleUpscale = viewModel::setUpscale2x,
      onToggleBoostInk = viewModel::setBoostInk,
      onTogglePageHeaders = viewModel::setIncludePageHeaders,
      onToggleStripWm = viewModel::setStripWatermarks,
      onToggleSavePngs = viewModel::setSavePngs,
      onToggleAutoReset = viewModel::setAutoResetQueue,
      onToggleAppend = viewModel::setAppendOutput,
      onToggleUpdateNotify = {
        val turnedOn = viewModel.toggleUpdateNotifications()
        if (turnedOn && Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU &&
          ContextCompat.checkSelfPermission(context, Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED
        ) {
          updateNotifPermLauncher.launch(Manifest.permission.POST_NOTIFICATIONS)
        }
      },
      onToggleWorkNotify = viewModel::setWorkNotifyEnabled,
      onToggleWorkSound = viewModel::setWorkSoundEnabled,
      onChangeSoundVolume = viewModel::setWorkSoundVolume,
      onTestSound = { viewModel.testSoundAndNotify(context) },
      onCheckUpdates = { activeSettingsTab = null; showSettingsSubPage = false; viewModel.checkForUpdates() },
      onOpenReleases = {
        activeSettingsTab = null; showSettingsSubPage = false
        viewModel.openUpdateDownload(context, "https://github.com/rawh00l/multi-page-screen-ocr/blob/main/DOWNLOADS.md")
      },
      onRunShortcut = { action ->
        activeSettingsTab = null; showSettingsSubPage = false
        when (action) {
          "bubble" -> startFloatingCaptureFlow(openAreaPicker = false)
          "area" -> startFloatingCaptureFlow(openAreaPicker = true)
          "images" -> multiImagePicker.launch(PickVisualMediaRequest(ActivityResultContracts.PickVisualMedia.ImageOnly))
          "pdf" -> pdfPicker.launch(arrayOf("application/pdf"))
          "run_ocr" -> viewModel.runBatchOcr(context)
          "cycle_format" -> viewModel.cycleOutputFormat()
          "toggle_engine" -> viewModel.setOcrMode(
            when (uiState.ocrMode) {
              OcrEngineMode.SMART_AUTO -> OcrEngineMode.STANDARD_PRINT
              OcrEngineMode.STANDARD_PRINT -> OcrEngineMode.AI_VISION
              OcrEngineMode.AI_VISION -> OcrEngineMode.SMART_AUTO
            }
          )
          "save_pdf" -> if (uiState.pages.isNotEmpty()) savePdfLauncher.launch("mlpocr-captures.pdf") else viewModel.showAlert("Queue Empty", "Add images or screenshots first to export PDF.")
          "save_png" -> if (uiState.pages.isNotEmpty()) viewModel.saveQueueAsPngs(context) else viewModel.showAlert("Queue Empty", "Add images or screenshots first to save PNGs.")
          "reset" -> viewModel.resetSession()
          "guide" -> { activeDialog = InfoDialogType.GUIDE }
        }
      },
      choiceChip = { selected, onClick, lbl -> MlpChoiceChip(selected, onClick, lbl, 12f) }
    )
  }

  activeDialog?.let { dlgType ->
    InfoModalDialog(type = dlgType, isDark = isDark, onDismiss = { activeDialog = null })
  }

  if (uiState.showVisionDialog) {
    var selProvider by remember(uiState.showVisionDialog) { mutableStateOf(uiState.visionProvider) }
    var keyInput by remember(uiState.showVisionDialog) { mutableStateOf(uiState.visionApiKey) }
    var epInput by remember(uiState.showVisionDialog) { mutableStateOf(uiState.visionEndpoint) }
    var modelInput by remember(uiState.showVisionDialog) { mutableStateOf(uiState.visionModel) }
    val keyCountNow = remember(keyInput) { VisionOcrEngine.splitApiKeys(keyInput).size }
    AlertDialog(
      onDismissRequest = viewModel::dismissVisionDialog,
      containerColor = cardColor,
      title = { Text("Multi-Key AI Vision Setup", fontWeight = FontWeight.Bold, color = textHeading) },
      text = {
        Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
          Text(
            "Add 1 or more free Gemini API keys (1 per line). If one key reaches its limit mid-batch, MLPocr automatically switches to the next key.",
            fontSize = 12.sp,
            color = textMuted
          )
          Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
            VisionProvider.entries.forEach { vp ->
              MlpChoiceChip(
                selected = selProvider == vp,
                onClick = { selProvider = vp },
                label = if (vp == VisionProvider.GEMINI) "Gemini (Multi-Key)" else "Ollama / Custom",
                fontSizeSp = 11f
              )
            }
          }
          OutlinedTextField(
            value = keyInput,
            onValueChange = { keyInput = it },
            label = { Text("API Keys — $keyCountNow configured (1 per line)", fontSize = 12.sp) },
            minLines = 3,
            maxLines = 6,
            modifier = Modifier.fillMaxWidth()
          )
          if (selProvider == VisionProvider.CUSTOM) {
            Text(
              "Tip: To connect to Ollama on your PC over Wi-Fi, use your PC's LAN IP (e.g. http://192.168.1.5:11434/v1/chat/completions).",
              fontSize = 11.sp,
              color = textMuted
            )
            OutlinedTextField(
              value = epInput,
              onValueChange = { epInput = it },
              label = { Text("Endpoint URL", fontSize = 12.sp) },
              singleLine = true,
              modifier = Modifier.fillMaxWidth()
            )
            OutlinedTextField(
              value = modelInput,
              onValueChange = { modelInput = it },
              label = { Text("Model Name", fontSize = 12.sp) },
              singleLine = true,
              modifier = Modifier.fillMaxWidth()
            )
          }
        }
      },
      confirmButton = {
        Button(onClick = { viewModel.saveVisionConfig(selProvider, keyInput, epInput, modelInput) }) {
          Text("Save")
        }
      },
      dismissButton = {
        TextButton(onClick = viewModel::dismissVisionDialog) { Text("Cancel") }
      }
    )
  }

  if (showOverlayRationale) {
    AlertDialog(
      onDismissRequest = { showOverlayRationale = false },
      containerColor = cardColor,
      title = { Text("Allow Floating Bubble", fontWeight = FontWeight.Bold, color = textHeading) },
      text = {
        Text(
          "To show the floating Snap/Area bar over your PDF reader or browser, enable 'Display over other apps' for MLPocr on the next screen, then come back and tap Start again.",
          fontSize = 13.5.sp,
          color = textPrimary
        )
      },
      confirmButton = {
        Button(onClick = {
          showOverlayRationale = false
          val intent = Intent(
            Settings.ACTION_MANAGE_OVERLAY_PERMISSION,
            Uri.parse("package:${context.packageName}")
          )
          context.startActivity(intent)
        }) {
          Text("Open Settings")
        }
      },
      dismissButton = {
        TextButton(onClick = { showOverlayRationale = false }) { Text("Cancel") }
      }
    )
  }

  uiState.friendlyAlert?.let { alert ->
    AlertDialog(
      onDismissRequest = viewModel::dismissFriendlyAlert,
      containerColor = cardColor,
      title = { Text(alert.title, fontWeight = FontWeight.Bold, color = textHeading) },
      text = { Text(alert.message, fontSize = 13.5.sp, lineHeight = 20.sp, color = textPrimary) },
      confirmButton = {
        Button(onClick = { viewModel.handleFriendlyAlertAction(context, alert.primaryAction) }) {
          Text(alert.primaryLabel)
        }
      },
      dismissButton = {
        if (alert.secondaryLabel != null && alert.secondaryAction != null) {
          TextButton(onClick = { viewModel.handleFriendlyAlertAction(context, alert.secondaryAction) }) {
            Text(alert.secondaryLabel)
          }
        }
      }
    )
  }

  val upd = uiState.updateState
  if (upd.checking || upd.message != null) {
    AlertDialog(
      onDismissRequest = viewModel::dismissUpdateDialog,
      containerColor = cardColor,
      title = { Text("App Update", fontWeight = FontWeight.Bold, color = textHeading) },
      text = {
        Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
          Text(upd.message ?: "Checking for updates...", fontSize = 13.5.sp, color = textPrimary)
          if (upd.checking) {
            LinearProgressIndicator(modifier = Modifier.fillMaxWidth())
          }
          upd.availableRelease?.notes?.takeIf { it.isNotBlank() }?.let { notes ->
            Text(notes, fontSize = 12.sp, color = textMuted)
          }
        }
      },
      confirmButton = {
        val rel = upd.availableRelease
        if (rel != null) {
          Button(onClick = { viewModel.openUpdateDownload(context, rel.apkDownloadUrl ?: rel.htmlUrl) }) {
            Text("Download Update")
          }
        } else if (!upd.checking) {
          TextButton(onClick = viewModel::dismissUpdateDialog) { Text("Close") }
        }
      },
      dismissButton = {
        if (upd.availableRelease != null) {
          TextButton(onClick = viewModel::dismissUpdateDialog) { Text("Later") }
        }
      }
    )
  }
  }
}

@Composable
private fun InfoModalDialog(type: InfoDialogType, isDark: Boolean, onDismiss: () -> Unit) {
  val (title, body) = when (type) {
    InfoDialogType.ABOUT -> "About MLPocr" to """
      MLPocr — Multi-Page Screen, PDF & AI Vision OCR (Android v${BuildConfig.VERSION_NAME})

      • Standard Offline Print OCR: Fast on-device text recognition via Google ML Kit (100% offline, zero API key).
      • AI Vision Mode: Pro-level handwriting & cursive OCR via Google Gemini (Auto-Latest Live Model) or Local Ollama.
      • Smart Ink Enhancer ('Boost Ink') brightens faded pen strokes on dark or shadowed photos.
      • Area Select Overlay + Battery-Safe Floating Capture Bubble over any PDF/browser app.
      • Lightweight per-ABI release builds (arm64-v8a / armeabi-v7a / x86_64) + Update Push Notifications.

      License: MIT License (Open Source)
    """.trimIndent()

    InfoDialogType.WHATS_NEW -> "What's New in v${BuildConfig.VERSION_NAME}" to """
      • Smart Auto (Hardware First): Runs fast on-device ML Kit first (0 API quota on printed text) and automatically routes only handwriting, math, or translations to AI Vision!
      • Multi-Key AI Failover: Save multiple Gemini keys (1 per line) so large PDF batches switch keys seamlessly if one hits a rate limit.
      • Live Page-by-Page Streaming + Save Text PDF: Read pages immediately as they finish, edit text inline, and export directly to A4 PDF via 'Save Text PDF'.
      • Direct JPG/PNG Capture Mode: Save clean JPG or PNG screenshots from the Floating Capture Pill or Queue without running OCR.
    """.trimIndent()

    InfoDialogType.GUIDE -> "How to Use (All Features)" to """
      1. Select Capture Area (Optional):
      • Tap 'Select Area' (or 'Area' on the Floating Bubble), drag over the slide/PDF section, then tap 'Save Area'.

      2. Capture Over Any App:
      • Tap 'Start Floating Capture Bubble', open your reader app, and tap 'Snap' (or 'Auto 2s' while scrolling). Tap 'OCR (N)' when finished!

      3. Batch Photos & Local PDFs:
      • Tap '+ Pick Images' or '+ Pick PDF', check thumbnails, then tap 'OCR Queue & Copy'.

      4. Table Mode -> Excel / CSV:
      • Tick 'Table Mode' (uses AI Vision for | Col 1 | Col 2 | Markdown tables), run OCR, then tap 'Copy Excel' or 'Save .csv'.

      5. Math, Dark Mode & Exports:
      • Tick 'LaTeX Math' for ${'$'}...${'$'} / \\begin{bmatrix} output (or leave unchecked for clean Unicode symbols).
      • Dark-mode screens invert automatically for Offline ML Kit OCR; keep 'Boost Ink' ON for dim handwritten notes.
      • Export raw images anytime using 'Save PNGs' or 'Save PDF'.
    """.trimIndent()

    InfoDialogType.HELP -> "Help & Support" to """
      Maintainer: Rahul Patel
      Support Email: mlpocr-support@googlegroups.com
      Website: https://rahool.me
      GitHub: https://github.com/rawh00l/multi-page-screen-ocr
      Version: v${BuildConfig.VERSION_NAME} (MIT License)

      Troubleshooting:
      • Floating bubble not appearing? Enable 'Display over other apps' in Android Settings for this app.
      • Area cropping wrong section? Tap 'Area' on the floating bubble and re-drag, or tap 'Full Screen'.
      • Updates & Shortcuts: Open Settings -> Application to check for updates or Settings -> Shortcuts to launch actions fast.
    """.trimIndent()

    InfoDialogType.PRIVACY -> "Privacy Policy & Legal Disclaimer" to """
      1. Privacy Policy (Privacy-First OCR):
      • Standard (Offline Print) OCR runs 100% on-device using Google ML Kit with zero internet calls.
      • AI Vision mode sends images ONLY to your configured Gemini API key or your own Local Ollama endpoint.
      • Zero analytics or telemetry are ever collected. Network access for updates runs only if Update Notifications are enabled or when you tap 'Check for Updates'.

      2. User Responsibility & Copyright:
      • Users are solely responsible for ensuring they have permission to capture, OCR, or store any third-party documents, slides, or images.

      3. Disclaimer (MIT License):
      • Provided 'AS IS', without warranty of any kind.
    """.trimIndent()
  }

  AlertDialog(
    onDismissRequest = onDismiss,
    containerColor = if (isDark) Color(0xFF1E293B) else Color.White,
    title = {
      Text(
        title,
        fontWeight = FontWeight.Bold,
        color = if (isDark) Color(0xFF93C5FD) else Color(0xFF1E3A5F)
      )
    },
    text = {
      Column(modifier = Modifier.verticalScroll(rememberScrollState())) {
        Text(
          body,
          fontSize = 13.5.sp,
          lineHeight = 20.sp,
          color = if (isDark) Color(0xFFE2E8F0) else Color(0xFF334155)
        )
      }
    },
    confirmButton = {
      TextButton(onClick = onDismiss) { Text("Close") }
    }
  )
}

@OptIn(ExperimentalLayoutApi::class, ExperimentalMaterial3Api::class)
@Composable
private fun SettingsSubPageDialog(
  uiState: OcrUiState,
  activeTab: SettingsTab?,
  isDark: Boolean,
  bgColor: Color,
  cardColor: Color,
  subBg: Color,
  borderColor: Color,
  textPrimary: Color,
  textHeading: Color,
  textMuted: Color,
  brandBlue: Color,
  topBarBg: Color,
  topBarTitleFg: Color,
  onSelectTab: (SettingsTab?) -> Unit,
  onDismiss: () -> Unit,
  onOpenInfo: (InfoDialogType) -> Unit,
  onOpenVisionSetup: () -> Unit,
  onSelectTheme: (AppThemeMode) -> Unit,
  onSelectFontSp: (Float) -> Unit,
  onToggleGuided: (Boolean) -> Unit,
  onToggleKeepAwake: (Boolean) -> Unit,
  onToggleSkipDuplicates: (Boolean) -> Unit,
  onSelectEngine: (OcrEngineMode) -> Unit,
  onSelectFormat: (String) -> Unit,
  onToggleUpscale: (Boolean) -> Unit,
  onToggleBoostInk: (Boolean) -> Unit,
  onTogglePageHeaders: (Boolean) -> Unit,
  onToggleStripWm: (Boolean) -> Unit,
  onToggleSavePngs: (Boolean) -> Unit,
  onToggleAutoReset: (Boolean) -> Unit,
  onToggleAppend: (Boolean) -> Unit,
  onToggleUpdateNotify: () -> Unit,
  onToggleWorkNotify: (Boolean) -> Unit,
  onToggleWorkSound: (Boolean) -> Unit,
  onChangeSoundVolume: (Int) -> Unit,
  onTestSound: () -> Unit,
  onCheckUpdates: () -> Unit,
  onOpenReleases: () -> Unit,
  onRunShortcut: (String) -> Unit,
  choiceChip: @Composable (Boolean, () -> Unit, String) -> Unit
) {
  BackHandler {
    if (activeTab != null) onSelectTab(null) else onDismiss()
  }

  Dialog(
    onDismissRequest = onDismiss,
    properties = DialogProperties(usePlatformDefaultWidth = false, decorFitsSystemWindows = false)
  ) {
    Scaffold(
      modifier = Modifier.fillMaxSize(),
      containerColor = bgColor,
      topBar = {
        Column {
          TopAppBar(
            colors = TopAppBarDefaults.topAppBarColors(
              containerColor = topBarBg,
              titleContentColor = topBarTitleFg
            ),
            navigationIcon = {
              TextButton(
                onClick = { if (activeTab != null) onSelectTab(null) else onDismiss() },
                contentPadding = PaddingValues(horizontal = 10.dp, vertical = 4.dp)
              ) {
                Text(
                  if (activeTab != null) "‹ Settings" else "‹ Done",
                  color = brandBlue,
                  fontWeight = FontWeight.SemiBold,
                  fontSize = 14.sp
                )
              }
            },
            title = {
              Text(
                activeTab?.label ?: "Settings",
                color = topBarTitleFg,
                fontWeight = FontWeight.Bold,
                fontSize = 17.sp,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis
              )
            }
          )
          HorizontalDivider(color = borderColor)
        }
      }
    ) { innerPad ->
      Column(
        modifier = Modifier
          .padding(innerPad)
          .fillMaxSize()
          .verticalScroll(rememberScrollState())
          .padding(horizontal = 16.dp, vertical = 14.dp),
        verticalArrangement = Arrangement.spacedBy(14.dp)
      ) {
        if (activeTab == null) {
          // Apple iOS / Microsoft Fluent Settings Category Hub
          Surface(
            color = cardColor,
            border = BorderStroke(1.dp, borderColor),
            shape = RoundedCornerShape(16.dp),
            modifier = Modifier.fillMaxWidth()
          ) {
            Column(modifier = Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(4.dp)) {
              Text("MLPocr Preferences", fontSize = 16.sp, fontWeight = FontWeight.Bold, color = textPrimary)
              Text(
                "v${BuildConfig.VERSION_NAME} • Smart Hardware Routing & Multi-Key Failover",
                fontSize = 12.sp,
                color = textMuted
              )
            }
          }

          val keyCount = remember(uiState.visionApiKey) { VisionOcrEngine.splitApiKeys(uiState.visionApiKey).size }
          val curFmtLabel = when {
            uiState.markdownMode -> "Markdown"
            uiState.tableMode -> "Table CSV"
            uiState.mathLatex -> "LaTeX"
            else -> "Normal"
          }

          Surface(
            color = cardColor,
            border = BorderStroke(1.dp, borderColor),
            shape = RoundedCornerShape(16.dp),
            modifier = Modifier.fillMaxWidth()
          ) {
            Column {
              SettingsTab.entries.forEachIndexed { idx, tab ->
                val valueSummary = when (tab) {
                  SettingsTab.GENERAL -> "${if (uiState.ocrMode == OcrEngineMode.SMART_AUTO) "Smart Auto" else if (uiState.ocrMode == OcrEngineMode.AI_VISION) "AI ($keyCount)" else "Local"} • $curFmtLabel"
                  SettingsTab.APPEARANCE -> "${uiState.themeMode.label} • ${uiState.editorFontSp}sp"
                  SettingsTab.APPLICATION -> "v${BuildConfig.VERSION_NAME}"
                  SettingsTab.SHORTCUTS -> "11 Tools"
                  SettingsTab.NOTIFICATIONS -> if (uiState.workSoundEnabled) "${uiState.workSoundVolume}%" else "Muted"
                }
                Row(
                  modifier = Modifier
                    .fillMaxWidth()
                    .clickable { onSelectTab(tab) }
                    .padding(horizontal = 16.dp, vertical = 14.dp),
                  verticalAlignment = Alignment.CenterVertically,
                  horizontalArrangement = Arrangement.spacedBy(12.dp)
                ) {
                  Box(
                    modifier = Modifier
                      .size(34.dp)
                      .clip(RoundedCornerShape(9.dp))
                      .background(Color(tab.accentHex)),
                    contentAlignment = Alignment.Center
                  ) {
                    Canvas(modifier = Modifier.size(16.dp)) {
                      when (tab) {
                        SettingsTab.GENERAL -> {
                          drawLine(Color.White, Offset(2f, 4f), Offset(size.width - 2f, 4f), strokeWidth = 3f, cap = StrokeCap.Round)
                          drawLine(Color.White, Offset(2f, size.height / 2f), Offset(size.width - 2f, size.height / 2f), strokeWidth = 3f, cap = StrokeCap.Round)
                          drawLine(Color.White, Offset(2f, size.height - 4f), Offset(size.width - 2f, size.height - 4f), strokeWidth = 3f, cap = StrokeCap.Round)
                        }
                        SettingsTab.APPEARANCE -> {
                          drawCircle(Color.White, radius = size.minDimension * 0.36f, style = Stroke(width = 3f))
                          drawCircle(Color.White, radius = size.minDimension * 0.14f)
                        }
                        SettingsTab.APPLICATION -> {
                          drawRect(Color.White, style = Stroke(width = 3f))
                        }
                        SettingsTab.SHORTCUTS -> {
                          drawLine(Color.White, Offset(size.width * 0.55f, 1f), Offset(size.width * 0.25f, size.height * 0.55f), strokeWidth = 3f, cap = StrokeCap.Round)
                          drawLine(Color.White, Offset(size.width * 0.25f, size.height * 0.55f), Offset(size.width * 0.75f, size.height * 0.45f), strokeWidth = 3f, cap = StrokeCap.Round)
                          drawLine(Color.White, Offset(size.width * 0.75f, size.height * 0.45f), Offset(size.width * 0.42f, size.height - 1f), strokeWidth = 3f, cap = StrokeCap.Round)
                        }
                        SettingsTab.NOTIFICATIONS -> {
                          drawArc(Color.White, startAngle = 180f, sweepAngle = 180f, useCenter = false, style = Stroke(width = 3f))
                          drawLine(Color.White, Offset(2f, size.height * 0.78f), Offset(size.width - 2f, size.height * 0.78f), strokeWidth = 3f, cap = StrokeCap.Round)
                        }
                      }
                    }
                  }
                  Column(modifier = Modifier.weight(1f)) {
                    Text(tab.label, fontSize = 14.5.sp, fontWeight = FontWeight.SemiBold, color = textPrimary)
                    Text(tab.subtitle, fontSize = 11.5.sp, color = textMuted, maxLines = 1, overflow = TextOverflow.Ellipsis)
                  }
                  Text(valueSummary, fontSize = 12.sp, color = textMuted, fontWeight = FontWeight.Medium)
                  Text("›", fontSize = 19.sp, color = textMuted, fontWeight = FontWeight.Medium)
                }
                if (idx < SettingsTab.entries.lastIndex) {
                  HorizontalDivider(color = borderColor, modifier = Modifier.padding(start = 62.dp))
                }
              }
            }
          }

          Surface(
            color = cardColor,
            border = BorderStroke(1.dp, borderColor),
            shape = RoundedCornerShape(16.dp),
            modifier = Modifier.fillMaxWidth()
          ) {
            Column {
              listOf(
                Triple(InfoDialogType.GUIDE, "Complete User Guide", "Step-by-step instructions & tips"),
                Triple(InfoDialogType.WHATS_NEW, "Release Notes (v${BuildConfig.VERSION_NAME})", "See all latest features & changes"),
                Triple(InfoDialogType.HELP, "Help & Support", "mlpocr-support@googlegroups.com"),
                Triple(InfoDialogType.PRIVACY, "Privacy Policy & Terms", "Zero telemetry • MIT Open Source")
              ).forEachIndexed { idx, (dlg, title, sub) ->
                Row(
                  modifier = Modifier
                    .fillMaxWidth()
                    .clickable { onOpenInfo(dlg) }
                    .padding(horizontal = 16.dp, vertical = 13.dp),
                  verticalAlignment = Alignment.CenterVertically
                ) {
                  Column(modifier = Modifier.weight(1f)) {
                    Text(title, fontSize = 14.sp, fontWeight = FontWeight.Medium, color = textPrimary)
                    Text(sub, fontSize = 11.5.sp, color = textMuted)
                  }
                  Text("›", fontSize = 19.sp, color = textMuted)
                }
                if (idx < 3) HorizontalDivider(color = borderColor, modifier = Modifier.padding(horizontal = 16.dp))
              }
            }
          }
        } else {
          when (activeTab) {
            SettingsTab.GENERAL -> {
              SettingsSectionCard("OCR Engine & Multi-Key Setup", cardColor, borderColor, textHeading) {
                Text("Default OCR Engine", fontSize = 12.5.sp, fontWeight = FontWeight.SemiBold, color = textPrimary)
                FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                  OcrEngineMode.entries.forEach { mode ->
                    choiceChip(uiState.ocrMode == mode, { onSelectEngine(mode) }, mode.label)
                  }
                }
                OutlinedButton(
                  onClick = onOpenVisionSetup,
                  shape = RoundedCornerShape(999.dp),
                  border = BorderStroke(1.dp, borderColor)
                ) {
                  Text("Configure Gemini API Keys / Local Ollama...", fontSize = 12.5.sp, color = textPrimary)
                }
                HorizontalDivider(color = borderColor)
                Text("Default Output Format", fontSize = 12.5.sp, fontWeight = FontWeight.SemiBold, color = textPrimary)
                FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                  val curFmt = when {
                    uiState.markdownMode -> "markdown"
                    uiState.tableMode -> "table"
                    uiState.mathLatex -> "latex"
                    else -> "unicode"
                  }
                  listOf("unicode" to "Normal Text", "markdown" to "Markdown (.md)", "table" to "Table (CSV)", "latex" to "LaTeX Math").forEach { (id, lbl) ->
                    choiceChip(curFmt == id, { onSelectFormat(id) }, lbl)
                  }
                }
              }

              SettingsSectionCard("Processing & Capture Behavior", cardColor, borderColor, textHeading) {
                SettingsToggleRow("2x Upscale (Sharpen small print)", uiState.upscale2x, textPrimary, onToggleUpscale)
                HorizontalDivider(color = borderColor)
                SettingsToggleRow("Boost Faded Ink", uiState.boostInk, textPrimary, onToggleBoostInk)
                HorizontalDivider(color = borderColor)
                SettingsToggleRow("Include Page Headers", uiState.includePageHeaders, textPrimary, onTogglePageHeaders)
                HorizontalDivider(color = borderColor)
                SettingsToggleRow("Auto-strip Repeated Watermarks (3+)", uiState.stripWatermarks, textPrimary, onToggleStripWm)
                HorizontalDivider(color = borderColor)
                SettingsToggleRow("Auto-save Captures to Gallery", uiState.savePngs, textPrimary, onToggleSavePngs)
                HorizontalDivider(color = borderColor)
                SettingsToggleRow("Auto-reset Queue After OCR", uiState.autoResetQueue, textPrimary, onToggleAutoReset)
                HorizontalDivider(color = borderColor)
                SettingsToggleRow("Append New Text to Output", uiState.appendOutput, textPrimary, onToggleAppend)
              }
            }

            SettingsTab.APPEARANCE -> {
              SettingsSectionCard("Theme Mode", cardColor, borderColor, textHeading) {
                FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                  AppThemeMode.entries.forEach { mode ->
                    choiceChip(uiState.themeMode == mode, { onSelectTheme(mode) }, mode.label)
                  }
                }
                Text("Synced immediately across every screen, chip, and dialog.", fontSize = 11.5.sp, color = textMuted)
              }

              SettingsSectionCard("Editor Typography & Visual Guides", cardColor, borderColor, textHeading) {
                Text("Editor Font Size (${uiState.editorFontSp} sp)", fontSize = 12.5.sp, fontWeight = FontWeight.SemiBold, color = textPrimary)
                FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                  listOf(12f to "12 sp", 13.5f to "13.5 sp", 15f to "15 sp", 17f to "17 sp").forEach { (sz, lbl) ->
                    choiceChip(kotlin.math.abs(uiState.editorFontSp - sz) < 0.3f, { onSelectFontSp(sz) }, lbl)
                  }
                }
                HorizontalDivider(color = borderColor)
                SettingsToggleRow("Show Next-Step Guided Highlights", uiState.showGuidedHighlights, textPrimary, onToggleGuided)
              }
            }

            SettingsTab.APPLICATION -> {
              SettingsSectionCard("About MLPocr Android", cardColor, borderColor, textHeading) {
                Text("MLPocr v${BuildConfig.VERSION_NAME} • MIT Open Source • rahool.me", fontSize = 13.sp, color = textPrimary, fontWeight = FontWeight.Medium)
                Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                  OutlinedButton(onClick = { onOpenInfo(InfoDialogType.ABOUT) }, border = BorderStroke(1.dp, borderColor)) { Text("About App", fontSize = 12.5.sp, color = textPrimary) }
                  OutlinedButton(onClick = onOpenReleases, border = BorderStroke(1.dp, borderColor)) { Text("Release History", fontSize = 12.5.sp, color = textPrimary) }
                }
              }

              SettingsSectionCard("Power & Screen Behavior", cardColor, borderColor, textHeading) {
                SettingsToggleRow("Keep Screen Awake while MLPocr is open", uiState.keepScreenAwake, textPrimary, onToggleKeepAwake)
                HorizontalDivider(color = borderColor)
                SettingsToggleRow("Skip duplicate unchanged captures in Auto mode", uiState.skipDuplicates, textPrimary, onToggleSkipDuplicates)
              }

              SettingsSectionCard("App Updates", cardColor, borderColor, textHeading) {
                SettingsToggleRow("Update Push Notifications", uiState.updateNotificationsEnabled, textPrimary) { onToggleUpdateNotify() }
                Button(
                  onClick = onCheckUpdates,
                  colors = ButtonDefaults.buttonColors(containerColor = brandBlue),
                  shape = RoundedCornerShape(999.dp)
                ) {
                  Text("Check for Updates Now", color = Color.White, fontSize = 13.sp, fontWeight = FontWeight.SemiBold)
                }
              }
            }

            SettingsTab.SHORTCUTS -> {
              SettingsSectionCard("1-Tap Quick Actions", cardColor, borderColor, textHeading) {
                val shortcuts = listOf(
                  "bubble" to "Start Floating Capture Bubble",
                  "area" to "Select Custom Capture Area",
                  "images" to "Pick Photos from Gallery",
                  "pdf" to "Pick Local PDF & Extract",
                  "run_ocr" to "Run OCR Queue & Copy",
                  "cycle_format" to "Cycle Format (Normal / .md / CSV / LaTeX)",
                  "toggle_engine" to "Cycle OCR Engine (Smart / Local / AI)",
                  "save_pdf" to "Save Queued Screens as PDF",
                  "save_png" to "Save Queued Screens as PNGs",
                  "reset" to "Reset Queue & Output",
                  "guide" to "Open Complete User Guide"
                )
                shortcuts.forEachIndexed { idx, (id, title) ->
                  Row(
                    modifier = Modifier
                      .fillMaxWidth()
                      .clickable { onRunShortcut(id) }
                      .padding(vertical = 8.dp),
                    horizontalArrangement = Arrangement.SpaceBetween,
                    verticalAlignment = Alignment.CenterVertically
                  ) {
                    Text(title, fontSize = 13.sp, color = textPrimary, modifier = Modifier.weight(1f).padding(end = 8.dp))
                    Text("Run ›", fontSize = 12.5.sp, color = brandBlue, fontWeight = FontWeight.SemiBold)
                  }
                  if (idx < shortcuts.lastIndex) HorizontalDivider(color = borderColor)
                }
              }
            }

            SettingsTab.NOTIFICATIONS -> {
              SettingsSectionCard("Completion & Update Alerts", cardColor, borderColor, textHeading) {
                SettingsToggleRow("Notify when OCR extraction completes", uiState.workNotifyEnabled, textPrimary, onToggleWorkNotify)
                HorizontalDivider(color = borderColor)
                SettingsToggleRow("Notify when a new app update drops", uiState.updateNotificationsEnabled, textPrimary) { onToggleUpdateNotify() }
              }

              SettingsSectionCard("Completion Chime & Volume", cardColor, borderColor, textHeading) {
                SettingsToggleRow("Play chime sound when work finishes", uiState.workSoundEnabled, textPrimary, onToggleWorkSound)
                Row(
                  modifier = Modifier.fillMaxWidth(),
                  horizontalArrangement = Arrangement.SpaceBetween,
                  verticalAlignment = Alignment.CenterVertically
                ) {
                  Text("Alert Volume", fontSize = 13.sp, color = textPrimary)
                  Text("${uiState.workSoundVolume}%", fontSize = 13.sp, fontWeight = FontWeight.Bold, color = textHeading)
                }
                Slider(
                  value = uiState.workSoundVolume.toFloat(),
                  onValueChange = { onChangeSoundVolume(it.toInt()) },
                  valueRange = 0f..100f,
                  enabled = uiState.workSoundEnabled
                )
                Button(
                  onClick = onTestSound,
                  colors = ButtonDefaults.buttonColors(containerColor = brandBlue),
                  shape = RoundedCornerShape(999.dp)
                ) {
                  Text("Test Sound & Notification", color = Color.White, fontSize = 13.sp, fontWeight = FontWeight.SemiBold)
                }
              }
            }
          }
        }
      }
    }
  }
}

@Composable
private fun SettingsSectionCard(
  title: String,
  bgColor: Color,
  borderColor: Color,
  headingColor: Color,
  content: @Composable () -> Unit
) {
  Card(
    colors = CardDefaults.cardColors(containerColor = bgColor),
    border = BorderStroke(1.dp, borderColor),
    shape = RoundedCornerShape(12.dp),
    modifier = Modifier.fillMaxWidth()
  ) {
    Column(modifier = Modifier.padding(12.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
      Text(title, fontWeight = FontWeight.Bold, fontSize = 13.sp, color = headingColor)
      content()
    }
  }
}

@Composable
private fun SettingsToggleRow(
  label: String,
  checked: Boolean,
  textColor: Color,
  onCheckedChange: (Boolean) -> Unit
) {
  Row(
    modifier = Modifier.fillMaxWidth(),
    horizontalArrangement = Arrangement.SpaceBetween,
    verticalAlignment = Alignment.CenterVertically
  ) {
    Text(label, fontSize = 12.5.sp, color = textColor, modifier = Modifier.weight(1f).padding(end = 8.dp))
    Switch(checked = checked, onCheckedChange = onCheckedChange)
  }
}

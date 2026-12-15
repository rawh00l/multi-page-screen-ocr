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
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.PickVisualMediaRequest
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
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
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.FilterChip
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.OutlinedTextFieldDefaults
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.TopAppBar
import androidx.compose.material3.TopAppBarDefaults
import androidx.compose.runtime.Composable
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
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.core.content.ContextCompat
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.viewmodel.compose.viewModel
import androidx.compose.ui.text.style.TextOverflow
import com.example.multipagescreenocr.BuildConfig
import com.example.multipagescreenocr.capture.FloatingCaptureService
import com.example.multipagescreenocr.data.CaptureRepository
import com.example.multipagescreenocr.ocr.VisionProvider

private enum class InfoDialogType { ABOUT, WHATS_NEW, GUIDE, HELP, PRIVACY }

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

  val isDark = when (uiState.themeMode) {
    AppThemeMode.DARK -> true
    AppThemeMode.LIGHT -> false
    AppThemeMode.AUTO -> isSystemInDarkTheme()
  }

  val bgColor = if (isDark) Color(0xFF020202) else Color(0xFFF6F8FB)
  val cardColor = if (isDark) Color(0xFF121622) else Color.White
  val textPrimary = if (isDark) Color(0xFFFFFFFF) else Color(0xFF111419)
  val textHeading = if (isDark) Color(0xFF60B5FF) else Color(0xFF0067B8)
  val textMuted = if (isDark) Color(0xFF9CA3AF) else Color(0xFF526074)
  val borderColor = if (isDark) Color(0xFF273046) else Color(0xFFD9E1EC)
  val badgeBg = if (isDark) Color(0xFF0F2544) else Color(0xFFEAF3FC)
  val badgeFg = if (isDark) Color(0xFF93C5FD) else Color(0xFF0067B8)
  val brandBlue = Color(0xFF0078D4)

  var menuExpanded by remember { mutableStateOf(false) }
  var activeDialog by remember { mutableStateOf<InfoDialogType?>(null) }
  var pendingOpenAreaPicker by remember { mutableStateOf(false) }
  var showOverlayRationale by remember { mutableStateOf(false) }
  var showAdvancedOptions by remember { mutableStateOf(false) }
  val subBg = if (isDark) Color(0xFF1A2030) else Color(0xFFF1F5F9)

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

  Scaffold(
    modifier = modifier.fillMaxSize(),
    containerColor = bgColor,
    topBar = {
      TopAppBar(
        colors = TopAppBarDefaults.topAppBarColors(
          containerColor = Color(0xFF090B10),
          titleContentColor = Color.White
        ),
            title = {
          Column {
            Text("MLPocr", fontWeight = FontWeight.Bold, fontSize = 18.sp)
            Text(
              "v${BuildConfig.VERSION_NAME} • Print & AI Vision • rahool.me",
              color = Color(0xFF9CA3AF),
              fontSize = 11.sp
            )
          }
        },
        actions = {
          if (uiState.showWhatsNewBadge) {
            TextButton(onClick = { viewModel.markWhatsNewSeen(); activeDialog = InfoDialogType.WHATS_NEW }) {
              Text(
                "New!",
                color = Color(0xFF34D399),
                fontWeight = FontWeight.Bold,
                fontSize = 12.sp
              )
            }
          }
          TextButton(onClick = viewModel::cycleThemeMode) {
            Text(
              uiState.themeMode.label,
              color = Color(0xFF93C5FD),
              fontWeight = FontWeight.SemiBold,
              fontSize = 12.5.sp
            )
          }
          Box {
            TextButton(onClick = { menuExpanded = true }) {
              Text("Menu ▾", color = Color.White, fontWeight = FontWeight.SemiBold)
            }
            DropdownMenu(expanded = menuExpanded, onDismissRequest = { menuExpanded = false }) {
              DropdownMenuItem(
                text = { Text("Theme: Auto / Light / Dark (${uiState.themeMode.label})") },
                onClick = { menuExpanded = false; viewModel.cycleThemeMode() }
              )
              DropdownMenuItem(
                text = { Text("What's New in v${BuildConfig.VERSION_NAME}") },
                onClick = { menuExpanded = false; viewModel.markWhatsNewSeen(); activeDialog = InfoDialogType.WHATS_NEW }
              )
              DropdownMenuItem(
                text = { Text("Download & Release History (GitHub)") },
                onClick = {
                  menuExpanded = false
                  viewModel.openUpdateDownload(context, "https://github.com/rawh00l/multi-page-screen-ocr/blob/main/DOWNLOADS.md")
                }
              )
              DropdownMenuItem(
                text = { Text("Check for Updates") },
                onClick = { menuExpanded = false; viewModel.checkForUpdates() }
              )
              DropdownMenuItem(
                text = {
                  Text(
                    if (uiState.updateNotificationsEnabled) "Update Notifications: ON ✓" else "Update Notifications: OFF"
                  )
                },
                onClick = {
                  menuExpanded = false
                  val turnedOn = viewModel.toggleUpdateNotifications()
                  if (turnedOn && Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU &&
                    ContextCompat.checkSelfPermission(context, Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED
                  ) {
                    updateNotifPermLauncher.launch(Manifest.permission.POST_NOTIFICATIONS)
                  }
                }
              )
              HorizontalDivider()
              DropdownMenuItem(
                text = { Text("How to Use (All Features)") },
                onClick = { menuExpanded = false; activeDialog = InfoDialogType.GUIDE }
              )
              DropdownMenuItem(
                text = { Text("About") },
                onClick = { menuExpanded = false; activeDialog = InfoDialogType.ABOUT }
              )
              DropdownMenuItem(
                text = { Text("Help & Support") },
                onClick = { menuExpanded = false; activeDialog = InfoDialogType.HELP }
              )
              HorizontalDivider()
              DropdownMenuItem(
                text = { Text("Privacy Policy & Terms") },
                onClick = { menuExpanded = false; activeDialog = InfoDialogType.PRIVACY }
              )
            }
          }
        }
      )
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
              "✨ Update ${newRel.version} available!",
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
      val nextStep = when {
        uiState.pages.isNotEmpty() && uiState.ocrMode == OcrEngineMode.AI_VISION && !isVisionReady -> GuidedNextStep.SETUP_VISION_KEY
        uiState.pages.isNotEmpty() -> GuidedNextStep.RUN_OCR_QUEUE
        outTrimmed.isNotEmpty() && hasTableOut -> GuidedNextStep.EXPORT_TABLE
        outTrimmed.isNotEmpty() && isMarkdownOut -> GuidedNextStep.EXPORT_MARKDOWN
        outTrimmed.isNotEmpty() -> GuidedNextStep.EXPORT_TEXT
        uiState.selectedRegion != null -> GuidedNextStep.START_CAPTURE_BUBBLE
        else -> GuidedNextStep.IDLE
      }
      val glowStroke = BorderStroke(2.2.dp, Color(0xFF38BDF8))
      val nextStepText = when (nextStep) {
        GuidedNextStep.IDLE -> "Step 1 → Pick Images / PDF, or Select Area + Start Floating Bubble"
        GuidedNextStep.START_CAPTURE_BUBBLE -> "Area ready! Next → Tap 'Start Floating Capture Bubble'"
        GuidedNextStep.SETUP_VISION_KEY -> "Next → Tap 'Setup Key' or switch to Standard Offline Print"
        GuidedNextStep.RUN_OCR_QUEUE -> "Next → Ready (${uiState.pages.size} queued)! Tap 'OCR Queue & Copy'"
        GuidedNextStep.EXPORT_TABLE -> "Table ready! Next → Tap 'Copy Excel' or 'Save .csv'"
        GuidedNextStep.EXPORT_MARKDOWN -> "Markdown ready! Next → Tap 'Save .md' or 'Copy All' for Notion/Obsidian"
        GuidedNextStep.EXPORT_TEXT -> "Done! Next → Paste anywhere, or tap 'Copy All' / 'Save .txt'"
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
            Text("Max Auto:", fontSize = 12.sp, color = textMuted)
            listOf(5, 10, 20, 40).forEach { count ->
              FilterChip(
                selected = uiState.maxAutoPages == count,
                onClick = { viewModel.setMaxAutoPages(count) },
                label = { Text("$count", fontSize = 11.5.sp) }
              )
            }
            Spacer(modifier = Modifier.width(6.dp))
            Text("Wait:", fontSize = 12.sp, color = textMuted)
            listOf(1500L to "1.5s", 2000L to "2s", 3500L to "3.5s").forEach { (ms, lbl) ->
              FilterChip(
                selected = uiState.autoIntervalMs == ms,
                onClick = { viewModel.setAutoIntervalMs(ms) },
                label = { Text(lbl, fontSize = 11.5.sp) }
              )
            }
          }

          Row(verticalAlignment = Alignment.CenterVertically) {
            Checkbox(checked = uiState.skipDuplicates, onCheckedChange = viewModel::setSkipDuplicates)
            Text("Auto-stop / skip when page stops changing", fontSize = 12.5.sp, color = textPrimary)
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
            Text("Start Floating Capture Bubble", color = Color.White, fontWeight = FontWeight.SemiBold)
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

          // OCR Engine Mode: Standard Offline Print vs AI Vision (Gemini/Ollama)
          Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
            Text(
              "OCR Engine",
              fontSize = 12.sp,
              fontWeight = FontWeight.SemiBold,
              color = textMuted
            )
            Row(
              modifier = Modifier.horizontalScroll(rememberScrollState()),
              horizontalArrangement = Arrangement.spacedBy(6.dp)
            ) {
              OcrEngineMode.entries.forEach { mode ->
                FilterChip(
                  selected = uiState.ocrMode == mode,
                  onClick = { viewModel.setOcrMode(mode) },
                  label = { Text(mode.label, fontSize = 11.5.sp) }
                )
              }
            }

            if (uiState.ocrMode == OcrEngineMode.AI_VISION) {
              Row(
                modifier = Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.SpaceBetween,
                verticalAlignment = Alignment.CenterVertically
              ) {
                val configured = uiState.visionProvider == VisionProvider.CUSTOM || uiState.visionApiKey.isNotBlank()
                Text(
                  if (configured) "✓ ${uiState.visionProvider.label} Ready"
                  else "API key needed — tap 'Setup Key' or switch to Offline Print",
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
                  Text("Setup Key", fontSize = 11.5.sp, color = textPrimary)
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
            FilterChip(
              selected = !uiState.tableMode && !uiState.mathLatex && !uiState.markdownMode,
              onClick = {
                viewModel.setTableMode(false)
                viewModel.setMarkdownMode(false)
                viewModel.setMathLatex(false)
              },
              label = { Text("Normal Text", fontSize = 11.5.sp) }
            )
            FilterChip(
              selected = uiState.markdownMode,
              onClick = { viewModel.setMarkdownMode(true) },
              label = { Text("Markdown (.md)", fontSize = 11.5.sp) }
            )
            FilterChip(
              selected = uiState.tableMode,
              onClick = { viewModel.setTableMode(true) },
              label = { Text("Table (CSV/Excel)", fontSize = 11.5.sp) }
            )
            FilterChip(
              selected = uiState.mathLatex,
              onClick = { viewModel.setMathLatex(true) },
              label = { Text("LaTeX Math", fontSize = 11.5.sp) }
            )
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
                onClick = { viewModel.saveQueueAsPngs(context) },
                enabled = !uiState.isProcessing,
                modifier = Modifier.weight(1f),
                border = BorderStroke(1.dp, borderColor),
                shape = RoundedCornerShape(999.dp)
              ) {
                Text("Save PNGs", color = textPrimary, fontSize = 12.5.sp)
              }
              OutlinedButton(
                onClick = { savePdfLauncher.launch("mlpocr-captures.pdf") },
                enabled = !uiState.isProcessing,
                modifier = Modifier.weight(1f),
                border = BorderStroke(1.dp, borderColor),
                shape = RoundedCornerShape(999.dp)
              ) {
                Text("Save PDF", color = textPrimary, fontSize = 12.5.sp)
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
          Row(
            modifier = Modifier.fillMaxWidth(),
            horizontalArrangement = Arrangement.SpaceBetween,
            verticalAlignment = Alignment.CenterVertically
          ) {
            Text(
              "Extracted Text (Auto-Copied)",
              fontWeight = FontWeight.Bold,
              fontSize = 13.5.sp,
              color = textHeading
            )
            Text("${uiState.outputText.length} chars • $lineCount lines", fontSize = 11.5.sp, color = textMuted)
          }

          OutlinedTextField(
            value = uiState.outputText,
            onValueChange = viewModel::updateOutputText,
            modifier = Modifier
              .fillMaxWidth()
              .heightIn(min = 210.dp, max = 360.dp),
            textStyle = TextStyle(fontFamily = FontFamily.Monospace, fontSize = 12.5.sp, color = textPrimary),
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
                  onClick = { saveTxtLauncher.launch("extracted-pages.txt") },
                  modifier = Modifier.weight(1f),
                  border = BorderStroke(1.dp, borderColor),
                  shape = RoundedCornerShape(999.dp)
                ) {
                  Text("Save .txt", color = textPrimary)
                }
              }
              Row(horizontalArrangement = Arrangement.spacedBy(8.dp), modifier = Modifier.fillMaxWidth()) {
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

  activeDialog?.let { dlgType ->
    InfoModalDialog(type = dlgType, isDark = isDark, onDismiss = { activeDialog = null })
  }

  if (uiState.showVisionDialog) {
    var selProvider by remember(uiState.showVisionDialog) { mutableStateOf(uiState.visionProvider) }
    var keyInput by remember(uiState.showVisionDialog) { mutableStateOf(uiState.visionApiKey) }
    var epInput by remember(uiState.showVisionDialog) { mutableStateOf(uiState.visionEndpoint) }
    var modelInput by remember(uiState.showVisionDialog) { mutableStateOf(uiState.visionModel) }
    AlertDialog(
      onDismissRequest = viewModel::dismissVisionDialog,
      containerColor = cardColor,
      title = { Text("Pro AI Vision Setup", fontWeight = FontWeight.Bold, color = textHeading) },
      text = {
        Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
          Text(
            "Best for tough cursive handwriting. Get a 100% free Gemini key at aistudio.google.com or use local Ollama.",
            fontSize = 12.sp,
            color = textMuted
          )
          Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
            VisionProvider.entries.forEach { vp ->
              FilterChip(
                selected = selProvider == vp,
                onClick = { selProvider = vp },
                label = { Text(if (vp == VisionProvider.GEMINI) "Gemini (Free Key)" else "Ollama / Custom", fontSize = 11.sp) }
              )
            }
          }
          OutlinedTextField(
            value = keyInput,
            onValueChange = { keyInput = it },
            label = { Text("API Key (optional for Ollama)", fontSize = 12.sp) },
            singleLine = true,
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
      • Markdown (.md) Notion/Obsidian Formatter (New in v1.8.1): Select 'Markdown (.md)' pill to transcribe notes with # headings, lists, code fences, tables & math, then tap 'Save .md'.
      • Table Mode (Excel / CSV): Select 'Table (CSV/Excel)' to extract bills, schedules & marksheets cleanly, then tap 'Copy Excel' (TSV) or 'Save .csv'.
      • Smart Next-Step Highlight & Release History: Check Menu -> How to Use and Menu -> Download & Release History (v1.0.0–v1.8.1).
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
      Support Email: pr918120@gmail.com
      GitHub: https://github.com/rawh00l/multi-page-screen-ocr
      Version: v${BuildConfig.VERSION_NAME} (MIT License)

      Troubleshooting:
      • Floating bubble not appearing? Enable 'Display over other apps' in Android Settings for this app.
      • Area cropping wrong section? Tap 'Area' on the floating bubble and re-drag, or tap 'Full Screen'.
      • Updates: Use Menu -> Check for Updates to jump directly to the matching APK for your device.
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

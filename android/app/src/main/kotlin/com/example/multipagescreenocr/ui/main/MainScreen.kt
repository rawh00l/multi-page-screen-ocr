package com.example.multipagescreenocr.ui.main

import android.Manifest
import android.app.Activity
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.media.projection.MediaProjectionManager
import android.net.Uri
import android.os.Build
import android.provider.Settings
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.PickVisualMediaRequest
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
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
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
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
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.core.content.ContextCompat
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.viewmodel.compose.viewModel
import com.example.multipagescreenocr.capture.FloatingCaptureService
import com.example.multipagescreenocr.data.CaptureRepository

private enum class InfoDialogType { ABOUT, GUIDE, HELP, PRIVACY }

private val NavyDark = Color(0xFF0F172A)
private val SlateBg = Color(0xFFF1F5F9)
private val BrandBlue = Color(0xFF2563EB)
private val BrandGreen = Color(0xFF16A34A)
private val BrandTeal = Color(0xFF0F766E)
private val NavySection = Color(0xFF1E3A5F)

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun MainScreen(
  modifier: Modifier = Modifier,
  viewModel: MainScreenViewModel = viewModel()
) {
  val context = LocalContext.current
  val uiState by viewModel.uiState.collectAsStateWithLifecycle()
  val triggerFromOverlay by CaptureRepository.triggerBatchOcr.collectAsStateWithLifecycle()

  var menuExpanded by remember { mutableStateOf(false) }
  var activeDialog by remember { mutableStateOf<InfoDialogType?>(null) }

  LaunchedEffect(triggerFromOverlay) {
    if (triggerFromOverlay) {
      CaptureRepository.consumeBatchOcrTrigger()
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

  val projectionLauncher = rememberLauncherForActivityResult(
    contract = ActivityResultContracts.StartActivityForResult()
  ) { result ->
    if (result.resultCode == Activity.RESULT_OK && result.data != null) {
      val svcIntent = Intent(context, FloatingCaptureService::class.java).apply {
        putExtra(FloatingCaptureService.EXTRA_RESULT_CODE, result.resultCode)
        putExtra(FloatingCaptureService.EXTRA_DATA, result.data)
        putExtra(FloatingCaptureService.EXTRA_SKIP_DUPLICATES, uiState.skipDuplicates)
      }
      ContextCompat.startForegroundService(context, svcIntent)
    }
  }

  val notifPermLauncher = rememberLauncherForActivityResult(
    contract = ActivityResultContracts.RequestPermission()
  ) {
    val mgr = context.getSystemService(Context.MEDIA_PROJECTION_SERVICE) as MediaProjectionManager
    projectionLauncher.launch(mgr.createScreenCaptureIntent())
  }

  fun startFloatingCaptureFlow() {
    if (!Settings.canDrawOverlays(context)) {
      val intent = Intent(
        Settings.ACTION_MANAGE_OVERLAY_PERMISSION,
        Uri.parse("package:${context.packageName}")
      )
      context.startActivity(intent)
      return
    }
    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU &&
      ContextCompat.checkSelfPermission(context, Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED
    ) {
      notifPermLauncher.launch(Manifest.permission.POST_NOTIFICATIONS)
      return
    }
    val mgr = context.getSystemService(Context.MEDIA_PROJECTION_SERVICE) as MediaProjectionManager
    projectionLauncher.launch(mgr.createScreenCaptureIntent())
  }

  Scaffold(
    modifier = modifier.fillMaxSize(),
    containerColor = SlateBg,
    topBar = {
      TopAppBar(
        colors = TopAppBarDefaults.topAppBarColors(
          containerColor = NavyDark,
          titleContentColor = Color.White
        ),
        title = {
          Column {
            Text("Multi-Page Screen OCR", fontWeight = FontWeight.Bold, fontSize = 17.sp)
            Text(
              "Offline ML Kit • 2x Upscale • Layout Sort",
              color = Color(0xFF94A3B8),
              fontSize = 11.sp
            )
          }
        },
        actions = {
          Box {
            TextButton(onClick = { menuExpanded = true }) {
              Text("Menu ▾", color = Color.White, fontWeight = FontWeight.SemiBold)
            }
            DropdownMenu(expanded = menuExpanded, onDismissRequest = { menuExpanded = false }) {
              DropdownMenuItem(
                text = { Text("About") },
                onClick = { menuExpanded = false; activeDialog = InfoDialogType.ABOUT }
              )
              DropdownMenuItem(
                text = { Text("How to Use") },
                onClick = { menuExpanded = false; activeDialog = InfoDialogType.GUIDE }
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
      // Card 1: Floating Screen Capture over Browsers / Viewers
      Card(
        colors = CardDefaults.cardColors(containerColor = Color.White),
        shape = RoundedCornerShape(10.dp),
        elevation = CardDefaults.cardElevation(defaultElevation = 1.dp),
        modifier = Modifier.fillMaxWidth()
      ) {
        Column(modifier = Modifier.padding(14.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
          Text(
            "1. Floating Screen Capture (Over Brave, Chrome & Viewers)",
            fontWeight = FontWeight.Bold,
            fontSize = 14.sp,
            color = NavySection
          )
          Text(
            "Launches a draggable bubble on top of any app. Tap Snap per page or Auto 2s while scrolling, then tap OCR to extract all pages.",
            fontSize = 12.5.sp,
            color = Color(0xFF475569)
          )
          Row(verticalAlignment = Alignment.CenterVertically) {
            Checkbox(
              checked = uiState.skipDuplicates,
              onCheckedChange = viewModel::setSkipDuplicates
            )
            Text("Auto-skip duplicate pages", fontSize = 13.sp)
          }
          Button(
            onClick = { startFloatingCaptureFlow() },
            colors = ButtonDefaults.buttonColors(containerColor = BrandBlue),
            shape = RoundedCornerShape(8.dp),
            modifier = Modifier.fillMaxWidth()
          ) {
            Text("Start Floating Screen Capture Bubble", fontWeight = FontWeight.SemiBold)
          }
        }
      }

      // Card 2: Batch Images & Multi-Page PDF Queue
      Card(
        colors = CardDefaults.cardColors(containerColor = Color.White),
        shape = RoundedCornerShape(10.dp),
        elevation = CardDefaults.cardElevation(defaultElevation = 1.dp),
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
              color = NavySection
            )
            Surface(
              color = Color(0xFFEFF6FF),
              shape = RoundedCornerShape(99.dp)
            ) {
              Text(
                "Queued: ${uiState.queueCount}",
                color = Color(0xFF1E40AF),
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
              shape = RoundedCornerShape(8.dp)
            ) {
              Text("+ Pick Images")
            }
            OutlinedButton(
              onClick = { pdfPicker.launch(arrayOf("application/pdf")) },
              modifier = Modifier.weight(1f),
              shape = RoundedCornerShape(8.dp)
            ) {
              Text("+ Pick PDF")
            }
          }

          Row(verticalAlignment = Alignment.CenterVertically) {
            Checkbox(checked = uiState.upscale2x, onCheckedChange = viewModel::setUpscale2x)
            Text("2x Upscale for sharp small text", fontSize = 12.5.sp)
          }
          Row(verticalAlignment = Alignment.CenterVertically) {
            Checkbox(checked = uiState.stripWatermarks, onCheckedChange = viewModel::setStripWatermarks)
            Text("Auto-remove repeated headers (3+ pages)", fontSize = 12.5.sp)
          }

          Row(horizontalArrangement = Arrangement.spacedBy(8.dp), modifier = Modifier.fillMaxWidth()) {
            Button(
              onClick = { viewModel.runBatchOcr(context) },
              enabled = uiState.queueCount > 0 && !uiState.isProcessing,
              colors = ButtonDefaults.buttonColors(containerColor = BrandTeal),
              shape = RoundedCornerShape(8.dp),
              modifier = Modifier.weight(1f)
            ) {
              Text("OCR Queue & Copy")
            }
            OutlinedButton(
              onClick = { viewModel.clearQueue() },
              enabled = uiState.queueCount > 0 && !uiState.isProcessing,
              shape = RoundedCornerShape(8.dp)
            ) {
              Text("Clear")
            }
          }
        }
      }

      if (uiState.isProcessing) {
        LinearProgressIndicator(modifier = Modifier.fillMaxWidth())
      }

      // Status Banner
      Text(
        uiState.statusText + if (uiState.progressText.isNotEmpty()) " (${uiState.progressText})" else "",
        fontSize = 12.5.sp,
        color = Color(0xFF334155),
        fontWeight = FontWeight.Medium
      )

      // Card 3: Output Editor & Export
      Card(
        colors = CardDefaults.cardColors(containerColor = Color.White),
        shape = RoundedCornerShape(10.dp),
        elevation = CardDefaults.cardElevation(defaultElevation = 1.dp),
        modifier = Modifier.fillMaxWidth()
      ) {
        Column(modifier = Modifier.padding(14.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
          Row(
            modifier = Modifier.fillMaxWidth(),
            horizontalArrangement = Arrangement.SpaceBetween
          ) {
            Text(
              "Extracted Text (Auto-Copied)",
              fontWeight = FontWeight.Bold,
              fontSize = 13.5.sp,
              color = NavySection
            )
            Text("${uiState.outputText.length} chars", fontSize = 12.sp, color = Color(0xFF64748B))
          }

          OutlinedTextField(
            value = uiState.outputText,
            onValueChange = viewModel::updateOutputText,
            modifier = Modifier
              .fillMaxWidth()
              .heightIn(min = 220.dp, max = 380.dp),
            textStyle = TextStyle(fontFamily = FontFamily.Monospace, fontSize = 12.5.sp),
            placeholder = { Text("Extracted text from all pages will appear here...") }
          )

          Row(horizontalArrangement = Arrangement.spacedBy(8.dp), modifier = Modifier.fillMaxWidth()) {
            Button(
              onClick = { viewModel.copyToClipboard(context) },
              enabled = uiState.outputText.isNotBlank(),
              colors = ButtonDefaults.buttonColors(containerColor = BrandGreen),
              shape = RoundedCornerShape(8.dp),
              modifier = Modifier.weight(1f)
            ) {
              Text("Copy All")
            }
            OutlinedButton(
              onClick = {
                val share = Intent(Intent.ACTION_SEND).apply {
                  type = "text/plain"
                  putExtra(Intent.EXTRA_TEXT, uiState.outputText)
                }
                context.startActivity(Intent.createChooser(share, "Share Extracted Text"))
              },
              enabled = uiState.outputText.isNotBlank(),
              shape = RoundedCornerShape(8.dp)
            ) {
              Text("Share")
            }
            OutlinedButton(
              onClick = { saveTxtLauncher.launch("extracted-pages.txt") },
              enabled = uiState.outputText.isNotBlank(),
              shape = RoundedCornerShape(8.dp)
            ) {
              Text("Save .txt")
            }
          }
        }
      }
      Spacer(modifier = Modifier.height(12.dp))
    }
  }

  activeDialog?.let { dlgType ->
    InfoModalDialog(type = dlgType, onDismiss = { activeDialog = null })
  }
}

@Composable
private fun InfoModalDialog(type: InfoDialogType, onDismiss: () -> Unit) {
  val (title, body) = when (type) {
    InfoDialogType.ABOUT -> "About Multi-Page Screen OCR" to """
      Multi-Page Screen & Image OCR Extractor (Android v1.0.0)

      • 100% Offline OCR powered by Google ML Kit Text Recognition (runs on-device with zero internet or API keys).
      • Floating Screen Capture Bubble lets you snap multiple pages across Brave, Chrome, slides, or any viewer in one session.
      • Built-in Multi-Page PDF Renderer extracts text from all PDF pages in one batch.
      • 2x Bicubic upscaling, (Y, X) coordinate layout reconstruction, and automatic repeated-header/watermark removal across 3+ pages.

      License: MIT License (Open Source)
    """.trimIndent()

    InfoDialogType.GUIDE -> "How to Use" to """
      1. Capture from Brave / Any App (Floating Bubble):
      • Tap 'Start Floating Screen Capture Bubble'.
      • Allow 'Display over other apps' and Screen Capture permission.
      • Switch to Brave/PDF viewer: tap 'Snap' on each page (or 'Auto 2s' while scrolling), then tap 'OCR (N)' to extract & auto-copy all pages!

      2. Batch Images or PDF:
      • Tap '+ Pick Images' to select 5–50 screenshots at once, then tap 'OCR Queue & Copy'.
      • Or tap '+ Pick PDF' to render and OCR up to 50 PDF pages automatically.
    """.trimIndent()

    InfoDialogType.HELP -> "Help & Support" to """
      Maintainer: Rahul Patel
      Support Email: pr918120@gmail.com
      GitHub: https://github.com/rawh00l/multi-page-screen-ocr
      Version: v1.0.0 (MIT License)

      Troubleshooting:
      • Floating bubble not appearing? Enable 'Display over other apps' in Android Settings for this app.
      • Auto-capture skipping pages? Turn off 'Auto-skip duplicate pages' or scroll slightly slower.
      • Bug reports: Email pr918120@gmail.com with your Android version and steps to reproduce.
    """.trimIndent()

    InfoDialogType.PRIVACY -> "Privacy Policy & Legal Disclaimer" to """
      1. Privacy Policy (100% On-Device & Offline):
      • All OCR processing runs locally on your Android device via Google ML Kit on-device models.
      • Zero data is uploaded to any server, zero analytics/telemetry, and zero tracking.
      • Screen capture runs only while the Floating Capture notification is active and stops immediately when you tap OCR or Close.

      2. User Responsibility & Copyright:
      • Users are solely responsible for ensuring they have permission to capture, OCR, or store any third-party documents, slides, or images.

      3. Disclaimer (MIT License):
      • Provided 'AS IS', without warranty of any kind. Authors are not liable for any damages or inaccuracies arising from OCR output.
    """.trimIndent()
  }

  AlertDialog(
    onDismissRequest = onDismiss,
    title = { Text(title, fontWeight = FontWeight.Bold, color = NavySection) },
    text = {
      Column(modifier = Modifier.verticalScroll(rememberScrollState())) {
        Text(body, fontSize = 13.5.sp, lineHeight = 20.sp, color = Color(0xFF334155))
      }
    },
    confirmButton = {
      TextButton(onClick = onDismiss) { Text("Close") }
    }
  )
}

package com.example.multipagescreenocr.capture

import android.app.Activity
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.graphics.Bitmap
import android.graphics.Color
import android.graphics.PixelFormat
import android.graphics.drawable.GradientDrawable
import android.hardware.display.DisplayManager
import android.hardware.display.VirtualDisplay
import android.media.Image
import android.media.ImageReader
import android.media.projection.MediaProjection
import android.media.projection.MediaProjectionManager
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.os.VibrationEffect
import android.os.Vibrator
import android.os.VibratorManager
import android.view.Gravity
import android.view.MotionEvent
import android.view.View
import android.view.WindowManager
import android.widget.Button
import android.widget.LinearLayout
import android.widget.TextView
import android.widget.Toast
import com.example.multipagescreenocr.MainActivity
import com.example.multipagescreenocr.data.CaptureRepository
import com.example.multipagescreenocr.ocr.CapturedPage
import com.example.multipagescreenocr.ocr.OcrEngineCore

class FloatingCaptureService : Service() {

  companion object {
    const val EXTRA_RESULT_CODE = "result_code"
    const val EXTRA_DATA = "result_data"
    const val EXTRA_SKIP_DUPLICATES = "skip_duplicates"
    const val EXTRA_INTERVAL_MS = "interval_ms"
    private const val CHANNEL_ID = "multipage_ocr_capture"
    private const val NOTIF_ID = 1042
  }

  private var mediaProjection: MediaProjection? = null
  private var virtualDisplay: VirtualDisplay? = null
  private var imageReader: ImageReader? = null
  private var windowManager: WindowManager? = null
  private var floatingView: View? = null
  private var btnDone: Button? = null
  private var btnAuto: Button? = null

  private val handler = Handler(Looper.getMainLooper())
  private var autoRunning = false
  private var skipDuplicates = true
  private var autoIntervalMs = 2000L
  private var lastSig: String? = null
  private var snapCount = 0

  // Cache latest frame from VirtualDisplay so snapping a static PDF page never fails with null image
  @Volatile
  private var latestFrame: Bitmap? = null
  private val frameLock = Any()

  private var screenWidth = 1080
  private var screenHeight = 1920
  private var screenDensity = 320

  override fun onBind(intent: Intent?): IBinder? = null

  override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
    val resultCode = intent?.getIntExtra(EXTRA_RESULT_CODE, Activity.RESULT_CANCELED)
      ?: Activity.RESULT_CANCELED
    @Suppress("DEPRECATION")
    val data: Intent? = intent?.getParcelableExtra(EXTRA_DATA)
    skipDuplicates = intent?.getBooleanExtra(EXTRA_SKIP_DUPLICATES, true) ?: true
    autoIntervalMs = intent?.getLongExtra(EXTRA_INTERVAL_MS, 2000L) ?: 2000L
    lastSig = null
    snapCount = 0

    if (resultCode != Activity.RESULT_OK || data == null) {
      stopSelf()
      return START_NOT_STICKY
    }

    startForegroundWithNotification()
    initDisplayMetrics()
    initMediaProjection(resultCode, data)
    showFloatingOverlay()
    return START_NOT_STICKY
  }

  private fun startForegroundWithNotification() {
    val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
      val ch = NotificationChannel(
        CHANNEL_ID,
        "Multi-Page Screen Capture",
        NotificationManager.IMPORTANCE_LOW
      )
      nm.createNotificationChannel(ch)
    }
    val openIntent = PendingIntent.getActivity(
      this, 0, Intent(this, MainActivity::class.java),
      PendingIntent.FLAG_IMMUTABLE
    )
    val notif = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
      Notification.Builder(this, CHANNEL_ID)
    } else {
      @Suppress("DEPRECATION")
      Notification.Builder(this)
    }
      .setContentTitle("Multi-Page OCR Capture Active")
      .setContentText("Use the floating bubble over any PDF or browser page.")
      .setSmallIcon(android.R.drawable.ic_menu_camera)
      .setContentIntent(openIntent)
      .build()

    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
      startForeground(NOTIF_ID, notif, ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PROJECTION)
    } else {
      startForeground(NOTIF_ID, notif)
    }
  }

  private fun initDisplayMetrics() {
    val metrics = resources.displayMetrics
    screenWidth = metrics.widthPixels
    screenHeight = metrics.heightPixels
    screenDensity = metrics.densityDpi
  }

  private fun imageToBitmap(image: Image): Bitmap {
    val planes = image.planes
    val buffer = planes[0].buffer
    val pixelStride = planes[0].pixelStride
    val rowStride = planes[0].rowStride
    val rowPadding = rowStride - pixelStride * screenWidth
    val fullBmp = Bitmap.createBitmap(
      screenWidth + rowPadding / pixelStride,
      screenHeight,
      Bitmap.Config.ARGB_8888
    )
    fullBmp.copyPixelsFromBuffer(buffer)
    val cropped = Bitmap.createBitmap(fullBmp, 0, 0, screenWidth, screenHeight)
    if (cropped !== fullBmp) fullBmp.recycle()
    return cropped
  }

  private fun initMediaProjection(resultCode: Int, data: Intent) {
    val mgr = getSystemService(Context.MEDIA_PROJECTION_SERVICE) as MediaProjectionManager
    val projection = mgr.getMediaProjection(resultCode, data)
    mediaProjection = projection
    if (projection == null) {
      stopSelf()
      return
    }
    projection.registerCallback(object : MediaProjection.Callback() {
      override fun onStop() {
        handler.post { stopSelf() }
      }
    }, handler)

    imageReader = ImageReader.newInstance(screenWidth, screenHeight, PixelFormat.RGBA_8888, 4).apply {
      setOnImageAvailableListener({ reader ->
        val img = runCatching { reader.acquireLatestImage() }.getOrNull() ?: return@setOnImageAvailableListener
        try {
          val bmp = imageToBitmap(img)
          synchronized(frameLock) {
            latestFrame?.let { if (!it.isRecycled) it.recycle() }
            latestFrame = bmp
          }
        } catch (_: Throwable) {
        } finally {
          img.close()
        }
      }, handler)
    }

    virtualDisplay = projection.createVirtualDisplay(
      "MultiPageOcrCapture",
      screenWidth,
      screenHeight,
      screenDensity,
      DisplayManager.VIRTUAL_DISPLAY_FLAG_AUTO_MIRROR,
      imageReader?.surface,
      null,
      handler
    )
  }

  private fun showFloatingOverlay() {
    windowManager = getSystemService(Context.WINDOW_SERVICE) as WindowManager
    val layoutType = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
      WindowManager.LayoutParams.TYPE_APPLICATION_OVERLAY
    } else {
      @Suppress("DEPRECATION")
      WindowManager.LayoutParams.TYPE_PHONE
    }

    val params = WindowManager.LayoutParams(
      WindowManager.LayoutParams.WRAP_CONTENT,
      WindowManager.LayoutParams.WRAP_CONTENT,
      layoutType,
      WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE,
      PixelFormat.TRANSLUCENT
    ).apply {
      gravity = Gravity.TOP or Gravity.START
      x = 24
      y = 220
    }

    val container = LinearLayout(this).apply {
      orientation = LinearLayout.HORIZONTAL
      setPadding(18, 12, 18, 12)
      gravity = Gravity.CENTER_VERTICAL
      background = GradientDrawable().apply {
        setColor(Color.parseColor("#EE0F172A"))
        cornerRadius = 48f
        setStroke(2, Color.parseColor("#3B82F6"))
      }
    }

    val dragHandle = TextView(this).apply {
      text = "⋮⋮ "
      setTextColor(Color.parseColor("#94A3B8"))
      textSize = 15f
    }

    val btnSnap = Button(this).apply {
      text = "Snap"
      textSize = 12f
      setTextColor(Color.WHITE)
      background = GradientDrawable().apply {
        setColor(Color.parseColor("#2563EB"))
        cornerRadius = 24f
      }
      setPadding(24, 8, 24, 8)
      setOnClickListener { captureCurrentScreen() }
    }

    val secLabel = if (autoIntervalMs % 1000L == 0L) "${autoIntervalMs / 1000L}s" else "${autoIntervalMs / 1000.0}s"
    btnAuto = Button(this).apply {
      text = "Auto $secLabel"
      textSize = 12f
      setTextColor(Color.WHITE)
      background = GradientDrawable().apply {
        setColor(Color.parseColor("#0F766E"))
        cornerRadius = 24f
      }
      setPadding(22, 8, 22, 8)
      setOnClickListener { toggleAutoCapture() }
    }

    btnDone = Button(this).apply {
      text = "OCR (${CaptureRepository.pages.value.size})"
      textSize = 12f
      setTextColor(Color.WHITE)
      background = GradientDrawable().apply {
        setColor(Color.parseColor("#16A34A"))
        cornerRadius = 24f
      }
      setPadding(24, 8, 24, 8)
      setOnClickListener { finishAndRunOcr() }
    }

    val btnClose = Button(this).apply {
      text = "✕"
      textSize = 12f
      setTextColor(Color.parseColor("#FCA5A5"))
      setBackgroundColor(Color.TRANSPARENT)
      setPadding(14, 8, 14, 8)
      setOnClickListener { stopSelf() }
    }

    val spaceLp = LinearLayout.LayoutParams(
      LinearLayout.LayoutParams.WRAP_CONTENT,
      LinearLayout.LayoutParams.WRAP_CONTENT
    ).apply { marginStart = 10 }

    container.addView(dragHandle)
    container.addView(btnSnap)
    container.addView(btnAuto, spaceLp)
    container.addView(btnDone, spaceLp)
    container.addView(btnClose)

    var initialX = 0
    var initialY = 0
    var touchX = 0f
    var touchY = 0f
    dragHandle.setOnTouchListener { _, event ->
      when (event.action) {
        MotionEvent.ACTION_DOWN -> {
          initialX = params.x; initialY = params.y
          touchX = event.rawX; touchY = event.rawY
          true
        }
        MotionEvent.ACTION_MOVE -> {
          params.x = initialX + (event.rawX - touchX).toInt()
          params.y = initialY + (event.rawY - touchY).toInt()
          windowManager?.updateViewLayout(container, params)
          true
        }
        else -> false
      }
    }

    floatingView = container
    windowManager?.addView(container, params)
  }

  private fun vibrateSnap() {
    runCatching {
      val vib = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
        (getSystemService(Context.VIBRATOR_MANAGER_SERVICE) as VibratorManager).defaultVibrator
      } else {
        @Suppress("DEPRECATION")
        getSystemService(Context.VIBRATOR_SERVICE) as Vibrator
      }
      vib.vibrate(VibrationEffect.createOneShot(30L, VibrationEffect.DEFAULT_AMPLITUDE))
    }
  }

  private val autoRunnable = object : Runnable {
    override fun run() {
      if (!autoRunning) return
      captureCurrentScreen(silentIfDuplicate = true)
      handler.postDelayed(this, autoIntervalMs)
    }
  }

  private fun toggleAutoCapture() {
    autoRunning = !autoRunning
    val secLabel = if (autoIntervalMs % 1000L == 0L) "${autoIntervalMs / 1000L}s" else "${autoIntervalMs / 1000.0}s"
    if (autoRunning) {
      btnAuto?.text = "Stop"
      Toast.makeText(this, "Auto-capture ON ($secLabel). Scroll pages now!", Toast.LENGTH_SHORT).show()
      handler.postDelayed(autoRunnable, 600L)
    } else {
      btnAuto?.text = "Auto $secLabel"
      handler.removeCallbacks(autoRunnable)
    }
  }

  private fun captureCurrentScreen(silentIfDuplicate: Boolean = false) {
    val fv = floatingView ?: return
    fv.visibility = View.INVISIBLE
    handler.postDelayed({
      try {
        val snapBmp: Bitmap? = synchronized(frameLock) {
          latestFrame?.let { if (!it.isRecycled) it.copy(Bitmap.Config.ARGB_8888, false) else null }
        }
        if (snapBmp != null) {
          val sig = OcrEngineCore.bitmapSignature(snapBmp)
          if (skipDuplicates && lastSig == sig) {
            snapBmp.recycle()
            if (!silentIfDuplicate) {
              Toast.makeText(this, "Same page skipped", Toast.LENGTH_SHORT).show()
            }
          } else {
            lastSig = sig
            snapCount += 1
            CaptureRepository.addPage(CapturedPage("Screen $snapCount", snapBmp))
            btnDone?.text = "OCR (${CaptureRepository.pages.value.size})"
            vibrateSnap()
          }
        } else if (!silentIfDuplicate) {
          Toast.makeText(this, "Waiting for screen frame — try again", Toast.LENGTH_SHORT).show()
        }
      } catch (t: Throwable) {
        if (!silentIfDuplicate) {
          Toast.makeText(this, "Snap error: ${t.message}", Toast.LENGTH_SHORT).show()
        }
      } finally {
        fv.visibility = View.VISIBLE
      }
    }, 90L)
  }

  private fun finishAndRunOcr() {
    autoRunning = false
    handler.removeCallbacks(autoRunnable)
    CaptureRepository.requestBatchOcrFromOverlay()
    val launch = Intent(this, MainActivity::class.java).apply {
      addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_REORDER_TO_FRONT)
    }
    startActivity(launch)
    stopSelf()
  }

  override fun onDestroy() {
    autoRunning = false
    handler.removeCallbacksAndMessages(null)
    floatingView?.let { runCatching { windowManager?.removeView(it) } }
    floatingView = null
    virtualDisplay?.release()
    imageReader?.close()
    synchronized(frameLock) {
      latestFrame?.let { if (!it.isRecycled) it.recycle() }
      latestFrame = null
    }
    mediaProjection?.stop()
    super.onDestroy()
  }
}

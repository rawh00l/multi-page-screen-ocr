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
import android.content.res.Configuration
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.PixelFormat
import android.graphics.RectF
import android.graphics.drawable.GradientDrawable
import android.hardware.display.DisplayManager
import android.hardware.display.VirtualDisplay
import android.media.Image
import android.media.ImageReader
import android.media.projection.MediaProjection
import android.media.projection.MediaProjectionManager
import android.os.Build
import android.os.Handler
import android.os.HandlerThread
import android.os.IBinder
import android.os.Looper
import android.os.Process
import android.os.SystemClock
import android.os.VibrationEffect
import android.os.Vibrator
import android.os.VibratorManager
import android.util.DisplayMetrics
import android.view.Gravity
import android.view.MotionEvent
import android.view.View
import android.view.WindowManager
import android.widget.Button
import android.widget.FrameLayout
import android.widget.LinearLayout
import android.widget.TextView
import android.widget.Toast
import com.example.multipagescreenocr.MainActivity
import com.example.multipagescreenocr.data.CaptureRepository
import com.example.multipagescreenocr.ocr.CapturedPage
import com.example.multipagescreenocr.ocr.ImageSaveFormat
import com.example.multipagescreenocr.ocr.NormalizedRegion
import com.example.multipagescreenocr.ocr.OcrEngineCore
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt

class FloatingCaptureService : Service() {

  companion object {
    const val EXTRA_RESULT_CODE = "result_code"
    const val EXTRA_DATA = "result_data"
    const val EXTRA_SKIP_DUPLICATES = "skip_duplicates"
    const val EXTRA_INTERVAL_MS = "interval_ms"
    const val EXTRA_MAX_PAGES = "max_pages"
    const val EXTRA_OPEN_AREA_PICKER = "open_area_picker"
    const val EXTRA_IMAGES_ONLY = "images_only"
    const val EXTRA_IMAGE_FORMAT = "image_format"
    private const val CHANNEL_ID = "multipage_ocr_capture"
    private const val NOTIF_ID = 1042
  }

  private var mediaProjection: MediaProjection? = null
  private var virtualDisplay: VirtualDisplay? = null
  private var imageReader: ImageReader? = null
  private var windowManager: WindowManager? = null
  private var floatingView: View? = null
  private var areaOverlayView: View? = null
  private var btnDone: Button? = null
  private var btnSaveImg: Button? = null
  private var btnAuto: Button? = null
  private var btnArea: Button? = null

  private val handler = Handler(Looper.getMainLooper())
  private var captureThread: HandlerThread? = null
  private var captureHandler: Handler? = null
  @Volatile
  private var pendingFrameAction: ((Bitmap?) -> Unit)? = null
  @Volatile
  private var latestFallbackBitmap: Bitmap? = null
  private val fallbackLock = Any()
  private var lastFallbackDecodeMs = 0L
  @Volatile
  private var bypassFallbackThrottleUntilMs = 0L
  @Volatile
  private var minValidCaptureTimeMs = 0L
  @Volatile
  private var projectionStopped = false
  private var autoRunning = false
  private var skipDuplicates = true
  private var autoIntervalMs = 2000L
  private var maxAutoPages = 15
  private var autoCapturedCount = 0
  private var imagesOnlyMode = false
  private var preferredSaveFormat = ImageSaveFormat.PNG
  private var lastSig: String? = null
  private var snapCount = 0

  private var screenWidth = 1080
  private var screenHeight = 1920
  private var screenDensity = 320

  override fun onBind(intent: Intent?): IBinder? = null

  private fun ensureCaptureWorker(): Handler {
    val existing = captureHandler
    if (existing != null && captureThread?.isAlive == true) return existing
    val thread = HandlerThread("MlpOcrCapture", Process.THREAD_PRIORITY_BACKGROUND).apply { start() }
    captureThread = thread
    return Handler(thread.looper).also { captureHandler = it }
  }

  private fun teardownProjectionAndViews() {
    autoRunning = false
    pendingFrameAction = null
    handler.removeCallbacksAndMessages(null)
    captureHandler?.removeCallbacksAndMessages(null)
    floatingView?.let { runCatching { windowManager?.removeView(it) } }
    floatingView = null
    areaOverlayView?.let { runCatching { windowManager?.removeView(it) } }
    areaOverlayView = null
    btnDone = null
    btnSaveImg = null
    btnAuto = null
    btnArea = null
    runCatching { virtualDisplay?.release() }
    virtualDisplay = null
    runCatching { imageReader?.close() }
    imageReader = null
    synchronized(fallbackLock) {
      latestFallbackBitmap?.let { if (!it.isRecycled) it.recycle() }
      latestFallbackBitmap = null
    }
    runCatching { mediaProjection?.stop() }
    mediaProjection = null
  }

  override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
    val resultCode = intent?.getIntExtra(EXTRA_RESULT_CODE, Activity.RESULT_CANCELED)
      ?: Activity.RESULT_CANCELED
    @Suppress("DEPRECATION")
    val data: Intent? = intent?.getParcelableExtra(EXTRA_DATA)
    skipDuplicates = intent?.getBooleanExtra(EXTRA_SKIP_DUPLICATES, true) ?: true
    autoIntervalMs = intent?.getLongExtra(EXTRA_INTERVAL_MS, 2000L) ?: 2000L
    maxAutoPages = (intent?.getIntExtra(EXTRA_MAX_PAGES, 15) ?: 15).coerceIn(1, 100)
    val openAreaImmediately = intent?.getBooleanExtra(EXTRA_OPEN_AREA_PICKER, false) ?: false
    imagesOnlyMode = intent?.getBooleanExtra(EXTRA_IMAGES_ONLY, false) ?: false
    val fmtName = intent?.getStringExtra(EXTRA_IMAGE_FORMAT) ?: "PNG"
    preferredSaveFormat = runCatching { ImageSaveFormat.valueOf(fmtName) }.getOrDefault(ImageSaveFormat.PNG)

    if (resultCode != Activity.RESULT_OK || data == null) {
      stopSelf()
      return START_NOT_STICKY
    }

    // Tear down any active session before re-initializing so re-launches never duplicate overlays/projections
    teardownProjectionAndViews()
    projectionStopped = false
    lastSig = null
    snapCount = 0
    autoCapturedCount = 0
    // Ignore transition frames during the first 650ms while MainActivity moves to background
    minValidCaptureTimeMs = SystemClock.elapsedRealtime() + 650L

    startForegroundWithNotification()
    windowManager = getSystemService(Context.WINDOW_SERVICE) as WindowManager
    initDisplayMetrics()
    initMediaProjection(resultCode, data)
    showFloatingOverlay()
    if (openAreaImmediately) {
      handler.postDelayed({ showRegionPickerOverlay() }, 350L)
    }
    return START_NOT_STICKY
  }

  private fun startForegroundWithNotification() {
    val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
      val ch = NotificationChannel(
        CHANNEL_ID,
        "MLPocr Screen Capture",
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
      .setContentTitle("MLPocr Capture Active")
      .setContentText("Use Area / Snap / Auto on the floating bar.")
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
    val wm = windowManager ?: (getSystemService(Context.WINDOW_SERVICE) as WindowManager)
    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
      val bounds = wm.maximumWindowMetrics.bounds
      screenWidth = max(1, bounds.width())
      screenHeight = max(1, bounds.height())
      screenDensity = resources.configuration.densityDpi
    } else {
      val dm = DisplayMetrics()
      @Suppress("DEPRECATION")
      wm.defaultDisplay.getRealMetrics(dm)
      screenWidth = max(1, dm.widthPixels)
      screenHeight = max(1, dm.heightPixels)
      screenDensity = dm.densityDpi
    }
  }

  private fun dp(value: Int): Int = (value * resources.displayMetrics.density).roundToInt()

  private fun createConfiguredImageReader(workerHandler: Handler): ImageReader {
    return ImageReader.newInstance(screenWidth, screenHeight, PixelFormat.RGBA_8888, 3).apply {
      setOnImageAvailableListener({ reader ->
        val img = runCatching { reader.acquireLatestImage() }.getOrNull() ?: return@setOnImageAvailableListener
        val now = SystemClock.elapsedRealtime()
        if (projectionStopped || now < minValidCaptureTimeMs) {
          img.close()
          return@setOnImageAvailableListener
        }
        val action = pendingFrameAction
        if (action != null) {
          pendingFrameAction = null
          val decoded = try { imageToBitmap(img) } catch (_: Throwable) { null } finally { img.close() }
          action(decoded)
          return@setOnImageAvailableListener
        }
        // Bypass passive throttle right around active Snap calls so static redraw frames are never discarded
        val throttleWindowMs = if (now <= bypassFallbackThrottleUntilMs) 40L else 550L
        if (now - lastFallbackDecodeMs < throttleWindowMs) {
          img.close()
          return@setOnImageAvailableListener
        }
        lastFallbackDecodeMs = now
        val bmp = try { imageToBitmap(img) } catch (_: Throwable) { null } finally { img.close() }
        if (bmp != null) {
          synchronized(fallbackLock) {
            latestFallbackBitmap?.let { if (!it.isRecycled) it.recycle() }
            latestFallbackBitmap = bmp
          }
        }
      }, workerHandler)
    }
  }

  override fun onConfigurationChanged(newConfig: Configuration) {
    super.onConfigurationChanged(newConfig)
    val prevW = screenWidth
    val prevH = screenHeight
    initDisplayMetrics()
    if ((screenWidth != prevW || screenHeight != prevH) && virtualDisplay != null) {
      val worker = ensureCaptureWorker()
      val oldReader = imageReader
      val newReader = createConfiguredImageReader(worker)
      imageReader = newReader
      runCatching {
        virtualDisplay?.resize(screenWidth, screenHeight, screenDensity)
        virtualDisplay?.surface = newReader.surface
      }
      runCatching { oldReader?.close() }
    }
  }

  private fun imageToBitmap(image: Image): Bitmap {
    val planes = image.planes
    val buffer = planes[0].buffer
    buffer.rewind()
    val imgW = max(1, image.width)
    val imgH = max(1, image.height)
    val pixelStride = max(1, planes[0].pixelStride)
    val rowStride = planes[0].rowStride
    val rowPadding = max(0, rowStride - pixelStride * imgW)
    val paddedW = imgW + rowPadding / pixelStride
    val fullBmp = Bitmap.createBitmap(paddedW, imgH, Bitmap.Config.ARGB_8888)
    fullBmp.copyPixelsFromBuffer(buffer)
    val cropped = if (paddedW == imgW) {
      fullBmp
    } else {
      val exact = Bitmap.createBitmap(fullBmp, 0, 0, imgW, imgH)
      fullBmp.recycle()
      exact
    }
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

    val workerHandler = ensureCaptureWorker()
    val reader = createConfiguredImageReader(workerHandler)
    imageReader = reader

    virtualDisplay = projection.createVirtualDisplay(
      "MultiPageOcrCapture",
      screenWidth,
      screenHeight,
      screenDensity,
      DisplayManager.VIRTUAL_DISPLAY_FLAG_AUTO_MIRROR,
      reader.surface,
      null,
      workerHandler
    )
  }

  private fun overlayWindowType(): Int =
    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
      WindowManager.LayoutParams.TYPE_APPLICATION_OVERLAY
    } else {
      @Suppress("DEPRECATION")
      WindowManager.LayoutParams.TYPE_PHONE
    }

  private fun showFloatingOverlay() {
    windowManager = getSystemService(Context.WINDOW_SERVICE) as WindowManager

    val params = WindowManager.LayoutParams(
      WindowManager.LayoutParams.WRAP_CONTENT,
      WindowManager.LayoutParams.WRAP_CONTENT,
      overlayWindowType(),
      WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE,
      PixelFormat.TRANSLUCENT
    ).apply {
      gravity = Gravity.TOP or Gravity.START
      x = 18
      y = 200
    }

    val container = LinearLayout(this).apply {
      orientation = LinearLayout.HORIZONTAL
      setPadding(dp(8), dp(6), dp(8), dp(6))
      gravity = Gravity.CENTER_VERTICAL
      background = GradientDrawable().apply {
        setColor(Color.parseColor("#EE0F172A"))
        cornerRadius = dp(24).toFloat()
        setStroke(dp(1).coerceAtLeast(2), Color.parseColor("#0078D4"))
      }
    }

    val dragHandle = TextView(this).apply {
      text = "⋮"
      setTextColor(Color.parseColor("#94A3B8"))
      textSize = 15f
      setPadding(dp(4), dp(4), dp(4), dp(4))
    }

    btnArea = Button(this).apply {
      text = if (CaptureRepository.selectedRegion.value != null) "Area*" else "Area"
      textSize = 11.5f
      minWidth = 0
      minimumWidth = 0
      minHeight = 0
      minimumHeight = 0
      setTextColor(Color.WHITE)
      background = GradientDrawable().apply {
        setColor(Color.parseColor("#334155"))
        cornerRadius = dp(16).toFloat()
      }
      setPadding(dp(9), dp(5), dp(9), dp(5))
      setOnClickListener { showRegionPickerOverlay() }
    }

    val btnSnap = Button(this).apply {
      text = "+ Snap"
      textSize = 11.5f
      minWidth = 0
      minimumWidth = 0
      minHeight = 0
      minimumHeight = 0
      setTextColor(Color.WHITE)
      background = GradientDrawable().apply {
        setColor(Color.parseColor("#0067C0"))
        cornerRadius = dp(16).toFloat()
      }
      setPadding(dp(10), dp(5), dp(10), dp(5))
      setOnClickListener { captureCurrentScreen() }
    }

    btnSaveImg = Button(this).apply {
      val c = CaptureRepository.pages.value.size
      text = if (c > 0) "${preferredSaveFormat.label} ($c)" else preferredSaveFormat.label
      textSize = 11.5f
      minWidth = 0
      minimumWidth = 0
      minHeight = 0
      minimumHeight = 0
      setTextColor(Color.WHITE)
      background = GradientDrawable().apply {
        setColor(Color.parseColor("#1D4ED8"))
        cornerRadius = dp(16).toFloat()
      }
      setPadding(dp(9), dp(5), dp(9), dp(5))
      setOnClickListener { finishAndSaveImages() }
    }

    val secLabel = if (autoIntervalMs % 1000L == 0L) "${autoIntervalMs / 1000L}s" else "${autoIntervalMs / 1000.0}s"
    btnAuto = Button(this).apply {
      text = "Auto $secLabel"
      textSize = 11.5f
      minWidth = 0
      minimumWidth = 0
      minHeight = 0
      minimumHeight = 0
      setTextColor(Color.WHITE)
      background = GradientDrawable().apply {
        setColor(Color.parseColor("#0F766E"))
        cornerRadius = dp(16).toFloat()
      }
      setPadding(dp(9), dp(5), dp(9), dp(5))
      setOnClickListener { toggleAutoCapture() }
    }

    btnDone = Button(this).apply {
      text = "OCR (${CaptureRepository.pages.value.size})"
      textSize = 11.5f
      minWidth = 0
      minimumWidth = 0
      minHeight = 0
      minimumHeight = 0
      setTextColor(Color.WHITE)
      background = GradientDrawable().apply {
        setColor(Color.parseColor("#16A34A"))
        cornerRadius = dp(16).toFloat()
      }
      setPadding(dp(10), dp(5), dp(10), dp(5))
      setOnClickListener { finishAndRunOcr() }
    }

    val btnClose = Button(this).apply {
      text = "×"
      textSize = 14f
      minWidth = 0
      minimumWidth = 0
      minHeight = 0
      minimumHeight = 0
      setTextColor(Color.parseColor("#FCA5A5"))
      setBackgroundColor(Color.TRANSPARENT)
      setPadding(dp(7), dp(4), dp(7), dp(4))
      setOnClickListener { stopSelf() }
    }

    val spaceLp = LinearLayout.LayoutParams(
      LinearLayout.LayoutParams.WRAP_CONTENT,
      LinearLayout.LayoutParams.WRAP_CONTENT
    ).apply { marginStart = dp(4) }

    container.addView(dragHandle)
    container.addView(btnArea)
    container.addView(btnSnap, spaceLp)
    container.addView(btnSaveImg, spaceLp)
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
          val maxX = max(0, screenWidth - max(120, container.width))
          val maxY = max(0, screenHeight - max(64, container.height))
          params.x = (initialX + (event.rawX - touchX).toInt()).coerceIn(0, maxX)
          params.y = (initialY + (event.rawY - touchY).toInt()).coerceIn(0, maxY)
          windowManager?.updateViewLayout(container, params)
          true
        }
        else -> false
      }
    }

    floatingView = container
    windowManager?.addView(container, params)
  }

  private fun showRegionPickerOverlay() {
    if (areaOverlayView != null) return
    floatingView?.visibility = View.GONE

    val overlayParams = WindowManager.LayoutParams(
      WindowManager.LayoutParams.MATCH_PARENT,
      WindowManager.LayoutParams.MATCH_PARENT,
      overlayWindowType(),
      WindowManager.LayoutParams.FLAG_LAYOUT_IN_SCREEN or WindowManager.LayoutParams.FLAG_LAYOUT_NO_LIMITS,
      PixelFormat.TRANSLUCENT
    ).apply {
      if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
        layoutInDisplayCutoutMode = WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_SHORT_EDGES
      }
    }

    val root = FrameLayout(this)
    var selRect: RectF? = CaptureRepository.selectedRegion.value?.let {
      RectF(
        it.left * screenWidth,
        it.top * screenHeight,
        it.right * screenWidth,
        it.bottom * screenHeight
      )
    }

    val drawCanvas = object : View(this) {
      private val shadePaint = Paint().apply { color = Color.parseColor("#66000000") }
      private val fillPaint = Paint().apply { color = Color.parseColor("#2222C55E") }
      private val borderPaint = Paint().apply {
        color = Color.parseColor("#22C55E")
        style = Paint.Style.STROKE
        strokeWidth = 6f
      }
      private var startX = 0f
      private var startY = 0f

      override fun onDraw(canvas: Canvas) {
        super.onDraw(canvas)
        canvas.drawRect(0f, 0f, width.toFloat(), height.toFloat(), shadePaint)
        selRect?.let { r ->
          canvas.drawRect(r, fillPaint)
          canvas.drawRect(r, borderPaint)
        }
      }

      override fun onTouchEvent(event: MotionEvent): Boolean {
        when (event.action) {
          MotionEvent.ACTION_DOWN -> {
            startX = event.x
            startY = event.y
            selRect = RectF(startX, startY, startX, startY)
            invalidate()
            return true
          }
          MotionEvent.ACTION_MOVE -> {
            selRect = RectF(
              min(startX, event.x),
              min(startY, event.y),
              max(startX, event.x),
              max(startY, event.y)
            )
            invalidate()
            return true
          }
          MotionEvent.ACTION_UP -> {
            invalidate()
            return true
          }
        }
        return super.onTouchEvent(event)
      }
    }

    val topBanner = TextView(this).apply {
      text = "Drag your finger over the Slide / PDF area"
      setTextColor(Color.WHITE)
      textSize = 14f
      setPadding(24, 14, 24, 14)
      background = GradientDrawable().apply {
        setColor(Color.parseColor("#CC0F172A"))
        cornerRadius = 28f
      }
    }
    val bannerLp = FrameLayout.LayoutParams(
      FrameLayout.LayoutParams.WRAP_CONTENT,
      FrameLayout.LayoutParams.WRAP_CONTENT,
      Gravity.TOP or Gravity.CENTER_HORIZONTAL
    ).apply { topMargin = 80 }

    val bottomBar = LinearLayout(this).apply {
      orientation = LinearLayout.HORIZONTAL
      setPadding(16, 12, 16, 12)
      background = GradientDrawable().apply {
        setColor(Color.parseColor("#EE0F172A"))
        cornerRadius = 36f
      }
    }

    fun dismissPicker() {
      areaOverlayView?.let { runCatching { windowManager?.removeView(it) } }
      areaOverlayView = null
      floatingView?.visibility = View.VISIBLE
      btnArea?.text = if (CaptureRepository.selectedRegion.value != null) "Area ✓" else "Area"
    }

    val btnFull = Button(this).apply {
      text = "Full Screen"
      textSize = 12f
      setTextColor(Color.WHITE)
      background = GradientDrawable().apply { setColor(Color.parseColor("#475569")); cornerRadius = 22f }
      setPadding(22, 8, 22, 8)
      setOnClickListener {
        CaptureRepository.setSelectedRegion(null)
        Toast.makeText(this@FloatingCaptureService, "Reset to Full Screen", Toast.LENGTH_SHORT).show()
        dismissPicker()
      }
    }

    val btnSave = Button(this).apply {
      text = "Save Area"
      textSize = 12f
      setTextColor(Color.WHITE)
      background = GradientDrawable().apply { setColor(Color.parseColor("#16A34A")); cornerRadius = 22f }
      setPadding(24, 8, 24, 8)
      setOnClickListener {
        val r = selRect
        if (r != null && r.width() > 60f && r.height() > 60f) {
          CaptureRepository.setSelectedRegion(
            NormalizedRegion(
              left = (r.left / screenWidth).coerceIn(0f, 0.95f),
              top = (r.top / screenHeight).coerceIn(0f, 0.95f),
              right = (r.right / screenWidth).coerceIn(0.05f, 1f),
              bottom = (r.bottom / screenHeight).coerceIn(0.05f, 1f)
            )
          )
          Toast.makeText(this@FloatingCaptureService, "Capture area saved!", Toast.LENGTH_SHORT).show()
        }
        dismissPicker()
      }
    }

    val btnCancel = Button(this).apply {
      text = "Cancel"
      textSize = 12f
      setTextColor(Color.parseColor("#FCA5A5"))
      setBackgroundColor(Color.TRANSPARENT)
      setPadding(18, 8, 18, 8)
      setOnClickListener { dismissPicker() }
    }

    val barSpace = LinearLayout.LayoutParams(
      LinearLayout.LayoutParams.WRAP_CONTENT,
      LinearLayout.LayoutParams.WRAP_CONTENT
    ).apply { marginStart = 12 }

    bottomBar.addView(btnFull)
    bottomBar.addView(btnSave, barSpace)
    bottomBar.addView(btnCancel, barSpace)

    val bottomLp = FrameLayout.LayoutParams(
      FrameLayout.LayoutParams.WRAP_CONTENT,
      FrameLayout.LayoutParams.WRAP_CONTENT,
      Gravity.BOTTOM or Gravity.CENTER_HORIZONTAL
    ).apply { bottomMargin = 80 }

    root.addView(drawCanvas, FrameLayout.LayoutParams.MATCH_PARENT, FrameLayout.LayoutParams.MATCH_PARENT)
    root.addView(topBanner, bannerLp)
    root.addView(bottomBar, bottomLp)

    areaOverlayView = root
    windowManager?.addView(root, overlayParams)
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

  private fun runAutoStep() {
    if (!autoRunning) return
    if (autoCapturedCount >= maxAutoPages) {
      Toast.makeText(this, "Reached max $maxAutoPages pages — running OCR!", Toast.LENGTH_SHORT).show()
      finishAndRunOcr()
      return
    }

    captureCurrentScreen(silentIfDuplicate = true) { added ->
      if (!autoRunning) return@captureCurrentScreen
      if (!added && skipDuplicates && autoCapturedCount > 0) {
        Toast.makeText(this, "End of pages detected — running OCR!", Toast.LENGTH_SHORT).show()
        finishAndRunOcr()
        return@captureCurrentScreen
      }
      autoCapturedCount += 1
      handler.postDelayed({ runAutoStep() }, autoIntervalMs)
    }
  }

  private fun toggleAutoCapture() {
    autoRunning = !autoRunning
    val secLabel = if (autoIntervalMs % 1000L == 0L) "${autoIntervalMs / 1000L}s" else "${autoIntervalMs / 1000.0}s"
    if (autoRunning) {
      autoCapturedCount = 0
      btnAuto?.text = "Stop"
      Toast.makeText(this, "Auto-snap ON ($secLabel, max $maxAutoPages). Scroll pages now!", Toast.LENGTH_SHORT).show()
      handler.postDelayed({ runAutoStep() }, 500L)
    } else {
      btnAuto?.text = "Auto $secLabel"
      pendingFrameAction = null
      handler.removeCallbacksAndMessages(null)
      floatingView?.visibility = View.VISIBLE
    }
  }

  private fun handleCapturedFrame(
    rawBmp: Bitmap?,
    fv: View,
    silentIfDuplicate: Boolean,
    onResult: ((Boolean) -> Unit)?
  ) {
    var added = false
    try {
      if (rawBmp != null) {
        val cropped = OcrEngineCore.cropBitmapToRegion(rawBmp, CaptureRepository.selectedRegion.value)
        val sig = OcrEngineCore.bitmapSignature(cropped)
        if (skipDuplicates && lastSig == sig) {
          cropped.recycle()
          if (!silentIfDuplicate) {
            Toast.makeText(this, "Same page skipped", Toast.LENGTH_SHORT).show()
          }
        } else {
          lastSig = sig
          snapCount += 1
          CaptureRepository.addPage(CapturedPage("Screen $snapCount", cropped))
          val total = CaptureRepository.pages.value.size
          btnDone?.text = "OCR ($total)"
          btnSaveImg?.text = "${preferredSaveFormat.label} ($total)"
          vibrateSnap()
          added = true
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
      onResult?.invoke(added)
    }
  }

  private fun captureCurrentScreen(
    silentIfDuplicate: Boolean = false,
    onResult: ((Boolean) -> Unit)? = null
  ) {
    val fv = floatingView ?: run { onResult?.invoke(false); return }
    val reader = imageReader ?: run { onResult?.invoke(false); return }
    val worker = ensureCaptureWorker()
    if (CaptureRepository.pages.value.isEmpty()) {
      lastSig = null
    }
    // Allow immediate fallback refresh while hiding bubble so fresh post-hide frame isn't throttled away
    bypassFallbackThrottleUntilMs = SystemClock.elapsedRealtime() + 500L
    worker.post {
      while (true) {
        val stale = runCatching { reader.acquireNextImage() }.getOrNull() ?: break
        stale.close()
      }
    }
    fv.visibility = View.INVISIBLE

    handler.postDelayed({
      worker.post {
        // Grab latest frame synchronously first; if none queued yet, wait briefly for next rendered frame
        val directImg = runCatching { reader.acquireLatestImage() }.getOrNull()
        if (directImg != null) {
          val bmp = try { imageToBitmap(directImg) } catch (_: Throwable) { null } finally { directImg.close() }
          handler.post { handleCapturedFrame(bmp, fv, silentIfDuplicate, onResult) }
          return@post
        }

        val timeoutRunnable = Runnable {
          if (pendingFrameAction != null) {
            pendingFrameAction = null
            val fallback = synchronized(fallbackLock) {
              latestFallbackBitmap?.let { if (!it.isRecycled) it.copy(Bitmap.Config.ARGB_8888, false) else null }
            }
            handler.post { handleCapturedFrame(fallback, fv, silentIfDuplicate, onResult) }
          }
        }
        pendingFrameAction = { decoded ->
          worker.removeCallbacks(timeoutRunnable)
          handler.post { handleCapturedFrame(decoded, fv, silentIfDuplicate, onResult) }
        }
        worker.postDelayed(timeoutRunnable, 220L)
      }
    }, 140L)
  }

  private fun finishAndRunOcr() {
    autoRunning = false
    pendingFrameAction = null
    handler.removeCallbacksAndMessages(null)
    if (CaptureRepository.pages.value.isEmpty()) {
      captureCurrentScreen(silentIfDuplicate = false) {
        if (imagesOnlyMode) launchMainAndSaveImages() else launchMainAndRunOcr()
      }
      return
    }
    if (imagesOnlyMode) launchMainAndSaveImages() else launchMainAndRunOcr()
  }

  private fun finishAndSaveImages() {
    autoRunning = false
    pendingFrameAction = null
    handler.removeCallbacksAndMessages(null)
    if (CaptureRepository.pages.value.isEmpty()) {
      captureCurrentScreen(silentIfDuplicate = false) {
        launchMainAndSaveImages()
      }
      return
    }
    launchMainAndSaveImages()
  }

  private fun launchMainAndSaveImages() {
    projectionStopped = true
    teardownProjectionAndViews()
    CaptureRepository.requestSaveImagesFromOverlay(preferredSaveFormat)
    val launch = Intent(this, MainActivity::class.java).apply {
      addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_REORDER_TO_FRONT)
    }
    startActivity(launch)
    stopSelf()
  }

  private fun launchMainAndRunOcr() {
    projectionStopped = true
    teardownProjectionAndViews()
    CaptureRepository.requestBatchOcrFromOverlay()
    val launch = Intent(this, MainActivity::class.java).apply {
      addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_REORDER_TO_FRONT)
    }
    startActivity(launch)
    stopSelf()
  }

  override fun onDestroy() {
    teardownProjectionAndViews()
    captureThread?.quitSafely()
    captureThread = null
    captureHandler = null
    super.onDestroy()
  }
}

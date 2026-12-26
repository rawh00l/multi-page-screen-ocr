package com.example.multipagescreenocr.data

import android.graphics.Bitmap
import android.os.Handler
import android.os.Looper
import com.example.multipagescreenocr.ocr.CapturedPage
import com.example.multipagescreenocr.ocr.ImageSaveFormat
import com.example.multipagescreenocr.ocr.NormalizedRegion
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update

object CaptureRepository {
  private val mainHandler = Handler(Looper.getMainLooper())
  private val _pages = MutableStateFlow<List<CapturedPage>>(emptyList())
  val pages: StateFlow<List<CapturedPage>> = _pages.asStateFlow()

  private val _triggerBatchOcr = MutableStateFlow(false)
  val triggerBatchOcr: StateFlow<Boolean> = _triggerBatchOcr.asStateFlow()

  private val _triggerSaveImagesOnly = MutableStateFlow<ImageSaveFormat?>(null)
  val triggerSaveImagesOnly: StateFlow<ImageSaveFormat?> = _triggerSaveImagesOnly.asStateFlow()

  private val _selectedRegion = MutableStateFlow<NormalizedRegion?>(null)
  val selectedRegion: StateFlow<NormalizedRegion?> = _selectedRegion.asStateFlow()

  private fun safeDeferredRecycle(bitmaps: List<Bitmap>) {
    if (bitmaps.isEmpty()) return
    // Defer recycling past Compose LazyRow frame draw so Canvas never hits "trying to use a recycled bitmap"
    mainHandler.postDelayed({
      bitmaps.forEach { bmp ->
        if (!bmp.isRecycled) bmp.recycle()
      }
    }, 400L)
  }

  fun setSelectedRegion(region: NormalizedRegion?) {
    _selectedRegion.value = region
  }

  fun addPages(newPages: List<CapturedPage>) {
    if (newPages.isEmpty()) return
    _pages.update { it + newPages }
  }

  fun addPage(page: CapturedPage) {
    _pages.update { it + page }
  }

  fun removePageAt(index: Int) {
    var removedBmp: Bitmap? = null
    _pages.update { list ->
      if (index !in list.indices) return@update list
      removedBmp = list[index].bitmap
      list.toMutableList().apply { removeAt(index) }
    }
    removedBmp?.let { safeDeferredRecycle(listOf(it)) }
  }

  fun clearPages() {
    val current = _pages.value
    _pages.value = emptyList()
    safeDeferredRecycle(current.map { it.bitmap })
  }

  fun requestBatchOcrFromOverlay() {
    _triggerBatchOcr.value = true
  }

  fun consumeBatchOcrTrigger() {
    _triggerBatchOcr.value = false
  }

  fun requestSaveImagesFromOverlay(format: ImageSaveFormat) {
    _triggerSaveImagesOnly.value = format
  }

  fun consumeSaveImagesTrigger() {
    _triggerSaveImagesOnly.value = null
  }
}

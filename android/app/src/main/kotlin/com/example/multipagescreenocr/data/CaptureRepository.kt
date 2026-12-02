package com.example.multipagescreenocr.data

import com.example.multipagescreenocr.ocr.CapturedPage
import com.example.multipagescreenocr.ocr.NormalizedRegion
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update

object CaptureRepository {
  private val _pages = MutableStateFlow<List<CapturedPage>>(emptyList())
  val pages: StateFlow<List<CapturedPage>> = _pages.asStateFlow()

  private val _triggerBatchOcr = MutableStateFlow(false)
  val triggerBatchOcr: StateFlow<Boolean> = _triggerBatchOcr.asStateFlow()

  private val _selectedRegion = MutableStateFlow<NormalizedRegion?>(null)
  val selectedRegion: StateFlow<NormalizedRegion?> = _selectedRegion.asStateFlow()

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
    _pages.update { list ->
      if (index !in list.indices) return@update list
      val removed = list[index]
      if (!removed.bitmap.isRecycled) removed.bitmap.recycle()
      list.toMutableList().apply { removeAt(index) }
    }
  }

  fun clearPages() {
    val current = _pages.value
    _pages.value = emptyList()
    current.forEach {
      if (!it.bitmap.isRecycled) it.bitmap.recycle()
    }
  }

  fun requestBatchOcrFromOverlay() {
    _triggerBatchOcr.value = true
  }

  fun consumeBatchOcrTrigger() {
    _triggerBatchOcr.value = false
  }
}

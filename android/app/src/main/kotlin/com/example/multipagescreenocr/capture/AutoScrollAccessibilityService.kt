package com.example.multipagescreenocr.capture

import android.accessibilityservice.AccessibilityService
import android.accessibilityservice.GestureDescription
import android.graphics.Path
import android.view.accessibility.AccessibilityEvent

enum class PageTurnMode(val label: String) {
  MANUAL("Manual Scroll Only"),
  SCROLL_DOWN("Auto Scroll Down (PDF/Web)"),
  SWIPE_NEXT("Auto Swipe Left (Slides)"),
  TAP_RIGHT("Auto Tap Right (Reader)")
}

class AutoScrollAccessibilityService : AccessibilityService() {

  companion object {
    @Volatile
    var instance: AutoScrollAccessibilityService? = null
      private set

    fun isServiceConnected(): Boolean = instance != null

    fun performPageTurn(
      mode: PageTurnMode,
      screenW: Int,
      screenH: Int,
      onComplete: (() -> Unit)? = null
    ): Boolean {
      val svc = instance ?: return false
      if (mode == PageTurnMode.MANUAL) return false

      val path = Path()
      val duration = when (mode) {
        PageTurnMode.SCROLL_DOWN -> {
          val x = screenW * 0.5f
          path.moveTo(x, screenH * 0.76f)
          path.lineTo(x, screenH * 0.24f)
          380L
        }
        PageTurnMode.SWIPE_NEXT -> {
          val y = screenH * 0.5f
          path.moveTo(screenW * 0.85f, y)
          path.lineTo(screenW * 0.15f, y)
          280L
        }
        PageTurnMode.TAP_RIGHT -> {
          path.moveTo(screenW * 0.90f, screenH * 0.5f)
          60L
        }
        PageTurnMode.MANUAL -> return false
      }

      val gesture = GestureDescription.Builder()
        .addStroke(GestureDescription.StrokeDescription(path, 0L, duration))
        .build()

      return svc.dispatchGesture(gesture, object : GestureResultCallback() {
        override fun onCompleted(gestureDescription: GestureDescription?) {
          onComplete?.invoke()
        }

        override fun onCancelled(gestureDescription: GestureDescription?) {
          onComplete?.invoke()
        }
      }, null)
    }
  }

  override fun onServiceConnected() {
    super.onServiceConnected()
    instance = this
  }

  override fun onAccessibilityEvent(event: AccessibilityEvent?) {
    // Only used for user-initiated Auto-Capture gesture dispatch
  }

  override fun onInterrupt() {}

  override fun onDestroy() {
    if (instance === this) instance = null
    super.onDestroy()
  }
}

package com.example.multipagescreenocr.update

import android.Manifest
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import androidx.core.content.ContextCompat
import com.example.multipagescreenocr.R
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import org.json.JSONObject
import java.net.HttpURLConnection
import java.net.URL

data class ReleaseAsset(val name: String, val downloadUrl: String)

data class ReleaseInfo(
  val version: String,
  val notes: String,
  val apkDownloadUrl: String?,
  val htmlUrl: String
)

object AppUpdater {
  private const val LATEST_API =
    "https://api.github.com/repos/rawh00l/multi-page-screen-ocr/releases/latest"
  private const val UPDATE_CHANNEL_ID = "mlpocr_updates"
  private const val UPDATE_NOTIF_ID = 2048

  fun isNewerVersion(current: String, latest: String): Boolean {
    val curParts = current.trimStart('v', 'V').split('.').map { it.toIntOrNull() ?: 0 }
    val latParts = latest.trimStart('v', 'V').split('.').map { it.toIntOrNull() ?: 0 }
    val maxLen = maxOf(curParts.size, latParts.size)
    for (i in 0 until maxLen) {
      val c = curParts.getOrElse(i) { 0 }
      val l = latParts.getOrElse(i) { 0 }
      if (l > c) return true
      if (l < c) return false
    }
    return false
  }

  fun pickApkUrlForAbis(assets: List<ReleaseAsset>, supportedAbis: List<String>): String? {
    val apks = assets.filter { it.name.endsWith(".apk", ignoreCase = true) }
    if (apks.isEmpty()) return null
    for (abi in supportedAbis) {
      val match = apks.firstOrNull { it.name.contains(abi, ignoreCase = true) }
      if (match != null) return match.downloadUrl
    }
    return apks.first().downloadUrl
  }

  suspend fun fetchLatestRelease(): ReleaseInfo = withContext(Dispatchers.IO) {
    val conn = (URL(LATEST_API).openConnection() as HttpURLConnection).apply {
      requestMethod = "GET"
      connectTimeout = 8000
      readTimeout = 8000
      setRequestProperty("Accept", "application/vnd.github+json")
      setRequestProperty("User-Agent", "MultiPageScreenOCR-Android")
    }
    try {
      val code = conn.responseCode
      if (code !in 200..299) {
        throw IllegalStateException("GitHub API returned HTTP $code")
      }
      val body = conn.inputStream.bufferedReader().use { it.readText() }
      val json = JSONObject(body)
      val tag = json.optString("tag_name", "")
      val notes = json.optString("body", "")
      val htmlUrl = json.optString(
        "html_url",
        "https://github.com/rawh00l/multi-page-screen-ocr/releases/latest"
      )
      val assetList = mutableListOf<ReleaseAsset>()
      val assets = json.optJSONArray("assets")
      if (assets != null) {
        for (i in 0 until assets.length()) {
          val asset = assets.getJSONObject(i)
          assetList.add(
            ReleaseAsset(
              name = asset.optString("name", ""),
              downloadUrl = asset.optString("browser_download_url", "")
            )
          )
        }
      }
      val bestApk = pickApkUrlForAbis(assetList, Build.SUPPORTED_ABIS.toList())
      ReleaseInfo(version = tag, notes = notes, apkDownloadUrl = bestApk, htmlUrl = htmlUrl)
    } finally {
      conn.disconnect()
    }
  }

  fun openDownloadInBrowser(context: Context, url: String) {
    val intent = Intent(Intent.ACTION_VIEW, Uri.parse(url)).apply {
      addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
    }
    context.startActivity(intent)
  }

  fun showUpdateNotification(context: Context, release: ReleaseInfo): Boolean {
    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU &&
      ContextCompat.checkSelfPermission(context, Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED
    ) {
      return false
    }
    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
      val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
      val channel = NotificationChannel(
        UPDATE_CHANNEL_ID,
        "App Update Alerts",
        NotificationManager.IMPORTANCE_DEFAULT
      ).apply {
        description = "Notifies you once when a new MLPocr release is available on GitHub."
      }
      nm.createNotificationChannel(channel)
    }

    val targetUrl = release.apkDownloadUrl ?: release.htmlUrl
    val viewIntent = Intent(Intent.ACTION_VIEW, Uri.parse(targetUrl)).apply {
      addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
    }
    val pi = PendingIntent.getActivity(
      context,
      UPDATE_NOTIF_ID,
      viewIntent,
      PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
    )

    val notification = NotificationCompat.Builder(context, UPDATE_CHANNEL_ID)
      .setSmallIcon(R.drawable.ic_launcher_monochrome)
      .setContentTitle("MLPocr Update Available (${release.version})")
      .setContentText("Tap to download the latest version for your device.")
      .setStyle(
        NotificationCompat.BigTextStyle()
          .bigText("A new MLPocr release (${release.version}) is out! Tap to download the matching APK cleanly.")
      )
      .setPriority(NotificationCompat.PRIORITY_DEFAULT)
      .setAutoCancel(true)
      .setContentIntent(pi)
      .build()

    NotificationManagerCompat.from(context).notify(UPDATE_NOTIF_ID, notification)
    return true
  }
}

package com.example.multipagescreenocr.update

import android.content.Context
import android.content.Intent
import androidx.core.content.FileProvider
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import org.json.JSONObject
import java.io.File
import java.net.HttpURLConnection
import java.net.URL

data class ReleaseInfo(
  val version: String,
  val notes: String,
  val apkDownloadUrl: String?,
  val htmlUrl: String
)

object AppUpdater {
  private const val LATEST_API =
    "https://api.github.com/repos/rawh00l/multi-page-screen-ocr/releases/latest"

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
      val htmlUrl = json.optString("html_url", "https://github.com/rawh00l/multi-page-screen-ocr/releases/latest")
      var apkUrl: String? = null
      val assets = json.optJSONArray("assets")
      if (assets != null) {
        for (i in 0 until assets.length()) {
          val asset = assets.getJSONObject(i)
          val name = asset.optString("name", "")
          if (name.endsWith(".apk", ignoreCase = true)) {
            apkUrl = asset.optString("browser_download_url")
            break
          }
        }
      }
      ReleaseInfo(version = tag, notes = notes, apkDownloadUrl = apkUrl, htmlUrl = htmlUrl)
    } finally {
      conn.disconnect()
    }
  }

  suspend fun downloadAndInstallApk(
    context: Context,
    apkUrl: String,
    onProgress: (Int) -> Unit
  ) = withContext(Dispatchers.IO) {
    val updatesDir = File(context.cacheDir, "updates").apply { mkdirs() }
    val apkFile = File(updatesDir, "MultiPageScreenOCR-update.apk")
    if (apkFile.exists()) apkFile.delete()

    val conn = (URL(apkUrl).openConnection() as HttpURLConnection).apply {
      instanceFollowRedirects = true
      connectTimeout = 15000
      readTimeout = 30000
      setRequestProperty("User-Agent", "MultiPageScreenOCR-Android")
    }
    try {
      val total = conn.contentLength.coerceAtLeast(1)
      conn.inputStream.use { input ->
        apkFile.outputStream().use { output ->
          val buf = ByteArray(16 * 1024)
          var downloaded = 0L
          while (true) {
            val read = input.read(buf)
            if (read == -1) break
            output.write(buf, 0, read)
            downloaded += read
            if (conn.contentLength > 0) {
              onProgress(((downloaded * 100) / total).toInt().coerceIn(0, 100))
            }
          }
        }
      }
    } finally {
      conn.disconnect()
    }

    withContext(Dispatchers.Main) {
      val uri = FileProvider.getUriForFile(
        context,
        "${context.packageName}.fileprovider",
        apkFile
      )
      val installIntent = Intent(Intent.ACTION_VIEW).apply {
        setDataAndType(uri, "application/vnd.android.package-archive")
        addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_ACTIVITY_NEW_TASK)
      }
      context.startActivity(installIntent)
    }
  }
}

package com.example.multipagescreenocr.update

import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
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
}

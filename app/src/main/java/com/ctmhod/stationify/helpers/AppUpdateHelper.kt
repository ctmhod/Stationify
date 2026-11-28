/*
 * AppUpdateHelper.kt
 * Checks GitHub releases for a newer version of the app,
 * downloads the APK with a progress dialog and offers to install it.
 */

package com.ctmhod.stationify.helpers

import android.app.Activity
import android.content.Intent
import android.net.Uri
import android.provider.Settings
import android.view.LayoutInflater
import android.widget.ProgressBar
import android.widget.TextView
import android.widget.Toast
import androidx.appcompat.app.AlertDialog
import androidx.core.content.FileProvider
import com.ctmhod.stationify.BuildConfig
import com.ctmhod.stationify.R
import com.google.android.material.dialog.MaterialAlertDialogBuilder
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import org.json.JSONObject
import java.io.File
import java.io.FileOutputStream
import java.net.HttpURLConnection
import java.net.URL


/* Blocking helpers - call from a background thread */
object AppUpdateHelper {

    private const val LATEST_RELEASE_URL = "https://api.github.com/repos/ctmhod/Stationify/releases/latest"

    data class ReleaseInfo(val versionName: String, val apkUrl: String, val apkName: String)

    /* Fetches the latest release. Returns null on any error. */
    fun fetchLatestRelease(): ReleaseInfo? {
        return try {
            val connection: HttpURLConnection = URL(LATEST_RELEASE_URL).openConnection() as HttpURLConnection
            connection.connectTimeout = 15000
            connection.readTimeout = 15000
            connection.setRequestProperty("Accept", "application/vnd.github+json")
            connection.setRequestProperty("User-Agent", "Stationify-Android")
            if (connection.responseCode != 200) return null
            val body: String = connection.inputStream.bufferedReader().readText()
            connection.disconnect()
            val json = JSONObject(body)
            val tag: String = json.optString("tag_name").removePrefix("v")
            val assets = json.optJSONArray("assets") ?: return null
            var best: ReleaseInfo? = null
            var bestRank = Int.MAX_VALUE
            for (i in 0 until assets.length()) {
                val asset = assets.getJSONObject(i)
                val name = asset.optString("name")
                if (!name.endsWith(".apk")) continue
                // One APK per release is enough; older releases had per-ABI names, prefer arm64 then universal
                val rank = if (name.contains("arm64")) 0 else if (name.contains("universal")) 1 else 2
                if (rank < bestRank) {
                    bestRank = rank
                    best = ReleaseInfo(tag, asset.getString("browser_download_url"), name)
                }
            }
            if (best != null) return best
            null
        } catch (e: Exception) {
            null
        }
    }

    /* True when latest ("0.1.5") is newer than installed ("0.1.4") */
    fun isNewer(latest: String, installed: String): Boolean {
        val latestParts: List<String> = latest.removePrefix("v").split(".")
        val installedParts: List<String> = installed.removePrefix("v").split(".")
        for (i in 0 until maxOf(latestParts.size, installedParts.size)) {
            val l: Int = latestParts.getOrNull(i)?.toIntOrNull() ?: 0
            val c: Int = installedParts.getOrNull(i)?.toIntOrNull() ?: 0
            if (l > c) return true
            if (l < c) return false
        }
        return false
    }

    /* Downloads the APK, reporting progress 0..100. Returns the file or null. */
    fun downloadApk(activity: Activity, url: String, isCancelled: () -> Boolean, onProgress: (Int) -> Unit): File? {
        return try {
            val outFile = File(activity.getExternalFilesDir(null), "updates/Stationify-update.apk")
            outFile.parentFile?.mkdirs()
            val connection: HttpURLConnection = URL(url).openConnection() as HttpURLConnection
            connection.connectTimeout = 15000
            connection.readTimeout = 30000
            connection.instanceFollowRedirects = true
            connection.setRequestProperty("User-Agent", "Stationify-Android")
            if (connection.responseCode != 200) return null
            val total: Long = connection.contentLengthLong
            var read: Long = 0
            connection.inputStream.use { input ->
                FileOutputStream(outFile).use { output ->
                    val buffer = ByteArray(64 * 1024)
                    while (true) {
                        if (isCancelled()) return null
                        val count: Int = input.read(buffer)
                        if (count < 0) break
                        output.write(buffer, 0, count)
                        read += count
                        if (total > 0) onProgress(((read * 100) / total).toInt())
                    }
                }
            }
            connection.disconnect()
            outFile
        } catch (e: Exception) {
            null
        }
    }

    /* Launches the Android package installer for the downloaded APK */
    fun installApk(activity: Activity, apkFile: File) {
        val uri: Uri = FileProvider.getUriForFile(activity, "${activity.packageName}.provider", apkFile)
        val intent = Intent(Intent.ACTION_VIEW).apply {
            setDataAndType(uri, "application/vnd.android.package-archive")
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        }
        activity.startActivity(intent)
    }

    fun canInstallPackages(activity: Activity): Boolean = activity.packageManager.canRequestPackageInstalls()
}


/* The user-facing flow: check -> inform or download -> install */
class AppUpdateFlow(private val activity: Activity) {

    @Volatile private var cancelled: Boolean = false
    private var checkingDialog: AlertDialog? = null
    private var downloadDialog: AlertDialog? = null
    private var pendingInstall: File? = null

    /* Entry point: call from the "Check for updates" preference */
    fun check() {
        cancelled = false
        checkingDialog = MaterialAlertDialogBuilder(activity, R.style.AlertDialogTheme)
            .setTitle(R.string.dialog_update_checking_title)
            .setMessage(R.string.dialog_update_checking_message)
            .setCancelable(true)
            .setOnCancelListener { cancelled = true }
            .show()

        CoroutineScope(Dispatchers.IO).launch {
            val release: AppUpdateHelper.ReleaseInfo? = AppUpdateHelper.fetchLatestRelease()
            withContext(Dispatchers.Main) {
                checkingDialog?.dismiss()
                if (cancelled) return@withContext
                when {
                    release == null -> showError()
                    !AppUpdateHelper.isNewer(release.versionName, BuildConfig.VERSION_NAME) -> showLatest()
                    else -> showUpdateAvailable(release)
                }
            }
        }
    }

    /* Call from the fragment's onResume: continues a pending install after the user allowed app installs */
    fun onResume() {
        val apk: File? = pendingInstall
        if (apk != null && apk.exists() && AppUpdateHelper.canInstallPackages(activity)) {
            pendingInstall = null
            AppUpdateHelper.installApk(activity, apk)
        }
    }

    private fun showLatest() {
        MaterialAlertDialogBuilder(activity, R.style.AlertDialogTheme)
            .setTitle(R.string.dialog_update_latest_title)
            .setMessage(activity.getString(R.string.dialog_update_latest_message, BuildConfig.VERSION_NAME))
            .setPositiveButton(R.string.dialog_update_ok, null)
            .show()
    }

    private fun showError() {
        MaterialAlertDialogBuilder(activity, R.style.AlertDialogTheme)
            .setTitle(R.string.dialog_update_error_title)
            .setMessage(R.string.dialog_update_error_message)
            .setPositiveButton(R.string.dialog_update_ok, null)
            .show()
    }

    private fun showUpdateAvailable(release: AppUpdateHelper.ReleaseInfo) {
        MaterialAlertDialogBuilder(activity, R.style.AlertDialogTheme)
            .setTitle(R.string.dialog_update_available_title)
            .setMessage(activity.getString(R.string.dialog_update_available_message, release.versionName, BuildConfig.VERSION_NAME))
            .setPositiveButton(R.string.dialog_update_download) { _, _ -> download(release) }
            .setNegativeButton(R.string.dialog_update_cancel, null)
            .show()
    }

    private fun download(release: AppUpdateHelper.ReleaseInfo) {
        val dialogView = LayoutInflater.from(activity).inflate(R.layout.dialog_update_progress, null)
        val progressBar: ProgressBar = dialogView.findViewById(R.id.update_progress_bar)
        val progressText: TextView = dialogView.findViewById(R.id.update_progress_text)
        progressBar.isIndeterminate = true
        progressText.text = activity.getString(R.string.dialog_update_downloading)
        cancelled = false
        downloadDialog = MaterialAlertDialogBuilder(activity, R.style.AlertDialogTheme)
            .setTitle(R.string.dialog_update_available_title)
            .setView(dialogView)
            .setCancelable(true)
            .setOnCancelListener { cancelled = true }
            .show()

        CoroutineScope(Dispatchers.IO).launch {
            val apk: File? = AppUpdateHelper.downloadApk(activity, release.apkUrl, { cancelled }) { percent ->
                activity.runOnUiThread {
                    progressBar.isIndeterminate = false
                    progressBar.progress = percent
                    progressText.text = "$percent %"
                }
            }
            withContext(Dispatchers.Main) {
                downloadDialog?.dismiss()
                if (cancelled) return@withContext
                if (apk == null) {
                    showError()
                } else {
                    install(apk)
                }
            }
        }
    }

    private fun install(apk: File) {
        if (AppUpdateHelper.canInstallPackages(activity)) {
            Toast.makeText(activity, R.string.dialog_update_ready, Toast.LENGTH_LONG).show()
            AppUpdateHelper.installApk(activity, apk)
        } else {
            pendingInstall = apk
            MaterialAlertDialogBuilder(activity, R.style.AlertDialogTheme)
                .setTitle(R.string.dialog_update_install_permission_title)
                .setMessage(R.string.dialog_update_install_permission_message)
                .setPositiveButton(R.string.dialog_update_open_settings) { _, _ ->
                    val intent = Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES, Uri.parse("package:${activity.packageName}"))
                    activity.startActivity(intent)
                }
                .setNegativeButton(R.string.dialog_update_cancel, null)
                .show()
        }
    }
}

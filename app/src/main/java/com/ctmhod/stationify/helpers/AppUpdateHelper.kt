/*
 * AppUpdateHelper.kt
 * Checks GitHub releases for a newer version of the app,
 * downloads the APK with a progress dialog and offers to install it.
 */

package com.ctmhod.stationify.helpers

import android.app.Activity
import android.content.Context
import android.content.Intent
import android.os.Handler
import android.os.Looper
import android.net.Uri
import android.provider.Settings
import android.view.LayoutInflater
import android.view.View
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
import kotlinx.coroutines.Job
import kotlinx.coroutines.isActive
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

    const val DOWNLOAD_PAGE = "https://ctmhod.github.io/Stationify/"

    data class ReleaseInfo(val versionName: String, val apkUrl: String, val apkName: String, val sizeBytes: Long = 0L)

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
                // Current releases ship ONE all-device APK under one fixed name (Stationify.apk);
                // the versioned, per-ABI and universal names of older releases are still accepted.
                val rank = if (name.equals("Stationify.apk", ignoreCase = true)) 0
                    else if (Regex("^Stationify-v[0-9.]+\\.apk$").matches(name)) 1
                    else if (name.contains("arm64")) 2
                    else if (name.contains("universal")) 3 else 4
                if (rank < bestRank) {
                    bestRank = rank
                    best = ReleaseInfo(tag, asset.getString("browser_download_url"), name, asset.optLong("size", 0L))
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

    /* ---- One shared download for the whole app: a second tap joins it, never starts another ---- */

    /* Events go to whichever screen is current: percent (-1 = unknown), finished file, failed */
    interface Listener { fun onProgress(percent: Int); fun onDone(file: File); fun onFailed() }

    @Volatile var listener: Listener? = null
    @Volatile private var job: Job? = null
    @Volatile var progress: Int = -1
    @Volatile var downloadingTag: String = ""
        private set
    /* A finished download nobody has installed yet, or an install waiting for the unknown-apps permission */
    @Volatile var pendingInstall: File? = null
    private val main = Handler(Looper.getMainLooper())

    val isDownloading: Boolean get() = job?.isActive == true

    private fun updatesDir(context: Context): File = File(context.cacheDir, "updates").also { it.mkdirs() }

    private fun apkFile(context: Context, version: String): File = File(updatesDir(context), "Stationify-$version.apk")

    /* Deletes every leftover in the updates folder (partial, old or renamed copies) except the file to keep */
    private fun cleanup(context: Context, keep: File?) {
        updatesDir(context).listFiles()?.forEach { if (keep == null || it.absolutePath != keep.absolutePath) it.delete() }
    }

    /* On app start: removes downloaded update files that are already installed (or older), plus partial downloads.
       A newer, complete file stays so a pending install can still continue. */
    fun cleanupInstalled(context: Context) {
        if (isDownloading) return
        // Older versions saved the update in the app's external files folder: remove what they left there
        File(context.getExternalFilesDir(null), "updates").deleteRecursively()
        val installed: String = BuildConfig.VERSION_NAME
        updatesDir(context).listFiles()?.forEach { f ->
            val v: String? = Regex("^Stationify-(.+)\\.apk$").find(f.name)?.groupValues?.get(1)
            if (v == null || !isNewer(v, installed)) f.delete()
        }
    }

    /* An already downloaded, complete copy of exactly this version, or null */
    fun cachedApk(context: Context, version: String): File? {
        val f: File = apkFile(context, version)
        if (!f.exists() || f.length() == 0L) return null
        val info = context.packageManager.getPackageArchiveInfo(f.absolutePath, 0)
        return if (info != null && info.versionName == version) f else null
    }

    /* Starts the download unless one is already running (then it just keeps going). Returns true if a new one started. */
    @Synchronized
    fun startDownload(context: Context, release: ReleaseInfo): Boolean {
        if (isDownloading) return false
        downloadingTag = release.versionName
        val appContext: Context = context.applicationContext
        val target: File = apkFile(appContext, release.versionName)
        cleanup(appContext, null)
        progress = -1
        pendingInstall = null
        job = CoroutineScope(Dispatchers.IO).launch {
            val part = File(target.parentFile, target.name + ".part")
            var connection: HttpURLConnection? = null
            var ok = false
            try {
                connection = URL(release.apkUrl).openConnection() as HttpURLConnection
                connection.connectTimeout = 15000
                connection.readTimeout = 30000
                connection.instanceFollowRedirects = true
                connection.setRequestProperty("User-Agent", "Stationify-Android")
                if (connection.responseCode == 200) {
                    val total: Long = connection.contentLengthLong
                    var read: Long = 0
                    connection.inputStream.use { input ->
                        FileOutputStream(part).use { output ->
                            val buffer = ByteArray(64 * 1024)
                            while (isActive) {
                                val count: Int = input.read(buffer)
                                if (count < 0) { ok = total <= 0 || read == total; break }
                                output.write(buffer, 0, count)
                                read += count
                                if (total > 0) {
                                    val pct: Int = ((read * 100) / total).toInt()
                                    if (pct != progress) { progress = pct; main.post { listener?.onProgress(pct) } }
                                }
                            }
                        }
                    }
                }
            } catch (e: Exception) {
                ok = false
            } finally {
                connection?.disconnect()
            }
            if (ok && isActive && part.renameTo(target)) {
                pendingInstall = target
                main.post { listener?.onDone(target) }
            } else {
                part.delete()
                if (isActive) main.post { listener?.onFailed() }
            }
        }
        return true
    }

    /* Stops the running download and removes its partial file */
    @Synchronized
    fun cancelDownload(context: Context) {
        job?.cancel()
        job = null
        progress = -1
        main.postDelayed({ cleanup(context.applicationContext, pendingInstall) }, 300)
    }

    /* Launches the Android package installer for the downloaded APK */
    fun installApk(activity: Activity, apkFile: File) {
        val uri: Uri = FileProvider.getUriForFile(activity, "${activity.packageName}.provider", apkFile)
        val intent = Intent(Intent.ACTION_VIEW).apply {
            setDataAndType(uri, "application/vnd.android.package-archive")
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        }
        pendingInstall = null
        activity.startActivity(intent)
    }

    fun canInstallPackages(activity: Activity): Boolean = activity.packageManager.canRequestPackageInstalls()
}


/* The user-facing flow: check -> inform or download -> install. Only one screen is ever shown at a time. */
class AppUpdateFlow(private val activity: Activity) {

    @Volatile private var cancelled: Boolean = false
    private var checkingDialog: AlertDialog? = null
    private var downloadDialog: AlertDialog? = null
    private var permissionDialog: AlertDialog? = null
    private var progressBar: ProgressBar? = null
    private var progressText: TextView? = null

    private fun dismissAll() {
        try { checkingDialog?.dismiss() } catch (e: Exception) { }
        try { downloadDialog?.dismiss() } catch (e: Exception) { }
        try { permissionDialog?.dismiss() } catch (e: Exception) { }
        checkingDialog = null; downloadDialog = null; permissionDialog = null
    }

    /* Entry point: call from the "Check for updates" preference */
    fun check() {
        // A download is already running, or finished and waiting: go back to that single screen
        if (AppUpdateHelper.isDownloading) { showProgress(); return }
        val waiting: File? = AppUpdateHelper.pendingInstall
        if (waiting != null && waiting.exists()) { install(waiting); return }
        cancelled = false
        dismissAll()
        checkingDialog = MaterialAlertDialogBuilder(activity, R.style.AlertDialogTheme)
            .setTitle(R.string.dialog_update_checking_title)
            .setMessage(R.string.dialog_update_checking_message)
            .setCancelable(true)
            .setOnCancelListener { cancelled = true }
            .show().also { it.window?.setBackgroundDrawableResource(R.drawable.shape_dialog_background) }

        CoroutineScope(Dispatchers.IO).launch {
            val release: AppUpdateHelper.ReleaseInfo? = AppUpdateHelper.fetchLatestRelease()
            withContext(Dispatchers.Main) {
                try { checkingDialog?.dismiss() } catch (e: Exception) { }
                if (cancelled) return@withContext
                when {
                    release == null -> showError()
                    !AppUpdateHelper.isNewer(release.versionName, installedVersionForCheck()) -> showLatest()
                    else -> showUpdateAvailable(release)
                }
            }
        }
    }

    private fun prefs() = activity.getSharedPreferences("stationify_update", android.content.Context.MODE_PRIVATE)

    /* Call from the fragment's onResume: after the user allowed app installs, start the installer exactly once;
       otherwise rejoin a running download. Survives the app being restarted by Android when the permission changes. */
    fun onResume() {
        val path: String? = prefs().getString("awaiting_install", null)
        if (path != null) {
            prefs().edit().remove("awaiting_install").apply()
            val apk = File(path)
            if (apk.exists() && AppUpdateHelper.canInstallPackages(activity)) {
                dismissAll()
                AppUpdateHelper.installApk(activity, apk)
            }
            return
        }
        if (AppUpdateHelper.isDownloading && downloadDialog?.isShowing != true) showProgress()
    }

    private class UpdateButton(val textRes: Int, val primary: Boolean, val onClick: () -> Unit)

    /* One look for every update dialog: main button filled, the rest framed, stacked full width. */
    private fun stackedDialog(message: Int?, content: View?, buttons: List<UpdateButton>): AlertDialog {
        val dp = activity.resources.displayMetrics.density
        val col = android.widget.LinearLayout(activity).apply {
            orientation = android.widget.LinearLayout.VERTICAL
            setPadding((24 * dp).toInt(), (8 * dp).toInt(), (24 * dp).toInt(), (8 * dp).toInt())
        }
        if (content != null) col.addView(content)
        val builder = MaterialAlertDialogBuilder(activity, R.style.AlertDialogTheme)
            .setTitle(R.string.dialog_update_latest_title)
        if (message != null) builder.setMessage(message)
        val dialog = builder.setView(col).create()
        for (btn in buttons) {
            val b = com.google.android.material.button.MaterialButton(
                activity, null,
                if (btn.primary) com.google.android.material.R.attr.materialButtonStyle else com.google.android.material.R.attr.materialButtonOutlinedStyle
            )
            b.setText(btn.textRes)
            b.isAllCaps = false
            if (btn.primary) b.setTypeface(b.typeface, android.graphics.Typeface.BOLD) else b.strokeWidth = (1 * dp).toInt()
            b.setOnClickListener { dialog.dismiss(); btn.onClick() }
            val lp = android.widget.LinearLayout.LayoutParams(
                android.view.ViewGroup.LayoutParams.MATCH_PARENT, (52 * dp).toInt()
            )
            lp.topMargin = (8 * dp).toInt()
            col.addView(b, lp)
        }
        return dialog
    }

    private fun AlertDialog.showStyled(): AlertDialog {
        show()
        window?.setBackgroundDrawableResource(R.drawable.shape_dialog_background)
        return this
    }

    /* Debug builds only: lets QA pose as an older version to see the update dialogs. */
    private fun installedVersionForCheck(): String =
        (if (BuildConfig.DEBUG) activity.intent?.getStringExtra("stationify_fake_version") else null) ?: BuildConfig.VERSION_NAME

    private fun showLatest() {
        stackedDialog(R.string.dialog_update_latest_message, null, listOf(
            UpdateButton(R.string.dialog_update_close, false) { },
        )).showStyled()
    }

    private fun showError() {
        stackedDialog(R.string.dialog_update_error_message, null, listOf(
            UpdateButton(R.string.dialog_update_open_page, true) { openDownloadPage() },
            UpdateButton(R.string.dialog_update_retry, false) { check() },
            UpdateButton(R.string.dialog_update_close, false) { },
        )).showStyled()
    }

    /* Fallback for any failed update step: the page where the newest APK can be downloaded by hand */
    private fun openDownloadPage() {
        try {
            activity.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(AppUpdateHelper.DOWNLOAD_PAGE)).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
        } catch (e: Exception) { }
    }

    private fun showUpdateAvailable(release: AppUpdateHelper.ReleaseInfo) {
        stackedDialog(R.string.dialog_update_available_short, null, listOf(
            UpdateButton(R.string.dialog_update_download, true) { startOrJoin(release) },
            UpdateButton(R.string.dialog_update_close, false) { },
        )).showStyled()
    }

    /* Reuse a finished download, join a running one, or start exactly one new one */
    private fun startOrJoin(release: AppUpdateHelper.ReleaseInfo) {
        if (!AppUpdateHelper.isDownloading) {
            val cached: File? = AppUpdateHelper.cachedApk(activity, release.versionName)
            if (cached != null) { install(cached); return }
            AppUpdateHelper.startDownload(activity, release)
        }
        showProgress()
    }

    /* The single progress screen. Replaces any earlier one and listens to the one shared download. */
    private fun showProgress() {
        dismissAll()
        val dialogView = LayoutInflater.from(activity).inflate(R.layout.dialog_update_progress, null)
        val bar: ProgressBar = dialogView.findViewById(R.id.update_progress_bar)
        val text: TextView = dialogView.findViewById(R.id.update_progress_text)
        progressBar = bar; progressText = text
        val current: Int = AppUpdateHelper.progress
        bar.isIndeterminate = current < 0
        if (current >= 0) { bar.progress = current; text.text = "Downloading update... $current%" }
        else text.text = "Downloading update..."
        val dlg = stackedDialog(null, dialogView, listOf(
            UpdateButton(R.string.dialog_update_cancel, false) {
                AppUpdateHelper.listener = null
                AppUpdateHelper.cancelDownload(activity)
            },
        ))
        dlg.setCancelable(true)
        dlg.setOnCancelListener {
            AppUpdateHelper.listener = null
            AppUpdateHelper.cancelDownload(activity)
        }
        downloadDialog = dlg.showStyled()

        AppUpdateHelper.listener = object : AppUpdateHelper.Listener {
            override fun onProgress(percent: Int) {
                bar.isIndeterminate = false
                bar.progress = percent
                text.text = "Downloading update... $percent%"
            }
            override fun onDone(file: File) {
                AppUpdateHelper.listener = null
                try { downloadDialog?.dismiss() } catch (e: Exception) { }
                downloadDialog = null
                install(file)
            }
            override fun onFailed() {
                AppUpdateHelper.listener = null
                try { downloadDialog?.dismiss() } catch (e: Exception) { }
                downloadDialog = null
                showError()
            }
        }
    }

    private fun install(apk: File) {
        dismissAll()
        if (AppUpdateHelper.canInstallPackages(activity)) {
            Toast.makeText(activity, R.string.dialog_update_ready, Toast.LENGTH_LONG).show()
            try { AppUpdateHelper.installApk(activity, apk) } catch (e: Exception) { showError() }
        } else {
            AppUpdateHelper.pendingInstall = apk
            permissionDialog = stackedDialog(R.string.dialog_update_install_permission_message, null, listOf(
                UpdateButton(R.string.dialog_update_open_settings, true) {
                    prefs().edit().putString("awaiting_install", apk.absolutePath).apply()
                    val intent = Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES, Uri.parse("package:${activity.packageName}"))
                    activity.startActivity(intent)
                },
                UpdateButton(R.string.dialog_update_close, false) { },
            )).showStyled()
        }
    }
}

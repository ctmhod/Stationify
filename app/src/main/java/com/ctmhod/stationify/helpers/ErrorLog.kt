/*
 * ErrorLog.kt
 * Implements the ErrorLog object
 * An ErrorLog keeps a small local record of errors and crashes. Nothing is sent anywhere.
 *
 * This file is part of
 * STATIONIFY - Radio App for Android
 */


package com.ctmhod.stationify.helpers

import android.content.Context
import java.io.File
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale


/*
 * ErrorLog object
 */
object ErrorLog {

    private const val FILE_NAME: String = "stationify-error.log"
    private const val MAX_CHARS: Int = 200_000
    private const val SEPARATOR: String = "\n----\n"

    @Volatile
    private var file: File? = null

    /* Personal data is hidden before anything is written */
    private val redactions: List<Pair<Regex, String>> = listOf(
        Regex("[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\\.[A-Za-z]{2,}") to "<email>",
        Regex("(?i)(https?://[^\\s?#]+)[^\\s]*") to "$1",
        Regex("(?i)(token|password|passwd|secret|authorization|api[_-]?key)\\s*[=:]\\s*\\S+") to "$1=<redacted>",
        Regex("\\+?\\d[\\d\\s().-]{7,}\\d") to "<number>",
        Regex("/(?:data|storage|sdcard)/[^\\s:)]+") to "<path>"
    )


    /* Call once at app start: sets the file and records uncaught crashes */
    fun init(context: Context) {
        file = File(context.applicationContext.filesDir, FILE_NAME)
        val previous: Thread.UncaughtExceptionHandler? = Thread.getDefaultUncaughtExceptionHandler()
        Thread.setDefaultUncaughtExceptionHandler { thread, throwable ->
            try {
                record("CRASH on thread ${thread.name}", throwable)
            } catch (ignored: Throwable) {
                // never block the original crash handling
            }
            previous?.uncaughtException(thread, throwable)
        }
    }


    /* Adds one redacted entry */
    @Synchronized
    fun record(message: String, throwable: Throwable? = null) {
        try {
            val f: File = file ?: return
            val time: String = SimpleDateFormat("yyyy-MM-dd HH:mm:ss", Locale.US).format(Date())
            val body: String = buildString {
                append(message)
                if (throwable != null) append('\n').append(throwable.stackTraceToString())
            }
            val entry = "[$time] ${redact(body)}"
            val old: String = if (f.exists()) f.readText() else ""
            var all: String = if (old.isEmpty()) entry else old + SEPARATOR + entry
            if (all.length > MAX_CHARS) all = all.takeLast(MAX_CHARS)
            f.writeText(all)
        } catch (ignored: Throwable) {
            // logging must never break the app
        }
    }


    /* Returns the whole log, or an empty string */
    @Synchronized
    fun read(): String = try { file?.takeIf { it.exists() }?.readText().orEmpty() } catch (e: Throwable) { "" }


    /* Deletes the log */
    @Synchronized
    fun clear() {
        try { file?.delete() } catch (ignored: Throwable) { }
    }


    private fun redact(text: String): String = redactions.fold(text) { acc, (regex, replacement) -> regex.replace(acc, replacement) }

}

/*
 * SettingsFragment.kt
 * Implements the SettingsFragment fragment
 * A SettingsFragment displays the user accessible settings of the app
 *
 * This file is part of
 * TRANSISTOR - Radio App for Android
 *
 * Copyright (c) 2015-22 - Y20K.org
 * Licensed under the MIT-License
 * http://opensource.org/licenses/MIT
 */


package com.ctmhod.stationify

import android.app.Activity
import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Bundle
import android.view.View
import android.widget.Toast
import androidx.activity.result.ActivityResult
import androidx.activity.result.contract.ActivityResultContracts.StartActivityForResult
import androidx.appcompat.app.AppCompatActivity
import androidx.core.net.toUri
import androidx.core.os.bundleOf
import androidx.navigation.fragment.findNavController
import androidx.preference.*
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers.IO
import kotlinx.coroutines.launch
import com.ctmhod.stationify.dialogs.ErrorDialog
import com.ctmhod.stationify.dialogs.YesNoDialog
import com.ctmhod.stationify.helpers.*


/*
 * SettingsFragment class
 */
class SettingsFragment: PreferenceFragmentCompat(), YesNoDialog.YesNoDialogListener {

    /* Define log tag */
    private val TAG: String = LogHelper.makeLogTag(SettingsFragment::class.java)

    /* Handles the in-app update flow */
    private lateinit var appUpdateFlow: AppUpdateFlow


    /* Overrides onViewCreated from PreferenceFragmentCompat */
    override fun onViewCreated(view: View, savedInstanceState: Bundle?) {
        super.onViewCreated(view, savedInstanceState)
        // set the background color
        view.setBackgroundColor(resources.getColor(R.color.app_window_background, null))
        // roomy, rounded list
        listView?.let { rv ->
            val d = resources.displayMetrics.density
            rv.setPadding((16 * d).toInt(), (8 * d).toInt(), (16 * d).toInt(), (24 * d).toInt())
            rv.clipToPadding = false
            // hide the thin scrollbar line on the right (scrolling itself is unchanged)
            rv.isVerticalScrollBarEnabled = false
        }
        // the same header as his other apps: a round back button and a bold title, no action bar
        (activity as AppCompatActivity).supportActionBar?.hide()
        appUpdateFlow = AppUpdateFlow(activity as AppCompatActivity)
    }


    /* Overrides onResume from Fragment */
    override fun onResume() {
        super.onResume()
        // continue a pending update install after the user allowed app installs
        if (this@SettingsFragment::appUpdateFlow.isInitialized) appUpdateFlow.onResume()
    }


    /* Overrides onCreatePreferences from PreferenceFragmentCompat */
    override fun onCreatePreferences(savedInstanceState: Bundle?, rootKey: String?) {

        val context = preferenceManager.context
        val screen = preferenceManager.createPreferenceScreen(context)


        // set up "App Theme" preference
        val preferenceThemeSelection: ListPreference = ListPreference(activity as Context)
        preferenceThemeSelection.title = getString(R.string.pref_theme_selection_title)
        preferenceThemeSelection.setIcon(R.drawable.ic_smartphone_24dp)
        preferenceThemeSelection.key = Keys.PREF_THEME_SELECTION
        preferenceThemeSelection.summary = "${getString(R.string.pref_theme_selection_summary)} ${AppThemeHelper.getCurrentTheme(activity as Context)}"
        preferenceThemeSelection.entries = arrayOf(getString(R.string.pref_theme_selection_mode_device_default), getString(R.string.pref_theme_selection_mode_light), getString(R.string.pref_theme_selection_mode_dark))
        preferenceThemeSelection.entryValues = arrayOf(Keys.STATE_THEME_FOLLOW_SYSTEM, Keys.STATE_THEME_LIGHT_MODE, Keys.STATE_THEME_DARK_MODE)
        preferenceThemeSelection.setDefaultValue(Keys.STATE_THEME_FOLLOW_SYSTEM)
        preferenceThemeSelection.setOnPreferenceChangeListener { preference, newValue ->
            if (preference is ListPreference) {
                val index: Int = preference.entryValues.indexOf(newValue)
                preferenceThemeSelection.summary = "${getString(R.string.pref_theme_selection_summary)} ${preference.entries[index]}"
                return@setOnPreferenceChangeListener true
            } else {
                return@setOnPreferenceChangeListener false
            }
        }

        // set up "Update Station Images" preference
        val preferenceUpdateStationImages: Preference = Preference(activity as Context)
        preferenceUpdateStationImages.title = getString(R.string.pref_update_station_images_title)
        preferenceUpdateStationImages.setIcon(R.drawable.ic_image_24dp)
        preferenceUpdateStationImages.summary = getString(R.string.pref_update_station_images_summary)
        preferenceUpdateStationImages.setOnPreferenceClickListener {
            // show dialog
            YesNoDialog(this).show(context = activity as Context, type = Keys.DIALOG_UPDATE_STATION_IMAGES, message = R.string.dialog_yes_no_message_update_station_images, yesButton = R.string.dialog_yes_no_positive_button_update_covers)
            return@setOnPreferenceClickListener true
        }


//        // set up "Update Stations" preference
//        val preferenceUpdateCollection: Preference = Preference(activity as Context)
//        preferenceUpdateCollection.title = getString(R.string.pref_update_collection_title)
//        preferenceUpdateCollection.setIcon(R.drawable.ic_refresh_24dp)
//        preferenceUpdateCollection.summary = getString(R.string.pref_update_collection_summary)
//        preferenceUpdateCollection.setOnPreferenceClickListener {
//            // show dialog
//            YesNoDialog(this).show(context = activity as Context, type = Keys.DIALOG_UPDATE_COLLECTION, message = R.string.dialog_yes_no_message_update_collection, yesButton = R.string.dialog_yes_no_positive_button_update_collection)
//            return@setOnPreferenceClickListener true
//        }


        // set up "M3U Export" preference
        val preferenceM3uExport: Preference = Preference(activity as Context)
        preferenceM3uExport.title = getString(R.string.pref_m3u_export_title)
        preferenceM3uExport.setIcon(R.drawable.ic_playlist_24dp)
        preferenceM3uExport.summary = getString(R.string.pref_m3u_export_summary)
        preferenceM3uExport.setOnPreferenceClickListener {
            openSaveM3uDialog()
            return@setOnPreferenceClickListener true
        }


        // set up "Backup Stations" preference
        val preferenceBackupCollection: Preference = Preference(activity as Context)
        preferenceBackupCollection.title = getString(R.string.pref_backup_title)
        preferenceBackupCollection.setIcon(R.drawable.ic_save_24dp)
        preferenceBackupCollection.summary = getString(R.string.pref_backup_summary)
        preferenceBackupCollection.setOnPreferenceClickListener {
            openBackupCollectionDialog()
            return@setOnPreferenceClickListener true
        }


        // set up "Restore Stations" preference
        val preferenceRestoreCollection: Preference = Preference(activity as Context)
        preferenceRestoreCollection.title = getString(R.string.pref_restore_title)
        preferenceRestoreCollection.setIcon(R.drawable.ic_restore_24dp)
        preferenceRestoreCollection.summary = getString(R.string.pref_restore_summary)
        preferenceRestoreCollection.setOnPreferenceClickListener {
            openRestoreCollecionDialog()
            return@setOnPreferenceClickListener true
        }


        // set up "Edit Stream Address" preference
        val preferenceEnableEditingStreamUri: SwitchPreferenceCompat = SwitchPreferenceCompat(activity as Context).apply { widgetLayoutResource = R.layout.pref_widget_switch }
        preferenceEnableEditingStreamUri.title = getString(R.string.pref_edit_station_stream_title)
        preferenceEnableEditingStreamUri.setIcon(R.drawable.ic_music_note_24dp)
        preferenceEnableEditingStreamUri.key = Keys.PREF_EDIT_STREAMS_URIS
        preferenceEnableEditingStreamUri.summaryOn = getString(R.string.pref_edit_station_stream_summary_enabled)
        preferenceEnableEditingStreamUri.summaryOff = getString(R.string.pref_edit_station_stream_summary_disabled)
        preferenceEnableEditingStreamUri.setDefaultValue(PreferencesHelper.loadEditStreamUrisEnabled())


        // set up "Edit Stations" preference
        val preferenceEnableEditingGeneral: SwitchPreferenceCompat = SwitchPreferenceCompat(activity as Context).apply { widgetLayoutResource = R.layout.pref_widget_switch }
        preferenceEnableEditingGeneral.title = getString(R.string.pref_edit_station_title)
        preferenceEnableEditingGeneral.setIcon(R.drawable.ic_edit_24dp)
        preferenceEnableEditingGeneral.key = Keys.PREF_EDIT_STATIONS
        preferenceEnableEditingGeneral.summaryOn = getString(R.string.pref_edit_station_summary_enabled)
        preferenceEnableEditingGeneral.summaryOff = getString(R.string.pref_edit_station_summary_disabled)
        preferenceEnableEditingGeneral.setDefaultValue(PreferencesHelper.loadEditStationsEnabled())
        preferenceEnableEditingGeneral.setOnPreferenceChangeListener { preference, newValue ->
            when (newValue) {
                true -> {
                    preferenceEnableEditingStreamUri.isEnabled = true
                }
                false -> {
                    preferenceEnableEditingStreamUri.isEnabled = false
                    preferenceEnableEditingStreamUri.isChecked = false
                }
            }
            return@setOnPreferenceChangeListener true
        }


        // set up "Check for updates" preference
        val preferenceCheckUpdates: Preference = Preference(context)
        preferenceCheckUpdates.title = getString(R.string.pref_check_updates_title)
        preferenceCheckUpdates.setIcon(R.drawable.ic_cloud_download_36dp)
        preferenceCheckUpdates.summary = getString(R.string.pref_check_updates_summary)
        preferenceCheckUpdates.setOnPreferenceClickListener {
            appUpdateFlow.check()
            return@setOnPreferenceClickListener true
        }


        // set up "Report Issue" preference
        val preferenceReportIssue: Preference = Preference(context)
        preferenceReportIssue.title = getString(R.string.pref_report_issue_title)
        preferenceReportIssue.setIcon(R.drawable.ic_bug_report_24dp)
        preferenceReportIssue.summary = getString(R.string.pref_report_issue_summary)
        preferenceReportIssue.setOnPreferenceClickListener {
            // open web browser
            val intent = Intent().apply {
                action = Intent.ACTION_VIEW
                data = "https://github.com/ctmhod/Stationify/issues".toUri()
            }
            startActivity(intent)
            return@setOnPreferenceClickListener true
        }


        // set up "Source code" preference
        val preferenceSourceCode: Preference = Preference(context)
        preferenceSourceCode.title = getString(R.string.pref_source_code_title)
        preferenceSourceCode.setIcon(R.drawable.ic_code_24dp)
        preferenceSourceCode.summary = getString(R.string.pref_source_code_summary)
        preferenceSourceCode.setOnPreferenceClickListener {
            val intent = Intent().apply {
                action = Intent.ACTION_VIEW
                data = "https://github.com/ctmhod/Stationify".toUri()
            }
            startActivity(intent)
            return@setOnPreferenceClickListener true
        }


        // set up "Contact developer" preference
        val preferenceContact: Preference = Preference(context)
        preferenceContact.title = getString(R.string.pref_contact_title)
        preferenceContact.setIcon(R.drawable.ic_support_24dp)
        preferenceContact.summary = getString(R.string.pref_contact_summary)
        preferenceContact.setOnPreferenceClickListener {
            val intent = Intent().apply {
                action = Intent.ACTION_VIEW
                data = "https://t.me/ctmhod".toUri()
            }
            startActivity(intent)
            return@setOnPreferenceClickListener true
        }


        // set up "Share the app" preference
        val preferenceShareApp: Preference = Preference(context)
        preferenceShareApp.title = getString(R.string.pref_share_app_title)
        preferenceShareApp.setIcon(R.drawable.ic_share_24dp)
        preferenceShareApp.summary = getString(R.string.pref_share_app_summary)
        preferenceShareApp.setOnPreferenceClickListener {
            val send = Intent().apply {
                action = Intent.ACTION_SEND
                type = "text/plain"
                putExtra(Intent.EXTRA_TEXT, getString(R.string.share_app_text))
            }
            try {
                startActivity(Intent.createChooser(send, getString(R.string.pref_share_app_title)))
            } catch (e: Exception) {
                LogHelper.w(TAG, "share sheet failed: ${e.message}")
            }
            return@setOnPreferenceClickListener true
        }


        // set up "Privacy policy" preference
        val preferencePrivacyPolicy: Preference = Preference(context)
        preferencePrivacyPolicy.title = getString(R.string.pref_privacy_policy_title)
        preferencePrivacyPolicy.setIcon(R.drawable.ic_privacy_24dp)
        preferencePrivacyPolicy.summary = getString(R.string.pref_privacy_policy_summary)
        preferencePrivacyPolicy.setOnPreferenceClickListener {
            showPrivacyPolicy()
            return@setOnPreferenceClickListener true
        }


        // set up "Error log" preference (only shown when Android Developer options are on)
        val developerOptionsOn: Boolean = android.provider.Settings.Global.getInt(
            (activity as Context).contentResolver, android.provider.Settings.Global.DEVELOPMENT_SETTINGS_ENABLED, 0) == 1
        val preferenceErrorLog: Preference = Preference(context)
        preferenceErrorLog.title = getString(R.string.pref_error_log_title)
        preferenceErrorLog.setIcon(R.drawable.ic_info_24dp)
        preferenceErrorLog.summary = getString(R.string.pref_error_log_summary)
        preferenceErrorLog.setOnPreferenceClickListener {
            showErrorLog()
            return@setOnPreferenceClickListener true
        }


        // set up "Resume playback on start" preference
        val preferenceAutoResume: SwitchPreferenceCompat = SwitchPreferenceCompat(activity as Context).apply { widgetLayoutResource = R.layout.pref_widget_switch }
        preferenceAutoResume.title = getString(R.string.pref_auto_resume_title)
        preferenceAutoResume.setIcon(R.drawable.ic_resume_24dp)
        preferenceAutoResume.key = Keys.PREF_AUTO_RESUME
        preferenceAutoResume.summaryOn = getString(R.string.pref_auto_resume_summary_on)
        preferenceAutoResume.summaryOff = getString(R.string.pref_auto_resume_summary_off)
        preferenceAutoResume.setDefaultValue(PreferencesHelper.loadAutoResume())


        // set up "Keep the station playing" preference
        val preferenceKeepAlive: SwitchPreferenceCompat = SwitchPreferenceCompat(activity as Context).apply { widgetLayoutResource = R.layout.pref_widget_switch }
        preferenceKeepAlive.title = getString(R.string.pref_keep_alive_title)
        preferenceKeepAlive.setIcon(R.drawable.ic_refresh_24dp)
        preferenceKeepAlive.key = Keys.PREF_KEEP_ALIVE
        preferenceKeepAlive.summaryOn = getString(R.string.pref_keep_alive_summary_on)
        preferenceKeepAlive.summaryOff = getString(R.string.pref_keep_alive_summary_off)
        preferenceKeepAlive.setDefaultValue(PreferencesHelper.loadKeepAlive())


        // the header row comes before every category
        screen.addPreference(HeaderPreference(context) { findNavController().navigateUp() })

        // set preference categories
        val preferenceCategoryGeneral: PreferenceCategory = PreferenceCategory(activity as Context)
        preferenceCategoryGeneral.title = getString(R.string.pref_general_title)
        preferenceCategoryGeneral.contains(preferenceThemeSelection)
        preferenceCategoryGeneral.contains(preferenceAutoResume)

        val preferenceCategoryMaintenance: PreferenceCategory = PreferenceCategory(activity as Context)
        preferenceCategoryMaintenance.title = getString(R.string.pref_maintenance_title)
        preferenceCategoryMaintenance.contains(preferenceUpdateStationImages)
//        preferenceCategoryMaintenance.contains(preferenceUpdateCollection)
        preferenceCategoryMaintenance.contains(preferenceM3uExport)
        preferenceCategoryMaintenance.contains(preferenceBackupCollection)
        preferenceCategoryMaintenance.contains(preferenceRestoreCollection)

        val preferenceCategoryAdvanced: PreferenceCategory = PreferenceCategory(activity as Context)
        preferenceCategoryAdvanced.title = getString(R.string.pref_advanced_title)
        preferenceCategoryAdvanced.contains(preferenceEnableEditingGeneral)
        preferenceCategoryAdvanced.contains(preferenceEnableEditingStreamUri)

        val preferenceCategoryAbout: PreferenceCategory = PreferenceCategory(context)
        preferenceCategoryAbout.title = getString(R.string.pref_about_title)
        preferenceCategoryAbout.contains(preferenceCheckUpdates)
        preferenceCategoryAbout.contains(preferenceSourceCode)
        preferenceCategoryAbout.contains(preferenceReportIssue)
        preferenceCategoryAbout.contains(preferenceContact)
        preferenceCategoryAbout.contains(preferenceShareApp)
        preferenceCategoryAbout.contains(preferencePrivacyPolicy)
        if (developerOptionsOn) preferenceCategoryAbout.contains(preferenceErrorLog)


        for (category in listOf(preferenceCategoryGeneral, preferenceCategoryMaintenance, preferenceCategoryAdvanced, preferenceCategoryAbout)) {
            category.isIconSpaceReserved = false
        }

        // setup preference screen
        screen.addPreference(preferenceCategoryGeneral)
        screen.addPreference(preferenceThemeSelection)
        screen.addPreference(preferenceAutoResume)
        screen.addPreference(preferenceKeepAlive)
        screen.addPreference(preferenceCategoryMaintenance)
        screen.addPreference(preferenceUpdateStationImages)
//        screen.addPreference(preferenceUpdateCollection)
        screen.addPreference(preferenceM3uExport)
        screen.addPreference(preferenceBackupCollection)
        screen.addPreference(preferenceRestoreCollection)
        screen.addPreference(preferenceCategoryAdvanced)
        screen.addPreference(preferenceEnableEditingGeneral)
        screen.addPreference(preferenceEnableEditingStreamUri)

        screen.addPreference(preferenceCategoryAbout)
        screen.addPreference(preferenceCheckUpdates)
        screen.addPreference(preferenceSourceCode)
        screen.addPreference(preferenceReportIssue)
        screen.addPreference(preferenceContact)
        screen.addPreference(preferenceShareApp)
        screen.addPreference(preferencePrivacyPolicy)
        if (developerOptionsOn) screen.addPreference(preferenceErrorLog)
        for (i in 0 until screen.preferenceCount) { screen.getPreference(i).isSingleLineTitle = false }
        preferenceScreen = screen
    }



    /* The app's own privacy policy, kept inside the app */
    private fun showPrivacyPolicy() {
        val ctx: Context = activity as Context
        val dialog = com.google.android.material.dialog.MaterialAlertDialogBuilder(ctx, R.style.AlertDialogTheme)
            .setTitle(R.string.pref_privacy_policy_title)
            .setMessage(R.string.privacy_policy_body)
            .setPositiveButton(R.string.privacy_policy_close, null)
            .show()
        dialog.window?.setBackgroundDrawableResource(R.drawable.shape_dialog_background)
    }



    /** The shared Settings header: round back button, bold title, nothing else. */
    private class HeaderPreference(context: Context, private val onBack: () -> Unit) :
        Preference(context) {
        init {
            layoutResource = R.layout.pref_settings_header
            isSelectable = false
            isPersistent = false
        }

        override fun onBindViewHolder(holder: androidx.preference.PreferenceViewHolder) {
            super.onBindViewHolder(holder)
            holder.itemView.findViewById<View>(R.id.header_back)?.setOnClickListener { onBack() }
        }
    }



    /* Shows the local error log with Copy and Clear */
    private fun showErrorLog() {
        val ctx: Context = activity as Context
        val dialog = com.google.android.material.dialog.MaterialAlertDialogBuilder(ctx, R.style.AlertDialogTheme)
            .setTitle(R.string.pref_error_log_title)
            .setMessage(ErrorLog.read().ifBlank { getString(R.string.error_log_empty) })
            .setPositiveButton(R.string.error_log_copy, null)
            .setNegativeButton(R.string.error_log_clear, null)
            .show()
        dialog.window?.setBackgroundDrawableResource(R.drawable.shape_dialog_background)
        // keep the dialog open after Copy and Clear
        dialog.getButton(android.app.AlertDialog.BUTTON_POSITIVE).setOnClickListener {
            val cm: ClipboardManager = ctx.getSystemService(Context.CLIPBOARD_SERVICE) as ClipboardManager
            cm.setPrimaryClip(ClipData.newPlainText("Stationify error log", ErrorLog.read()))
            Toast.makeText(ctx, R.string.toastmessage_copied_to_clipboard, Toast.LENGTH_LONG).show()
        }
        dialog.getButton(android.app.AlertDialog.BUTTON_NEGATIVE).setOnClickListener {
            ErrorLog.clear()
            dialog.setMessage(getString(R.string.error_log_empty))
        }
    }



    /* Overrides onYesNoDialog from YesNoDialogListener */
    override fun onYesNoDialog(type: Int, dialogResult: Boolean, payload: Int, payloadString: String) {
        super.onYesNoDialog(type, dialogResult, payload, payloadString)

        when (type) {

            Keys.DIALOG_UPDATE_STATION_IMAGES -> {
                if (dialogResult) {
                    // user tapped: refresh station images
                    updateStationImages()
                }
            }

            Keys.DIALOG_UPDATE_COLLECTION -> {
                if (dialogResult) {
                    // user tapped update collection
                    updateCollection()
                }
            }

        }

    }


    /* Register the ActivityResultLauncher for the save m3u dialog */
    private val requestSaveM3uLauncher = registerForActivityResult(StartActivityForResult(), this::requestSaveM3uResult)


    /* Register the ActivityResultLauncher for the backup dialog */
    private val requestBackupCollectionLauncher = registerForActivityResult(StartActivityForResult(), this::requestBackupCollecionResult)


    /* Register the ActivityResultLauncher for the restore dialog */
    private val requestRestoreCollectionLauncher = registerForActivityResult(StartActivityForResult(), this::requestRestoreCollectionResult)


    /* Pass the activity result for the save m3u dialog */
    private fun requestSaveM3uResult(result: ActivityResult) {
        // save M3U file to result file location
        if (result.resultCode == Activity.RESULT_OK && result.data != null) {
            val sourceUri: Uri? = FileHelper.getM3ulUri(activity as Activity)
            val targetUri: Uri? = result.data?.data
            if (targetUri != null && sourceUri != null) {
                // copy file async (= fire & forget - no return value needed)
                CoroutineScope(IO).launch {
                    FileHelper.saveCopyOfFileSuspended(activity as Context, sourceUri, targetUri)
                }
                Toast.makeText(activity as Context, R.string.toastmessage_save_m3u, Toast.LENGTH_LONG).show()
            } else {
                LogHelper.w(TAG, "M3U export failed.")
            }
        }
    }


    /* Pass the activity result for the backup collecion dialog */
    private fun requestBackupCollecionResult(result: ActivityResult) {
        // save station backup file to result file location
        if (result.resultCode == Activity.RESULT_OK && result.data != null) {
            val targetUri: Uri? = result.data?.data
            if (targetUri != null) {
                BackupHelper.backup(activity as Context, targetUri)
            } else {
                LogHelper.w(TAG, "Station backup failed.")
            }
        }
    }


    /* Pass the activity result for the restore collection dialog */
    private fun requestRestoreCollectionResult(result: ActivityResult) {
        // save station backup file to result file location
        if (result.resultCode == Activity.RESULT_OK && result.data != null) {
            val sourceUri: Uri? = result.data?.data
            if (sourceUri != null) {
                // open and import OPML in player fragment
                val bundle: Bundle = bundleOf(
                    Keys.ARG_RESTORE_COLLECTION to "$sourceUri"
                )
                this.findNavController().navigate(R.id.player_destination, bundle)
            }
        }
    }


    /* Updates collection */
    private fun updateCollection() {
        if (NetworkHelper.isConnectedToNetwork(activity as Context)) {
            Toast.makeText(activity as Context, R.string.toastmessage_updating_collection, Toast.LENGTH_LONG).show()
            // update collection in player screen
            val bundle: Bundle = bundleOf(Keys.ARG_UPDATE_COLLECTION to true)
            this.findNavController().navigate(R.id.player_destination, bundle)
        } else {
            ErrorDialog().show(activity as Context, R.string.dialog_error_title_no_network, R.string.dialog_error_message_no_network)
        }
    }


    /* Updates station images */
    private fun updateStationImages() {
        if (NetworkHelper.isConnectedToNetwork(activity as Context)) {
            Toast.makeText(activity as Context, R.string.toastmessage_updating_station_images, Toast.LENGTH_LONG).show()
            // update collection in player screen
            val bundle: Bundle = bundleOf(
                Keys.ARG_UPDATE_IMAGES to true
            )
            this.findNavController().navigate(R.id.player_destination, bundle)
        } else {
            ErrorDialog().show(activity as Context, R.string.dialog_error_title_no_network, R.string.dialog_error_message_no_network)
        }
    }


    /* Opens up a file picker to select the save location */
    private fun openSaveM3uDialog() {
        val intent = Intent(Intent.ACTION_CREATE_DOCUMENT).apply {
            addCategory(Intent.CATEGORY_OPENABLE)
            type = Keys.MIME_TYPE_M3U
            putExtra(Intent.EXTRA_TITLE, Keys.COLLECTION_M3U_FILE)
        }
        // file gets saved in the ActivityResult
        try {
            requestSaveM3uLauncher.launch(intent)
        } catch (exception: Exception) {
            LogHelper.e(TAG, "Unable to save M3U.\n$exception")
            Toast.makeText(activity as Context, R.string.toastmessage_install_file_helper, Toast.LENGTH_LONG).show()
        }
    }




    /* Opens up a file picker to select the backup location */
    private fun openBackupCollectionDialog() {
        val intent = Intent(Intent.ACTION_CREATE_DOCUMENT).apply {
            addCategory(Intent.CATEGORY_OPENABLE)
            type = Keys.MIME_TYPE_ZIP
            putExtra(Intent.EXTRA_TITLE, Keys.COLLECTION_BACKUP_FILE)
        }
        // file gets saved in the ActivityResult
        try {
            requestBackupCollectionLauncher.launch(intent)
        } catch (exception: Exception) {
            LogHelper.e(TAG, "Unable to save M3U.\n$exception")
            Toast.makeText(activity as Context, R.string.toastmessage_install_file_helper, Toast.LENGTH_LONG).show()
        }
    }




    /* Opens up a file picker to select the file containing the collection to be restored */
    private fun openRestoreCollecionDialog() {
        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
            addCategory(Intent.CATEGORY_OPENABLE)
            type = "*/*"
            putExtra(Intent.EXTRA_MIME_TYPES, Keys.MIME_TYPES_ZIP)
        }
        // file gets saved in the ActivityResult
        try {
            requestRestoreCollectionLauncher.launch(intent)
        } catch (exception: Exception) {
            LogHelper.e(TAG, "Unable to open file picker for ZIP.\n$exception")
            // Toast.makeText(activity as Context, R.string.toast_message_install_file_helper, Toast.LENGTH_LONG).show()
        }
    }


}

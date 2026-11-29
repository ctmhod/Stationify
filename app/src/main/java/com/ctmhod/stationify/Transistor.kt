/*
 * Transistor.kt
 * Implements the Transistor class
 * Transistor is the base Application class that sets up day and night theme
 *
 * This file is part of
 * TRANSISTOR - Radio App for Android
 *
 * Copyright (c) 2015-22 - Y20K.org
 * Licensed under the MIT-License
 * http://opensource.org/licenses/MIT
 */


package com.ctmhod.stationify

import android.app.Application
import com.ctmhod.stationify.helpers.AppThemeHelper
import com.ctmhod.stationify.helpers.ErrorLog
import com.ctmhod.stationify.helpers.LogHelper
import com.ctmhod.stationify.helpers.PreferencesHelper
import com.ctmhod.stationify.helpers.PreferencesHelper.initPreferences


/**
 * Transistor.class
 */
class Transistor: Application () {

    /* Define log tag */
    private val TAG: String = LogHelper.makeLogTag(Transistor::class.java)


    /* Implements onCreate */
    override fun onCreate() {
        super.onCreate()
        ErrorLog.init(this)
        LogHelper.v(TAG, "Transistor application started.")
        initPreferences()
        // set Dark / Light theme state
        AppThemeHelper.setTheme(PreferencesHelper.loadThemeSelection())
    }


    /* Implements onTerminate */
    override fun onTerminate() {
        super.onTerminate()
        LogHelper.v(TAG, "Transistor application terminated.")
    }

}

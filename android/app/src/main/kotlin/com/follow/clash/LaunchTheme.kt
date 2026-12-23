package com.follow.clash

import android.app.UiModeManager
import android.content.Context
import android.content.res.Configuration
import android.os.Build
import com.slclash.app.R

internal object LaunchTheme {
    private const val PREFS = "launch_theme"

    fun save(context: Context, mode: String, pureBlack: Boolean, light: Int, dark: Int) {
        val prefs = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        val previous = prefs.getString("mode", "system")
        prefs.edit().putString("mode", mode).putBoolean("pureBlack", pureBlack)
            .putInt("light", light).putInt("dark", dark).apply()

        // The system draws its splash before HostActivity exists. Persist the
        // package-specific qualifier too. AUTO clears the app override.
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S && previous != mode) {
            val night = when (mode) {
                "dark" -> UiModeManager.MODE_NIGHT_YES
                "light" -> UiModeManager.MODE_NIGHT_NO
                else -> UiModeManager.MODE_NIGHT_AUTO
            }
            context.getSystemService(UiModeManager::class.java)?.setApplicationNightMode(night)
        }
    }

    fun background(context: Context): Int {
        val prefs = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        val mask = context.resources.configuration.uiMode and Configuration.UI_MODE_NIGHT_MASK
        val key = backgroundKey(prefs.getString("mode", null), mask == Configuration.UI_MODE_NIGHT_YES)
        // Flutter resolves the actual palette, including pure black. Do not
        // force black for static presets which ignore the dynamic-only flag.
        return prefs.getInt(key, context.getColor(R.color.launch_background))
    }

    internal fun backgroundKey(mode: String?, systemDark: Boolean) = when (mode) {
        "dark" -> "dark"
        "light" -> "light"
        else -> if (systemDark) "dark" else "light"
    }
}

package com.follow.clash

import android.app.Activity
import android.content.Intent
import android.os.Bundle

/**
 * Some launchers finish the activity started through an alias when that alias
 * is disabled. Keep the alias out of the Flutter task, including its base intent.
 */
class LauncherActivity : Activity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        // Never forward external extras, URI permissions or task flags.
        startActivity(Intent(this, HostActivity::class.java).apply {
            action = Intent.ACTION_MAIN
            flags = Intent.FLAG_ACTIVITY_NEW_TASK
        })
        finish()
    }
}

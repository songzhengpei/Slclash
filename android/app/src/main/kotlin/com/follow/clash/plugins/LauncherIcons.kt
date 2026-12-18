package com.follow.clash.plugins

import android.content.ComponentName
import android.content.Context
import android.content.pm.PackageManager
import android.content.pm.PackageManager.COMPONENT_ENABLED_STATE_DEFAULT as DEFAULT
import android.content.pm.PackageManager.COMPONENT_ENABLED_STATE_DISABLED as DISABLED
import android.content.pm.PackageManager.COMPONENT_ENABLED_STATE_ENABLED as ENABLED
import android.content.pm.PackageManager.DONT_KILL_APP
import android.os.Build

internal class LauncherIcons(
    private val read: (String) -> Int,
    private val write: (Map<String, Int>) -> Unit,
) {
    companion object {
        const val ORIGINAL = "default"
        val aliases = buildMap {
            put(ORIGINAL, "com.follow.clash.MainActivity")
            for (color in listOf("04", "06", "09", "10")) {
                for (style in 'a'..'c') {
                    put("$color$style", "com.follow.clash.Launcher$color$style")
                }
            }
        }

        fun component(context: Context, id: String) =
            ComponentName(context.packageName, aliases.getValue(id))

        fun forApp(context: Context): LauncherIcons {
            val pm = context.packageManager
            return LauncherIcons(
                read = { pm.getComponentEnabledSetting(component(context, it)) },
                write = { changes ->
                    if (Build.VERSION.SDK_INT >= 33) {
                        pm.setComponentEnabledSettings(changes.map { (id, state) ->
                            PackageManager.ComponentEnabledSetting(
                                component(context, id), state, DONT_KILL_APP
                            )
                        })
                    } else {
                        changes.forEach { (id, state) ->
                            val name = component(context, id)
                            pm.setComponentEnabledSetting(name, state, DONT_KILL_APP)
                            check(pm.getComponentEnabledSetting(name) == state)
                        }
                    }
                },
            )
        }
    }

    private fun snapshot() = aliases.keys.associateWith(read)

    private fun active(states: Map<String, Int>) = states.filter { (id, state) ->
        state == ENABLED || (state == DEFAULT && id == ORIGINAL)
    }.keys

    fun current(): String = active(snapshot()).firstOrNull() ?: error("No launcher enabled")

    fun select(id: String, onChanged: (String) -> Unit = {}): String {
        require(id in aliases)
        val before = snapshot()
        val previous = active(before)
        if (previous.singleOrNull() == id) return id
        // On older Android versions the iteration order is the transaction order.
        val changes = buildMap {
            if (id !in previous) put(id, if (id == ORIGINAL) DEFAULT else ENABLED)
            for (old in previous - id) put(old, if (old == ORIGINAL) DISABLED else DEFAULT)
        }
        val actual = try {
            write(changes)
            val selected = active(snapshot()).singleOrNull()
            check(selected == id) { "Launcher switch was not applied" }
            selected
        } catch (failure: Exception) {
            // Restore previous entrances before removing the replacement. Never
            // disable the only usable entrance if the old state was already empty.
            if (previous.isNotEmpty()) {
                try {
                    val restore = changes.keys.reversed().associateWith { before.getValue(it) }
                        .filter { (key, state) -> read(key) != state }
                    if (restore.isNotEmpty()) write(restore)
                } catch (rollback: Exception) {
                    failure.addSuppressed(rollback)
                }
            }
            throw failure
        }
        onChanged(actual)
        return actual
    }
}

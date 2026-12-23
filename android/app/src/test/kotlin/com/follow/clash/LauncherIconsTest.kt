package com.follow.clash

import android.content.pm.PackageManager.COMPONENT_ENABLED_STATE_DEFAULT as DEFAULT
import android.content.pm.PackageManager.COMPONENT_ENABLED_STATE_DISABLED as DISABLED
import android.content.pm.PackageManager.COMPONENT_ENABLED_STATE_ENABLED as ENABLED
import com.follow.clash.plugins.LauncherIcons
import java.io.File
import javax.xml.parsers.DocumentBuilderFactory
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertTrue
import org.w3c.dom.Element

class LauncherIconsTest {
    @Test
    fun themeOverridePrecedesSystemBrightness() {
        for (night in listOf(true, false)) {
            assertEquals("dark", LaunchTheme.backgroundKey("dark", night))
            assertEquals("light", LaunchTheme.backgroundKey("light", night))
            assertEquals(if (night) "dark" else "light", LaunchTheme.backgroundKey("system", night))
            assertEquals(if (night) "dark" else "light", LaunchTheme.backgroundKey(null, night))
        }
    }

    @Test
    fun adaptiveIconsShareAnOpaqueSingleColorSilhouette() {
        val parser = DocumentBuilderFactory.newInstance().newDocumentBuilder()
        val res = File("src/main/res")
        val icons = res.resolve("mipmap-anydpi-v26").listFiles()!!.filter { it.name.startsWith("ic_launcher") }
        assertEquals(14, icons.size)
        for (file in icons) {
            val layer = parser.parse(file).getElementsByTagName("monochrome").item(0) as Element
            assertEquals("@drawable/ic_launcher_monochrome", layer.getAttribute("android:drawable"))
        }
        val paths = parser.parse(res.resolve("drawable/ic_launcher_monochrome.xml")).getElementsByTagName("path")
        assertEquals(2, paths.length)
        for (i in 0 until paths.length) {
            assertEquals("#FFFFFFFF", (paths.item(i) as Element).getAttribute("android:fillColor"))
        }
    }

    private val state = LauncherIcons.aliases.keys.associateWith { DEFAULT }.toMutableMap()
    private val batches = mutableListOf<List<String>>()
    private var failAfter: String? = null
    private val icons = LauncherIcons(state::getValue) { changes ->
        batches.add(changes.keys.toList())
        for ((id, value) in changes) {
            state[id] = value
            if (id == failAfter) {
                failAfter = null
                error("Interrupted after writing $id")
            }
        }
    }

    @Test
    fun defaultsAndSwitchesUseOnlyPackageState() {
        assertEquals("default", icons.current())
        val refreshed = mutableListOf<String>()
        for (id in listOf("04a", "04a", "06b", "default")) {
            assertEquals(id, icons.select(id) { refreshed.add(it) })
            assertEquals(id, icons.current())
        }
        assertEquals(listOf("04a", "06b", "default"), refreshed)
        assertEquals(listOf(
            listOf("04a", "default"), listOf("06b", "04a"), listOf("default", "06b")
        ), batches)
        assertTrue(state.values.all { it == DEFAULT })
        for (invalid in listOf("", "04A", " 09a", "10d", "MainActivity")) {
            assertFailsWith<IllegalArgumentException> { icons.select(invalid) }
        }
        assertEquals(3, batches.size)
    }

    @Test
    fun interruptedSwitchRestoresExactOverridesInSafeOrder() {
        state["default"] = DISABLED
        state["09a"] = ENABLED
        val original = state.toMap()
        for (step in listOf("10c", "09a")) {
            failAfter = step
            assertFailsWith<IllegalStateException> { icons.select("10c") }
            assertEquals(original, state)
            assertEquals("09a", icons.current())
        }
        assertEquals(listOf("09a", "10c"), batches.last())
    }

    @Test
    fun repairsDuplicateAndEmptySelections() {
        state["10c"] = ENABLED
        state["06b"] = ENABLED
        assertEquals("06b", icons.select("06b"))
        assertEquals(listOf("default", "10c"), batches.single())
        state["06b"] = DEFAULT
        assertEquals("default", icons.select("default"))
        assertEquals("default", icons.current())
    }

    @Test
    fun manifestKeepsHostIndependentOfAllLauncherAliases() {
        val root = DocumentBuilderFactory.newInstance().newDocumentBuilder()
            .parse(File("src/main/AndroidManifest.xml")).documentElement
        fun Element.elements(tag: String) = getElementsByTagName(tag).let { nodes ->
            List(nodes.length) { nodes.item(it) as Element }
        }
        fun Element.names(tag: String) = elements(tag).map { it.getAttribute("android:name") }
        val host = "com.follow.clash.HostActivity"
        val launcher = "com.follow.clash.LauncherActivity"
        val activities = root.elements("activity")
        assertTrue(activities.none { it.names("category").any { name -> name.endsWith("LAUNCHER") } })
        val activity = activities.single { it.getAttribute("android:name") == host }
        assertEquals("singleTask", activity.getAttribute("android:launchMode"))
        assertTrue("android.intent.action.VIEW" in activity.names("action"))
        assertTrue("android.service.quicksettings.action.QS_TILE_PREFERENCES" in activity.names("action"))
        val relay = activities.single { it.getAttribute("android:name") == launcher }
        assertTrue(relay.hasAttribute("android:taskAffinity"))
        assertEquals("", relay.getAttribute("android:taskAffinity"))
        assertEquals("false", relay.getAttribute("android:exported"))
        assertEquals("true", relay.getAttribute("android:excludeFromRecents"))
        assertEquals("true", relay.getAttribute("android:noHistory"))
        assertEquals("@android:style/Theme.NoDisplay", relay.getAttribute("android:theme"))
        val aliases = root.elements("activity-alias")
        assertEquals(13, aliases.size)
        assertEquals("com.follow.clash.MainActivity", LauncherIcons.aliases["default"])
        for ((id, name) in LauncherIcons.aliases) {
            val alias = aliases.single { it.getAttribute("android:name") == name }
            val suffix = if (id == "default") "" else "_$id"
            assertEquals(launcher, alias.getAttribute("android:targetActivity"))
            assertEquals("true", alias.getAttribute("android:exported"))
            assertEquals((id == "default").toString(), alias.getAttribute("android:enabled"))
            assertEquals("@mipmap/ic_launcher$suffix", alias.getAttribute("android:icon"))
            assertEquals(listOf("android.intent.action.MAIN"), alias.names("action"))
            assertEquals(setOf("android.intent.category.LAUNCHER", "android.intent.category.LEANBACK_LAUNCHER"),
                alias.names("category").toSet())
        }
    }
}

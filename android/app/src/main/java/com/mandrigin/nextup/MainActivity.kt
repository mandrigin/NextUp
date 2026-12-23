package com.mandrigin.nextup

import android.Manifest
import android.content.Intent
import android.database.ContentObserver
import androidx.core.net.toUri
import androidx.core.content.edit
import androidx.activity.SystemBarStyle
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.provider.CalendarContract
import android.provider.Settings
import androidx.activity.ComponentActivity
import androidx.activity.compose.BackHandler
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.layout.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LocalLifecycleOwner
import androidx.lifecycle.repeatOnLifecycle
import kotlinx.coroutines.*
import java.time.ZoneId

internal const val FIND_GAP = "com.mandrigin.nextup.FIND_GAP"
internal const val VIEW_AGENDA = "com.mandrigin.nextup.VIEW_AGENDA"

class MainActivity : ComponentActivity() {
    private var widgetRequest by mutableStateOf<String?>(null)

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        widgetRequest = intent.action?.takeIf { it == FIND_GAP || it == VIEW_AGENDA }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        if (savedInstanceState == null) widgetRequest = intent.action?.takeIf { it == FIND_GAP || it == VIEW_AGENDA }
        enableEdgeToEdge(statusBarStyle = SystemBarStyle.dark(android.graphics.Color.TRANSPARENT),
            navigationBarStyle = SystemBarStyle.dark(android.graphics.Color.TRANSPARENT))
        setContent {
            MaterialTheme(colorScheme = nextUpColors) {
                Surface(color = Ink, modifier = Modifier.fillMaxSize()) {
                    Box(Modifier.safeDrawingPadding(), contentAlignment = Alignment.TopCenter) {
                        Phone(Modifier.widthIn(max = 680.dp).fillMaxSize())
                    }
                }
            }
        }
    }

    @Composable
    private fun Phone(modifier: Modifier) {
        var granted by remember { mutableStateOf(hasCalendar()) }
        var asked by rememberSaveable { mutableStateOf(prefs.getBoolean("asked", false)) }
        var demo by rememberSaveable { mutableStateOf(false) }
        var version by remember { mutableIntStateOf(0) }
        var current by remember { mutableStateOf<Snapshot?>(null) }
        var failed by remember { mutableStateOf(false) }
        var loading by remember { mutableStateOf(false) }
        var hidden by remember(demo) { mutableStateOf(if (demo) emptySet() else prefs.getStringSet("hidden", emptySet()).orEmpty()) }
        var now by remember { mutableLongStateOf(System.currentTimeMillis()) }
        val example = remember(demo) { exampleWeek() }
        val request = rememberLauncherForActivityResult(ActivityResultContracts.RequestPermission()) { allowed ->
            granted = allowed
            asked = true
            prefs.edit { putBoolean("asked", true) }
        }
        val lifecycle = LocalLifecycleOwner.current.lifecycle
        LaunchedEffect(lifecycle, demo, granted) {
            lifecycle.repeatOnLifecycle(Lifecycle.State.RESUMED) {
                granted = hasCalendar()
                if (!granted) {
                    current = null
                    NextWidget.requestUpdate(this@MainActivity)
                }
                if (granted && !demo) {
                    val changes = object : ContentObserver(Handler(Looper.getMainLooper())) {
                        override fun onChange(selfChange: Boolean) { version++ }
                    }
                    contentResolver.registerContentObserver(CalendarContract.CONTENT_URI, true, changes)
                    try {
                        version++
                        while (isActive) {
                            now = System.currentTimeMillis()
                            current?.let {
                                if (it.loadedAt.day(it.zone) != now.day(it.zone) || it.zone != ZoneId.systemDefault()) {
                                    current = null
                                    version++
                                }
                            }
                            delay(MINUTE - now % MINUTE)
                        }
                    } finally {
                        contentResolver.unregisterContentObserver(changes)
                    }
                }
            }
        }
        LaunchedEffect(granted, version, demo) {
            if (granted && !demo) {
                loading = true
                try {
                    current = withContext(Dispatchers.IO) { readPhoneCalendar() }
                    now = System.currentTimeMillis()
                    failed = false
                    NextWidget.requestUpdate(this@MainActivity)
                } catch (e: CancellationException) {
                    throw e
                } catch (_: SecurityException) {
                    granted = hasCalendar()
                    current = null
                    failed = true
                } catch (_: RuntimeException) {
                    failed = true
                } finally {
                    loading = false
                    if (failed) NextWidget.requestUpdate(this@MainActivity)
                }
            }
        }

        val snapshot = if (demo) example else current
        BackHandler(enabled = demo) { demo = false }
        when {
            !granted && !demo -> {
                val settings = asked && !shouldShowRequestPermissionRationale(Manifest.permission.READ_CALENDAR)
                Welcome(modifier, settings, onConnect = {
                    if (settings) startActivity(Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                        "package:$packageName".toUri()))
                    else request.launch(Manifest.permission.READ_CALENDAR)
                }, onDemo = { demo = true })
            }
            snapshot == null -> Box(modifier, contentAlignment = Alignment.Center) {
                if (failed && !loading) Column(horizontalAlignment = Alignment.CenterHorizontally) {
                    Text("Couldn’t read this phone’s calendars.")
                    TextButton(onClick = { version++ }) { Text("Try again") }
                } else CircularProgressIndicator()
            }
            else -> key(demo) {
                Home(modifier, snapshot, if (demo) example.loadedAt else now, hidden,
                    demo, loading, failed && !demo,
                    refresh = { if (demo) demo = false else version++ },
                    widgetRequest = widgetRequest, consumeRequest = { widgetRequest = null },
                    updateHidden = {
                        hidden = it
                        if (!demo) {
                            prefs.edit { putStringSet("hidden", it) }
                            NextWidget.requestUpdate(this@MainActivity)
                        }
                    },
                    select = {
                        if (!demo) {
                            prefs.edit { putStringSet("selected", it.map(Long::toString).toSet()) }
                            current = null
                            version++
                        }
                    })
            }
        }
    }
}

// A fixed morning keeps the preview useful even after office hours. No phone calendar is involved.
private fun exampleWeek(): Snapshot {
    val studio = Source(1, "Studio", "Sample", 0xFF69C9FF.toInt())
    val product = Source(2, "Product", "Sample", 0xFFBC9AFF.toInt())
    val personal = Source(3, "Personal", "Sample", 0xFFFFB77D.toInt())
    val zone = ZoneId.systemDefault()
    val today = java.time.LocalDate.now(zone)
    val events = buildList {
        fun call(day: Int, hour: Int, minute: Int, length: Int, title: String, source: Source) {
            val start = today.plusDays(day.toLong()).at(hour, zone) + minute * MINUTE
            add(Meeting(size.toLong(), source, title, start, start + length * MINUTE,
                invitation = true, link = "https://meet.google.com/abc-defg-hij"))
        }
        call(0, 9, 30, 30, "Design standup", studio)
        call(0, 10, 30, 60, "Product review", product)
        call(0, 11, 0, 45, "Research sync", studio)
        call(0, 13, 30, 30, "Launch planning", studio)
        call(0, 14, 0, 30, "Team retro", product)
        call(0, 16, 0, 30, "Guitar lesson", personal)
        call(1, 9, 0, 60, "Roadmap", product)
        call(1, 10, 10, 30, "Creative review", studio)
        call(1, 11, 30, 30, "Team sync", product)
        call(1, 15, 0, 30, "Studio tour", studio)
        call(2, 9, 30, 60, "Weekly review", product)
        call(2, 9, 30, 20, "Design critique", studio)
        call(2, 9, 45, 50, "Sprint planning", personal)
        call(3, 10, 30, 30, "Coffee with Alex", personal)
        call(5, 14, 0, 60, "Climbing", personal)
        call(6, 9, 30, 30, "Design standup", studio)
    }
    return Snapshot(listOf(studio, product, personal), events, today.at(9, zone) + 12 * MINUTE, zone)
}

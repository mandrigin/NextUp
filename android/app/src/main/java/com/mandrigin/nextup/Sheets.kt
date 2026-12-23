package com.mandrigin.nextup

import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import android.widget.Toast
import androidx.compose.foundation.*
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material.icons.filled.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import java.time.*
import java.time.format.DateTimeFormatter
import java.util.Locale

@Composable
private fun SheetContent(title: String, content: @Composable ColumnScope.() -> Unit) {
    Column(Modifier.fillMaxWidth().verticalScroll(rememberScrollState()).padding(horizontal = 19.dp)) {
        Text(title, fontSize = 24.sp, fontWeight = FontWeight.Bold, lineHeight = 29.sp, letterSpacing = (-.5).sp)
        Spacer(Modifier.height(9.dp))
        content()
        Spacer(Modifier.height(26.dp))
    }
}

@Composable
private fun Action(icon: ImageVector, title: String, enabled: Boolean, onClick: () -> Unit) {
    Row(Modifier.fillMaxWidth().clickable(enabled = enabled, onClick = onClick).heightIn(min = 56.dp),
        verticalAlignment = Alignment.CenterVertically) {
        Icon(icon, null, tint = if (enabled) Cyan else Soft)
        Spacer(Modifier.width(14.dp))
        Text(title, fontSize = 17.sp, color = if (enabled) White else Soft)
    }
}

@Composable
fun ActionSheet(meeting: Meeting, zone: ZoneId, demo: Boolean, close: () -> Unit, hide: () -> Unit) {
    val context = LocalContext.current
    SheetContent(meeting.title) {
        val date = meeting.start.day(zone).format(DateTimeFormatter.ofPattern("EEE, d MMM", Locale.ENGLISH))
        Text("$date   ·   ${Range(meeting.start, meeting.end).label(zone)}", color = Soft)
        Text(meeting.source.name, color = meeting.source.tint)
        if (meeting.source.name != meeting.source.account) Text(meeting.source.account, color = Soft, fontSize = 14.sp)
        if (demo) Text("Sample meeting · External actions are off", Modifier.padding(top = 8.dp), color = Gold, fontSize = 14.sp)
        Spacer(Modifier.height(16.dp))
        if (meeting.link != null) Action(Icons.Default.PlayArrow, "Join in Chrome", !demo) {
            context.join(meeting)
            close()
        }
        Action(Icons.Default.DateRange, if (meeting.invitation) "Respond in Calendar" else "Open in Calendar", !demo) {
            context.openEvent(meeting)
            close()
        }
        Action(Icons.Default.Close, "Always hide this title", true) { hide() }
        Text("Hidden meetings still block time. Restore them in Settings.", color = Soft, fontSize = 14.sp)
    }
}

@Composable
fun SettingsSheet(snapshot: Snapshot, hidden: Set<String>, demo: Boolean,
                  updateHidden: (Set<String>) -> Unit, select: (Set<Long>) -> Unit, close: () -> Unit) {
    var selected by remember { mutableStateOf(snapshot.enabled) }
    var title by rememberSaveable { mutableStateOf("") }
    SheetContent("Settings") {
        Text(if (demo) "Preview changes last until you exit the sample." else
            "Suggestions use the calendars you select on this phone.", fontSize = 15.sp, color = Soft)
        Spacer(Modifier.height(24.dp))
        if (!demo) {
            val context = LocalContext.current
            Action(Icons.Default.Add, "Add home-screen widget", true) { NextWidget.pin(context) }
            Text("Tap the eye on the widget to show meeting titles.", fontSize = 14.sp, color = Soft)
            Spacer(Modifier.height(20.dp))
        }
        Label("CALENDARS", Cyan)
        if (snapshot.sources.isEmpty()) Text("Sync a calendar in Android Settings to get started.", Modifier.padding(vertical = 12.dp))
        for (src in snapshot.sources) {
            val active = src.id in selected
            Row(Modifier.fillMaxWidth().clickable(enabled = !demo) {
                selected = if (active) selected - src.id else selected + src.id
            }.heightIn(min = 60.dp), verticalAlignment = Alignment.CenterVertically) {
                Box(Modifier.size(10.dp).background(src.tint, RoundedCornerShape(5.dp)))
                Column(Modifier.weight(1f).padding(horizontal = 12.dp, vertical = 7.dp)) {
                    Text(src.name, fontWeight = FontWeight.Medium)
                    if (src.account != src.name) Text(src.account, fontSize = 13.sp, color = Soft)
                }
                Checkbox(checked = active, onCheckedChange = null, enabled = !demo)
            }
        }
        if (selected != snapshot.enabled) Button(onClick = { select(selected); close() },
            modifier = Modifier.fillMaxWidth().heightIn(min = 50.dp)) { Text("Apply calendar selection") }
        Spacer(Modifier.height(18.dp))
        Spacer(Modifier.height(20.dp))
        Label("HIDDEN TITLES", Cyan)
        Spacer(Modifier.height(10.dp))
        Text("Hide matching titles across calendars. They still count as busy when you find time.",
            color = Soft, fontSize = 14.sp)
        Row(verticalAlignment = Alignment.CenterVertically) {
            OutlinedTextField(value = title, onValueChange = { title = it }, singleLine = true,
                label = { Text("Full meeting title") }, modifier = Modifier.weight(1f))
            TextButton(onClick = { updateHidden(hidden + title.titleKey()); title = "" },
                enabled = title.isNotBlank()) { Text("Hide") }
        }
        for (name in hidden.sorted()) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Text(name, Modifier.weight(1f))
                TextButton(onClick = { updateHidden(hidden - name) }) { Text("Show") }
            }
        }
        Spacer(Modifier.height(16.dp))
        Text("NextUp ${BuildConfig.VERSION_NAME}   ·   Local time ${snapshot.zone.id}", color = Soft, fontSize = 13.sp)
    }
}

@Composable
private fun ChoiceRow(options: List<String>, index: Int, choose: (Int) -> Unit) {
    Row(Modifier.fillMaxWidth().background(Panel, RoundedCornerShape(17.dp)).padding(4.dp),
        horizontalArrangement = Arrangement.spacedBy(3.dp)) {
        options.forEachIndexed { i, label ->
            val selected = index == i
            Surface(selected = selected, onClick = { choose(i) }, modifier = Modifier.weight(1f).heightIn(min = 40.dp),
                color = if (selected) Color(0xff324046) else Panel, shape = RoundedCornerShape(13.dp)) {
                Box(Modifier.padding(vertical = 8.dp), contentAlignment = Alignment.Center) {
                    Text(label, fontWeight = FontWeight.Medium, fontSize = 14.sp,
                        color = if (selected) Cyan else White, textAlign = androidx.compose.ui.text.style.TextAlign.Center)
                }
            }
        }
    }
}

private fun Context.copyTime(range: Range, zone: ZoneId) {
    val date = range.start.day(zone).format(DateTimeFormatter.ofPattern("EEEE, d MMMM yyyy", Locale.ENGLISH))
    val text = "$date, ${range.label(zone)} (${zone.id})"
    getSystemService(ClipboardManager::class.java).setPrimaryClip(ClipData.newPlainText("Suggested time", text))
    if (android.os.Build.VERSION.SDK_INT < 33) Toast.makeText(this, "Copied time", Toast.LENGTH_SHORT).show()
}

@Composable
fun Finder(snapshot: Snapshot, now: Long, initial: LocalDate, gap: Range?, demo: Boolean,
           modifier: Modifier, close: () -> Unit) {
    val context = LocalContext.current
    val zone = snapshot.zone
    val today = now.day(zone)
    val dates = List(7) { today.plusDays(it.toLong()) }
    val durations = listOf(10, 15, 20, 30, 45, 60)
    var minutes by rememberSaveable { mutableIntStateOf(durations.lastOrNull { it <= minOf(gap?.minutes ?: 20L, 20L) } ?: 10) }
    var day by remember { mutableStateOf(initial) }
    var within by remember { mutableStateOf(gap) }
    var period by remember { mutableStateOf(Period.DAY) }
    var picked by remember(day, minutes, within, period) { mutableStateOf<Range?>(null) }
    val slots = remember(snapshot, day, minutes, period, now, within) {
        suggest(snapshot, day, minutes, period, now, within)
    }
    val chosen = slots.firstOrNull { it.slot == picked } ?: slots.firstOrNull()
    val nextAvailable = if (chosen == null) dates.dropWhile { it <= day }.firstOrNull {
        suggest(snapshot, it, minutes, period, now).isNotEmpty()
    } else null
    Column(modifier) {
        Row(Modifier.fillMaxWidth().heightIn(min = 54.dp).padding(end = 18.dp),
            verticalAlignment = Alignment.CenterVertically) {
            IconButton(onClick = close) { Icon(Icons.AutoMirrored.Filled.ArrowBack, "Back to agenda") }
            Text("Find time", fontSize = 22.sp, fontWeight = FontWeight.Bold, modifier = Modifier.weight(1f))
            val local = Instant.ofEpochMilli(now).atZone(zone).format(DateTimeFormatter.ofPattern("z", Locale.ENGLISH))
            Text(if (demo) "Sample · 09:12" else local, color = Soft, fontSize = 13.sp)
        }
        Box(Modifier.padding(horizontal = 10.dp)) { WeekStrip(dates, day) { day = it; within = null } }
        Column(Modifier.weight(1f).verticalScroll(rememberScrollState()).padding(horizontal = 19.dp)) {
            @Composable fun caption(left: String, right: String) {
                Row(Modifier.fillMaxWidth().padding(top = 22.dp, bottom = 10.dp), verticalAlignment = Alignment.CenterVertically) {
                    Text(left, fontSize = 14.sp, fontWeight = FontWeight.Medium, modifier = Modifier.weight(1f))
                    Text(right, color = Soft, fontSize = 13.sp)
                }
            }
            caption("Duration", "Minutes")
            ChoiceRow(durations.map(Int::toString), durations.indexOf(minutes)) { minutes = durations[it] }
            val window = within
            if (window != null) {
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Text(window.label(zone), Modifier.weight(1f), color = Mint)
                    TextButton(onClick = { within = null }) { Text("Whole day") }
                }
            } else {
                caption("Time of day", "%02d:00 – %02d:00".format(period.from, period.until))
                ChoiceRow(Period.entries.map { it.label }, period.ordinal) { period = Period.entries[it] }
            }
            Row(Modifier.padding(top = 26.dp, bottom = 10.dp), verticalAlignment = Alignment.CenterVertically) {
                Text(day.label(today), Modifier.weight(1f), fontSize = 22.sp, fontWeight = FontWeight.SemiBold)
                Text(day.format(DateTimeFormatter.ofPattern("EEE, d MMM", Locale.ENGLISH)), color = Soft, fontSize = 13.sp)
            }
            if (chosen == null) {
                Text("No ${minutes}-minute opening in this window.", Modifier.padding(vertical = 10.dp), fontSize = 17.sp)
                if (nextAvailable != null) Button(onClick = { day = nextAvailable; within = null },
                    modifier = Modifier.fillMaxWidth().heightIn(min = 50.dp)) {
                    Text("Try " + nextAvailable.format(DateTimeFormatter.ofPattern("EEE, d MMM", Locale.ENGLISH)))
                } else Text("Try a shorter call or another day.", color = Soft)
            }
            slots.forEachIndexed { i, option ->
                val selected = option == chosen
                val range = option.slot
                val buffer = minOf(range.start - option.window.start, option.window.end - range.end) / MINUTE
                val after = (option.window.end - range.end) / MINUTE
                val reason = when {
                    i == 1 && after > 10 -> "${duration(after)} free afterwards"
                    buffer >= 10 -> "10+ min free on both sides"
                    buffer > 0 -> "${duration(buffer)} free on both sides"
                    else -> "Fits the free window"
                }
                Surface(selected = selected, onClick = { picked = range }, modifier = Modifier.fillMaxWidth(),
                    shape = RoundedCornerShape(17.dp), color = if (selected) Color(0xFF163034) else Ink) {
                    Row(Modifier.heightIn(min = 80.dp).padding(horizontal = 14.dp, vertical = 10.dp),
                        verticalAlignment = Alignment.CenterVertically) {
                        Column(Modifier.weight(1f)) {
                            FlowRow(itemVerticalAlignment = Alignment.CenterVertically) {
                                Text(range.label(zone), fontWeight = FontWeight.SemiBold,
                                    color = if (selected) Cyan else White, fontSize = 20.sp)
                                if (i == 0) Text("   Best fit", fontSize = 12.sp, color = Mint)
                            }
                            Text(reason, color = Soft, fontSize = 13.sp)
                        }
                        if (selected) Icon(Icons.Default.CheckCircle, "Selected", Modifier.size(21.dp), tint = Cyan)
                        else Box(Modifier.size(19.dp).border(1.dp, Soft.copy(alpha = .5f), RoundedCornerShape(10.dp)))
                    }
                }
            }
            Row(Modifier.padding(14.dp), verticalAlignment = Alignment.CenterVertically) {
                Icon(Icons.Default.Lock, null, Modifier.size(14.dp), tint = Soft)
                Text("  Calculated on this phone", color = Soft, fontSize = 12.sp)
            }
        }
        if (chosen != null) {
            Row(Modifier.fillMaxWidth().background(Color(0xff111417)).padding(16.dp),
                horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                FilledTonalButton(onClick = { context.copyTime(chosen.slot, zone) },
                    contentPadding = PaddingValues(horizontal = 9.dp), modifier = Modifier.weight(1f).heightIn(min = 48.dp)) {
                    Icon(androidx.compose.ui.res.painterResource(R.drawable.ic_copy), null, Modifier.size(17.dp))
                    Text("  Copy time", color = White)
                }
                if (!demo) Button(onClick = { context.draft(chosen.slot) }, contentPadding = PaddingValues(horizontal = 8.dp),
                    modifier = Modifier.weight(1.45f).heightIn(min = 48.dp)) {
                    Icon(Icons.Default.Add, null, Modifier.size(17.dp))
                    Text(" Draft in Calendar")
                }
            }
        }
    }
}

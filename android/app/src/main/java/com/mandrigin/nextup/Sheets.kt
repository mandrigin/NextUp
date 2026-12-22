package com.mandrigin.nextup

import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import android.widget.Toast
import androidx.compose.foundation.*
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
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
        HorizontalDivider()
        if (meeting.link != null) Action(Icons.Default.PlayArrow, "Join in Chrome", !demo) {
            context.join(meeting)
            close()
        }
        Action(Icons.Default.DateRange, if (meeting.invitation) "Respond in Calendar" else "Open in Calendar", !demo) {
            context.openEvent(meeting)
            close()
        }
        HorizontalDivider()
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
        HorizontalDivider()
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
        Text("NextUp 0.1.0   ·   Local time ${snapshot.zone.id}", color = Soft, fontSize = 13.sp)
    }
}

@Composable
private fun ChoiceRow(options: List<String>, index: Int, choose: (Int) -> Unit) {
    Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(6.dp)) {
        options.forEachIndexed { i, label ->
            val selected = index == i
            Surface(selected = selected, onClick = { choose(i) }, modifier = Modifier.weight(1f).heightIn(min = 48.dp),
                color = if (selected) Cyan.copy(alpha = .14f) else Ink, shape = RoundedCornerShape(14.dp),
                border = if (selected) BorderStroke(1.dp, Cyan) else null) {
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
fun Finder(snapshot: Snapshot, now: Long, initial: LocalDate, gap: Range?, demo: Boolean) {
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
    SheetContent("Find time") {
        Text(if (demo) "Sample week   ·   09:12" else "On this phone   ·   ${zone.id}", color = Soft, fontSize = 14.sp)
        Spacer(Modifier.height(13.dp))
        WeekStrip(dates, day) { day = it; within = null }
        Spacer(Modifier.height(16.dp))
        Label("LENGTH IN MINUTES")
        Spacer(Modifier.height(8.dp))
        ChoiceRow(durations.map(Int::toString), durations.indexOf(minutes)) { minutes = durations[it] }
        Spacer(Modifier.height(9.dp))
        val window = within
        if (window != null) Row(verticalAlignment = Alignment.CenterVertically) {
            Text("Between ${window.label(zone)}", Modifier.weight(1f), color = Mint)
            TextButton(onClick = { within = null }) { Text("Whole day") }
        } else ChoiceRow(Period.entries.map { it.label }, period.ordinal) { period = Period.entries[it] }
        Spacer(Modifier.height(20.dp))
        val hours = if (within == null) "   ·   %02d:00 – %02d:00".format(period.from, period.until) else ""
        Label(day.label(today).uppercase(Locale.ENGLISH) + hours, Cyan)
        Spacer(Modifier.height(9.dp))
        if (chosen == null) {
            Text("No ${minutes}-minute opening in this window.", Modifier.padding(vertical = 10.dp), fontSize = 17.sp)
            if (nextAvailable != null) Button(onClick = { day = nextAvailable; within = null },
                modifier = Modifier.fillMaxWidth().heightIn(min = 50.dp)) {
                Text("Try " + nextAvailable.format(DateTimeFormatter.ofPattern("EEE, d MMM", Locale.ENGLISH)))
            } else Text("Try a shorter call or another day.", color = Soft)
        } else {
            slots.forEachIndexed { i, option ->
                val selected = option == chosen
                val range = option.slot
                val buffer = minOf(range.start - option.window.start, option.window.end - range.end) / MINUTE
                val reason = when {
                    buffer >= 10 -> "10+ min clear on both sides"
                    buffer > 0 -> "${duration(buffer)} clear on both sides"
                    else -> "Fits the free window"
                }
                Surface(selected = selected, onClick = { picked = range }, modifier = Modifier.fillMaxWidth(),
                    shape = RoundedCornerShape(16.dp), color = if (selected) Color(0xFF203537) else Ink,
                    border = if (selected) BorderStroke(1.dp, Mint) else null) {
                    Row(Modifier.padding(horizontal = 14.dp, vertical = 9.dp), verticalAlignment = Alignment.CenterVertically) {
                        Column(Modifier.weight(1f)) {
                            Row(verticalAlignment = Alignment.CenterVertically) {
                                Text(range.label(zone), fontWeight = FontWeight.Bold, fontSize = 18.sp)
                                if (i == 0) {
                                    Spacer(Modifier.width(10.dp))
                                    Label("BEST FIT", Mint)
                                }
                            }
                            Text(reason, color = Soft, fontSize = 13.sp)
                        }
                        if (selected) Icon(Icons.Default.CheckCircle, "Selected", tint = Mint)
                    }
                }
                Spacer(Modifier.height(7.dp))
            }
            Row(Modifier.fillMaxWidth().padding(top = 8.dp), horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                OutlinedButton(onClick = { context.copyTime(chosen.slot, zone) },
                    modifier = Modifier.weight(1f).heightIn(min = 50.dp)) { Text("Copy time", color = White) }
                if (!demo) Button(onClick = { context.draft(chosen.slot) },
                    modifier = Modifier.weight(1.3f).heightIn(min = 50.dp)) { Text("Draft in Calendar") }
            }
        }
    }
}

package com.mandrigin.nextup

import androidx.compose.foundation.*
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.*
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowForward
import androidx.compose.material.icons.filled.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.*
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import kotlinx.coroutines.launch
import java.time.*
import java.time.format.DateTimeFormatter
import java.util.Locale

private sealed interface Sheet {
    class Actions(val meeting: Meeting) : Sheet
    class Find(val day: LocalDate, val gap: Range? = null) : Sheet
    data object Settings : Sheet
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun Home(modifier: Modifier, snapshot: Snapshot, now: Long, hidden: Set<String>, demo: Boolean,
         loading: Boolean, failed: Boolean, refresh: () -> Unit,
         widgetRequest: String?, consumeRequest: () -> Unit,
         updateHidden: (Set<String>) -> Unit, select: (Set<Long>) -> Unit) {
    var sheet by remember { mutableStateOf<Sheet?>(null) }
    val days = remember(snapshot, hidden, now) { agenda(snapshot, hidden, now) }
    val zone = snapshot.zone
    val dates = days.map { it.date }
    val today = dates.first()
    val spotlight = days.first().blocks.firstOrNull()?.cards?.firstOrNull()?.meeting
        ?.takeIf { it.start <= now + 240 * MINUTE }
    val featuredAlone = spotlight != null && days.first().blocks.first().cards.size == 1
    val list = rememberLazyListState()
    val scope = rememberCoroutineScope()
    val show: (Meeting) -> Unit = { sheet = Sheet.Actions(it) }
    val indexes = buildList<Int> {
        var index = 1 // hero
        days.forEachIndexed { i, day ->
            add(if (i == 0) 0 else index)
            index += 1 + day.blocks.size - if (i == 0 && featuredAlone) 1 else 0
        }
    }
    val active by remember(indexes) {
        derivedStateOf { indexes.indexOfLast { it <= list.firstVisibleItemIndex }.coerceAtLeast(0) }
    }
    val canSuggest = !failed && snapshot.enabled.isNotEmpty()
    LaunchedEffect(widgetRequest, snapshot.loadedAt, loading, failed) {
        if (widgetRequest != null && !demo && !loading) {
            sheet = if (widgetRequest == FIND_GAP && canSuggest) {
                val gap = glance(snapshot, hidden, now).gap
                Sheet.Find(gap?.start?.day(zone) ?: today, gap)
            } else null
            if (sheet == null) list.scrollToItem(0)
            consumeRequest()
        }
    }
    val find = sheet as? Sheet.Find
    if (find != null && canSuggest) {
        androidx.activity.compose.BackHandler { sheet = null }
        Finder(snapshot, now, find.day, find.gap, demo, modifier) { sheet = null }
        return
    }

    Column(modifier) {
        Row(Modifier.fillMaxWidth().padding(start = 18.dp, end = 5.dp).heightIn(min = 56.dp),
            verticalAlignment = Alignment.CenterVertically) {
            Brand()
            Spacer(Modifier.weight(1f))
            TextButton(onClick = refresh, enabled = !loading) {
                if (!demo) {
                    Icon(Icons.Default.Refresh, null, Modifier.size(16.dp), tint = Soft)
                    Spacer(Modifier.width(5.dp))
                }
                Text(if (demo) "Exit sample" else if (loading) "Updating" else "Updated ${snapshot.loadedAt.time(zone)}",
                    fontSize = 12.sp, color = if (demo) Cyan else Soft)
            }
            IconButton(onClick = { sheet = Sheet.Settings }) {
                Icon(Icons.Default.Settings, "Settings", Modifier.size(22.dp))
            }
        }
        Box(Modifier.padding(horizontal = 10.dp)) {
            WeekStrip(dates, dates[active]) { day ->
                scope.launch { list.scrollToItem(indexes[dates.indexOf(day)]) }
            }
        }
        Spacer(Modifier.height(8.dp))
        if (failed) Text("Couldn’t refresh. Showing the last calendar read. Tap Updated to retry.",
            Modifier.padding(horizontal = 18.dp, vertical = 6.dp), color = Gold, fontSize = 14.sp)
        Box(Modifier.weight(1f)) {
            LazyColumn(state = list, modifier = Modifier.fillMaxSize(), contentPadding = PaddingValues(horizontal = 18.dp)) {
                item(key = "spotlight") {
                    Spacer(Modifier.height(5.dp))
                    if (spotlight != null) Spotlight(spotlight, now, zone, show)
                    else if (snapshot.enabled.isEmpty()) {
                        Text("No calendars selected", fontSize = 20.sp, fontWeight = FontWeight.Bold)
                        TextButton(onClick = { sheet = Sheet.Settings }) { Text("Choose calendars") }
                    } else {
                        Row(Modifier.fillMaxWidth().background(Panel, RoundedCornerShape(18.dp)).padding(18.dp),
                            verticalAlignment = Alignment.CenterVertically) {
                            Icon(Icons.Default.CheckCircle, null, tint = Mint)
                            Spacer(Modifier.width(12.dp))
                            Column {
                                Text("No calls coming up", fontWeight = FontWeight.SemiBold)
                                val next = days.firstOrNull { it.count > 0 }
                                Text(if (next == null) "No visible calls this week" else
                                    "Next · ${next.date.label(today)} at ${next.blocks.first().start.time(zone)}",
                                    color = Soft, fontSize = 14.sp)
                            }
                        }
                    }
                }
                days.forEachIndexed { i, day ->
                    item(key = day.date.toString()) {
                        if (i != 0 || spotlight == null) Row(Modifier.fillMaxWidth().padding(top = 21.dp, bottom = 10.dp),
                            verticalAlignment = Alignment.CenterVertically) {
                            Text(day.date.label(today), fontWeight = FontWeight.Bold, fontSize = 22.sp,
                                letterSpacing = (-.5).sp, modifier = Modifier.padding(end = 10.dp))
                            Text(day.date.format(DateTimeFormatter.ofPattern("EEE, d MMM", Locale.ENGLISH)),
                                color = Soft, fontSize = 14.sp)
                        }
                        if (day.blocks.isEmpty() || (i == 0 && featuredAlone && day.blocks.size == 1)) {
                            Text(if (day.count == 0) "No visible calls" else "No more calls today",
                                Modifier.padding(bottom = 14.dp), fontSize = 15.sp, color = Soft)
                        }
                    }
                    day.blocks.forEachIndexed row@ { j, block ->
                        if (i == 0 && j == 0 && featuredAlone) return@row
                        item(key = "${day.date}-${block.start}") {
                            day.blocks.getOrNull(j - 1)?.let { previous ->
                                if (previous.end == block.start) {
                                    Text("ϟ   Back-to-back", Modifier.padding(start = 59.dp, top = 4.dp, bottom = 4.dp), color = Gold, fontSize = 13.sp)
                                } else {
                                    val gap = Range(previous.end, block.start)
                                    val open = freeRanges(gap, snapshot.meetings)
                                    if (canSuggest && open.isNotEmpty()) {
                                        open.forEach { valid ->
                                            BreakRow(valid, zone) { sheet = Sheet.Find(day.date, valid) }
                                        }
                                    } else Spacer(Modifier.height(12.dp))
                                }
                            }
                            if (block.cards.size > 1) Overlap(block, zone, show)
                            else AgendaRow(block.cards.first(), zone, show)
                        }
                    }
                }
                item { Spacer(Modifier.fillParentMaxHeight(.95f)) }
            }
        }
        if (canSuggest) {
            val currentDay = dates[active]
            val suggestion = remember(snapshot, now, currentDay) {
                dates.dropWhile { it < currentDay }.firstNotNullOfOrNull { day ->
                    suggest(snapshot, day, 20, Period.DAY, now).firstOrNull()
                }
            }
            Row(Modifier.fillMaxWidth().background(Color(0xff111417)).padding(horizontal = 17.dp, vertical = 10.dp),
                verticalAlignment = Alignment.CenterVertically) {
                val proposedDay = suggestion?.slot?.start?.day(zone)
                val open = { sheet = Sheet.Find(proposedDay ?: currentDay) }
                Column(Modifier.weight(1f).clickable(onClick = open)
                    .heightIn(min = 48.dp), verticalArrangement = Arrangement.Center) {
                    if (proposedDay != null) {
                        Row(verticalAlignment = Alignment.CenterVertically) {
                            Text("✦ ", color = Cyan, fontSize = 14.sp)
                            Text(if (proposedDay == currentDay) "20 min suggestion" else
                                "20 min · ${proposedDay.label(today)}", fontSize = 12.sp, color = Soft)
                        }
                        Text(suggestion.slot.label(zone), fontSize = 16.sp, fontWeight = FontWeight.SemiBold)
                    } else Text("No 20 min opening", color = Soft, fontSize = 14.sp)
                }
                Button(onClick = open, contentPadding = PaddingValues(horizontal = 18.dp),
                    modifier = Modifier.heightIn(min = 48.dp)) {
                    Text("Find time", fontSize = 15.sp, fontWeight = FontWeight.Bold)
                    Spacer(Modifier.width(10.dp))
                    Icon(Icons.AutoMirrored.Filled.ArrowForward, null, Modifier.size(18.dp))
                }
            }
        }
    }

    sheet?.let { current ->
        val close = { sheet = null }
        ModalBottomSheet(onDismissRequest = close, sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true),
            containerColor = Panel) {
            when (current) {
                is Sheet.Actions -> ActionSheet(current.meeting, zone, demo, close) {
                    updateHidden(hidden + current.meeting.title.titleKey())
                    close()
                }
                is Sheet.Find -> Text("Refresh your calendars before finding time.", Modifier.padding(24.dp))
                Sheet.Settings -> SettingsSheet(snapshot, hidden, demo, updateHidden, select, close)
            }
        }
    }
}

@Composable
private fun Spotlight(meeting: Meeting, now: Long, zone: ZoneId, show: (Meeting) -> Unit) {
    val live = meeting.start <= now
    val color = if (live) Mint else if (meeting.tentative || meeting.needsReply) Color(0xFFFFAADB) else Cyan
    Column(Modifier.fillMaxWidth().padding(top = 12.dp, bottom = 4.dp)) {
        Countdown(if (live) "LIVE  ·  TIME LEFT" else "UP NEXT IN",
            ((if (live) meeting.end else meeting.start) - now + MINUTE - 1) / MINUTE, color)
        Spacer(Modifier.height(12.dp))
        Row(verticalAlignment = Alignment.CenterVertically) {
            Column(Modifier.weight(1f)) {
                Text(meeting.title, fontSize = 26.sp, lineHeight = 32.sp, letterSpacing = (-.8).sp,
                    fontWeight = FontWeight.SemiBold, maxLines = 2, overflow = TextOverflow.Ellipsis)
                Row(verticalAlignment = Alignment.CenterVertically, modifier = Modifier.padding(top = 3.dp)) {
                    Text(Range(meeting.start, meeting.end).label(zone), fontSize = 14.sp, color = Soft)
                    Spacer(Modifier.width(12.dp))
                    CalendarDot(meeting)
                    Text(meeting.status(), color = Soft, fontSize = 14.sp, maxLines = 1, overflow = TextOverflow.Ellipsis)
                }
            }
            More(meeting) { show(meeting) }
        }
    }
}

@Composable
private fun CalendarDot(meeting: Meeting) {
    Box(Modifier.size(6.dp).background(meeting.source.tint, CircleShape))
    Spacer(Modifier.width(6.dp))
}

private fun Meeting.status() = if (needsReply) "Awaiting reply" else if (tentative) "Maybe" else source.name

@Composable
private fun BreakRow(gap: Range, zone: ZoneId, open: () -> Unit) {
    val rows = gap.gapRows
    Row(Modifier.fillMaxWidth().clickable(onClick = open).heightIn(min = gap.gapHeight.dp),
        verticalAlignment = Alignment.CenterVertically) {
        Canvas(Modifier.width(59.dp).height((rows * 5).dp)) {
            for (y in 0 until rows) {
                val strength = .28f + .64f * kotlin.math.sin((y + .5f) * Math.PI.toFloat() / rows)
                for (x in 0..2) drawCircle(Mint.copy(alpha = strength), 1.4.dp.toPx(),
                    Offset((13 + x*5).dp.toPx(), (2.5f + y*5).dp.toPx()))
            }
        }
        Column {
            Text("${duration(gap.minutes)} free  ›", color = Mint,
                fontSize = if (gap.minutes >= 120) 15.sp else 13.sp, fontWeight = FontWeight.SemiBold)
            if (gap.minutes >= 45) Text(gap.label(zone), fontSize = 12.sp, color = Soft)
        }
    }
}

@Composable
private fun AgendaRow(card: Card, zone: ZoneId, show: (Meeting) -> Unit) {
    val m = card.meeting
    Row(Modifier.fillMaxWidth().heightIn(min = 53.dp), verticalAlignment = Alignment.CenterVertically) {
        Text(card.range.start.time(zone), Modifier.widthIn(min = 59.dp).align(Alignment.Top).padding(top = 8.dp),
            color = Soft, fontSize = 13.sp)
        Column(Modifier.weight(1f)) {
            Text(m.title, fontSize = 17.sp, lineHeight = 21.sp, fontWeight = FontWeight.SemiBold,
                maxLines = 2, overflow = TextOverflow.Ellipsis)
            Row(verticalAlignment = Alignment.CenterVertically) {
                CalendarDot(m)
                Text("${m.status()} · ${duration(card.range.minutes)}", fontSize = 13.sp,
                    color = Soft, maxLines = 1, overflow = TextOverflow.Ellipsis)
            }
        }
        More(m) { show(m) }
    }
}

@Composable
private fun Overlap(block: Block, zone: ZoneId, show: (Meeting) -> Unit) {
    val scale = LocalDensity.current.fontScale.coerceAtLeast(1f)
    val positions = remember(block, scale) { block.axis(40f + 52f * scale) }
    val height = positions.getValue(block.end).dp
    val minutes = block.conflicts.sumOf { it.minutes }
    val secondStart = block.cards.first { it.column == 1 }.range.start
    val space = positions.getValue(secondStart).dp
    BoxWithConstraints(Modifier.fillMaxWidth()) {
        val rail = (59 * scale).dp
        val lane = maxOf((maxWidth - rail) / block.columns, (126 * scale).dp)
        val inline = space >= 40.dp && block.columns == 2 && maxWidth >= rail + lane * 2 && scale <= 1.15f
        val offset = if (inline) 0.dp else (34 * scale).dp
        val label = "${duration(minutes)} overlap"
        if (!inline) Text("⧉  $label", color = Coral, fontSize = 13.sp, fontWeight = FontWeight.Medium)
        Box(Modifier.padding(top = offset).fillMaxWidth().height(height + 20.dp)) {
            if (inline) Box(Modifier.offset(x = rail + lane, y = 8.dp).size(lane, space),
                contentAlignment = Alignment.Center) {
                Text("⧉  $label", color = Coral, fontSize = 12.sp, fontWeight = FontWeight.Medium)
            }
            Canvas(Modifier.matchParentSize().padding(top = 9.dp)) {
                for (conflict in block.conflicts) {
                    val x = rail.toPx() - 11.dp.toPx()
                    drawLine(Coral, Offset(x, positions.getValue(conflict.start).dp.toPx()),
                        Offset(x, positions.getValue(conflict.end).dp.toPx()), 3.dp.toPx(), StrokeCap.Round)
                }
            }
            var last = -100f
            for ((time, y) in positions) {
                if (y - last >= 18 * scale) {
                    Text(time.time(zone), Modifier.offset(y = y.dp), fontSize = 12.sp, color = Soft, lineHeight = 17.sp)
                    last = y
                }
            }
            Box(Modifier.padding(start = rail, top = 9.dp).horizontalScroll(rememberScrollState())) {
                Box(Modifier.width(lane * block.columns).height(height)) {
                    for (card in block.cards) {
                        val m = card.meeting
                        val tint = m.source.tint
                        val y = positions.getValue(card.range.start)
                        val h = positions.getValue(card.range.end) - y
                        Box(Modifier.offset(x = lane * card.column, y = y.dp)
                            .size(lane * card.span, h.dp).padding(end = 5.dp, bottom = 3.dp)
                            .clip(RoundedCornerShape(14.dp)).background(tint.copy(alpha = .16f).compositeOver(Ink))
                            .clickable(onClickLabel = "Meeting options") { show(m) }) {
                            val text = lerp(tint, White, .37f)
                            Icon(Icons.Default.MoreVert, null,
                                Modifier.align(Alignment.TopEnd).padding(top = 10.dp, end = 4.dp).size(18.dp), tint = text)
                            Text(m.title, Modifier.padding(top = 11.dp, start = 11.dp, end = 20.dp),
                                color = text, fontSize = 16.sp, lineHeight = 19.sp, fontWeight = FontWeight.SemiBold,
                                maxLines = 2, overflow = TextOverflow.Ellipsis)
                            Text(card.range.label(zone), Modifier.align(Alignment.BottomStart).padding(start = 11.dp, bottom = 10.dp),
                                color = text, fontSize = 12.sp, maxLines = 1, lineHeight = 15.sp)
                        }
                    }
                }
            }
        }
    }
}

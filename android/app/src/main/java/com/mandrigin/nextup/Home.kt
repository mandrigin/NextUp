package com.mandrigin.nextup

import androidx.compose.foundation.*
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.*
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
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
            LazyColumn(state = list, modifier = Modifier.fillMaxSize(), contentPadding = PaddingValues(horizontal = 16.dp)) {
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
                        Row(Modifier.fillMaxWidth().padding(top = 21.dp, bottom = 10.dp),
                            verticalAlignment = Alignment.CenterVertically) {
                            Text(day.date.label(today), fontWeight = FontWeight.Bold, fontSize = 20.sp,
                                letterSpacing = (-.4).sp, modifier = Modifier.weight(1f))
                            Text(day.date.format(DateTimeFormatter.ofPattern("EEE, d MMM", Locale.ENGLISH)),
                                color = Soft, fontSize = 14.sp)
                        }
                        if (day.blocks.isEmpty() || (i == 0 && featuredAlone && day.blocks.size == 1)) {
                            Text(if (day.count == 0) "No visible calls" else "No more calls today",
                                Modifier.padding(bottom = 14.dp), fontSize = 15.sp, color = Soft)
                            HorizontalDivider()
                        }
                    }
                    day.blocks.forEachIndexed row@ { j, block ->
                        if (i == 0 && j == 0 && featuredAlone) return@row
                        item(key = "${day.date}-${block.start}") {
                            day.blocks.getOrNull(j - 1)?.let { previous ->
                                if (previous.end == block.start) {
                                    Separator("Back-to-back", Gold, null)
                                } else {
                                    val gap = Range(previous.end, block.start)
                                    val open = freeRanges(gap, snapshot.meetings)
                                    when {
                                        !canSuggest -> Spacer(Modifier.height(12.dp))
                                        open.size == 1 && open.first() == gap ->
                                            Separator("${duration(gap.minutes)} free", Mint) {
                                                sheet = Sheet.Find(day.date, gap)
                                            }
                                        open.isNotEmpty() -> Separator("Check openings", Mint) {
                                            sheet = Sheet.Find(day.date, gap)
                                        }
                                        else -> Spacer(Modifier.height(12.dp))
                                    }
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
            HorizontalDivider()
            Row(Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 9.dp),
                verticalAlignment = Alignment.CenterVertically) {
                val proposedDay = suggestion?.slot?.start?.day(zone)
                Column(Modifier.weight(1f).clickable { sheet = Sheet.Find(proposedDay ?: currentDay) }
                    .heightIn(min = 48.dp), verticalArrangement = Arrangement.Center) {
                    if (proposedDay != null) {
                        Label("20 MIN SUGGESTION", Mint)
                        Text("${proposedDay.label(today)} · ${suggestion.slot.start.time(zone)}",
                            fontSize = 16.sp, fontWeight = FontWeight.SemiBold)
                    } else {
                        Text("No 20 min opening", color = Soft, fontSize = 14.sp)
                    }
                }
                Button(onClick = { sheet = Sheet.Find(proposedDay ?: currentDay) },
                    contentPadding = PaddingValues(horizontal = 16.dp), modifier = Modifier.heightIn(min = 48.dp)) {
                    Icon(Icons.Default.Search, null, Modifier.size(20.dp))
                    Spacer(Modifier.width(6.dp))
                    Text("Find time", fontSize = 16.sp, fontWeight = FontWeight.Bold)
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
                is Sheet.Find -> if (canSuggest)
                    Finder(snapshot, now, current.day, current.gap, demo)
                else Text("Refresh your calendars before finding time.", Modifier.padding(24.dp))
                Sheet.Settings -> SettingsSheet(snapshot, hidden, demo, updateHidden, select, close)
            }
        }
    }
}

@Composable
private fun Spotlight(meeting: Meeting, now: Long, zone: ZoneId, show: (Meeting) -> Unit) {
    val live = meeting.start <= now
    val color = if (live) Mint else if (meeting.tentative || meeting.needsReply) Color(0xFFFFAADB) else Cyan
    HeroSurface(color) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Label(if (live) "LIVE  ·  TIME LEFT" else "UP NEXT IN", color)
            Spacer(Modifier.weight(1f))
            More(meeting) { show(meeting) }
        }
        MatrixClock(((if (live) meeting.end else meeting.start) - now + MINUTE - 1) / MINUTE, color)
        Spacer(Modifier.height(12.dp))
        Text(meeting.title, fontSize = 23.sp, lineHeight = 28.sp, letterSpacing = (-.5).sp,
            modifier = Modifier.padding(end = 12.dp), fontWeight = FontWeight.SemiBold,
            maxLines = 2, overflow = TextOverflow.Ellipsis)
        Spacer(Modifier.height(5.dp))
        Row(verticalAlignment = Alignment.CenterVertically) {
            Text(Range(meeting.start, meeting.end).label(zone), fontSize = 14.sp, color = White)
            Spacer(Modifier.width(12.dp))
            Box(Modifier.size(7.dp).background(meeting.source.tint, CircleShape))
            Spacer(Modifier.width(6.dp))
            Text(meeting.status(), color = Soft, fontSize = 14.sp, maxLines = 1, overflow = TextOverflow.Ellipsis)
        }
    }
}

private fun Meeting.status() = if (needsReply) "Awaiting reply" else if (tentative) "Maybe" else source.name

@Composable
private fun Separator(label: String, color: Color, tap: (() -> Unit)?) {
    Row(Modifier.fillMaxWidth().heightIn(min = if (tap == null) 36.dp else 48.dp)
        .then(if (tap == null) Modifier else Modifier.clickable(onClick = tap)),
        verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(9.dp)) {
        HorizontalDivider(Modifier.width(38.dp))
        Icon(if (tap == null) Icons.Default.PlayArrow else Icons.Default.AddCircle, null, Modifier.size(16.dp), tint = color)
        Text(label, color = color, fontSize = 14.sp, fontWeight = FontWeight.Medium)
        HorizontalDivider(Modifier.weight(1f))
    }
}

@Composable
private fun AgendaRow(card: Card, zone: ZoneId, show: (Meeting) -> Unit) {
    val m = card.meeting
    Row(Modifier.fillMaxWidth().heightIn(min = 66.dp), verticalAlignment = Alignment.CenterVertically) {
        Column(Modifier.widthIn(min = 55.dp)) {
            Text(card.range.start.time(zone), fontSize = 15.sp, fontWeight = FontWeight.SemiBold)
            Text(card.range.end.time(zone), fontSize = 14.sp, color = Soft)
        }
        Box(Modifier.width(4.dp).height(40.dp).background(m.source.tint, CircleShape))
        Column(Modifier.padding(start = 12.dp).weight(1f)) {
            Text(m.title, fontSize = 17.sp, lineHeight = 21.sp, fontWeight = FontWeight.SemiBold,
                maxLines = 2, overflow = TextOverflow.Ellipsis)
            Text(m.status(), fontSize = 14.sp, color = Soft, maxLines = 1, overflow = TextOverflow.Ellipsis)
        }
        More(m) { show(m) }
    }
}

@Composable
private fun Overlap(block: Block, zone: ZoneId, show: (Meeting) -> Unit) {
    val scale = LocalDensity.current.fontScale.coerceAtLeast(1f)
    val positions = remember(block, scale) { block.axis(60f + 52f * scale) }
    val height = positions.getValue(block.end).dp
    val minutes = block.conflicts.sumOf { it.minutes }
    Row(Modifier.fillMaxWidth().padding(top = 5.dp, bottom = 12.dp), verticalAlignment = Alignment.CenterVertically) {
        Box(Modifier.size(8.dp).background(Coral, CircleShape))
        Spacer(Modifier.width(8.dp))
        Text("${duration(minutes)} overlap", fontSize = 14.sp, color = Coral, fontWeight = FontWeight.SemiBold)
        Spacer(Modifier.weight(1f))
        if (block.columns > 2) Text("${block.columns} columns", color = Soft, fontSize = 12.sp)
    }
    BoxWithConstraints(Modifier.fillMaxWidth().height(height + 22.dp)) {
        val rail = (52 * scale).dp
        val lane = maxOf((maxWidth - rail) / block.columns, (126 * scale).dp)
        Canvas(Modifier.matchParentSize().padding(top = 9.dp)) {
            for ((_, y) in positions) drawLine(Hairline, Offset(rail.toPx(), y.dp.toPx()),
                Offset(size.width, y.dp.toPx()), 1.dp.toPx())
            for (conflict in block.conflicts) {
                val x = rail.toPx() - 6.dp.toPx()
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
                        .size(lane * card.span, h.dp).padding(end = 4.dp, bottom = 3.dp)
                        .clip(RoundedCornerShape(13.dp)).background(tint.copy(alpha = .17f).compositeOver(Ink))
                        .clickable(onClickLabel = "Meeting options") { show(m) }) {
                        Box(Modifier.fillMaxHeight().width(3.dp).background(tint))
                        Row(Modifier.fillMaxWidth().padding(start = 10.dp), verticalAlignment = Alignment.CenterVertically) {
                            Text(card.range.start.time(zone), Modifier.weight(1f), color = tint,
                                fontSize = 13.sp, fontWeight = FontWeight.Bold)
                            More(m) { show(m) }
                        }
                        Column(Modifier.padding(top = 44.dp, start = 10.dp, end = 6.dp)) {
                            Text(m.title, color = White, fontSize = 15.sp, lineHeight = 18.sp,
                                fontWeight = FontWeight.SemiBold, maxLines = 2, overflow = TextOverflow.Ellipsis)
                            Text("to ${card.range.end.time(zone)}", fontSize = 12.sp, color = tint, lineHeight = 18.sp)
                        }
                    }
                }
            }
        }
    }
}

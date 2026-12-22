package com.mandrigin.nextup

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.MoreVert
import androidx.compose.material3.*
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.*
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.semantics.*
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import java.time.LocalDate
import java.time.format.DateTimeFormatter
import java.util.Locale
import kotlin.math.min

val Ink = Color(0xFF090D10)
val Panel = Color(0xFF161D22)
val White = Color(0xFFF3F7FA)
val Soft = Color(0xFFA3B0BA)
val Cyan = Color(0xFF55ECFF)
val Mint = Color(0xFF72EDC1)
val Coral = Color(0xFFFF908C)
val Gold = Color(0xFFFFCA7A)
val Hairline = Color(0xFF253139)
val nextUpColors = darkColorScheme(primary = Cyan, onPrimary = Ink, background = Ink,
    surface = Panel, surfaceContainerLow = Panel, onSurface = White, onSurfaceVariant = Soft,
    outlineVariant = Hairline, secondaryContainer = Color(0xFF22404A), onSecondaryContainer = Cyan)
val Source.tint: Color get() {
    val raw = Color(color).copy(alpha = 1f)
    return if (color == 0) Cyan else lerp(raw, White, if (raw.luminance() < 0.25f) 0.52f else 0.12f)
}

@Composable
fun Brand() {
    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(9.dp)) {
        Canvas(Modifier.size(24.dp)) {
            val w = size.width
            val stroke = w * 0.1f
            drawArc(Cyan, 0f, 270f, false, Offset(stroke / 2, stroke / 2),
                size * 0.9f, style = Stroke(stroke, cap = StrokeCap.Round))
            fun line(x: Float, y: Float, x2: Float, y2: Float) =
                drawLine(Cyan, Offset(w*x, w*y), Offset(w*x2, w*y2), stroke, StrokeCap.Round)
            line(.5f,.28f,.5f,.51f)
            line(.5f,.51f,.68f,.61f)
            line(.72f,.06f,.94f,.06f)
            line(.94f,.06f,.94f,.28f)
            line(.94f,.06f,.71f,.29f)
        }
        Text("NextUp", fontWeight = FontWeight.Bold, fontSize = 23.sp, letterSpacing = (-.8).sp)
    }
}

@Composable
fun Label(text: String, color: Color = Soft) {
    Text(text, color = color, fontSize = 11.sp, fontWeight = FontWeight.Bold, letterSpacing = 1.4.sp)
}

@Composable
fun More(meeting: Meeting, action: () -> Unit) {
    IconButton(onClick = action, modifier = Modifier.size(48.dp)) {
        Icon(Icons.Default.MoreVert, "More options for ${meeting.title}", tint = White)
    }
}

@Composable
fun WeekStrip(dates: List<LocalDate>, selected: LocalDate, change: (LocalDate) -> Unit) {
    Row(Modifier.fillMaxWidth()) {
        for (day in dates) {
            val chosen = day == selected
            val today = day == dates.first()
            val color = if (chosen) Ink else if (today) Cyan else White
            Box(Modifier.weight(1f).heightIn(min = 60.dp).clip(RoundedCornerShape(17.dp))
                .clickable { change(day) }.semantics(mergeDescendants = true) {
                    this.selected = chosen
                    contentDescription = day.format(DateTimeFormatter.ofPattern("EEEE, d MMMM", Locale.ENGLISH))
                }, contentAlignment = Alignment.Center) {
                Column(Modifier.fillMaxWidth(.90f).clip(RoundedCornerShape(15.dp))
                    .background(if (chosen) Cyan else Color.Transparent).padding(vertical = 7.dp),
                    horizontalAlignment = Alignment.CenterHorizontally) {
                    Text(day.format(DateTimeFormatter.ofPattern("EEE", Locale.ENGLISH)),
                        color = if (chosen) Ink else Soft, fontSize = 12.sp, lineHeight = 16.sp, maxLines = 1)
                    Text(day.dayOfMonth.toString(), color = color, fontSize = 19.sp, lineHeight = 24.sp,
                        fontWeight = FontWeight.SemiBold)
                }
            }
        }
    }
}

private val digits = listOf(
    listOf(14,17,17,17,17,17,14), listOf(4,12,4,4,4,4,14),
    listOf(14,17,1,2,4,8,31), listOf(30,1,1,14,1,1,30),
    listOf(2,6,10,18,31,2,2), listOf(31,16,16,30,1,1,30),
    listOf(14,16,16,30,17,17,14), listOf(31,1,2,4,8,8,8),
    listOf(14,17,17,14,17,17,14), listOf(14,17,17,15,1,1,14)
)

@Composable
fun MatrixClock(minutes: Long, color: Color) {
    val value = if (minutes < 60) minutes.toString() else "%d:%02d".format(Locale.ROOT, minutes / 60, minutes % 60)
    val width = value.sumOf { if (it == ':') 2L else 6L }.toFloat() - 1
    Row(Modifier.clearAndSetSemantics { contentDescription = duration(minutes) },
        verticalAlignment = Alignment.Bottom) {
        Canvas(Modifier.width((width * 9).dp).height(63.dp)) {
            val step = min(size.width / width, size.height / 7)
            var x = 0
            value.forEach { ch ->
                val colon = ch == ':'
                val columns = if (colon) 1 else 5
                for (i in 0..6) for (j in 0 until columns) {
                    val lit = if (colon) i == 2 || i == 4 else digits[ch.digitToInt()][i] and (16 shr j) != 0
                    val position = Offset((x + j + .5f) * step, (i + .5f) * step)
                    if (lit) drawCircle(color.copy(alpha = .09f), step * .70f, position)
                    drawCircle(if (lit) color else color.copy(alpha = .07f), step * .402f, position)
                }
                x += columns + 1
            }
        }
        if (minutes < 60) {
            Spacer(Modifier.width(10.dp))
            Text("MIN", fontSize = 16.sp, fontWeight = FontWeight.Bold, color = color, letterSpacing = 1.sp)
        }
    }
}

@Composable
fun HeroSurface(color: Color, content: @Composable ColumnScope.() -> Unit) {
    val shape = RoundedCornerShape(24.dp)
    Column(Modifier.fillMaxWidth().clip(shape).background(Brush.linearGradient(listOf(
        color.copy(alpha = .14f).compositeOver(Ink), Color(0xFF101619))))
        .border(1.dp, color.copy(alpha = .18f), shape).padding(start = 19.dp, top = 7.dp, end = 5.dp, bottom = 17.dp),
        content = content)
}

@Composable
fun Welcome(modifier: Modifier, settings: Boolean, onConnect: () -> Unit, onDemo: () -> Unit) {
    Column(modifier.verticalScroll(rememberScrollState()).padding(22.dp)) {
        Brand()
        Spacer(Modifier.height(48.dp))
        HeroSurface(Cyan) {
            Spacer(Modifier.height(12.dp))
            Label("SAMPLE  /  UP NEXT IN", Cyan)
            Spacer(Modifier.height(16.dp))
            MatrixClock(18, Cyan)
            Spacer(Modifier.height(16.dp))
            Text("Design standup", fontWeight = FontWeight.SemiBold, fontSize = 22.sp)
            Text("09:30 – 10:00   ·   Studio", color = Soft, fontSize = 15.sp)
        }
        Spacer(Modifier.height(32.dp))
        Text("Your next seven days", fontSize = 27.sp, lineHeight = 32.sp, fontWeight = FontWeight.Bold,
            letterSpacing = (-.7).sp)
        Spacer(Modifier.height(12.dp))
        Text("See what’s next, spot overlaps and find a good time for a call.", color = White, lineHeight = 23.sp)
        Spacer(Modifier.height(14.dp))
        Text("NextUp reads calendars synced to this phone. Suggestions run entirely on your device. You choose what to open or save in Calendar.",
            color = Soft, fontSize = 15.sp, lineHeight = 22.sp)
        Spacer(Modifier.weight(1f))
        Spacer(Modifier.height(28.dp))
        Button(onClick = onConnect, modifier = Modifier.fillMaxWidth().heightIn(min = 54.dp)) {
            Text(if (settings) "Open calendar permission settings" else "Connect phone calendars",
                fontSize = 16.sp, fontWeight = FontWeight.Bold)
        }
        TextButton(onClick = onDemo, modifier = Modifier.fillMaxWidth().heightIn(min = 52.dp)) {
            Text("Explore a sample week", color = White, fontSize = 15.sp)
        }
    }
}

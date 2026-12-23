package com.mandrigin.nextup

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.ui.graphics.drawscope.drawIntoCanvas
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
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import java.time.LocalDate
import java.time.format.DateTimeFormatter
import java.util.Locale

val Ink = Color(0xFF0B0D0F)
val Panel = Color(0xFF161D22)
val White = Color(0xFFF3F7FA)
val Soft = Color(0xFFA3B0BA)
val Cyan = Color(0xFF62F1FF)
val Mint = Color(0xFF83DFBE)
val Coral = Color(0xFFFF998B)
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
                Column(horizontalAlignment = Alignment.CenterHorizontally) {
                    Text(day.format(DateTimeFormatter.ofPattern("EEE", Locale.ENGLISH)),
                        color = if (chosen) Cyan else Soft, fontSize = 12.sp, lineHeight = 16.sp, maxLines = 1)
                    Spacer(Modifier.height(4.dp))
                    Box(Modifier.sizeIn(minWidth = 34.dp, minHeight = 34.dp)
                        .background(if (chosen) Cyan else Color.Transparent, CircleShape), contentAlignment = Alignment.Center) {
                        Text(day.dayOfMonth.toString(), color = color, fontSize = 17.sp, lineHeight = 20.sp,
                            fontWeight = if (chosen) FontWeight.Bold else FontWeight.Medium)
                    }
                }
            }
        }
    }
}

@Composable
fun MatrixClock(minutes: Long, color: Color) {
    val value = if (minutes < 60) minutes.toString() else "%d:%02d".format(Locale.ROOT, minutes / 60, minutes % 60)
    Row(Modifier.clearAndSetSemantics { contentDescription = duration(minutes) },
        verticalAlignment = Alignment.Bottom) {
        androidx.compose.foundation.text.BasicText(value, style = androidx.compose.ui.text.TextStyle(fontFamily = androidx.compose.ui.text.font.FontFamily(androidx.compose.ui.text.font.Font(R.font.matrix)),
            fontSize = 104.sp, lineHeight = 104.sp, color = color, letterSpacing = 0.sp),
            maxLines = 1, autoSize = androidx.compose.foundation.text.TextAutoSize.StepBased(30.sp,104.sp,2.sp))
        if (minutes < 60) {
            Text("min", fontSize = 32.sp, lineHeight = 37.sp, fontWeight = FontWeight.Medium,
                color = color, letterSpacing = (-1).sp, modifier = Modifier.padding(bottom = 2.dp))
        }
    }
}

@Composable
fun Countdown(label: String, minutes: Long, color: Color) {
    Box(Modifier.fillMaxWidth()) {
        Canvas(Modifier.matchParentSize()) {
            drawIntoCanvas { drawWave(it.nativeCanvas, size.width, size.height, color.toArgb()) }
        }
        Column {
            Text(label, color = color, fontWeight = FontWeight.Bold, fontSize = 14.sp,
                lineHeight = 17.sp, letterSpacing = 1.8.sp)
            Spacer(Modifier.height(8.dp))
            MatrixClock(minutes, color)
        }
    }
}

@Composable
fun Welcome(modifier: Modifier, settings: Boolean, onConnect: () -> Unit, onDemo: () -> Unit) {
    Column(modifier.verticalScroll(rememberScrollState()).padding(22.dp)) {
        Brand()
        Spacer(Modifier.height(48.dp))
        Column {
            Countdown("SAMPLE  /  UP NEXT IN", 18, Cyan)
            Spacer(Modifier.height(12.dp))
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

package com.mandrigin.nextup

import android.app.AlarmManager
import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.os.SystemClock
import android.view.View
import android.widget.RemoteViews
import android.widget.Toast
import androidx.core.content.edit
import androidx.core.graphics.createBitmap
import java.time.ZoneId
import java.util.concurrent.Executors
import kotlin.math.min

private const val UPDATE = "com.mandrigin.nextup.UPDATE"
private const val PRIVACY = "com.mandrigin.nextup.PRIVACY"
private const val FLAGS = PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT

/** The launcher runs the Chronometer. This receiver only rebuilds the scene for calendar
 * changes, time boundaries, periodic refreshes and explicit user actions. */
class NextWidget : AppWidgetProvider() {
    companion object {
        private val worker = Executors.newSingleThreadExecutor()

        fun pin(context: Context) {
            val manager = AppWidgetManager.getInstance(context)
            val shown = manager.isRequestPinAppWidgetSupported &&
                manager.requestPinAppWidget(ComponentName(context, NextWidget::class.java), null, null)
            if (!shown) Toast.makeText(context, "Long press your home screen, then choose Widgets → NextUp.",
                Toast.LENGTH_LONG).show()
        }

        fun requestUpdate(context: Context) {
            val manager = AppWidgetManager.getInstance(context)
            if (manager.getAppWidgetIds(ComponentName(context, NextWidget::class.java)).isNotEmpty())
                context.sendBroadcast(Intent(context, NextWidget::class.java).setAction(UPDATE))
        }
    }

    override fun onReceive(context: Context, intent: Intent) {
        when (intent.action) {
            UPDATE, PRIVACY, AppWidgetManager.ACTION_APPWIDGET_UPDATE,
            AppWidgetManager.ACTION_APPWIDGET_ENABLED, AppWidgetManager.ACTION_APPWIDGET_DELETED,
            AppWidgetManager.ACTION_APPWIDGET_DISABLED, AppWidgetManager.ACTION_APPWIDGET_OPTIONS_CHANGED,
            AppWidgetManager.ACTION_APPWIDGET_RESTORED, Intent.ACTION_TIME_CHANGED, Intent.ACTION_TIMEZONE_CHANGED,
            Intent.ACTION_PROVIDER_CHANGED, Intent.ACTION_MY_PACKAGE_REPLACED -> Unit
            else -> return
        }
        val result = goAsync()
        worker.execute {
            try {
                update(context.applicationContext, intent)
            } finally {
                result.finish()
            }
        }
    }

    private fun update(ctx: Context, intent: Intent) {
        val manager = AppWidgetManager.getInstance(ctx)
        val ids = manager.getAppWidgetIds(ComponentName(ctx, NextWidget::class.java))
        val alarm = ctx.getSystemService(AlarmManager::class.java)
        val tick = PendingIntent.getBroadcast(ctx, 0, Intent(ctx, NextWidget::class.java).setAction(UPDATE), FLAGS)
        if (intent.action == AppWidgetManager.ACTION_APPWIDGET_DELETED) {
            intent.getIntArrayExtra(AppWidgetManager.EXTRA_APPWIDGET_IDS)?.forEach { id ->
                ctx.prefs.edit { remove("showTitle.$id") }
            }
        }
        if (ids.isEmpty()) {
            alarm.cancel(tick)
            return
        }
        if (intent.action == PRIVACY) {
            val id = intent.getIntExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, -1)
            val key = "showTitle.$id"
            if (id in ids) ctx.prefs.edit { putBoolean(key, !ctx.prefs.getBoolean(key, false)) }
        }

        val snapshot = if (!ctx.hasCalendar()) null else try {
            ctx.readPhoneCalendar()
        } catch (_: RuntimeException) { null }
        val now = System.currentTimeMillis()
        val hidden = ctx.prefs.getStringSet("hidden", emptySet()).orEmpty()
        val state = snapshot?.let { glance(it, hidden, now) }
        val zone = snapshot?.zone ?: ZoneId.systemDefault()
        val meeting = state?.meeting
        val live = state?.live == true
        val target = if (live) meeting?.end else meeting?.start
        val countdown = target != null && target - now <= 24 * 60 * MINUTE
        val accent = when {
            live -> 0xff83dfbe.toInt()
            meeting?.tentative == true || meeting?.needsReply == true -> 0xffffaadb.toInt()
            else -> 0xff62f1ff.toInt()
        }
        val w = createBitmap(780, 315)
        drawWave(Canvas(w), 780f, 315f, accent)
        val mask = clockMask()
        val bar = state?.let { timeline(it, now, zone) }
        fun launch(action: String) = PendingIntent.getActivity(ctx, 0, Intent(ctx, MainActivity::class.java)
            .setFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP)
            .setAction(action), FLAGS)
        for (id in ids) {
            val options = manager.getAppWidgetOptions(id)
            val height = if (ctx.resources.configuration.orientation == android.content.res.Configuration.ORIENTATION_LANDSCAPE)
                options.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_HEIGHT, 320)
            else options.getInt(AppWidgetManager.OPTION_APPWIDGET_MAX_HEIGHT, 320)
            val compact = height < 268 || (height < 325 && ctx.resources.configuration.fontScale > 1.25f)
            val show = ctx.prefs.getBoolean("showTitle.$id", false)
            val label = when {
                live -> "LIVE · TIME LEFT"
                meeting == null -> "NEXTUP"
                countdown -> "UP NEXT IN"
                else -> meeting.start.day(zone).label(now.day(zone)).uppercase()
            }
            val title = when {
                !ctx.hasCalendar() -> "Connect calendars"
                snapshot == null -> "Check calendars"
                snapshot.enabled.isEmpty() -> "Choose calendars"
                meeting == null -> "No upcoming calls"
                show -> meeting.title
                else -> "Busy"
            }
            val detail = if (meeting != null) {
                val date = meeting.start.day(zone)
                val day = if (date != now.day(zone) && countdown && !live) date.label(now.day(zone)) + " · " else ""
                day + Range(meeting.start, meeting.end).label(zone) + if (show) "  ·  ${meeting.source.name}" else ""
            } else if (snapshot != null && snapshot.enabled.isNotEmpty()) "Next seven days" else "Tap to open NextUp"
            val gap = state?.gap
            val note = when {
                gap != null -> "${duration(gap.minutes)} free after this call   ›"
                state?.adjacent == true -> "Back-to-back   ·   View agenda   ›"
                else -> "Find time   ›"
            }
            val views = RemoteViews(ctx.packageName, R.layout.nextup_widget)
            with(views) {
                fun visible(view: Int, yes: Boolean) = setViewVisibility(view, if (yes) View.VISIBLE else View.GONE)
                setOnClickPendingIntent(R.id.widget, launch(VIEW_AGENDA))
                setOnClickPendingIntent(R.id.gap, launch(if (state?.adjacent == true) VIEW_AGENDA else FIND_GAP))
                setOnClickPendingIntent(R.id.privacy, PendingIntent.getBroadcast(ctx, id,
                    Intent(ctx, NextWidget::class.java).setAction(PRIVACY)
                        .putExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, id), FLAGS))
                setContentDescription(R.id.privacy, if (show) "Hide meeting title" else "Show meeting title")
                setImageViewResource(R.id.privacy, if (show) R.drawable.ic_visible else R.drawable.ic_private)
                setImageViewBitmap(R.id.wave, w)
                setImageViewBitmap(R.id.matrix_mask, mask)
                visible(R.id.timer, countdown)
                visible(R.id.fallback, !countdown)
                visible(R.id.timeline, !compact && bar != null)
                visible(R.id.gap, snapshot?.enabled?.isNotEmpty() == true && height >= 220)
                visible(R.id.metadata, height >= 190)
                setTextViewText(R.id.clock_label, label)
                setTextColor(R.id.clock_label, accent)
                setTextColor(R.id.timer, accent)
                setChronometerCountDown(R.id.timer, true)
                setChronometer(R.id.timer, SystemClock.elapsedRealtime() + ((target ?: now) - System.currentTimeMillis()),
                    null, countdown)
                setTextViewText(R.id.fallback, if (countdown) "" else meeting?.start?.time(zone) ?: "--")
                setTextViewText(R.id.headline, title)
                setTextViewText(R.id.metadata, detail)
                setTextViewText(R.id.gap, note)
                if (bar != null && !compact) setImageViewBitmap(R.id.timeline, bar)
            }
            manager.updateAppWidget(id, views)
        }
        // Never wake a sleeping phone. The normal widget update is a fallback for delayed alarms.
        if (state?.meeting == null || state.meeting.start > now + 4 * 60 * MINUTE) alarm.cancel(tick)
        else alarm.set(AlarmManager.RTC, refreshAt(now, state.nextUpdate), tick)
    }
}

// RemoteViews may ignore bundled typefaces. Apply a perforated layer to the live system timer
// so it can keep counting locally without pushing fresh bitmaps every second.
private fun clockMask(): Bitmap {
    val bitmap = createBitmap(780, 430)
    val canvas = Canvas(bitmap)
    canvas.drawColor(0xff0c1417.toInt())
    val paint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        blendMode = android.graphics.BlendMode.CLEAR
    }
    for (x in 0..780 step 10) for (y in 0..430 step 10) {
        canvas.drawCircle(x.toFloat(), y.toFloat(), 4.35f, paint)
    }
    return bitmap
}

private fun timeline(state: Glance, now: Long, zone: ZoneId): Bitmap {
    val bitmap = createBitmap(900, 174)
    val canvas = Canvas(bitmap)
    canvas.scale(3f,3f)
    val paint = Paint(Paint.ANTI_ALIAS_FLAG)
    val horizon = state.horizon
    fun x(stamp: Long) = (300f * (stamp-horizon.start)/(horizon.end-horizon.start)).coerceIn(0f,300f)
    paint.color = 0xff1a2228.toInt()
    canvas.drawRoundRect(0f,5f,300f,33f,6f,6f,paint)
    for (block in state.blocks) {
        val h = 26f / min(4, block.columns)
        for (card in block.cards) {
            val a = x(card.range.start)
            val b = x(card.range.end)
            if (b <= a) continue
            val top = 6f + h * min(3, card.column)
            paint.color = if (card.meeting == state.meeting) 0xff57dbec.toInt()
                else androidx.core.graphics.ColorUtils.blendARGB(card.meeting.source.color or Color.BLACK, Color.WHITE, .25f)
            canvas.drawRoundRect(a, top, maxOf(a+1f,b-1f), top+h-1f, 3f, 3f, paint)
        }
    }
    state.gap?.let {
        paint.color = 0xbb83dfbe.toInt()
        var a = x(it.start)+2f
        while (a < x(it.end)-1) {
            for (row in 0..4) canvas.drawCircle(a, 9f+5*row, 1.2f, paint)
            a+=5f
        }
    }
    if (now in horizon.start until horizon.end) {
        paint.color = Color.WHITE
        canvas.drawRoundRect(x(now)-1,2f,x(now)+1,37f,1f,1f,paint)
        canvas.drawCircle(x(now),3f,2.7f,paint)
    }
    paint.color = 0xffafbbc1.toInt()
    paint.textSize = 11f
    for (i in 0..3) {
        paint.textAlign = when (i) { 0 -> Paint.Align.LEFT; 3 -> Paint.Align.RIGHT; else -> Paint.Align.CENTER }
        canvas.drawText((horizon.start + i*60*MINUTE).time(zone), i*100f, 52f, paint)
    }
    return bitmap
}

package com.mandrigin.nextup

import android.Manifest
import android.content.ContentUris
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import androidx.core.net.toUri
import android.provider.CalendarContract as Contract
import android.provider.CalendarContract.Attendees as A
import android.provider.CalendarContract.Calendars as C
import android.provider.CalendarContract.Instances as I
import android.widget.Toast
import java.time.ZoneId
import java.time.ZoneOffset

internal val Context.prefs get() = getSharedPreferences("nextup", Context.MODE_PRIVATE)
internal fun Context.hasCalendar() = checkSelfPermission(Manifest.permission.READ_CALENDAR) == PackageManager.PERMISSION_GRANTED

internal fun Context.readPhoneCalendar(): Snapshot {
    val now = System.currentTimeMillis()
    val zone = ZoneId.systemDefault()
    val today = now.day(zone)
    val end = today.plusDays(7)
    val calendars = mutableListOf<Source>()
    val selected = prefs.getStringSet("selected", null)
    val enabled = mutableMapOf<Long, Source>()
    val rows = contentResolver.query(C.CONTENT_URI, arrayOf(C._ID, C.CALENDAR_DISPLAY_NAME,
        C.ACCOUNT_NAME, C.CALENDAR_COLOR, C.VISIBLE), null, null, C.CALENDAR_DISPLAY_NAME)
    checkNotNull(rows).use {
        while (it.moveToNext()) {
            val source = Source(it.getLong(0), it.getString(1) ?: "Calendar", it.getString(2).orEmpty(), it.getInt(3))
            calendars.add(source)
            if (selected?.contains(source.id.toString()) ?: (it.getInt(4) == 1)) enabled[source.id] = source
        }
    }

    val meetings = mutableListOf<Meeting>()
    if (enabled.isNotEmpty()) {
        // CalendarContract stores all-day dates at UTC midnight, even across a DST change.
        val uri = I.CONTENT_URI.buildUpon().apply {
            ContentUris.appendId(this, minOf(today.at(0, zone), today.at(0, ZoneOffset.UTC)))
            ContentUris.appendId(this, maxOf(end.at(0, zone), end.at(0, ZoneOffset.UTC)))
        }.build()
        val projection = arrayOf(I.EVENT_ID, I.CALENDAR_ID, I.TITLE, I.BEGIN, I.END, I.ALL_DAY,
            I.STATUS, I.SELF_ATTENDEE_STATUS, I.AVAILABILITY, I.ORGANIZER, I.EVENT_LOCATION,
            I.DESCRIPTION, I.CUSTOM_APP_URI)
        val cursor = contentResolver.query(uri, projection, "${I.CALENDAR_ID} IN (${enabled.keys.joinToString()})",
            null, "${I.BEGIN} ASC")
        checkNotNull(cursor).use {
            while (it.moveToNext()) {
                val source = enabled[it.getLong(1)] ?: continue
                val response = it.getInt(7)
                if (it.getInt(6) == I.STATUS_CANCELED || response == A.ATTENDEE_STATUS_DECLINED) continue
                val waiting = response == A.ATTENDEE_STATUS_INVITED
                val tentative = response == A.ATTENDEE_STATUS_TENTATIVE
                val busy = it.getInt(8) != I.AVAILABILITY_FREE
                val allDay = it.getInt(5) == 1
                if (!busy && (allDay || (!waiting && !tentative))) continue
                fun local(millis: Long) = if (allDay) millis.day(ZoneOffset.UTC).at(0, zone) else millis
                val start = local(it.getLong(3))
                val finish = local(it.getLong(4))
                if (finish <= now || finish <= start || start >= end.at(0, zone)) continue
                val organizer = it.getString(9)
                val invited = waiting || tentative || (response == A.ATTENDEE_STATUS_ACCEPTED &&
                    !organizer.isNullOrBlank() && !organizer.equals(source.account, true))
                val link = if (allDay) null else conferenceLink(it.getString(12), it.getString(10), it.getString(11))
                meetings.add(Meeting(it.getLong(0), source, it.getString(2)?.trim().orEmpty().ifEmpty { "Busy" },
                    start, finish, allDay, waiting, tentative, invited, link, busy || waiting || tentative))
            }
        }
    }
    return Snapshot(calendars, meetings, now, zone, enabled.keys.toSet())
}

internal fun Context.openExternal(intent: Intent, message: String) {
    try {
        startActivity(intent)
    } catch (_: android.content.ActivityNotFoundException) {
        Toast.makeText(this, message, Toast.LENGTH_LONG).show()
    } catch (_: SecurityException) {
        Toast.makeText(this, message, Toast.LENGTH_LONG).show()
    }
}

internal fun Context.openEvent(meeting: Meeting) {
    val view = Intent(Intent.ACTION_VIEW, ContentUris.withAppendedId(Contract.Events.CONTENT_URI, meeting.id))
        .putExtra(Contract.EXTRA_EVENT_BEGIN_TIME, meeting.start)
        .putExtra(Contract.EXTRA_EVENT_END_TIME, meeting.end)
    openExternal(view, "Open a calendar app to view this invitation.")
}

internal fun Context.draft(range: Range) {
    val insert = Intent(Intent.ACTION_INSERT, Contract.Events.CONTENT_URI)
        .putExtra(Contract.EXTRA_EVENT_BEGIN_TIME, range.start)
        .putExtra(Contract.EXTRA_EVENT_END_TIME, range.end)
    openExternal(insert, "No calendar editor found. You can copy the time instead.")
}

internal fun Context.join(meeting: Meeting) {
    val link = meeting.link?.let { joinUrl(it, meeting.source.account) } ?: return
    val chrome = Intent(Intent.ACTION_VIEW, link.toUri()).setPackage("com.android.chrome")
    openExternal(chrome, "Chrome is unavailable. Open the event in Calendar to join.")
}

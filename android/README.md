# NextUp for Android

A native Kotlin and Jetpack Compose app designed on a Fairphone 6 layout. Runs on Android 10 and later. This first phone build works independently of the Mac app.

<img src="../docs/android-agenda.png" width="300" alt="Sample week with a cyan countdown, two overlapping meetings and a time suggestion"> <img src="../docs/android-find-time.png" width="300" alt="A 20-minute call suggested at 13:00, with two alternatives">

## Start here

Choose **Connect phone calendars** and allow calendar access, or **Explore a sample week** to try the interface with fictional meetings. Sample mode uses a fixed morning and disables external actions. It leaves your calendars and preferences alone.

- Tap a day to jump to it, or scroll through all seven days. The cyan clock shows the minutes or hours until a call within four hours. Mint counts down to the end of a live meeting. Pink marks an unanswered or tentative invitation.
- A coral stripe marks the exact overlap on the shared time axis. Very short calls get extra height. Swipe crowded groups horizontally to reach additional columns.
- Tap a free interval to search inside it. The bottom suggestion looks for a 20-minute opening from the selected day onward. **Find time** lets you change the date, duration and time of day. Copy a proposed time or open a draft in Calendar. Saving is always up to you.
- Open **⋮** for meeting actions. When a supported HTTPS link is available in the event, **Join in Chrome** opens Meet, Zoom, Teams or Webex. Only Meet receives a calendar account hint. Check the signed-in account on the join screen. **Respond in Calendar** opens the occurrence in your calendar app, where available replies depend on the invitation and account.
- Tap **Updated** to reread the local calendar store. The app also watches it while on screen. Android and your calendar app handle sync. Check Android’s sync settings if a calendar is missing.
- In **Settings**, choose calendars or hide exact titles across calendars, ignoring capitalization and extra whitespace. **Show** restores a title. These preferences belong to this phone.

## Privacy and suggestions

NextUp uses the [Android Calendar Provider](https://developer.android.com/identity/providers/calendar-provider). Only calendars available in the current Android profile can appear. Initially it reads visible calendars. No Google OAuth client, Mac connection, or AI subscription is needed.

The app requests read access to calendars. It has no internet or calendar write permission. It reads event details in memory and stores calendar selection, hidden titles and the permission prompt state in private preferences. Opening Chrome, handing a draft or event to Calendar and copying a time are explicit actions.

The phone planner uses local rules. It checks busy intervals, including hidden titles and busy all-day events on selected calendars, then ranks slots on a five-minute grid. It favors ten-minute breaks on either side, quarter-hour starts and time outside the noon hour. Suggestions normally cover 09:00–17:00 in the phone’s time zone. Tapping a gap uses that interval instead. The planner only knows about the calendars synced to this profile. It does not check other attendees’ availability or use the Mac’s Codex/Pi chat.

## Build and test

Use JDK 17, Android SDK 36 and build tools 35.0.0. Run in this directory.

```sh
./gradlew testDebugUnitTest lintLocal assembleLocal
adb -s DEVICE_SERIAL install -r --user current app/build/outputs/apk/local/app-local.apk
adb -s DEVICE_SERIAL shell am start --user current -n com.mandrigin.nextup/.MainActivity
```

The local variant runs R8, disables debugging and signs with the development machine’s Android debug key. Keep that key for updates. Public distribution requires a separate release signing configuration. Use the same key for all updates to an installed build.

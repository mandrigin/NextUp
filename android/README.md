# NextUp for Android

A native Kotlin and Jetpack Compose app designed on a Fairphone 6 layout. Runs on Android 10 and later. The phone app works independently of the Mac app.

[Download Android 0.2.0](https://github.com/mandrigin/NextUp/releases/download/android-v0.2.0/NextUp-0.2.0-Android.apk) · [Release notes and checksum](https://github.com/mandrigin/NextUp/releases/tag/android-v0.2.0)

<img src="../docs/android-agenda.png" width="245" alt="Sample week with a cyan countdown, two overlapping meetings and a time suggestion"> <img src="../docs/android-breaks.png" width="245" alt="Ten-minute, fifty-minute and three-hour breaks marked by increasingly tall mint dots">

<img src="../docs/android-widget.png" width="245" alt="NextUp widget with the countdown, a thirty-minute break and three hours of calls on the home screen"> <img src="../docs/android-find-time.png" width="245" alt="A 20-minute call suggested at 13:00, with two alternatives">

## Home-screen widget

In NextUp, open **Settings → Add home-screen widget**, then confirm the placement in your launcher. You can also long-press an empty space on the home screen and choose **Widgets → NextUp**. Drag the edges to resize. Smaller sizes omit the timeline or some details.

The widget counts down to the next meeting, then to its end. It shows the start time for calls more than a day away. The three-hour strip shows nearby calls and overlaps. Mint dots mark the break after the featured call. Tap that break to find time inside it.

The eye toggles meeting and calendar names separately for each widget. They start hidden. Times and colored busy intervals remain visible to anyone looking at the home screen. Tap the clock to open the agenda. Android runs the timer and can defer calendar or meeting transitions during sleep or battery saving. Opening NextUp refreshes the widget.

## Start here

Choose **Connect phone calendars** and allow calendar access, or **Explore a sample week** to try the interface with fictional meetings. Sample mode uses a fixed morning and disables external actions. It leaves your calendars and preferences alone.

- Tap a day to jump to it, or scroll through all seven days. The cyan clock shows the minutes or hours until a call within four hours. Mint counts down to the end of a live meeting. Pink marks an unanswered or tentative invitation.
- A coral stripe marks the exact overlap on the shared time axis. Very short calls get extra height. Swipe crowded groups horizontally to reach additional columns.
- A taller mint dot pattern means a longer break. The spacing stops growing at three hours. Tap a free interval to search inside it. The bottom suggestion looks for a 20-minute opening from the selected day onward. **Find time** lets you change the date, duration and time of day. Copy a proposed time or open a draft in Calendar. Saving is always up to you.
- Open **⋮** for meeting actions. When a supported HTTPS link is available in the event, **Join in Chrome** opens Meet, Zoom, Teams or Webex. Only Meet receives a calendar account hint. Check the signed-in account on the join screen. **Respond in Calendar** opens the occurrence in your calendar app, where available replies depend on the invitation and account.
- Tap **Updated** to reread the local calendar store. The app also watches it while on screen. Android and your calendar app handle sync. Check Android’s sync settings if a calendar is missing.
- In **Settings**, choose calendars or hide exact titles across calendars, ignoring capitalization and extra whitespace. **Show** restores a title. These preferences belong to this phone.

## Privacy and suggestions

NextUp uses the [Android Calendar Provider](https://developer.android.com/identity/providers/calendar-provider). Only calendars available in the current Android profile can appear. Initially it reads visible calendars. No Google OAuth client, Mac connection, or AI subscription is needed.

The app requests read access to calendars. It has no internet or calendar write permission. It reads event details in memory and stores calendar selection, hidden titles, widget privacy preferences and the permission prompt state in private preferences. Opening Chrome, handing a draft or event to Calendar and copying a time are explicit actions.

The phone planner uses local rules. It checks busy intervals, including hidden titles and busy all-day events on selected calendars, then ranks slots on a five-minute grid. It favors ten-minute breaks on either side, quarter-hour starts and time outside the noon hour. Suggestions normally cover 09:00–17:00 in the phone’s time zone. Tapping a gap uses that interval instead. The planner only knows about the calendars synced to this profile. It does not check other attendees’ availability or use the Mac’s Codex/Pi chat.

## Build and test

Use JDK 17, Android SDK 36 and build tools 35.0.0. Run in this directory.

```sh
./gradlew testDebugUnitTest lintLocal assembleLocal
adb -s DEVICE_SERIAL install -r --user current app/build/outputs/apk/local/app-local.apk
adb -s DEVICE_SERIAL shell am start --user current -n com.mandrigin.nextup/.MainActivity
```

The local variant runs R8, disables debugging and signs with the development machine’s Android debug key. It uses the same package name as the public build. Use a separate device or emulator for development if the public build is installed.

For public distribution, run `./gradlew assembleRelease` and sign the optimized unsigned APK with the established Android release key using [apksigner](https://developer.android.com/tools/apksigner). Keep the key and its credentials outside the repository. The app includes the original dot-matrix font. To regenerate it after editing the glyphs, install fontTools and run `python3 scripts/matrix_font.py`.

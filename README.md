<p align="center"><img src="docs/icon.png" width="100" alt="NextUp app icon"></p>

<h1 align="center">NextUp</h1>

<p align="center"><strong>A Google Calendar countdown you can read from across the room.</strong></p>

<p align="center">
  <a href="https://github.com/mandrigin/NextUp/releases/latest">Download for macOS</a> ·
  <a href="#connect-google-calendar">Connect Google Calendar</a> ·
  <a href="#build-from-source">Build from source</a> ·
  <a href="LICENSE">Apache 2.0</a>
</p>

![NextUp showing an amber 18-minute countdown to a private meeting](docs/countdown.png)

<sub>NextUp’s countdown view. The meeting title, calendar and times are fictional.</sub>

NextUp brings the next four hours from your Google calendars into one native Mac window. Pin it above your work or put it full screen on a spare display. When the day is clear, the screen stays nearly black.

## While your agents work

In a trusted space like your home office, use **Guarded Dim Mode** (⇧⌘D) as a visual replacement for the macOS Lock Screen. Your coding agents, builds and tests can keep running in the background while the agenda fades to black. It starts to brighten 30 minutes before your next meeting by default.

**Your Mac stays unlocked.** The guard deters casual use, and meeting details can still appear. Press **⌃⌘Q** to lock your Mac whenever you need to protect access.

Dim Mode is designed to help preserve battery life by keeping the screen mostly black between meetings. It leaves the hardware brightness setting alone, so any power savings depend on the display. **Plug in for long jobs.** NextUp prevents idle sleep only on AC power. On battery, normal macOS sleep settings apply and your agents may pause.

## Features

- **A quiet countdown.** Large amber digits show hours and minutes. Seconds appear only in the final two minutes. A live meeting turns mint and counts down to its end.
- **Multiple accounts.** Choose calendars across Google accounts or paste a shared calendar ID or link. Matching titles and times are combined. All-day, declined, cancelled, free and working-location events are filtered out.
- **Dismiss with a swipe.** Swipe horizontally with two fingers over a live meeting. Release when the checkmark fills. Undo brings it back. Dismissals only affect this session and never edit Google Calendar.
- **Dim Mode.** A bar drains over the idle delay. The screen goes black after 15 seconds by default, then gradually brightens over the 30 minutes before the next meeting. Adjust both intervals, preview the fade or enable optional CRT effects.
- **Wake on motion.** Mouse and keyboard input wake the agenda. Optional camera motion detection runs on your Mac during Dim Mode. It saves no frames and sends no video.
- **Offline continuity.** NextUp refreshes every minute. When a calendar fails to sync, its last successful schedule stays visible with a warning while the others update.
- **Background work on AC.** NextUp requests idle sleep prevention while plugged in, including when the window is closed. It releases the request on battery. The menu bar coffee cup reopens the agenda or quits the app.

## Install

Requires **macOS 14 or later** on Apple silicon or Intel. You’ll need your own Google OAuth desktop client. One client can serve multiple accounts.

1. Download the universal ZIP and its SHA-256 file from [Releases](https://github.com/mandrigin/NextUp/releases/latest).
2. In the download directory, run `shasum -a 256 -c NextUp-*.zip.sha256` to check the archive.
3. Extract the ZIP, move **NextUp.app** to Applications and open it.

The public binary is ad-hoc signed and has no Apple notarization. macOS may block it on first launch. Review [Apple’s guidance on opening downloaded apps](https://support.apple.com/en-us/102445) or [build locally](#build-from-source).

## Connect Google Calendar

1. Create or select a project in Google Cloud and [enable the Google Calendar API](https://console.cloud.google.com/apis/library/calendar-json.googleapis.com).
2. Configure [Google Auth Platform](https://console.cloud.google.com/auth/overview). For an external project in Testing, add each Google address under **Audience → Test users**.
3. Under [Clients](https://console.cloud.google.com/auth/clients), create a **Desktop app** OAuth client and download its JSON. See [Google’s desktop setup guide](https://developers.google.com/workspace/calendar/api/quickstart/python#authorize_credentials_for_a_desktop_application).
4. In NextUp, choose **Choose JSON…**, then **Sign in with Google**. Review the read-only Calendar permission in your browser. Press **⌘K** to choose calendars or add another account.

If Google shows a 403, check the project, test-user list and Workspace policies. Google may require [reauthorization after seven days](https://developers.google.com/identity/protocols/oauth2#expiration) for an external project in Testing.

## Controls

| Action | Shortcut |
| --- | --- |
| Enter or leave Dim Mode | ⌘D |
| Start Guarded Dim Mode | ⇧⌘D, then Start Guard |
| Leave a full-screen display | Esc |
| Preview dimming or enable camera wake | ⌘, |
| Select calendars and accounts | ⌘K |
| Refresh | ⌘R |
| Lock the Mac | ⌃⌘Q |

**Guarded Dim Mode deters casual access.** It covers other displays, restricts ordinary app switching and asks for Mac authentication to exit. The login session stays active, meeting details remain visible and terminating NextUp removes the guard. For security, use the [macOS Lock Screen](https://support.apple.com/guide/mac-help/mchl8e8b6a34/mac). It hides the agenda.

Guarded mode and the macOS lock mute supported default audio outputs. NextUp attempts to restore their previous state on exit or unlock. Disconnected devices and apps using separate audio outputs may behave differently.

The Mac can still sleep when you close the lid, choose Sleep or encounter a system power limit. See [Apple’s idle sleep documentation](https://developer.apple.com/documentation/iokit/kiopmassertiontypepreventuseridlesystemsleep).

## Local data

NextUp connects directly to Google using the [read-only Calendar scope](https://developers.google.com/workspace/calendar/api/auth). It stores refresh tokens in Keychain. Calendar preferences live in macOS user defaults.

The folder `~/Library/Application Support/NextUp/` contains the imported client JSON and an unencrypted, owner-only schedule cache. The cache holds meeting details from a 24-hour fetch window. Signing out removes that account’s cached meetings. Keep these files private. Never include them in issues or screenshots.

## Build from source

Use a Mac with Xcode and Swift 6. No third-party packages are required.

```sh
git clone https://github.com/mandrigin/NextUp.git
cd NextUp
./test.sh
./build.sh
open build/NextUp.app
```

The tests use mock Google responses, a local OAuth callback listener and isolated Keychain entries. No Google account is needed. For a stable development signature, put your own `DEVELOPMENT_TEAM` and `CODE_SIGN_IDENTITY` settings in the ignored `Local.xcconfig`. Changing signatures can trigger another Keychain prompt.

- `./scripts/package.sh` builds and verifies the universal app, ZIP and checksum in `dist/`.
- `./scripts/screenshot.sh` renders the screenshot from the SwiftUI countdown using synthetic data.
- `bash Artwork/package-icon.sh` regenerates the app icon from its PNG source.

Contributions are welcome. Include a test for behavior changes and use fictional events in any UI examples.

## License

Copyright 2026 mandrigin. Licensed under the [Apache License, Version 2.0](LICENSE).

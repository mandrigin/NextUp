<p align="center"><img src="docs/icon.png" width="100" alt="NextUp app icon"></p>

<h1 align="center">NextUp</h1>

<p align="center"><strong>A Mac countdown that brightens as your next meeting approaches.</strong></p>

<p align="center">
  <a href="https://github.com/mandrigin/NextUp/releases/latest">Download for macOS</a> ·
  <a href="android/README.md">Fairphone &amp; Android</a> ·
  <a href="#connect-google-calendar">Connect Google Calendar</a> ·
  <a href="#build-from-source">Build from source</a> ·
  <a href="LICENSE">Apache 2.0</a>
</p>

**The screen stays black between meetings.** With a one-hour lead time, a confirmed meeting fades into view over its final hour and reaches full brightness at the start. Invitations awaiting your reply get an extra hour so you have time to decide.

![With a one-hour lead time, the countdown is black at 60 minutes, 33% visible at 40 minutes, 67% at 20 minutes and fully visible at the start.](docs/dim-mode.png)

Press **⌘,** and set **Start brightening** to **60 minutes before**, then press **⌘D** to start Guard Mode. The default is 30 minutes. NextUp fades the countdown itself and leaves your Mac’s brightness setting alone.

## While your agents work

In a trusted space like your home office, use **Guard Mode** (⌘D) as a visual replacement for the macOS Lock Screen. Your coding agents, builds and tests can keep running in the background while the agenda fades to black.

**Your Mac stays unlocked.** The guard deters casual use, and meeting details can still appear. Press **⌃⌘Q** to lock your Mac whenever you need to protect access.

Automatic dimming helps preserve your screen. Between meetings, the agenda fades to black so the same text and digits don’t stay on display for hours.

**Keep background work running.** NextUp prevents idle sleep while plugged in. To keep jobs running after you unplug, check **Keep awake on battery** in the main window’s toolbar. The checkbox starts off and remembers your choice. Leaving it on uses more battery.

## Features

NextUp combines a four-hour countdown with a scrollable seven-day agenda from your Google calendars. Pin the window above your work or put it full screen on a spare display.

![NextUp showing an amber 18-minute countdown to a private meeting](docs/countdown.png)

<sub>The screenshots use fictional meetings and calendars.</sub>

### Plan the week

![Four calls share a time axis, with a coral bar marking the hour of overlap. A 30-minute break separates them from two back-to-back calls.](docs/agenda.png)

- **A seven-day agenda.** Scroll through the rest of today and the next six days. The day and date stay pinned as you scroll, and empty days take up a single line. When the next four hours are clear, the agenda fills the window.
- **Time between calls.** Mint coffee cups mark free time between meetings on the same day. An amber bolt groups back-to-back calls.
- **Overlapping calls.** Side-by-side cards use your calendar colors. Read down the time axis to compare start and end times. The coral bar marks minutes with at least two calls, counted once even in a three-way overlap. Very short calls get extra space to keep titles legible. Scroll sideways within a crowded group to see more columns.
- **Hide meetings by title.** Right-click a meeting and choose **Always hide this title**, or press **⌘,** and open **Hidden meetings**. Type a full title and click **Hide**. NextUp ignores capitalization and extra spaces. Matching meetings across all calendars stay out of your agenda, countdown, Dock, reminders and free-time calculations until you click **Show**. Google Calendar stays unchanged.

### Join a call or reply to an invitation

- Open **•••** beside a meeting on the countdown, agenda or overlap card. Right-clicking the meeting opens the same menu.
- **Join in Chrome** opens a Google Meet, Zoom, Microsoft Teams or Webex link in Google Chrome. Finish joining on the meeting page. The option appears when NextUp recognizes a supported HTTPS conference link in the synced event.
- NextUp matches the calendar account to the email address of a Chrome profile. If the match is missing or ambiguous, choose a profile the first time you open a meeting. Change it in **⌘K → Chrome profile** under the account. Google Meet and Google Calendar also receive an account hint. Other providers use the sign-in already active in that Chrome profile.
- Choose **Respond to invitation**. Select **Accept**, **Maybe** or **Decline**, check the account and click **Send**. This applies to one occurrence on your primary calendar. You can also use **Open in Google Calendar** to reply in Chrome without granting additional access to NextUp.
- In **Chat**, ask “Accept tomorrow’s design review” or “Join my next call”. NextUp matches the proposed title hash and time to one visible meeting. Click the button to open Chrome or review the response. A chat message alone cannot launch Chrome or send a reply.

The first in-app reply for an account asks for [Google Calendar permission to manage events on calendars you own](https://developers.google.com/workspace/calendar/api/auth). That permission allows reading, creating, editing and deleting events. NextUp uses it only for your RSVP. It checks the signed-in attendee and current occurrence, then sends a [conditional update](https://developers.google.com/workspace/calendar/api/guides/version-resources) using [the participant-only response field](https://developers.google.com/workspace/calendar/api/v3/reference/events#attendeesOmitted). Connecting the account does not send anything to the organizer.

### Schedule a call in chat

Press **⌘J** or click **Chat**. Ask “Can I squeeze in a quarter of an hour after Design Review tomorrow with time for lunch?” and press **Return**. Follow up with “Could we do twice as long?” or “Which morning looks quieter?” Codex or Pi interprets your messages, compares your days and can ask for clarification. Times use your Mac’s clock. The default working hours are 09:00–17:00.

Chat opens beside the agenda in wide windows and fills the content area in narrow ones. Press **Esc** to return to the agenda. Each suggested time includes a date. Click it to copy the date, time and time zone. NextUp cannot book calls or send invitations.

- **AI chat** defaults to the local Codex CLI with [GPT-6 Luna](https://learn.chatgpt.com/docs/models). Switch to Pi and its configured model under **Display Settings → Scheduler**. Install and sign in to the chosen CLI first.
- **Check only** runs entirely on your Mac. Open the menu below the message box and turn off **Chat with Codex** or **Chat with Pi**. Use simple phrases like “20 minutes tomorrow afternoon” in this mode.
- **AI input** shows the prompt NextUp passed to the CLI for that reply. **New chat** clears the conversation and rotates the key. Switching providers or moving between AI chat and Check only starts a fresh context. Changing calendars or hidden titles clears the thread.

Chat reads the local seven-day agenda. Asking a question never triggers a calendar request. Normal sync continues in the background. Hidden meetings and busy all-day events still block time. The reply shows the oldest sync time among the selected calendars. NextUp checks proposed time cards against the latest local agenda before showing them. A snapshot expires after 24 hours.

**What the provider sees.** The CLI can send your masked message, up to eight recent exchanges, local dates and busy times, and per-chat hashes of visible meeting titles to its provider. NextUp uses HMAC-SHA256 with a fresh random key per chat. Repeated titles can be matched within that chat. The key and lookup table stay in memory on your Mac. NextUp restores recognized hashes locally for display.

NextUp excludes calendar IDs, attendees, notes, locations and other event metadata from the calendar data it sends. It masks known titles and identifiers in typed messages, along with detected links, email addresses, phone numbers and other contact details. Other wording reaches the provider. Partial titles, names you type and unusual formats can escape detection. Use **Check only** for sensitive messages.

### Read the Dock

<img src="docs/dock.png" width="496" alt="A 3H51 countdown with softer cyan digits on battery, bright cyan on AC, and a yellow lightning bolt while charging.">

The Dock shows the countdown even when the agenda window is closed. **3H51** means 3 hours and 51 minutes, **18** means 18 minutes, and **0:47** means 47 seconds. Meeting titles stay private.

| Dock color | Meaning |
| --- | --- |
| Electric cyan | Time until the next meeting. A checkmark means the next four hours are clear. |
| Lime | Time left in the live meeting. |
| Pink | An upcoming invitation is tentative or needs a reply. |
| Orange | The schedule couldn’t be verified. An exclamation mark appears if there’s no countdown. |

The icon softens on battery and brightens on AC. A yellow bolt appears only while the battery is charging. Click NextUp in the Dock to reopen the agenda, or right-click and choose **Quit**.

### During the day

- **A quiet countdown.** Large digits show hours and minutes. Seconds appear only in the final two minutes. A live meeting counts down to its end.
- **Your RSVP at a glance.** Declined invitations disappear, including matching copies on shared calendars. Unanswered and tentative invitations have outlined digits and a status label. They start brightening an hour earlier and reach full brightness when the usual fade would begin. At the default setting, that means starting 90 minutes before the meeting and reaching full brightness 30 minutes before it.
- **Wake on vibration.** On supported Apple silicon MacBooks, enable this in Display Settings to wake the countdown with a desk tap or footsteps. Sensitivity depends on your desk and floor. The accelerometer runs locally while dimmed. NextUp saves no samples and uses no microphone.
- **Room light.** Digits shift from red to white as the room brightens. A vibration raises the display to 30–80% for the idle delay, preserving a brighter meeting countdown. Without a light reading, NextUp uses 55% for vibration and the amber and mint colors shown above.
- **Multiple accounts.** Choose calendars across Google accounts or paste a shared calendar ID or link. Matching titles and times are combined. All-day, cancelled and working-location events are filtered out. Free events stay hidden unless they need a reply or are tentative.
- **Dismiss with a swipe.** Swipe horizontally with two fingers over a live meeting. Release when the checkmark fills. Undo brings it back. Dismissals only affect this session and never edit Google Calendar.
- **Automatic dimming.** A bar drains over the idle delay. After 15 seconds of inactivity by default, the agenda fades according to how soon the next meeting starts. Adjust the idle delay and lead time, preview the fade or enable optional CRT effects.
- **Wake on motion.** Mouse and keyboard input wake the agenda. Optional camera motion detection runs on your Mac during Guard Mode. It saves no frames and sends no video.
- **Offline continuity.** NextUp refreshes every minute. When a calendar fails to sync, its last successful schedule stays visible with a warning while the others update.
- **Background work.** NextUp’s sleep prevention stays active when you close the window or lock your Mac. Outside Guard Mode, the display can sleep. Uncheck **Keep awake on battery** to restore normal idle sleep on battery immediately.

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
| Start Guard Mode | ⌘D or ⇧⌘D |
| Leave Guard Mode | Esc, then Touch ID or your Mac password |
| Open Display Settings | ⌘, |
| Toggle scheduling chat | ⌘J |
| Select calendars and accounts | ⌘K |
| Refresh calendars | ⌘R or click **Updated** |
| Lock the Mac | ⌃⌘Q |

To skip the prompt, check **Don’t ask again** and choose **Start Guard**. To bring it back, open **Display Settings** and turn on **Ask before starting Guard Mode**. Leaving Guard Mode always requires authentication.

**Guard Mode deters casual access.** It covers other displays, restricts ordinary app switching and asks for Mac authentication to exit. The login session stays active, meeting details remain visible and terminating NextUp removes the guard. For security, use the [macOS Lock Screen](https://support.apple.com/guide/mac-help/mchl8e8b6a34/mac). It hides the agenda.

Guard Mode and the macOS lock mute supported default audio outputs. NextUp attempts to restore their previous state on exit or unlock. Disconnected devices and apps using separate audio outputs may behave differently.

The Mac can still sleep when you close the lid, choose Sleep or encounter a system power limit. See [Apple’s idle sleep documentation](https://developer.apple.com/documentation/iokit/kiopmassertiontypepreventuseridlesystemsleep).

## Local data

NextUp starts with Google's [read-only Calendar scope](https://developers.google.com/workspace/calendar/api/auth). Invitation responses use a separate opt-in permission per account. Refresh tokens live in Keychain. Calendar preferences, Chrome profile choices and hidden titles live in macOS user defaults. Hiding a title keeps its events in the local schedule cache so you can restore them offline. Meeting links and invitation actions stay in memory and become available after a successful sync. NextUp never includes conference links, browser profiles or RSVP status in the AI agenda.

The folder `~/Library/Application Support/NextUp/` contains the imported client JSON and an unencrypted, owner-only schedule cache. Each calendar’s snapshot covers the seven-day agenda. NextUp stops using a snapshot after 24 hours without a successful refresh. Signing out removes that account’s cached meetings. Keep these files private. Never include them in issues or screenshots.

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
- `./scripts/screenshot.sh` renders the countdown, dimming diagram and Dock icons using fictional data.
- `bash Artwork/package-icon.sh` regenerates the app icon from its PNG source.

Contributions are welcome. Include a test for behavior changes and use fictional events in any UI examples.

## License

Copyright 2026 mandrigin. Licensed under the [Apache License, Version 2.0](LICENSE).

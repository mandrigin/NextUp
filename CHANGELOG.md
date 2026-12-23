# Changelog

## 0.11.0 · 2026-12-22

- Overlapping calls appear side by side on a shared time axis. A coral bar shows exactly when calls conflict and the header reports the total overlap.
- Use **•••** on the countdown, an agenda row or a meeting card to join in Chrome or respond to an invitation. Right-click still works.

## 0.10.0 · 2026-12-22

- **Join** opens supported calls in Chrome using the calendar account’s profile. Set a profile per account with **⌘K**.
- **RSVP** lets you accept, tentatively accept or decline one invitation on your primary calendar. Google access starts read-only. You can grant permission to reply in NextUp or use Google Calendar in Chrome.
- Ask for either action in chat. NextUp shows the meeting and account for review. Only your click can open Chrome or send a response.

## 0.9.0 · 2026-12-22

- Chat directly with Codex or Pi about the week ahead. Ask for breaks, compare days, or follow up with “twice as long” in the same conversation.
- AI chat sends masked messages and recent exchanges along with busy dates, times and hashed titles. NextUp masks known titles, links and contact details locally. Other wording you type reaches the provider.
- NextUp verifies suggested times against the latest saved agenda before displaying a copyable date and time. **Check only** keeps simple searches entirely on your Mac.

## 0.8.1 · 2026-12-22

- Chat reads the local seven-day agenda. A missing Google free/busy response can no longer block a search. Suggestions appear immediately with the agenda’s sync time.
- Nearby meeting titles appear in replies on your Mac. Codex and Pi receive time options and per-chat HMAC-SHA256 hashes of nearby visible titles. NextUp verifies each returned hash before displaying the name.
- The regular sync now saves busy all-day ranges for the scheduler. Hidden meetings still block time without a name or hash in the prompt.

## 0.8.0 · 2026-12-22

- Press **⌘J** to chat about a time for a call in the main window. The chat sits beside the agenda when there’s room. Press **Esc** to return to the agenda.
- Follow up with “later”, “what about Friday?” or “make it 30 minutes”. Click a suggestion to copy it with its date and time zone.
- Messages stay on your Mac. Codex or Pi can rank candidate clock ranges. Turn off ranking in the chat to check availability without AI.

## 0.7.0 · 2026-12-22

- Press **⌘J** to find openings on any future day across selected Google calendars. Choose a duration or apply a shortcut like “20 minutes tomorrow morning”.
- Use **Check only** for suggestions without AI, or rank openings with Codex and GPT-6 Luna. Switch to Pi in **Display Settings → Scheduler**.
- Inspect the AI input in the window. Only candidate clock ranges enter the ranking prompt. Meeting details, the date and the original question stay out.

## 0.6.0 · 2026-12-21

- Check **Keep awake on battery** in the main window to prevent idle sleep after unplugging. This option starts off, applies immediately and stays set across launches.
- The agenda shows **Awake on battery** when sleep prevention is active. The display can still sleep outside Guard Mode.

## 0.5.0 · 2026-12-18

- Read the countdown right to the edges of the Dock icon. Curved electric cyan digits, a pink **H** or colon, and fine scanlines give it a CRT look. Minutes appear as bare numbers.
- Lime digits show time left in a live call. Pink marks pending invitations and orange flags a schedule that couldn’t be verified.
- The icon softens on battery and brightens on AC. A yellow lightning bolt appears during active charging, including when the next four hours are clear.
- Removed the menu bar coffee cup. Click NextUp in the Dock to reopen the agenda. Background work still stays awake on AC.

## 0.4.0 · 2026-12-17

- Hide meetings by title across all calendars on this Mac. Right-click a meeting and choose **Always hide this title**, or enter a title in **Display Settings → Hidden meetings**.
- Hidden titles stay out of the agenda, countdown, Dock, Guard Mode reminders and free-time calculations across restarts. Choose **Show** to restore matching meetings immediately, even offline.

## 0.3.0 · 2026-12-17

- Scroll through seven days of meetings with pinned day and date headings. The countdown and Dock still focus on the next four hours.
- See free time between calls in mint. Amber groups mark back-to-back calls and coral groups flag overlaps.
- Click **Updated** or right-click it and choose **Refresh calendars** to sync immediately.
- Show the agenda countdown in the Dock while NextUp runs, including live calls and saved schedule warnings.
- Replace the two full-screen modes with Guard Mode. Use ⌘D or ⇧⌘D, optionally skip the entry prompt, and authenticate to leave.
- Hide declined invitations across calendar copies. Outline unanswered and tentative invitations and start brightening them an hour earlier.
- Wake the dimmed agenda with footsteps or desk taps on supported MacBooks. Turn on **Wake on vibration** in Display Settings.
- Adjust the digits from red in darkness to white in bright light. Vibration raises the countdown to 30–80% based on ambient light, preserving any higher meeting brightness.

## 0.2.0 · 2026-12-16

First public release for macOS 14 and later.

- Read multiple Google accounts in one four-hour agenda with per-calendar offline recovery.
- Show large amber and mint countdowns with seconds only during the final two minutes.
- Dismiss live meetings locally with a trackpad swipe and undo.
- Dim the display on idle, brighten it before meetings and optionally wake on motion.
- Keep background work awake on AC and mute supported audio devices when locked.
- Offer a guarded presentation mode with Mac authentication on exit.

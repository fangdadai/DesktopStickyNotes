# DesktopStickyNotes

A lightweight macOS 14+ app with independent pastel sticky notes. Built with SwiftUI and AppKit, without dependencies.

## Launch without Xcode

Double-click `dist/DesktopStickyNotes.app` in Finder. You can drag it to Applications and keep it in your Dock. Xcode is only needed to build the app, not to run it.

The current build is also installed at `/Applications/DesktopStickyNotes.app`. Double-click that copy for everyday use.

The app icon is a yellow sticky note with a folded corner over pink and blue notes. Its PNGs live in `DesktopStickyNotes/Assets.xcassets/AppIcon.appiconset`; regenerate them with `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcrun swift scripts/generate-icon.swift`, then repackage. The installed icon was visually checked in the running app's native About window.

To package the latest source, run:

```sh
./scripts/package.sh
# Build and replace the installed copy (or install in ~/Applications):
./scripts/package.sh --install
```

This builds a Release app for Apple silicon and Intel Macs, plus `dist/DesktopStickyNotes.zip`. The app is locally ad-hoc signed and keeps the same sandbox and bundle identifier as Xcode builds, so it uses the same saved notes. This package is for local use; distribution to other people requires [Developer ID signing and notarization](https://developer.apple.com/macos/distribution/). `--install` updates an existing `/Applications/DesktopStickyNotes.app`; otherwise it installs in `~/Applications`. Build output is recorded in `build/package.log`.

Packaging and core checks passed. Both the packaged and installed apps were launched directly without Xcode; the management window displayed the existing sandboxed note. The installed app's signature and sandbox entitlement were verified. This is a launch smoke check, not full GUI coverage; the Intel build has not been run on Intel hardware.

## Launch in Xcode

1. Open `DesktopStickyNotes.xcodeproj` from this repository's root.
2. Select the **DesktopStickyNotes** scheme and **My Mac** destination.
3. Press **⌘R**. If signing is requested, choose your development team under Signing & Capabilities.

The **DesktopStickyNotes** management window opens at launch. Click **New Note** to create a note, click its title or text preview to open it, or use its Show/Hide button and actions menu to pin, recolor or delete it. Click the Dock icon or press **⇧⌘N** to reopen the manager. You can also use **⌘N** or File → New Note. Enter a title above the note body; titles autosave and appear in the manager and menus. Every note has a deadline, defaulting to today at 5 PM. Click the date/time in the footer, manager or calendar to pick a day from the calendar, edit the separate time field, or use Today, Tomorrow and Next Week. Changes autosave; Done or Escape closes the editor. Use the priority menu to choose None, Low, Medium or High. High uses red double exclamation marks, Medium an amber dash, Low a blue down arrow, and None a neutral dashed circle. Native note menus use monochrome symbols; the manager and calendar add these priority colors. Note background colors stay independent. Existing deadlines remain unchanged; older notes without deadlines receive today at 5 PM and a Review deadline flag until their deadline is edited or confirmed. Drag the native title bar and resize the edges. The pin button floats a note above normal windows. The actions menu changes color, hides or deletes (with confirmation). Closing a note hides it. Use the **Notes** menu to restore individual notes or show all notes. The app stays running when all notes are hidden.

Notes autosave after 300 ms of inactivity and when hiding or quitting. JSON contains title, text, required deadline, deadline-review flag, optional priority, color, window frame, visibility, pin and completion state. It lives in `Application Support/DesktopStickyNotes/notes.json` within the app's sandbox container (normally `~/Library/Containers/fangda.DesktopStickyNotes/Data/Library/Application Support/DesktopStickyNotes/notes.json`). An unsandboxed development build uses `~/Library/Application Support/DesktopStickyNotes/notes.json`. Unreadable files are preserved and reported.

## Calendar view

Click **Calendar** in the manager, choose Notes → Calendar, or press **⇧⌘C**. The month grid shows the priority levels present on each day and the total note count, with a compact priority key above it. Hover over a day for counts by priority. Select a day to see all notes due then, including hidden notes, sorted by deadline time. Click a note title/preview to open it or click its deadline to reschedule it. The calendar follows the edited note to its new day. Previous/next month, Today, and arrow-key day/week navigation are available. New Note in this window uses the selected day at 5 PM. All dates and times use the Mac's local calendar/time zone; deadlines do not send notifications.

## Complete a task

Click **Complete** in a sticky note’s top strip, or the circle on a note’s color marker in the manager/calendar. Completed tasks stay saved and visible, with checked controls and crossed-out titles in lists. Click again to mark a task incomplete. You can still edit its text and deadline. The calendar retains completed notes on their deadline day, adds a completion marker/count, and keeps their priorities out of the outstanding-work markers. Completed tasks stop showing overdue/review warnings; reopen them before using Postpone. Older notes start incomplete.

## Postpone a task

Use **Postpone** in the manager/calendar, or the calendar-and-clock button beside a sticky note’s deadline. Choose **1 day later** or **1 week later**; the menu previews the resulting date and time. Future deadlines advance from their due day. Overdue deadlines advance from today, keeping the original time of day. Changes autosave and the calendar follows the note to its new date. **Undo last postponement** is available in the menu during the current app session; editing the deadline manually clears that undo. Overdue deadlines are labeled in text, with the time on its own line.

## Recurring notes and progress

Open a note's **…** menu and choose **Repeat…**. Set the first deadline, frequency, and ending. **Weekly** lets you choose multiple weekdays. **Custom** lets you repeat every specified number of days, weeks, months, or years. For a Monday assignment, set the first deadline to Monday at 11:59 PM and choose Weekly with Monday selected. The next occurrence becomes available when the previous scheduled deadline passes. Missed cycles are created when the app resumes, and each occurrence keeps its own progress and completion.

Choose **Edit Checklist…** to add, edit, move, or remove items. Use the **−** and **+** buttons on the note's **Progress** tab to update counts. With any scoring weights, the overall percentage is a weighted score. An item without a weight counts as 1 in that score.

In the Notes Manager, **Current** shows standalone notes and the latest occurrence of each series. **History** shows earlier occurrences and their scores. The calendar also lists generated occurrences by deadline. Postpone moves just the selected note. Use **Edit Note…**, **Edit Checklist…**, or **Repeat…** for scoped changes. The delete confirmation lets you choose one occurrence, this and future occurrences, or the entire series. End dates and occurrence counts stop new generation and keep already generated records.

## Build and checks

See [AGENTS.md](AGENTS.md) for the xcodebuild command. Run `./scripts/test.sh` for the standalone core checks. There is no XCTest target or UI test suite.

The recurrence and progress checks cover time zones and daylight saving, end dates and counts, scoped edits and deletion, postponement, saved progress, catch-up at startup, legacy migration, and duplicate prevention.

Verified: Debug and universal Release xcodebuilds and standalone core checks pass. Core checks cover completion/reopening, preservation of all other fields, completion autosave and legacy defaults, completed-note calendar inclusion and outstanding-priority filtering, required deadlines, missing/null legacy deadlines and persistent review flags, JSON round trips, autosave, empty libraries, corrupt-file protection, duplicate IDs, write recovery, screen bounds, leap days, locale week starts, year boundaries, hidden-note day grouping, priority aggregation on crowded days, postponing future/overdue deadlines across DST/year boundaries, session undo and invalidation, and daylight-saving date arithmetic. GUI smoke checks in a separate sandboxed preview covered the calendar month grid and empty-day state, arrow-key day navigation, creating a note for the selected day, hidden-note display/opening, native date/time editing, Tomorrow/Next Week shortcuts preserving the time, following a rescheduled note in the agenda, Done/Escape dismissal, and deadline persistence after quit/relaunch. The manager and sticky-note layouts were visually inspected. This is focused smoke coverage, not complete GUI or accessibility coverage.

The installed app's calendar launch, final keyboard focus appearance, minimum note width and minimum calendar empty-day layout were also visually checked. Priority smoke checks in the isolated preview covered all four symbols in the manager and calendar key/day markers, native menu choices, live calendar count changes, persistence after relaunch, and the minimum calendar layout. Postponement smoke checks in the isolated preview covered one-day postponement of an overdue note, undo, one-week postponement from the calendar and following the new day, direct manager date editing, the revised date/time popover, and minimum manager/note/calendar layouts. Completion smoke checks in the isolated preview covered marking complete/incomplete from notes, manager and calendar, note retention, overdue suppression/restoration, disabled postponement, persistence after quit/relaunch, and minimum note/manager/calendar layouts including all five calendar markers. The strict UI static audit reported no findings. Preview smoke data uses a separate app sandbox; it is not bundled or tracked in Git.

Remaining manual verification checklist:
- Management window: empty library, create/open/show/hide, pin/color actions, confirmed deletion of a hidden note, and Dock reopen.
- Create multiple notes; type/paste multiline Unicode text and verify independent editing.
- Drag and resize; select all five colors; verify title-bar and editor appearance.
- Pin/unpin while another app is active; check floating and normal window levels.
- Close/hide, restore through Notes, minimize/restore, and cancel/confirm deletion.
- Quit/relaunch; verify text, color, frame, pin and hidden state. Delete all, relaunch and ensure the library stays empty.
- Change connected displays and restore; verify notes stay inside visible bounds.
- Check keyboard editing, Cmd+N, menu navigation and VoiceOver labels.

# Changelog

## 0.6.0 — unreleased

- **Proposals are kept only where they're private.** On every start and after
  every save, Heyday makes its state folder 0700 and the proposals file 0600,
  then checks that each step worked and that both really are yours, private,
  and a plain folder and file (not a link). Until that holds, nothing is read
  or written and Propose is off; the card says why and how to fix it, and
  Heyday looks again every 30 seconds. (Marketplace review of 0.5.1.)
- **Confirm checks HEY first.** If the hold was already made a meeting, moved
  or deleted in HEY, Confirm leaves it alone and says so, instead of
  overwriting it; nothing is released either. Release, likewise, leaves a hold
  that was moved to another time.
- **A step that can't run is a failure.** A slot HEY can't take (zero length,
  over 24 hours) used to count as done; now it doesn't, so Propose doesn't
  record a hold that doesn't exist, and Confirm can't release the others on
  the strength of nothing.
- **Confirm needs a calendar to put it in**, and says so if there's none. A
  proposal saved without one no longer comes back as calendar `0`.
- A hold whose HEY id isn't known is matched by its time *and* its title, so
  another event at the same time is never taken for it; expiry waits until
  the weeks are loaded.
- The calendar list is asked for again if it failed; a real proposal that
  finishes while the demo is on is still saved.
- README: the privacy table lists every command Heyday runs.
- **Setup card.** Without the HEY CLI, or signed out, the card says what's
  needed instead of an empty calendar: a HEY account (link to hey.com), the
  HEY CLI and signing in, with the commands ready to copy. Heyday never runs
  an install; it looks again every 20 seconds and moves on once you're done.
  The bar shows a quiet dot instead of an error color meanwhile.
- **Try the demo** from the setup card, and **Exit demo** in the agenda while
  it's on.
- `demo false` now turns the demo off: the shell's IPC turned any word into
  `true`, so only a shell restart ended it.
- `setup missing|signedout` (IPC) shows the setup card without changing
  anything, for screenshots and testing.

## 0.5.2 — 2026-12-07

- **No more shell crashes when a monitor goes away.** The start-of-meeting glow
  was reparented into the bar window's `contentItem`. When a display was
  unplugged, slept or reconnected, the shell freed that window first and then
  crashed (SIGSEGV in `QQuickItemPrivate::derefWindow`) while deleting the
  widget. The glow now stays a child of the widget and is only moved and sized
  to cover the bar, so it looks the same. Same pattern as
  [omacom/omarchy#20320](https://github.com/omacom/omarchy/issues/20320).

## 0.5.1 — 2026-12-06

Fixes from the marketplace review of 0.5.0:

- **A hold is deleted only if HEY still has it on a Maybe calendar.** Before,
  the check used what the widget had in memory, so a proposal expiring in the
  background could delete an event you had already confirmed in HEY, or one in
  a week the widget hadn't loaded. Now HEY is asked first, for the week each
  hold is in; one on a real calendar, or no longer where it was, is left alone,
  and if HEY can't be read nothing is deleted and the hold waits for a retry.
- **Confirming saves the chosen time first**, and only then releases the
  others. If the confirmation fails, every alternative is still held.
- **The proposals folder is private** (0700, the file 0600), including folders
  made by earlier versions.

## 0.5.0 — 2026-12-06

- **Heyday.** New name and a permanent id, `io.github.lordyoyi.heyday` (it was
  `rodrigo.hey-calendar`, which was never published).
- **Demo mode**: `omarchy-shell io.github.lordyoyi.heyday demo true` shows an
  invented week and a proposal, without reading from or writing to HEY.
- README, screenshots, and tests on every push.

## 0.4.1 — 2026-12-06

- Releasing and confirming feel instant: holds leave the view right away and
  the deletes run side by side (each `hey event delete` looks the event up
  first, which takes a few seconds).

## 0.4.0 — 2026-12-06

- One week view for everything: pick free time, name it, then **Propose**,
  **Book** or **Block**.
- Proposals hold their slots on your Maybe calendar until you confirm one;
  holds count as busy everywhere. Release them all, or after 3 days or a week.
- Other time zones: a city search, a second column of hours, both times on
  every pick, and the message written in the other person's time.

## 0.3.0 — 2026-12-05

- A line under the title fills up in the ten minutes before a meeting; the
  bar glows when it starts.
- Keyboard: Esc, arrows and j/k, Enter, u, w, t, c. `cycle` and `join` for
  global shortcuts.
- Make or block events from free time.

## 0.2.0 — 2026-12-05

- The day as a strip, online and in-person icons, clash marks, and what comes
  next on an empty day.
- Scroll over the widget to step through upcoming events.
- Follows Omarchy's language: ten languages, with localized dates, times and
  durations.

## 0.1.0 — 2026-12-05

- The next appointment in the bar, an agenda card for today and tomorrow, and
  a week view.

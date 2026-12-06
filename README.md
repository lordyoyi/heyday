# HEY Calendar for the Omarchy bar

A bar widget for [Omarchy](https://omarchy.org) that shows your HEY Calendar:

- **In the bar:** the next appointment, a countdown when it is close, a **Join** button when a meeting with a link starts, and how much is left while one is on. With nothing coming up it is just an icon.
- **Scroll over it** to step through what's coming (it snaps back after a few seconds); click while stepping to open that event in the week view.
- **Agenda card** (click the widget): a header with today's date and how full the day is, the day as a strip, then today and tomorrow with free gaps inside your meeting hours, a line where "now" is, and Join buttons for meeting links. Each event says whether it is online or in person; an empty day still says so, with what comes next underneath.
- **Week view** (Week button): seven columns, meeting hours shaded, all-day and overnight events in a strip on top, free hours per day, details of the event you click.
- **Before a meeting:** in the last ten minutes a line under the title fills up in the calendar's color; when it starts, the whole bar glows for a few seconds (setting `startGlow`).
- **Plan in the week:** click free time (30 min to 1 h 30 a click) or drag to pick one or more slots, name them, then pick a verb: **Propose** holds the slots on your HEY Maybe calendar and copies a message listing them; **Book** makes the event (one slot, optionally inviting someone); **Block** keeps the time for yourself.
- **Proposals stay taken:** held slots are striped in the week, count as busy everywhere (free hours, new picks, the bar never shows them as your next meeting) and wait in the side panel. **Confirm** one and it moves to your calendar under its real title (inviting the person, if you give an email) while the others are released; **Release all** frees them. If nobody answers, they stay held unless you choose to release them after 3 days or a week. A hold you've already moved to a real calendar in HEY is never deleted.
- **Other time zones:** the globe opens a city search (in Spanish or English, accents optional, any IANA zone too); the week gains a column with that city's hours, picks show both times and warn when it's early or late there, and the message is written in their time with yours alongside. Default is your own zone.
- **Keyboard:** Esc closes; arrows or j/k pick an event, Enter opens it in HEY, u joins, w switches agenda/week, ←/→ change week, t goes back to today, c copies the event (or the proposal's message), p steps through proposals waiting for an answer.
- **Clashes:** confirmed events that overlap are marked in the card and the week (day-long holds and "maybe" events don't count).

It reads HEY through the [HEY CLI](https://github.com/basecamp/hey-cli) (`hey event week --json`) and stays current with `hey watch`. Calendar colors come from HEY's color names, mapped onto the current Omarchy theme.

## Install

```bash
git clone <this repo> ~/.config/omarchy/plugins/rodrigo.hey-calendar
omarchy bar put rodrigo.hey-calendar --before omarchy.elsewhen
omarchy restart shell   # needed after editing plugin QML
```

Requires `hey` signed in (`hey auth login`).

## Use

- Left click: agenda (or join, when a meeting with a link is starting). Right click: agenda. Middle click: refresh.
- `omarchy-shell rodrigo.hey-calendar toggle|open|week|close|refresh`, `step 1|-1` (what the scroll wheel does), `cycle` (agenda → week → closed), `join` (the meeting that's on or next), `glow`, `compose 2026-12-15T10:00 60`, `pick 2026-12-15T10:00 60` (adds a slot), `zone America/Mexico_City` (`""` for yours)
- Suggested keys (Hyprland `bindings.lua`): `o.bind("SUPER + ALT + C", "HEY Calendar", "omarchy-shell rodrigo.hey-calendar cycle")` and `o.bind("SUPER + ALT + J", "Join meeting", "omarchy-shell rodrigo.hey-calendar join")`
- `omarchy-shell rodrigo.hey-calendar preview 2026-12-07T12:20` pretends it is that time (for screenshots); `preview ""` goes back.

Proposals are kept in `~/.local/state/rodrigo.hey-calendar/proposals.json`; the holds themselves live in HEY.

## Settings

In the widget's entry in `~/.config/omarchy/shell.json`:

| key | default | |
|---|---|---|
| `meetingStart`, `meetingEnd` | `"10:00"`, `"18:00"` | your meeting hours, used for free gaps and shading |
| `meetingDays` | `[1,2,3,4,5]` | weekdays, 0 = Sunday |
| `lookaheadMinutes` | `180` | how far ahead the bar shows the next appointment |
| `soonMinutes` | `15` | when it starts counting down |
| `emoji` | `"auto"` | `"hide"` drops emoji from titles in the bar |
| `openWith` | `"app"` | `"browser"` opens events in the browser instead of the HEY web app |
| `timeFormat` | `"auto"` | `"24h"` or `"12h"`; auto follows the bar clock's format, then the language |
| `maxTitleWidth` | `220` | title width in the bar |
| `calendars` | `{}` | per calendar: `{"Gmail": {"color": "green"}, "FEN": {"hidden": true}}` |

## Languages

Follows the language picked in Omarchy (Setup › Region › Language), live, dates and times included. Ships English, Spanish, Portuguese (Portugal and Brazil), French, German, Italian, Dutch, Japanese and Simplified Chinese; other languages fall back to English text with their own date formats. Catalogs are in `i18n/`.

## Tests

```bash
TZ=America/Santiago node --test tests/
```

## Roadmap

- Proposals answered from the message itself (a booking link instead of a copied list).
- Other calendar sources besides HEY.

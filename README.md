# Heyday

```
           ██╗  ██╗███████╗██╗   ██╗██████╗  █████╗ ██╗   ██╗
           ██║  ██║██╔════╝╚██╗ ██╔╝██╔══██╗██╔══██╗╚██╗ ██╔╝
           ███████║█████╗   ╚████╔╝ ██║  ██║███████║ ╚████╔╝
           ██╔══██║██╔══╝    ╚██╔╝  ██║  ██║██╔══██║  ╚██╔╝
           ██║  ██║███████╗   ██║   ██████╔╝██║  ██║   ██║
           ╚═╝  ╚═╝╚══════╝   ╚═╝   ╚═════╝ ╚═╝  ╚═╝   ╚═╝

                                    │
                        \           │           /
                               ▄▄▄▄▄▄▄▄▄▄
                          ▄▄████████████████▄▄
                        ▄██████████████████████▄
                ── ──   ████████████████████████   ── ──
                        ▀██████████████████████▀
                          ▀▀████████████████▀▀
                               ▀▀▀▀▀▀▀▀▀▀
                        /           │           \
                                    │
    ┌────────┬────────┬────────┬────────┬────────┬────────┬────────┐
    │  mon   │  tue   │  wed   │  thu   │  fri   │  sat   │  sun   │
    ├────────┼────────┼────────┼────────┼────────┼────────┼────────┤
    │ ██████ │        │ ░░░░░░ │ ██████ │        │        │        │
    │        │ ░░░░░░ │ ██████ │        │ ██████ │        │        │
    │ ██████ │ ██████ │        │ ░░░░░░ │        │ ██████ │        │
    └────────┴────────┴────────┴────────┴────────┴────────┴────────┘

                       h o l d   t h e   d a t e
```

**Your HEY Calendar, in the [Omarchy](https://omarchy.org) bar.** The next
meeting at a glance, today's agenda one click away, and a week view where you
can offer someone a few times that stay *held* until they pick one.

![Heyday's week view: a proposal to Madrid waiting for an answer, its three held slots striped in the week](preview.png)

> Heyday is an unofficial, community plugin. It is not made by or affiliated
> with 37signals; HEY is their trademark. It talks to HEY only through
> 37signals' own [HEY CLI](https://github.com/basecamp/hey-cli), on your machine.

## Why

HEY Calendar lives in a browser tab. Heyday brings it to the bar, where you look
a hundred times a day anyway, so you know what's next without switching
windows, and can join a call from where you already are.

It also fixes a small, recurring mess. You email someone *"I could do Tuesday
at 11, Wednesday at 3 or Thursday at noon"*, and while you wait for their answer
those three hours look free in your calendar. You offer one of them to somebody
else, or book over it, and now two people are holding the same hour.
Heyday's **Propose** writes those times into your HEY *Maybe* calendar as
holds and counts them as busy everywhere; when the answer comes, one click
keeps the chosen time and releases the rest. If the other person is in another
city, it writes the message in their time zone and shows both clocks while you
pick.

## What it does

### In the bar

![The bar: "Design review · in 10 min"](docs/bar.png)

- **The next meeting**, with a countdown when it's close and how much is left
  while it's on. With nothing coming up it's just an icon.
- **The last ten minutes** before a start, a thin line under the title fills up
  in the calendar's color; when the meeting starts, the whole bar glows for a
  moment. Visual, not another notification.
- **Join**: the widget becomes a button when a meeting with a Meet, Zoom or
  Teams link is starting.
- **Scroll over it** to step through what's coming; it snaps back on its own.

### The agenda

<img src="docs/agenda.webp" alt="The agenda card: today and tomorrow, free gaps, a held slot waiting for an answer" width="520">

- Today and tomorrow, with the day as a strip, a line where *now* is, and the
  **free gaps** inside your meeting hours (click one to plan in it).
- Each event says whether it's **online or in person**; **clashes** are marked.
- An empty day still says so, with what comes next underneath: room to think
  is information too.

### The week, and planning in it

![Picking three slots for a call, read in New York time](docs/week-picks.png)

- Seven columns, meeting hours shaded, all-day events on top, free hours per day.
- **Pick time**: click free time (30, 45, 60 or 90 minutes a click) or drag;
  pick several. Name it, then choose a verb:
  - **Propose**: hold the slots on your Maybe calendar and copy a message
    listing them, ready to paste into an email or chat.
  - **Book**: one slot, straight onto your calendar, optionally inviting
    someone by email.
  - **Block**: keep the time for yourself (focus, errands, lunch).
- **The globe** opens a city search ("madrid", "sao paulo", "tokyo", or any
  IANA zone). The week gains a column with that city's hours, and every pick
  shows both times and warns when it's early or late over there. Your own zone
  is the default.

### Proposals stay taken

![A proposal waiting for an answer: three held slots, Confirm, invite, expiry, copy message](docs/week-proposal.png)

1. **Propose** three times to Lucía in Madrid. Heyday holds them in HEY and
   copies:

   ```
   Here are a few times that work for me (Madrid time, GMT+1):
   • Tuesday, December 1, 3:30 PM–4:30 PM (11:30 AM–12:30 PM in Santiago)
   • Wednesday, December 2, 7:00 PM–8:00 PM (3:00 PM–4:00 PM in Santiago)
   • Thursday, December 3, 4:00 PM–5:00 PM (12:00 PM–1:00 PM in Santiago)

   Would any of these work for you?
   ```

2. While you wait, the three slots are **striped** in the week, count as
   **busy** in free time and new picks, show in the agenda as *held, waiting for
   an answer*, and are never shown as your next meeting.
3. She answers Wednesday. **Confirm** it: it moves to your calendar under its
   real title (inviting her, if you typed her email) and the other two are
   released. Or **Release all** if it fell through.
4. If nobody answers, the holds stay until you decide; you can also have them
   released after 3 days or a week.

Because the holds are real HEY events, you see them on your phone and on HEY's
website too.

### Keyboard

| key | |
|---|---|
| <kbd>Esc</kbd> | close |
| <kbd>↑</kbd> <kbd>↓</kbd> or <kbd>j</kbd> <kbd>k</kbd> | pick an event; <kbd>Enter</kbd> opens it in HEY |
| <kbd>u</kbd> | join the picked (or current) meeting |
| <kbd>w</kbd> | agenda ↔ week |
| <kbd>←</kbd> <kbd>→</kbd> | previous / next week; <kbd>t</kbd> back to this week |
| <kbd>c</kbd> | copy the event, or the open proposal's message |
| <kbd>p</kbd> | step through proposals waiting for an answer |

## Requirements

- **Omarchy** with shell plugins (Omarchy 4 "Quattro" or later).
- A **HEY** account with HEY Calendar.
- The **HEY CLI**, signed in. It's in Omarchy's package repository:

  ```bash
  omarchy pkg add hey-cli
  hey auth login
  ```

Everything else it uses (`timedatectl`, `zdump`, `setpriv`, `timeout`) ships
with every Omarchy install.

If something is missing, Heyday says so instead of showing an empty calendar:
the card lists what's needed, with a link to HEY and the commands ready to
copy, and moves on by itself once they're done. Heyday never installs
anything; you run the commands.

<img src="docs/setup.png" alt="The setup card: a HEY account, the HEY CLI and signing in, with Try the demo and Setup guide" width="440">

## Install

```bash
omarchy plugin add https://github.com/lordyoyi/heyday.git --enable
```

It asks where in the bar to put it (it suggests next to the clock).

**Try it before connecting HEY.** *Try the demo* on the setup card (or the
command below) shows an invented week and a proposal; nothing is read from or
written to HEY, the agenda's footer says *Demo week* while it's on, and *Exit
demo* ends it:

```bash
omarchy-shell io.github.lordyoyi.heyday demo true    # and: demo false
```

**Suggested shortcuts**, in `~/.config/hypr/bindings.lua`:

```lua
o.bind("SUPER + ALT + C", "Heyday", "omarchy-shell io.github.lordyoyi.heyday cycle")  -- agenda → week → closed
o.bind("SUPER + ALT + J", "Join meeting", "omarchy-shell io.github.lordyoyi.heyday join")
```

## Update and remove

```bash
omarchy plugin update io.github.lordyoyi.heyday
```

To remove it, first release any proposal still waiting (their holds are events
in your Maybe calendar, and Heyday is what keeps track of them), then:

```bash
omarchy plugin remove io.github.lordyoyi.heyday
rm -r ~/.local/state/io.github.lordyoyi.heyday   # the list of proposals
```

and delete the two shortcut lines if you added them.

## Settings

In the widget's entry in `~/.config/omarchy/shell.json`:

| key | default | |
|---|---|---|
| `meetingStart`, `meetingEnd` | `"10:00"`, `"18:00"` | your meeting hours: free gaps, shading, free hours per day |
| `meetingDays` | `[1,2,3,4,5]` | weekdays, 0 = Sunday |
| `lookaheadMinutes` | `180` | how far ahead the bar shows the next meeting |
| `soonMinutes` | `15` | when the countdown starts |
| `startGlow` | `true` | the bar glows when a meeting starts |
| `emoji` | `"auto"` | `"hide"` drops emoji from titles in the bar |
| `openWith` | `"app"` | `"browser"` opens events in the browser instead of the HEY web app |
| `timeFormat` | `"auto"` | `"24h"` or `"12h"`; auto follows the bar clock, then the language |
| `maxTitleWidth` | `220` | title width in the bar |
| `calendars` | `{}` | per calendar, by name: `{"Work": {"color": "blue"}, "Holidays": {"hidden": true}}` |

## Privacy, and what it runs

Heyday has no server and makes no network requests of its own. Everything goes
through the `hey` command on your machine, with your own login. Every `hey`
call runs under `setpriv --pdeathsig` (so none outlives the shell), and all
but the long-lived `hey watch` under `timeout` (so none can hang):

| command | when |
|---|---|
| `hey event week --json`, `hey watch` | reading this week and next, and staying current |
| `hey calendar list --json` | finding where events can go, and your Maybe calendar |
| `hey event add` | **Book**, **Block**, and the holds of **Propose** |
| `hey event week <date> --json`, then `hey event edit <id> --calendar … --title …` | **Confirm**: only if HEY still has it as that hold, at that time, it moves to your calendar |
| `hey event week <date> --json`, then `hey event delete <id>` | releasing holds: each is checked first, and deleted only if HEY still has it on a Maybe calendar at the time it was held; after confirming, only once the confirmation is saved |
| `hey auth login`, in a terminal (`omarchy-launch-floating-terminal-with-presentation`) | **Sign in** on the setup card, when you click it |
| `timedatectl`, `zdump`, `date` | your time zone, and the clocks of other cities |
| `install -d -m 700`, `find … -exec chmod 600`, `id -u`, `find … -printf` | making the proposals folder private, and checking it is, before it's read or written |
| `omarchy-launch-webapp`, or your browser | **Open in HEY**, **Join**, hey.com and the setup guide, only when you click |

The list of open proposals is a small JSON file in
`~/.local/state/io.github.lordyoyi.heyday/`, readable only by you (the folder
is 0700, the file 0600). Heyday checks that before reading or writing it; if
the folder isn't yours and private, proposals pause and the card says so.
Links (Join, Open in HEY) open only when you click them, and text from HEY is
always shown as plain text.

## Languages

Follows the language picked in Omarchy (Setup › Region › Language), live, dates
and times included: English, Spanish, Portuguese (Portugal and Brazil), French,
German, Italian, Dutch, Japanese and Simplified Chinese. The proposal message
can be switched to English with one click. Other languages fall back to English
text with their own date formats. The catalogs are in `i18n/`, and new ones are
welcome.

## Development

```bash
TZ=America/Santiago node --test tests/*.test.js   # the logic: parsing, free time, holds, zones, messages
omarchy restart shell                    # after editing QML
omarchy-shell io.github.lordyoyi.heyday preview 2026-12-07T10:50   # pretend it's that time; preview "" to stop
omarchy-shell io.github.lordyoyi.heyday setup missing               # show the setup card (or signedout); setup "" to stop
```

`Model.js` is plain JavaScript with no Qt in it, so Node tests it.
`Service.qml` runs one `hey watch` for every bar, keeps the weeks and the
proposals, and queues the `hey` commands. `BarWidget.qml` is the pill and the
card; `AgendaView.qml`, `WeekView.qml` and `Planner.qml` (the side panel) are
what's inside.

## License

[MIT](LICENSE) © 2026 Rodrigo Rojo

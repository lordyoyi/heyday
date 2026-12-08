// Pure logic for Heyday, the HEY Calendar widget: parsing `hey event week --json`,
// choosing what the bar shows, building the agenda and laying out the week.
// No QML in here, so node can test it (tests/model.test.js).

var MINUTE = 60 * 1000
var HOUR = 60 * MINUTE
var DAY = 24 * HOUR

var maxEventsPerWeek = 400
var maxTitleLength = 300
var maxTextLength = 300
var maxOutputLength = 4 * 1024 * 1024

// ---------- small helpers ----------

function str(value, limit) {
  if (value === undefined || value === null) return ""
  var s = String(value)
  var max = limit || maxTextLength
  return s.length > max ? s.substring(0, max) : s
}

function cleanText(value, limit) {
  return str(value, limit).replace(/[\u0000-\u001f\u007f]+/g, " ").replace(/\s+/g, " ").trim()
}

function pad2(n) { return (n < 10 ? "0" : "") + n }

function isHttpsUrl(value) {
  var s = str(value, 2000).trim()
  return /^https:\/\/[^\s<>"']+$/.test(s) ? s : ""
}

// Local-midnight of the day `ms` falls in.
function dayStart(ms) {
  var d = new Date(ms)
  d.setHours(0, 0, 0, 0)
  return d.getTime()
}

function addDays(ms, n) {
  var d = new Date(ms)
  d.setDate(d.getDate() + n)
  return d.getTime()
}

// Monday 00:00 of the week `ms` falls in (HEY's weeks run Monday to Sunday).
function weekStart(ms) {
  var start = dayStart(ms)
  var dow = new Date(start).getDay() // 0 = Sunday
  return addDays(start, dow === 0 ? -6 : 1 - dow)
}

function dateKey(ms) {
  var d = new Date(ms)
  return d.getFullYear() + "-" + pad2(d.getMonth() + 1) + "-" + pad2(d.getDate())
}

function hm(ms) {
  var d = new Date(ms)
  return pad2(d.getHours()) + ":" + pad2(d.getMinutes())
}

// "HH:MM" -> minutes after midnight, or fallback.
function parseClock(value, fallback) {
  var m = /^(\d{1,2}):(\d{2})$/.exec(String(value || "").trim())
  if (!m) return fallback
  var h = Number(m[1]), min = Number(m[2])
  if (h > 24 || min > 59) return fallback
  return Math.min(24 * 60, h * 60 + min)
}

// Meeting-hours settings, validated: { start, end } in minutes, days as
// JS weekday numbers (0 = Sunday).
function meetingHours(settings) {
  var s = settings || {}
  var start = parseClock(s.meetingStart, 10 * 60)
  var end = parseClock(s.meetingEnd, 18 * 60)
  if (end <= start) { start = 10 * 60; end = 18 * 60 }
  var days = [1, 2, 3, 4, 5]
  if (Array.isArray(s.meetingDays)) {
    var picked = []
    for (var i = 0; i < s.meetingDays.length && i < 7; i++) {
      var n = Number(s.meetingDays[i])
      if (n >= 0 && n <= 6 && picked.indexOf(n) === -1) picked.push(n)
    }
    if (picked.length > 0) days = picked
  }
  return { start: start, end: end, days: days }
}

// ---------- emoji ----------

function isEmojiCodePoint(cp) {
  return (cp >= 0x1F000 && cp <= 0x1FAFF)   // pictographs, emoticons, transport, flags, skin tones
    || (cp >= 0x2600 && cp <= 0x27BF)       // misc symbols, dingbats
    || (cp >= 0x2B00 && cp <= 0x2BFF)       // arrows, stars
    || (cp >= 0x2300 && cp <= 0x23FF)       // watch, hourglass, keyboard
    || (cp >= 0x2190 && cp <= 0x21FF)       // arrows
    || cp === 0x00A9 || cp === 0x00AE || cp === 0x203C || cp === 0x2049 || cp === 0x2122 || cp === 0x2139
}

function isEmojiJoiner(cp) {
  return cp === 0x200D || cp === 0xFE0F || cp === 0xFE0E || cp === 0x20E3
    || (cp >= 0xE0020 && cp <= 0xE007F) // tag sequences
}

// Splits a leading run of emoji off a title: "🎭 Impro" -> { emoji: "🎭", text: "Impro" }.
function splitEmoji(title) {
  var s = String(title || "")
  var i = 0
  var sawEmoji = false
  while (i < s.length) {
    var cp = s.codePointAt(i)
    if (isEmojiCodePoint(cp)) sawEmoji = true
    else if (!(sawEmoji && isEmojiJoiner(cp))) break
    i += cp > 0xFFFF ? 2 : 1
  }
  if (!sawEmoji) return { emoji: "", text: s.trim() }
  var rest = s.substring(i).trim()
  // A title that is only emoji keeps them as its text.
  if (rest === "") return { emoji: "", text: s.trim() }
  return { emoji: s.substring(0, i).trim(), text: rest }
}

// ---------- parsing ----------

function heyEventUrl(raw) {
  var edit = isHttpsUrl(raw.edit_url)
  var m = /^(https:\/\/app\.hey\.com\/calendar\/events\/\d+)\/edit$/.exec(edit)
  if (m) return m[1]
  return "https://app.hey.com/calendar"
}

function joinUrl(raw) {
  if (raw.join_link && typeof raw.join_link === "object") {
    var j = isHttpsUrl(raw.join_link.url)
    if (j) return j
  }
  var u = isHttpsUrl(raw.url)
  if (u) return u
  // A bare meeting link pasted as the location.
  var loc = isHttpsUrl(raw.location)
  return loc
}

function joinLabel(url) {
  if (/meet\.google\.com/.test(url)) return "Meet"
  if (/teams\.(microsoft|live)\.com/.test(url)) return "Teams"
  if (/zoom\.us/.test(url)) return "Zoom"
  if (/riverside\.(com|fm)/.test(url)) return "Riverside"
  return ""
}

// Attendance that is not a yes. HEY reports accepted for your own events and
// for invitations you said yes to; anything else (maybe, pending…) is
// tentative, and declined events are dropped.
function attendanceState(raw) {
  var status = cleanText(raw.attendance_status, 40).toLowerCase()
  if (status === "declined" || status === "no") return "declined"
  if (raw.calendar && raw.calendar.kind === "maybe") return "tentative"
  if (status === "" || status === "accepted" || status === "yes" || status === "organizer") return "confirmed"
  return "tentative"
}

function normalizeEvent(raw) {
  if (!raw || typeof raw !== "object") return null
  var start = Date.parse(raw.starts_at)
  var end = Date.parse(raw.ends_at)
  if (!isFinite(start)) return null
  if (!isFinite(end) || end < start) end = start
  var attendance = attendanceState(raw)
  if (attendance === "declined") return null

  var title = cleanText(raw.title || raw.summary, maxTitleLength)
  var parts = splitEmoji(title)
  var calendar = raw.calendar && typeof raw.calendar === "object" ? raw.calendar : {}
  var allDay = end === start && /T00:00:00(\.0+)?Z$/.test(String(raw.starts_at))
  var join = joinUrl(raw)
  var location = cleanText(raw.location, 200)
  if (isHttpsUrl(location)) location = ""

  var startMs = start, endMs = end
  if (allDay) {
    // HEY writes all-day events as a zero-length instant at UTC midnight of
    // their date: re-anchor them on that date in local time.
    var d = new Date(start)
    startMs = new Date(d.getUTCFullYear(), d.getUTCMonth(), d.getUTCDate()).getTime()
    endMs = addDays(startMs, 1)
  }

  return {
    id: cleanText(raw.occurrence_id || raw.id, 80) + "@" + start,
    title: title || "—",
    emoji: parts.emoji,
    text: parts.text || title || "—",
    start: startMs,
    end: endMs,
    allDay: allDay,
    tentative: attendance === "tentative",
    eventId: cleanText(raw.id, 40),
    calendarId: cleanText(calendar.id, 40),
    calendarKind: cleanText(calendar.kind, 20),
    held: false,
    calendarName: cleanText(calendar.name, 80),
    calendarColor: cleanText(calendar.color, 30).toLowerCase(),
    location: location,
    joinUrl: join,
    joinLabel: joinLabel(join),
    heyUrl: heyEventUrl(raw)
  }
}

// One event can come once per calendar that holds it (an invitation you
// were sent twice, say): keep the first of each title + time.
function dedupe(events) {
  var seen = {}
  var out = []
  for (var i = 0; i < events.length; i++) {
    var e = events[i]
    var key = e.title + "|" + e.start + "|" + e.end
    if (seen[key]) continue
    seen[key] = true
    out.push(e)
  }
  return out
}

function sortEvents(events) {
  return events.slice().sort(function(a, b) {
    if (a.allDay !== b.allDay) return a.allDay ? -1 : 1
    if (a.start !== b.start) return a.start - b.start
    return (b.end - b.start) - (a.end - a.start)
  })
}

// Parses `hey event week --json`. Returns { ok, events, error }.
function parseWeek(text) {
  var source = String(text || "")
  if (source.length > maxOutputLength) return { ok: false, events: [], error: "HEY answered with too much data" }
  var value
  try { value = JSON.parse(source) } catch (e) { return { ok: false, events: [], error: "HEY answered with something that is not JSON" } }
  if (!value || value.ok === false) {
    var message = value && value.error ? cleanText(value.error.message || value.error, 200) : "HEY could not read the calendar"
    return { ok: false, events: [], error: message }
  }
  var data = Array.isArray(value.data) ? value.data : []
  var events = []
  for (var i = 0; i < data.length && events.length < maxEventsPerWeek; i++) {
    var e = normalizeEvent(data[i])
    if (e) events.push(e)
  }
  return { ok: true, events: sortEvents(dedupe(events)), error: "" }
}

// Error text from a failed CLI run: the JSON envelope's message when there is one.
function failureText(stdout, stderr) {
  var sources = [stdout, stderr]
  for (var i = 0; i < sources.length; i++) {
    try {
      var v = JSON.parse(String(sources[i] || ""))
      if (v && v.error) return cleanText(v.error.message || v.error, 200)
    } catch (e) {}
  }
  var raw = cleanText(stderr || stdout, 200)
  return raw || "HEY could not read the calendar"
}

function isAuthFailure(stdout, stderr) {
  var text = (String(stdout || "") + " " + String(stderr || "")).toLowerCase()
  return text.indexOf("not logged in") !== -1 || text.indexOf("unauthorized") !== -1
    || text.indexOf("\"auth") !== -1 || text.indexOf("hey auth login") !== -1
}

// ---------- the bar ----------

// What the widget shows now:
//   idle  – nothing within the lookahead
//   next  – the next event, within the lookahead
//   soon  – one starts within `soon` minutes
//   join  – one with a meeting link starts now (from 2 min before to 10 min after)
//   now   – one is happening
// Confirmed events win over tentative ones; all-day events never take the bar.
function barState(events, nowMs, options) {
  var opts = options || {}
  var lookahead = (opts.lookaheadMinutes > 0 ? opts.lookaheadMinutes : 180) * MINUTE
  var soon = (opts.soonMinutes > 0 ? opts.soonMinutes : 15) * MINUTE
  var timed = []
  for (var i = 0; i < events.length; i++) if (!events[i].allDay && !events[i].held) timed.push(events[i])

  function pick(list) {
    var join = null, upcoming = null, current = null
    for (var j = 0; j < list.length; j++) {
      var e = list[j]
      if (e.joinUrl && nowMs >= e.start - 2 * MINUTE && nowMs <= e.start + 10 * MINUTE && nowMs < e.end) {
        if (!join) join = e
      }
      if (e.start > nowMs && (!upcoming || e.start < upcoming.start)) upcoming = e
      if (e.start <= nowMs && nowMs < e.end && (!current || e.start > current.start)) current = e
    }
    if (join) return { kind: "join", event: join }
    if (upcoming && upcoming.start - nowMs <= soon) return { kind: "soon", event: upcoming }
    if (current) return { kind: "now", event: current }
    if (upcoming && upcoming.start - nowMs <= lookahead) return { kind: "next", event: upcoming }
    return null
  }

  var confirmed = [], tentative = []
  for (var k = 0; k < timed.length; k++) (timed[k].tentative ? tentative : confirmed).push(timed[k])
  var state = pick(confirmed) || pick(tentative) || { kind: "idle", event: null }
  var e = state.event
  state.minutesToStart = e ? Math.max(0, Math.ceil((e.start - nowMs) / MINUTE)) : 0
  state.minutesLeft = e ? Math.max(0, Math.ceil((e.end - nowMs) / MINUTE)) : 0
  state.progress = e && e.end > e.start ? Math.min(1, Math.max(0, (nowMs - e.start) / (e.end - e.start))) : 0
  return state
}

// "1 h 20 min", "45 min", "3 h". `fmt` carries the language's patterns
// ({ min: "%1 min", h: "%1 h", hm: "%1 h %2 min" }).
function duration(minutes, fmt) {
  var f = fmt || { min: "%1 min", h: "%1 h", hm: "%1 h %2 min" }
  var m = Math.max(0, Math.round(minutes))
  if (m < 60) return String(f.min).replace("%1", m)
  var h = Math.floor(m / 60), r = m % 60
  return r === 0 ? String(f.h).replace("%1", h) : String(f.hm).replace("%1", h).replace("%2", r)
}

// Strips the year from a Qt date format: "dddd, MMMM d, yyyy" -> "dddd, MMMM d",
// "dddd, d 'de' MMMM 'de' yyyy" -> "dddd, d 'de' MMMM", "yyyy年M月d日dddd" -> "M月d日dddd".
function withoutYear(format) {
  return String(format || "")
    .replace(/[\s,]*(?:'[^']*'\s*)?y+(?:\s*[年년])?[\s,.]*/g, " ")
    .replace(/\s+/g, " ").trim()
}

// Strips the weekday too, and shortens the month: "d MMM", "MMM d", "M月d日".
function monthDayFormat(format) {
  return withoutYear(format)
    .replace(/[\s,]*d{3,4}[\s,]*/g, " ")
    .replace(/M{4}/g, "MMM")
    .replace(/\s+/g, " ").trim()
}

// 12- or 24-hour from a Qt time or date-time format ("HH:mm" vs "h:mm AP").
function uses24h(format) {
  var f = String(format || "").replace(/'[^']*'/g, "")
  if (/H/.test(f)) return true
  if (/h/.test(f)) return false
  return null
}

// ---------- the agenda ----------

function eventsOnDay(events, dayMs) {
  var start = dayStart(dayMs), end = addDays(start, 1)
  var out = []
  for (var i = 0; i < events.length; i++) {
    var e = events[i]
    if (e.allDay ? e.start === start : (e.start < end && e.end > start && !(e.end === start))) out.push(e)
  }
  return sortEvents(out)
}

function isMeetingDay(dayMs, hours) {
  return hours.days.indexOf(new Date(dayMs).getDay()) !== -1
}

// Free stretches of at least `minMinutes` inside the day's meeting hours.
function freeSlots(events, dayMs, hours, minMinutes) {
  if (!isMeetingDay(dayMs, hours)) return []
  var day = dayStart(dayMs)
  var from = day + hours.start * MINUTE
  var to = day + hours.end * MINUTE
  var busy = []
  for (var i = 0; i < events.length; i++) {
    var e = events[i]
    if (e.allDay || (e.tentative && !e.held)) continue
    var s = Math.max(e.start, from), t = Math.min(e.end, to)
    if (t > s) busy.push([s, t])
  }
  busy.sort(function(a, b) { return a[0] - b[0] })
  var slots = []
  var cursor = from
  var min = (minMinutes || 30) * MINUTE
  for (var j = 0; j < busy.length; j++) {
    if (busy[j][0] - cursor >= min) slots.push({ start: cursor, end: busy[j][0] })
    cursor = Math.max(cursor, busy[j][1])
  }
  if (to - cursor >= min) slots.push({ start: cursor, end: to })
  return slots
}

function freeMinutes(events, dayMs, hours) {
  var slots = freeSlots(events, dayMs, hours, 1)
  var total = 0
  for (var i = 0; i < slots.length; i++) total += slots[i].end - slots[i].start
  return Math.round(total / MINUTE)
}

// Busy minutes inside meeting hours (confirmed, timed events).
function busyMinutes(events, dayMs, hours) {
  if (!isMeetingDay(dayMs, hours)) return 0
  return (hours.end - hours.start) - freeMinutes(events, dayMs, hours)
}

// Rows for one day of the agenda: events, free gaps inside meeting hours
// and, on today, the "now" line. Each row: { kind: "event"|"gap"|"now", ... }.
function agendaRows(events, dayMs, nowMs, hours) {
  var dayEvents = eventsOnDay(events, dayMs)
  var items = []
  for (var i = 0; i < dayEvents.length; i++) {
    var e = dayEvents[i]
    items.push({ kind: "event", at: e.allDay ? dayStart(dayMs) - 1 : e.start, event: e,
                 past: !e.allDay && e.end <= nowMs, current: !e.allDay && e.start <= nowMs && nowMs < e.end,
                 startsBeforeDay: !e.allDay && e.start < dayStart(dayMs), endsAfterDay: !e.allDay && e.end > addDays(dayStart(dayMs), 1) })
  }
  var slots = freeSlots(dayEvents, dayMs, hours, 30)
  for (var j = 0; j < slots.length; j++) {
    if (slots[j].end <= nowMs) continue
    var s = Math.max(slots[j].start, nowMs)
    if (slots[j].end - s < 30 * MINUTE) continue
    items.push({ kind: "gap", at: s, start: s, end: slots[j].end, minutes: Math.round((slots[j].end - s) / MINUTE) })
  }
  var today = dayStart(nowMs) === dayStart(dayMs)
  if (today) items.push({ kind: "now", at: nowMs })
  items.sort(function(a, b) {
    if (a.at !== b.at) return a.at - b.at
    var order = { event: 0, now: 1, gap: 2 }
    return order[a.kind] - order[b.kind]
  })
  // A "now" line with nothing after it adds nothing.
  if (today && items.length > 0 && items[items.length - 1].kind === "now") items.pop()
  return items
}

// ---------- what kind of meeting, and clashes ----------

// "online" (a meeting link, or a location that names a video service),
// "place" (an address or room), or "" when HEY says nothing.
function meetingKind(event) {
  if (!event) return ""
  if (event.joinUrl) return "online"
  var loc = String(event.location || "")
  if (loc === "") return ""
  if (/teams|google meet|meet\.google|zoom|webex|riverside|whereby|jitsi|online|virtual|videollamada|videoconf/i.test(loc)) return "online"
  return "place"
}

// Confirmed, timed events that overlap another one: id -> [titles it clashes with].
// Day-long blocks (12 h or more) are holds, not clashes.
function conflicts(events) {
  var list = []
  for (var i = 0; i < events.length; i++) {
    var e = events[i]
    if (e.allDay || e.tentative || e.end <= e.start || e.end - e.start >= 12 * HOUR) continue
    list.push(e)
  }
  list.sort(function(a, b) { return a.start - b.start })
  var out = {}
  for (var j = 0; j < list.length; j++) {
    for (var k = j + 1; k < list.length && list[k].start < list[j].end; k++) {
      var a = list[j], b = list[k]
      ;(out[a.id] = out[a.id] || []).push(b.title)
      ;(out[b.id] = out[b.id] || []).push(a.title)
    }
  }
  return out
}

// The first timed event that starts at or after `ms`, or null.
function nextEventAfter(events, ms) {
  var best = null
  for (var i = 0; i < events.length; i++) {
    var e = events[i]
    if (e.allDay || e.start < ms) continue
    if (!best || e.start < best.start) best = e
  }
  return best
}

// Timed events still to come or under way, soonest first.
function upcoming(events, nowMs, limit) {
  var out = []
  for (var i = 0; i < events.length; i++) {
    var e = events[i]
    if (!e.allDay && e.end > nowMs) out.push(e)
  }
  out.sort(function(a, b) { return a.start - b.start })
  return out.slice(0, limit || 20)
}

// One day as a strip: meeting hours widened to fit the day's events, with the
// busy stretches, the meeting band and "now" as fractions of its width.
function dayStrip(events, dayMs, hours, nowMs) {
  var day = dayStart(dayMs)
  var list = eventsOnDay(events, day)
  var first = hours.start, last = hours.end
  for (var i = 0; i < list.length; i++) {
    var e = list[i]
    if (e.allDay) continue
    first = Math.min(first, Math.max(0, (Math.max(e.start, day) - day) / MINUTE))
    last = Math.max(last, Math.min(24 * 60, (Math.min(e.end, addDays(day, 1)) - day) / MINUTE))
  }
  first = Math.floor(first / 60) * 60
  last = Math.ceil(last / 60) * 60
  var from = day + first * MINUTE, to = day + last * MINUTE, span = to - from
  var segments = []
  for (var j = 0; j < list.length; j++) {
    var ev = list[j]
    if (ev.allDay) continue
    var a = Math.max(ev.start, from), b = Math.min(ev.end, to)
    if (b <= a) continue
    segments.push({ event: ev, a: (a - from) / span, b: (b - from) / span })
  }
  var meetingDay = isMeetingDay(day, hours)
  return {
    from: from, to: to, segments: segments,
    bandA: meetingDay ? (day + hours.start * MINUTE - from) / span : 0,
    bandB: meetingDay ? (day + hours.end * MINUTE - from) / span : 0,
    now: nowMs >= from && nowMs <= to ? (nowMs - from) / span : -1
  }
}

// ---------- making events ----------

// Calendars an event can go on: ordinary, yours, not synced in from outside.
function writableCalendars(text) {
  var parsed
  try { parsed = JSON.parse(String(text || "")) } catch (e) { return [] }
  var list = parsed && Array.isArray(parsed.data) ? parsed.data : (Array.isArray(parsed) ? parsed : [])
  var out = []
  for (var i = 0; i < list.length && out.length < 30; i++) {
    var c = list[i]
    if (!c || c.kind !== "normal" || c.owned !== true || c.external === true) continue
    var name = cleanText(c.name, 60)
    if (name === "" || !isFinite(Number(c.id))) continue
    out.push({ id: Number(c.id), name: name, color: str(c.color) })
  }
  return out
}

function validTimeZone(tz) {
  return typeof tz === "string" && tz.length < 64 && /^[A-Za-z][A-Za-z0-9_+\-]*(\/[A-Za-z0-9_+\-]+){0,2}$/.test(tz)
}

// A title as typed: one line, no control characters, not too long.
function cleanTitle(title) {
  return String(title || "").replace(/[\u0000-\u001f\u007f]+/g, " ").replace(/\s+/g, " ").trim().slice(0, 200)
}

// argv for `hey event add`; null when something is off. Never goes through a shell.
function addEventCommand(opts) {
  var title = cleanTitle(opts && opts.title)
  var start = Number(opts && opts.start), end = Number(opts && opts.end)
  if (title === "" || !isFinite(start) || !isFinite(end) || end <= start || end - start > 24 * HOUR) return null
  var cmd = ["setpriv", "--pdeathsig", "TERM", "timeout", "40", "hey", "event", "add",
    "--title", title, "--starts-on", dateKey(start), "--start-time", hm(start), "--end-time", hm(end)]
  if (dateKey(end) !== dateKey(start)) cmd.push("--ends-on", dateKey(end))
  if (opts.calendarId !== undefined && opts.calendarId !== null && isFinite(Number(opts.calendarId))) cmd.push("--calendar", String(Math.round(Number(opts.calendarId))))
  if (validTimeZone(opts.timeZone)) cmd.push("--time-zone", opts.timeZone)
  if (validEmail(opts.invite)) cmd.push("--invite", String(opts.invite).trim())
  cmd.push("--json")
  return cmd
}

function validEmail(text) {
  var s = String(text || "").trim()
  return s.length > 3 && s.length < 200 && /^[^\s@,;<>"']+@[^\s@,;<>"']+\.[^\s@,;<>"']+$/.test(s)
}

function validEventId(id) { return /^[0-9]{1,20}$/.test(String(id || "")) }

// Move a hold onto a real calendar under its final title (and invite someone).
function confirmCommand(opts) {
  if (!validEventId(opts.eventId)) return null
  var cmd = ["setpriv", "--pdeathsig", "TERM", "timeout", "60", "hey", "event", "edit", String(opts.eventId)]
  if (validDate(opts.date)) cmd.push(opts.date)
  if (opts.calendarId !== undefined && opts.calendarId !== null && isFinite(Number(opts.calendarId))) cmd.push("--calendar", String(Math.round(Number(opts.calendarId))))
  var title = cleanTitle(opts.title)
  if (title !== "") cmd.push("--title", title)
  if (validEmail(opts.invite)) cmd.push("--invite", String(opts.invite).trim())
  cmd.push("--json")
  return cmd
}

function deleteCommand(eventId) {
  if (!validEventId(eventId)) return null
  return ["setpriv", "--pdeathsig", "TERM", "timeout", "60", "hey", "event", "delete", String(eventId), "--json"]
}

// The new event's id from `hey event add --json`, whatever the envelope.
function createdEventId(text) {
  var parsed
  try { parsed = JSON.parse(String(text || "")) } catch (e) { return "" }
  var candidates = [parsed && parsed.data, parsed && parsed.data && parsed.data.event, parsed && parsed.event, parsed]
  for (var i = 0; i < candidates.length; i++) {
    var c = candidates[i]
    if (c && typeof c === "object" && validEventId(c.id)) return String(c.id)
  }
  return ""
}

// Where holds go: the Maybe calendar you use (the one touched last); an
// account can have one per address, and HEY hides the ones left unused.
function holdCalendar(text) {
  var parsed
  try { parsed = JSON.parse(String(text || "")) } catch (e) { return null }
  var list = parsed && Array.isArray(parsed.data) ? parsed.data : []
  var best = null, bestAt = -1
  for (var j = 0; j < list.length; j++) {
    var c = list[j]
    if (!c || c.kind !== "maybe" || c.owned !== true || !isFinite(Number(c.id))) continue
    var at = Date.parse(c.updated_at)
    if (!isFinite(at)) at = 0
    if (best === null || at > bestAt) { best = Number(c.id); bestAt = at }
  }
  return best
}

// Round down to a step of `minutes` on the local clock.
function snap(ms, minutes) {
  var day = dayStart(ms), step = minutes * MINUTE
  return day + Math.floor((ms - day) / step) * step
}

// A draft from a click: an hour from the clicked half hour, cut short by the
// next confirmed event that day (never under 30 min).
function draftAt(events, ms, minutes) {
  var start = snap(ms, 30), end = start + (minutes || 60) * MINUTE
  for (var i = 0; i < events.length; i++) {
    var e = events[i]
    if (e.allDay || (e.tentative && !e.held) || e.end - e.start >= 12 * HOUR) continue
    if (e.start > start && e.start < end) end = e.start
  }
  if (end - start < 30 * MINUTE) end = start + 30 * MINUTE
  return { start: start, end: end }
}

// 0..1 over the last `minutes` before a start; -1 outside that stretch.
function countdownFill(startMs, nowMs, minutes) {
  var left = startMs - nowMs, span = (minutes || 10) * MINUTE
  if (left <= 0 || left > span) return -1
  return 1 - left / span
}

// ---------- proposals: times offered and held until one is confirmed ----------

// The state file: { v: 1, proposals: [...], recentZones: [...] }.
function parseProposals(text) {
  var parsed
  try { parsed = JSON.parse(String(text || "")) } catch (e) { parsed = null }
  var out = { proposals: [], recentZones: [] }
  if (!parsed || typeof parsed !== "object") return out
  var list = Array.isArray(parsed.proposals) ? parsed.proposals : []
  for (var i = 0; i < list.length && out.proposals.length < 50; i++) {
    var p = list[i]
    if (!p || typeof p !== "object") continue
    var holds = []
    var hs = Array.isArray(p.holds) ? p.holds : []
    for (var j = 0; j < hs.length && holds.length < 12; j++) {
      var h = hs[j]
      if (!h || !isFinite(Number(h.start)) || !isFinite(Number(h.end))) continue
      if (Number(h.end) <= Number(h.start) || Number(h.end) - Number(h.start) > 24 * HOUR) continue
      holds.push({ eventId: validEventId(h.eventId) ? String(h.eventId) : "", start: Number(h.start), end: Number(h.end) })
    }
    if (holds.length === 0) continue
    out.proposals.push({
      id: cleanText(p.id, 40) || ("p" + i),
      title: cleanTitle(p.title) || "—",
      holdTitle: cleanTitle(p.holdTitle),
      created: isFinite(Number(p.created)) ? Number(p.created) : 0,
      expiry: ["never", "3d", "7d"].indexOf(p.expiry) >= 0 ? p.expiry : "never",
      zone: validTimeZone(p.zone) ? p.zone : "",
      calendarId: p.calendarId !== null && p.calendarId !== undefined && p.calendarId !== "" && isFinite(Number(p.calendarId)) ? Number(p.calendarId) : null,
      holds: holds
    })
  }
  var zones = Array.isArray(parsed.recentZones) ? parsed.recentZones : []
  for (var k = 0; k < zones.length && out.recentZones.length < 6; k++) if (validTimeZone(zones[k])) out.recentZones.push(zones[k])
  return out
}

function serializeProposals(proposals, recentZones) {
  return JSON.stringify({ v: 1, proposals: proposals || [], recentZones: recentZones || [] }, null, 2) + "\n"
}

function sameTitle(a, b) { return cleanTitle(a) !== "" && cleanTitle(a) === cleanTitle(b) }

// Which proposal hold an event is: by its HEY id, or by its time when the id is
// unknown. Only on a Maybe calendar: a hold moved to a real calendar is a meeting.
function holdFor(event, proposals) {
  if (event.calendarKind !== "maybe") return null
  for (var i = 0; i < proposals.length; i++) {
    var p = proposals[i]
    for (var j = 0; j < p.holds.length; j++) {
      var h = p.holds[j]
      if (h.eventId !== "" && h.eventId === event.eventId) return { proposal: p, index: j }
      if (h.eventId === "" && event.start === h.start && event.end === h.end && sameTitle(event.title, p.holdTitle || p.title)) return { proposal: p, index: j }
    }
  }
  return null
}

// Events with the held ones marked: they count as busy, never as the next meeting.
function markHeld(events, proposals) {
  if (!proposals || proposals.length === 0) return events
  var out = []
  for (var i = 0; i < events.length; i++) {
    var e = events[i]
    var hit = holdFor(e, proposals)
    if (!hit) { out.push(e); continue }
    var copy = {}
    for (var k in e) copy[k] = e[k]
    copy.held = true
    copy.proposalId = hit.proposal.id
    out.push(copy)
  }
  return out
}

// Events plus the holds HEY hasn't shown yet (just made, or in a week not
// loaded), drawn from the proposals themselves: a held slot is never free.
function withHolds(events, proposals, fromMs, toMs) {
  var marked = markHeld(events, proposals)
  if (!proposals || proposals.length === 0) return marked
  var out = marked.slice()
  for (var i = 0; i < proposals.length; i++) {
    var p = proposals[i]
    for (var j = 0; j < p.holds.length; j++) {
      var h = p.holds[j]
      if (fromMs !== undefined && (h.end <= fromMs || h.start >= toMs)) continue
      var seen = false
      for (var k = 0; k < marked.length; k++) {
        var e = marked[k]
        if (e.held && e.proposalId === p.id && e.start === h.start && e.end === h.end) { seen = true; break }
      }
      if (seen) continue
      out.push({
        id: "hold:" + p.id + ":" + j, eventId: h.eventId, title: p.holdTitle || p.title, emoji: "", text: p.holdTitle || p.title,
        start: h.start, end: h.end, allDay: false, tentative: true, held: true, proposalId: p.id,
        calendarId: "", calendarKind: "maybe", calendarName: "Maybe", calendarColor: "", location: "", joinUrl: "", joinLabel: "", heyUrl: ""
      })
    }
  }
  out.sort(function(a, b) { return a.start - b.start })
  return out
}

function expiryMs(expiry) { return expiry === "3d" ? 3 * DAY : (expiry === "7d" ? 7 * DAY : 0) }

function proposalExpired(p, nowMs) {
  var span = expiryMs(p.expiry)
  return span > 0 && p.created > 0 && nowMs >= p.created + span
}

// ---------- releasing holds safely ----------

// What HEY says right now about one hold, from `hey event week --json` for the
// week it falls in: "maybe" (still a hold: safe to delete), "moved" (it is on
// another calendar now: someone confirmed it in HEY, never delete it), "absent"
// (not in that week any more: deleted or moved to another day, so not ours to
// touch) or "unknown" (HEY couldn't be read: don't delete, try again later).
// hold (optional) { start, end }: HEY's event must still be at that time, or
// it counts as "moved" (the user rescheduled or reused it) and is left alone.
function holdState(text, eventId, hold) {
  var id = String(eventId || "")
  if (!validEventId(id)) return "unknown"
  var source = String(text || "")
  if (source.length > maxOutputLength) return "unknown"
  var value
  try { value = JSON.parse(source) } catch (e) { return "unknown" }
  if (!value || value.ok === false || !Array.isArray(value.data)) return "unknown"
  var found = false
  for (var i = 0; i < value.data.length; i++) {
    var raw = value.data[i]
    if (!raw || String(raw.id) !== id) continue
    var kind = raw.calendar && typeof raw.calendar === "object" ? String(raw.calendar.kind || "") : ""
    if (kind !== "maybe") return "moved"
    if (hold && isFinite(hold.start) && Date.parse(raw.starts_at) !== hold.start) return "moved"
    if (hold && isFinite(hold.end) && Date.parse(raw.ends_at) !== hold.end) return "moved"
    found = true
  }
  return found ? "maybe" : "absent"
}

// Let holds go, checking each against HEY first. holds: [{ eventId, start }].
// deps.fetchWeek(key, cb(code, out)) runs `hey event week <key> --json`;
// deps.remove(eventId, cb(code, out, err)) runs `hey event delete`.
// done(results), one per hold, in order:
//   "deleted"  it was still a hold and HEY deleted it (or it was already gone)
//   "moved"    it is a real event now: left alone
//   "absent"   not where we left it: nothing deleted
//   "failed"   HEY couldn't be read, or refused the delete: kept for a retry
// A hold whose HEY id was never learned counts as "absent".
function releaseHolds(holds, deps, done) {
  var results = holds.map(function() { return "" })
  var byWeek = {}
  holds.forEach(function(h, n) {
    if (!validEventId(h.eventId) || !isFinite(h.start)) { results[n] = "absent"; return }
    var key = dateKey(weekStart(h.start))
    if (!byWeek[key]) byWeek[key] = []
    byWeek[key].push(n)
  })
  var pending = 0
  var finishOne = function() { if (--pending === 0) done(results) }
  var keys = Object.keys(byWeek)
  if (keys.length === 0) { done(results); return }
  pending = holds.filter(function(h, n) { return results[n] === "" }).length
  keys.forEach(function(key) {
    deps.fetchWeek(key, function(code, out) {
      byWeek[key].forEach(function(n) {
        var state = code === 0 ? holdState(out, holds[n].eventId, holds[n]) : "unknown"
        if (state !== "maybe") {
          results[n] = state === "unknown" ? "failed" : state
          finishOne()
          return
        }
        deps.remove(holds[n].eventId, function(rc, rout, rerr) {
          var gone = rc === 0 || /not.?found|404/i.test(String(rout || "") + String(rerr || ""))
          results[n] = gone ? "deleted" : "failed"
          finishOne()
        })
      })
    })
  })
}

// Confirming one hold: first check HEY still has it as a hold at that time,
// then move it to the real calendar, and only once HEY has saved it let the
// alternatives go. kept: { eventId, start, end } (eventId "" when HEY never
// showed it: then deps.confirm creates the event instead, nothing to check).
// deps.confirm(cb(ok)) runs the edit; deps as in releaseHolds for the rest.
// done(ok, results, state): results is null when nothing was confirmed, and
// then nothing was released; state is why ("moved", "absent", "unknown",
// or "failed" when the edit itself failed).
function confirmThenRelease(kept, others, deps, done) {
  var go = function() {
    deps.confirm(function(ok) {
      if (!ok) { done(false, null, "failed"); return }
      releaseHolds(others, deps, function(results) { done(true, results, "maybe") })
    })
  }
  if (!kept || kept.eventId === "" || kept.eventId === undefined) { go(); return }
  if (!validEventId(kept.eventId) || !isFinite(kept.start)) { done(false, null, "unknown"); return }
  deps.fetchWeek(dateKey(weekStart(kept.start)), function(code, out) {
    var state = code === 0 ? holdState(out, kept.eventId, kept) : "unknown"
    if (state !== "maybe") { done(false, null, state); return }
    go()
  })
}

// The proposals folder and file are private: `install -d -m 700` creates the
// folder or tightens an existing one; the file is then made 0600 if it exists.
function stateDirCommands(dir) {
  var path = String(dir || "")
  if (path === "" || path.charAt(0) !== "/") return []
  return [["install", "-d", "-m", "700", path],
          ["find", path, "-maxdepth", "1", "-type", "f", "-name", "proposals.json*", "-exec", "chmod", "600", "{}", "+"]]
}

// Every step that must succeed before proposals are read or written: make the
// folder private, tighten the files, then look at what's actually there
// (owner uid, octal mode, type, path) and who we are. Any failed step, or
// anything storageProblem() objects to, keeps proposals off.
function storageSteps(dir) {
  var fix = stateDirCommands(dir)
  if (fix.length === 0) return []
  var path = String(dir)
  return fix.concat([["id", "-u"],
    ["find", path, "-maxdepth", "1", "(", "-path", path, "-o", "-name", "proposals.json*", ")", "-printf", "%U %m %y %p\\n"]])
}

// "" when the folder is a real directory owned by `uid` with no access for
// group or others, and every proposals file in it is a regular file with the
// same; otherwise what's wrong: "missing", "owner", "mode" or "type".
function storageProblem(listing, uid, dir) {
  var me = String(uid || "").trim()
  if (!/^\d+$/.test(me)) return "owner"
  var path = String(dir || "")
  var lines = String(listing || "").split("\n").filter(function(l) { return l.trim() !== "" })
  var sawDir = false
  for (var i = 0; i < lines.length; i++) {
    var m = /^(\d+) ([0-7]+) (\S) (.*)$/.exec(lines[i])
    if (!m) return "type"
    var isDir = m[4] === path
    if (isDir) sawDir = true
    if (m[3] !== (isDir ? "d" : "f")) return "type"
    if (m[1] !== me) return "owner"
    if ((parseInt(m[2], 8) & 63) !== 0) return "mode"
  }
  return sawDir ? "" : "missing"
}

// ---------- demo: an invented week, for trying Heyday and for screenshots ----------

var DEMO_CALENDARS = {
  work: { id: 9001, name: "Work", color: "blue", kind: "normal" },
  personal: { id: 9002, name: "Personal", color: "green", kind: "normal" },
  family: { id: 9003, name: "Family", color: "purple", kind: "normal" },
  maybe: { id: 9004, name: "Maybe", color: "black", kind: "maybe" }
}

// [day (0 = Monday), from, to, title, calendar, extra]
var DEMO_WEEK = [
  [0, "09:30", "10:00", "Standup", "work", { join: "https://meet.google.com/abc-defg-hij" }],
  [0, "11:00", "12:00", "Design review", "work", { location: "Studio B" }],
  [0, "13:00", "14:00", "Lunch with Maya", "personal", { location: "Café Lisboa" }],
  [0, "16:00", "17:30", "Focus: Q1 plan", "work"],
  [1, "09:30", "10:00", "Standup", "work", { join: "https://meet.google.com/abc-defg-hij" }],
  [1, "10:00", "11:00", "Product sync", "work", { join: "https://zoom.us/j/5550100" }],
  [1, "15:00", "15:45", "Dentist", "personal", { location: "Clínica Norte" }],
  [1, "18:30", "20:00", "🧗 Climbing", "personal"],
  [2, "09:30", "10:00", "Standup", "work", { join: "https://meet.google.com/abc-defg-hij" }],
  [2, "10:30", "11:30", "Interview: frontend", "work", { join: "https://meet.google.com/xyz-uvwx-rst" }],
  [2, "12:00", "13:00", "Roadmap with Sam", "work"],
  [2, "12:30", "13:30", "Vendor call", "work", { join: "https://teams.microsoft.com/l/meetup-join/demo" }],
  [2, "17:00", "18:00", "🧘 Yoga", "personal"],
  [3, "09:30", "10:00", "Standup", "work", { join: "https://meet.google.com/abc-defg-hij" }],
  [3, "11:00", "11:45", "1:1 with Alex", "work", { join: "https://meet.google.com/qrs-tuvw-xyz" }],
  [3, "14:00", "16:00", "Workshop prep", "work"],
  [3, "16:30", "17:00", "Coffee with Priya", "work", { tentative: true }],
  [3, "19:30", "21:30", "🍝 Dinner at Inés", "family", { location: "Inés's place" }],
  [4, "09:30", "10:00", "Standup", "work", { join: "https://meet.google.com/abc-defg-hij" }],
  [4, "10:00", "12:00", "Deep work", "work"],
  [4, "15:00", "16:00", "Team retro", "work", { join: "https://meet.google.com/ret-roro-ret" }],
  [4, "allday", "", "🚀 Release day", "work"],
  [5, "10:00", "12:00", "🥕 Farmers market", "family"]
]

function demoAt(dayMs, clock) {
  var p = clock.split(":")
  var d = new Date(dayMs)
  return new Date(d.getFullYear(), d.getMonth(), d.getDate(), Number(p[0]), Number(p[1])).getTime()
}

// The invented week starting at `mondayMs`, as `hey event week --json` would answer.
function demoWeekText(mondayMs) {
  var data = []
  for (var i = 0; i < DEMO_WEEK.length; i++) {
    var r = DEMO_WEEK[i]
    var day = addDays(mondayMs, r[0])
    var x = r[5] || {}
    var ev = { id: 900000 + Math.round(mondayMs / DAY) % 1000 * 100 + i, title: r[3], calendar: DEMO_CALENDARS[r[4]],
               attendance_status: x.tentative ? "pending" : "accepted" }
    if (r[1] === "allday") {
      var d = new Date(day)
      ev.starts_at = ev.ends_at = new Date(Date.UTC(d.getFullYear(), d.getMonth(), d.getDate())).toISOString()
    } else {
      ev.starts_at = new Date(demoAt(day, r[1])).toISOString()
      ev.ends_at = new Date(demoAt(day, r[2])).toISOString()
    }
    if (x.location) ev.location = x.location
    if (x.join) ev.join_link = { url: x.join }
    data.push(ev)
  }
  return JSON.stringify({ ok: true, data: data })
}

// A proposal waiting for an answer, sent to Madrid, in the week of `mondayMs`.
function demoProposal(mondayMs) {
  var holds = [[1, "11:30", "12:30"], [2, "15:00", "16:00"], [3, "12:00", "13:00"]]
  return {
    id: "demo-proposal", title: "Intro call with Lucía", holdTitle: "Intro call with Lucía?", created: mondayMs,
    expiry: "never", zone: "Europe/Madrid", calendarId: DEMO_CALENDARS.work.id,
    holds: holds.map(function(h) { var day = addDays(mondayMs, h[0]); return { eventId: "", start: demoAt(day, h[1]), end: demoAt(day, h[2]) } })
  }
}

// ---------- other time zones ----------

var MONTHS = { Jan: 0, Feb: 1, Mar: 2, Apr: 3, May: 4, Jun: 5, Jul: 6, Aug: 7, Sep: 8, Oct: 9, Nov: 10, Dec: 11 }

// `zdump -V -c Y1,Y2 Zone` lines -> [{ at: ms (UTC), off: minutes }], in order.
function parseZdump(text) {
  var out = []
  var lines = String(text || "").split("\n")
  var re = /\s(\w{3}) (\w{3})\s+(\d{1,2}) (\d\d):(\d\d):(\d\d) (\d{4}) UT = .*gmtoff=(-?\d+)/
  for (var i = 0; i < lines.length; i++) {
    var m = re.exec(lines[i])
    if (!m || MONTHS[m[2]] === undefined) continue
    out.push({ at: Date.UTC(Number(m[7]), MONTHS[m[2]], Number(m[3]), Number(m[4]), Number(m[5]), Number(m[6])), off: Math.round(Number(m[8]) / 60) })
  }
  out.sort(function(a, b) { return a.at - b.at })
  return out
}

// "+0530" -> 330
function parseUtcOffset(text) {
  var m = /^([+-])(\d\d):?(\d\d)$/.exec(String(text || "").trim())
  if (!m) return null
  return (m[1] === "-" ? -1 : 1) * (Number(m[2]) * 60 + Number(m[3]))
}

// A zone's offset in minutes at `ms`, from its transitions (or its current offset when it has none).
function offsetAt(info, ms) {
  if (!info) return null
  var t = info.transitions || []
  if (t.length === 0) return info.now === undefined ? null : info.now
  var off = t[0].off
  for (var i = 0; i < t.length; i++) { if (t[i].at <= ms) off = t[i].off; else break }
  return off
}

function gmtLabel(minutes) {
  if (minutes === null || minutes === undefined) return ""
  if (minutes === 0) return "GMT"
  var a = Math.abs(minutes)
  return "GMT" + (minutes > 0 ? "+" : "−") + Math.floor(a / 60) + (a % 60 ? ":" + (a % 60 < 10 ? "0" : "") + (a % 60) : "")
}

// Wall-clock parts of `ms` in a zone `off` minutes from UTC.
function wallParts(ms, off) {
  var d = new Date(ms + off * MINUTE)
  return { year: d.getUTCFullYear(), month: d.getUTCMonth(), day: d.getUTCDate(), hour: d.getUTCHours(), minute: d.getUTCMinutes(), dow: d.getUTCDay() }
}

// Cities people coordinate across, by IANA zone. es/en names; aliases help the search.
var CITIES = [
  ["America/Santiago", "Santiago", "Santiago", "Chile", "chile scl"],
  ["America/Punta_Arenas", "Punta Arenas", "Punta Arenas", "Chile", "magallanes"],
  ["America/Mexico_City", "Ciudad de México", "Mexico City", "México", "mexico cdmx df guadalajara monterrey"],
  ["America/Cancun", "Cancún", "Cancún", "México", "quintana roo"],
  ["America/Tijuana", "Tijuana", "Tijuana", "México", "baja"],
  ["America/Bogota", "Bogotá", "Bogotá", "Colombia", "medellin cali"],
  ["America/Lima", "Lima", "Lima", "Perú", "peru"],
  ["America/Guayaquil", "Quito", "Quito", "Ecuador", "guayaquil"],
  ["America/Caracas", "Caracas", "Caracas", "Venezuela", ""],
  ["America/La_Paz", "La Paz", "La Paz", "Bolivia", "santa cruz"],
  ["America/Asuncion", "Asunción", "Asunción", "Paraguay", ""],
  ["America/Argentina/Buenos_Aires", "Buenos Aires", "Buenos Aires", "Argentina", "cordoba rosario mendoza"],
  ["America/Montevideo", "Montevideo", "Montevideo", "Uruguay", ""],
  ["America/Sao_Paulo", "São Paulo", "São Paulo", "Brasil", "brazil rio de janeiro brasilia"],
  ["America/Panama", "Ciudad de Panamá", "Panama City", "Panamá", "panama"],
  ["America/Costa_Rica", "San José", "San José", "Costa Rica", ""],
  ["America/Guatemala", "Ciudad de Guatemala", "Guatemala City", "Guatemala", ""],
  ["America/El_Salvador", "San Salvador", "San Salvador", "El Salvador", ""],
  ["America/Tegucigalpa", "Tegucigalpa", "Tegucigalpa", "Honduras", ""],
  ["America/Managua", "Managua", "Managua", "Nicaragua", ""],
  ["America/Santo_Domingo", "Santo Domingo", "Santo Domingo", "República Dominicana", "dominicana"],
  ["America/Puerto_Rico", "San Juan", "San Juan", "Puerto Rico", ""],
  ["America/Havana", "La Habana", "Havana", "Cuba", ""],
  ["America/New_York", "Nueva York", "New York", "Estados Unidos", "usa eeuu boston washington"],
  ["America/New_York", "Miami", "Miami", "Estados Unidos", "usa eeuu florida"],
  ["America/Chicago", "Chicago", "Chicago", "Estados Unidos", "usa eeuu texas dallas houston austin"],
  ["America/Denver", "Denver", "Denver", "Estados Unidos", "usa eeuu"],
  ["America/Phoenix", "Phoenix", "Phoenix", "Estados Unidos", "usa eeuu arizona"],
  ["America/Los_Angeles", "Los Ángeles", "Los Angeles", "Estados Unidos", "usa eeuu california san francisco seattle"],
  ["America/Toronto", "Toronto", "Toronto", "Canadá", "canada montreal"],
  ["America/Vancouver", "Vancouver", "Vancouver", "Canadá", "canada"],
  ["Europe/London", "Londres", "London", "Reino Unido", "uk inglaterra"],
  ["Europe/Dublin", "Dublín", "Dublin", "Irlanda", "ireland"],
  ["Europe/Lisbon", "Lisboa", "Lisbon", "Portugal", ""],
  ["Europe/Madrid", "Madrid", "Madrid", "España", "spain espana barcelona valencia sevilla"],
  ["Atlantic/Canary", "Canarias", "Canary Islands", "España", "tenerife las palmas"],
  ["Europe/Paris", "París", "Paris", "Francia", "france"],
  ["Europe/Berlin", "Berlín", "Berlin", "Alemania", "germany munich"],
  ["Europe/Amsterdam", "Ámsterdam", "Amsterdam", "Países Bajos", "netherlands holanda"],
  ["Europe/Brussels", "Bruselas", "Brussels", "Bélgica", "belgium"],
  ["Europe/Zurich", "Zúrich", "Zurich", "Suiza", "switzerland ginebra"],
  ["Europe/Rome", "Roma", "Rome", "Italia", "italy milan milano"],
  ["Europe/Stockholm", "Estocolmo", "Stockholm", "Suecia", "sweden"],
  ["Europe/Copenhagen", "Copenhague", "Copenhagen", "Dinamarca", "denmark"],
  ["Europe/Warsaw", "Varsovia", "Warsaw", "Polonia", "poland"],
  ["Europe/Athens", "Atenas", "Athens", "Grecia", "greece"],
  ["Europe/Istanbul", "Estambul", "Istanbul", "Turquía", "turkey"],
  ["Europe/Kyiv", "Kiev", "Kyiv", "Ucrania", "ukraine"],
  ["Europe/Moscow", "Moscú", "Moscow", "Rusia", "russia"],
  ["Africa/Cairo", "El Cairo", "Cairo", "Egipto", "egypt"],
  ["Africa/Johannesburg", "Johannesburgo", "Johannesburg", "Sudáfrica", "south africa ciudad del cabo"],
  ["Africa/Lagos", "Lagos", "Lagos", "Nigeria", ""],
  ["Asia/Dubai", "Dubái", "Dubai", "Emiratos Árabes Unidos", "uae"],
  ["Asia/Jerusalem", "Jerusalén", "Jerusalem", "Israel", "tel aviv"],
  ["Asia/Kolkata", "Bombay", "Mumbai", "India", "delhi bangalore kolkata"],
  ["Asia/Singapore", "Singapur", "Singapore", "Singapur", ""],
  ["Asia/Hong_Kong", "Hong Kong", "Hong Kong", "China", ""],
  ["Asia/Shanghai", "Shanghái", "Shanghai", "China", "beijing pekin"],
  ["Asia/Tokyo", "Tokio", "Tokyo", "Japón", "japan osaka"],
  ["Asia/Seoul", "Seúl", "Seoul", "Corea del Sur", "korea"],
  ["Australia/Sydney", "Sídney", "Sydney", "Australia", "melbourne"],
  ["Pacific/Auckland", "Auckland", "Auckland", "Nueva Zelanda", "new zealand"]
]

function foldText(s) {
  return String(s || "").toLowerCase().normalize("NFD").replace(/[\u0300-\u036f]/g, "")
}

function cityName(c, lang) { return lang === "es" ? c.es : c.en }

function cityFromRow(r) { return { zone: r[0], es: r[1], en: r[2], country: r[3], alias: r[4] } }

// Old names systemd still hands out for some zones.
var ZONE_LINKS = {
  "Chile/Continental": "America/Santiago", "Chile/EasterIsland": "Pacific/Easter", "Mexico/General": "America/Mexico_City",
  "Brazil/East": "America/Sao_Paulo", "US/Eastern": "America/New_York", "US/Central": "America/Chicago",
  "US/Mountain": "America/Denver", "US/Pacific": "America/Los_Angeles", "US/Arizona": "America/Phoenix",
  "America/Buenos_Aires": "America/Argentina/Buenos_Aires", "Asia/Calcutta": "Asia/Kolkata", "Europe/Kiev": "Europe/Kyiv",
  "GB": "Europe/London", "Japan": "Asia/Tokyo", "Etc/UTC": "UTC"
}

function canonicalZone(zone) { return ZONE_LINKS[zone] || zone }

// A city for a zone: the first listed, or one made from the zone's own name.
function cityForZone(zone) {
  zone = canonicalZone(zone)
  for (var i = 0; i < CITIES.length; i++) if (CITIES[i][0] === zone) return cityFromRow(CITIES[i])
  var parts = String(zone || "").split("/")
  var name = (parts[parts.length - 1] || zone || "").replace(/_/g, " ")
  return { zone: zone, es: name, en: name, country: parts.length > 1 ? parts[0].replace(/_/g, " ") : "", alias: "" }
}

// Search the cities (and, past them, every IANA zone the machine knows).
function searchCities(query, allZones, limit) {
  var q = foldText(query).trim()
  var max = limit || 8
  if (q === "") return []
  var out = [], seen = {}
  for (var i = 0; i < CITIES.length && out.length < max; i++) {
    var c = cityFromRow(CITIES[i])
    if (foldText(c.es + " " + c.en + " " + c.country + " " + c.alias + " " + c.zone).indexOf(q) < 0) continue
    seen[c.zone + "|" + c.es] = true
    out.push(c)
  }
  var zones = allZones || []
  for (var j = 0; j < zones.length && out.length < max; j++) {
    if (foldText(zones[j]).replace(/_/g, " ").indexOf(q) < 0) continue
    var known = false
    for (var k = 0; k < out.length; k++) if (out[k].zone === zones[j]) known = true
    if (!known) out.push(cityForZone(zones[j]))
  }
  return out
}

// The message that goes with a proposal, in a few languages; dates are filled in by the caller.
var MESSAGES = {
  es: { head: "Te propongo estos horarios (hora de %1, %2):", foot: "¿Cuál te acomoda?", mine: "(%1 en %2)" },
  en: { head: "Here are a few times that work for me (%1 time, %2):", foot: "Would any of these work for you?", mine: "(%1 in %2)" },
  pt: { head: "Proponho estes horários (hora de %1, %2):", foot: "Algum destes funciona para você?", mine: "(%1 em %2)" },
  fr: { head: "Je vous propose ces créneaux (heure de %1, %2) :", foot: "L'un d'eux vous convient-il ?", mine: "(%1 à %2)" },
  de: { head: "Hier ein paar Termine, die mir passen (Zeit in %1, %2):", foot: "Passt dir einer davon?", mine: "(%1 in %2)" },
  it: { head: "Ti propongo questi orari (ora di %1, %2):", foot: "Ti va bene uno di questi?", mine: "(%1 a %2)" },
  nl: { head: "Een paar tijden die mij uitkomen (tijd in %1, %2):", foot: "Past een van deze jou?", mine: "(%1 in %2)" },
  ja: { head: "以下の日時はいかがでしょうか（%1時間、%2）：", foot: "ご都合のよい日時はありますか？", mine: "（%2では%1）" },
  zh: { head: "以下时间我都可以（%1时间，%2）：", foot: "哪个时间适合你？", mine: "（%2时间 %1）" }
}

function messageLang(code) {
  var base = String(code || "en").split("-")[0]
  return MESSAGES[base] ? base : "en"
}

function fill(template, a, b) { return String(template).replace("%1", a).replace("%2", b) }

// The message to send: rows are { date, theirs, mine } already formatted; `mine` only when the zones differ.
function buildMessage(lang, place, gmt, rows, minePlace) {
  var L = MESSAGES[messageLang(lang)]
  var out = [fill(L.head, place, gmt)]
  for (var i = 0; i < rows.length; i++) {
    var r = rows[i]
    out.push("• " + r.date + ", " + r.theirs + (r.mine ? " " + fill(L.mine, r.mine, minePlace) : ""))
  }
  out.push("")
  out.push(L.foot)
  return out.join("\n")
}

// ---------- the week ----------

// Lays out one day's timed events into side-by-side lanes where they
// overlap. Returns [{ event, lane, lanes, top, bottom }] with top/bottom as
// minutes after the visible start, clipped to [firstHour, lastHour].
function layoutDay(events, dayMs, firstHour, lastHour) {
  var day = dayStart(dayMs)
  var viewStart = day + firstHour * HOUR
  var viewEnd = day + lastHour * HOUR
  var list = []
  for (var i = 0; i < events.length; i++) {
    var e = events[i]
    if (e.allDay) continue
    var s = Math.max(e.start, viewStart), t = Math.min(e.end, viewEnd)
    if (t <= s && !(e.start === e.end && e.start >= viewStart && e.start < viewEnd)) continue
    list.push({ event: e, s: s, t: Math.max(t, s + 15 * MINUTE) })
  }
  list.sort(function(a, b) { return a.s - b.s || (b.t - b.s) - (a.t - a.s) })

  var out = []
  var cluster = [], clusterEnd = -1, laneEnds = []
  function flush() {
    var lanes = laneEnds.length
    for (var c = 0; c < cluster.length; c++) cluster[c].lanes = lanes
    out = out.concat(cluster)
    cluster = []; laneEnds = []; clusterEnd = -1
  }
  for (var k = 0; k < list.length; k++) {
    var item = list[k]
    if (cluster.length > 0 && item.s >= clusterEnd) flush()
    var lane = -1
    for (var l = 0; l < laneEnds.length; l++) if (laneEnds[l] <= item.s) { lane = l; break }
    if (lane === -1) { lane = laneEnds.length; laneEnds.push(item.t) } else laneEnds[lane] = item.t
    clusterEnd = Math.max(clusterEnd, item.t)
    cluster.push({ event: item.event, lane: lane, lanes: 1,
                   top: (item.s - viewStart) / MINUTE, bottom: (item.t - viewStart) / MINUTE })
  }
  flush()
  return out
}

// All-day events and anything long or crossing midnight (flights, retreats)
// go in a strip above the week grid. Returns [{ event, fromDay, toDay }]
// with day indexes 0..6 inside the week.
function spanningItems(events, weekMs) {
  var start = weekStart(weekMs)
  var out = []
  for (var i = 0; i < events.length; i++) {
    var e = events[i]
    var crosses = !e.allDay && dayStart(e.start) !== dayStart(e.end - 1)
    if (!e.allDay && !crosses) continue
    var from = Math.round((dayStart(e.start) - start) / DAY)
    var to = Math.round((dayStart(Math.max(e.start, e.end - 1)) - start) / DAY)
    if (to < 0 || from > 6) continue
    out.push({ event: e, fromDay: Math.max(0, from), toDay: Math.min(6, to) })
  }
  // Rows: greedy packing so overlapping spans stack.
  var rows = []
  for (var j = 0; j < out.length; j++) {
    var placed = false
    for (var r = 0; r < rows.length && !placed; r++) {
      if (rows[r] < out[j].fromDay) { out[j].row = r; rows[r] = out[j].toDay; placed = true }
    }
    if (!placed) { out[j].row = rows.length; rows.push(out[j].toDay) }
  }
  return out
}

// Hours the week grid shows: meeting hours, widened to fit the week's timed
// events, from 08:00 at the earliest to 24:00 at the latest by default.
function visibleHours(events, weekMs, hours) {
  var first = Math.floor(hours.start / 60), last = Math.ceil(hours.end / 60)
  first = Math.min(first, 8)
  last = Math.max(last, 20)
  var start = weekStart(weekMs), end = addDays(start, 7)
  for (var i = 0; i < events.length; i++) {
    var e = events[i]
    if (e.allDay || e.end <= start || e.start >= end) continue
    if (dayStart(e.start) !== dayStart(e.end - 1)) continue
    var d = new Date(e.start), f = new Date(e.end)
    first = Math.min(first, d.getHours())
    last = Math.max(last, f.getHours() + (f.getMinutes() > 0 ? 1 : 0))
  }
  return { first: Math.max(0, first), last: Math.min(24, Math.max(last, first + 1)) }
}

// ---------- colors ----------

// HEY names a calendar's color; the theme decides the shade.
var heyToTheme = {
  red: "red", orange: "orange", yellow: "yellow", green: "green",
  teal: "cyan", cyan: "cyan", blue: "blue", purple: "magenta", violet: "magenta",
  pink: "bright_magenta", brown: "brown", gray: "muted", grey: "muted", black: "muted"
}

function themeSlot(heyColor) {
  return heyToTheme[String(heyColor || "").toLowerCase()] || "accent"
}

// Reads the named colors of the theme's colors.toml.
function parseColors(text) {
  var named = {}
  var lines = String(text || "").split("\n")
  for (var i = 0; i < lines.length; i++) {
    var m = lines[i].match(/^\s*([A-Za-z0-9_-]+)\s*=\s*["']?(#[0-9A-Fa-f]{6})["']?\s*(?:#.*)?$/)
    if (m) named[m[1]] = m[2]
  }
  return named
}

// The color for a calendar: an override from settings.calendars[name].color
// (a theme slot like "green" or a hex), else HEY's color mapped to the theme.
function calendarColor(event, palette, overrides, fallback) {
  var p = palette || {}
  var o = overrides && event && overrides[event.calendarName] ? overrides[event.calendarName] : null
  if (o && typeof o.color === "string") {
    if (/^#[0-9A-Fa-f]{6}$/.test(o.color)) return o.color
    if (p[o.color]) return p[o.color]
  }
  var slot = themeSlot(event ? event.calendarColor : "")
  return p[slot] || p.accent || fallback || "#888888"
}

function hiddenCalendar(event, overrides) {
  return !!(overrides && event && overrides[event.calendarName] && overrides[event.calendarName].hidden === true)
}

function visibleEvents(events, overrides) {
  if (!overrides) return events
  var out = []
  for (var i = 0; i < events.length; i++) if (!hiddenCalendar(events[i], overrides)) out.push(events[i])
  return out
}

// ---------- commands ----------

function validDate(key) {
  return /^\d{4}-\d{2}-\d{2}$/.test(String(key || ""))
}

function weekCommand(key) {
  var args = ["setpriv", "--pdeathsig", "TERM", "timeout", "40", "hey", "event", "week"]
  if (validDate(key)) args.push(key)
  args.push("--json")
  return args
}

function watchCommand() {
  return ["setpriv", "--pdeathsig", "TERM", "hey", "watch", "--events",
    "recording_added,recording_updated,recording_deleted,calendar_added,calendar_updated,calendar_deleted,calendar_resync"]
}

// One line of `hey watch` output: "ready", "disconnected" or a change.
function watchLine(line) {
  var text = String(line || "").trim()
  if (text === "" || text.length > 65536) return null
  try {
    var v = JSON.parse(text)
    if (v && typeof v.change === "string") return { change: v.change }
    if (v && typeof v.event === "string") return { change: v.event }
    if (v && typeof v.type === "string") return { change: v.type }
  } catch (e) {}
  if (/^(ready|disconnected|resync)\b/.test(text)) return { change: text.split(/\s/)[0] }
  return { change: "change" }
}

if (typeof module !== "undefined") {
  module.exports = {
    MINUTE: MINUTE, HOUR: HOUR, DAY: DAY,
    cleanText: cleanText, isHttpsUrl: isHttpsUrl, dayStart: dayStart, addDays: addDays, weekStart: weekStart,
    dateKey: dateKey, hm: hm, parseClock: parseClock, meetingHours: meetingHours, splitEmoji: splitEmoji,
    normalizeEvent: normalizeEvent, parseWeek: parseWeek, failureText: failureText, isAuthFailure: isAuthFailure,
    barState: barState, duration: duration, withoutYear: withoutYear, monthDayFormat: monthDayFormat, uses24h: uses24h, eventsOnDay: eventsOnDay, freeSlots: freeSlots,
    freeMinutes: freeMinutes, busyMinutes: busyMinutes, agendaRows: agendaRows, layoutDay: layoutDay,
    spanningItems: spanningItems, visibleHours: visibleHours, themeSlot: themeSlot, parseColors: parseColors,
    calendarColor: calendarColor, visibleEvents: visibleEvents, weekCommand: weekCommand,
    watchCommand: watchCommand, watchLine: watchLine, meetingKind: meetingKind, validEmail: validEmail, validEventId: validEventId, confirmCommand: confirmCommand, deleteCommand: deleteCommand, createdEventId: createdEventId, holdCalendar: holdCalendar, parseProposals: parseProposals, serializeProposals: serializeProposals, holdFor: holdFor, markHeld: markHeld, withHolds: withHolds, expiryMs: expiryMs, proposalExpired: proposalExpired, parseZdump: parseZdump, parseUtcOffset: parseUtcOffset, offsetAt: offsetAt, gmtLabel: gmtLabel, wallParts: wallParts, CITIES: CITIES, foldText: foldText, cityName: cityName, cityForZone: cityForZone, canonicalZone: canonicalZone, buildMessage: buildMessage, DEMO_CALENDARS: DEMO_CALENDARS, demoWeekText: demoWeekText, demoProposal: demoProposal, searchCities: searchCities, MESSAGES: MESSAGES, messageLang: messageLang, fill: fill, writableCalendars: writableCalendars, validTimeZone: validTimeZone, cleanTitle: cleanTitle, addEventCommand: addEventCommand, snap: snap, draftAt: draftAt, countdownFill: countdownFill, conflicts: conflicts, nextEventAfter: nextEventAfter, upcoming: upcoming, dayStrip: dayStrip, joinLabel: joinLabel, isMeetingDay: isMeetingDay,
    holdState: holdState, releaseHolds: releaseHolds, confirmThenRelease: confirmThenRelease, stateDirCommands: stateDirCommands, storageSteps: storageSteps, storageProblem: storageProblem, validDate: validDate
  }
}

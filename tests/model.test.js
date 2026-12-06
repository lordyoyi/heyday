// Run: TZ=America/Santiago node --test tests/*.test.js
const test = require("node:test")
const assert = require("node:assert/strict")
const M = require("../Model.js")

const MIN = 60 * 1000
function local(y, mo, d, h, mi) { return new Date(y, mo - 1, d, h || 0, mi || 0).getTime() }
function iso(ms) { return new Date(ms).toISOString() }
function raw(title, start, end, extra) {
  return Object.assign({
    id: Math.floor(Math.random() * 1e9), title, starts_at: iso(start), ends_at: iso(end),
    attendance_status: "accepted", calendar: { id: 1, name: "Personal", color: "red", kind: "normal" },
    edit_url: "https://app.hey.com/calendar/events/42/edit"
  }, extra || {})
}
function week(list) { return JSON.stringify({ ok: true, data: list }) }

test("splitEmoji separates a leading emoji run", () => {
  assert.deepEqual(M.splitEmoji("🎭 Impro"), { emoji: "🎭", text: "Impro" })
  assert.deepEqual(M.splitEmoji("🔪🦪Macha y el Bloque"), { emoji: "🔪🦪", text: "Macha y el Bloque" })
  assert.deepEqual(M.splitEmoji("🎟️ Avant Premiere"), { emoji: "🎟️", text: "Avant Premiere" })
  assert.deepEqual(M.splitEmoji("Asado fin de año 🥳"), { emoji: "", text: "Asado fin de año 🥳" })
  assert.deepEqual(M.splitEmoji("🥳"), { emoji: "", text: "🥳" })
  assert.deepEqual(M.splitEmoji("Clase 2"), { emoji: "", text: "Clase 2" })
})

test("parseWeek normalizes, dedupes and drops declined", () => {
  const s = local(2026, 12, 7, 10), e = local(2026, 12, 7, 11)
  const r = M.parseWeek(week([
    raw("Masterclass", s, e),
    raw("Masterclass", s, e, { calendar: { id: 2, name: "Gmail", color: "teal" } }),
    raw("No voy", s, e, { attendance_status: "declined" }),
    raw("Quizás", s, e, { attendance_status: "maybe" }),
    raw("Llamada", s, e, { join_link: { title: "Join", url: "https://meet.google.com/abc" } }),
    raw("Loc link", s, e, { location: "https://teams.microsoft.com/x" }),
    raw("Bad link", s, e, { url: "javascript:alert(1)" })
  ]))
  assert.equal(r.ok, true)
  const titles = r.events.map(x => x.title)
  assert.equal(titles.filter(t => t === "Masterclass").length, 1)
  assert.ok(!titles.includes("No voy"))
  assert.equal(r.events.find(x => x.title === "Quizás").tentative, true)
  const call = r.events.find(x => x.title === "Llamada")
  assert.equal(call.joinUrl, "https://meet.google.com/abc")
  assert.equal(call.joinLabel, "Meet")
  assert.equal(call.heyUrl, "https://app.hey.com/calendar/events/42")
  assert.equal(r.events.find(x => x.title === "Loc link").joinLabel, "Teams")
  assert.equal(r.events.find(x => x.title === "Bad link").joinUrl, "")
})

test("all-day events land on their date", () => {
  const r = M.parseWeek(week([{ title: "Cumpleaños", starts_at: "2026-12-16T00:00:00Z", ends_at: "2026-12-16T00:00:00Z", calendar: { name: "Personal", color: "red" } }]))
  const ev = r.events[0]
  assert.equal(ev.allDay, true)
  assert.equal(ev.start, local(2026, 12, 16))
  assert.equal(M.eventsOnDay(r.events, local(2026, 12, 16, 12)).length, 1)
  assert.equal(M.eventsOnDay(r.events, local(2026, 12, 15, 12)).length, 0)
})

test("parseWeek reports bad input", () => {
  assert.equal(M.parseWeek("nope").ok, false)
  assert.equal(M.parseWeek(JSON.stringify({ ok: false, error: { message: "boom" } })).error, "boom")
})

test("titles are plain, bounded text", () => {
  const r = M.parseWeek(week([raw("<img src=x>\nhola", local(2026, 12, 7, 10), local(2026, 12, 7, 11))]))
  assert.equal(r.events[0].title, "<img src=x> hola")
})

test("barState walks idle → next → soon → join → now", () => {
  const ev = M.parseWeek(week([
    raw("Clase", local(2026, 12, 4, 10), local(2026, 12, 4, 12), { join_link: { url: "https://teams.microsoft.com/l" } }),
    raw("Edu", local(2026, 12, 4, 17), local(2026, 12, 4, 18))
  ])).events
  const opts = { lookaheadMinutes: 180, soonMinutes: 15 }
  assert.equal(M.barState(ev, local(2026, 12, 4, 6), opts).kind, "idle")
  const next = M.barState(ev, local(2026, 12, 4, 8, 15), opts)
  assert.equal(next.kind, "next"); assert.equal(next.event.title, "Clase")
  const soon = M.barState(ev, local(2026, 12, 4, 16, 52), opts)
  assert.equal(soon.kind, "soon"); assert.equal(soon.minutesToStart, 8)
  assert.equal(M.barState(ev, local(2026, 12, 4, 9, 59), opts).kind, "join")
  const now = M.barState(ev, local(2026, 12, 4, 11, 20), opts)
  assert.equal(now.kind, "now"); assert.equal(now.minutesLeft, 40)
  assert.ok(Math.abs(now.progress - 2 / 3) < 0.01)
})

test("barState prefers confirmed events over tentative ones", () => {
  const ev = M.parseWeek(week([
    raw("Quizás", local(2026, 12, 4, 9), local(2026, 12, 4, 10), { attendance_status: "maybe" }),
    raw("Sí", local(2026, 12, 4, 10), local(2026, 12, 4, 11))
  ])).events
  assert.equal(M.barState(ev, local(2026, 12, 4, 8), {}).event.title, "Sí")
})

test("free slots inside meeting hours", () => {
  const hours = M.meetingHours({})
  const ev = M.parseWeek(week([
    raw("Clase", local(2026, 12, 4, 10), local(2026, 12, 4, 12)),
    raw("Edu", local(2026, 12, 4, 17), local(2026, 12, 4, 18)),
    raw("Impro", local(2026, 12, 4, 20, 30), local(2026, 12, 4, 22, 30))
  ])).events
  const slots = M.freeSlots(ev, local(2026, 12, 4), hours, 30)
  assert.equal(slots.length, 1)
  assert.equal(M.hm(slots[0].start), "12:00"); assert.equal(M.hm(slots[0].end), "17:00")
  assert.equal(M.freeMinutes(ev, local(2026, 12, 4), hours), 300)
  assert.equal(M.busyMinutes(ev, local(2026, 12, 4), hours), 180)
  assert.equal(M.freeSlots(ev, local(2026, 12, 5), hours, 30).length, 0) // Saturday
})

test("meetingHours validates settings", () => {
  assert.deepEqual(M.meetingHours({ meetingStart: "09:30", meetingEnd: "17:00", meetingDays: [1, 3, 9] }),
    { start: 570, end: 1020, days: [1, 3] })
  assert.deepEqual(M.meetingHours({ meetingStart: "19:00", meetingEnd: "08:00" }).start, 600)
})

test("agendaRows interleaves events, gaps and now", () => {
  const hours = M.meetingHours({})
  const ev = M.parseWeek(week([
    raw("Clase", local(2026, 12, 4, 10), local(2026, 12, 4, 12)),
    raw("Edu", local(2026, 12, 4, 17), local(2026, 12, 4, 18))
  ])).events
  const rows = M.agendaRows(ev, local(2026, 12, 4), local(2026, 12, 4, 13), hours)
  assert.deepEqual(rows.map(r => r.kind), ["event", "now", "gap", "event"])
  assert.equal(rows[0].past, true)
  assert.equal(rows[2].minutes, 240)
  const late = M.agendaRows(ev, local(2026, 12, 4), local(2026, 12, 4, 23), hours)
  assert.deepEqual(late.map(r => r.kind), ["event", "event"])
})

test("layoutDay puts overlapping events side by side", () => {
  const ev = M.parseWeek(week([
    raw("A", local(2026, 12, 14, 16), local(2026, 12, 14, 17)),
    raw("B", local(2026, 12, 14, 16, 30), local(2026, 12, 14, 17, 30)),
    raw("C", local(2026, 12, 14, 19), local(2026, 12, 14, 20))
  ])).events
  const out = M.layoutDay(ev, local(2026, 12, 14), 8, 24)
  const a = out.find(o => o.event.title === "A"), b = out.find(o => o.event.title === "B"), c = out.find(o => o.event.title === "C")
  assert.equal(a.lanes, 2); assert.equal(b.lanes, 2); assert.notEqual(a.lane, b.lane)
  assert.equal(c.lanes, 1)
  assert.equal(a.top, 8 * 60)
})

test("spanningItems collects all-day and overnight events", () => {
  const ev = M.parseWeek(week([
    raw("Vuelo", local(2026, 12, 3, 23, 45), local(2026, 12, 4, 5, 45)),
    { title: "Cumple", starts_at: "2026-12-02T00:00:00Z", ends_at: "2026-12-02T00:00:00Z", calendar: { name: "R", color: "red" } },
    raw("Normal", local(2026, 12, 4, 10), local(2026, 12, 4, 11))
  ])).events
  const items = M.spanningItems(ev, local(2026, 12, 4))
  assert.equal(items.length, 2)
  const f = items.find(i => i.event.title === "Vuelo")
  assert.equal(f.fromDay, 3); assert.equal(f.toDay, 4)
})

test("weekStart is Monday", () => {
  assert.equal(M.dateKey(M.weekStart(local(2026, 12, 6, 12))), "2026-11-30")
  assert.equal(M.dateKey(M.weekStart(local(2026, 11, 30, 0))), "2026-11-30")
})

test("colors map HEY names to theme slots with overrides", () => {
  const palette = M.parseColors('red = "#c58468"\nblue = "#b3666f"\ncyan="#ffd362"\naccent = "#b3666f"\ngreen = "#efb770"')
  assert.equal(M.calendarColor({ calendarColor: "teal", calendarName: "Gmail" }, palette, {}), "#ffd362")
  assert.equal(M.calendarColor({ calendarColor: "teal", calendarName: "Gmail" }, palette, { Gmail: { color: "green" } }), "#efb770")
  assert.equal(M.calendarColor({ calendarColor: "teal", calendarName: "Gmail" }, palette, { Gmail: { color: "#123456" } }), "#123456")
  assert.equal(M.visibleEvents([{ calendarName: "School" }, { calendarName: "Personal" }], { School: { hidden: true } }).length, 1)
})

test("commands are argument arrays with validated dates", () => {
  assert.deepEqual(M.weekCommand("2026-12-07").slice(-4), ["event", "week", "2026-12-07", "--json"])
  assert.ok(!M.weekCommand("; rm -rf /").includes("; rm -rf /"))
})

test("watchLine reads JSON and bare lines", () => {
  assert.equal(M.watchLine('{"change":"ready"}').change, "ready")
  assert.equal(M.watchLine(""), null)
  assert.equal(M.watchLine("disconnected").change, "disconnected")
})

test("duration reads naturally", () => {
  assert.equal(M.duration(45), "45 min")
  assert.equal(M.duration(60), "1 h")
  assert.equal(M.duration(80), "1 h 20 min")
})

test("duration follows the language's patterns", () => {
  const ja = { min: "%1分", h: "%1時間", hm: "%1時間%2分" }
  assert.equal(M.duration(80, ja), "1時間20分")
  assert.equal(M.duration(5, ja), "5分")
})

test("date formats lose the year and keep the language's order", () => {
  assert.equal(M.withoutYear("dddd, MMMM d, yyyy"), "dddd, MMMM d")
  assert.equal(M.withoutYear("dddd, d 'de' MMMM 'de' yyyy"), "dddd, d 'de' MMMM")
  assert.equal(M.withoutYear("dddd, d. MMMM yyyy"), "dddd, d. MMMM")
  assert.equal(M.withoutYear("yyyy年M月d日dddd"), "M月d日dddd")
  assert.equal(M.withoutYear("yyyy년 M월 d일 dddd"), "M월 d일 dddd")
  assert.equal(M.monthDayFormat("dddd, MMMM d, yyyy"), "MMM d")
  assert.equal(M.monthDayFormat("dddd d MMMM yyyy"), "d MMM")
  assert.equal(M.monthDayFormat("dddd, d 'de' MMMM 'de' yyyy"), "d 'de' MMM")
})

test("uses24h reads clock formats", () => {
  assert.equal(M.uses24h("ddd d MMM HH:mm"), true)
  assert.equal(M.uses24h("h:mm AP"), false)
  assert.equal(M.uses24h("dddd"), null)
})

test("meetingKind tells online from in person", () => {
  assert.equal(M.meetingKind({ joinUrl: "https://meet.google.com/x" }), "online")
  assert.equal(M.meetingKind({ joinUrl: "", location: "Reunión de Microsoft Teams" }), "online")
  assert.equal(M.meetingKind({ joinUrl: "", location: "Avenida Francisco de Villagra 327" }), "place")
  assert.equal(M.meetingKind({ joinUrl: "", location: "" }), "")
})

test("conflicts finds overlapping confirmed events, not holds or maybes", () => {
  const ev = M.parseWeek(week([
    raw("A", local(2026, 12, 14, 16), local(2026, 12, 14, 17)),
    raw("B", local(2026, 12, 14, 16, 30), local(2026, 12, 14, 17, 30)),
    raw("C", local(2026, 12, 14, 18), local(2026, 12, 14, 19)),
    raw("Maybe", local(2026, 12, 14, 18), local(2026, 12, 14, 19), { attendance_status: "maybe" }),
    raw("Hold", local(2026, 12, 14, 0), local(2026, 12, 14, 23))
  ])).events
  const c = M.conflicts(ev)
  const id = t => ev.find(e => e.title === t).id
  assert.deepEqual(c[id("A")], ["B"])
  assert.deepEqual(c[id("B")], ["A"])
  assert.equal(c[id("C")], undefined)
  assert.equal(c[id("Hold")], undefined)
})

test("dayStrip spans meeting hours and the day's events", () => {
  const hours = M.meetingHours({})
  const ev = M.parseWeek(week([
    raw("Early", local(2026, 12, 7, 8), local(2026, 12, 7, 9)),
    raw("Mid", local(2026, 12, 7, 12), local(2026, 12, 7, 13))
  ])).events
  const s = M.dayStrip(ev, local(2026, 12, 7), hours, local(2026, 12, 7, 13))
  assert.equal(M.hm(s.from), "08:00"); assert.equal(M.hm(s.to), "18:00")
  assert.equal(s.segments.length, 2)
  assert.equal(s.segments[0].a, 0)
  assert.ok(Math.abs(s.bandA - 0.2) < 1e-9)
  assert.ok(Math.abs(s.now - 0.5) < 1e-9)
})

test("nextEventAfter and upcoming", () => {
  const ev = M.parseWeek(week([
    raw("Now", local(2026, 12, 7, 12), local(2026, 12, 7, 13)),
    raw("Later", local(2026, 12, 8, 10), local(2026, 12, 8, 11))
  ])).events
  assert.equal(M.nextEventAfter(ev, local(2026, 12, 7, 12, 30)).title, "Later")
  assert.deepEqual(M.upcoming(ev, local(2026, 12, 7, 12, 30)).map(e => e.title), ["Now", "Later"])
})

test("writableCalendars keeps owned ordinary calendars only", () => {
  const text = JSON.stringify({ data: [
    { id: 1, name: null, kind: "normal", personal: true },
    { id: 2, name: "Maybe", kind: "maybe", owned: true },
    { id: 3, name: "Personal", kind: "normal", owned: true, color: "red" },
    { id: 4, name: "Gmail", kind: "normal", owned: true, external: true },
    { id: 5, name: "<b>School</b>", kind: "normal", owned: true }
  ] })
  assert.deepEqual(M.writableCalendars(text).map(c => c.id), [3, 5])
  assert.deepEqual(M.writableCalendars("nope"), [])
})

test("addEventCommand builds a safe argv", () => {
  const cmd = M.addEventCommand({ title: "  -rf\nBloqueo ", start: local(2026, 12, 15, 10), end: local(2026, 12, 15, 11, 30), calendarId: 3, timeZone: "America/Santiago" })
  assert.deepEqual(cmd.slice(5), ["hey", "event", "add", "--title", "-rf Bloqueo", "--starts-on", "2026-12-15", "--start-time", "10:00", "--end-time", "11:30", "--calendar", "3", "--time-zone", "America/Santiago", "--json"])
  assert.equal(M.addEventCommand({ title: "", start: 1, end: 2 }), null)
  assert.equal(M.addEventCommand({ title: "x", start: 5, end: 2 }), null)
  const bad = M.addEventCommand({ title: "x", start: local(2026, 12, 15, 10), end: local(2026, 12, 15, 11), timeZone: "; rm -rf /" })
  assert.ok(!bad.includes("--time-zone"))
  const night = M.addEventCommand({ title: "x", start: local(2026, 12, 15, 23), end: local(2026, 12, 16, 1) })
  assert.ok(night.includes("--ends-on"))
})

test("draftAt snaps and stops at the next event", () => {
  const ev = M.parseWeek(week([raw("Next", local(2026, 12, 15, 11, 30), local(2026, 12, 15, 12))])).events
  const d = M.draftAt(ev, local(2026, 12, 15, 10, 47))
  assert.equal(M.hm(d.start), "10:30"); assert.equal(M.hm(d.end), "11:30")
  const e = M.draftAt(ev, local(2026, 12, 15, 11, 10))
  assert.equal(M.hm(e.start), "11:00"); assert.equal(M.hm(e.end), "11:30")
})

test("countdownFill runs over the last ten minutes", () => {
  const start = local(2026, 12, 7, 12, 30)
  assert.equal(M.countdownFill(start, local(2026, 12, 7, 12, 10)), -1)
  assert.equal(M.countdownFill(start, local(2026, 12, 7, 12, 25)), 0.5)
  assert.equal(M.countdownFill(start, start), -1)
})

test("held proposals count as busy; other maybes don't", () => {
  const maybeCal = { id: 9, name: "Maybe", kind: "maybe" }
  const ev = M.parseWeek(week([
    raw("Llamada con Diego", local(2026, 12, 8, 10), local(2026, 12, 8, 11), { id: 501, calendar: maybeCal }),
    raw("Otra cosa", local(2026, 12, 8, 15), local(2026, 12, 8, 16), { id: 502, calendar: maybeCal })
  ])).events
  const proposals = [{ id: "p1", title: "Llamada con Diego", holds: [{ eventId: "501", start: local(2026, 12, 8, 10), end: local(2026, 12, 8, 11) }] }]
  const marked = M.markHeld(ev, proposals)
  assert.equal(marked.find(e => e.title === "Llamada con Diego").held, true)
  assert.equal(marked.find(e => e.title === "Otra cosa").held, false)
  const free = M.freeSlots(marked, local(2026, 12, 8), M.meetingHours({}))
  assert.deepEqual(free.map(f => M.hm(f.start) + "-" + M.hm(f.end)), ["11:00-18:00"])
})

test("holds match by time on a Maybe calendar when the id is unknown", () => {
  const ev = M.parseWeek(week([raw("X", local(2026, 12, 8, 10), local(2026, 12, 8, 11), { id: 7, calendar: { id: 9, kind: "maybe" } })])).events
  const hit = M.holdFor(ev[0], [{ id: "p", title: "X", holds: [{ eventId: "", start: local(2026, 12, 8, 10), end: local(2026, 12, 8, 11) }] }])
  assert.equal(hit.proposal.id, "p")
})

test("proposal file round trip drops junk", () => {
  const text = M.serializeProposals([{ id: "p1", title: "A\nB", created: 5, expiry: "3d", zone: "America/Mexico_City", calendarId: 3, holds: [{ eventId: "12", start: 1, end: 2 }, { eventId: "x;rm", start: 3, end: 4 }, { start: "no" }] }], ["Europe/Madrid", "bad zone!"])
  const back = M.parseProposals(text)
  assert.equal(back.proposals[0].title, "A B")
  assert.deepEqual(back.proposals[0].holds.map(h => h.eventId), ["12", ""])
  assert.deepEqual(back.recentZones, ["Europe/Madrid"])
  assert.deepEqual(M.parseProposals("garbage").proposals, [])
  assert.equal(M.proposalExpired({ expiry: "3d", created: 0 }, 1e13), false)
  assert.equal(M.proposalExpired({ expiry: "3d", created: 1000 }, 1000 + 3 * 86400000), true)
  assert.equal(M.proposalExpired({ expiry: "never", created: 1000 }, 1e13), false)
})

test("confirm and delete commands refuse bad ids", () => {
  assert.equal(M.confirmCommand({ eventId: "1; rm" }), null)
  assert.deepEqual(M.confirmCommand({ eventId: "42", date: "2026-12-08", calendarId: 3, title: "Llamada", invite: "a@b.co" }).slice(5),
    ["hey", "event", "edit", "42", "2026-12-08", "--calendar", "3", "--title", "Llamada", "--invite", "a@b.co", "--json"])
  assert.ok(!M.confirmCommand({ eventId: "42", invite: "not an email" }).includes("--invite"))
  assert.equal(M.deleteCommand("abc"), null)
  assert.equal(M.deleteCommand("42")[7], "delete")
  assert.equal(M.createdEventId(JSON.stringify({ ok: true, data: { id: 77 } })), "77")
  assert.equal(M.createdEventId("nope"), "")
})

test("holdCalendar picks the Maybe used last", () => {
  const text = JSON.stringify({ data: [
    { id: 1, kind: "maybe", owned: true, updated_at: "2026-10-03T18:08:09Z" },
    { id: 2, kind: "maybe", owned: true, updated_at: "2024-03-14T14:15:00Z" },
    { id: 3, kind: "normal", owned: true, updated_at: "2026-12-01T00:00:00Z" },
    { id: 4, kind: "maybe", owned: false, updated_at: "2026-12-01T00:00:00Z" }
  ] })
  assert.equal(M.holdCalendar(text), 1)
  assert.equal(M.holdCalendar("x"), null)
})

test("held events never take the bar", () => {
  const ev = M.markHeld(M.parseWeek(week([raw("X", local(2026, 12, 8, 10), local(2026, 12, 8, 11), { id: 7, calendar: { id: 9, kind: "maybe" } })])).events,
    [{ id: "p", title: "X", holds: [{ eventId: "7", start: 0, end: 0 }] }])
  assert.equal(M.barState(ev, local(2026, 12, 8, 9, 50)).kind, "idle")
})

test("zdump transitions give the offset at a moment", () => {
  const z = M.parseZdump(`America/New_York     Sun Mar  8 06:59:59 2026 UT = Sun Mar  8 01:59:59 2026 EST isdst=0 gmtoff=-18000
America/New_York     Sun Mar  8 07:00:00 2026 UT = Sun Mar  8 03:00:00 2026 EDT isdst=1 gmtoff=-14400
America/New_York     Sun Nov  1 06:00:00 2026 UT = Sun Nov  1 01:00:00 2026 EST isdst=0 gmtoff=-18000`)
  const info = { transitions: z }
  assert.equal(M.offsetAt(info, Date.UTC(2026, 0, 10)), -300)
  assert.equal(M.offsetAt(info, Date.UTC(2026, 6, 10)), -240)
  assert.equal(M.offsetAt(info, Date.UTC(2026, 11, 10)), -300)
  assert.equal(M.offsetAt({ transitions: [], now: 330 }, 0), 330)
  assert.equal(M.parseUtcOffset("+0530"), 330)
  assert.equal(M.gmtLabel(-360), "GMT−6")
  assert.equal(M.gmtLabel(330), "GMT+5:30")
  const w = M.wallParts(Date.UTC(2026, 11, 8, 13, 0), -360)
  assert.deepEqual([w.day, w.hour, w.dow], [8, 7, 2])
})

test("searchCities finds cities with or without accents, then raw zones", () => {
  assert.equal(M.searchCities("mexico")[0].zone, "America/Mexico_City")
  assert.equal(M.searchCities("bogota")[0].es, "Bogotá")
  assert.equal(M.searchCities("tok")[0].en, "Tokyo")
  const raw = M.searchCities("kathmandu", ["Asia/Kathmandu"])
  assert.equal(raw[0].zone, "Asia/Kathmandu")
  assert.equal(M.cityForZone("America/Santiago").es, "Santiago")
  assert.equal(M.messageLang("pt-BR"), "pt")
  assert.equal(M.messageLang("xx"), "en")
})

test("buildMessage lists the times in their zone, with mine alongside", () => {
  const text = M.buildMessage("es-CL", "Ciudad de México", "GMT−6", [{ date: "martes 8 de diciembre", theirs: "07:00–08:00", mine: "10:00–11:00" }], "Santiago")
  assert.equal(text, "Te propongo estos horarios (hora de Ciudad de México, GMT−6):\n• martes 8 de diciembre, 07:00–08:00 (10:00–11:00 en Santiago)\n\n¿Cuál te acomoda?")
  assert.ok(M.buildMessage("en", "Santiago", "GMT−3", [{ date: "Tuesday, December 8", theirs: "10:00–11:00 AM", mine: "" }], "").includes("• Tuesday, December 8, 10:00–11:00 AM\n"))
  assert.equal(M.cityForZone("Chile/Continental").es, "Santiago")
})

test("a hold moved off the Maybe calendar is no longer a hold", () => {
  const ev = M.parseWeek(week([raw("X", local(2026, 12, 8, 10), local(2026, 12, 8, 11), { id: 7, calendar: { id: 3, kind: "normal" } })])).events
  assert.equal(M.holdFor(ev[0], [{ id: "p", title: "X", holds: [{ eventId: "7", start: 0, end: 0 }] }]), null)
})

test("withHolds draws holds HEY hasn't shown, once, and they count as busy", () => {
  const maybeCal = { id: 9, name: "Maybe", kind: "maybe" }
  const ev = M.parseWeek(week([raw("¿X?", local(2026, 12, 8, 10), local(2026, 12, 8, 11), { id: 501, calendar: maybeCal })])).events
  const proposals = [{ id: "p1", title: "X", holdTitle: "¿X?", holds: [
    { eventId: "501", start: local(2026, 12, 8, 10), end: local(2026, 12, 8, 11) },
    { eventId: "", start: local(2026, 12, 8, 15), end: local(2026, 12, 8, 16) },
    { eventId: "", start: local(2026, 12, 20, 15), end: local(2026, 12, 20, 16) }] }]
  const all = M.withHolds(ev, proposals, local(2026, 12, 7), local(2026, 12, 14))
  assert.equal(all.length, 2)
  assert.ok(all.every(e => e.held))
  const free = M.freeSlots(all, local(2026, 12, 8), M.meetingHours({}))
  assert.deepEqual(free.map(f => M.hm(f.start) + "-" + M.hm(f.end)), ["11:00-15:00", "16:00-18:00"])
})

test("the demo week parses into a full, believable week with a clash and a hold", () => {
  const monday = local(2026, 12, 7)
  const r = M.parseWeek(M.demoWeekText(monday))
  assert.equal(r.ok, true)
  assert.ok(r.events.length >= 20)
  assert.ok(r.events.some(e => e.allDay))
  assert.ok(r.events.some(e => e.tentative))
  assert.ok(r.events.some(e => e.joinUrl !== ""))
  assert.ok(Object.keys(M.conflicts(r.events)).length >= 2)
  const p = M.demoProposal(monday)
  const all = M.withHolds(r.events, [p], monday, M.addDays(monday, 7))
  assert.equal(all.filter(e => e.held).length, 3)
})

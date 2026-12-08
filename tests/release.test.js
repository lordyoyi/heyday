// Run: TZ=America/Santiago node --test tests/*.test.js
// Releasing holds and confirming one: nothing is deleted on what the widget
// remembers, only on what HEY says now; and alternatives go only after the
// confirmation is saved. (Marketplace review of 0.5.0.)
const test = require("node:test")
const assert = require("node:assert/strict")
const M = require("../Model.js")

function local(y, mo, d, h, mi) { return new Date(y, mo - 1, d, h || 0, mi || 0).getTime() }
function ev(id, kind, start) {
  return { id, title: "Intro call?", starts_at: new Date(start).toISOString(), ends_at: new Date(start + 3600000).toISOString(), calendar: { id: 7, name: "Maybe", kind } }
}
function weekText(list) { return JSON.stringify({ ok: true, data: list }) }

// A fake HEY: weeks[key] is the week's events (or an exit code to fail with);
// every command is logged in order.
function fakeHey(weeks, opts) {
  const log = []
  const o = opts || {}
  return {
    log,
    fetchWeek(key, cb) {
      log.push("week " + key)
      const w = weeks[key]
      if (typeof w === "number") cb(w, "")
      else cb(0, weekText(w || []))
    },
    remove(id, cb) {
      log.push("delete " + id)
      if (o.refuse && o.refuse.includes(id)) cb(1, "", "Error: server said no")
      else if (o.missing && o.missing.includes(id)) cb(1, "", "Error: event not found")
      else cb(0, "{}", "")
    },
    confirm(cb) { log.push("confirm"); cb(o.confirmFails ? false : true) }
  }
}

const tue = local(2026, 12, 8, 11, 30)    // week of Mon Dec 7
const wed = local(2026, 12, 9, 15, 0)
const nextThu = local(2026, 12, 17, 12, 0) // week of Mon Dec 14

test("holdState reads what HEY says now", () => {
  const text = weekText([ev(11, "maybe", tue), ev(12, "normal", wed)])
  assert.equal(M.holdState(text, "11"), "maybe")
  assert.equal(M.holdState(text, "12"), "moved")
  assert.equal(M.holdState(text, "13"), "absent")
  assert.equal(M.holdState("not json", "11"), "unknown")
  assert.equal(M.holdState(JSON.stringify({ ok: false, error: "auth" }), "11"), "unknown")
  assert.equal(M.holdState(text, ""), "unknown")
  // Listed twice (two calendars): on a real calendar anywhere means it was confirmed.
  assert.equal(M.holdState(weekText([ev(11, "maybe", tue), ev(11, "normal", tue)]), "11"), "moved")
})

test("only holds still on a Maybe calendar are deleted", () => {
  const hey = fakeHey({ "2026-12-07": [ev(1, "maybe", tue), ev(2, "normal", wed)] })
  let out
  M.releaseHolds([{ eventId: "1", start: tue }, { eventId: "2", start: wed }, { eventId: "3", start: wed }], hey, r => { out = r })
  assert.deepEqual(out, ["deleted", "moved", "absent"])
  assert.deepEqual(hey.log.filter(l => l.startsWith("delete")), ["delete 1"])
})

test("a hold beyond the weeks the widget has loaded is checked in its own week", () => {
  // Expiry in the background, two weeks out: confirmed in HEY in the meantime.
  const hey = fakeHey({ "2026-12-14": [ev(5, "normal", nextThu)] })
  let out
  M.releaseHolds([{ eventId: "5", start: nextThu }], hey, r => { out = r })
  assert.deepEqual(out, ["moved"])
  assert.deepEqual(hey.log, ["week 2026-12-14"])
})

test("when HEY can't be read nothing is deleted and the hold is kept for a retry", () => {
  const hey = fakeHey({ "2026-12-07": 1 })
  let out
  M.releaseHolds([{ eventId: "1", start: tue }, { eventId: "2", start: wed }], hey, r => { out = r })
  assert.deepEqual(out, ["failed", "failed"])
  assert.equal(hey.log.filter(l => l.startsWith("delete")).length, 0)
})

test("one week is read once for all its holds; a refused delete is kept, an already-gone one isn't", () => {
  const hey = fakeHey({ "2026-12-07": [ev(1, "maybe", tue), ev(2, "maybe", wed)], "2026-12-14": [ev(3, "maybe", nextThu)] },
    { refuse: ["2"], missing: ["3"] })
  let out
  M.releaseHolds([{ eventId: "1", start: tue }, { eventId: "2", start: wed }, { eventId: "3", start: nextThu }], hey, r => { out = r })
  assert.deepEqual(out, ["deleted", "failed", "deleted"])
  assert.equal(hey.log.filter(l => l.startsWith("week")).length, 2)
})

test("a hold whose HEY id was never learned is not deleted", () => {
  const hey = fakeHey({})
  let out
  M.releaseHolds([{ eventId: "", start: tue }], hey, r => { out = r })
  assert.deepEqual(out, ["absent"])
  assert.equal(hey.log.length, 0)
})

const H = 3600000
const keptTue = { eventId: "1", start: tue, end: tue + H }

test("confirming checks the hold in HEY, saves it, and only then releases the others", () => {
  const hey = fakeHey({ "2026-12-07": [ev(1, "maybe", tue), ev(2, "maybe", wed)] })
  let ok, out, state
  M.confirmThenRelease(keptTue, [{ eventId: "2", start: wed, end: wed + H }], hey, (a, b, c) => { ok = a; out = b; state = c })
  assert.equal(ok, true)
  assert.equal(state, "maybe")
  assert.deepEqual(out, ["deleted"])
  assert.deepEqual(hey.log, ["week 2026-12-07", "confirm", "week 2026-12-07", "delete 2"])
})

test("if the confirmation fails, no alternative is touched", () => {
  const hey = fakeHey({ "2026-12-07": [ev(1, "maybe", tue), ev(2, "maybe", wed)] }, { confirmFails: true })
  let ok, out, state
  M.confirmThenRelease(keptTue, [{ eventId: "2", start: wed, end: wed + H }], hey, (a, b, c) => { ok = a; out = b; state = c })
  assert.equal(ok, false)
  assert.equal(out, null)
  assert.equal(state, "failed")
  assert.deepEqual(hey.log, ["week 2026-12-07", "confirm"])
})

test("a hold already confirmed, moved or deleted in HEY is not confirmed again", () => {
  for (const [week, expected] of [
    [[ev(1, "normal", tue)], "moved"],              // made a meeting in HEY web
    [[ev(1, "maybe", tue + H)], "moved"],           // rescheduled there
    [[], "absent"],                                  // deleted there
    [1, "unknown"],                                  // HEY didn't answer
  ]) {
    const hey = fakeHey({ "2026-12-07": week })
    let ok, out, state
    M.confirmThenRelease(keptTue, [{ eventId: "2", start: wed, end: wed + H }], hey, (a, b, c) => { ok = a; out = b; state = c })
    assert.equal(ok, false)
    assert.equal(out, null)
    assert.equal(state, expected)
    assert.deepEqual(hey.log, ["week 2026-12-07"], "no edit, no delete")
  }
})

test("a hold HEY never showed is created on confirm, without a check", () => {
  const hey = fakeHey({})
  let ok
  M.confirmThenRelease({ eventId: "", start: tue, end: tue + H }, [], hey, a => { ok = a })
  assert.equal(ok, true)
  assert.deepEqual(hey.log, ["confirm"])
})

test("a hold moved to another time in HEY is not deleted on release", () => {
  const hey = fakeHey({ "2026-12-07": [ev(1, "maybe", tue + 2 * H)] })
  let out
  M.releaseHolds([{ eventId: "1", start: tue, end: tue + H }], hey, r => { out = r })
  assert.deepEqual(out, ["moved"])
  assert.equal(hey.log.filter(l => l.startsWith("delete")).length, 0)
})

test("stored proposals: no calendar stays no calendar; impossible holds are dropped", () => {
  const text = JSON.stringify({ v: 1, proposals: [
    { id: "a", title: "A", calendarId: null, holds: [{ eventId: "1", start: tue, end: tue + H }] },
    { id: "b", title: "B", calendarId: 42, holds: [{ eventId: "2", start: tue, end: tue }, { eventId: "3", start: tue, end: tue + 25 * H }, { eventId: "4", start: wed, end: wed + H }] },
    { id: "c", title: "C", holds: [{ eventId: "5", start: wed, end: wed - H }] },
  ] })
  const got = M.parseProposals(text).proposals
  assert.equal(got.length, 2)
  assert.equal(got[0].calendarId, null)
  assert.equal(got[1].calendarId, 42)
  assert.deepEqual(got[1].holds.map(h => h.eventId), ["4"])
})

test("a hold with no known id matches an event only by time and its own title", () => {
  const p = { id: "p1", title: "Intro call", holdTitle: "Intro call?", holds: [{ eventId: "", start: tue, end: tue + H }] }
  const mine = { eventId: "9", calendarKind: "maybe", start: tue, end: tue + H, title: "Intro call?" }
  const other = { eventId: "8", calendarKind: "maybe", start: tue, end: tue + H, title: "Dentist?" }
  assert.equal(M.holdFor(mine, [p]).index, 0)
  assert.equal(M.holdFor(other, [p]), null)
  assert.equal(M.holdFor({ ...mine, calendarKind: "normal" }, [p]), null)
})

test("a command that can't be built is never run: bad slots give no command", () => {
  assert.equal(M.addEventCommand({ title: "A", start: tue, end: tue }), null)
  assert.equal(M.addEventCommand({ title: "A", start: tue, end: tue + 25 * H }), null)
})

test("the proposals folder and file are made private", () => {
  const cmds = M.stateDirCommands("/home/someone/.local/state/io.github.lordyoyi.heyday")
  assert.deepEqual(cmds[0], ["install", "-d", "-m", "700", "/home/someone/.local/state/io.github.lordyoyi.heyday"])
  assert.deepEqual(cmds[1].slice(-5), ["-exec", "chmod", "600", "{}", "+"])
  assert.deepEqual(M.stateDirCommands(""), [])
  assert.deepEqual(M.stateDirCommands("relative/path"), [])
})

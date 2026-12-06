import QtQuick
import Quickshell
import Quickshell.Io
import "Model.js" as Model

// One per shell: every bar (one per monitor) reads this instance, so one
// `hey watch` runs however many bars there are. It keeps the events of this
// week and next (tomorrow can fall in next week), plus any week the panel
// is looking at, and re-reads them when HEY says something changed.
Item {
  id: root

  property var shell: null
  property var settings: ({})

  // ---- what the widgets read ----
  property var events: []          // merged, deduped, sorted
  property var weeks: ({})         // "YYYY-MM-DD" (Monday) -> events
  property double nowMs: Date.now()
  property var palette: ({})
  property bool loading: false
  property bool loaded: false
  property string lastError: ""
  property bool signedOut: false
  property bool cliMissing: false
  property bool connected: false
  property double lastUpdated: 0

  readonly property var hours: Model.meetingHours(settings)
  readonly property var calendarOverrides: settings && typeof settings.calendars === "object" && settings.calendars !== null ? settings.calendars : ({})

  // ---- week fetching ----
  property var _queue: []
  property string _fetching: ""
  property string _out: ""
  property string _err: ""
  property string _viewedWeek: ""
  property string _today: Model.dateKey(Date.now())

  function thisWeekKey() { return Model.dateKey(Model.weekStart(nowMs)) }
  function nextWeekKey() { return Model.dateKey(Model.addDays(Model.weekStart(nowMs), 7)) }

  function wantedWeeks() {
    var keys = [thisWeekKey(), nextWeekKey()]
    if (_viewedWeek !== "" && keys.indexOf(_viewedWeek) === -1) keys.push(_viewedWeek)
    return keys
  }

  function refresh() {
    var keys = wantedWeeks()
    var queue = _queue.slice()
    for (var i = 0; i < keys.length; i++) if (queue.indexOf(keys[i]) === -1) queue.push(keys[i])
    _queue = queue
    // Forget weeks nobody looks at any more.
    var kept = {}
    for (var k in weeks) if (keys.indexOf(k) !== -1) kept[k] = weeks[k]
    weeks = kept
    pump()
  }

  // The panel asks for a week it is about to show.
  function viewWeek(key) {
    if (!Model.validDate(key)) return
    _viewedWeek = key
    if (weeks[key] === undefined) {
      if (_queue.indexOf(key) === -1) _queue = _queue.concat([key])
      pump()
    }
  }

  function weekEvents(key) {
    var list = weeks[key]
    if (list === undefined) return null
    var from = Date.parse(key + "T00:00:00")
    return Model.withHolds(Model.visibleEvents(list, calendarOverrides), proposals, from, Model.addDays(from, 7))
  }

  function pump() {
    if (weekProcess.running || _queue.length === 0) return
    var queue = _queue.slice()
    _fetching = queue.shift()
    _queue = queue
    _out = ""
    _err = ""
    loading = true
    weekProcess.command = Model.weekCommand(_fetching)
    weekProcess.running = true
  }

  function weekDone(exitCode) {
    var stdout = String(weekStdout.text || _out || "")
    var stderr = String(weekStderr.text || _err || "")
    if (exitCode !== 0) {
      if (exitCode === 127 || /command not found|No such file/i.test(stderr)) { cliMissing = true; lastError = "" }
      else if (Model.isAuthFailure(stdout, stderr)) { signedOut = true; lastError = "" }
      else lastError = Model.failureText(stdout, stderr)
    } else {
      var parsed = Model.parseWeek(stdout)
      if (parsed.ok) {
        var next = {}
        for (var k in weeks) next[k] = weeks[k]
        next[_fetching] = parsed.events
        weeks = next
        signedOut = false
        cliMissing = false
        lastError = ""
        loaded = true
        lastUpdated = Date.now()
        rebuild()
      } else {
        lastError = parsed.error
      }
    }
    _fetching = ""
    loading = _queue.length > 0
    pump()
  }

  function rebuild() {
    var all = []
    var seen = {}
    for (var k in weeks) {
      var list = weeks[k]
      for (var i = 0; i < list.length; i++) {
        if (seen[list[i].id]) continue
        seen[list[i].id] = true
        all.push(list[i])
      }
    }
    all.sort(function(a, b) { return a.start - b.start })
    events = Model.withHolds(Model.visibleEvents(all, calendarOverrides), proposals)
  }

  onCalendarOverridesChanged: rebuild()

  // ---- opening things ----
  function openInHey(event) {
    var url = event && event.heyUrl ? event.heyUrl : "https://app.hey.com/calendar"
    if (!Model.isHttpsUrl(url)) return
    if (String(settings.openWith || "app") === "browser") Qt.openUrlExternally(url)
    else Quickshell.execDetached(["omarchy-launch-webapp", url])
  }

  function join(event) {
    var url = event ? Model.isHttpsUrl(event.joinUrl) : ""
    if (url) Qt.openUrlExternally(url)
  }

  function signIn() {
    Quickshell.execDetached(["omarchy-launch-floating-terminal-with-presentation", "hey auth login"])
  }

  // ---- the clock ----
  // Every 30 s: enough for "in 8 min" to stay right, cheap enough to ignore.
  Timer {
    interval: 30000
    repeat: true
    running: true
    onTriggered: {
      root.nowMs = Date.now()
      var today = Model.dateKey(root.nowMs)
      if (today !== root._today) {
        root._today = today
        root.refresh()
      }
    }
  }

  // Fallback re-read, in case the watch misses something.
  Timer {
    interval: 15 * 60 * 1000
    repeat: true
    running: true
    triggeredOnStart: true
    onTriggered: root.refresh()
  }

  Process {
    id: weekProcess
    running: false
    command: []
    stdout: StdioCollector { id: weekStdout; waitForEnd: true; onStreamFinished: root._out = text }
    stderr: StdioCollector { id: weekStderr; waitForEnd: true; onStreamFinished: root._err = text }
    onExited: function(exitCode) { root.weekDone(exitCode) }
  }

  // ---- the watch ----
  property int _watchBackoff: 2000
  property double _watchStarted: 0
  property bool _stopping: false

  function startWatch() {
    if (watchProcess.running || signedOut) return
    _watchStarted = Date.now()
    watchProcess.command = Model.watchCommand()
    watchProcess.running = true
  }

  function watchEvent(line) {
    var ev = Model.watchLine(line)
    if (!ev) return
    if (ev.change === "disconnected") { connected = false; return }
    connected = true
    watchDebounce.restart()
  }

  function watchExited() {
    connected = false
    if (_stopping) { _stopping = false; return }
    var ran = Date.now() - _watchStarted
    _watchBackoff = ran > 60000 ? 2000 : Math.min(120000, _watchBackoff * 2)
    watchRestart.interval = _watchBackoff
    watchRestart.restart()
  }

  onLoadedChanged: {
    if (!loaded) return
    startWatch()
    if (!calendarsProcess.running) calendarsProcess.running = true
  }
  onSignedOutChanged: {
    if (signedOut && watchProcess.running) { _stopping = true; watchProcess.running = false }
    else if (!signedOut && loaded) startWatch()
  }

  Timer { id: watchDebounce; interval: 1500; repeat: false; onTriggered: root.refresh() }
  Timer { id: watchRestart; repeat: false; onTriggered: root.startWatch() }

  Process {
    id: watchProcess
    running: false
    command: []
    stdout: SplitParser { onRead: function(data) { root.watchEvent(data) } }
    stderr: SplitParser { onRead: function(data) {} }
    onExited: function() { root.watchExited() }
  }

  // ---- the theme's palette ----
  FileView {
    id: colorsFile
    path: Quickshell.env("HOME") + "/.local/state/omarchy/current/theme/colors.toml"
    watchChanges: true
    onFileChanged: reload()
    onLoaded: root.palette = Model.parseColors(text())
  }

  // ---- 12 or 24 hours: follow the bar's clock ----
  // null when the clock says nothing either way; the widget then asks the locale.
  property var clock24: null
  FileView {
    path: Quickshell.env("HOME") + "/.config/omarchy/shell.json"
    watchChanges: true
    onFileChanged: reload()
    onLoaded: {
      var found = null
      try {
        var layout = JSON.parse(text()).bar.layout
        for (var section in layout) {
          var list = layout[section]
          for (var i = 0; Array.isArray(list) && i < list.length; i++)
            if (list[i] && list[i].id === "omarchy.clock" && typeof list[i].format === "string") found = Model.uses24h(list[i].format)
        }
      } catch (e) {}
      root.clock24 = found
    }
  }

  // ---- making events ----
  property var calendars: []          // where an event can go
  property string timeZone: ""        // the machine's, e.g. America/Santiago
  property bool creating: false
  property string createError: ""
  signal created()

  // One event, or the same title over several slots (opts.slots), on one calendar.
  function addEvent(opts) {
    if (creating) return false
    var slots = opts.slots || [{ start: opts.start, end: opts.end }]
    var cmds = []
    for (var i = 0; i < slots.length; i++) {
      var cmd = Model.addEventCommand({ title: opts.title, start: slots[i].start, end: slots[i].end, calendarId: opts.calendarId, timeZone: timeZone, invite: opts.invite })
      if (cmd) cmds.push(cmd)
    }
    if (cmds.length === 0) return false
    createError = ""
    creating = true
    var made = 0, failed = ""
    cmds.forEach(function(cmd, n) {
      root.enqueue(cmd, function(code, out, err) {
        if (code === 0) made++
        else failed = Model.failureText(out, err)
        if (n < cmds.length - 1) return
        root.creating = false
        root.createError = failed
        if (made > 0) { root.created(); root.refresh() }
      })
    })
    return true
  }

  // ---- one hey command at a time ----
  property var _ops: []
  property var _op: null

  function enqueue(cmd, done) {
    _ops = _ops.concat([{ cmd: cmd, done: done }])
    runOps()
  }

  function runOps() {
    if (_op || _ops.length === 0) return
    var ops = _ops.slice()
    _op = ops.shift()
    _ops = ops
    if (!_op.cmd) { var skip = _op; _op = null; skip.done(0, "", ""); runOps(); return }
    opProcess.command = _op.cmd
    opProcess.running = true
  }

  Process {
    id: opProcess
    running: false
    command: []
    stdout: StdioCollector { id: opOut; waitForEnd: true }
    stderr: StdioCollector { id: opErr; waitForEnd: true }
    onExited: function(exitCode) {
      var op = root._op
      root._op = null
      try { if (op && op.done) op.done(exitCode, String(opOut.text || ""), String(opErr.text || "")) }
      catch (e) { console.warn("rodrigo.hey-calendar: " + e) }
      root.runOps()
    }
  }

  // ---- proposals: times offered and held on the Maybe calendar until one is confirmed ----
  readonly property string stateDir: Quickshell.env("HOME") + "/.local/state/rodrigo.hey-calendar"
  property var proposals: []
  property var recentZones: []
  property var holdCalendarId: null
  property bool proposalsLoaded: false
  property bool working: false        // a proposal is being written, confirmed or released
  property string proposalError: ""
  signal proposed(string id)
  signal settled(string kind, string id, string summary)

  onProposalsChanged: rebuild()

  function saveProposals() {
    proposalsFile.setText(Model.serializeProposals(proposals, recentZones))
  }

  function proposalById(id) {
    for (var i = 0; i < proposals.length; i++) if (proposals[i].id === id) return proposals[i]
    return null
  }

  function withoutProposal(id) {
    return proposals.filter(function(p) { return p.id !== id })
  }

  // The HEY id of a hold: kept when it was made, else found among the events by its time.
  function holdEventId(p, index) {
    var h = p.holds[index]
    if (h.eventId !== "") return h.eventId
    for (var i = 0; i < events.length; i++) {
      var e = events[i]
      if (e.held && e.proposalId === p.id && e.start === h.start && e.end === h.end) return e.eventId
    }
    return ""
  }

  // Hold each slot on the Maybe calendar under `holdTitle`; remember the proposal.
  function propose(opts) {
    if (working) return false
    var title = Model.cleanTitle(opts.title)
    var slots = opts.slots || []
    if (title === "" || slots.length === 0) return false
    if (holdCalendarId === null) { proposalError = opts.noCalendarText || "No Maybe calendar"; return false }
    var holdTitle = Model.cleanTitle(opts.holdTitle || title)
    var p = { id: "p" + Date.now(), title: title, holdTitle: holdTitle, created: Date.now(), expiry: opts.expiry || "never",
              zone: Model.validTimeZone(opts.zone) ? opts.zone : "", calendarId: opts.calendarId, holds: [] }
    working = true
    proposalError = ""
    slots.forEach(function(s, n) {
      root.enqueue(Model.addEventCommand({ title: holdTitle, start: s.start, end: s.end, calendarId: root.holdCalendarId, timeZone: root.timeZone }), function(code, out, err) {
        if (code === 0) p.holds.push({ eventId: Model.createdEventId(out), start: s.start, end: s.end })
        else root.proposalError = Model.failureText(out, err)
        if (n < slots.length - 1) return
        root.working = false
        if (p.holds.length === 0) return
        p.holds.sort(function(a, b) { return a.start - b.start })
        root.proposals = root.proposals.concat([p])
        root.saveProposals()
        root.proposed(p.id)
        root.refresh()
      })
    })
    return true
  }

  // Keep one hold: move it to the real calendar under the real title (inviting
  // someone, if given), then let the others go.
  function confirmHold(id, index, opts) {
    var p = proposalById(id)
    if (!p || working || index < 0 || index >= p.holds.length) return false
    var o = opts || {}
    var eventId = holdEventId(p, index)
    var calendarId = o.calendarId !== undefined && o.calendarId !== null ? o.calendarId : (p.calendarId !== null ? p.calendarId : (calendars.length > 0 ? calendars[0].id : null))
    var kept = p.holds[index]
    working = true
    proposalError = ""
    var finish = function() {
      var others = []
      for (var i = 0; i < p.holds.length; i++) if (i !== index) others.push(root.holdEventId(p, i))
      root.dropHolds(others, function() {
        root.working = false
        root.proposals = root.withoutProposal(p.id)
        root.saveProposals()
        root.settled("confirmed", p.id, p.title + "|" + kept.start + "|" + kept.end + "|" + others.length)
        root.refresh()
      })
    }
    if (eventId !== "") {
      enqueue(Model.confirmCommand({ eventId: eventId, calendarId: calendarId, title: p.title, invite: o.invite }), function(code, out, err) {
        if (code !== 0) { root.working = false; root.proposalError = Model.failureText(out, err); return }
        finish()
      })
    } else {
      // The hold was never found in HEY: make the real event instead.
      enqueue(Model.addEventCommand({ title: p.title, start: kept.start, end: kept.end, calendarId: calendarId, timeZone: timeZone, invite: o.invite }), function(code, out, err) {
        if (code !== 0) { root.working = false; root.proposalError = Model.failureText(out, err); return }
        finish()
      })
    }
    return true
  }

  // Let every hold of a proposal go.
  function releaseProposal(id) {
    var p = proposalById(id)
    if (!p || working) return false
    working = true
    proposalError = ""
    var ids = []
    for (var i = 0; i < p.holds.length; i++) ids.push(holdEventId(p, i))
    dropHolds(ids, function() {
      root.working = false
      root.proposals = root.withoutProposal(p.id)
      root.saveProposals()
      root.settled("released", p.id, p.title + "|" + p.holds.length)
      root.refresh()
    })
    return true
  }

  // Delete holds; one already gone from HEY is no reason to stop. One we can
  // see on a calendar other than Maybe was confirmed in HEY: never delete it.
  function dropHolds(ids, done) {
    var kinds = {}
    for (var k in weeks) {
      var wk = weeks[k]
      for (var i = 0; i < wk.length; i++) kinds[wk[i].eventId] = wk[i].calendarKind
    }
    var list = ids.filter(function(x) { return Model.validEventId(x) && (kinds[x] === undefined || kinds[x] === "maybe") })
    if (list.length === 0) { done(); return }
    list.forEach(function(eventId, n) {
      root.enqueue(Model.deleteCommand(eventId), function(code, out, err) {
        if (code !== 0 && !/not.?found|404/i.test(out + err)) root.proposalError = Model.failureText(out, err)
        if (n === list.length - 1) done()
      })
    })
  }

  function setExpiry(id, expiry) {
    var changed = false
    var next = proposals.map(function(p) {
      if (p.id !== id || p.expiry === expiry) return p
      changed = true
      var copy = {}
      for (var k in p) copy[k] = p[k]
      copy.expiry = expiry
      copy.created = Date.now() // the clock starts when you choose it
      return copy
    })
    if (!changed) return
    proposals = next
    saveProposals()
  }

  function checkExpiry() {
    if (!proposalsLoaded || working) return
    for (var i = 0; i < proposals.length; i++) {
      if (Model.proposalExpired(proposals[i], Date.now())) { releaseProposal(proposals[i].id); return }
    }
  }

  Timer { interval: 10 * 60 * 1000; running: root.proposals.length > 0; repeat: true; onTriggered: root.checkExpiry() }
  onWorkingChanged: if (!working) Qt.callLater(checkExpiry)

  Process {
    id: stateDirProcess
    running: true
    command: ["mkdir", "-p", root.stateDir]
    onExited: proposalsFile.reload()
  }

  FileView {
    id: proposalsFile
    path: root.stateDir + "/proposals.json"
    atomicWrites: true
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: {
      var parsed = Model.parseProposals(text())
      root.proposals = parsed.proposals
      root.recentZones = parsed.recentZones
      root.proposalsLoaded = true
      root.checkExpiry()
    }
    onLoadFailed: root.proposalsLoaded = true
  }

  // ---- other time zones ----
  property var zoneInfo: ({})          // zone -> { transitions, now }
  property var allZones: []
  property var _zoneQueue: []
  property string _zoneNow: ""

  function rememberZone(zone) {
    if (!Model.validTimeZone(zone) || zone === timeZone) return
    var list = [zone].concat(recentZones.filter(function(z) { return z !== zone })).slice(0, 6)
    if (list.join() === recentZones.join()) return
    recentZones = list
    saveProposals()
  }

  function ensureZone(zone) {
    if (!Model.validTimeZone(zone) || zoneInfo[zone] !== undefined || _zoneQueue.indexOf(zone) >= 0 || _zoneNow === zone) return
    _zoneQueue = _zoneQueue.concat([zone])
    nextZone()
  }

  function nextZone() {
    if (zoneNowProcess.running || zdumpProcess.running || _zoneQueue.length === 0) return
    var q = _zoneQueue.slice()
    _zoneNow = q.shift()
    _zoneQueue = q
    zoneNowProcess.command = ["env", "TZ=" + _zoneNow, "date", "+%z"]
    zoneNowProcess.running = true
  }

  property int _zoneOffsetNow: 0
  Process {
    id: zoneNowProcess
    running: false
    command: []
    stdout: StdioCollector { id: zoneNowOut; waitForEnd: true }
    onExited: function(exitCode) {
      var off = Model.parseUtcOffset(zoneNowOut.text)
      root._zoneOffsetNow = off === null ? 0 : off
      var y = new Date().getFullYear()
      zdumpProcess.command = ["zdump", "-V", "-c", (y - 1) + "," + (y + 3), root._zoneNow]
      zdumpProcess.running = true
    }
  }

  Process {
    id: zdumpProcess
    running: false
    command: []
    stdout: StdioCollector { id: zdumpOut; waitForEnd: true }
    onExited: function(exitCode) {
      var next = {}
      for (var k in root.zoneInfo) next[k] = root.zoneInfo[k]
      next[root._zoneNow] = { transitions: exitCode === 0 ? Model.parseZdump(zdumpOut.text) : [], now: root._zoneOffsetNow }
      root.zoneInfo = next
      root._zoneNow = ""
      root.nextZone()
    }
  }

  Process {
    id: allZonesProcess
    running: true
    command: ["timedatectl", "list-timezones"]
    stdout: StdioCollector { id: allZonesOut; waitForEnd: true }
    onExited: function(exitCode) {
      if (exitCode === 0) root.allZones = String(allZonesOut.text || "").split("\n").filter(function(z) { return Model.validTimeZone(z) })
    }
  }

  Process {
    id: calendarsProcess
    running: false
    command: ["setpriv", "--pdeathsig", "TERM", "timeout", "30", "hey", "calendar", "list", "--json"]
    stdout: StdioCollector { id: calendarsOut; waitForEnd: true }
    onExited: function(exitCode) {
      if (exitCode !== 0) return
      root.calendars = Model.writableCalendars(calendarsOut.text)
      root.holdCalendarId = Model.holdCalendar(calendarsOut.text)
    }
  }

  Process {
    id: zoneProcess
    running: true
    command: ["timedatectl", "show", "-p", "Timezone", "--value"]
    stdout: StdioCollector { id: zoneOut; waitForEnd: true }
    onExited: function(exitCode) {
      var tz = String(zoneOut.text || "").trim()
      if (exitCode === 0 && Model.validTimeZone(tz)) root.timeZone = tz
    }
  }

  Component.onDestruction: {
    if (watchProcess.running) { _stopping = true; watchProcess.running = false }
  }
}

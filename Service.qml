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
  // Nothing to show until HEY is set up: the card shows the setup steps instead.
  // setupPreview ("missing" | "signedout") shows a step without changing
  // anything, for screenshots and testing (IPC `setup`).
  property string setupPreview: ""
  readonly property bool showMissing: setupPreview === "missing" || (setupPreview === "" && cliMissing)
  readonly property bool showSignedOut: setupPreview === "signedout" || (setupPreview === "" && signedOut)
  readonly property bool needsSetup: !demo && (showMissing || showSignedOut)
  // There is something to draw: HEY's weeks, or the demo's.
  readonly property bool ready: demo || loaded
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
    if (loaded && calendars.length === 0 && holdCalendarId === null && !calendarsProcess.running && !demo) calendarsProcess.running = true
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
    var from = Date.parse(key + "T00:00:00")
    if (demo) return Model.withHolds(shown(demoWeek(key)), shownProposals, from, Model.addDays(from, 7))
    if (list === undefined) return null
    return Model.withHolds(shown(Model.visibleEvents(list, calendarOverrides)), shownProposals, from, Model.addDays(from, 7))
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
    if (demo) all = demoWeek(thisWeekKey()).concat(demoWeek(nextWeekKey()))
    events = Model.withHolds(shown(Model.visibleEvents(all, calendarOverrides)), shownProposals)
  }

  onCalendarOverridesChanged: rebuild()

  // ---- opening things ----
  function openInHey(event) {
    if (demo) return
    var url = event && event.heyUrl ? event.heyUrl : "https://app.hey.com/calendar"
    if (!Model.isHttpsUrl(url)) return
    if (String(settings.openWith || "app") === "browser") Qt.openUrlExternally(url)
    else Quickshell.execDetached(["omarchy-launch-webapp", url])
  }

  function join(event) {
    if (demo) return
    var url = event ? Model.isHttpsUrl(event.joinUrl) : ""
    if (url) Qt.openUrlExternally(url)
  }

  function signIn() {
    Quickshell.execDetached(["omarchy-launch-floating-terminal-with-presentation", "hey auth login"])
  }

  // Setup links. Heyday never installs anything: it says what's needed, and
  // the person does it (the commands are copied, not run).
  readonly property string signupUrl: "https://www.hey.com/"
  readonly property string guideUrl: "https://github.com/lordyoyi/heyday#requirements"
  readonly property string installCommand: "omarchy pkg add hey-cli"
  readonly property string signInCommand: "hey auth login"
  function openSignup() { Qt.openUrlExternally(signupUrl) }
  function openGuide() { Qt.openUrlExternally(guideUrl) }

  // While setup is missing, look again every 20 s, so the card moves on by
  // itself once hey is installed or signed in. A missing binary fails at once;
  // a signed-out CLI answers from its own config.
  Timer {
    interval: 20000
    repeat: true
    running: !root.demo && (root.cliMissing || root.signedOut)
    onTriggered: if (!root.loading) root.refresh()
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
    Qt.callLater(checkExpiry)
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
    if (demo) return demoAdd(opts)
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
    // A command that couldn't be built (bad time, bad id) is a failure, never a success.
    if (!_op.cmd) { var skip = _op; _op = null; skip.done(1, "", "invalid command"); runOps(); return }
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
      catch (e) { console.warn("heyday: " + e) }
      root.runOps()
    }
  }

  // ---- proposals: times offered and held on the Maybe calendar until one is confirmed ----
  readonly property string stateDir: Quickshell.env("HOME") + "/.local/state/io.github.lordyoyi.heyday"
  readonly property string stateDirShown: "~/.local/state/io.github.lordyoyi.heyday"
  property var proposals: []
  property var recentZones: []
  property var holdCalendarId: null
  property bool proposalsLoaded: false
  property bool working: false        // a proposal is being written, confirmed or released
  property string proposalError: ""
  signal proposed(string id)
  signal settled(string kind, string id, string summary)


  function saveProposals() {
    // Real proposals are saved even while the demo is on (a real Propose may
    // finish after it started); the demo keeps its own demoProposals.
    if (!storageReady) return // the card says why (storageFailed); what's on disk stays as it was
    proposalsFile.setText(Model.serializeProposals(proposals, recentZones))
    Qt.callLater(checkStorage) // a write must not leave anything looser behind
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
    if (demo) return demoPropose(opts)
    var title = Model.cleanTitle(opts.title)
    var slots = opts.slots || []
    if (title === "" || slots.length === 0) return false
    if (holdCalendarId === null) { proposalError = opts.noCalendarText || "No Maybe calendar"; return false }
    if (!storageReady || !proposalsLoaded) return false // holds nobody keeps track of would be left behind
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
  // someone, if given), and only once HEY has saved it let the others go, each
  // checked against HEY first (see dropHolds). The others leave the view at once;
  // if the confirmation fails they come back untouched, and any HEY couldn't
  // release come back as a proposal of their own, for a retry.
  function confirmHold(id, index, opts) {
    if (demo) return demoConfirm(id, index, opts)
    var p = proposalById(id)
    if (!p || working || releasing[p.id] || index < 0 || index >= p.holds.length) return false
    var o = opts || {}
    var eventId = holdEventId(p, index)
    var calendarId = o.calendarId !== undefined && o.calendarId !== null ? o.calendarId : (p.calendarId !== null ? p.calendarId : (calendars.length > 0 ? calendars[0].id : null))
    if (calendarId === null || calendarId === undefined) { proposalError = o.noCalendarText || "No calendar to keep it in"; return false }
    var kept = p.holds[index]
    var otherHolds = [], others = []
    for (var i = 0; i < p.holds.length; i++) if (i !== index) {
      otherHolds.push(p.holds[i])
      others.push({ eventId: holdEventId(p, i), start: p.holds[i].start, end: p.holds[i].end })
    }
    working = true
    proposalError = ""
    proposals = proposals.map(function(q) { return q.id === p.id ? root.withHoldsOf(q, [kept]) : q })

    var cmd = eventId !== ""
      ? Model.confirmCommand({ eventId: eventId, calendarId: calendarId, title: p.title, invite: o.invite })
      // The hold was never found in HEY: make the real event instead.
      : Model.addEventCommand({ title: p.title, start: kept.start, end: kept.end, calendarId: calendarId, timeZone: timeZone, invite: o.invite })
    Model.confirmThenRelease({ eventId: eventId, start: kept.start, end: kept.end }, others, {
      confirm: function(cb) {
        root.enqueue(cmd, function(code, out, err) {
          if (code !== 0) root.proposalError = Model.failureText(out, err)
          cb(code === 0)
        })
      },
      fetchWeek: root.fetchWeekFor,
      remove: root.removeHold
    }, function(ok, results, state) {
      root.working = false
      // HEY no longer has it as that hold (confirmed, moved or deleted there), or couldn't say.
      if (!ok && state !== "failed") root.proposalError = state === "unknown" ? (o.unreachableText || "HEY didn't answer; nothing changed") : (o.changedText || "It changed in HEY; nothing was confirmed")
      if (!ok) {
        // Nothing was released: the proposal is back as it was.
        root.proposals = root.proposals.map(function(q) { return q.id === p.id ? root.withHoldsOf(q, [kept].concat(otherHolds)) : q })
      } else {
        root.settleGone(others, results)
        var leftovers = otherHolds.filter(function(h, n) { return results[n] === "failed" })
        var next = root.withoutProposal(p.id)
        if (leftovers.length > 0) { var rest = root.withHoldsOf(p, leftovers); rest.id = p.id + "r"; next.push(rest) }
        root.proposals = next
        root.settled("confirmed", p.id, p.title + "|" + kept.start + "|" + kept.end + "|" + results.filter(function(r) { return r === "deleted" }).length)
      }
      root.saveProposals()
      root.refresh()
    })
    if (others.length > 0) setGone(others.map(function(h) { return h.eventId }).filter(Model.validEventId), true)
    return true
  }

  function withHoldsOf(p, holds) {
    var copy = {}
    for (var k in p) copy[k] = p[k]
    copy.holds = holds
    return copy
  }

  // Let every hold of a proposal go. It leaves the view at once; each hold is
  // checked against HEY before it is deleted (see dropHolds), and any HEY
  // couldn't release come back as the proposal, for a retry. This is also what
  // an expiry runs, in the background.
  function releaseProposal(id) {
    if (demo) return demoRelease(id)
    var p = proposalById(id)
    if (!p || releasing[p.id]) return false
    var holds = []
    for (var i = 0; i < p.holds.length; i++) holds.push({ eventId: holdEventId(p, i), start: p.holds[i].start, end: p.holds[i].end })
    var mark = {}
    for (var k in releasing) mark[k] = true
    mark[p.id] = true
    releasing = mark
    proposalError = ""
    dropHolds(holds, function(results) {
      var left = {}
      for (var k in root.releasing) if (k !== p.id) left[k] = true
      root.releasing = left
      var leftovers = p.holds.filter(function(h, n) { return results[n] === "failed" })
      root.proposals = leftovers.length === 0 ? root.withoutProposal(p.id)
        : root.proposals.map(function(q) { return q.id === p.id ? root.withHoldsOf(q, leftovers) : q })
      root.saveProposals()
      root.settled("released", p.id, p.title + "|" + results.filter(function(r) { return r === "deleted" }).length)
      root.refresh()
    })
    return true
  }

  // Release holds ([{ eventId, start }]); done(results), see Model.releaseHolds.
  // Nothing is deleted on what the widget remembers: HEY is asked first, for the
  // week each hold is in, and only an event still on a Maybe calendar goes. One
  // that is on a real calendar now (confirmed in HEY), or isn't where we left it,
  // is left alone. They leave the view at once; any not deleted come back.
  function dropHolds(holds, done) {
    setGone(holds.map(function(h) { return h.eventId }).filter(Model.validEventId), true)
    Model.releaseHolds(holds, { fetchWeek: root.fetchWeekFor, remove: root.removeHold }, function(results) {
      root.settleGone(holds, results)
      done(results)
    })
  }

  function fetchWeekFor(key, cb) {
    var cmd = Model.validDate(key) ? Model.weekCommand(key) : null
    if (!cmd) { cb(1, ""); return }
    root.runAlongside(cmd, function(code, out, err) {
      if (code !== 0) root.proposalError = Model.failureText(out, err)
      cb(code, out)
    })
  }

  function removeHold(eventId, cb) {
    root.runAlongside(Model.deleteCommand(eventId), function(code, out, err) {
      if (code !== 0 && !/not.?found|404/i.test(out + err)) root.proposalError = Model.failureText(out, err)
      cb(code, out, err)
    })
  }

  // After a release: what wasn't deleted shows again.
  function settleGone(holds, results) {
    var back = []
    holds.forEach(function(h, n) { if (results[n] !== "deleted" && Model.validEventId(h.eventId)) back.push(h.eventId) })
    setGone(back, false)
  }

  // HEY ids being (or already) deleted: hidden from every view.
  property var goneIds: ({})
  property var releasing: ({})         // proposal id -> true while its holds are deleted
  readonly property bool releasingNow: Object.keys(releasing).length > 0
  readonly property var shownProposals: (demo ? demoProposals : proposals).filter(function(p) { return !root.releasing[p.id] })
  onShownProposalsChanged: rebuild()
  onGoneIdsChanged: rebuild()

  function setGone(ids, gone) {
    if (ids.length === 0) return
    var next = {}
    for (var k in goneIds) next[k] = true
    for (var i = 0; i < ids.length; i++) { if (gone) next[ids[i]] = true; else delete next[ids[i]] }
    goneIds = next
  }

  function shown(list) {
    return list.filter(function(e) { return !(e.eventId && root.goneIds[e.eventId]) })
  }

  // A hey command in its own process, beside the queue (deletes are slow: hey
  // looks the event up across two years first).
  function runAlongside(cmd, done) {
    var proc = alongside.createObject(root, { command: cmd })
    proc.doneWith.connect(function(code, out, err) {
      try { done(code, out, err) } catch (e) { console.warn("heyday: " + e) }
      Qt.callLater(function() { proc.destroy() })
    })
    proc.running = true
  }

  Component {
    id: alongside
    Process {
      id: proc
      signal doneWith(int code, string out, string err)
      running: false
      stdout: StdioCollector { id: procOut; waitForEnd: true }
      stderr: StdioCollector { id: procErr; waitForEnd: true }
      onExited: function(exitCode) { proc.doneWith(exitCode, String(procOut.text || ""), String(procErr.text || "")) }
    }
  }

  function setExpiry(id, expiry) {
    if (demo) { demoProposals = demoProposals.map(function(p) { return p.id === id ? root.withExpiry(p, expiry) : p }); return }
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
    if (demo || !proposalsLoaded || !loaded || working) return // holds are matched against loaded weeks
    for (var i = 0; i < proposals.length; i++) {
      if (!releasing[proposals[i].id] && Model.proposalExpired(proposals[i], Date.now())) releaseProposal(proposals[i].id)
    }
  }

  Timer { interval: 10 * 60 * 1000; running: root.proposals.length > 0; repeat: true; onTriggered: root.checkExpiry() }
  onWorkingChanged: if (!working) Qt.callLater(checkExpiry)

  // The proposals folder is private (0700) and its file 0600: titles and times
  // of meetings aren't for other accounts on the machine. Tightened on every
  // start (so folders made by earlier versions are fixed too) and after every
  // write, then checked: proposals are read or written only once every step
  // succeeded and the folder and file really are ours and private. Otherwise
  // proposals stay off and the card says why (storageFailed).
  property string storageState: "checking"   // "checking" | "ok" | "failed"
  readonly property bool storageReady: storageState === "ok"
  readonly property bool storageFailed: storageState === "failed"
  property int _storageStep: -1
  property string _storageUid: ""
  property bool _storageAgain: false

  function checkStorage() {
    if (stateDirProcess.running) { _storageAgain = true; return }
    var steps = Model.storageSteps(stateDir)
    if (steps.length === 0) { storageFail("no HOME"); return }
    _storageStep = 0
    _storageUid = ""
    stateDirProcess.command = steps[0]
    stateDirProcess.running = true
  }
  function storageFail(why) {
    if (storageState !== "failed") console.warn("heyday: proposals stay off, " + stateDir + " is not private: " + why)
    storageState = "failed"
  }

  Process {
    id: stateDirProcess
    stdout: StdioCollector { id: stateOut; waitForEnd: true }
    stderr: StdioCollector { id: stateErr; waitForEnd: true }
    onExited: function(exitCode) {
      var steps = Model.storageSteps(root.stateDir)
      var step = root._storageStep
      var out = String(stateOut.text || "")
      if (exitCode !== 0) root.storageFail(steps[step][0] + " exited " + exitCode + ": " + String(stateErr.text || "").trim())
      else if (step === 2) root._storageUid = out.trim()
      if (exitCode === 0 && step + 1 < steps.length) {
        root._storageStep = step + 1
        command = steps[step + 1]
        running = true
        return
      }
      if (exitCode === 0) {
        var problem = Model.storageProblem(out, root._storageUid, root.stateDir)
        if (problem !== "") root.storageFail(problem)
        else if (root.storageState !== "ok") { root.storageState = "ok"; proposalsFile.reload() }
      }
      root._storageStep = -1
      if (root._storageAgain) { root._storageAgain = false; Qt.callLater(root.checkStorage) }
    }
  }
  Component.onCompleted: checkStorage()
  // Fixed by hand (or a folder that's back): look again now and then, and go on by itself.
  Timer { interval: 30000; repeat: true; running: root.storageFailed; onTriggered: root.checkStorage() }

  FileView {
    id: proposalsFile
    path: root.storageReady ? root.stateDir + "/proposals.json" : ""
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

  // ---- demo: an invented week, nothing read from or written to HEY ----
  property bool demo: false
  property var demoProposals: []
  property var demoExtra: []           // events made while trying the demo
  property var _realCalendars: []
  readonly property var demoCalendars: [Model.DEMO_CALENDARS.work, Model.DEMO_CALENDARS.personal, Model.DEMO_CALENDARS.family]

  function setDemo(value) {
    var on = value === true
    if (on === demo) return
    if (on) {
      _realCalendars = calendars
      demoExtra = []
      demoProposals = [Model.demoProposal(Model.weekStart(Date.now()))]
      demo = true
      calendars = demoCalendars
    } else {
      demo = false
      calendars = _realCalendars
      demoProposals = []
      demoExtra = []
      refresh()
    }
    rebuild()
  }

  function demoWeek(key) {
    var from = Date.parse(key + "T00:00:00")
    var list = Model.parseWeek(Model.demoWeekText(from)).events
    var to = Model.addDays(from, 7)
    return list.concat(demoExtra.filter(function(e) { return e.start < to && e.end > from }))
  }

  function demoCalendar(id) {
    for (var i = 0; i < demoCalendars.length; i++) if (demoCalendars[i].id === id) return demoCalendars[i]
    return demoCalendars[0]
  }

  function demoEvent(title, start, end, calendarId) {
    var raw = { id: 990000 + demoExtra.length, title: title, starts_at: new Date(start).toISOString(), ends_at: new Date(end).toISOString(),
                calendar: demoCalendar(calendarId), attendance_status: "accepted" }
    return Model.parseWeek(JSON.stringify({ ok: true, data: [raw] })).events[0]
  }

  function demoAdd(opts) {
    var slots = opts.slots || [{ start: opts.start, end: opts.end }]
    var made = slots.map(function(s) { return root.demoEvent(Model.cleanTitle(opts.title), s.start, s.end, opts.calendarId) })
    demoExtra = demoExtra.concat(made)
    rebuild()
    created()
    return true
  }

  function demoPropose(opts) {
    var title = Model.cleanTitle(opts.title)
    if (title === "" || !opts.slots || opts.slots.length === 0) return false
    var p = { id: "demo-" + Date.now(), title: title, holdTitle: Model.cleanTitle(opts.holdTitle || title), created: Date.now(), expiry: "never",
              zone: Model.validTimeZone(opts.zone) ? opts.zone : "", calendarId: opts.calendarId,
              holds: opts.slots.map(function(s) { return { eventId: "", start: s.start, end: s.end } }) }
    demoProposals = demoProposals.concat([p])
    proposed(p.id)
    return true
  }

  function demoConfirm(id, index, opts) {
    var p = null
    for (var i = 0; i < demoProposals.length; i++) if (demoProposals[i].id === id) p = demoProposals[i]
    if (!p || index < 0 || index >= p.holds.length) return false
    var kept = p.holds[index]
    demoExtra = demoExtra.concat([demoEvent(p.title, kept.start, kept.end, p.calendarId)])
    demoProposals = demoProposals.filter(function(q) { return q.id !== id })
    settled("confirmed", id, p.title + "|" + kept.start + "|" + kept.end + "|" + (p.holds.length - 1))
    return true
  }

  function demoRelease(id) {
    var p = null
    for (var i = 0; i < demoProposals.length; i++) if (demoProposals[i].id === id) p = demoProposals[i]
    if (!p) return false
    demoProposals = demoProposals.filter(function(q) { return q.id !== id })
    settled("released", id, p.title + "|" + p.holds.length)
    return true
  }

  function withExpiry(p, expiry) {
    var copy = {}
    for (var k in p) copy[k] = p[k]
    copy.expiry = expiry
    copy.created = Date.now()
    return copy
  }

  onDemoExtraChanged: rebuild()

  // ---- other time zones ----
  property var zoneInfo: ({})          // zone -> { transitions, now }
  property var allZones: []
  property var _zoneQueue: []
  property string _zoneNow: ""

  function rememberZone(zone) {
    if (demo || !Model.validTimeZone(zone) || zone === timeZone) return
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
      var writable = Model.writableCalendars(calendarsOut.text)
      if (root.demo) root._realCalendars = writable; else root.calendars = writable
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

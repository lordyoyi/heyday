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
    return list === undefined ? null : Model.visibleEvents(list, calendarOverrides)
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
    events = Model.visibleEvents(all, calendarOverrides)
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

  function addEvent(opts) {
    if (creating) return false
    var cmd = Model.addEventCommand({ title: opts.title, start: opts.start, end: opts.end, calendarId: opts.calendarId, timeZone: timeZone })
    if (!cmd) return false
    createError = ""
    creating = true
    addProcess.command = cmd
    addProcess.running = true
    return true
  }

  Process {
    id: addProcess
    running: false
    command: []
    stdout: StdioCollector { id: addStdout; waitForEnd: true }
    stderr: StdioCollector { id: addStderr; waitForEnd: true }
    onExited: function(exitCode) {
      root.creating = false
      if (exitCode === 0) { root.createError = ""; root.created(); root.refresh() }
      else root.createError = Model.failureText(String(addStdout.text || ""), String(addStderr.text || ""))
    }
  }

  Process {
    id: calendarsProcess
    running: false
    command: ["setpriv", "--pdeathsig", "TERM", "timeout", "30", "hey", "calendar", "list", "--json"]
    stdout: StdioCollector { id: calendarsOut; waitForEnd: true }
    onExited: function(exitCode) { if (exitCode === 0) root.calendars = Model.writableCalendars(calendarsOut.text) }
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

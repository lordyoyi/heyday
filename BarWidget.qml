import QtQuick
import Quickshell
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "Model.js" as Model

// HEY Calendar in the bar: the next appointment at a glance, a card with
// today's and tomorrow's agenda, and a week view that opens from it.
BarWidget {
  id: root
  moduleName: "rodrigo.hey-calendar"

  Commons.Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  component PlainText: Text {
    textFormat: Text.PlainText
    font.family: Style.font.family
    color: root.cardText
  }

  // ---- the shared service ----
  readonly property var sharedService: bar && bar.shell && typeof bar.shell.serviceFor === "function"
    ? bar.shell.serviceFor(moduleName) : null
  Loader {
    id: localService
    active: !root.sharedService
    sourceComponent: Component { Service {} }
  }
  readonly property var service: sharedService || localService.item

  function pushSettings() { if (service) service.settings = settings }
  onSettingsChanged: pushSettings()
  onServiceChanged: pushSettings()
  Component.onCompleted: pushSettings()

  // ---- data ----
  readonly property var events: service ? service.events : []
  // For screenshots and tests: pretend it is this time (ms since epoch).
  property double previewNowMs: 0
  readonly property double nowMs: previewNowMs > 0 ? previewNowMs : (service ? service.nowMs : Date.now())
  readonly property var hours: Model.meetingHours(settings)
  readonly property var info: Model.barState(events, nowMs, {
    lookaheadMinutes: Number(setting("lookaheadMinutes", 180)),
    soonMinutes: Number(setting("soonMinutes", 15))
  })
  // Scrolling over the widget steps through what's coming; it snaps back after a few seconds.
  readonly property var coming: Model.upcoming(events, nowMs, 15)
  property int peek: -1
  readonly property var peekEvent: peek >= 0 && peek < coming.length ? coming[peek] : null
  readonly property string shownKind: peekEvent ? "peek" : info.kind
  readonly property var current: peekEvent || info.event
  // Overlapping confirmed events, id -> titles: marked in the card and the week.
  readonly property var clashes: Model.conflicts(events)

  function baseIndex() {
    if (!info.event) return -1
    for (var i = 0; i < coming.length; i++) if (coming[i].id === info.event.id) return i
    return -1
  }
  property real _wheel: 0
  function step(dir) {
    if (coming.length === 0) return
    var base = baseIndex()
    var at = peek >= 0 ? peek : base
    var next = at + dir
    if (next <= base || next < 0) peek = -1
    else peek = Math.min(next, coming.length - 1)
    peekReset.restart()
  }
  Timer { id: peekReset; interval: 4000; onTriggered: root.peek = -1 }
  readonly property bool showEmoji: String(setting("emoji", "auto")) !== "hide"
  readonly property real maxTitleWidth: Style.space(Number(setting("maxTitleWidth", 220)))

  readonly property color barFg: bar ? bar.barForeground : Commons.Color.foreground
  readonly property color cardText: Commons.Color.popups.text
  readonly property color cardDim: Qt.darker(cardText, 1.45)
  readonly property color accent: Commons.Color.accent
  readonly property color cardBg: Commons.Color.popups.background

  function colorFor(event) {
    return Model.calendarColor(event, service ? service.palette : {}, service ? service.calendarOverrides : {}, accent)
  }

  function alpha(c, a) { return Qt.rgba(c.r, c.g, c.b, a) }

  // ---- language and formats: follow Omarchy's language, live ----
  readonly property var loc: Qt.locale(Commons.I18n.formatLocale)
  // 12 or 24 hours: the timeFormat setting, else the bar clock's format, else the locale.
  readonly property bool use24: {
    var pick = String(setting("timeFormat", "auto"))
    if (pick === "24h") return true
    if (pick === "12h") return false
    if (service && service.clock24 !== null && service.clock24 !== undefined) return service.clock24
    var fromLocale = Model.uses24h(loc.timeFormat(Locale.ShortFormat))
    return fromLocale === null ? true : fromLocale
  }
  readonly property var durationFormat: ({ min: strings.t("duration.min"), h: strings.t("duration.h"), hm: strings.t("duration.hm") })

  function time(ms) { return use24 ? Model.hm(ms) : loc.toString(new Date(ms), "h:mm AP") }
  function hourLabel(ms) { return use24 ? Model.hm(ms) : loc.toString(new Date(ms), "h AP") }
  function span(a, b) { return time(a) + "–" + time(b) }
  function dur(minutes) { return Model.duration(minutes, durationFormat) }
  function cap(s) { s = String(s || ""); return s.length > 0 ? s.charAt(0).toUpperCase() + s.slice(1) : s }
  function longDate(ms) { return cap(loc.toString(new Date(ms), Model.withoutYear(loc.dateFormat(Locale.LongFormat)))) }
  function monthDay(ms) { return loc.toString(new Date(ms), Model.monthDayFormat(loc.dateFormat(Locale.LongFormat))) }
  function weekday(ms, long) { return cap(loc.dayName(new Date(ms).getDay(), long ? Locale.LongFormat : Locale.ShortFormat)) }
  function dayNumber(ms) { return loc.toString(new Date(ms), "d") }

  function rangeText(event) {
    if (event.allDay) return strings.t("allDay")
    return span(event.start, event.end)
  }

  function whenShort(ms) {
    var day = Model.dayStart(ms), today = Model.dayStart(nowMs)
    if (day === today) return time(ms)
    if (day === Model.addDays(today, 1)) return strings.t("tomorrow") + " " + time(ms)
    return weekday(ms, false) + " " + dayNumber(ms) + " " + time(ms)
  }

  function extraText() {
    if (!current) return ""
    if (shownKind === "peek") return "· " + (peek + 1) + "/" + coming.length
    if (info.kind === "soon") return "· " + strings.t("bar.in").arg(root.dur(info.minutesToStart))
    if (info.kind === "join") return strings.t("join") + " ↗"
    if (info.kind === "now") return "· " + strings.t("bar.left").arg(root.dur(info.minutesLeft))
    return ""
  }

  function tooltip() {
    if (!service) return ""
    if (service.cliMissing) return strings.t("status.cliMissing")
    if (service.signedOut) return strings.t("status.signedOut")
    if (!current) return strings.t("bar.nothingSoon")
    return current.title + "\n" + (shownKind === "peek" ? whenShort(current.start) + "–" + time(current.end) : rangeText(current))
      + (current.calendarName ? " · " + current.calendarName : "")
  }

  // ---- the bar ----
  property bool popupOpen: false
  property string mode: "agenda"
  function close() { popupOpen = false }
  function toggle() {
    if (!popupOpen) { mode = "agenda"; weekOffset = 0; selectedId = "" }
    popupOpen = !popupOpen
  }

  readonly property bool opened: popupOpen
  function open() { if (!popupOpen) toggle() }
  function openWeek() { if (!popupOpen) toggle(); mode = "week" }
  // Open the week the event falls in, with it picked.
  function showInWeek(event) {
    if (!event) return
    if (!popupOpen) toggle()
    weekOffset = Math.round((Model.weekStart(event.start) - Model.weekStart(nowMs)) / (7 * Model.DAY))
    selectedId = event.id
    mode = "week"
  }
  function refresh() { if (service) service.refresh() }

  // omarchy-shell rodrigo.hey-calendar toggle|open|week|close|refresh
  ShellIpc {
    target: "rodrigo.hey-calendar"
    function toggle(): void { root.toggle() }
    function open(): void { root.open() }
    function week(): void { root.openWeek() }
    function close(): void { root.close() }
    function refresh(): void { root.refresh() }
    // Screenshots and demos: pretend it is this local time ("2026-12-07T12:20"); "" goes back to now.
    function step(dir: int): void { root.step(dir) }
    function preview(when: string): void {
      var ms = when === "" ? 0 : Date.parse(when)
      root.previewNowMs = isFinite(ms) ? ms : 0
    }
  }

  readonly property bool joinState: shownKind === "join"
  readonly property bool soonState: shownKind === "soon"
  readonly property color pillFg: joinState ? cardBg : barFg

  implicitWidth: pill.width + Style.space(8)
  implicitHeight: barSize

  Rectangle {
    id: pill
    anchors.centerIn: parent
    height: Math.min(root.barSize - Style.space(4), Style.space(22))
    width: barRow.implicitWidth + (root.joinState || root.soonState || root.shownKind === "peek" ? Style.space(16) : Style.space(6))
    radius: Math.min(height / 2, Math.max(3, Style.cornerRadius))
    color: root.joinState ? root.accent : (root.soonState ? root.alpha(root.accent, 0.28)
      : (root.shownKind === "peek" ? root.alpha(root.barFg, 0.10) : "transparent"))
    Behavior on color { ColorAnimation { duration: Style.duration(180) } }

    Row {
      id: barRow
      anchors.centerIn: parent
      spacing: Style.space(6)

      Text {
        textFormat: Text.PlainText
        visible: !root.current
        anchors.verticalCenter: parent.verticalCenter
        text: "\u{F00ED}"
        color: root.service && (root.service.lastError !== "" || root.service.signedOut || root.service.cliMissing)
          ? Commons.Color.urgent : root.barFg
        font.family: root.bar ? root.bar.fontFamily : Style.font.family
        font.pixelSize: Style.font.icon
      }

      Text {
        textFormat: Text.PlainText
        visible: !!root.current && root.showEmoji && root.current.emoji !== ""
        anchors.verticalCenter: parent.verticalCenter
        text: root.current ? root.current.emoji : ""
        font.pixelSize: Math.round(Style.font.body * 0.95)
      }

      Rectangle {
        visible: !!root.current && !(root.showEmoji && root.current.emoji !== "")
        anchors.verticalCenter: parent.verticalCenter
        width: Style.space(8); height: width; radius: width / 2
        color: root.current && !root.current.tentative ? (root.joinState ? root.pillFg : root.colorFor(root.current)) : "transparent"
        border.width: root.current && root.current.tentative ? Math.max(1, Style.space(1.5)) : 0
        border.color: root.current ? root.colorFor(root.current) : "transparent"
      }

      Text {
        textFormat: Text.PlainText
        visible: !root.vertical && (root.shownKind === "next" || root.shownKind === "peek")
        anchors.verticalCenter: parent.verticalCenter
        text: !root.current ? "" : (root.shownKind === "peek" ? root.whenShort(root.current.start) : root.time(root.current.start))
        color: Qt.darker(root.pillFg, 1.3)
        font.family: root.bar ? root.bar.fontFamily : Style.font.family
        font.pixelSize: Style.font.body
      }

      Text {
        textFormat: Text.PlainText
        visible: !root.vertical && !!root.current
        anchors.verticalCenter: parent.verticalCenter
        width: Math.min(implicitWidth, root.maxTitleWidth)
        elide: Text.ElideRight
        text: root.current ? (root.showEmoji ? root.current.text : root.current.title) : ""
        color: root.pillFg
        font.family: root.bar ? root.bar.fontFamily : Style.font.family
        font.pixelSize: Style.font.body
        font.italic: !!root.current && root.current.tentative
      }

      Text {
        textFormat: Text.PlainText
        visible: !root.vertical && text !== ""
        anchors.verticalCenter: parent.verticalCenter
        text: root.extraText()
        color: root.pillFg
        font.family: root.bar ? root.bar.fontFamily : Style.font.family
        font.pixelSize: Style.font.body
        font.bold: root.joinState || root.soonState
        opacity: root.shownKind === "peek" ? 0.6 : 1
      }

      Rectangle {
        visible: !root.vertical && root.shownKind === "now"
        anchors.verticalCenter: parent.verticalCenter
        width: Style.space(32); height: Math.max(2, Style.space(3)); radius: height / 2
        color: root.alpha(root.barFg, 0.2)
        Rectangle {
          width: parent.width * info.progress; height: parent.height; radius: parent.radius
          color: root.current ? root.colorFor(root.current) : root.accent
        }
      }
    }
  }

  MouseArea {
    anchors.fill: parent
    hoverEnabled: true
    cursorShape: Qt.PointingHandCursor
    acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
    onClicked: function(mouse) {
      if (mouse.button === Qt.MiddleButton) { if (root.service) root.service.refresh(); return }
      if (mouse.button === Qt.LeftButton && root.joinState && root.service) { root.service.join(root.current); return }
      if (root.peekEvent) { var picked = root.peekEvent; root.peek = -1; root.showInWeek(picked); return }
      root.toggle()
    }
    onWheel: function(wheel) {
      var d = wheel.angleDelta.y !== 0 ? wheel.angleDelta.y : -wheel.angleDelta.x
      root._wheel += d
      while (Math.abs(root._wheel) >= 120) {
        var dir = root._wheel < 0 ? 1 : -1
        root._wheel += dir * 120
        root.step(dir)
      }
    }
    onEntered: if (root.bar) root.bar.showTooltip(root, root.tooltip())
    onExited: if (root.bar) root.bar.hideTooltip(root)
  }

  // ---- the card ----
  property int weekOffset: 0
  property string selectedId: ""
  readonly property double viewedWeekStart: Model.addDays(Model.weekStart(nowMs), 7 * weekOffset)
  readonly property string viewedWeekKey: Model.dateKey(viewedWeekStart)
  onViewedWeekKeyChanged: if (mode === "week" && service) service.viewWeek(viewedWeekKey)
  onModeChanged: if (mode === "week" && service) service.viewWeek(viewedWeekKey)

  PopupCard {
    id: popup
    anchorItem: root
    bar: root.bar
    owner: root
    open: root.popupOpen
    contentWidth: root.mode === "week" ? popup.fittedContentWidth(Style.space(1080)) : popup.fittedContentWidth(Style.space(440))
    contentHeight: popup.fittedContentHeight(root.mode === "week" ? weekView.implicitHeight : agendaView.implicitHeight)

    AgendaView {
      id: agendaView
      visible: root.mode === "agenda"
      width: parent.width
      widget: root
      strings: strings
    }

    WeekView {
      id: weekView
      visible: root.mode === "week"
      width: parent.width
      widget: root
      strings: strings
    }
  }
}

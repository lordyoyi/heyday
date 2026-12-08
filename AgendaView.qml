import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "Model.js" as Model

// The card: today and tomorrow, with free gaps inside meeting hours and a
// line where "now" is.
Column {
  id: view

  property var widget: null
  property var strings: null

  readonly property var service: widget ? widget.service : null
  readonly property double nowMs: widget ? widget.nowMs : Date.now()
  readonly property var events: widget ? widget.events : []
  readonly property var hours: widget ? widget.hours : Model.meetingHours({})
  readonly property color fg: Commons.Color.popups.text
  readonly property color dim: Qt.darker(fg, 1.45)
  readonly property color accent: Commons.Color.accent

  spacing: Style.space(4)

  component PlainText: Text {
    textFormat: Text.PlainText
    font.family: Style.font.family
    color: view.fg
  }

  function t(key) { return strings ? strings.t(key) : key }

  function daySummary(dayMs) {
    var list = Model.eventsOnDay(events, dayMs)
    var timed = 0
    for (var i = 0; i < list.length; i++) if (!list[i].allDay) timed++
    if (timed === 0) return ""
    var text = strings.tn("count.events", timed).arg(Commons.I18n.formatNumber(timed))
    if (!Model.isMeetingDay(dayMs, hours)) return text
    var busy = Model.busyMinutes(list, dayMs, hours)
    return text + (busy > 0 ? " · " + view.widget.dur(busy) : "")
  }

  // Under today's date: how full the day is and what comes next.
  readonly property string heroMeta: {
    if (!service || !widget) return ""
    if (service.needsSetup) return t("setup.meta")
    if (!service.ready) return t("status.loading")
    var today = Model.dayStart(nowMs)
    var summary = daySummary(today)
    var next = null
    var list = Model.eventsOnDay(events, today)
    for (var i = 0; i < list.length; i++) if (!list[i].allDay && list[i].start > nowMs) { next = list[i]; break }
    var parts = [summary !== "" ? summary : t("hero.free")]
    if (next) parts.push(strings.t("hero.next").arg(widget.time(next.start)))
    else if (summary !== "") parts.push(t("hero.done"))
    return parts.join(" · ")
  }

  readonly property var days: {
    var today = Model.dayStart(nowMs)
    return [today, Model.addDays(today, 1)]
  }

  // A calendar page: weekday on a band, the day's number under it.
  component DateTile: Rectangle {
    property double dayMs: 0
    width: Style.space(40)
    height: Style.space(44)
    radius: Math.max(4, Style.cornerRadius)
    color: "transparent"
    border.width: Math.max(1, Style.space(1.5))
    border.color: view.accent
    clip: true
    Rectangle {
      width: parent.width
      height: Style.space(14)
      color: view.accent
      PlainText {
        anchors.centerIn: parent
        text: view.widget ? view.widget.weekday(parent.parent.dayMs, false).toUpperCase() : ""
        color: Commons.Color.popups.background
        font.pixelSize: Math.max(8, Math.round(Style.font.caption * 0.9))
        font.bold: true
        font.letterSpacing: 0.8
      }
    }
    PlainText {
      anchors.horizontalCenter: parent.horizontalCenter
      y: Style.space(14)
      height: parent.height - Style.space(14)
      verticalAlignment: Text.AlignVCenter
      text: view.widget ? view.widget.dayNumber(parent.dayMs) : ""
      font.pixelSize: Style.font.display
      font.bold: true
    }
  }

  // Header: today's page, its date, how full it is, and whether HEY is live.
  PanelHero {
    width: view.width
    foreground: view.fg
    title: view.widget ? view.widget.longDate(view.nowMs) : ""
    meta: view.heroMeta
    iconComponent: Component { DateTile { dayMs: Model.dayStart(view.nowMs) } }
  }

  // Today as a strip: meeting hours lit, meetings in their calendar's color, a tick at now.
  Item {
    id: strip
    readonly property var day: view.widget ? Model.dayStrip(view.events, view.nowMs, view.hours, view.nowMs) : null
    visible: !!day && !!view.service && view.service.ready && !view.service.needsSetup && (day.segments.length > 0 || day.bandB > day.bandA)
    width: view.width
    height: visible ? Style.space(30) : Style.space(4)
    readonly property real trackY: Style.space(10)
    readonly property real trackH: Style.space(8)
    Rectangle {
      y: strip.trackY; width: parent.width; height: strip.trackH
      radius: height / 2
      color: Qt.rgba(view.fg.r, view.fg.g, view.fg.b, 0.06)
    }
    Rectangle {
      visible: !!strip.day && strip.day.bandB > strip.day.bandA
      x: strip.day ? strip.day.bandA * strip.width : 0
      y: strip.trackY
      width: strip.day ? (strip.day.bandB - strip.day.bandA) * strip.width : 0
      height: strip.trackH
      color: Qt.rgba(view.fg.r, view.fg.g, view.fg.b, 0.10)
    }
    Repeater {
      model: strip.day ? strip.day.segments : []
      Rectangle {
        required property var modelData
        readonly property color c: view.widget.colorFor(modelData.event)
        x: modelData.a * strip.width + 1
        y: strip.trackY
        width: Math.max(2, (modelData.b - modelData.a) * strip.width - 2)
        height: strip.trackH
        radius: Math.min(height / 2, Style.space(2))
        color: modelData.event.tentative ? "transparent" : Qt.rgba(c.r, c.g, c.b, modelData.event.end <= view.nowMs ? 0.45 : 0.95)
        border.width: modelData.event.tentative ? 1 : (view.widget.clashes[modelData.event.id] ? Math.max(1, Style.space(1.5)) : 0)
        border.color: modelData.event.tentative ? c : Commons.Color.urgent
      }
    }
    Rectangle {
      visible: !!strip.day && strip.day.now >= 0
      x: strip.day ? strip.day.now * strip.width - width / 2 : 0
      y: strip.trackY - Style.space(4)
      width: Math.max(2, Style.space(2)); height: strip.trackH + Style.space(8)
      radius: width / 2
      color: view.accent
    }
    PlainText {
      anchors.left: parent.left
      y: strip.trackY + strip.trackH + Style.space(2)
      text: strip.day && view.widget ? view.widget.hourLabel(strip.day.from) : ""
      color: view.dim; font.pixelSize: Math.round(Style.font.caption * 0.9)
    }
    PlainText {
      anchors.right: parent.right
      y: strip.trackY + strip.trackH + Style.space(2)
      text: strip.day && view.widget ? view.widget.hourLabel(strip.day.to) : ""
      color: view.dim; font.pixelSize: Math.round(Style.font.caption * 0.9)
    }
  }

  // Setup: what Heyday needs, step by step. It never installs anything: links
  // open in the browser, commands are copied for the person to run.
  component SetupStep: Item {
    id: step
    property int number: 1
    property bool done: false
    property string label: ""
    property string detail: ""
    property string actionText: ""
    property string actionIcon: ""
    signal action()
    width: view.width
    height: Math.max(stepText.implicitHeight, stepButton.implicitHeight) + Style.space(6)
    Rectangle {
      id: badge
      anchors.verticalCenter: parent.verticalCenter
      width: Style.space(22); height: width; radius: width / 2
      color: step.done ? view.accent : "transparent"
      border.width: step.done ? 0 : Math.max(1, Style.space(1.5))
      border.color: view.dim
      PlainText {
        anchors.centerIn: parent
        text: step.done ? "\u{F012C}" : String(step.number)
        color: step.done ? Commons.Color.popups.background : view.dim
        font.pixelSize: Style.font.caption
        font.bold: true
      }
    }
    Column {
      id: stepText
      anchors.left: badge.right
      anchors.leftMargin: Style.space(10)
      anchors.right: stepButton.left
      anchors.rightMargin: Style.space(8)
      anchors.verticalCenter: parent.verticalCenter
      spacing: Style.space(1)
      PlainText {
        width: parent.width
        text: step.label
        font.pixelSize: Style.font.body
        color: step.done ? view.dim : view.fg
        elide: Text.ElideRight
      }
      PlainText {
        width: parent.width
        visible: step.detail !== ""
        text: step.detail
        font.pixelSize: Style.font.caption
        color: view.dim
        elide: Text.ElideRight
      }
    }
    Button {
      id: stepButton
      anchors.right: parent.right
      anchors.verticalCenter: parent.verticalCenter
      visible: !step.done && step.actionText !== ""
      iconText: step.actionIcon
      text: step.actionText
      bordered: true
      onClicked: step.action()
    }
  }

  Column {
    id: setup
    width: view.width
    spacing: Style.space(6)
    visible: !!view.service && view.service.needsSetup
    property string copied: ""   // which command was just copied
    Timer { id: copiedTimer; interval: 2000; onTriggered: setup.copied = "" }
    function copy(which, text) {
      if (view.widget) view.widget.copyText(text)
      setup.copied = which
      copiedTimer.restart()
    }

    Item { width: 1; height: Style.space(4) }
    PlainText {
      width: parent.width
      text: view.t("setup.title")
      font.pixelSize: Style.font.subtitle
      font.bold: true
    }
    PlainText {
      width: parent.width
      wrapMode: Text.WordWrap
      text: view.service && view.service.showMissing ? view.t("setup.introMissing") : view.t("setup.introSignedOut")
      font.pixelSize: Style.font.body
      color: view.dim
    }
    Item { width: 1; height: Style.space(2) }
    SetupStep {
      number: 1
      label: view.t("setup.account")
      detail: "hey.com"
      actionIcon: "\u{F03CC}"
      actionText: view.t("setup.open")
      onAction: view.service.openSignup()
    }
    SetupStep {
      number: 2
      done: !!view.service && !view.service.showMissing
      label: view.t("setup.cli")
      detail: view.service ? view.service.installCommand : ""
      actionIcon: setup.copied === "install" ? "\u{F012C}" : "\u{F018F}"
      actionText: setup.copied === "install" ? view.t("setup.copied") : view.t("setup.copy")
      onAction: setup.copy("install", view.service.installCommand)
    }
    SetupStep {
      number: 3
      label: view.t("setup.signIn")
      detail: view.service ? view.service.signInCommand : ""
      readonly property bool canSignIn: !!view.service && !view.service.showMissing
      actionIcon: canSignIn ? "\u{F0339}" : (setup.copied === "login" ? "\u{F012C}" : "\u{F018F}")
      actionText: canSignIn ? view.t("signIn") : (setup.copied === "login" ? view.t("setup.copied") : view.t("setup.copy"))
      onAction: canSignIn ? view.service.signIn() : setup.copy("login", view.service.signInCommand)
    }
    PlainText {
      width: parent.width
      wrapMode: Text.WordWrap
      text: view.service && view.service.showMissing ? view.t("setup.hint") : view.t("setup.hintSignedOut")
      font.pixelSize: Style.font.caption
      color: view.dim
    }
    Item { width: 1; height: Style.space(2) }
    Row {
      spacing: Style.space(6)
      Button {
        iconText: "\u{F040D}"
        text: view.t("setup.tryDemo")
        selected: true
        bordered: true
        onClicked: view.service.setDemo(true)
      }
      Button {
        iconText: "\u{F14F7}"
        text: view.t("setup.guide")
        bordered: true
        onClicked: view.service.openGuide()
      }
    }
  }

  // Days
  Repeater {
    model: view.service && view.service.needsSetup ? [] : view.days

    Column {
      id: dayColumn
      required property var modelData
      required property int index
      width: view.width
      spacing: Style.space(2)

      readonly property var rows: Model.agendaRows(view.events, modelData, view.nowMs, view.hours)

      // Today is the header above; later days get a section title.
      Item {
        visible: dayColumn.index > 0
        width: parent.width
        height: visible ? dayTitle.implicitHeight + Style.space(18) : Style.space(2)
        Rectangle {
          anchors.top: parent.top
          anchors.topMargin: Style.space(6)
          width: parent.width; height: 1
          color: Qt.rgba(view.fg.r, view.fg.g, view.fg.b, 0.12)
        }
        PlainText {
          id: dayTitle
          anchors.left: parent.left
          anchors.bottom: parent.bottom
          anchors.bottomMargin: Style.space(2)
          text: (view.t("tomorrow") + " · " + (view.widget ? view.widget.longDate(dayColumn.modelData) : "")).toUpperCase()
          color: view.dim
          font.pixelSize: Style.font.caption
          font.bold: true
          font.letterSpacing: 1.2
          elide: Text.ElideRight
          width: Math.min(implicitWidth, parent.width - daySum.implicitWidth - Style.space(12))
        }
        PlainText {
          id: daySum
          anchors.right: parent.right
          anchors.bottom: parent.bottom
          anchors.bottomMargin: Style.space(2)
          text: view.daySummary(dayColumn.modelData)
          color: view.dim
          font.pixelSize: Style.font.caption
        }
      }

      Column {
        visible: dayColumn.rows.length === 0
        leftPadding: Style.space(8)
        topPadding: Style.space(6)
        bottomPadding: Style.space(6)
        spacing: Style.space(2)
        readonly property var after: view.service && view.service.ready && dayColumn.index === view.days.length - 1
          ? Model.nextEventAfter(view.events, Model.addDays(dayColumn.modelData, 1)) : null
        PlainText {
          text: view.service && !view.service.ready ? view.t("status.loading") : view.t("nothing")
          color: view.dim
          font.pixelSize: Style.font.body
        }
        PlainText {
          visible: !!parent.after
          width: view.width - Style.space(16)
          elide: Text.ElideRight
          text: parent.after ? view.strings.t("next.after").arg(view.widget.weekday(parent.after.start, true) + " " + view.widget.monthDay(parent.after.start) + ", " + view.widget.time(parent.after.start) + " · " + parent.after.title) : ""
          color: view.dim
          opacity: 0.8
          font.pixelSize: Style.font.caption
        }
      }

      Repeater {
        model: dayColumn.rows

        Loader {
          required property var modelData
          width: dayColumn.width
          sourceComponent: modelData.kind === "event" ? eventRow : (modelData.kind === "gap" ? gapRow : nowRow)
          property var row: modelData
        }
      }
    }
  }

  Component {
    id: eventRow
    Rectangle {
      id: rowItem
      readonly property var row: parent ? parent.row : null
      readonly property var ev: row ? row.event : null
      width: parent ? parent.width : 0
      height: Math.max(Style.space(40), body.implicitHeight + Style.space(12))
      radius: Math.max(3, Style.cornerRadius)
      readonly property bool picked: !!ev && !!view.widget && view.widget.selectedId === ev.id
      color: picked ? Qt.rgba(view.accent.r, view.accent.g, view.accent.b, 0.24)
        : hover.hovered ? Qt.rgba(view.fg.r, view.fg.g, view.fg.b, 0.08)
        : (row && row.current ? Qt.rgba(view.accent.r, view.accent.g, view.accent.b, 0.14) : "transparent")
      border.width: picked ? 1 : 0
      border.color: view.accent
      opacity: row && row.past ? 0.55 : 1

      HoverHandler { id: hover }
      TapHandler { onTapped: { if (view.service) view.service.openInHey(rowItem.ev); view.widget.close() } }

      PlainText {
        id: timeText
        x: Style.space(8)
        anchors.verticalCenter: parent.verticalCenter
        width: Style.space(92)
        text: rowItem.ev ? (rowItem.ev.allDay ? view.t("allDay")
          : (rowItem.row.startsBeforeDay ? "··· " : view.widget.time(rowItem.ev.start) + " ") + "– " + (rowItem.row.endsAfterDay ? "···" : view.widget.time(rowItem.ev.end))) : ""
        color: view.dim
        font.pixelSize: Style.font.bodySmall
      }

      Column {
        id: body
        anchors.left: timeText.right
        anchors.right: joinButton.visible ? joinButton.left : parent.right
        anchors.rightMargin: Style.space(8)
        anchors.verticalCenter: parent.verticalCenter
        spacing: Style.space(1)

        Row {
          spacing: Style.space(6)
          width: parent.width
          Rectangle {
            anchors.verticalCenter: parent.verticalCenter
            width: Style.space(8); height: width; radius: width / 2
            color: rowItem.ev && !rowItem.ev.tentative ? view.widget.colorFor(rowItem.ev) : "transparent"
            border.width: rowItem.ev && rowItem.ev.tentative ? Math.max(1, Style.space(1.5)) : 0
            border.color: rowItem.ev ? view.widget.colorFor(rowItem.ev) : "transparent"
          }
          PlainText {
            anchors.verticalCenter: parent.verticalCenter
            width: parent.width - Style.space(14)
            elide: Text.ElideRight
            text: rowItem.ev ? rowItem.ev.title : ""
            font.pixelSize: Style.font.body
            font.italic: !!rowItem.ev && rowItem.ev.tentative
            font.bold: !!rowItem.row && rowItem.row.current
          }
        }
        PlainText {
          width: parent.width
          leftPadding: Style.space(14)
          elide: Text.ElideRight
          color: view.dim
          font.pixelSize: Style.font.caption
          text: {
            if (!rowItem.ev) return ""
            if (rowItem.ev.held) return "\u{F051F} " + view.t("hold.agenda")
            var parts = []
            if (rowItem.ev.calendarName) parts.push(rowItem.ev.calendarName)
            if (rowItem.ev.tentative) parts.push(view.t("tentative"))
            if (rowItem.ev.location) parts.push(rowItem.ev.location)
            else if (rowItem.ev.joinLabel) parts.push(rowItem.ev.joinLabel)
            if (!rowItem.row.past && !rowItem.row.current && !rowItem.ev.allDay && rowItem.ev.start - view.nowMs < 3 * Model.HOUR && rowItem.ev.start > view.nowMs)
              parts.push(view.strings.t("bar.in").arg(view.widget.dur((rowItem.ev.start - view.nowMs) / Model.MINUTE)))
            if (rowItem.row.current) parts.push(view.strings.t("bar.left").arg(view.widget.dur((rowItem.ev.end - view.nowMs) / Model.MINUTE)))
            var kind = Model.meetingKind(rowItem.ev)
            return (kind === "online" ? "\u{F0BDC}  " : kind === "place" ? "\u{F07D9} " : "") + parts.join(" · ")
          }
        }
        PlainText {
          readonly property var clashWith: rowItem.ev && !rowItem.row.past ? view.widget.clashes[rowItem.ev.id] : null
          visible: !!clashWith
          width: parent.width
          leftPadding: Style.space(14)
          elide: Text.ElideRight
          color: Commons.Color.urgent
          font.pixelSize: Style.font.caption
          text: clashWith ? "\u{F0026}  " + view.strings.t("conflict.with").arg(clashWith.join(", ")) : ""
        }
      }

      Button {
        id: joinButton
        anchors.right: parent.right
        anchors.rightMargin: Style.space(6)
        anchors.verticalCenter: parent.verticalCenter
        visible: !!rowItem.ev && rowItem.ev.joinUrl !== "" && !(rowItem.row && rowItem.row.past)
        text: view.t("join") + (rowItem.ev && rowItem.ev.joinLabel ? " · " + rowItem.ev.joinLabel : "")
        bordered: true
        fontSize: Style.font.bodySmall
        onClicked: { view.service.join(rowItem.ev); view.widget.close() }
      }
    }
  }

  Component {
    id: gapRow
    Item {
      readonly property var row: parent ? parent.row : null
      width: parent ? parent.width : 0
      height: gapText.implicitHeight + Style.space(8)
      // Click free time to block it or make an event there.
      HoverHandler { id: gapHover; cursorShape: Qt.PointingHandCursor }
      TapHandler {
        onTapped: {
          var r = parent.row
          if (r) view.widget.compose(r.start, Math.min(r.end, r.start + Model.HOUR))
        }
      }
      Rectangle {
        anchors.left: parent.left; anchors.leftMargin: Style.space(8)
        anchors.right: gapText.left; anchors.rightMargin: Style.space(8)
        anchors.verticalCenter: parent.verticalCenter
        height: 1; color: Qt.rgba(view.fg.r, view.fg.g, view.fg.b, 0.15)
      }
      PlainText {
        id: gapText
        anchors.centerIn: parent
        color: gapHover.hovered ? view.accent : view.dim
        font.pixelSize: Style.font.caption
        text: parent.row ? (gapHover.hovered ? "\u{F00F3}  " : "") + view.strings.t("free").arg(view.widget.time(parent.row.start) + "–" + view.widget.time(parent.row.end)).arg(view.widget.dur(parent.row.minutes)) : ""
      }
      Rectangle {
        anchors.left: gapText.right; anchors.leftMargin: Style.space(8)
        anchors.right: parent.right; anchors.rightMargin: Style.space(8)
        anchors.verticalCenter: parent.verticalCenter
        height: 1; color: Qt.rgba(view.fg.r, view.fg.g, view.fg.b, 0.15)
      }
    }
  }

  Component {
    id: nowRow
    Item {
      width: parent ? parent.width : 0
      height: Style.space(14)
      Rectangle {
        id: nowDot
        x: Style.space(4)
        anchors.verticalCenter: parent.verticalCenter
        width: Style.space(7); height: width; radius: width / 2
        color: view.accent
      }
      PlainText {
        id: nowText
        anchors.left: nowDot.right; anchors.leftMargin: Style.space(6)
        anchors.verticalCenter: parent.verticalCenter
        text: view.t("now") + " " + view.widget.time(view.nowMs)
        color: view.accent
        font.pixelSize: Style.font.caption
        font.bold: true
      }
      Rectangle {
        anchors.left: nowText.right; anchors.leftMargin: Style.space(6)
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        height: Math.max(1, Style.space(1.5)); color: view.accent
      }
    }
  }

  // Footer (none while setting up: the setup card has its own buttons)
  Item { width: 1; height: Style.space(6); visible: !!view.service && !view.service.needsSetup }
  Rectangle { width: view.width; height: 1; color: Qt.rgba(view.fg.r, view.fg.g, view.fg.b, 0.12); visible: !!view.service && !view.service.needsSetup }
  Item { width: 1; height: Style.space(4); visible: !!view.service && !view.service.needsSetup }
  Item {
    width: view.width
    height: footerButtons.implicitHeight
    visible: !!view.service && !view.service.needsSetup
  Row {
    id: footerButtons
    spacing: Style.space(6)
    Button {
      iconText: "\u{F0A33}"
      text: view.t("week")
      selected: true
      bordered: true
      onClicked: view.widget.mode = "week"
    }
    Button {
      iconText: "\u{F03CC}"
      text: view.t("openHey")
      bordered: true
      visible: !!view.service && !view.service.demo
      onClicked: { if (view.service) view.service.openInHey(null); view.widget.close() }
    }
    Button {
      iconText: "\u{F0156}"
      text: view.t("demo.exit")
      bordered: true
      visible: !!view.service && view.service.demo
      onClicked: view.service.setDemo(false)
    }
  }

  // Whether HEY is live, quietly, opposite the buttons.
  Row {
    anchors.right: parent.right
    anchors.verticalCenter: parent.verticalCenter
    spacing: Style.space(5)
    Rectangle {
      anchors.verticalCenter: parent.verticalCenter
      width: Style.space(6); height: width; radius: width / 2
      visible: !!view.service && view.service.loaded && view.service.lastError === ""
      color: view.service && view.service.connected ? view.accent : view.dim
    }
    PlainText {
      anchors.verticalCenter: parent.verticalCenter
      font.pixelSize: Style.font.caption
      color: view.service && (view.service.lastError !== "" || view.service.storageFailed && !view.service.demo) ? Commons.Color.urgent : view.dim
      text: !view.service ? ""
        : view.service.demo ? view.t("status.demo")
        : view.service.lastError !== "" ? view.service.lastError
        : view.service.storageFailed ? view.t("storage.short")
        : view.service.connected ? view.t("status.live")
        : view.t("status.fromHey")
      elide: Text.ElideRight
      width: Math.min(implicitWidth, view.width - footerButtons.width - Style.space(24))
    }
  }
  }
}

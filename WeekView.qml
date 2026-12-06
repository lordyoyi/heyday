import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "Model.js" as Model

// The week at a glance: seven columns, meeting hours shaded, a strip for
// all-day and overnight events, free hours per day, and the details of the
// event you click.
Column {
  id: view

  property var widget: null
  property var strings: null

  readonly property var service: widget ? widget.service : null
  readonly property double nowMs: widget ? widget.nowMs : Date.now()
  readonly property var hours: widget ? widget.hours : Model.meetingHours({})
  readonly property double weekMs: widget ? widget.viewedWeekStart : Model.weekStart(Date.now())
  readonly property var weekEvents: {
    if (!service || !widget) return null
    var w = service.weeks // re-evaluate when weeks change
    return service.weekEvents(widget.viewedWeekKey)
  }
  readonly property var list: weekEvents || []
  readonly property var clashes: Model.conflicts(list)
  readonly property var range: Model.visibleHours(list, weekMs, hours)
  readonly property var spans: Model.spanningItems(list, weekMs)
  readonly property int spanRows: {
    var n = 0
    for (var i = 0; i < spans.length; i++) n = Math.max(n, spans[i].row + 1)
    return n
  }

  readonly property color fg: Commons.Color.popups.text
  readonly property color dim: Qt.darker(fg, 1.45)
  readonly property color accent: Commons.Color.accent
  readonly property color line: Qt.rgba(fg.r, fg.g, fg.b, 0.08)

  readonly property real gutter: Style.space(44)
  readonly property real colW: (width - gutter) / 7
  readonly property real hourH: Style.space(26)
  readonly property real spanH: Style.space(20)

  spacing: Style.space(8)

  component PlainText: Text {
    textFormat: Text.PlainText
    font.family: Style.font.family
    color: view.fg
  }

  function t(key) { return strings ? strings.t(key) : key }
  function dayMs(i) { return Model.addDays(weekMs, i) }

  readonly property var selected: {
    var id = widget ? widget.selectedId : ""
    for (var i = 0; i < list.length; i++) if (list[i].id === id) return list[i]
    return null
  }

  // Timed blocks for every day, laid out in lanes.
  readonly property var blocks: {
    var out = []
    for (var d = 0; d < 7; d++) {
      var items = Model.layoutDay(Model.eventsOnDay(list, dayMs(d)), dayMs(d), range.first, range.last)
      for (var i = 0; i < items.length; i++) {
        var it = items[i]
        if (Model.dayStart(it.event.start) !== Model.dayStart(it.event.end - 1) && !it.event.allDay) continue // in the strip
        out.push({ event: it.event, day: d, lane: it.lane, lanes: it.lanes, top: it.top, bottom: it.bottom })
      }
    }
    return out
  }

  // ---- header ----
  Item {
    width: view.width
    height: Style.spacing.controlHeight
    Row {
      anchors.left: parent.left
      anchors.verticalCenter: parent.verticalCenter
      spacing: Style.space(6)
      Button { iconText: Commons.I18n.rightToLeft ? "\u{F0142}" : "\u{F0141}"; bordered: true; tooltipText: view.t("week.previous"); onClicked: view.widget.weekOffset-- }
      Button { text: view.t("week.thisWeek"); bordered: true; selected: view.widget && view.widget.weekOffset === 0; onClicked: view.widget.weekOffset = 0 }
      Button { iconText: Commons.I18n.rightToLeft ? "\u{F0141}" : "\u{F0142}"; bordered: true; tooltipText: view.t("week.next"); onClicked: view.widget.weekOffset++ }
      PlainText {
        anchors.verticalCenter: parent.verticalCenter
        leftPadding: Style.space(8)
        text: view.widget.monthDay(view.weekMs) + " – " + view.widget.monthDay(view.dayMs(6)) + (new Date(view.dayMs(6)).getFullYear() !== new Date(view.nowMs).getFullYear() ? " " + new Date(view.dayMs(6)).getFullYear() : "")
        font.pixelSize: Style.font.subtitle
        font.bold: true
      }
      PlainText {
        anchors.verticalCenter: parent.verticalCenter
        visible: view.weekEvents === null
        text: view.t("status.loading")
        color: view.dim
        font.pixelSize: Style.font.caption
      }
    }
    Row {
      anchors.right: parent.right
      anchors.verticalCenter: parent.verticalCenter
      spacing: Style.space(6)
      PlainText {
        anchors.verticalCenter: parent.verticalCenter
        rightPadding: Style.space(6)
        color: view.dim
        font.pixelSize: Style.font.caption
        text: view.strings ? view.strings.t("week.meetingHours").arg(view.widget.time(Model.dayStart(view.nowMs) + view.hours.start * Model.MINUTE)).arg(view.widget.time(Model.dayStart(view.nowMs) + view.hours.end * Model.MINUTE)) : ""
      }
      Button { text: view.t("agenda"); bordered: true; onClicked: view.widget.mode = "agenda" }
    }
  }

  // ---- day names ----
  Row {
    Item { width: view.gutter; height: 1 }
    Repeater {
      model: 7
      Item {
        required property int index
        readonly property bool today: Model.dayStart(view.dayMs(index)) === Model.dayStart(view.nowMs)
        width: view.colW
        height: dayName.implicitHeight + Style.space(8)
        Rectangle {
          anchors.centerIn: parent
          width: dayName.implicitWidth + Style.space(14)
          height: dayName.implicitHeight + Style.space(4)
          radius: Math.max(3, Style.cornerRadius)
          color: parent.today ? view.accent : "transparent"
        }
        PlainText {
          id: dayName
          anchors.centerIn: parent
          text: view.widget.weekday(view.dayMs(parent.index), false) + " " + view.widget.dayNumber(view.dayMs(parent.index))
          color: parent.today ? Commons.Color.popups.background : (Model.isMeetingDay(view.dayMs(parent.index), view.hours) ? view.fg : view.dim)
          font.pixelSize: Style.font.body
          font.bold: parent.today
        }
      }
    }
  }

  // ---- all-day and overnight strip ----
  Item {
    width: view.width
    height: view.spanRows * (view.spanH + Style.space(3))
    visible: view.spanRows > 0
    Repeater {
      model: view.spans
      Rectangle {
        required property var modelData
        x: view.gutter + modelData.fromDay * view.colW + Style.space(2)
        y: modelData.row * (view.spanH + Style.space(3))
        width: (modelData.toDay - modelData.fromDay + 1) * view.colW - Style.space(4)
        height: view.spanH
        radius: Math.max(3, Style.cornerRadius)
        readonly property color c: view.widget.colorFor(modelData.event)
        readonly property bool picked: view.widget.selectedId === modelData.event.id
        color: picked ? c : Qt.rgba(c.r, c.g, c.b, 0.25)
        PlainText {
          anchors.fill: parent
          anchors.leftMargin: Style.space(6); anchors.rightMargin: Style.space(6)
          verticalAlignment: Text.AlignVCenter
          elide: Text.ElideRight
          font.pixelSize: Style.font.caption
          color: parent.picked ? Commons.Color.popups.background : view.fg
          text: modelData.event.title + (modelData.event.allDay ? "" : " · " + view.widget.time(modelData.event.start) + " → " + view.widget.time(modelData.event.end))
        }
        TapHandler { onTapped: view.widget.selectedId = modelData.event.id }
      }
    }
  }

  // ---- the grid ----
  Item {
    id: grid
    width: view.width
    height: (view.range.last - view.range.first) * view.hourH
    clip: true

    // Meeting-hours band and weekend shade, per column.
    Repeater {
      model: 7
      Rectangle {
        required property int index
        x: view.gutter + index * view.colW
        width: view.colW
        height: grid.height
        color: Model.isMeetingDay(view.dayMs(index), view.hours) ? "transparent" : Qt.rgba(0, 0, 0, 0.18)
        Rectangle {
          visible: Model.isMeetingDay(view.dayMs(parent.index), view.hours)
          width: parent.width
          y: (view.hours.start / 60 - view.range.first) * view.hourH
          height: (view.hours.end - view.hours.start) / 60 * view.hourH
          color: Qt.rgba(view.fg.r, view.fg.g, view.fg.b, 0.05)
        }
        Rectangle { width: 1; height: parent.height; color: view.line }
      }
    }

    // Hour lines and labels.
    Repeater {
      model: view.range.last - view.range.first
      Item {
        required property int index
        y: index * view.hourH
        width: grid.width
        height: view.hourH
        Rectangle { x: view.gutter; width: parent.width - view.gutter; height: 1; color: view.line }
        PlainText {
          visible: parent.index > 0
          width: view.gutter - Style.space(6)
          horizontalAlignment: Text.AlignRight
          y: -Math.round(implicitHeight / 2)
          text: view.widget.hourLabel(Model.dayStart(view.weekMs) + (view.range.first + parent.index) * Model.HOUR)
          color: view.dim
          font.pixelSize: Style.font.caption
        }
      }
    }

    // Free time: click for an hour from there, or drag to pick the span; the composer opens below.
    MouseArea {
      id: picker
      x: view.gutter
      width: grid.width - view.gutter
      height: grid.height
      cursorShape: Qt.CrossCursor
      property double pressMs: 0
      property bool dragging: false
      property int pressDay: 0
      function msAt(mx, my, day) {
        var minutes = view.range.first * 60 + Math.max(0, Math.min(grid.height, my)) / view.hourH * 60
        return view.dayMs(day) + minutes * Model.MINUTE
      }
      onPressed: function(mouse) {
        pressDay = Math.max(0, Math.min(6, Math.floor(mouse.x / view.colW)))
        pressMs = msAt(mouse.x, mouse.y, pressDay)
        dragging = false
      }
      onPositionChanged: function(mouse) {
        if (!pressed) return
        var ms = msAt(mouse.x, mouse.y, pressDay)
        if (!dragging && Math.abs(ms - pressMs) < 15 * Model.MINUTE) return
        dragging = true
        var a = Model.snap(Math.min(ms, pressMs), 30)
        var b = Model.snap(Math.max(ms, pressMs), 30) + 30 * Model.MINUTE
        view.widget.selectedId = ""
        view.widget.draft = { start: a, end: b }
      }
      onReleased: function(mouse) {
        if (dragging) { dragging = false; return }
        var d = Model.draftAt(Model.eventsOnDay(view.list, view.dayMs(pressDay)), pressMs)
        view.widget.compose(d.start, d.end)
      }
    }

    // Events.
    Repeater {
      model: view.blocks
      Rectangle {
        required property var modelData
        readonly property color c: view.widget.colorFor(modelData.event)
        readonly property bool picked: view.widget.selectedId === modelData.event.id
        readonly property bool clash: !!view.clashes[modelData.event.id]
        readonly property real laneW: (view.colW - Style.space(4)) / modelData.lanes
        x: view.gutter + modelData.day * view.colW + Style.space(2) + modelData.lane * laneW
        y: modelData.top / 60 * view.hourH + 1
        width: laneW - (modelData.lanes > 1 ? Style.space(1) : 0)
        height: Math.max(Style.space(16), (modelData.bottom - modelData.top) / 60 * view.hourH - 2)
        radius: Math.max(3, Style.cornerRadius)
        color: picked ? c : Qt.rgba(c.r, c.g, c.b, modelData.event.tentative ? 0.12 : 0.28)
        border.width: clash ? Math.max(1, Style.space(1.5)) : (modelData.event.tentative ? 1 : 0)
        border.color: clash ? Commons.Color.urgent : c
        clip: true
        Column {
          x: Style.space(5); y: Style.space(2)
          width: parent.width - Style.space(8)
          PlainText {
            width: parent.width
            elide: Text.ElideRight
            maximumLineCount: Math.max(1, Math.floor((parent.parent.height - Style.space(16)) / (Style.font.caption * 1.3)))
            wrapMode: Text.Wrap
            text: modelData.event.title
            color: parent.parent.picked ? Commons.Color.popups.background : view.fg
            font.pixelSize: Style.font.caption
            font.bold: true
            font.italic: modelData.event.tentative
          }
          PlainText {
            visible: parent.parent.height > Style.space(30)
            text: view.widget.time(modelData.event.start) + "–" + view.widget.time(modelData.event.end)
            color: parent.parent.picked ? Commons.Color.popups.background : view.dim
            font.pixelSize: Style.font.caption
          }
        }
        Rectangle {
          visible: parent.clash
          anchors.right: parent.right; anchors.top: parent.top
          anchors.margins: Style.space(2)
          width: Style.space(13); height: width; radius: width / 2
          color: Commons.Color.urgent
          PlainText {
            anchors.centerIn: parent
            text: "!"
            color: Commons.Color.popups.background
            font.pixelSize: Math.round(Style.font.caption * 0.85)
            font.bold: true
          }
        }
        TapHandler { onTapped: view.widget.selectedId = modelData.event.id }
      }
    }

    // The draft.
    Rectangle {
      readonly property var d: view.widget ? view.widget.draft : null
      readonly property int day: d ? Math.round((Model.dayStart(d.start) - view.weekMs) / Model.DAY) : -1
      visible: !!d && day >= 0 && day < 7
      x: view.gutter + day * view.colW + Style.space(2)
      y: d ? ((d.start - view.dayMs(Math.max(0, day))) / Model.HOUR - view.range.first) * view.hourH + 1 : 0
      width: view.colW - Style.space(4)
      height: d ? Math.max(Style.space(16), (d.end - d.start) / Model.HOUR * view.hourH - 2) : 0
      radius: Math.max(3, Style.cornerRadius)
      color: Qt.rgba(view.accent.r, view.accent.g, view.accent.b, 0.22)
      border.width: Math.max(1, Style.space(2))
      border.color: view.accent
      PlainText {
        x: Style.space(5); y: Style.space(2)
        width: parent.width - Style.space(8)
        elide: Text.ElideRight
        text: parent.d && view.widget ? view.widget.span(parent.d.start, parent.d.end) : ""
        font.pixelSize: Style.font.caption
        font.bold: true
      }
    }

    // Now.
    Item {
      readonly property int day: Math.round((Model.dayStart(view.nowMs) - view.weekMs) / Model.DAY)
      readonly property real hourFloat: (view.nowMs - Model.dayStart(view.nowMs)) / Model.HOUR
      visible: day >= 0 && day < 7 && hourFloat >= view.range.first && hourFloat <= view.range.last
      x: view.gutter + day * view.colW - Style.space(3)
      y: (hourFloat - view.range.first) * view.hourH - Style.space(3)
      width: view.colW + Style.space(3)
      height: Style.space(6)
      Rectangle { width: Style.space(6); height: width; radius: width / 2; color: view.accent }
      Rectangle { x: Style.space(3); y: Style.space(2); width: parent.width - Style.space(3); height: Math.max(1, Style.space(2)); color: view.accent }
    }
  }

  // ---- free hours per day ----
  Row {
    PlainText {
      width: view.gutter - Style.space(6)
      horizontalAlignment: Text.AlignRight
      text: view.t("week.free")
      color: view.dim
      font.pixelSize: Style.font.caption
    }
    Item { width: Style.space(6); height: 1 }
    Repeater {
      model: 7
      PlainText {
        required property int index
        width: view.colW
        horizontalAlignment: Text.AlignHCenter
        readonly property bool meeting: Model.isMeetingDay(view.dayMs(index), view.hours)
        readonly property int minutes: meeting ? Model.freeMinutes(Model.eventsOnDay(view.list, view.dayMs(index)), view.dayMs(index), view.hours) : 0
        text: !meeting ? "—" : view.widget.dur(minutes)
        color: meeting && minutes > 0 ? view.accent : view.dim
        font.pixelSize: Style.font.bodySmall
        font.bold: meeting
      }
    }
  }

  // ---- the selected event ----
  Rectangle {
    visible: !!view.widget && !!view.widget.draft
    width: view.width
    height: visible ? composer.implicitHeight + Style.space(20) : 0
    radius: Math.max(3, Style.cornerRadius)
    color: Qt.rgba(view.accent.r, view.accent.g, view.accent.b, 0.08)
    border.width: 1
    border.color: Qt.rgba(view.accent.r, view.accent.g, view.accent.b, 0.4)
    Composer {
      id: composer
      x: Style.space(10); y: Style.space(10)
      width: parent.width - Style.space(20)
      widget: view.widget
      strings: view.strings
      visible: parent.visible
    }
  }

  Rectangle {
    visible: !view.widget || !view.widget.draft
    width: view.width
    height: visible ? detail.implicitHeight + Style.space(16) : 0
    radius: Math.max(3, Style.cornerRadius)
    color: Qt.rgba(view.fg.r, view.fg.g, view.fg.b, 0.05)

    PlainText {
      visible: !view.selected
      anchors.centerIn: parent
      text: view.t("week.pick")
      color: view.dim
      font.pixelSize: Style.font.bodySmall
    }

    Item {
      id: detail
      visible: !!view.selected
      x: Style.space(10); y: Style.space(8)
      width: parent.width - Style.space(20)
      implicitHeight: view.selected ? Math.max(info.implicitHeight, actions.implicitHeight) : Style.space(16)

      Column {
        id: info
        anchors.left: parent.left
        anchors.right: actions.left
        anchors.rightMargin: Style.space(12)
        spacing: Style.space(2)
        Row {
          spacing: Style.space(6)
          Rectangle {
            anchors.verticalCenter: parent.verticalCenter
            width: Style.space(8); height: width; radius: width / 2
            color: view.selected ? view.widget.colorFor(view.selected) : "transparent"
          }
          PlainText {
            text: view.selected ? view.selected.title : ""
            font.pixelSize: Style.font.body
            font.bold: true
            elide: Text.ElideRight
            width: Math.min(implicitWidth, info.width - Style.space(14))
          }
        }
        PlainText {
          leftPadding: Style.space(14)
          width: info.width
          elide: Text.ElideRight
          color: view.dim
          font.pixelSize: Style.font.caption
          text: {
            var e = view.selected
            if (!e) return ""
            var day = view.widget.weekday(e.start, false) + " " + view.widget.monthDay(e.start)
            var when = day + " · " + (e.allDay ? view.t("allDay") : view.widget.span(e.start, e.end))
            var parts = [when]
            if (e.calendarName) parts.push(e.calendarName)
            if (e.tentative) parts.push(view.t("tentative"))
            if (e.location) parts.push(e.location)
            var kind = Model.meetingKind(e)
            return (kind === "online" ? "\u{F0BDC}  " : kind === "place" ? "\u{F07D9} " : "") + parts.join(" · ")
          }
        }
        PlainText {
          readonly property var clashWith: view.selected ? view.clashes[view.selected.id] : null
          visible: !!clashWith
          leftPadding: Style.space(14)
          width: info.width
          elide: Text.ElideRight
          color: Commons.Color.urgent
          font.pixelSize: Style.font.caption
          text: clashWith ? "\u{F0026}  " + view.strings.t("conflict.with").arg(clashWith.join(", ")) : ""
        }
      }
      Row {
        id: actions
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        spacing: Style.space(6)
        Button {
          visible: !!view.selected && view.selected.joinUrl !== ""
          text: view.t("join") + (view.selected && view.selected.joinLabel ? " · " + view.selected.joinLabel : "")
          selected: true
          bordered: true
          onClicked: { view.service.join(view.selected); view.widget.close() }
        }
        Button {
          iconText: "\u{F03CC}"
          text: view.t("openHey")
          bordered: true
          onClicked: { view.service.openInHey(view.selected); view.widget.close() }
        }
      }
    }
  }
}

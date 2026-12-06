import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "Model.js" as Model

// The week, and planning in it: seven columns with meeting hours shaded, a
// strip for all-day and overnight events, free hours per day, an optional
// second zone beside the hours, and a side panel for the event, the slots
// you picked, or a proposal waiting for an answer.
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

  readonly property string zone: widget ? widget.otherZone : ""
  readonly property real panelW: Style.space(330)
  readonly property real gap: Style.space(14)
  readonly property real gridW: width - panelW - gap
  readonly property real zoneW: zone !== "" ? Style.space(46) : 0
  readonly property real gutter: Style.space(44) + zoneW
  readonly property real colW: (gridW - gutter) / 7
  property bool searching: false
  readonly property real hourH: Style.space(26)
  readonly property real spanH: Style.space(20)

  spacing: Style.space(8)

  component PlainText: Text {
    textFormat: Text.PlainText
    font.family: Style.font.family
    color: view.fg
  }

  function t(key) { return strings ? strings.t(key) : key }
  function proposalOf(e) {
    var list = service ? service.shownProposals : []
    for (var i = 0; i < list.length; i++) if (list[i].id === e.proposalId) return list[i]
    return null
  }
  // An hour row's label over there.
  function zoneHour(ms) {
    var d = widget.wallDate(zone, ms)
    if (d.getMinutes() !== 0 || widget.use24) return widget.timeIn(zone, ms)
    return widget.loc.toString(d, "h AP")
  }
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
      spacing: Style.space(4)
      PlainText {
        anchors.verticalCenter: parent.verticalCenter
        rightPadding: Style.space(2)
        text: view.t("pick.length")
        color: view.dim
        font.pixelSize: Style.font.caption
      }
      Repeater {
        model: [30, 45, 60, 90]
        Button {
          required property int modelData
          anchors.verticalCenter: parent.verticalCenter
          text: view.widget.dur(modelData)
          bordered: true
          selected: view.widget.pickMinutes === modelData
          fontSize: Style.font.caption
          onClicked: view.widget.pickMinutes = modelData
        }
      }
      Item { width: Style.space(8); height: 1 }
      Button {
        iconText: "\u{F01E7}"
        text: view.zone !== "" ? view.widget.cityOf(view.zone) + " · " + Model.gmtLabel(view.widget.offsetIn(view.zone, view.weekMs + 3 * Model.DAY)) : view.t("zone.button")
        bordered: true
        selected: view.zone !== "" || view.searching
        tooltipText: view.t("zone.tooltip")
        onClicked: {
          view.searching = !view.searching
          if (view.searching) Qt.callLater(function() { zoneField.forceActiveFocus() })
        }
      }
      Button { text: view.t("agenda"); bordered: true; onClicked: view.widget.mode = "agenda" }
    }
  }

  // ---- another zone: search a city ----
  Rectangle {
    id: zoneBox
    visible: view.searching
    width: view.width
    height: visible ? zoneColumn.implicitHeight + Style.space(16) : 0
    radius: Math.max(3, Style.cornerRadius)
    color: Qt.rgba(view.fg.r, view.fg.g, view.fg.b, 0.05)
    readonly property var results: view.service ? Model.searchCities(zoneField.text, view.service.allZones, 8) : []
    readonly property var recent: {
      var out = []
      var list = view.service ? view.service.recentZones : []
      for (var i = 0; i < list.length; i++) out.push(Model.cityForZone(list[i]))
      return out
    }
    function choose(zone) {
      view.widget.setZone(zone)
      zoneField.text = ""
      view.searching = false
      view.widget.typing = false
    }
    Column {
      id: zoneColumn
      x: Style.space(8); y: Style.space(8)
      width: parent.width - Style.space(16)
      spacing: Style.space(6)
      Row {
        spacing: Style.space(8)
        TextField {
          id: zoneField
          width: Style.space(260)
          placeholderText: view.t("zone.search")
          font.pixelSize: Style.font.body
          maximumLength: 60
          onActiveFocusChanged: if (view.widget) view.widget.typing = activeFocus
          onAccepted: { var r = zoneBox.results; if (r.length > 0) zoneBox.choose(r[0].zone) }
          Keys.onEscapePressed: function(event) { event.accepted = true; view.widget.close() }
        }
        Button {
          anchors.verticalCenter: parent.verticalCenter
          visible: view.zone !== ""
          text: view.t("zone.reset").arg(view.widget.cityOf(view.widget.ownZone))
          bordered: true
          fontSize: Style.font.caption
          onClicked: zoneBox.choose(view.widget.ownZone)
        }
      }
      Flow {
        width: parent.width
        spacing: Style.space(4)
        PlainText {
          visible: zoneField.text.trim() === "" && zoneBox.recent.length > 0
          height: Style.spacing.controlHeight
          verticalAlignment: Text.AlignVCenter
          rightPadding: Style.space(4)
          text: view.t("zone.recent")
          color: view.dim
          font.pixelSize: Style.font.caption
        }
        Repeater {
          model: zoneField.text.trim() === "" ? zoneBox.recent : zoneBox.results
          Button {
            required property var modelData
            text: (String(Commons.I18n.formatLocale).indexOf("es") === 0 ? modelData.es : modelData.en) + (modelData.country ? " · " + modelData.country : "")
            bordered: true
            selected: modelData.zone === view.zone
            fontSize: Style.font.caption
            onClicked: zoneBox.choose(modelData.zone)
          }
        }
        PlainText {
          visible: zoneField.text.trim() !== "" && zoneBox.results.length === 0
          height: Style.spacing.controlHeight
          verticalAlignment: Text.AlignVCenter
          text: view.t("zone.none")
          color: view.dim
          font.pixelSize: Style.font.caption
        }
      }
    }
  }

  Row {
    spacing: view.gap

    Column {
      id: left
      width: view.gridW
      spacing: Style.space(8)

      // ---- day names ----
      Row {
        Item {
          width: view.gutter
          height: 1
          PlainText {
            visible: view.zone !== ""
            width: view.zoneW - Style.space(4)
            y: Style.space(2)
            horizontalAlignment: Text.AlignRight
            elide: Text.ElideRight
            text: view.zone !== "" ? view.widget.cityOf(view.zone) : ""
            color: view.accent
            font.pixelSize: Math.round(Style.font.caption * 0.9)
            font.bold: true
          }
          PlainText {
            visible: view.zone !== ""
            x: view.zoneW
            width: Style.space(38)
            y: Style.space(2)
            horizontalAlignment: Text.AlignRight
            elide: Text.ElideRight
            text: view.t("zone.mine")
            color: view.dim
            font.pixelSize: Math.round(Style.font.caption * 0.9)
            font.bold: true
          }
        }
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
        width: view.gridW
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
            TapHandler { onTapped: { view.widget.proposalId = ""; view.widget.selectedId = modelData.event.id } }
          }
        }
      }

      // ---- the grid ----
      Item {
        id: grid
        width: view.gridW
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

        // The other zone's column.
        Rectangle {
          visible: view.zone !== ""
          width: view.zoneW - Style.space(2)
          height: grid.height
          radius: Math.max(3, Style.cornerRadius)
          color: Qt.rgba(view.accent.r, view.accent.g, view.accent.b, 0.07)
        }

        // Hour lines and labels.
        Repeater {
          model: view.range.last - view.range.first
          Item {
            required property int index
            readonly property double ms: view.dayMs(2) + (view.range.first + index) * Model.HOUR
            y: index * view.hourH
            width: grid.width
            height: view.hourH
            Rectangle { x: view.gutter; width: parent.width - view.gutter; height: 1; color: view.line }
            PlainText {
              visible: parent.index > 0 && view.zone !== ""
              width: view.zoneW - Style.space(6)
              horizontalAlignment: Text.AlignRight
              y: -Math.round(implicitHeight / 2)
              text: view.zone !== "" ? view.zoneHour(parent.ms) : ""
              color: view.accent
              font.pixelSize: Style.font.caption
            }
            PlainText {
              visible: parent.index > 0
              x: view.zoneW
              width: Style.space(44) - Style.space(6)
              horizontalAlignment: Text.AlignRight
              y: -Math.round(implicitHeight / 2)
              text: view.widget.hourLabel(Model.dayStart(view.weekMs) + (view.range.first + parent.index) * Model.HOUR)
              color: view.dim
              font.pixelSize: Style.font.caption
            }
          }
        }

        // Free time: a click picks `pickMinutes` from there (cut short by what follows), a drag picks its span.
        MouseArea {
          id: picker
          x: view.gutter
          width: grid.width - view.gutter
          height: grid.height
          cursorShape: Qt.CrossCursor
          property double pressMs: 0
          property bool dragging: false
          property int pressDay: 0
          property var live: null
          function msAt(my, day) {
            var minutes = view.range.first * 60 + Math.max(0, Math.min(grid.height, my)) / view.hourH * 60
            return view.dayMs(day) + minutes * Model.MINUTE
          }
          function busyOn(day) {
            var list = Model.eventsOnDay(view.list, view.dayMs(day)).slice()
            var picks = view.widget.picks
            for (var i = 0; i < picks.length; i++) list.push({ start: picks[i].start, end: picks[i].end, allDay: false, tentative: false })
            return list
          }
          onPressed: function(mouse) {
            pressDay = Math.max(0, Math.min(6, Math.floor(mouse.x / view.colW)))
            pressMs = msAt(mouse.y, pressDay)
            dragging = false
            live = null
          }
          onPositionChanged: function(mouse) {
            if (!pressed) return
            var ms = msAt(mouse.y, pressDay)
            if (!dragging && Math.abs(ms - pressMs) < 15 * Model.MINUTE) return
            dragging = true
            live = { start: Model.snap(Math.min(ms, pressMs), 30), end: Model.snap(Math.max(ms, pressMs), 30) + 30 * Model.MINUTE }
          }
          onReleased: function(mouse) {
            if (dragging && live) { view.widget.togglePick(live.start, live.end); dragging = false; live = null; return }
            var d = Model.draftAt(busyOn(pressDay), pressMs, view.widget.pickMinutes)
            view.widget.togglePick(d.start, d.end)
          }
        }

        // Events; holds of a proposal are dashed in the accent, with their place in it.
        Repeater {
          model: view.blocks
          Rectangle {
            id: block
            required property var modelData
            readonly property var ev: modelData.event
            readonly property bool held: !!ev.held
            readonly property var prop: held ? view.proposalOf(ev) : null
            readonly property color c: held ? view.accent : view.widget.colorFor(ev)
            readonly property bool picked: held ? (!!view.widget && view.widget.proposalId === ev.proposalId) : view.widget.selectedId === ev.id
            readonly property bool clash: !held && !!view.clashes[ev.id]
            readonly property real laneW: (view.colW - Style.space(4)) / modelData.lanes
            x: view.gutter + modelData.day * view.colW + Style.space(2) + modelData.lane * laneW
            y: modelData.top / 60 * view.hourH + 1
            width: laneW - (modelData.lanes > 1 ? Style.space(1) : 0)
            height: Math.max(Style.space(16), (modelData.bottom - modelData.top) / 60 * view.hourH - 2)
            radius: Math.max(3, Style.cornerRadius)
            color: held ? Qt.rgba(c.r, c.g, c.b, picked ? 0.30 : 0.12) : (picked ? c : Qt.rgba(c.r, c.g, c.b, ev.tentative ? 0.12 : 0.28))
            border.width: clash || held ? Math.max(1, Style.space(1.5)) : (ev.tentative ? 1 : 0)
            border.color: clash ? Commons.Color.urgent : c
            clip: true
            // Stripes: what is held, not booked.
            Canvas {
              visible: block.held
              anchors.fill: parent
              opacity: 0.35
              onPaint: {
                var g = getContext("2d")
                g.reset()
                g.strokeStyle = block.c
                g.lineWidth = 1
                for (var x = -height; x < width; x += 7) { g.beginPath(); g.moveTo(x, height); g.lineTo(x + height, 0); g.stroke() }
              }
              onWidthChanged: requestPaint()
              onHeightChanged: requestPaint()
            }
            Column {
              x: Style.space(5); y: Style.space(2)
              width: parent.width - Style.space(8)
              PlainText {
                width: parent.width
                elide: Text.ElideRight
                maximumLineCount: Math.max(1, Math.floor((block.height - Style.space(16)) / (Style.font.caption * 1.3)))
                wrapMode: Text.Wrap
                text: (block.held ? "\u{F051F} " : "") + block.ev.title
                color: block.picked && !block.held ? Commons.Color.popups.background : view.fg
                font.pixelSize: Style.font.caption
                font.bold: true
                font.italic: block.ev.tentative
              }
              PlainText {
                visible: block.height > Style.space(30)
                width: parent.width
                elide: Text.ElideRight
                text: block.held && block.prop
                  ? view.strings.t("hold.label").arg(block.prop.holds.findIndex(function(h) { return h.start === block.ev.start }) + 1).arg(block.prop.holds.length)
                  : view.widget.time(block.ev.start) + "–" + view.widget.time(block.ev.end)
                color: block.held ? view.accent : (block.picked ? Commons.Color.popups.background : view.dim)
                font.pixelSize: Style.font.caption
              }
            }
            Rectangle {
              visible: block.clash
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
            TapHandler {
              onTapped: {
                if (block.held) { view.widget.selectedId = ""; view.widget.proposalId = block.ev.proposalId; view.widget.picks = [] }
                else { view.widget.proposalId = ""; view.widget.selectedId = block.ev.id }
              }
            }
          }
        }

        // The picks, and the one being dragged.
        Repeater {
          model: view.widget ? view.widget.picks : []
          Rectangle {
            required property var modelData
            required property int index
            readonly property int day: Math.round((Model.dayStart(modelData.start) - view.weekMs) / Model.DAY)
            visible: day >= 0 && day < 7
            x: view.gutter + day * view.colW + Style.space(2)
            y: ((modelData.start - view.dayMs(Math.max(0, day))) / Model.HOUR - view.range.first) * view.hourH + 1
            width: view.colW - Style.space(4)
            height: Math.max(Style.space(16), (modelData.end - modelData.start) / Model.HOUR * view.hourH - 2)
            radius: Math.max(3, Style.cornerRadius)
            color: Commons.Color.popups.background
            border.width: Math.max(1, Style.space(2))
            border.color: view.accent
            clip: true
            Rectangle { anchors.fill: parent; radius: parent.radius; color: Qt.rgba(view.accent.r, view.accent.g, view.accent.b, 0.30) }
            Column {
              x: Style.space(5); y: Style.space(2)
              width: parent.width - Style.space(8)
              PlainText {
                width: parent.width
                elide: Text.ElideRight
                text: view.widget.span(modelData.start, modelData.end)
                font.pixelSize: Style.font.caption
                font.bold: true
              }
              PlainText {
                visible: view.zone !== "" && parent.parent.height > Style.space(30)
                width: parent.width
                elide: Text.ElideRight
                text: view.zone !== "" ? view.widget.spanIn(view.zone, modelData.start, modelData.end) : ""
                color: view.accent
                font.pixelSize: Style.font.caption
              }
            }
            TapHandler { onTapped: view.widget.removePick(index) }
          }
        }
        Rectangle {
          readonly property var d: picker.live
          readonly property int day: d ? Math.round((Model.dayStart(d.start) - view.weekMs) / Model.DAY) : -1
          visible: !!d && day >= 0 && day < 7
          x: view.gutter + day * view.colW + Style.space(2)
          y: d ? ((d.start - view.dayMs(Math.max(0, day))) / Model.HOUR - view.range.first) * view.hourH + 1 : 0
          width: view.colW - Style.space(4)
          height: d ? Math.max(Style.space(16), (d.end - d.start) / Model.HOUR * view.hourH - 2) : 0
          radius: Math.max(3, Style.cornerRadius)
          color: Qt.rgba(view.accent.r, view.accent.g, view.accent.b, 0.15)
          border.width: 1
          border.color: view.accent
          PlainText {
            x: Style.space(5); y: Style.space(2)
            text: parent.d ? view.widget.span(parent.d.start, parent.d.end) : ""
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

      // ---- free hours per day (holds count as taken) ----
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
    }

    // ---- the side panel ----
    Planner {
      width: view.panelW
      height: Math.max(implicitHeight, left.height)
      widget: view.widget
      strings: view.strings
      clashes: view.clashes
    }
  }
}

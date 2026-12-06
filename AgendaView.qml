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

  function dayLabel(dayMs, offset) {
    var name = Qt.locale(Commons.I18n.formatLocale).toString(new Date(dayMs), "dddd d MMMM")
    return t(offset === 0 ? "today" : "tomorrow") + " · " + name
  }

  function daySummary(dayMs) {
    var list = Model.eventsOnDay(events, dayMs)
    var timed = 0
    for (var i = 0; i < list.length; i++) if (!list[i].allDay) timed++
    if (!Model.isMeetingDay(dayMs, hours)) return timed === 0 ? "" : strings.tn("count.events", timed).arg(timed)
    var busy = Model.busyMinutes(list, dayMs, hours)
    return strings.tn("count.events", timed).arg(timed) + (busy > 0 ? " · " + Model.duration(busy) : "")
  }

  readonly property var days: {
    var today = Model.dayStart(nowMs)
    return [today, Model.addDays(today, 1)]
  }

  // Header
  Item {
    width: view.width
    height: Math.max(title.implicitHeight, status.implicitHeight) + Style.space(6)
    PlainText {
      id: title
      anchors.left: parent.left
      anchors.verticalCenter: parent.verticalCenter
      text: view.t("agenda")
      font.pixelSize: Style.font.subtitle
      font.bold: true
    }
    Row {
      id: status
      anchors.right: parent.right
      anchors.verticalCenter: parent.verticalCenter
      spacing: Style.space(6)
      Rectangle {
        anchors.verticalCenter: parent.verticalCenter
        width: Style.space(6); height: width; radius: width / 2
        visible: !!view.service && view.service.loaded && view.service.lastError === ""
        color: view.service && view.service.connected ? Commons.Color.accent : view.dim
      }
      PlainText {
        anchors.verticalCenter: parent.verticalCenter
        font.pixelSize: Style.font.caption
        color: view.service && view.service.lastError !== "" ? Commons.Color.urgent : view.dim
        text: !view.service ? ""
          : view.service.lastError !== "" ? view.service.lastError
          : view.service.loading && !view.service.loaded ? view.t("status.loading")
          : view.service.connected ? view.t("status.live")
          : view.t("status.fromHey")
        elide: Text.ElideRight
        width: Math.min(implicitWidth, view.width * 0.6)
      }
    }
  }

  // Signed out / CLI missing
  Column {
    width: view.width
    spacing: Style.space(8)
    visible: !!view.service && (view.service.signedOut || view.service.cliMissing)
    PlainText {
      width: parent.width
      wrapMode: Text.WordWrap
      text: view.service && view.service.cliMissing ? view.t("status.cliMissing") : view.t("status.signedOut")
      font.pixelSize: Style.font.body
    }
    Button {
      visible: !!view.service && view.service.signedOut
      text: view.t("signIn")
      bordered: true
      onClicked: view.service.signIn()
    }
  }

  // Days
  Repeater {
    model: view.service && (view.service.signedOut || view.service.cliMissing) ? [] : view.days

    Column {
      id: dayColumn
      required property var modelData
      required property int index
      width: view.width
      spacing: Style.space(2)

      readonly property var rows: Model.agendaRows(view.events, modelData, view.nowMs, view.hours)

      Item {
        width: parent.width
        height: dayTitle.implicitHeight + Style.space(index === 0 ? 8 : 16)
        PlainText {
          id: dayTitle
          anchors.left: parent.left
          anchors.bottom: parent.bottom
          anchors.bottomMargin: Style.space(4)
          text: view.dayLabel(dayColumn.modelData, dayColumn.index)
          font.pixelSize: Style.font.bodySmall
          font.bold: true
        }
        PlainText {
          anchors.right: parent.right
          anchors.bottom: parent.bottom
          anchors.bottomMargin: Style.space(4)
          text: view.daySummary(dayColumn.modelData)
          color: view.dim
          font.pixelSize: Style.font.caption
        }
        Rectangle {
          anchors.bottom: parent.bottom
          width: parent.width; height: 1
          color: Qt.rgba(view.fg.r, view.fg.g, view.fg.b, 0.12)
        }
      }

      PlainText {
        visible: dayColumn.rows.length === 0
        text: view.service && !view.service.loaded ? view.t("status.loading") : view.t("nothing")
        color: view.dim
        font.pixelSize: Style.font.body
        leftPadding: Style.space(8)
        topPadding: Style.space(6)
        bottomPadding: Style.space(6)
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
      color: hover.hovered ? Qt.rgba(view.fg.r, view.fg.g, view.fg.b, 0.08) : (row && row.current ? Qt.rgba(view.accent.r, view.accent.g, view.accent.b, 0.14) : "transparent")
      opacity: row && row.past ? 0.55 : 1

      HoverHandler { id: hover }
      TapHandler { onTapped: { if (view.service) view.service.openInHey(rowItem.ev); view.widget.close() } }

      PlainText {
        id: timeText
        x: Style.space(8)
        anchors.verticalCenter: parent.verticalCenter
        width: Style.space(92)
        text: rowItem.ev ? (rowItem.ev.allDay ? view.t("allDay")
          : (rowItem.row.startsBeforeDay ? "··· " : Model.hm(rowItem.ev.start) + " ") + "– " + (rowItem.row.endsAfterDay ? "···" : Model.hm(rowItem.ev.end))) : ""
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
            var parts = []
            if (rowItem.ev.calendarName) parts.push(rowItem.ev.calendarName)
            if (rowItem.ev.tentative) parts.push(view.t("tentative"))
            if (rowItem.ev.location) parts.push(rowItem.ev.location)
            else if (rowItem.ev.joinLabel) parts.push(rowItem.ev.joinLabel)
            if (!rowItem.row.past && !rowItem.row.current && !rowItem.ev.allDay && rowItem.ev.start - view.nowMs < 3 * Model.HOUR && rowItem.ev.start > view.nowMs)
              parts.push(view.strings.t("bar.in").arg(Model.duration((rowItem.ev.start - view.nowMs) / Model.MINUTE)))
            if (rowItem.row.current) parts.push(view.strings.t("bar.left").arg(Model.duration((rowItem.ev.end - view.nowMs) / Model.MINUTE)))
            return parts.join(" · ")
          }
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
      Rectangle {
        anchors.left: parent.left; anchors.leftMargin: Style.space(8)
        anchors.right: gapText.left; anchors.rightMargin: Style.space(8)
        anchors.verticalCenter: parent.verticalCenter
        height: 1; color: Qt.rgba(view.fg.r, view.fg.g, view.fg.b, 0.15)
      }
      PlainText {
        id: gapText
        anchors.centerIn: parent
        color: view.dim
        font.pixelSize: Style.font.caption
        text: parent.row ? view.strings.t("free").arg(Model.hm(parent.row.start) + "–" + Model.hm(parent.row.end)).arg(Model.duration(parent.row.minutes)) : ""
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
        text: view.t("now") + " " + Model.hm(view.nowMs)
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

  // Footer
  Item { width: 1; height: Style.space(6) }
  Rectangle { width: view.width; height: 1; color: Qt.rgba(view.fg.r, view.fg.g, view.fg.b, 0.12) }
  Item { width: 1; height: Style.space(4) }
  Row {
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
      onClicked: { if (view.service) view.service.openInHey(null); view.widget.close() }
    }
  }
}

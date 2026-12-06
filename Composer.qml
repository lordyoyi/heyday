import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "Model.js" as Model

// A new event on the free time picked in the week: block it in one click, or
// give it a title and a calendar and create it in HEY.
Item {
  id: composer

  property var widget: null
  property var strings: null

  readonly property var service: widget ? widget.service : null
  readonly property var draft: widget ? widget.draft : null
  readonly property var calendars: service ? service.calendars : []
  readonly property color fg: Commons.Color.popups.text
  readonly property color dim: Qt.darker(fg, 1.45)

  // The calendar it goes on; the first one HEY would pick until you choose.
  property var calendarId: null
  readonly property var calendar: {
    for (var i = 0; i < calendars.length; i++) if (calendars[i].id === calendarId) return calendars[i]
    return calendars.length > 0 ? calendars[0] : null
  }

  implicitHeight: column.implicitHeight

  component PlainText: Text {
    textFormat: Text.PlainText
    font.family: Style.font.family
    color: composer.fg
  }

  function t(key) { return strings ? strings.t(key) : key }

  function setEnd(end) {
    if (!draft) return
    end = Math.max(draft.start + 30 * Model.MINUTE, Math.min(draft.start + 12 * Model.HOUR, end))
    widget.draft = { start: draft.start, end: end }
  }

  function create(title) {
    if (!draft || !service) return
    var clean = Model.cleanTitle(title)
    if (clean === "") { titleField.forceActiveFocus(); return }
    service.addEvent({ title: clean, start: draft.start, end: draft.end, calendarId: calendar ? calendar.id : null })
  }

  // A fresh draft: clear the title and put the cursor there, ready to type.
  onDraftChanged: {
    if (!draft) return
    if (service) service.createError = ""
    Qt.callLater(function() { if (composer.visible && composer.draft) titleField.forceActiveFocus() })
  }

  Column {
    id: column
    width: parent.width
    spacing: Style.space(8)

    // When, and how long.
    Row {
      spacing: Style.space(8)
      Rectangle {
        anchors.verticalCenter: parent.verticalCenter
        width: Style.space(8); height: width; radius: width / 2
        color: composer.calendar && composer.service ? Model.calendarColor({ calendarColor: composer.calendar.color, calendarId: composer.calendar.id }, composer.service.palette, composer.service.calendarOverrides, Commons.Color.accent) : Commons.Color.accent
      }
      PlainText {
        anchors.verticalCenter: parent.verticalCenter
        text: composer.draft && composer.widget
          ? composer.widget.weekday(composer.draft.start, false) + " " + composer.widget.monthDay(composer.draft.start) + " · " + composer.widget.span(composer.draft.start, composer.draft.end)
          : ""
        font.pixelSize: Style.font.body
        font.bold: true
      }
      PlainText {
        anchors.verticalCenter: parent.verticalCenter
        text: composer.draft && composer.widget ? composer.widget.dur((composer.draft.end - composer.draft.start) / Model.MINUTE) : ""
        color: composer.dim
        font.pixelSize: Style.font.caption
      }
      Button {
        anchors.verticalCenter: parent.verticalCenter
        text: "−30"
        bordered: true
        fontSize: Style.font.caption
        onClicked: composer.setEnd(composer.draft.end - 30 * Model.MINUTE)
      }
      Button {
        anchors.verticalCenter: parent.verticalCenter
        text: "+30"
        bordered: true
        fontSize: Style.font.caption
        onClicked: composer.setEnd(composer.draft.end + 30 * Model.MINUTE)
      }
    }

    // What, and where it goes.
    Row {
      width: parent.width
      spacing: Style.space(8)
      TextField {
        id: titleField
        width: Math.min(Style.space(360), parent.width - calendarRow.width - Style.space(8))
        placeholderText: composer.t("compose.title")
        font.pixelSize: Style.font.body
        maximumLength: 200
        onAccepted: composer.create(text)
        onActiveFocusChanged: if (composer.widget) composer.widget.typing = activeFocus
        // Esc closes everything, as everywhere else in the card.
        Keys.onEscapePressed: function(event) { event.accepted = true; composer.widget.close() }
        Connections {
          target: composer.service
          function onCreated() { titleField.text = "" }
        }
      }
      Row {
        id: calendarRow
        anchors.verticalCenter: parent.verticalCenter
        spacing: Style.space(4)
        Repeater {
          model: composer.calendars
          Button {
            required property var modelData
            text: modelData.name
            selected: !!composer.calendar && composer.calendar.id === modelData.id
            bordered: true
            fontSize: Style.font.caption
            onClicked: composer.calendarId = modelData.id
          }
        }
      }
    }

    // Do it.
    Row {
      spacing: Style.space(6)
      Button {
        iconText: "\u{F00F3}"
        text: composer.t("compose.create")
        selected: true
        bordered: true
        opacity: titleField.text.trim() !== "" ? 1 : 0.5
        onClicked: composer.create(titleField.text)
      }
      Button {
        iconText: "\u{F0341}"
        text: composer.t("compose.block")
        bordered: true
        onClicked: composer.create(composer.t("compose.blockTitle"))
      }
      Button {
        text: composer.t("compose.cancel")
        onClicked: { composer.widget.draft = null; composer.widget.typing = false }
      }
      PlainText {
        anchors.verticalCenter: parent.verticalCenter
        leftPadding: Style.space(6)
        width: Math.min(implicitWidth + leftPadding, column.width * 0.45)
        elide: Text.ElideRight
        text: !composer.service ? ""
          : composer.service.creating ? composer.t("compose.creating")
          : composer.service.createError
        color: composer.service && composer.service.createError !== "" && !composer.service.creating ? Commons.Color.urgent : composer.dim
        font.pixelSize: Style.font.caption
      }
    }
  }
}

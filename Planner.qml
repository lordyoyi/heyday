import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "Model.js" as Model

// Beside the week: a proposal waiting for an answer, the event you clicked,
// the slots you picked (name them, then propose, book or block), or what's
// pending.
Rectangle {
  id: panel

  property var widget: null
  property var strings: null
  property var clashes: ({})

  readonly property var service: widget ? widget.service : null
  readonly property var proposal: widget ? widget.proposal : null
  readonly property var picks: widget ? widget.picks : []
  readonly property var ev: widget ? widget.selectedEvent : null
  readonly property string stage: proposal ? "proposal" : (ev ? "event" : (picks.length > 0 ? "picks" : "idle"))
  readonly property var proposals: service ? service.shownProposals : []
  readonly property var calendars: service ? service.calendars : []
  readonly property bool busy: !!service && (service.working || service.creating)
  readonly property string zone: widget ? widget.otherZone : ""

  readonly property color fg: Commons.Color.popups.text
  readonly property color dim: Qt.darker(fg, 1.45)
  readonly property color accent: Commons.Color.accent
  readonly property real pad: Style.space(10)

  // Where a new event goes; the first one HEY would pick until you choose.
  property var calendarId: null
  readonly property var calendar: {
    for (var i = 0; i < calendars.length; i++) if (calendars[i].id === calendarId) return calendars[i]
    return calendars.length > 0 ? calendars[0] : null
  }

  implicitHeight: body.implicitHeight + 2 * pad
  radius: Math.max(3, Style.cornerRadius)
  color: Qt.rgba(fg.r, fg.g, fg.b, 0.05)

  component PlainText: Text {
    textFormat: Text.PlainText
    font.family: Style.font.family
    color: panel.fg
    wrapMode: Text.Wrap
  }
  component Caption: PlainText {
    color: panel.dim
    font.pixelSize: Style.font.caption
  }
  component Tag: Rectangle {
    property alias text: tagText.text
    property color tint: panel.accent
    width: tagText.implicitWidth + Style.space(12)
    height: tagText.implicitHeight + Style.space(4)
    radius: Math.max(2, Style.cornerRadius)
    color: Qt.rgba(tint.r, tint.g, tint.b, 0.18)
    Text {
      id: tagText
      anchors.centerIn: parent
      textFormat: Text.PlainText
      font.family: Style.font.family
      font.pixelSize: Math.round(Style.font.caption * 0.9)
      font.bold: true
      font.capitalization: Font.AllUppercase
      color: parent.tint
    }
  }

  function t(key) { return strings ? strings.t(key) : key }
  function tn(key, n) { return strings ? strings.tn(key, n).arg(Commons.I18n.formatNumber(n)) : key }
  function dayText(ms) { return widget.weekday(ms, false) + " " + widget.monthDay(ms) }

  // A fresh set of picks: put the cursor in the title.
  property int _lastPicks: 0
  onPicksChanged: {
    if (picks.length > 0 && _lastPicks === 0) Qt.callLater(function() { if (panel.stage === "picks") titleField.forceActiveFocus() })
    _lastPicks = picks.length
  }
  onProposalChanged: if (proposal && proposal.zone && service) service.ensureZone(proposal.zone)
  Connections {
    target: panel.widget
    function onPopupOpenChanged() { if (!panel.widget.popupOpen) { titleField.text = ""; inviteField.text = "" } }
  }

  Column {
    id: body
    x: panel.pad; y: panel.pad
    width: panel.width - 2 * panel.pad
    spacing: Style.space(10)

    // ================= a proposal, waiting =================
    Column {
      visible: panel.stage === "proposal"
      width: parent.width
      spacing: Style.space(10)

      Item {
        width: parent.width
        height: Math.max(waitTag.height, closeProposal.height)
        Tag { id: waitTag; anchors.verticalCenter: parent.verticalCenter; text: panel.t("proposal.waiting") }
        Button {
          id: closeProposal
          anchors.right: parent.right
          anchors.verticalCenter: parent.verticalCenter
          iconText: "\u{F0156}"
          tooltipText: panel.t("proposal.close")
          onClicked: panel.widget.proposalId = ""
        }
      }
      PlainText {
        width: parent.width
        text: panel.proposal ? panel.proposal.title : ""
        font.pixelSize: Style.font.subtitle
        font.bold: true
      }
      Caption {
        width: parent.width
        text: !panel.proposal ? "" : panel.tn("proposal.holds", panel.proposal.holds.length)
          + (panel.proposal.zone ? " · " + panel.t("proposal.for").arg(panel.widget.cityOf(panel.proposal.zone)) : "")
      }

      Repeater {
        model: panel.proposal ? panel.proposal.holds : []
        Rectangle {
          required property var modelData
          required property int index
          width: body.width
          height: holdRow.implicitHeight + Style.space(12)
          radius: Math.max(3, Style.cornerRadius)
          color: Qt.rgba(panel.accent.r, panel.accent.g, panel.accent.b, 0.08)
          border.width: 1
          border.color: Qt.rgba(panel.accent.r, panel.accent.g, panel.accent.b, 0.45)
          Item {
            id: holdRow
            x: Style.space(8); y: Style.space(6)
            width: parent.width - Style.space(16)
            implicitHeight: Math.max(holdText.implicitHeight, confirmButton.implicitHeight)
            Column {
              id: holdText
              anchors.left: parent.left
              anchors.right: confirmButton.left
              anchors.rightMargin: Style.space(8)
              anchors.verticalCenter: parent.verticalCenter
              PlainText {
                width: parent.width
                text: panel.dayText(modelData.start) + " · " + panel.widget.span(modelData.start, modelData.end)
                font.pixelSize: Style.font.bodySmall
                font.bold: true
              }
              Caption {
                visible: !!panel.proposal && panel.proposal.zone !== ""
                width: parent.width
                color: panel.accent
                text: visible ? panel.widget.spanIn(panel.proposal.zone, modelData.start, modelData.end) + " · " + panel.widget.cityOf(panel.proposal.zone) : ""
              }
            }
            Button {
              id: confirmButton
              anchors.right: parent.right
              anchors.verticalCenter: parent.verticalCenter
              iconText: "\u{F00EF}"
              text: panel.t("proposal.confirm")
              bordered: true
              fontSize: Style.font.caption
              opacity: panel.busy ? 0.5 : 1
              onClicked: if (!panel.busy) panel.service.confirmHold(panel.proposal.id, index, { invite: inviteField.text.trim(), noCalendarText: panel.t("proposal.noCalendar"), changedText: panel.t("proposal.changed"), unreachableText: panel.t("proposal.unreachable") })
            }
          }
        }
      }

      TextField {
        id: inviteField
        width: parent.width
        placeholderText: panel.t("proposal.invite")
        font.pixelSize: Style.font.bodySmall
        maximumLength: 200
        onActiveFocusChanged: if (panel.widget) panel.widget.typing = activeFocus
        Keys.onEscapePressed: function(event) { event.accepted = true; panel.widget.close() }
      }
      Caption {
        visible: inviteField.text.trim() !== "" && !Model.validEmail(inviteField.text)
        width: parent.width
        color: Commons.Color.urgent
        text: panel.t("proposal.badEmail")
      }

      Caption { width: parent.width; text: panel.t("proposal.expiry") }
      Flow {
        width: parent.width
        spacing: Style.space(4)
        Repeater {
          model: ["never", "3d", "7d"]
          Button {
            required property string modelData
            text: panel.t("expiry." + modelData)
            bordered: true
            fontSize: Style.font.caption
            selected: !!panel.proposal && panel.proposal.expiry === modelData
            onClicked: panel.service.setExpiry(panel.proposal.id, modelData)
          }
        }
      }

      Flow {
        width: parent.width
        spacing: Style.space(6)
        Button {
          iconText: "\u{F018F}"
          text: panel.t("proposal.copy")
          bordered: true
          onClicked: panel.widget.copyProposal(panel.proposal)
        }
        Button {
          readonly property string base: String(Commons.I18n.formatLocale || "en").split(/[-_]/)[0]
          readonly property string other: base === "en" ? "es" : "en"
          text: (panel.widget && panel.widget.messageLang !== "" ? panel.widget.messageLang : base).toUpperCase()
          bordered: true
          tooltipText: panel.t("proposal.lang")
          onClicked: panel.widget.messageLang = panel.widget.messageLang === "" ? other : ""
        }
        Button {
          iconText: "\u{F0156}"
          text: panel.t("proposal.release")
          bordered: true
          opacity: panel.busy ? 0.5 : 1
          onClicked: if (!panel.busy) { panel.service.releaseProposal(panel.proposal.id); panel.widget.proposalId = "" }
        }
      }
    }

    // ================= the event you clicked =================
    Column {
      visible: panel.stage === "event"
      width: parent.width
      spacing: Style.space(6)

      Row {
        width: parent.width
        spacing: Style.space(6)
        Rectangle {
          y: Style.space(6)
          width: Style.space(8); height: width; radius: width / 2
          color: panel.ev && panel.widget ? panel.widget.colorFor(panel.ev) : "transparent"
        }
        PlainText {
          width: parent.width - Style.space(14)
          text: panel.ev ? panel.ev.title : ""
          font.pixelSize: Style.font.body
          font.bold: true
        }
      }
      Caption {
        width: parent.width
        text: {
          var e = panel.ev
          if (!e) return ""
          var parts = [panel.dayText(e.start) + " · " + (e.allDay ? panel.t("allDay") : panel.widget.span(e.start, e.end))]
          if (panel.zone !== "" && !e.allDay) parts.push(panel.widget.spanIn(panel.zone, e.start, e.end) + " " + panel.widget.cityOf(panel.zone))
          if (e.calendarName) parts.push(e.calendarName)
          if (e.tentative) parts.push(panel.t("tentative"))
          return parts.join(" · ")
        }
      }
      Caption {
        visible: !!panel.ev && panel.ev.location !== ""
        width: parent.width
        text: {
          var e = panel.ev
          if (!e) return ""
          var kind = Model.meetingKind(e)
          return (kind === "online" ? "\u{F0BDC}  " : "\u{F07D9} ") + e.location
        }
      }
      Caption {
        readonly property var clashWith: panel.ev ? panel.clashes[panel.ev.id] : null
        visible: !!clashWith
        width: parent.width
        color: Commons.Color.urgent
        text: clashWith ? "\u{F0026}  " + panel.strings.t("conflict.with").arg(clashWith.join(", ")) : ""
      }
      Flow {
        width: parent.width
        spacing: Style.space(6)
        Button {
          visible: !!panel.ev && panel.ev.joinUrl !== ""
          text: panel.t("join") + (panel.ev && panel.ev.joinLabel ? " · " + panel.ev.joinLabel : "")
          selected: true
          bordered: true
          onClicked: { panel.service.join(panel.ev); panel.widget.close() }
        }
        Button {
          iconText: "\u{F03CC}"
          text: panel.t("openHey")
          bordered: true
          onClicked: { panel.service.openInHey(panel.ev); panel.widget.close() }
        }
        Button {
          visible: panel.picks.length > 0
          text: panel.tn("detail.back", panel.picks.length)
          bordered: true
          onClicked: panel.widget.selectedId = ""
        }
        Button {
          visible: panel.picks.length === 0
          iconText: "\u{F0156}"
          tooltipText: panel.t("proposal.close")
          onClicked: panel.widget.selectedId = ""
        }
      }
    }

    // ================= the slots you picked =================
    Column {
      visible: panel.stage === "picks"
      width: parent.width
      spacing: Style.space(8)

      PlainText {
        width: parent.width
        text: panel.tn("pick.count", panel.picks.length)
        font.pixelSize: Style.font.body
        font.bold: true
      }

      Repeater {
        model: panel.picks
        Item {
          required property var modelData
          required property int index
          width: body.width
          height: Math.max(pickText.implicitHeight, removePick.implicitHeight)
          Column {
            id: pickText
            anchors.left: parent.left
            anchors.right: removePick.left
            anchors.rightMargin: Style.space(6)
            anchors.verticalCenter: parent.verticalCenter
            PlainText {
              width: parent.width
              text: panel.dayText(modelData.start) + " · " + panel.widget.span(modelData.start, modelData.end)
              font.pixelSize: Style.font.bodySmall
            }
            Caption {
              visible: panel.zone !== ""
              width: parent.width
              color: panel.accent
              text: {
                if (panel.zone === "") return ""
                var odd = panel.widget.oddHour(panel.zone, modelData.start)
                return panel.widget.spanIn(panel.zone, modelData.start, modelData.end) + " · " + panel.widget.cityOf(panel.zone) + (odd ? " · " + odd : "")
              }
            }
          }
          Button {
            id: removePick
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            iconText: "\u{F0156}"
            fontSize: Style.font.caption
            onClicked: panel.widget.removePick(index)
          }
        }
      }

      TextField {
        id: titleField
        width: parent.width
        placeholderText: panel.t("compose.title")
        font.pixelSize: Style.font.body
        maximumLength: 200
        onActiveFocusChanged: if (panel.widget) panel.widget.typing = activeFocus
        onAccepted: proposeButton.go()
        Keys.onEscapePressed: function(event) { event.accepted = true; panel.widget.close() }
        Connections {
          target: panel.service
          function onCreated() { titleField.text = "" }
          function onProposed(id) { titleField.text = "" }
        }
      }

      Flow {
        visible: panel.calendars.length > 1
        width: parent.width
        spacing: Style.space(4)
        Repeater {
          model: panel.calendars
          Button {
            required property var modelData
            text: modelData.name
            selected: !!panel.calendar && panel.calendar.id === modelData.id
            bordered: true
            fontSize: Style.font.caption
            onClicked: panel.calendarId = modelData.id
          }
        }
      }

      readonly property bool named: titleField.text.trim() !== ""
      Flow {
        width: parent.width
        spacing: Style.space(6)
        Button {
          id: proposeButton
          iconText: "\u{F048A}"
          text: panel.t("verb.propose")
          selected: true
          bordered: true
          readonly property bool paused: !!panel.service && !panel.service.demo && !panel.service.storageReady
          opacity: parent.parent.named && !panel.busy && !paused ? 1 : 0.5
          function go() {
            if (panel.busy || paused) return
            if (titleField.text.trim() === "") { titleField.forceActiveFocus(); return }
            panel.widget.proposePicks(titleField.text, panel.calendar ? panel.calendar.id : null, "never")
          }
          onClicked: go()
        }
        Button {
          visible: panel.picks.length === 1
          iconText: "\u{F00EF}"
          text: panel.t("verb.book")
          bordered: true
          opacity: parent.parent.named && !panel.busy ? 1 : 0.5
          onClicked: {
            if (panel.busy) return
            if (titleField.text.trim() === "") { titleField.forceActiveFocus(); return }
            panel.widget.bookPicks(titleField.text, panel.calendar ? panel.calendar.id : null, "")
          }
        }
        Button {
          iconText: "\u{F0341}"
          text: panel.t("verb.block")
          bordered: true
          opacity: panel.busy ? 0.5 : 1
          onClicked: if (!panel.busy) panel.widget.blockPicks(titleField.text, panel.calendar ? panel.calendar.id : null)
        }
        Button {
          text: panel.t("compose.cancel")
          onClicked: { panel.widget.picks = []; panel.widget.typing = false }
        }
      }
      Caption {
        width: parent.width
        text: parent.named ? panel.t("verb.proposeHint") : panel.t("verb.needTitle")
      }
    }

    // ================= nothing picked =================
    Caption {
      visible: panel.stage === "idle"
      width: parent.width
      text: panel.t("week.pick")
      font.pixelSize: Style.font.bodySmall
    }

    // What the last verb did, and what's going on now.
    PlainText {
      visible: text !== ""
      width: parent.width
      font.pixelSize: Style.font.caption
      color: panel.service && (panel.service.proposalError !== "" || panel.service.storageFailed && !panel.service.demo) || panel.service && panel.service.createError !== "" && !panel.busy ? Commons.Color.urgent : panel.accent
      text: {
        var s = panel.service
        if (!s) return ""
        if (s.working) return panel.t("proposal.working")
        if (s.releasingNow) return panel.t("proposal.releasing")
        if (s.creating) return panel.t("compose.creating")
        if (s.proposalError !== "") return s.proposalError
        if (s.storageFailed && !s.demo) return panel.t("storage.failed").arg(s.stateDirShown)
        if (s.createError !== "") return s.createError
        return panel.stage === "event" ? "" : (panel.widget ? panel.widget.doneText : "")
      }
    }

    // ================= proposals waiting for an answer =================
    Column {
      visible: panel.stage !== "proposal" && panel.stage !== "event" && panel.proposals.length > 0
      width: parent.width
      spacing: Style.space(6)
      Caption { width: parent.width; text: panel.t("proposal.pending") }
      Repeater {
        model: panel.proposals
        Rectangle {
          required property var modelData
          width: body.width
          height: pendingRow.implicitHeight + Style.space(12)
          radius: Math.max(3, Style.cornerRadius)
          color: pendingMouse.containsMouse ? Qt.rgba(panel.accent.r, panel.accent.g, panel.accent.b, 0.12) : "transparent"
          border.width: 1
          border.color: Qt.rgba(panel.accent.r, panel.accent.g, panel.accent.b, 0.5)
          Row {
            id: pendingRow
            x: Style.space(8); y: Style.space(6)
            width: parent.width - Style.space(16)
            spacing: Style.space(8)
            PlainText { text: "\u{F051F}"; color: panel.accent; font.pixelSize: Style.font.body }
            Column {
              width: parent.width - Style.space(24)
              PlainText {
                width: parent.width
                elide: Text.ElideRight
                wrapMode: Text.NoWrap
                text: modelData.title
                font.pixelSize: Style.font.bodySmall
                font.bold: true
              }
              Caption {
                width: parent.width
                text: panel.tn("proposal.holds", modelData.holds.length) + " · " + panel.dayText(modelData.holds[0].start)
              }
            }
          }
          MouseArea {
            id: pendingMouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: {
              var p = modelData
              panel.widget.selectedId = ""
              panel.widget.proposalId = p.id
              var w = Math.round((Model.weekStart(p.holds[0].start) - Model.weekStart(panel.widget.nowMs)) / (7 * Model.DAY))
              panel.widget.weekOffset = w
            }
          }
        }
      }
    }
  }
}

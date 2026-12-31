import QtQuick
import QtQuick.Controls
import Quickshell
import qs.Ui
import qs.Commons
import qs.Commons as Commons
import "Model.js" as Model

// The four tabs, the cursor, the filter, the questions — everything you can
// press. It draws whatever PodmanState it is handed, so the bar popup and the
// full-screen menu share every key and every row.
FocusScope {
  id: root

  required property var podman
  property string defaultTab: "containers"
  property color foreground: Commons.Color.foreground
  property string fontFamily: Style.font.family

  // A full-screen surface is read from further away than a bar popup, so it is
  // drawn larger -- but by picking LARGER TOKENS, never by a factor. Each rung
  // derives from [font] base-size, so the menu moves in step with the desktop
  // instead of sitting a fixed percentage above it, and a theme that pins a
  // token is honoured. Do not reintroduce a scale: transform (it magnifies
  // after layout, so wrap and elide are computed at the wrong size) or a flat
  // multiplier (#30). nix flake check fails on either.
  property bool large: false

  readonly property int fontRow:   large ? Style.font.title        : Style.font.caption
  readonly property int fontGlyph: large ? Style.font.title        : Style.font.iconSmall
  readonly property int fontLabel: large ? Style.font.heading      : Style.font.body
  readonly property int fontTab:   large ? Style.font.title        : Style.font.bodySmall
  readonly property int fontIcon:  large ? Style.font.heading      : Style.font.icon
  readonly property int fontHero:  large ? Style.font.displayLarge : Style.font.display
  readonly property color dim: Qt.darker(foreground, 1.5)

  // KeyboardPanel focuses this directly: handing it the FocusScope instead
  // would restore whichever child held focus last, stale filter field included.
  readonly property alias keyTarget: keyCatcher

  // How tall the list may grow before it scrolls. The full-screen menu lowers
  // it so the footer still fits on the card (#10); the popup keeps the default.
  property int listMaxHeight: Style.space(560)
  // Everything but the list: what the menu subtracts from the room it has.
  // Summed from the other children rather than taken as column minus list,
  // which would read the list's height and loop back into it (#10). The
  // Column spaces the six always-visible children plus the optional two.
  readonly property int chromeHeight: hero.implicitHeight + tabStrip.implicitHeight +
    filterField.implicitHeight + separator.implicitHeight + footer.implicitHeight +
    (emptyState.visible ? emptyState.implicitHeight : 0) +
    (errorLine.visible ? errorLine.implicitHeight : 0) +
    Style.spacing.panelGap * (5 + (emptyState.visible ? 1 : 0) + (errorLine.visible ? 1 : 0))

  // The sheet is an overlay, so it contributes nothing to the column and the
  // card ends up sized for the list behind it -- on an empty list that left it
  // showing seven rows of nineteen (#17). Reporting the height it wants is not
  // joining the layout: it stays at z: 5, absolutely positioned, and the rows
  // behind do not move. Both hosts clamp what they actually give.
  implicitHeight: helpOpen ? Math.max(column.implicitHeight, helpSheet.wantedHeight)
                           : column.implicitHeight

  signal closeRequested()
  signal switchPanelRequested(int direction)

  // ------------------------------------------------------------------ state

  // Per surface: the bar popup and the menu each keep their own tab, filter,
  // cursor and error line; only the data is shared through `podman`.
  property string tab: "containers"
  property string filterText: ""
  property string errorMessage: ""
  property bool shown: false

  readonly property var items: {
    if (tab === "images") return root.podman.images
    if (tab === "volumes") return root.podman.sizedVolumes
    if (tab === "networks") return root.podman.networks
    return root.podman.containers
  }
  readonly property string usageLine: Model.usageText(root.podman.usage, tab, items)
  // Every container, hidden or not: a prune ignores what is shown (#14, #47).
  readonly property var pruneItems: tab === "containers" ? root.podman.allContainers : items
  readonly property bool prunable: Model.canPrune(tab, pruneItems)

  property var pendingCommand: null
  property string confirmMessage: ""
  property string confirmLabel: "Remove"
  property bool confirmOpen: false
  // Cancel is index 0 and the default answer to every question asked here.
  property int confirmIndex: 0
  property bool helpOpen: false

  property int cursorIndex: 0
  // The key of the row the cursor is on, so a re-sort cannot move the cursor
  // onto a different container (#13).
  property string cursorKey: ""
  // Row keys snapshotted while the pointer is over the list, or null (#13).
  property var heldKeys: null
  property bool cursorActive: false
  property bool cursorFromKeyboard: false

  // ------------------------------------------------------------- derivation

  readonly property var visibleItems: root.tab === "containers"
    ? Model.filterContainers(root.podman.containers, filterText)
    : Model.filterResources(root.items, filterText)
  readonly property var sections: Model.holdOrder(root.tab === "containers"
    ? Model.sectionsFor(visibleItems)
    : Model.usageSectionsFor(visibleItems), heldKeys)
  readonly property var rows: Model.rowsForSections(sections, root.tab)

  readonly property var cursorRow: cursorIndex >= 0 && cursorIndex < rows.length ? rows[cursorIndex] : null
  readonly property var cursorItem: cursorRow ? Model.itemById(root.items, cursorRow.id) : null

  onRowsChanged: root.cursorIndex = Model.cursorFollow(rows, root.cursorKey, root.cursorIndex)
  // From rows directly: a derived binding like cursorRow can be one pass stale
  // inside a change handler (the #10 tab-switch glitch).
  onCursorIndexChanged: root.cursorKey = cursorIndex >= 0 && cursorIndex < rows.length ? rows[cursorIndex].key : ""

  // A new action starts: the old message no longer applies.
  Connections {
    target: root.podman
    function onBusyChanged() {
      if (root.podman.busy || root.errorMessage === Model.BUSY_TEXT) root.errorMessage = ""
    }
    function onPendingResultChanged() { root.takeResult() }
  }

  // Show an action result once, here, if this surface is open.
  function takeResult() {
    if (!root.shown || root.podman.pendingResult === "") return
    root.errorMessage = root.podman.pendingResult
    root.podman.pendingResult = ""
  }

  // The one thing this view tells the shared state about its tab. It follows
  // `shown`, so a closed popup asks for nothing (#47).
  readonly property string polledTab: root.shown ? root.tab : ""
  property string reportedTab: ""
  onPolledTabChanged: reportTab(polledTab)
  Component.onDestruction: reportTab("")
  function reportTab(key) {
    if (key === root.reportedTab) return
    var from = root.reportedTab
    root.reportedTab = key
    root.podman.tabChanged(from, key)
  }

  // An action needs the one action process. Says so rather than doing nothing.
  function refusedBusy() {
    if (!root.podman.busy) return false
    root.errorMessage = Model.BUSY_TEXT
    return true
  }

  onHelpOpenChanged: if (helpOpen) keyCatcher.forceActiveFocus()

  function setTab(key) {
    if (!Model.isTabKey(key) || key === root.tab) return
    // Empty the list before the rows underneath it change, so the new tab is
    // inserted into an empty model rather than diffed against the old one.
    list.clear()
    root.filterText = ""
    root.cursorIndex = 0
    root.cursorActive = false
    filterField.text = ""
    root.tab = key
    root.errorMessage = ""
  }

  Connections {
    target: list
    function onPointerInsideChanged() {
      root.heldKeys = list.pointerInside ? root.rows.map(function(r) { return r.key }) : null
    }
  }

  // ------------------------------------------------------------ lifecycle

  // Called every time the surface opens: fresh cursor, empty filter, the
  // configured tab, and the keyboard on the key catcher rather than wherever
  // it was left.
  function reset() {
    cursorActive = false
    cursorIndex = 0
    filterText = ""
    filterField.text = ""
    filterField.focus = false
    root.errorMessage = ""
    helpOpen = false
    closeConfirm()
    // The tab first: showing the old one, even briefly, starts its polls.
    setTab(defaultTab)
    root.shown = true
    root.takeResult()
    Qt.callLater(function() { keyCatcher.forceActiveFocus() })
  }

  // Called when the surface closes.
  function dismiss() {
    root.shown = false
    helpOpen = false
    closeConfirm()
  }

  // --------------------------------------------------------------- actions

  function toggleSection(sectionKey) {
    var action = Model.sectionAction(Model.sectionByKey(sections, sectionKey))
    if (action && !refusedBusy()) root.podman.runAction(action.ids, action.verb)
  }

  // Every row's buttons come from Model.actionsFor, so this is the one place
  // a verb turns into something that happens.
  function dispatch(kind, id, verb) {
    var item = Model.itemById(root.items, id)
    if (verb === "copy") { root.podman.copyText(Model.copyValue(kind, item)); return }
    if (verb === "logs") { root.podman.viewLogs(id); root.closeRequested(); return }
    if (verb === "shell") { root.podman.openShell(id); root.closeRequested(); return }
    if (verb === "remove") { askRemove(kind, id); return }
    if (refusedBusy()) return
    if (verb === "start" || verb === "stop" || verb === "restart" || verb === "unpause") root.podman.runAction([id], verb)
  }

  function activateRow() {
    if (!cursorActive || !cursorRow) return
    if (root.tab === "containers") { if (!refusedBusy()) root.podman.toggleContainer(cursorItem) }
    else dispatch(root.tab, cursorRow.id, "copy")
  }

  // ---------------------------------------------------------- confirmation

  function ask(command, message, label) {
    if (!command || refusedBusy()) return
    root.pendingCommand = command
    root.confirmMessage = message
    root.confirmLabel = label
    // Cancel is the default answer to every question asked here.
    root.confirmIndex = 0
    root.confirmOpen = true
    // A question opened by mouse leaves the keys in the filter otherwise (#47).
    keyCatcher.forceActiveFocus()
  }

  function askRemove(kind, id) {
    var item = Model.itemById(root.items, id)
    var command = Model.removeCommand(kind, id)
    if (!item || !command) return
    ask(command, Model.removeMessage(kind, item), "Remove")
  }

  function askPrune() {
    var spec = Model.pruneSpec(root.tab, root.pruneItems, {
      showStopped: root.podman.showStopped,
      filter: root.filterText
    })
    if (spec) ask(spec.args, spec.message, spec.label)
  }

  function askStopAll() {
    // The unfiltered list, like a prune (#14): a filter narrows the view, it
    // has never narrowed what the command takes.
    var spec = Model.stopAllSpec(root.podman.containers)
    if (!spec) return
    ask(spec.args, spec.message, spec.label)
  }

  function closeConfirm() {
    root.confirmOpen = false
    root.pendingCommand = null
  }

  function confirmAccepted() {
    var command = root.pendingCommand
    closeConfirm()
    // The other surface, or the bar's IPC, may have started one meanwhile.
    if (!refusedBusy()) root.podman.runCommand(command)
  }

  // -------------------------------------------------------------- keyboard

  function moveCursor(delta) {
    // Up from the first row lands in the filter, the mirror of the Down key
    // that walks out of it. Between the two, the whole panel is reachable
    // without ever touching the mouse.
    if (delta < 0 && cursorActive && cursorIndex === 0) {
      filterField.forceActiveFocus()
      cursorActive = false
      return
    }
    if (rows.length === 0) {
      filterField.forceActiveFocus()
      return
    }
    cursorIndex = Model.nextCursor(cursorActive, cursorIndex, delta, rows.length).index
    cursorActive = true
    cursorFromKeyboard = true
  }

  function setCursor(index) {
    cursorActive = true
    cursorFromKeyboard = false
    cursorIndex = Model.clampCursor(index, rows.length)
  }

  function handleTextKey(key) {
    if (key === "?") { root.helpOpen = !root.helpOpen; return }
    if (root.helpOpen) { root.helpOpen = false; return }
    if (key === "/") { filterField.forceActiveFocus(); return }

    var digit = "1234".indexOf(key)
    if (digit !== -1) { setTab(Model.tabKeyAt(digit)); return }

    if (key === "u") { root.podman.refreshAll(); return }
    if (key === "d") { root.podman.launchTui(); root.closeRequested(); return }
    if (key === "p") { askPrune(); return }

    if (!cursorActive || !cursorRow) return
    if (key === "c") { dispatch(root.tab, cursorRow.id, "copy"); return }

    if (root.tab !== "containers" || !cursorItem) return
    if (key === "o") { root.podman.viewLogs(cursorItem.id); root.closeRequested() }
    else if (key === "s") { if (cursorItem.up) { root.podman.openShell(cursorItem.id); root.closeRequested() } }
    else if (key === "r") { if (!refusedBusy()) root.podman.restartContainer(cursorItem) }
    else if (key === "n") root.podman.copyText(cursorItem.name)
  }

  function removeAtCursor() {
    if (!cursorActive || !cursorRow) return
    if (!Model.allowsVerb(cursorRow, "remove")) return
    askRemove(root.tab, cursorRow.id)
  }

  // ----------------------------------------------------------------- view

  // The confirmation lives outside PanelKeyCatcher on purpose: the catcher
  // goes `blocked` while a question is open, so the unhandled key bubbles
  // out to here and the dialog answers it.
  Item {
    id: keyRoot
    anchors.fill: parent

    Keys.onPressed: function(event) {
      if (!root.confirmOpen) return
      if (confirmDialog.handleKey(event)) event.accepted = true
    }

    PanelKeyCatcher {
      id: keyCatcher
      anchors.fill: parent
      blocked: filterField.activeFocus || root.confirmOpen

      onMoveRequested: function(dx, dy) {
        if (root.helpOpen) return
        if (dy !== 0) root.moveCursor(dy)
        else if (dx !== 0) setTab(Model.shiftTab(root.tab, dx))
      }
      onActivateRequested: if (root.helpOpen) root.helpOpen = false; else root.activateRow()
      onDeleteRequested: if (!root.helpOpen) root.removeAtCursor()
      // esc: the help sheet, then Podman's message, then the panel (#13).
      onCloseRequested: {
        if (root.helpOpen) root.helpOpen = false
        else if (root.errorMessage !== "") root.errorMessage = ""
        else root.closeRequested()
      }
      onTabRequested: function(direction) { root.switchPanelRequested(direction) }
      onTextKey: function(text) { root.handleTextKey(text) }

      Column {
        id: column
        anchors.fill: parent
        spacing: Style.spacing.panelGap

        // The shell's PanelHero, drawn here instead of used, because its title
        // and meta font sizes are internal (PanelHero.qml:57,84,98) and cannot
        // be reached from outside. Under the old scale: transform they
        // magnified with everything else; sized by rung they would stay at base
        // size and the header would read small against the body (#30). Same
        // layout and the same tokens, only sized through the roles. If omarchy
        // ever exposes those sizes, delete this and go back to PanelHero.
        Item {
          id: hero
          width: parent.width
          implicitHeight: Math.max(heroIcon.implicitHeight, heroLabels.implicitHeight,
                                   heroTrailing.implicitHeight)

          Text {
            id: heroIcon
            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
            text: Model.Glyph.podman
            color: root.podman.counts.alerting > 0 ? Commons.Color.urgent : root.foreground
            opacity: root.podman.counts.running > 0 ? 1.0 : 0.5
            font.family: root.fontFamily
            font.pixelSize: root.fontHero
          }

          Column {
            id: heroLabels
            anchors.left: heroIcon.right
            anchors.leftMargin: Style.space(14)
            anchors.right: parent.right
            anchors.rightMargin: heroTrailing.width + Style.space(12)
            anchors.verticalCenter: parent.verticalCenter
            spacing: Style.space(2)

            Text {
              textFormat: Text.PlainText
              width: parent.width
              text: "Podman"
              color: root.foreground
              font.family: root.fontFamily
              font.pixelSize: root.fontIcon
              font.bold: true
              elide: Text.ElideRight
            }

            Text {
              textFormat: Text.PlainText
              width: parent.width
              text: Model.summaryText(root.podman.containers, root.podman.daemonReachable).toUpperCase()
              visible: text !== ""
              color: Qt.darker(root.foreground, 1.5)
              font.family: root.fontFamily
              font.pixelSize: root.fontRow
              font.bold: true
              font.letterSpacing: 1.2
              elide: Text.ElideRight
            }
          }

          Row {
            id: heroTrailing
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            spacing: Style.spacing.sm

            PanelActionButton {
              fontSize: root.fontIcon
              iconText: Model.Glyph.keyboard
              tooltipText: "Keyboard shortcuts  (?)"
              foreground: root.foreground
              fontFamily: root.fontFamily
              onClicked: root.helpOpen = !root.helpOpen
            }

            PanelActionButton {
              fontSize: root.fontIcon
              iconText: Model.Glyph.refresh
              tooltipText: "Refresh  (u)"
              foreground: root.foreground
              fontFamily: root.fontFamily
              onClicked: root.podman.refreshAll()

              RotationAnimation on rotation {
                running: root.podman.loading
                from: 0
                to: 360
                duration: 900
                loops: Animation.Infinite
                onRunningChanged: if (!running) rotation = 0
              }
            }

            PanelActionButton {
              fontSize: root.fontIcon
              visible: root.tab === "containers" && root.podman.counts.running > 0
              iconText: Model.Glyph.stop
              tooltipText: "Stop every running container"
              foreground: root.foreground
              hoverColor: Commons.Color.urgent
              fontFamily: root.fontFamily
              onClicked: root.askStopAll()
            }
          }
        }

        TabStrip {
          fontRow: root.fontRow
          fontGlyph: root.fontGlyph
          fontTab: root.fontTab
          id: tabStrip
          width: parent.width
          current: root.tab
          counts: root.podman.tabCounts
          alerting: root.podman.counts.alerting > 0
          foreground: root.foreground
          fontFamily: root.fontFamily
          onSelected: function(key) { setTab(key) }
        }

        TextField {
          id: filterField
          width: parent.width
          foreground: root.foreground
          // The operator stays on the first line: a line that ends on a
          // complete expression gets a semicolon inserted for it, and the
          // rest of the binding is quietly dropped.
          placeholderText: Model.Glyph.search + "  Filter " + Model.tabNoun(root.tab) + "s" +
            (activeFocus ? "" : "   /")
          onTextChanged: {
            root.filterText = text
            root.cursorIndex = 0
          }
          Keys.onEscapePressed: {
            if (text.length > 0) text = ""
            else keyCatcher.forceActiveFocus()
          }
          Keys.onDownPressed: {
            keyCatcher.forceActiveFocus()
            root.moveCursor(0)
          }
        }

        ResourceList {
          fontRow: root.fontRow
          fontGlyph: root.fontGlyph
          fontLabel: root.fontLabel
          id: list
          width: parent.width
          maxHeight: root.listMaxHeight
          rows: root.rows
          kind: root.tab
          stats: root.podman.stats
          showStats: root.podman.showStats
          busy: root.podman.busy
          pendingId: root.podman.pendingId
          cursorIndex: root.cursorIndex
          cursorActive: root.cursorActive
          cursorFromKeyboard: root.cursorFromKeyboard
          foreground: root.foreground
          fontFamily: root.fontFamily

          onActionRequested: function(kind, id, verb) { root.dispatch(kind, id, verb) }
          onRowClicked: function(id) { root.dispatch(root.tab, id, "copy") }
          onSectionToggled: function(key) { root.toggleSection(key) }
          onCursorRequested: function(index) { root.setCursor(index) }
        }

        Column {
          id: emptyState
          visible: list.count === 0
          width: parent.width
          spacing: Style.spacing.sm
          topPadding: Style.spacing.lg
          bottomPadding: Style.spacing.lg

          Text {
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            text: Model.emptyText(root.tab, {
              everLoaded: root.podman.everLoaded,
              daemonReachable: root.podman.daemonReachable,
              permissionDenied: root.podman.permissionDenied,
              filtered: root.items.length > 0,
              showStopped: root.podman.showStopped
            })
            color: root.dim
            font.family: root.fontFamily
            font.pixelSize: root.fontLabel
            wrapMode: Text.WordWrap
          }

          Text {
            visible: text !== ""
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            text: {
              if (root.podman.permissionDenied) return "Rootless Podman needs a subuid/subgid range for your user.\nRun  podman info  to see what it found wrong."
              if (!root.podman.daemonReachable && root.podman.everLoaded) return "Run  podman info  to see what it found wrong."
              return ""
            }
            color: root.dim
            font.family: root.fontFamily
            font.pixelSize: root.fontRow
            wrapMode: Text.WordWrap
            lineHeight: 1.3
          }
        }

        // Podman's refusals are more useful than anything the panel could
        // invent, so they get their own line until the user dismisses them.
        Item {
          id: errorLine
          width: parent.width
          visible: root.errorMessage !== ""
          implicitHeight: visible ? Math.max(errorText.implicitHeight, errorDismiss.height) : 0
          height: implicitHeight

          Text {
            id: errorGlyph
            anchors.left: parent.left
            anchors.top: parent.top
            text: Model.Glyph.alert
            textFormat: Text.PlainText
            color: Commons.Color.urgent
            font.family: root.fontFamily
            font.pixelSize: root.fontGlyph
          }

          Text {
            id: errorText
            anchors.left: errorGlyph.right
            anchors.leftMargin: Style.spacing.md
            anchors.right: errorDismiss.left
            anchors.rightMargin: Style.spacing.md
            anchors.top: parent.top
            text: root.errorMessage
            textFormat: Text.PlainText
            color: Commons.Color.urgent
            font.family: root.fontFamily
            font.pixelSize: root.fontRow
            wrapMode: Text.WordWrap
          }

          PanelActionButton {
            id: errorDismiss
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.topMargin: -Style.spacing.xs
            iconText: Model.Glyph.close
            tooltipText: "Dismiss"
            foreground: root.foreground
            fontFamily: root.fontFamily
            fontSize: Style.font.iconSmall
            size: Style.space(20)
            onClicked: root.errorMessage = ""
          }
        }

        PanelSeparator { id: separator; foreground: root.foreground }

        Item {
          id: footer
          width: parent.width
          implicitHeight: Math.max(usageRow.implicitHeight, pruneButton.implicitHeight)
          height: implicitHeight

          Row {
            id: usageRow
            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
            anchors.right: pruneButton.left
            anchors.rightMargin: Style.spacing.md
            spacing: Style.spacing.md

            Text {
              anchors.verticalCenter: parent.verticalCenter
              text: Model.Glyph.disk
              textFormat: Text.PlainText
              color: root.dim
              font.family: root.fontFamily
              font.pixelSize: root.fontGlyph
            }

            Text {
              anchors.verticalCenter: parent.verticalCenter
              width: Math.min(implicitWidth, usageRow.width - Style.space(20))
              text: root.usageLine
              textFormat: Text.PlainText
              color: root.dim
              font.family: root.fontFamily
              font.pixelSize: root.fontRow
              elide: Text.ElideRight
            }
          }

          Button {
            id: pruneButton
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            enabled: root.prunable && !root.podman.busy
            bordered: true
            iconText: Model.Glyph.prune
            iconSize: Style.font.iconSmall
            text: Model.pruneLabel(root.tab)
            tooltipText: "Reclaim what nothing is using  (p)"
            foreground: root.prunable ? root.foreground : root.dim
            fontFamily: root.fontFamily
            fontSize: Style.font.caption
            verticalPadding: Style.spacing.xs
            opacity: root.prunable ? 1.0 : 0.5
            onClicked: root.askPrune()
          }
        }
      }
    }

    ShortcutSheet {
      fontRow: root.fontRow
      fontIcon: root.fontIcon
      id: helpSheet
      anchors.fill: parent
      z: 5
      opened: root.helpOpen
      foreground: root.foreground
      background: Commons.Color.popups.background
      fontFamily: root.fontFamily
      onDismissed: root.helpOpen = false
    }

    // The shell's ConfirmDialog, drawn here for the same reason as the hero
    // above: it exposes no size property (ConfirmDialog.qml:79,114), so the
    // rung cannot reach its message or its buttons. Under the old scale:
    // transform they magnified with everything else; sized by rung they would
    // stay at base size while the list behind them grew -- shrinking the one
    // surface that exists to be read before something is destroyed (#19, #30).
    // Same layout, same tokens, sized through the roles. If omarchy ever
    // exposes those sizes, delete this and go back to ConfirmDialog.
    Item {
      id: confirmDialog
      anchors.fill: parent
      z: 10
      visible: root.confirmOpen

      // Called by keyRoot, which gets the key because PanelKeyCatcher goes
      // `blocked` while a question is open.
      function handleKey(event) {
        if (!root.confirmOpen) return false
        if (event.key === Qt.Key_Escape) { root.closeConfirm(); return true }
        if (event.key === Qt.Key_Left || event.key === Qt.Key_Right
            || event.key === Qt.Key_Tab || event.key === Qt.Key_Backtab) {
          root.confirmIndex = root.confirmIndex === 0 ? 1 : 0
          return true
        }
        if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
          if (root.confirmIndex === 0) root.closeConfirm()
          else root.confirmAccepted()
          return true
        }
        return false
      }

      Rectangle {
        anchors.fill: parent
        color: Util.alpha(Commons.Color.background, 0.7)

        MouseArea { anchors.fill: parent; onClicked: root.closeConfirm() }

        BorderSurface {
          id: confirmCard
          width: Math.min(parent.width - Style.space(32),
                          root.large ? Style.space(520) : Style.space(370))
          // Grows with the wrapped message, so a narrow host does not squeeze
          // the text into the buttons.
          height: confirmCard.contentTopInset + confirmCard.contentBottomInset
                  + confirmMessageText.implicitHeight + Style.space(20) + Style.space(34)
          anchors.centerIn: parent
          color: Commons.Color.popups.background
          borderSpec: Border.flat(Commons.Color.accent, Style.normalBorderWidth)
          padding: Style.space(18)
          radius: Style.cornerRadius

          MouseArea { anchors.fill: parent; onClicked: {} }

          Item {
            anchors.fill: parent
            anchors.topMargin: confirmCard.contentTopInset
            anchors.rightMargin: confirmCard.contentRightInset
            anchors.bottomMargin: confirmCard.contentBottomInset
            anchors.leftMargin: confirmCard.contentLeftInset

            Text {
              id: confirmMessageText
              textFormat: Text.PlainText
              anchors.left: parent.left
              anchors.right: parent.right
              anchors.top: parent.top
              text: root.confirmMessage
              color: root.foreground
              font.family: root.fontFamily
              font.pixelSize: root.fontIcon
              wrapMode: Text.WordWrap
            }

            Row {
              anchors.right: parent.right
              anchors.bottom: parent.bottom
              spacing: Style.space(10)

              Repeater {
                model: ["Cancel", root.confirmLabel]

                BorderSurface {
                  required property int index
                  required property string modelData

                  readonly property bool selected: root.confirmIndex === index
                  readonly property bool destructive: index === 1

                  // Sized to its label, not a fixed width: podman's are long
                  // ("Remove stopped", "Prune unused") and at the menu's rung
                  // they overflowed a borrowed Style.space(88) (#30).
                  width: Math.max(Style.space(88),
                                  buttonLabel.implicitWidth + Style.space(22))
                  height: Math.max(Style.space(34),
                                   buttonLabel.implicitHeight + Style.space(14))
                  color: selected
                    ? (destructive ? Util.alpha(Commons.Color.urgent, 0.22)
                                   : Util.alpha(root.foreground, 0.08))
                    : "transparent"
                  borderSpec: Border.flat(destructive
                    ? (selected ? Commons.Color.urgent : Util.alpha(Commons.Color.urgent, 0.56))
                    : (selected ? Commons.Color.accent : Util.alpha(root.foreground, 0.38)),
                    Style.normalBorderWidth)
                  radius: 0

                  Text {
                    id: buttonLabel
                    textFormat: Text.PlainText
                    anchors.centerIn: parent
                    text: modelData
                    color: destructive ? (selected ? Commons.Color.urgent : root.foreground)
                                       : (selected ? Commons.Color.accent : root.foreground)
                    font.family: root.fontFamily
                    font.pixelSize: root.fontRow
                  }

                  MouseArea {
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onEntered: root.confirmIndex = index
                    onClicked: {
                      if (index === 0) root.closeConfirm()
                      else root.confirmAccepted()
                    }
                  }
                }
              }
            }
          }
        }
      }
    }
  }
}

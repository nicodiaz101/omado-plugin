import QtQuick
import Quickshell
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "Model.js" as Model

Panel {
  id: root
  moduleName: "omado.panel"
  ipcTarget: "omado.panel"

  property var anchorItem: null
  property var hostWidget: null

  property var tasks: []
  property var overdueTasks: []
  property var calendarEvents: []
  property bool daemonAvailable: false
  property bool statusLoaded: false
  property var appInfo: ({
      installed: false,
      binPath: "",
      installKind: "none",
      version: "",
      majorVersion: 0,
      arch: "",
      channel: "latest",
      ltscPinned: false,
      needsSetup: false,
      needsMajorUpgrade: false,
      majorUpgradeAvailable: false,
      daemonActive: false,
      daemonEnabled: false,
      updateAvailable: false,
      latestVersion: "",
      requiresMajorConfirmation: false,
      updateState: "idle",
      releaseNotesUrl: "",
      ufwPresent: false
  })
  property bool helperBusy: false
  property string helperAction: ""
  property string helperError: ""
  property string selectedInstallChannel: "latest"

  readonly property bool showSetupScreen: Boolean(root.statusLoaded && (root.appInfo.needsSetup === true || !root.daemonAvailable))
  readonly property bool showUpdateBanner: Boolean(!root.showSetupScreen && root.appInfo.updateAvailable === true && root.appInfo.latestVersion !== "")
  readonly property bool showMajorChoiceBanner: Boolean(!root.showSetupScreen && !root.showUpdateBanner && root.appInfo.majorUpgradeAvailable === true && !root.appInfo.ltscPinned)
  readonly property string setupPrimaryAction: {
      if (root.appInfo.needsSetup === true) return "setup";
      return "start-daemon";
  }

  property int countdownTick: 0

  Commons.Translations {
      id: strings
      directory: Qt.resolvedUrl("i18n")
  }

  QtObject {
      id: theme
      readonly property color background: Commons.Color.background
      readonly property color surface: Commons.Color.popups.background
      readonly property color foreground: Commons.Color.popups.text
      readonly property color accent: Commons.Color.accent
      readonly property color border: Commons.Color.muted
      readonly property color error: Commons.Color.urgent
  }

  readonly property color foregroundColor: bar ? bar.foreground : theme.foreground
  readonly property string fontFamily: bar ? bar.fontFamily : "sans-serif"

  property bool isSubmitting: false
  property bool hasCountdown: false

  function submitNewTask() {
      if (root.isSubmitting) return;
      var txt = Model.sanitizeInput(newTaskInput.text);
      if (txt.length === 0) return;
      root.isSubmitting = true;
      Model.createTask(txt, true, function(success, taskId) {
          root.isSubmitting = false;
          if (success) {
              newTaskInput.setText("");
              newTaskInput.cursor = 0;
          }
      });
  }

  Timer {
      interval: 1000
      running: root.hasCountdown
      repeat: true
      onTriggered: {
          root.countdownTick++;
          if (Model.hasRecentlyCompletedTasks()) {
              var hasExpired = Model.updateRecentlyCompleted();
              if (hasExpired) {
                  root.tasks = Model.getVisibleTasks();
              }
          }
          root.hasCountdown = Model.hasRecentlyCompletedTasks();
      }
  }

  KeyboardPanel {
      id: popup
      anchorItem: root.anchorItem
      owner: root.hostWidget || root
      bar: root.bar
      open: root.opened
      centerOnBar: false
      focusTarget: root.showSetupScreen ? setupPrimaryBtn : newTaskInput

      contentWidth: popup.fittedContentWidth(Style.space(340))
      contentHeight: popup.fittedContentHeight(mainColumn.implicitHeight)

      Column {
          id: mainColumn
          anchors.left: parent.left
          anchors.right: parent.right
          anchors.top: parent.top
          spacing: Style.space(8)

          PanelHero {
              title: strings.t("panel.title", "OmaDo")
              meta: {
                  if (root.appInfo.needsSetup === true) return strings.t("setup.meta_install", "NEEDS ONE-TIME SETUP");
                  if (root.showSetupScreen) return strings.t("setup.meta_daemon", "DAEMON STOPPED");
                  return strings.t("panel.meta", "TODAY'S TASKS");
              }
              foreground: root.foregroundColor
              fontFamily: root.fontFamily
              iconComponent: Component {
                  Text {
                      textFormat: Text.PlainText
                      text: "\u2713"
                      color: theme.accent
                      font.pixelSize: Style.font.display
                  }
              }
          }

          // === SETUP / UPGRADE / REPAIR SCREEN (omarchy-virtual-screens style) ===
          Column {
              width: parent.width
              spacing: Style.space(10)
              visible: root.showSetupScreen

              Text {
                  width: parent.width
                  textFormat: Text.PlainText
                  text: {
                      if (root.appInfo.needsSetup === true) {
                          if (root.selectedInstallChannel === "ltsc") {
                              return strings.t("setup.desc_install_ltsc", "Downloads and verifies OmaDo LTSC (2.x) with Ed25519 + SHA-256, enables omado.service, and prepares the bar integration.");
                          }
                          return strings.t("setup.desc_install", "Downloads and verifies OmaDo v3 with Ed25519 + SHA-256, enables omado.service, and prepares the bar integration.");
                      }
                      return strings.t("setup.desc_daemon", "OmaDo is installed, but its background service (omado.service) is stopped. Start it to sync tasks, reminders, and calendar events.");
                  }
                  color: Qt.rgba(root.foregroundColor.r, root.foregroundColor.g, root.foregroundColor.b, 0.78)
                  font.family: root.fontFamily
                  font.pixelSize: Style.font.bodySmall
                  wrapMode: Text.WordWrap
                  lineHeight: 1.35
              }

              // Channel selector when OmaDo is not installed yet (Latest v3 vs LTSC 2.x)
              Row {
                  visible: root.appInfo.needsSetup === true
                  width: parent.width
                  spacing: Style.space(6)

                  Repeater {
                      model: [
                          { id: "latest", label: strings.t("setup.channel_latest", "Latest (v3)") },
                          { id: "ltsc", label: strings.t("setup.channel_ltsc", "LTSC (2.x)") }
                      ]

                      delegate: Rectangle {
                          required property var modelData
                          readonly property bool selected: root.selectedInstallChannel === modelData.id
                          width: (parent.width - Style.space(6)) / 2
                          height: 30
                          radius: Style.cornerRadius
                          color: selected
                                 ? Qt.rgba(theme.accent.r, theme.accent.g, theme.accent.b, 0.18)
                                 : (chSelMouse.containsMouse ? Qt.rgba(root.foregroundColor.r, root.foregroundColor.g, root.foregroundColor.b, 0.08) : "transparent")
                          border.color: selected ? theme.accent : Qt.rgba(theme.border.r, theme.border.g, theme.border.b, 0.5)
                          border.width: 1

                          Text {
                              textFormat: Text.PlainText
                              anchors.centerIn: parent
                              text: modelData.label
                              color: selected ? theme.accent : root.foregroundColor
                              font.family: root.fontFamily
                              font.pixelSize: Style.font.bodySmall
                              font.bold: selected
                          }

                          MouseArea {
                              id: chSelMouse
                              anchors.fill: parent
                              hoverEnabled: true
                              enabled: !root.helperBusy
                              cursorShape: Qt.PointingHandCursor
                              onClicked: root.selectedInstallChannel = modelData.id
                          }
                      }
                  }
              }

              // Primary Setup / Start Service button
              Rectangle {
                  id: setupPrimaryBtn
                  width: parent.width
                  height: 36
                  radius: Style.cornerRadius
                  activeFocusOnTab: true
                  opacity: root.helperBusy ? 0.75 : 1.0
                  color: (setupPrimaryMouse.containsMouse || setupPrimaryBtn.activeFocus) && !root.helperBusy
                         ? Qt.darker(theme.accent, 1.1)
                         : theme.accent

                  Keys.onReturnPressed: function(event) {
                      if (!root.helperBusy && root.hostWidget) {
                          root.hostWidget.runHelperAction(root.setupPrimaryAction, root.setupPrimaryAction === "setup" ? root.selectedInstallChannel : "");
                      }
                      event.accepted = true;
                  }
                  Keys.onSpacePressed: function(event) {
                      if (!root.helperBusy && root.hostWidget) {
                          root.hostWidget.runHelperAction(root.setupPrimaryAction, root.setupPrimaryAction === "setup" ? root.selectedInstallChannel : "");
                      }
                      event.accepted = true;
                  }

                  Row {
                      anchors.centerIn: parent
                      spacing: 8

                      Text {
                          id: setupSpinGlyph
                          textFormat: Text.PlainText
                          visible: root.helperBusy && root.helperAction === root.setupPrimaryAction
                          text: "󰑓"
                          color: theme.background
                          font.family: root.fontFamily
                          font.pixelSize: Style.font.body
                          anchors.verticalCenter: parent.verticalCenter

                          RotationAnimator on rotation {
                              from: 0
                              to: 360
                              duration: Style.duration(900)
                              loops: Animation.Infinite
                              running: root.helperBusy && root.helperAction === root.setupPrimaryAction && Style.duration(900) > 0
                              onRunningChanged: if (!running) setupSpinGlyph.rotation = 0
                          }
                      }

                      Text {
                          textFormat: Text.PlainText
                          text: {
                              if (root.helperBusy && root.helperAction === root.setupPrimaryAction) {
                                  if (root.setupPrimaryAction === "start-daemon") return strings.t("setup.starting", "Starting omado.service...");
                                  return strings.t("setup.working", "Installing verified OmaDo...");
                              }
                              if (root.setupPrimaryAction === "setup") {
                                  return root.selectedInstallChannel === "ltsc"
                                         ? strings.t("setup.btn_install_ltsc", "Install OmaDo LTSC")
                                         : strings.t("setup.btn_install_v3", "Install OmaDo v3");
                              }
                              return strings.t("setup.btn_start", "Start OmaDo service");
                          }
                          color: theme.background
                          font.family: root.fontFamily
                          font.pixelSize: Style.font.body
                          font.bold: true
                          anchors.verticalCenter: parent.verticalCenter
                      }
                  }

                  MouseArea {
                      id: setupPrimaryMouse
                      anchors.fill: parent
                      hoverEnabled: true
                      enabled: !root.helperBusy
                      cursorShape: root.helperBusy ? Qt.ArrowCursor : Qt.PointingHandCursor
                      onClicked: {
                          if (root.hostWidget) {
                              root.hostWidget.runHelperAction(root.setupPrimaryAction, root.setupPrimaryAction === "setup" ? root.selectedInstallChannel : "");
                          }
                      }
                  }
              }

              // Optional LAN firewall button (ufw)
              Rectangle {
                  visible: Boolean(root.appInfo.installed && root.appInfo.ufwPresent && root.appInfo.majorVersion >= 3)
                  width: parent.width
                  height: 30
                  radius: Style.cornerRadius
                  color: lanMouse.containsMouse ? Qt.rgba(root.foregroundColor.r, root.foregroundColor.g, root.foregroundColor.b, 0.1) : "transparent"
                  border.color: Qt.rgba(theme.border.r, theme.border.g, theme.border.b, 0.5)
                  border.width: 1

                  Text {
                      textFormat: Text.PlainText
                      anchors.centerIn: parent
                      text: (root.helperBusy && root.helperAction === "allow-lan")
                            ? strings.t("setup.lan_working", "Configuring ufw...")
                            : strings.t("setup.btn_allow_lan", "Allow LAN sync (ufw)")
                      color: root.foregroundColor
                      font.family: root.fontFamily
                      font.pixelSize: Style.font.bodySmall
                  }

                  MouseArea {
                      id: lanMouse
                      anchors.fill: parent
                      hoverEnabled: true
                      enabled: !root.helperBusy
                      cursorShape: Qt.PointingHandCursor
                      onClicked: {
                          if (root.hostWidget) root.hostWidget.runHelperAction("allow-lan");
                      }
                  }
              }

              // FailureNote block (shown only on real error, never on polkit cancel exitCode 126)
              Rectangle {
                  visible: root.helperError !== ""
                  width: parent.width
                  height: failCol.implicitHeight + 16
                  radius: Style.cornerRadius
                  color: Qt.rgba(theme.error.r, theme.error.g, theme.error.b, 0.12)
                  border.color: Qt.rgba(theme.error.r, theme.error.g, theme.error.b, 0.55)
                  border.width: 1

                  Column {
                      id: failCol
                      anchors.fill: parent
                      anchors.margins: 8
                      spacing: 8

                      Text {
                          width: parent.width
                          textFormat: Text.PlainText
                          text: root.helperError
                          color: theme.error
                          font.family: root.fontFamily
                          font.pixelSize: Style.font.caption
                          wrapMode: Text.WordWrap
                      }

                      Rectangle {
                          width: reportRow.implicitWidth + 16
                          height: 24
                          radius: Style.cornerRadius
                          color: reportMouse.containsMouse ? theme.error : Qt.rgba(theme.error.r, theme.error.g, theme.error.b, 0.22)

                          Row {
                              id: reportRow
                              anchors.centerIn: parent
                              spacing: 6

                              Text {
                                  textFormat: Text.PlainText
                                  text: "󰊤"
                                  color: reportMouse.containsMouse ? theme.background : theme.error
                                  font.family: root.fontFamily
                                  font.pixelSize: Style.font.bodySmall
                                  anchors.verticalCenter: parent.verticalCenter
                              }

                              Text {
                                  textFormat: Text.PlainText
                                  text: strings.t("setup.report_github", "Report on GitHub")
                                  color: reportMouse.containsMouse ? theme.background : theme.error
                                  font.family: root.fontFamily
                                  font.pixelSize: Style.font.caption
                                  font.bold: true
                                  anchors.verticalCenter: parent.verticalCenter
                              }
                          }

                          MouseArea {
                              id: reportMouse
                              anchors.fill: parent
                              hoverEnabled: true
                              cursorShape: Qt.PointingHandCursor
                              onClicked: {
                                  if (root.hostWidget) root.hostWidget.runHelperAction("report-issue");
                              }
                          }
                      }
                  }
              }
          }

          // === COMPACT UPDATE BANNER (normal view when update available) ===
          Rectangle {
              visible: root.showUpdateBanner
              width: parent.width
              height: 32
              radius: Style.cornerRadius
              color: Qt.rgba(theme.accent.r, theme.accent.g, theme.accent.b, 0.14)
              border.color: Qt.rgba(theme.accent.r, theme.accent.g, theme.accent.b, 0.45)
              border.width: 1

              Text {
                  anchors.left: parent.left
                  anchors.leftMargin: 10
                  anchors.right: updBannerBtn.left
                  anchors.rightMargin: 8
                  anchors.verticalCenter: parent.verticalCenter
                  textFormat: Text.PlainText
                  text: strings.t("panel.update_available", "OmaDo v%1 available").arg(root.appInfo.latestVersion)
                  color: theme.accent
                  font.family: root.fontFamily
                  font.pixelSize: Style.font.bodySmall
                  font.bold: true
                  elide: Text.ElideRight
              }

              Rectangle {
                  id: updBannerBtn
                  anchors.right: parent.right
                  anchors.rightMargin: 6
                  anchors.verticalCenter: parent.verticalCenter
                  width: updBtnRow.implicitWidth + 14
                  height: 22
                  radius: Style.cornerRadius
                  color: updBannerMouse.containsMouse ? Qt.darker(theme.accent, 1.1) : theme.accent

                  Row {
                      id: updBtnRow
                      anchors.centerIn: parent
                      spacing: 4

                      Text {
                          id: updSpinGlyph
                          textFormat: Text.PlainText
                          visible: root.helperBusy && root.helperAction === "update"
                          text: "󰑓"
                          color: theme.background
                          font.family: root.fontFamily
                          font.pixelSize: Style.font.caption
                          anchors.verticalCenter: parent.verticalCenter

                          RotationAnimator on rotation {
                              from: 0
                              to: 360
                              duration: Style.duration(900)
                              loops: Animation.Infinite
                              running: root.helperBusy && root.helperAction === "update" && Style.duration(900) > 0
                              onRunningChanged: if (!running) updSpinGlyph.rotation = 0
                          }
                      }

                      Text {
                          textFormat: Text.PlainText
                          text: (root.helperBusy && root.helperAction === "update")
                                ? strings.t("panel.updating", "Updating...")
                                : strings.t("panel.update_btn", "Update")
                          color: theme.background
                          font.family: root.fontFamily
                          font.pixelSize: Style.font.caption
                          font.bold: true
                          anchors.verticalCenter: parent.verticalCenter
                      }
                  }

                  MouseArea {
                      id: updBannerMouse
                      anchors.fill: parent
                      hoverEnabled: true
                      enabled: !root.helperBusy
                      cursorShape: root.helperBusy ? Qt.ArrowCursor : Qt.PointingHandCursor
                      onClicked: {
                          if (root.hostWidget) root.hostWidget.runHelperAction("update", root.appInfo.channel || "latest");
                      }
                  }
              }
          }

          // === NON-BLOCKING LTSC / V3 CHOICE BANNER (for 2.x without explicit LTSC channel yet) ===
          Rectangle {
              visible: root.showMajorChoiceBanner
              width: parent.width
              height: majorChoiceCol.implicitHeight + 14
              radius: Style.cornerRadius
              color: Qt.rgba(theme.accent.r, theme.accent.g, theme.accent.b, 0.12)
              border.color: Qt.rgba(theme.accent.r, theme.accent.g, theme.accent.b, 0.4)
              border.width: 1

              Column {
                  id: majorChoiceCol
                  anchors.fill: parent
                  anchors.margins: 7
                  spacing: 6

                  Text {
                      width: parent.width
                      textFormat: Text.PlainText
                      text: strings.t("panel.v3_choice_title", "OmaDo v%1 (LTSC). Upgrade to v3 or stay on LTSC.").arg(root.appInfo.version || "2.x")
                      color: root.foregroundColor
                      font.family: root.fontFamily
                      font.pixelSize: Style.font.caption
                      wrapMode: Text.WordWrap
                  }

                  Row {
                      width: parent.width
                      spacing: 6

                      Rectangle {
                          width: (parent.width - 6) / 2
                          height: 24
                          radius: Style.cornerRadius
                          color: stayLtscMouse.containsMouse ? Qt.rgba(root.foregroundColor.r, root.foregroundColor.g, root.foregroundColor.b, 0.12) : "transparent"
                          border.color: Qt.rgba(theme.border.r, theme.border.g, theme.border.b, 0.5)
                          border.width: 1

                          Text {
                              textFormat: Text.PlainText
                              anchors.centerIn: parent
                              text: strings.t("panel.stay_ltsc", "Stay on LTSC")
                              color: root.foregroundColor
                              font.family: root.fontFamily
                              font.pixelSize: Style.font.caption
                          }

                          MouseArea {
                              id: stayLtscMouse
                              anchors.fill: parent
                              hoverEnabled: true
                              enabled: !root.helperBusy
                              cursorShape: Qt.PointingHandCursor
                              onClicked: {
                                  if (root.hostWidget) root.hostWidget.runHelperAction("set-channel", "ltsc");
                              }
                          }
                      }

                      Rectangle {
                          width: (parent.width - 6) / 2
                          height: 24
                          radius: Style.cornerRadius
                          color: upgV3Mouse.containsMouse ? Qt.darker(theme.accent, 1.1) : theme.accent

                          Text {
                              textFormat: Text.PlainText
                              anchors.centerIn: parent
                              text: (root.helperBusy && root.helperAction === "update")
                                    ? strings.t("panel.updating", "Updating...")
                                    : strings.t("panel.upgrade_v3_short", "Update to v3")
                              color: theme.background
                              font.family: root.fontFamily
                              font.pixelSize: Style.font.caption
                              font.bold: true
                          }

                          MouseArea {
                              id: upgV3Mouse
                              anchors.fill: parent
                              hoverEnabled: true
                              enabled: !root.helperBusy
                              cursorShape: Qt.PointingHandCursor
                              onClicked: {
                                  if (root.hostWidget) root.hostWidget.runHelperAction("update", "latest");
                              }
                          }
                      }
                  }
              }
          }

          // Quick Task Creation (Natural Language, clipboard-safe FocusScope editor)
          Row {
              width: parent.width
              height: 32
              spacing: 6
              visible: !root.showSetupScreen

              FocusScope {
                  id: newTaskInput
                  width: parent.width - 34
                  height: 32
                  activeFocusOnTab: true

                  property string text: ""
                  property string placeholderText: strings.t("panel.add_task_placeholder", "Add a task for today...")
                  property int maxLength: Model.MAX_INPUT_LENGTH
                  property int cursor: 0

                  readonly property var _borderSpec: Border.controlSpec(
                      newTaskInput.activeFocus ? "focus" : (inputHover.containsMouse ? "hover-cursor" : "normal"),
                      root.foregroundColor,
                      theme.accent
                  )

                  onTextChanged: if (cursor > text.length) cursor = text.length
                  onActiveFocusChanged: if (activeFocus) cursor = text.length

                  function setText(next) {
                      text = Model.stripControlChars(next).substring(0, maxLength);
                  }

                  function insert(chunk) {
                      var at = Math.min(Math.max(0, cursor), text.length);
                      var room = maxLength - text.length;
                      if (room <= 0) return;
                      var piece = Model.stripControlChars(chunk).substring(0, room);
                      if (piece.length === 0) return;
                      setText(text.substring(0, at) + piece + text.substring(at));
                      cursor = Math.min(text.length, at + piece.length);
                  }

                  function deleteBefore(wholeWord) {
                      if (cursor <= 0) return;
                      var from = cursor - 1;
                      if (wholeWord) {
                          while (from > 0 && text.charAt(from) === " ") from--;
                          while (from > 0 && text.charAt(from - 1) !== " ") from--;
                      }
                      var at = cursor;
                      setText(text.substring(0, from) + text.substring(at));
                      cursor = from;
                  }

                  function deleteAt() {
                      if (cursor >= text.length) return;
                      setText(text.substring(0, cursor) + text.substring(cursor + 1));
                  }

                  Keys.onPressed: function(event) {
                      var ctrl = !!(event.modifiers & Qt.ControlModifier);
                      var shift = !!(event.modifiers & Qt.ShiftModifier);

                      if ((ctrl && (event.key === Qt.Key_V || event.key === Qt.Key_Y))
                              || (shift && event.key === Qt.Key_Insert)) {
                          // Never read QClipboard or trigger Wayland clipboard offers.
                          event.accepted = true;
                      } else if (event.key === Qt.Key_Escape) {
                          if (text.length > 0) {
                              setText("");
                              cursor = 0;
                          } else {
                              root.close();
                          }
                          event.accepted = true;
                      } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                          root.submitNewTask();
                          event.accepted = true;
                      } else if (event.key === Qt.Key_Tab || event.key === Qt.Key_Backtab) {
                          event.accepted = false;
                      } else if (event.key === Qt.Key_Backspace) {
                          deleteBefore(ctrl);
                          event.accepted = true;
                      } else if (event.key === Qt.Key_Delete) {
                          deleteAt();
                          event.accepted = true;
                      } else if (event.key === Qt.Key_Left) {
                          cursor = Math.max(0, cursor - 1);
                          event.accepted = true;
                      } else if (event.key === Qt.Key_Right) {
                          cursor = Math.min(text.length, cursor + 1);
                          event.accepted = true;
                      } else if (event.key === Qt.Key_Home) {
                          cursor = 0;
                          event.accepted = true;
                      } else if (event.key === Qt.Key_End) {
                          cursor = text.length;
                          event.accepted = true;
                      } else if (ctrl && event.key === Qt.Key_U) {
                          setText("");
                          cursor = 0;
                          event.accepted = true;
                      } else if (!ctrl && !(event.modifiers & (Qt.AltModifier | Qt.MetaModifier)) && event.text !== "") {
                          var clean = Model.stripControlChars(event.text);
                          if (clean.length > 0) {
                              insert(clean);
                          }
                          event.accepted = true;
                      } else {
                          event.accepted = true;
                      }
                  }

                  BorderSurface {
                      anchors.fill: parent
                      color: Style.controlFill(newTaskInput.activeFocus, inputHover.containsMouse, root.foregroundColor, theme.accent)
                      borderSpec: newTaskInput._borderSpec
                      radius: Style.cornerRadius
                  }

                  MouseArea {
                      id: inputHover
                      anchors.fill: parent
                      hoverEnabled: true
                      acceptedButtons: Qt.LeftButton
                      cursorShape: Qt.IBeamCursor
                      onClicked: newTaskInput.forceActiveFocus()
                  }

                  TextMetrics {
                      id: inputValueMetrics
                      font.family: root.fontFamily
                      font.pixelSize: Style.font.body
                      text: "Ag"
                  }

                  TextMetrics {
                      id: inputCaretMetrics
                      font.family: root.fontFamily
                      font.pixelSize: Style.font.body
                      text: newTaskInput.text.substring(0, newTaskInput.cursor)
                  }

                  Item {
                      id: inputTextClip
                      anchors.fill: parent
                      anchors.leftMargin: Style.spacing.controlPaddingX + Border.left(newTaskInput._borderSpec)
                      anchors.rightMargin: Style.spacing.controlPaddingX + Border.right(newTaskInput._borderSpec)
                      clip: true

                      readonly property real caretX: inputCaretMetrics.advanceWidth
                      readonly property real offset: Math.max(0, caretX + Style.space(2) - width)

                      Text {
                          anchors.verticalCenter: parent.verticalCenter
                          width: parent.width
                          visible: newTaskInput.text === ""
                          textFormat: Text.PlainText
                          text: newTaskInput.placeholderText
                          color: Qt.darker(root.foregroundColor, 1.6)
                          font.family: root.fontFamily
                          font.pixelSize: Style.font.body
                          elide: Text.ElideRight
                      }

                      Text {
                          x: -inputTextClip.offset
                          anchors.verticalCenter: parent.verticalCenter
                          visible: newTaskInput.text !== ""
                          textFormat: Text.PlainText
                          text: newTaskInput.text
                          color: root.foregroundColor
                          font.family: root.fontFamily
                          font.pixelSize: Style.font.body
                      }

                      Rectangle {
                          x: inputTextClip.caretX - inputTextClip.offset
                          anchors.verticalCenter: parent.verticalCenter
                          width: Math.max(1, Style.space(1))
                          height: Math.max(Style.space(10), inputValueMetrics.height - Style.space(2))
                          visible: newTaskInput.activeFocus && inputCaretTimer.blinkOn
                          color: root.foregroundColor
                      }

                      Timer {
                          id: inputCaretTimer
                          interval: 530
                          repeat: true
                          running: newTaskInput.activeFocus && root.opened
                          property bool blinkOn: true
                          onRunningChanged: if (running) blinkOn = true
                          onTriggered: blinkOn = !blinkOn
                      }
                  }
              }

              Rectangle {
                  id: addBtn
                  width: 28
                  height: 32
                  radius: Style.cornerRadius
                  color: (addMouse.containsMouse || addBtn.activeFocus) ? theme.accent : Qt.rgba(theme.accent.r, theme.accent.g, theme.accent.b, 0.15)
                  border.color: Qt.rgba(theme.accent.r, theme.accent.g, theme.accent.b, 0.4)
                  border.width: 1
                  activeFocusOnTab: true

                  Keys.onReturnPressed: function(event) {
                      root.submitNewTask();
                      event.accepted = true;
                  }
                  Keys.onSpacePressed: function(event) {
                      root.submitNewTask();
                      event.accepted = true;
                  }

                  Rectangle {
                      visible: addBtn.activeFocus
                      anchors.fill: parent
                      radius: Style.cornerRadius
                      color: "transparent"
                      border.color: theme.accent
                      border.width: 1.5
                  }

                  Text {
                      textFormat: Text.PlainText
                      anchors.centerIn: parent
                      text: "+"
                      color: (addMouse.containsMouse || addBtn.activeFocus) ? theme.background : theme.accent
                      font.pixelSize: Style.font.heading
                      font.bold: true
                      font.family: root.fontFamily
                  }

                  MouseArea {
                      id: addMouse
                      anchors.fill: parent
                      hoverEnabled: true
                      cursorShape: Qt.PointingHandCursor
                      onClicked: root.submitNewTask()
                  }
              }
          }

          // Overdue Tasks Section (if any)
          Column {
              width: parent.width
              spacing: Style.space(4)
              visible: !root.showSetupScreen && root.overdueTasks.length > 0

              PanelSectionHeader {
                  text: strings.t("panel.overdue_tasks", "OVERDUE TASKS") + " (" + root.overdueTasks.length + ")"
                  foreground: theme.error
                  fontFamily: root.fontFamily
              }

              ListView {
                  id: overdueList
                  width: parent.width
                  height: Math.min(110, root.overdueTasks.length * 36)
                  clip: true
                  model: root.overdueTasks

                  delegate: Item {
                      id: overdueItem
                      required property var modelData
                      required property int index
                      width: overdueList.width
                      height: 34

                      Rectangle {
                          anchors.fill: parent
                          radius: Style.cornerRadius
                          color: overdueHover.hovered ? Qt.rgba(theme.error.r, theme.error.g, theme.error.b, 0.08) : "transparent"
                      }

                      HoverHandler {
                          id: overdueHover
                      }

                      Text {
                          id: overdueBullet
                          textFormat: Text.PlainText
                          text: "\u25CB"
                          color: theme.error
                          font.pixelSize: Style.font.body
                          anchors.left: parent.left
                          anchors.leftMargin: 15
                          anchors.verticalCenter: parent.verticalCenter
                      }

                      Column {
                          anchors.left: overdueBullet.right
                          anchors.leftMargin: 10
                          anchors.right: rescheduleBtn.left
                          anchors.rightMargin: 8
                          anchors.verticalCenter: parent.verticalCenter
                          spacing: 1

                          Text {
                              width: parent.width
                              text: overdueItem.modelData.title !== undefined ? overdueItem.modelData.title : ""
                              textFormat: Text.PlainText
                              color: root.foregroundColor
                              font.pixelSize: Style.font.body
                              font.family: root.fontFamily
                              elide: Text.ElideRight
                          }

                          Text {
                              textFormat: Text.PlainText
                              text: Model.getFormattedDueDate(overdueItem.modelData.dueDate, Commons.I18n.formatLocale)
                              color: theme.error
                              font.pixelSize: Style.font.caption
                              font.family: root.fontFamily
                              visible: text !== ""
                          }
                      }

                      Rectangle {
                          id: rescheduleBtn
                          anchors.right: parent.right
                          anchors.rightMargin: 12
                          anchors.verticalCenter: parent.verticalCenter
                          width: reschedText.implicitWidth + 12
                          height: 22
                          radius: Style.cornerRadius
                          color: (reschedMouse.containsMouse || rescheduleBtn.activeFocus) ? theme.accent : Qt.rgba(theme.accent.r, theme.accent.g, theme.accent.b, 0.15)
                          border.color: Qt.rgba(theme.accent.r, theme.accent.g, theme.accent.b, 0.35)
                          border.width: 1
                          activeFocusOnTab: true

                          Keys.onReturnPressed: function(event) {
                              Model.rescheduleTask(overdueItem.modelData.id);
                              event.accepted = true;
                          }
                          Keys.onSpacePressed: function(event) {
                              Model.rescheduleTask(overdueItem.modelData.id);
                              event.accepted = true;
                          }

                          Rectangle {
                              visible: rescheduleBtn.activeFocus
                              anchors.fill: parent
                              radius: Style.cornerRadius
                              color: "transparent"
                              border.color: theme.accent
                              border.width: 1.5
                          }

                          Text {
                              id: reschedText
                              textFormat: Text.PlainText
                              anchors.centerIn: parent
                              text: "+ " + strings.t("panel.add_to_my_day", "My Day")
                              color: (reschedMouse.containsMouse || rescheduleBtn.activeFocus) ? theme.background : theme.accent
                              font.pixelSize: Style.font.caption
                              font.weight: Font.Medium
                              font.family: root.fontFamily
                          }

                          MouseArea {
                              id: reschedMouse
                              anchors.fill: parent
                              hoverEnabled: true
                              cursorShape: Qt.PointingHandCursor
                              onClicked: {
                                  Model.rescheduleTask(overdueItem.modelData.id);
                              }
                          }
                      }
                  }
              }
          }

          // Today's Tasks Section Header
          PanelSectionHeader {
              text: strings.t("panel.pending_tasks", "PENDING TASKS")
              foreground: root.foregroundColor
              fontFamily: root.fontFamily
              visible: !root.showSetupScreen && root.tasks.length > 0
          }

          // Empty state text
          Text {
              textFormat: Text.PlainText
              visible: !root.showSetupScreen && root.tasks.length === 0 && root.overdueTasks.length === 0 && root.calendarEvents.length === 0
              text: strings.t("panel.no_pending_tasks", "No pending tasks. All caught up!")
              color: Qt.rgba(theme.foreground.r, theme.foreground.g, theme.foreground.b, 0.5)
              font.pixelSize: Style.font.subtitle
              font.family: root.fontFamily
              horizontalAlignment: Text.AlignHCenter
              width: parent.width
              topPadding: 16
              bottomPadding: 16
          }

          // Task List
          ListView {
              id: taskList
              width: parent.width
              height: Math.max(0, Math.min(280, taskList.contentHeight > 0 ? taskList.contentHeight : root.tasks.length * 40))
              clip: true
              model: root.tasks
              visible: !root.showSetupScreen && root.tasks.length > 0

              delegate: Item {
                  id: taskItem
                  required property var modelData
                  required property int index
                  width: taskList.width
                  readonly property string reminderTime: Model.getTaskTimeBadge(modelData)
                  readonly property string snoozeTime: Model.getSnoozeBadge(modelData)
                  readonly property bool hasReminder: reminderTime !== "" || snoozeTime !== ""
                  height: hasReminder ? 46 : 38
                  activeFocusOnTab: true
                  state: "normal"

                  Keys.onReturnPressed: function(event) {
                      if (state === "normal") {
                          Model.toggleTask(modelData.id, modelData.isCompleted);
                          event.accepted = true;
                      } else if (state === "confirming") {
                          deleteCancelTimer.stop();
                          Model.deleteTask(modelData.id);
                          event.accepted = true;
                      }
                  }
                  Keys.onSpacePressed: function(event) {
                      if (state === "normal") {
                          Model.toggleTask(modelData.id, modelData.isCompleted);
                          event.accepted = true;
                      } else if (state === "confirming") {
                          deleteCancelTimer.stop();
                          Model.deleteTask(modelData.id);
                          event.accepted = true;
                      }
                  }
                  Keys.onDeletePressed: function(event) {
                      if (state === "normal") {
                          taskItem.state = "confirming";
                          event.accepted = true;
                      }
                  }
                  Keys.onEscapePressed: function(event) {
                      if (state === "confirming") {
                          taskItem.state = "normal";
                          event.accepted = true;
                      } else {
                          root.close();
                          event.accepted = true;
                      }
                  }
                  Keys.onPressed: function(event) {
                      if (state === "confirming") {
                          if (event.key === Qt.Key_Y) {
                              deleteCancelTimer.stop();
                              Model.deleteTask(modelData.id);
                              event.accepted = true;
                          } else if (event.key === Qt.Key_N) {
                              deleteCancelTimer.stop();
                              taskItem.state = "normal";
                              event.accepted = true;
                          }
                      }
                  }

                  Timer {
                      id: deleteCancelTimer
                      interval: 5000
                      repeat: false
                      onTriggered: taskItem.state = "normal"
                  }

                  onStateChanged: {
                      if (state === "confirming") deleteCancelTimer.restart();
                      else deleteCancelTimer.stop();
                  }

                  Rectangle {
                      anchors.fill: parent
                      radius: Style.cornerRadius
                      color: taskItem.state === "confirming" ? Qt.rgba(theme.error.r, theme.error.g, theme.error.b, 0.12)
                             : (taskMouse.containsMouse ? Qt.rgba(theme.foreground.r, theme.foreground.g, theme.foreground.b, 0.04) : "transparent")
                      Behavior on color { ColorAnimation { duration: Style.duration(80) } }
                  }

                  Rectangle {
                      visible: taskItem.activeFocus
                      anchors.fill: parent
                      radius: Style.cornerRadius
                      color: "transparent"
                      border.color: taskItem.state === "confirming" ? theme.error : theme.accent
                      border.width: 2
                  }

                  // Normal task row
                  Item {
                      id: normalContent
                      anchors.fill: parent
                      visible: taskItem.state === "normal"

                      MouseArea {
                          id: taskMouse
                          anchors.fill: parent
                          hoverEnabled: true
                          onClicked: {
                              taskItem.forceActiveFocus();
                          }
                      }

                      Rectangle {
                          id: checkCircle
                          width: 16
                          height: 16
                          radius: width / 2
                          anchors.left: parent.left
                          anchors.leftMargin: 15
                          anchors.verticalCenter: parent.verticalCenter
                          color: taskItem.modelData.isCompleted ? theme.accent : "transparent"
                          border.color: taskItem.modelData.isCompleted ? theme.accent : theme.border
                          border.width: 1.5

                          Behavior on color { ColorAnimation { duration: Style.duration(150) } }
                          Behavior on border.color { ColorAnimation { duration: Style.duration(150) } }

                          Text {
                              textFormat: Text.PlainText
                              visible: taskItem.modelData.isCompleted
                              text: "\u2713"
                              color: theme.background
                              font.pixelSize: Style.font.caption
                              anchors.centerIn: parent
                          }

                          MouseArea {
                              anchors.fill: parent
                              anchors.margins: -5
                              onClicked: {
                                  taskItem.forceActiveFocus();
                                  Model.toggleTask(taskItem.modelData.id, taskItem.modelData.isCompleted);
                              }
                          }
                      }

                      Column {
                          anchors.left: checkCircle.right
                          anchors.leftMargin: 10
                          anchors.right: deleteBtn.visible ? deleteBtn.left : (countdownText.visible ? countdownText.left : parent.right)
                          anchors.rightMargin: 10
                          anchors.verticalCenter: parent.verticalCenter
                          spacing: 2

                          Text {
                              width: parent.width
                              text: taskItem.modelData.title !== undefined ? taskItem.modelData.title : ""
                              textFormat: Text.PlainText
                              color: taskItem.modelData.isCompleted ? theme.border : root.foregroundColor
                              font.strikeout: taskItem.modelData.isCompleted
                              font.pixelSize: Style.font.subtitle
                              font.family: root.fontFamily
                              elide: Text.ElideRight
                          }

                          Row {
                              spacing: 4
                              visible: taskItem.hasReminder

                              Rectangle {
                                  id: reminderPill
                                  visible: taskItem.reminderTime !== ""
                                  width: reminderRow.implicitWidth + 10
                                  height: 16
                                  radius: 8
                                  color: taskItem.modelData.isCompleted
                                         ? Qt.rgba(theme.border.r, theme.border.g, theme.border.b, 0.12)
                                         : Qt.rgba(theme.accent.r, theme.accent.g, theme.accent.b, 0.15)
                                  border.color: taskItem.modelData.isCompleted
                                                ? Qt.rgba(theme.border.r, theme.border.g, theme.border.b, 0.25)
                                                : Qt.rgba(theme.accent.r, theme.accent.g, theme.accent.b, 0.35)
                                  border.width: 1

                                  Row {
                                      id: reminderRow
                                      anchors.centerIn: parent
                                      spacing: 3

                                      Text {
                                          textFormat: Text.PlainText
                                          text: "\u25F7"
                                          color: taskItem.modelData.isCompleted ? theme.border : theme.accent
                                          font.pixelSize: 9
                                          anchors.verticalCenter: parent.verticalCenter
                                      }

                                      Text {
                                          textFormat: Text.PlainText
                                          text: taskItem.reminderTime
                                          color: taskItem.modelData.isCompleted ? theme.border : theme.accent
                                          font.pixelSize: Style.font.caption
                                          font.family: root.fontFamily
                                          font.weight: Font.Medium
                                          anchors.verticalCenter: parent.verticalCenter
                                      }
                                  }
                              }

                              Rectangle {
                                  visible: taskItem.snoozeTime !== ""
                                  width: snzRow.implicitWidth + 10
                                  height: 16
                                  radius: 8
                                  color: Qt.rgba(root.foregroundColor.r, root.foregroundColor.g, root.foregroundColor.b, 0.08)
                                  border.color: Qt.rgba(theme.border.r, theme.border.g, theme.border.b, 0.4)
                                  border.width: 1

                                  Row {
                                      id: snzRow
                                      anchors.centerIn: parent
                                      spacing: 3

                                      Text {
                                          textFormat: Text.PlainText
                                          text: strings.t("panel.snoozed", "Zz %1").arg(taskItem.snoozeTime)
                                          color: Qt.rgba(root.foregroundColor.r, root.foregroundColor.g, root.foregroundColor.b, 0.72)
                                          font.pixelSize: Style.font.caption
                                          font.family: root.fontFamily
                                          anchors.verticalCenter: parent.verticalCenter
                                      }
                                  }
                              }
                          }
                      }

                      Text {
                          id: countdownText
                          textFormat: Text.PlainText
                          property int _tick: root.countdownTick
                          anchors.right: parent.right
                          anchors.rightMargin: 15
                          anchors.verticalCenter: parent.verticalCenter
                          text: Model.recentlyCompleted[taskItem.modelData.id] ? Model.getSecondsLeft(taskItem.modelData.id) + "s" : ""
                          visible: taskItem.modelData.isCompleted && Model.recentlyCompleted[taskItem.modelData.id] !== undefined
                          color: Qt.rgba(theme.foreground.r, theme.foreground.g, theme.foreground.b, 0.35)
                          font.pixelSize: Style.font.bodySmall
                          font.family: root.fontFamily
                      }

                      // Delete button (✕) visible on hover
                      Text {
                          id: deleteBtn
                          textFormat: Text.PlainText
                          visible: taskMouse.containsMouse && !taskItem.modelData.isCompleted
                          anchors.right: parent.right
                          anchors.rightMargin: 15
                          anchors.verticalCenter: parent.verticalCenter
                          text: "\u2715"
                          color: deleteMouse.containsMouse ? theme.error : Qt.rgba(root.foregroundColor.r, root.foregroundColor.g, root.foregroundColor.b, 0.4)
                          font.pixelSize: Style.font.body

                          MouseArea {
                              id: deleteMouse
                              anchors.fill: parent
                              anchors.margins: -6
                              hoverEnabled: true
                              cursorShape: Qt.PointingHandCursor
                              onClicked: {
                                  taskItem.forceActiveFocus();
                                  taskItem.state = "confirming";
                              }
                          }
                      }
                  }

                  // Confirming delete row (Inline)
                  Item {
                      id: confirmContent
                      anchors.fill: parent
                      visible: taskItem.state === "confirming"

                      Text {
                          anchors.left: parent.left
                          anchors.leftMargin: 15
                          anchors.right: confirmActions.left
                          anchors.rightMargin: 8
                          anchors.verticalCenter: parent.verticalCenter
                          text: strings.t("panel.delete_confirm", "Delete \"%1\"?").arg(taskItem.modelData.title || "")
                          textFormat: Text.PlainText
                          color: theme.error
                          font.pixelSize: Style.font.body
                          font.family: root.fontFamily
                          elide: Text.ElideRight
                      }

                      Row {
                          id: confirmActions
                          anchors.right: parent.right
                          anchors.rightMargin: 12
                          anchors.verticalCenter: parent.verticalCenter
                          spacing: 6

                          Rectangle {
                              width: 38
                              height: 24
                              radius: Style.cornerRadius
                              color: yesMouse.containsMouse ? theme.error : Qt.rgba(theme.error.r, theme.error.g, theme.error.b, 0.25)

                              Text {
                                  textFormat: Text.PlainText
                                  anchors.centerIn: parent
                                  text: strings.t("panel.yes", "Yes")
                                  color: yesMouse.containsMouse ? theme.background : theme.error
                                  font.pixelSize: Style.font.bodySmall
                                  font.bold: true
                                  font.family: root.fontFamily
                              }

                              MouseArea {
                                  id: yesMouse
                                  anchors.fill: parent
                                  hoverEnabled: true
                                  cursorShape: Qt.PointingHandCursor
                                  onClicked: {
                                      deleteCancelTimer.stop();
                                      Model.deleteTask(taskItem.modelData.id);
                                  }
                              }
                          }

                          Rectangle {
                              width: 34
                              height: 24
                              radius: Style.cornerRadius
                              color: noMouse.containsMouse ? Qt.rgba(root.foregroundColor.r, root.foregroundColor.g, root.foregroundColor.b, 0.15) : "transparent"
                              border.color: Qt.rgba(root.foregroundColor.r, root.foregroundColor.g, root.foregroundColor.b, 0.25)

                              Text {
                                  textFormat: Text.PlainText
                                  anchors.centerIn: parent
                                  text: strings.t("panel.no", "No")
                                  color: root.foregroundColor
                                  font.pixelSize: Style.font.bodySmall
                                  font.family: root.fontFamily
                              }

                              MouseArea {
                                  id: noMouse
                                  anchors.fill: parent
                                  hoverEnabled: true
                                  cursorShape: Qt.PointingHandCursor
                                  onClicked: {
                                      deleteCancelTimer.stop();
                                      taskItem.state = "normal";
                                  }
                              }
                          }
                      }
                  }
              }
          }

          // Read-only Calendar Events Section (from GetCalendarEventsForToday)
          Column {
              width: parent.width
              spacing: Style.space(4)
              visible: !root.showSetupScreen && root.calendarEvents.length > 0

              PanelSectionHeader {
                  text: strings.t("panel.todays_events", "TODAY'S EVENTS")
                  foreground: root.foregroundColor
                  fontFamily: root.fontFamily
              }

              ListView {
                  id: eventsList
                  width: parent.width
                  height: Math.min(132, root.calendarEvents.length * 36)
                  clip: true
                  model: root.calendarEvents

                  delegate: Item {
                      id: evItem
                      required property var modelData
                      width: eventsList.width
                      height: 34
                      readonly property color evColor: (modelData.calendarColor && modelData.calendarColor !== "")
                                                       ? Qt.color(modelData.calendarColor)
                                                       : theme.accent

                      Rectangle {
                          anchors.fill: parent
                          anchors.topMargin: 2
                          anchors.bottomMargin: 2
                          radius: Style.cornerRadius
                          color: Qt.rgba(evItem.evColor.r, evItem.evColor.g, evItem.evColor.b, 0.08)

                          Rectangle {
                              anchors.left: parent.left
                              anchors.top: parent.top
                              anchors.bottom: parent.bottom
                              width: 3
                              radius: 1.5
                              color: evItem.evColor
                          }

                          Column {
                              anchors.left: parent.left
                              anchors.leftMargin: 10
                              anchors.right: evTimeText.left
                              anchors.rightMargin: 8
                              anchors.verticalCenter: parent.verticalCenter
                              spacing: 0

                              Text {
                                  width: parent.width
                                  textFormat: Text.PlainText
                                  text: evItem.modelData.title || ""
                                  color: root.foregroundColor
                                  font.family: root.fontFamily
                                  font.pixelSize: Style.font.bodySmall
                                  font.weight: Font.Medium
                                  elide: Text.ElideRight
                              }

                              Text {
                                  visible: (evItem.modelData.location || "") !== ""
                                  width: parent.width
                                  textFormat: Text.PlainText
                                  text: evItem.modelData.location || ""
                                  color: Qt.rgba(root.foregroundColor.r, root.foregroundColor.g, root.foregroundColor.b, 0.55)
                                  font.family: root.fontFamily
                                  font.pixelSize: Style.font.caption
                                  elide: Text.ElideRight
                              }
                          }

                          Text {
                              id: evTimeText
                              anchors.right: parent.right
                              anchors.rightMargin: 8
                              anchors.verticalCenter: parent.verticalCenter
                              textFormat: Text.PlainText
                              text: Model.formatEventTimeRange(evItem.modelData, strings.t("panel.all_day", "All day"))
                              color: evItem.evColor
                              font.family: root.fontFamily
                              font.pixelSize: Style.font.caption
                          }
                      }
                  }
              }
          }

          // Footer
          Button {
              visible: !root.showSetupScreen
              width: parent.width
              text: strings.t("panel.open_omado", "Open OmaDo")
              foreground: root.foregroundColor
              onClicked: {
                  root.close();
                  Quickshell.execDetached(["omado"]);
              }
          }
      }
  }
}

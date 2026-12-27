import QtQuick
import Quickshell
import Quickshell.Io
import qs.Ui
import qs.Commons
import qs.Commons as Commons
import "Model.js" as Model

BarWidget {
  id: root
  moduleName: "omado.panel"

  property bool daemonAvailable: false
  property bool statusLoaded: false
  property int pendingCount: 0
  property int monitorRestartBackoffMs: 2000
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
  property var calendarEvents: []
  property bool helperBusy: false
  property string helperAction: ""
  property string helperError: ""

  readonly property bool opened: panelLoader.item ? panelLoader.item.opened === true : false
  readonly property string helperPath: {
      var u = Qt.resolvedUrl("bin/omado-helper").toString();
      return u.indexOf("file://") === 0 ? decodeURIComponent(u.substring(7)) : u;
  }

  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  Commons.Translations {
      id: strings
      directory: Qt.resolvedUrl("i18n")
  }

  Component {
      id: dbusCallProcessComp
      Process {
          stdout: StdioCollector { waitForEnd: true }
          stderr: StdioCollector { waitForEnd: true }
      }
  }

  function createDBusProcess() {
      return dbusCallProcessComp.createObject(root);
  }

  function updateState() {
      daemonAvailable = Model.daemonAvailable;
      pendingCount = Model.pendingCount;
      calendarEvents = Model.calendarEvents;
      if (panelLoader.item) {
          panelLoader.item.tasks = Model.getVisibleTasks();
          panelLoader.item.overdueTasks = Model.overdueTasks;
          panelLoader.item.calendarEvents = Model.calendarEvents;
          panelLoader.item.hasCountdown = Model.hasRecentlyCompletedTasks();
          panelLoader.item.daemonAvailable = root.daemonAvailable;
          panelLoader.item.statusLoaded = root.statusLoaded;
          panelLoader.item.appInfo = root.appInfo;
          panelLoader.item.helperBusy = root.helperBusy;
          panelLoader.item.helperAction = root.helperAction;
          panelLoader.item.helperError = root.helperError;
      }
  }

  function refreshStatus() {
      if (!helperStatusProc.running) {
          helperStatusProc.running = true;
      }
  }

  function refreshTasks() {
      if (!dbusProcTasks.running) {
          dbusProcTasks.running = true;
      }
      if (!dbusProcOverdue.running) {
          dbusProcOverdue.running = true;
      }
      if (root.appInfo && root.appInfo.majorVersion > 0 && root.appInfo.majorVersion < 3) {
          Model.calendarEvents = [];
          root.calendarEvents = [];
      } else if (!dbusProcEvents.running) {
          dbusProcEvents.running = true;
      }
  }

  function runHelperAction(action, arg) {
      if (root.helperBusy) return;
      if (action === "report-issue") {
          if (!helperIssueProc.running) {
              helperIssueProc.command = [root.helperPath, "issue-url", root.helperError];
              helperIssueProc.running = true;
          }
          return;
      }
      if (action !== "setup" && action !== "start-daemon" && action !== "update" && action !== "allow-lan" && action !== "set-channel") {
          return;
      }
      var cmd = [root.helperPath, action];
      if (action === "setup" || action === "update" || action === "set-channel") {
          var ch = (arg === "ltsc" || arg === "latest") ? arg : "latest";
          cmd.push(ch);
      }
      root.helperBusy = true;
      root.helperAction = action;
      root.helperError = "";
      root.updateState();
      helperActionProc.command = cmd;
      helperActionProc.running = true;
  }

  onAppInfoChanged: updateState()
  onCalendarEventsChanged: updateState()
  onDaemonAvailableChanged: updateState()
  onStatusLoadedChanged: updateState()
  onHelperBusyChanged: updateState()
  onHelperErrorChanged: updateState()

  Component.onCompleted: {
      Model.registerHost(root);
      root.refreshStatus();
      root.refreshTasks();
      dbusMonitor.running = true;
  }

  Component.onDestruction: {
      refreshDebounceTimer.stop();
      monitorRestartTimer.stop();
      dbusMonitor.running = false;
      Model.unregisterHost(root);
  }

  Process {
      id: helperStatusProc
      command: [root.helperPath, "status"]
      stdout: StdioCollector { id: helperStatusStdout; waitForEnd: true }
      onExited: function(exitCode, exitStatus) {
          if (exitCode === 0 && helperStatusStdout.text && helperStatusStdout.text.length <= 65536) {
              try {
                  var parsed = JSON.parse(helperStatusStdout.text);
                  Model.appInfo = Model.sanitizeAppInfo(parsed);
                  root.appInfo = Model.appInfo;
                  root.statusLoaded = true;
                  Model.statusLoaded = true;
                  root.updateState();
              } catch (e) {
                  console.warn("[omado.panel] Failed to parse helper status:", e);
              }
          }
      }
  }

  Process {
      id: helperActionProc
      stdout: StdioCollector { id: helperActionStdout; waitForEnd: true }
      stderr: StdioCollector { id: helperActionStderr; waitForEnd: true }
      onExited: function(exitCode, exitStatus) {
          root.helperBusy = false;
          root.helperAction = "";
          if (exitCode === 0) {
              root.helperError = "";
              root.refreshStatus();
              root.refreshTasks();
          } else if (exitCode === 126) {
              // User cancelled polkit dialog: do not treat as an error.
              root.helperError = "";
          } else {
              var msg = (helperActionStderr.text || helperActionStdout.text || ("exit code " + exitCode)).trim();
              root.helperError = Model.sanitizeErrorText(msg);
          }
          root.updateState();
      }
  }

  Process {
      id: helperIssueProc
      stdout: StdioCollector { id: helperIssueStdout; waitForEnd: true }
      onExited: function(exitCode, exitStatus) {
          if (exitCode === 0 && helperIssueStdout.text) {
              var url = helperIssueStdout.text.trim();
              if (Model.isTrustedIssueUrl(url)) {
                  Qt.openUrlExternally(url);
              }
          }
      }
  }

  Process {
      id: dbusProcTasks
      command: ["busctl", "--user", "--timeout=5s", "call", "--json=short", "io.omarchy.OmaDo", "/io/omarchy/OmaDo", "io.omarchy.OmaDo", "GetTasksForToday"]
      stdout: StdioCollector { id: tasksStdout; waitForEnd: true }
      onExited: function(exitCode, exitStatus) {
          if (exitCode === 0 && tasksStdout.text && tasksStdout.text.length <= Model.MAX_DBUS_PAYLOAD_BYTES) {
              try {
                  var res = JSON.parse(tasksStdout.text);
                  Model.todayTasks = Model.sanitizeTaskList(JSON.parse(res.data[0]));
                  Model.daemonAvailable = true;
                  Model.pendingCount = Model.getPendingTodayCount();
                  root.updateState();
              } catch (e) {
                  Model.daemonAvailable = false;
                  root.updateState();
              }
          } else {
              Model.daemonAvailable = false;
              root.updateState();
          }
      }
  }

  Process {
      id: dbusProcOverdue
      command: ["busctl", "--user", "--timeout=5s", "call", "--json=short", "io.omarchy.OmaDo", "/io/omarchy/OmaDo", "io.omarchy.OmaDo", "GetOverdueTasks"]
      stdout: StdioCollector { id: overdueStdout; waitForEnd: true }
      onExited: function(exitCode, exitStatus) {
          if (exitCode === 0 && overdueStdout.text && overdueStdout.text.length <= Model.MAX_DBUS_PAYLOAD_BYTES) {
              try {
                  var res = JSON.parse(overdueStdout.text);
                  Model.overdueTasks = Model.sanitizeTaskList(JSON.parse(res.data[0]));
                  root.updateState();
              } catch (e) {
                  Model.overdueTasks = [];
              }
          }
      }
  }

  Process {
      id: dbusProcEvents
      command: ["busctl", "--user", "--timeout=5s", "call", "--json=short", "io.omarchy.OmaDo", "/io/omarchy/OmaDo", "io.omarchy.OmaDo", "GetCalendarEventsForToday"]
      stdout: StdioCollector { id: eventsStdout; waitForEnd: true }
      onExited: function(exitCode, exitStatus) {
          if (exitCode === 0 && eventsStdout.text && eventsStdout.text.length <= Model.MAX_DBUS_PAYLOAD_BYTES) {
              try {
                  var res = JSON.parse(eventsStdout.text);
                  Model.calendarEvents = Model.sanitizeCalendarEvents(JSON.parse(res.data[0]));
                  root.calendarEvents = Model.calendarEvents;
                  root.updateState();
              } catch (e) {
                  Model.calendarEvents = [];
                  root.calendarEvents = [];
              }
          }
      }
  }

  Process {
      id: dbusMonitor
      command: ["busctl", "--user", "monitor", "--match=type='signal',interface='io.omarchy.OmaDo',path='/io/omarchy/OmaDo'"]
      running: true
      stdout: SplitParser {
          onRead: function(data) {
              var line = String(data);
              if (line.indexOf("Interface=io.omarchy.OmaDo") !== -1) {
                  if (line.indexOf("Member=TodayTasksChanged") !== -1 || line.indexOf("Member=TasksChanged") !== -1) {
                      root.monitorRestartBackoffMs = 2000;
                      refreshDebounceTimer.restart();
                  } else if (line.indexOf("Member=UpdateStateChanged") !== -1) {
                      root.monitorRestartBackoffMs = 2000;
                      root.refreshStatus();
                  }
              }
          }
      }
      onExited: function(exitCode, exitStatus) {
          monitorRestartTimer.interval = root.monitorRestartBackoffMs;
          root.monitorRestartBackoffMs = Math.min(60000, root.monitorRestartBackoffMs * 2);
          monitorRestartTimer.restart();
      }
  }

  Timer {
      id: refreshDebounceTimer
      interval: 150
      repeat: false
      onTriggered: root.refreshTasks()
  }

  Timer {
      id: monitorRestartTimer
      interval: root.monitorRestartBackoffMs
      repeat: false
      onTriggered: dbusMonitor.running = true
  }

  readonly property bool popoutSwitchClosing: panelLoader.item ? panelLoader.item.popoutSwitchClosing === true : false

  function closeForPopoutSwitch() {
    if (panelLoader.item) panelLoader.item.closeForPopoutSwitch()
  }

  function open() {
    if (panelLoader.item) panelLoader.item.open()
  }

  function close() {
    if (panelLoader.item) panelLoader.item.close()
  }

  function toggle() {
    if (panelLoader.item) panelLoader.item.toggle()
  }

  readonly property real openPanelIndicatorWidth: button.labelWidth
  readonly property real openPanelIndicatorHeight: Math.max(Style.space(10), Math.round(Style.bar.iconSlot * 0.55))

  onOpenedChanged: {
      if (opened) {
          root.refreshStatus();
          root.refreshTasks();
      }
  }

  // Retry every 30s only when daemon/setup is not ready (AGENTS.md Regla 7)
  Timer {
      id: retryDaemonTimer
      interval: 30000
      running: !root.daemonAvailable || Boolean(root.appInfo.needsSetup)
      repeat: true
      onTriggered: {
          root.refreshStatus();
          root.refreshTasks();
      }
  }

  function injectPanel() {
      var target = panelLoader.item;
      if (!target) return;
      if ("bar" in target) target.bar = root.bar;
      if ("settings" in target) target.settings = root.settings;
      if ("anchorItem" in target) target.anchorItem = button;
      if ("hostWidget" in target) target.hostWidget = root;
      target.tasks = Model.getVisibleTasks();
      target.overdueTasks = Model.overdueTasks;
      target.calendarEvents = root.calendarEvents;
      target.hasCountdown = Model.hasRecentlyCompletedTasks();
      target.daemonAvailable = root.daemonAvailable;
      target.statusLoaded = root.statusLoaded;
      target.appInfo = root.appInfo;
      target.helperBusy = root.helperBusy;
      target.helperAction = root.helperAction;
      target.helperError = root.helperError;
  }

  onBarChanged: injectPanel()
  onSettingsChanged: injectPanel()

  Loader {
    id: panelLoader
    active: true
    source: Qt.resolvedUrl("Panel.qml")
    visible: false
    onLoaded: {
      root.injectPanel();
      Qt.callLater(root.injectPanel);
    }
  }

  readonly property string barLabel: {
      if (root.appInfo && root.appInfo.needsSetup) {
          return strings.t("bar.setup", "\u2713 Setup");
      }
      if (!root.daemonAvailable) {
          return strings.t("bar.off", "\u2713 Off");
      }
      var hasBanner = Boolean(root.appInfo && (root.appInfo.updateAvailable || (root.appInfo.majorUpgradeAvailable && !root.appInfo.ltscPinned)));
      if (hasBanner) {
          return root.pendingCount > 0 ? ("\u2713 " + root.pendingCount + " \u2191") : "\u2713 \u2191";
      }
      return root.pendingCount > 0 ? ("\u2713 " + root.pendingCount) : strings.t("bar.no_tasks", "\u2713 No tasks");
  }

  WidgetButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: root.barLabel
    labelVisible: true
    hasVisualContent: true
    horizontalMargin: 10
    verticalPadding: 8

    onPressed: function(mouse) {
        if (panelLoader.item) {
            panelLoader.item.toggle();
        }
    }
  }
}

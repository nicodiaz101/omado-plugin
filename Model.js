.pragma library

var MAX_DBUS_PAYLOAD_BYTES = 524288;
var MAX_TASKS = 200;
var MAX_EVENTS = 50;
var MAX_TITLE_LENGTH = 512;
var MAX_ID_LENGTH = 128;
var MAX_INPUT_LENGTH = 512;
var MAX_ERROR_LENGTH = 400;
var MAX_INFLIGHT_CALLS = 8;

var hosts = [];
var daemonAvailable = false;
var statusLoaded = false;
var pendingCount = 0;
var todayTasks = [];
var overdueTasks = [];
var calendarEvents = [];
var appInfo = {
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
};
var recentlyCompleted = {}; // taskId -> { timestamp: Number, secondsLeft: Number }
var inflightCalls = 0;

function stripControlChars(str) {
    return String(str || "").replace(/[\x00-\x1f\x7f]/g, "");
}

function sanitizeInput(rawText) {
    return stripControlChars(rawText).trim().substring(0, MAX_INPUT_LENGTH);
}

function sanitizeErrorText(rawText) {
    return stripControlChars(rawText).trim().substring(0, MAX_ERROR_LENGTH);
}

function isValidTaskId(taskId) {
    return typeof taskId === "string"
        && taskId.length > 0
        && taskId.length <= MAX_ID_LENGTH
        && !/[\x00-\x1f\x7f]/.test(taskId);
}

function isValidIsoOrDate(val) {
    return typeof val === "string" && /^\d{4}-\d{2}-\d{2}(?:[T ]\d{2}:\d{2}(?::\d{2}(?:\.\d+)?)?(?:Z|[+-]\d{2}:?\d{2})?)?$/.test(val);
}

function isValidHexColor(val) {
    return typeof val === "string" && /^#[0-9A-Fa-f]{6}$/.test(val);
}

function isSafeHttpUrl(val) {
    return typeof val === "string"
        && val.length <= 1024
        && /^https?:\/\/[^\s<>"'\x00-\x1f\x7f]+$/i.test(val);
}

function isTrustedIssueUrl(val) {
    return typeof val === "string"
        && val.length <= 4096
        && val.indexOf("https://github.com/nicodiaz101/omado/issues/new?") === 0
        && !/[\s<>"'\x00-\x1f\x7f]/.test(val);
}

function sanitizeTaskList(rawList) {
    if (!Array.isArray(rawList)) return [];
    var result = [];
    var limit = Math.min(rawList.length, MAX_TASKS);
    for (var i = 0; i < limit; i++) {
        var item = rawList[i];
        if (!item || typeof item !== "object" || !isValidTaskId(item.id)) {
            continue;
        }
        var due = isValidIsoOrDate(item.dueDate) ? item.dueDate.substring(0, 40) : "";
        var dueAt = isValidIsoOrDate(item.dueAt) ? item.dueAt.substring(0, 40) : "";
        var rem = isValidIsoOrDate(item.reminderAt) ? item.reminderAt.substring(0, 40) : "";
        var nextRem = isValidIsoOrDate(item.nextReminderAt) ? item.nextReminderAt.substring(0, 40) : "";
        var snoozed = isValidIsoOrDate(item.snoozedUntil) ? item.snoozedUntil.substring(0, 40) : "";
        result.push({
            id: item.id,
            title: stripControlChars(item.title).substring(0, MAX_TITLE_LENGTH),
            isCompleted: Boolean(item.isCompleted),
            dueDate: due,
            dueAt: dueAt,
            dueHasTime: Boolean(item.dueHasTime),
            reminderAt: rem,
            nextReminderAt: nextRem,
            snoozedUntil: snoozed
        });
    }
    return result;
}

function sanitizeCalendarEvents(rawList) {
    if (!Array.isArray(rawList)) return [];
    var result = [];
    var limit = Math.min(rawList.length, MAX_EVENTS);
    for (var i = 0; i < limit; i++) {
        var ev = rawList[i];
        if (!ev || typeof ev !== "object" || !isValidTaskId(ev.id)) {
            continue;
        }
        if (ev.status === "cancelled") {
            continue;
        }
        var startAt = isValidIsoOrDate(ev.startAt) ? ev.startAt.substring(0, 40) : "";
        var endAt = isValidIsoOrDate(ev.endAt) ? ev.endAt.substring(0, 40) : "";
        result.push({
            id: ev.id,
            title: stripControlChars(ev.title).substring(0, MAX_TITLE_LENGTH),
            calendarName: stripControlChars(ev.calendarName).substring(0, 64),
            calendarColor: isValidHexColor(ev.calendarColor) ? ev.calendarColor : "",
            location: stripControlChars(ev.location).substring(0, 160),
            meetingUrl: isSafeHttpUrl(ev.meetingUrl) ? ev.meetingUrl : "",
            startAt: startAt,
            endAt: endAt,
            isAllDay: Boolean(ev.isAllDay)
        });
    }
    return result;
}

function sanitizeAppInfo(rawObj) {
    var fallback = {
        installed: false,
        binPath: "",
        installKind: "none",
        version: "",
        majorVersion: 0,
        arch: "",
        channel: "latest",
        ltscPinned: false,
        needsSetup: true,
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
    };
    if (!rawObj || typeof rawObj !== "object") return fallback;
    var ver = typeof rawObj.version === "string" && /^\d+\.\d+\.\d+$/.test(rawObj.version) ? rawObj.version : "";
    var latest = typeof rawObj.latestVersion === "string" && /^\d+\.\d+\.\d+$/.test(rawObj.latestVersion) ? rawObj.latestVersion : "";
    var kind = (rawObj.installKind === "pacman" || rawObj.installKind === "user-local" || rawObj.installKind === "dev")
        ? rawObj.installKind
        : "none";
    var ch = (rawObj.channel === "ltsc" || rawObj.channel === "latest") ? rawObj.channel : "latest";
    var major = (typeof rawObj.majorVersion === "number" && isFinite(rawObj.majorVersion) && rawObj.majorVersion >= 0)
        ? Math.floor(rawObj.majorVersion)
        : 0;
    return {
        installed: Boolean(rawObj.installed),
        binPath: stripControlChars(rawObj.binPath).substring(0, 256),
        installKind: kind,
        version: ver,
        majorVersion: major,
        arch: stripControlChars(rawObj.arch).substring(0, 32),
        channel: ch,
        ltscPinned: Boolean(rawObj.ltscPinned),
        needsSetup: Boolean(rawObj.needsSetup),
        needsMajorUpgrade: false,
        majorUpgradeAvailable: Boolean(rawObj.majorUpgradeAvailable || (Boolean(rawObj.installed) && major > 0 && major < 3)),
        daemonActive: Boolean(rawObj.daemonActive),
        daemonEnabled: Boolean(rawObj.daemonEnabled),
        updateAvailable: Boolean(rawObj.updateAvailable),
        latestVersion: latest,
        requiresMajorConfirmation: Boolean(rawObj.requiresMajorConfirmation),
        updateState: stripControlChars(rawObj.updateState || "idle").substring(0, 48),
        releaseNotesUrl: isSafeHttpUrl(rawObj.releaseNotesUrl) ? rawObj.releaseNotesUrl : "",
        ufwPresent: Boolean(rawObj.ufwPresent)
    };
}

function registerHost(host) {
    if (host && hosts.indexOf(host) === -1) {
        hosts.push(host);
    }
}

function unregisterHost(host) {
    var idx = hosts.indexOf(host);
    if (idx !== -1) {
        hosts.splice(idx, 1);
    }
}

function init(barWidget) {
    registerHost(barWidget);
}

function notifyHosts(methodName) {
    for (var i = 0; i < hosts.length; i++) {
        var h = hosts[i];
        if (h && typeof h[methodName] === "function") {
            try {
                h[methodName]();
            } catch (e) {
                console.warn("[omado.panel] notifyHosts error on " + methodName + ":", e);
            }
        }
    }
}

function createProcess() {
    for (var i = 0; i < hosts.length; i++) {
        var h = hosts[i];
        if (h && typeof h.createDBusProcess === "function") {
            var p = h.createDBusProcess();
            if (p) return p;
        }
    }
    return null;
}

function runDBusCall(args, callback) {
    if (inflightCalls >= MAX_INFLIGHT_CALLS) {
        console.warn("[omado.panel] Too many concurrent D-Bus calls");
        if (callback) callback(false, null);
        return;
    }
    var proc = createProcess();
    if (!proc) {
        if (callback) callback(false, null);
        return;
    }
    var baseCmd = ["busctl", "--user", "--timeout=5s", "call", "--json=short", "io.omarchy.OmaDo", "/io/omarchy/OmaDo", "io.omarchy.OmaDo"];
    if (args && args.length >= 2) {
        proc.command = baseCmd.concat([args[0], args[1], "--"]).concat(args.slice(2));
    } else {
        proc.command = baseCmd.concat(args || []);
    }
    inflightCalls++;
    var finished = false;
    proc.exited.connect(function(exitCode, exitStatus) {
        if (finished) return;
        finished = true;
        inflightCalls = Math.max(0, inflightCalls - 1);
        var success = (exitCode === 0);
        var resultData = null;
        if (success && proc.stdout && proc.stdout.text) {
            if (proc.stdout.text.length > MAX_DBUS_PAYLOAD_BYTES) {
                console.warn("[omado.panel] D-Bus response exceeded byte cap");
                success = false;
            } else {
                try {
                    var res = JSON.parse(proc.stdout.text);
                    if (res && res.data && res.data.length > 0) {
                        resultData = res.data[0];
                    }
                } catch(e) {
                    console.warn("[omado.panel] Failed to parse D-Bus output:", e);
                    success = false;
                }
            }
        } else if (exitCode !== 0) {
            success = false;
            var err = (proc.stderr && proc.stderr.text) ? proc.stderr.text.trim() : ("exit code " + exitCode);
            console.warn("[omado.panel] D-Bus call failed:", err);
        }
        if (callback) {
            callback(success, resultData);
        }
        proc.destroy();
    });
    proc.running = true;
}

function toggleTask(taskId, currentCompleted, callback) {
    if (!isValidTaskId(taskId)) {
        if (callback) callback(false);
        return;
    }
    var newState = !currentCompleted;
    var bStr = newState ? "true" : "false";

    if (newState === true) {
        recentlyCompleted[taskId] = { timestamp: Date.now(), secondsLeft: 10 };
    } else {
        if (recentlyCompleted.hasOwnProperty(taskId)) {
            delete recentlyCompleted[taskId];
        }
    }
    for (var i = 0; i < todayTasks.length; i++) {
        if (todayTasks[i].id === taskId) {
            todayTasks[i].isCompleted = newState;
            break;
        }
    }
    pendingCount = getPendingTodayCount();
    notifyHosts("updateState");

    runDBusCall(["ToggleTask", "sb", taskId, bStr], function(success, result) {
        if (!success || result !== true) {
            notifyHosts("refreshTasks");
            if (callback) callback(false);
            return;
        }
        if (callback) callback(true);
    });
}

function getPendingTodayCount() {
    var count = 0;
    for (var i = 0; i < todayTasks.length; i++) {
        if (!todayTasks[i].isCompleted) count++;
    }
    return count;
}

function isTaskVisible(task) {
    if (!task.isCompleted) return true;
    return recentlyCompleted.hasOwnProperty(task.id);
}

function getVisibleTasks() {
    var visible = [];
    for (var i = 0; i < todayTasks.length; i++) {
        if (isTaskVisible(todayTasks[i])) visible.push(todayTasks[i]);
    }
    return visible;
}

function updateRecentlyCompleted() {
    var now = Date.now();
    var hasExpired = false;
    for (var taskId in recentlyCompleted) {
        if (!recentlyCompleted.hasOwnProperty(taskId)) continue;
        var entry = recentlyCompleted[taskId];
        var elapsed = now - entry.timestamp;
        var left = Math.max(0, Math.ceil((10000 - elapsed) / 1000));
        entry.secondsLeft = left;
        if (left <= 0) {
            delete recentlyCompleted[taskId];
            hasExpired = true;
        }
    }
    return hasExpired;
}

function hasRecentlyCompletedTasks() {
    for (var k in recentlyCompleted) {
        if (recentlyCompleted.hasOwnProperty(k)) return true;
    }
    return false;
}

function getSecondsLeft(taskId) {
    if (!recentlyCompleted.hasOwnProperty(taskId)) return 0;
    var elapsed = Date.now() - recentlyCompleted[taskId].timestamp;
    return Math.max(0, Math.ceil((10000 - elapsed) / 1000));
}

function removeRecentlyCompleted(taskId) {
    if (recentlyCompleted.hasOwnProperty(taskId)) {
        delete recentlyCompleted[taskId];
        notifyHosts("updateState");
    }
}

function createTask(rawText, addToMyDay, callback) {
    var cleaned = sanitizeInput(rawText);
    if (cleaned.length === 0) {
        if (callback) callback(false, "");
        return;
    }
    var bStr = (addToMyDay !== false) ? "true" : "false";

    runDBusCall(["CreateTaskFromNaturalText", "sb", cleaned, bStr], function(success, result) {
        var taskId = (success && typeof result === "string") ? result : "";
        var ok = (success && taskId.length > 0);
        if (ok) {
            notifyHosts("refreshTasks");
        }
        if (callback) callback(ok, taskId);
    });
}

function rescheduleTask(taskId, callback) {
    if (!isValidTaskId(taskId)) {
        if (callback) callback(false);
        return;
    }
    runDBusCall(["RescheduleTaskForMyDay", "s", taskId], function(success, result) {
        var ok = (success && result === true);
        if (ok) {
            overdueTasks = overdueTasks.filter(function(t) { return t.id !== taskId; });
            notifyHosts("refreshTasks");
        }
        if (callback) callback(ok);
    });
}

function deleteTask(taskId, callback) {
    if (!isValidTaskId(taskId)) {
        if (callback) callback(false);
        return;
    }
    runDBusCall(["DeleteTask", "s", taskId], function(success, result) {
        var ok = (success && result === true);
        if (ok) {
            todayTasks = todayTasks.filter(function(t) { return t.id !== taskId; });
            overdueTasks = overdueTasks.filter(function(t) { return t.id !== taskId; });
            if (recentlyCompleted.hasOwnProperty(taskId)) {
                delete recentlyCompleted[taskId];
            }
            pendingCount = getPendingTodayCount();
            notifyHosts("refreshTasks");
            if (callback) callback(true);
        } else {
            notifyHosts("refreshTasks");
            if (callback) callback(false);
        }
    });
}

function formatLocalHHMM(isoStr) {
    if (!isoStr || typeof isoStr !== "string") return "";
    // If explicit timezone (Z or +/-HH:MM), parse as Date and convert to local HH:mm
    if (/(?:Z|[+-]\d{2}:?\d{2})$/.test(isoStr)) {
        var dt = new Date(isoStr);
        if (isNaN(dt.getTime())) return "";
        var hh = (dt.getHours() < 10 ? "0" : "") + dt.getHours();
        var mm = (dt.getMinutes() < 10 ? "0" : "") + dt.getMinutes();
        return hh + ":" + mm;
    }
    var m = /^\d{4}-\d{2}-\d{2}[T ](\d{2}:\d{2})/.exec(isoStr);
    return m ? m[1] : "";
}

function getReminderTime(reminderAt) {
    return formatLocalHHMM(reminderAt);
}

function getTaskTimeBadge(task) {
    if (!task) return "";
    if (task.nextReminderAt) {
        var nr = formatLocalHHMM(task.nextReminderAt);
        if (nr !== "") return nr;
    }
    if (task.dueHasTime && task.dueAt) {
        var dt = formatLocalHHMM(task.dueAt);
        if (dt !== "") return dt;
    }
    return formatLocalHHMM(task.reminderAt);
}

function getSnoozeBadge(task) {
    if (!task || !task.snoozedUntil) return "";
    return formatLocalHHMM(task.snoozedUntil);
}

function formatEventTimeRange(ev, allDayLabel) {
    if (!ev) return "";
    if (ev.isAllDay) return allDayLabel || "All day";
    var s = formatLocalHHMM(ev.startAt);
    var e = formatLocalHHMM(ev.endAt);
    if (s !== "" && e !== "") return s + "\u2013" + e;
    return s;
}

function getFormattedDueDate(dueDate, localeName) {
    if (!dueDate || typeof dueDate !== "string") return "";
    var m = /^(\d{4})-(\d{2})-(\d{2})(?:[T ]|$)/.exec(dueDate);
    if (!m) return "";
    var y = parseInt(m[1], 10);
    var month = parseInt(m[2], 10);
    var d = parseInt(m[3], 10);
    var dateObj = new Date(y, month - 1, d);
    if (isNaN(dateObj.getTime())) return "";
    return dateObj.toLocaleDateString(Qt.locale(localeName || Qt.locale().name), "d/M");
}

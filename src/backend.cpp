#include "backend.h"

#include <QClipboard>
#include <QCoreApplication>
#include <QDesktopServices>
#include <QDir>
#include <QFileInfo>
#include <QGuiApplication>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QStandardPaths>
#include <QUrl>

Backend::Backend(QObject *parent) : QObject(parent) {
    m_turnTimeout.setSingleShot(true);
    m_turnKillTimer.setSingleShot(true);
    m_turnKillTimer.setInterval(1000);
    m_watchDebounce.setSingleShot(true);
    m_watchDebounce.setInterval(120);

    connect(&m_turnKillTimer, &QTimer::timeout, this, [this] {
        if (m_turnProc.state() != QProcess::NotRunning)
            m_turnProc.kill();
    });

    connect(&m_watcher, &QFileSystemWatcher::directoryChanged, this, [this] { m_watchDebounce.start(); });
    connect(&m_watcher, &QFileSystemWatcher::fileChanged, this, [this] { m_watchDebounce.start(); });
    connect(&m_watchDebounce, &QTimer::timeout, this, [this] {
        rearmWatcher();
        refreshSnapshot();
    });

    connect(&m_snapshotProc, &QProcess::finished, this, [this](int code, QProcess::ExitStatus status) {
        if (m_snapshotProc.property("mareaSnapshotEpoch").toULongLong() != m_snapshotEpoch)
            return;
        const QByteArray out = m_snapshotProc.readAllStandardOutput();
        if (code == 0 && status == QProcess::NormalExit) {
            const QJsonDocument doc = QJsonDocument::fromJson(out);
            if (doc.isObject())
                applySnapshot(doc.object().toVariantMap());
        } else {
            const QString err = QString::fromUtf8(m_snapshotProc.readAllStandardError()).trimmed();
            if (!err.isEmpty())
                setError(err.left(200));
        }
    });

    connect(&m_mutateProc, &QProcess::finished, this, [this](int, QProcess::ExitStatus) {
        const QByteArray out = m_mutateProc.readAllStandardOutput();
        const QJsonDocument doc = QJsonDocument::fromJson(out);
        if (doc.isObject()) {
            const QVariantMap res = doc.object().toVariantMap();
            if (res.contains(QStringLiteral("snapshot")))
                applySnapshot(res.value(QStringLiteral("snapshot")).toMap());
            const QString msg = res.value(QStringLiteral("message")).toString();
            if (res.value(QStringLiteral("ok")).toBool()) {
                setError(QString());
                if (!msg.isEmpty())
                    notify(msg);
            } else {
                setError(msg.isEmpty() ? tr("No se pudo completar la operación.") : msg);
            }
        } else {
            const QString err = QString::fromUtf8(m_mutateProc.readAllStandardError()).trimmed();
            setError(err.isEmpty() ? tr("Error al guardar los datos locales.") : err.left(200));
        }
        m_mutating = false;
        emit busyChanged();
        startNextMutation();
    });

    connect(&m_dirProc, &QProcess::finished, this, [this](int code, QProcess::ExitStatus status) {
        if (code != 0 || status != QProcess::NormalExit)
            return;
        const QJsonDocument doc = QJsonDocument::fromJson(m_dirProc.readAllStandardOutput());
        if (!doc.isObject())
            return;
        const QVariantMap map = doc.object().toVariantMap();
        if (map.value(QStringLiteral("ok")).toBool()) {
            m_dirListing = map;
            emit dirListingChanged();
        } else {
            setError(map.value(QStringLiteral("error")).toString());
        }
    });

    connect(&m_reminderProc, &QProcess::finished, this, [this](int code, QProcess::ExitStatus status) {
        if (code != 0 || status != QProcess::NormalExit)
            return;
        const QJsonDocument doc = QJsonDocument::fromJson(m_reminderProc.readAllStandardOutput());
        if (doc.isObject()) {
            m_reminders = doc.object().value(QStringLiteral("reminders")).toArray().toVariantList();
            emit remindersChanged();
        }
    });

    connect(&m_searchProc, &QProcess::finished, this, [this](int code, QProcess::ExitStatus status) {
        if (m_searchProc.property("mareaSearchSeq").toULongLong() != m_searchSeq)
            return;
        const QByteArray out = m_searchProc.readAllStandardOutput();
        bool updated = false;
        if (code == 0 && status == QProcess::NormalExit) {
            const QJsonDocument doc = QJsonDocument::fromJson(out);
            if (doc.isObject()) {
                const QJsonObject obj = doc.object();
                if (obj.value(QStringLiteral("ok")).toBool()) {
                    m_searchResults = obj.value(QStringLiteral("hits")).toArray().toVariantList();
                    updated = true;
                }
            }
        }
        if (!updated && !m_searchResults.isEmpty()) {
            m_searchResults.clear();
            updated = true;
        }
        if (updated)
            emit searchResultsChanged();
        if (m_searchWorking) {
            m_searchWorking = false;
            emit searchWorkingChanged();
        }
    });

    connect(&m_searchProc, &QProcess::errorOccurred, this, [this](QProcess::ProcessError) {
        if (m_searchProc.property("mareaSearchSeq").toULongLong() != m_searchSeq)
            return;
        if (m_searchProc.state() != QProcess::NotRunning)
            return;
        if (m_searchWorking) {
            m_searchWorking = false;
            emit searchWorkingChanged();
        }
    });

    connect(&m_turnProc, &QProcess::readyReadStandardOutput, this, [this] {
        processTurnStdout(m_turnProc.readAllStandardOutput(), false);
    });

    connect(&m_turnProc, &QProcess::finished, this, [this](int code, QProcess::ExitStatus status) {
        m_turnKillTimer.stop();
        processTurnStdout(m_turnProc.readAllStandardOutput(), true);
        m_turnTimeout.stop();
        m_working = false;
        m_watchDebounce.stop();
    m_turnKillTimer.stop();
    ++m_snapshotEpoch;
    clearStreamingState();
        if (!m_roomLiveSteps.isEmpty()) {
            m_roomLiveSteps.clear();
            emit roomLiveStepsChanged();
        }

        if (m_turnTimedOut || m_streamErrorCode == QStringLiteral("timeout")) {
            m_lastTurnOutcome = QStringLiteral("timeout");
            m_draftRestore = m_lastDraft;
            emit draftRestoreChanged();
            setError(m_streamError.isEmpty()
                         ? tr("La consulta superó el tiempo límite y se canceló.")
                         : m_streamError);
            emit workingChanged();
            return;
        }
        if (m_turnCancelled || m_streamErrorCode == QStringLiteral("cancelled")) {
            m_lastTurnOutcome = QStringLiteral("cancelled");
            m_draftRestore = m_lastDraft;
            emit draftRestoreChanged();
            notify(tr("Consulta cancelada. Tu borrador se conserva."));
            emit workingChanged();
            return;
        }
        if (m_sawDoneEvent && code == 0 && status == QProcess::NormalExit) {
            m_lastTurnOutcome = QStringLiteral("done");
            emit workingChanged();
            return;
        }

        m_lastTurnOutcome = QStringLiteral("error");
        m_draftRestore = m_lastDraft;
        emit draftRestoreChanged();
        const QString stderrText = QString::fromUtf8(m_turnProc.readAllStandardError()).trimmed().left(220);
        setError(!m_streamError.isEmpty() ? m_streamError
                 : !stderrText.isEmpty()  ? stderrText
                                          : tr("No se pudo obtener respuesta de Codex."));
        emit workingChanged();
    });

    connect(&m_turnTimeout, &QTimer::timeout, this, [this] {
        if (m_turnProc.state() == QProcess::NotRunning)
            return;
        m_turnTimedOut = true;
        m_turnCancelled = false;
        m_turnProc.terminate();
        m_turnKillTimer.start();
    });

    rearmWatcher();
    refreshSnapshot();
}

Backend::~Backend() {
    m_turnTimeout.stop();
    if (m_turnProc.state() != QProcess::NotRunning) {
        m_turnProc.terminate();
        if (!m_turnProc.waitForFinished(1000))
            m_turnProc.kill();
    }
    for (QProcess *proc : {&m_snapshotProc, &m_mutateProc, &m_dirProc, &m_reminderProc, &m_searchProc}) {
        if (proc->state() != QProcess::NotRunning) {
            proc->kill();
            proc->waitForFinished(500);
        }
    }
}

QString Backend::coreScriptPath() const {
    const QString override = qEnvironmentVariable("MAREA_CORE_SCRIPT");
    if (!override.isEmpty() && QFileInfo::exists(override))
        return override;
    const QString appRelative = QCoreApplication::applicationDirPath() + QStringLiteral("/../share/marea/marea_core.py");
    if (QFileInfo::exists(appRelative))
        return QFileInfo(appRelative).canonicalFilePath();
#ifdef MAREA_SOURCE_CORE_SCRIPT
    const QString sourceCopy = QStringLiteral(MAREA_SOURCE_CORE_SCRIPT);
    if (QFileInfo::exists(sourceCopy))
        return sourceCopy;
#endif
    const QString kurovePluginCopy = QDir::homePath() + QStringLiteral("/.config/omarchy/plugins/th3rig.kurove-ai/marea_core.py");
    if (QFileInfo::exists(kurovePluginCopy))
        return kurovePluginCopy;
    const QString pluginCopy = QDir::homePath() + QStringLiteral("/.config/omarchy/plugins/nightmare.marea/marea_core.py");
    if (QFileInfo::exists(pluginCopy))
        return pluginCopy;
#ifdef MAREA_INSTALL_CORE_SCRIPT
    return QStringLiteral(MAREA_INSTALL_CORE_SCRIPT);
#else
    return {};
#endif
}

QString Backend::resolvedDataDir() const {
    const QString override = qEnvironmentVariable("MAREA_DATA_DIR");
    if (!override.isEmpty())
        return override;
    const QString xdg = qEnvironmentVariable("XDG_DATA_HOME");
    return (xdg.isEmpty() ? QDir::homePath() + QStringLiteral("/.local/share") : xdg) + QStringLiteral("/marea");
}

void Backend::rearmWatcher() {
    const QStringList existing = m_watcher.files() + m_watcher.directories();
    if (!existing.isEmpty())
        m_watcher.removePaths(existing);
    const QString dir = resolvedDataDir();
    QDir().mkpath(dir);
    for (const QString &candidate : {dir, dir + QStringLiteral("/notes"), dir + QStringLiteral("/conversations"),
                                     dir + QStringLiteral("/state.json"), dir + QStringLiteral("/connectors.json"),
                                     dir + QStringLiteral("/audit.jsonl")}) {
        if (QFileInfo::exists(candidate))
            m_watcher.addPath(candidate);
    }
}

void Backend::applySnapshot(const QVariantMap &snapshot) {
    ++m_snapshotEpoch;
    m_snapshot = snapshot;
    emit stateChanged();
}

int Backend::pendingCount() const {
    return m_snapshot.value(QStringLiteral("pendingApprovalsCount")).toInt();
}

QVariantList Backend::sessions() const {
    return m_snapshot.value(QStringLiteral("sessions")).toList();
}

QVariantList Backend::roles() const {
    return m_snapshot.value(QStringLiteral("roles")).toList();
}

QVariantList Backend::sources() const {
    return m_snapshot.value(QStringLiteral("sources")).toList();
}

QVariantList Backend::notes() const {
    return m_snapshot.value(QStringLiteral("notes")).toList();
}

QVariantList Backend::tray() const {
    return m_snapshot.value(QStringLiteral("tray")).toList();
}

QVariantList Backend::routines() const {
    return m_snapshot.value(QStringLiteral("routines")).toList();
}

QVariantList Backend::approvals() const {
    return m_snapshot.value(QStringLiteral("approvals")).toList();
}

QVariantList Backend::auditEntries() const {
    return m_snapshot.value(QStringLiteral("audit")).toList();
}

QVariantMap Backend::runtimes() const {
    return m_snapshot.value(QStringLiteral("runtimes")).toMap();
}

QVariantMap Backend::activeSession() const {
    const QString activeId = m_snapshot.value(QStringLiteral("activeSessionId")).toString();
    const QVariantList list = sessions();
    for (const QVariant &item : list) {
        const QVariantMap map = item.toMap();
        if (map.value(QStringLiteral("id")).toString() == activeId)
            return map;
    }
    return list.isEmpty() ? QVariantMap() : list.first().toMap();
}

QVariantMap Backend::activeRole() const {
    const QString roleId = activeSession().value(QStringLiteral("roleId")).toString();
    const QVariantList list = roles();
    for (const QVariant &item : list) {
        const QVariantMap map = item.toMap();
        if (map.value(QStringLiteral("id")).toString() == roleId)
            return map;
    }
    return list.isEmpty() ? QVariantMap() : list.first().toMap();
}

QVariantList Backend::conversation() const {
    return activeSession().value(QStringLiteral("messages")).toList();
}

QVariantList Backend::availableModels() const {
    const QString rt = activeRuntime();
    if (!rt.isEmpty() && rt != QStringLiteral("auto")) {
        const QVariantList rtList = runtimes().value(QStringLiteral("runtimes")).toList();
        for (const QVariant &item : rtList) {
            const QVariantMap map = item.toMap();
            if (map.value(QStringLiteral("id")).toString() == rt) {
                const QVariantList mods = map.value(QStringLiteral("models")).toList();
                if (!mods.isEmpty())
                    return mods;
            }
        }
    }
    const QVariantList all = runtimes().value(QStringLiteral("allModels")).toList();
    return !all.isEmpty() ? all : runtimes().value(QStringLiteral("models")).toList();
}

bool Backend::codexReady() const {
    return runtimes().value(QStringLiteral("codexReady")).toBool();
}

bool Backend::anyRuntimeReady() const {
    return runtimes().value(QStringLiteral("anyReady")).toBool() || codexReady();
}

QString Backend::activeRuntime() const {
    const QString sRt = activeSession().value(QStringLiteral("runtime")).toString();
    if (!sRt.isEmpty() && sRt != QStringLiteral("auto"))
        return sRt;
    const QString rRt = activeRole().value(QStringLiteral("runtime")).toString();
    if (!rRt.isEmpty() && rRt != QStringLiteral("auto"))
        return rRt;
    const QString defRt = runtimes().value(QStringLiteral("activeRuntime")).toString();
    return defRt.isEmpty() ? QStringLiteral("codex") : defRt;
}

QString Backend::activeModel() const {
    const QString sModel = activeSession().value(QStringLiteral("model")).toString();
    if (!sModel.isEmpty())
        return sModel;
    const QString rModel = activeRole().value(QStringLiteral("model")).toString();
    if (!rModel.isEmpty())
        return rModel;
    return runtimes().value(QStringLiteral("defaultModel")).toString();
}

QString Backend::activeEffort() const {
    const QString sEff = activeSession().value(QStringLiteral("reasoningEffort")).toString();
    if (!sEff.isEmpty())
        return sEff;
    return QStringLiteral("medium");
}

QString Backend::dataDir() const {
    const QString d = m_snapshot.value(QStringLiteral("dataDir")).toString();
    return d.isEmpty() ? resolvedDataDir() : d;
}

QString Backend::storageWarning() const {
    return m_snapshot.value(QStringLiteral("storageWarning")).toString();
}

QVariantMap Backend::connectors() const {
    return m_snapshot.value(QStringLiteral("connectors")).toMap();
}

QVariantList Backend::agentConversations() const {
    return m_snapshot.value(QStringLiteral("agentConversations")).toList();
}

QVariantMap Backend::knowledgeGraph() const {
    return m_snapshot.value(QStringLiteral("knowledgeGraph")).toMap();
}

QString Backend::conversationsDir() const {
    return m_snapshot.value(QStringLiteral("conversationsDir")).toString();
}

QVariantList Backend::todos() const {
    return m_snapshot.value(QStringLiteral("todos")).toList();
}

QVariantList Backend::habits() const {
    return m_snapshot.value(QStringLiteral("habits")).toList();
}

QVariantMap Backend::pomodoro() const {
    return m_snapshot.value(QStringLiteral("pomodoro")).toMap();
}

QVariantMap Backend::finance() const {
    return m_snapshot.value(QStringLiteral("finance")).toMap();
}

QVariantMap Backend::health() const {
    return m_snapshot.value(QStringLiteral("health")).toMap();
}

QVariantMap Backend::backups() const {
    return m_snapshot.value(QStringLiteral("backups")).toMap();
}

QVariantList Backend::dashboardWidgets() const {
    return m_snapshot.value(QStringLiteral("dashboardWidgets")).toList();
}

QString Backend::activeEcosystem() const {
    const QString eco = connectors().value(QStringLiteral("ecosystem")).toString();
    return eco.isEmpty() ? QStringLiteral("omarchy") : eco;
}

void Backend::setComposerFocused(bool focused) {
    if (m_composerFocused == focused)
        return;
    m_composerFocused = focused;
    emit composerFocusedChanged();
}

void Backend::setRequestTimeoutMs(int ms) {
    m_requestTimeoutMs = qBound(500, ms, 600000);
}

void Backend::refreshSnapshot() {
    const QString script = coreScriptPath();
    if (script.isEmpty() || m_snapshotProc.state() != QProcess::NotRunning)
        return;
    m_snapshotProc.setProperty("mareaSnapshotEpoch", QVariant::fromValue(m_snapshotEpoch));
    m_snapshotProc.start(QStringLiteral("python3"), {script, QStringLiteral("snapshot")});
}

void Backend::refreshReminders() {
    if (m_reminderProc.state() != QProcess::NotRunning)
        return;
    const QString bin = qEnvironmentVariable("MAREA_REMINDER_BIN", QStringLiteral("omarchy-reminder"));
    m_reminderProc.start(bin, {QStringLiteral("show"), QStringLiteral("--json")});
}

void Backend::selectSection(const QString &section) {
    if (m_currentSection == section)
        return;
    m_currentSection = section;
    emit currentSectionChanged();
}

void Backend::notify(const QString &message) {
    if (m_notice == message)
        return;
    m_notice = message;
    emit noticeChanged();
}

void Backend::setError(const QString &err) {
    if (m_errorText == err)
        return;
    m_errorText = err;
    emit errorTextChanged();
}

void Backend::clearError() {
    setError(QString());
}

void Backend::enqueueMutation(const QVariantMap &payload) {
    m_mutationQueue.enqueue(payload);
    startNextMutation();
}

void Backend::startNextMutation() {
    if (m_mutating || m_mutationQueue.isEmpty())
        return;
    const QString script = coreScriptPath();
    if (script.isEmpty()) {
        m_mutationQueue.clear();
        setError(tr("No se encontró marea_core.py."));
        return;
    }
    const QVariantMap payload = m_mutationQueue.dequeue();
    m_watchDebounce.stop();
    m_turnKillTimer.stop();
    ++m_snapshotEpoch;
    m_mutating = true;
    emit busyChanged();
    m_mutateProc.start(QStringLiteral("python3"), {script, QStringLiteral("mutate"), QStringLiteral("--stdin-json")});
    const QByteArray bytes = QJsonDocument::fromVariant(payload).toJson(QJsonDocument::Compact) + "\n";
    m_mutateProc.write(bytes);
    m_mutateProc.closeWriteChannel();
}

void Backend::clearStreamingState() {
    if (!m_streamingText.isEmpty() || !m_streamingRoleName.isEmpty()) {
        m_streamingText.clear();
        m_streamingRoleName.clear();
        emit streamingTextChanged();
    }
}

void Backend::processTurnStdout(const QByteArray &chunk, bool flushRemaining) {
    if (!chunk.isEmpty())
        m_turnStdoutBuffer.append(chunk);

    while (true) {
        const int nl = m_turnStdoutBuffer.indexOf('\n');
        if (nl < 0 && !flushRemaining)
            break;
        if (nl < 0 && m_turnStdoutBuffer.isEmpty())
            break;
        const QByteArray rawLine = (nl >= 0 ? m_turnStdoutBuffer.left(nl) : m_turnStdoutBuffer).trimmed();
        if (nl >= 0)
            m_turnStdoutBuffer.remove(0, nl + 1);
        else
            m_turnStdoutBuffer.clear();
        if (rawLine.isEmpty())
            continue;
        const QJsonDocument doc = QJsonDocument::fromJson(rawLine);
        if (!doc.isObject())
            continue;
        const QJsonObject ev = doc.object();
        const QString type = ev.value(QStringLiteral("type")).toString();
        if (type == QStringLiteral("delta")) {
            const QString delta = ev.value(QStringLiteral("text")).toString();
            const QString rName = ev.value(QStringLiteral("roleName")).toString();
            bool changed = false;
            if (!rName.isEmpty() && m_streamingRoleName != rName) {
                m_streamingRoleName = rName;
                changed = true;
            }
            if (!delta.isEmpty()) {
                m_streamingText += delta;
                changed = true;
            }
            if (changed)
                emit streamingTextChanged();
        } else if (type == QStringLiteral("status") || type == QStringLiteral("room_step")) {
            notify(ev.value(QStringLiteral("message")).toString());
            if (type == QStringLiteral("room_step")) {
                const QString rName = ev.value(QStringLiteral("roleName")).toString();
                if (!m_streamingText.isEmpty() || m_streamingRoleName != rName) {
                    m_streamingText.clear();
                    m_streamingRoleName = rName;
                    emit streamingTextChanged();
                }
                const QString rid = ev.value(QStringLiteral("roleId")).toString();
                for (QVariant &entry : m_roomLiveSteps) {
                    QVariantMap map = entry.toMap();
                    if (map.value(QStringLiteral("roleId")).toString() == rid) {
                        map.insert(QStringLiteral("state"), QStringLiteral("running"));
                        entry = map;
                    }
                }
                emit roomLiveStepsChanged();
            }
        } else if (type == QStringLiteral("room_start")) {
            m_watchDebounce.stop();
    m_turnKillTimer.stop();
    ++m_snapshotEpoch;
    clearStreamingState();
            QVariantList steps;
            for (const QJsonValue &val : ev.value(QStringLiteral("roles")).toArray()) {
                const QJsonObject obj = val.toObject();
                steps.append(QVariantMap{
                    {QStringLiteral("roleId"), obj.value(QStringLiteral("id")).toString()},
                    {QStringLiteral("roleName"), obj.value(QStringLiteral("name")).toString()},
                    {QStringLiteral("glyph"), obj.value(QStringLiteral("glyph")).toString()},
                    {QStringLiteral("state"), QStringLiteral("pending")},
                });
            }
            m_roomLiveSteps = steps;
            emit roomLiveStepsChanged();
        } else if (type == QStringLiteral("room_contribution")) {
            const QString rid = ev.value(QStringLiteral("contribution")).toObject().value(QStringLiteral("roleId")).toString();
            for (QVariant &entry : m_roomLiveSteps) {
                QVariantMap map = entry.toMap();
                if (map.value(QStringLiteral("roleId")).toString() == rid) {
                    map.insert(QStringLiteral("state"), QStringLiteral("done"));
                    entry = map;
                }
            }
            emit roomLiveStepsChanged();
        } else if (type == QStringLiteral("done")) {
            m_sawDoneEvent = true;
            m_watchDebounce.stop();
    m_turnKillTimer.stop();
    ++m_snapshotEpoch;
    clearStreamingState();
            m_lastDraft.clear();
            m_draftRestore.clear();
            m_roomLiveSteps.clear();
            emit roomLiveStepsChanged();
            emit draftRestoreChanged();
            if (ev.value(QStringLiteral("snapshot")).isObject())
                applySnapshot(ev.value(QStringLiteral("snapshot")).toObject().toVariantMap());
            setError(QString());
            notify(tr("Respuesta recibida."));
        } else if (type == QStringLiteral("cancelled")) {
            m_watchDebounce.stop();
    m_turnKillTimer.stop();
    ++m_snapshotEpoch;
    clearStreamingState();
            m_streamError = ev.value(QStringLiteral("message")).toString();
            m_streamErrorCode = QStringLiteral("cancelled");
            if (ev.value(QStringLiteral("snapshot")).isObject())
                applySnapshot(ev.value(QStringLiteral("snapshot")).toObject().toVariantMap());
        } else if (type == QStringLiteral("error")) {
            m_watchDebounce.stop();
    m_turnKillTimer.stop();
    ++m_snapshotEpoch;
    clearStreamingState();
            m_streamError = ev.value(QStringLiteral("message")).toString();
            m_streamErrorCode = ev.value(QStringLiteral("code")).toString();
            if (ev.value(QStringLiteral("snapshot")).isObject())
                applySnapshot(ev.value(QStringLiteral("snapshot")).toObject().toVariantMap());
        }
    }
}

bool Backend::startTurnCommand(const QStringList &args, const QByteArray &stdinBytes, const QString &draft,
                               const QString &statusMsg) {
    if (m_working)
        return false;
    const QString script = coreScriptPath();
    if (script.isEmpty()) {
        setError(tr("No se encontró marea_core.py."));
        return false;
    }

    m_watchDebounce.stop();
    m_turnKillTimer.stop();
    ++m_snapshotEpoch;
    clearStreamingState();
    m_lastDraft = draft;
    m_draftRestore.clear();
    m_roomLiveSteps.clear();
    emit roomLiveStepsChanged();
    emit draftRestoreChanged();
    setError(QString());
    m_turnStdoutBuffer.clear();
    m_turnTimedOut = false;
    m_turnCancelled = false;
    m_sawDoneEvent = false;
    m_streamError.clear();
    m_streamErrorCode.clear();
    m_lastTurnOutcome.clear();
    m_working = true;
    emit workingChanged();
    notify(statusMsg);

    QStringList fullArgs{script};
    fullArgs.append(args);
    m_turnProc.start(QStringLiteral("python3"), fullArgs);
    if (!stdinBytes.isEmpty())
        m_turnProc.write(stdinBytes);
    m_turnProc.closeWriteChannel();
    m_turnTimeout.start(m_requestTimeoutMs);
    return true;
}

void Backend::sendMessage(const QString &message) {
    const QString trimmed = message.trimmed().left(4000);
    if (trimmed.isEmpty() || m_working)
        return;

    const QVariantMap req{
        {QStringLiteral("sessionId"), activeSession().value(QStringLiteral("id")).toString()},
        {QStringLiteral("prompt"), trimmed},
        {QStringLiteral("runtime"), activeRuntime()},
        {QStringLiteral("model"), activeModel()},
        {QStringLiteral("reasoningEffort"), activeEffort()},
        {QStringLiteral("timeoutSec"), qMax(1, m_requestTimeoutMs / 1000)},
    };
    const QByteArray stdinBytes = QJsonDocument::fromVariant(req).toJson(QJsonDocument::Compact) + "\n";
    startTurnCommand({QStringLiteral("run-turn"), QStringLiteral("--stdin-json")},
                     stdinBytes, trimmed, tr("Consultando %1…").arg(activeRuntime().toUpper()));
}

void Backend::sendRoom(const QString &message, const QVariantList &roleIds) {
    const QString trimmed = message.trimmed().left(4000);
    if (trimmed.isEmpty() || m_working)
        return;

    const QVariantMap req{
        {QStringLiteral("sessionId"), activeSession().value(QStringLiteral("id")).toString()},
        {QStringLiteral("prompt"), trimmed},
        {QStringLiteral("roleIds"), roleIds},
        {QStringLiteral("mode"), QStringLiteral("sequential")},
        {QStringLiteral("runtime"), activeRuntime()},
        {QStringLiteral("model"), activeModel()},
        {QStringLiteral("reasoningEffort"), activeEffort()},
        {QStringLiteral("timeoutSec"), qMax(5, m_requestTimeoutMs / 1000)},
    };
    const QByteArray stdinBytes = QJsonDocument::fromVariant(req).toJson(QJsonDocument::Compact) + "\n";
    startTurnCommand({QStringLiteral("run-room"), QStringLiteral("--stdin-json")},
                     stdinBytes, trimmed, tr("Iniciando sala colaborativa…"));
}

void Backend::sendOrchestration(const QString &message, const QVariantList &roleIds) {
    const QString trimmed = message.trimmed().left(4000);
    if (trimmed.isEmpty() || m_working)
        return;

    const QVariantMap req{
        {QStringLiteral("sessionId"), activeSession().value(QStringLiteral("id")).toString()},
        {QStringLiteral("prompt"), trimmed},
        {QStringLiteral("roleIds"), roleIds},
        {QStringLiteral("mode"), QStringLiteral("orchestrate")},
        {QStringLiteral("runtime"), activeRuntime()},
        {QStringLiteral("model"), activeModel()},
        {QStringLiteral("reasoningEffort"), activeEffort()},
        {QStringLiteral("timeoutSec"), qMax(10, m_requestTimeoutMs / 1000)},
    };
    const QByteArray stdinBytes = QJsonDocument::fromVariant(req).toJson(QJsonDocument::Compact) + "\n";
    startTurnCommand({QStringLiteral("run-room"), QStringLiteral("--stdin-json")},
                     stdinBytes, trimmed, tr("Kurove orquestando subagentes en paralelo…"));
}

void Backend::runRoutine(const QString &routineId) {
    const QString cleanId = routineId.trimmed();
    if (cleanId.isEmpty() || m_working)
        return;
    startTurnCommand({QStringLiteral("run-routine"), QStringLiteral("--routine-id"), cleanId},
                     QByteArray(), QString(), tr("Ejecutando rutina…"));
}

void Backend::cancelTurn() {
    if (!m_working || m_turnProc.state() == QProcess::NotRunning)
        return;
    m_watchDebounce.stop();
    m_turnKillTimer.stop();
    ++m_snapshotEpoch;
    clearStreamingState();
    m_turnCancelled = true;
    m_turnTimedOut = false;
    m_turnTimeout.stop();
    m_turnProc.terminate();
    m_turnKillTimer.start();
}

void Backend::selectSession(const QString &sessionId) {
    enqueueMutation({{QStringLiteral("op"), QStringLiteral("select_session")},
                     {QStringLiteral("sessionId"), sessionId}});
}

void Backend::createSession(const QString &name, const QString &roleId) {
    enqueueMutation({{QStringLiteral("op"), QStringLiteral("create_session")},
                     {QStringLiteral("name"), name},
                     {QStringLiteral("roleId"), roleId.isEmpty() ? activeRole().value(QStringLiteral("id")).toString() : roleId}});
}

void Backend::renameSession(const QString &sessionId, const QString &name) {
    enqueueMutation({{QStringLiteral("op"), QStringLiteral("update_session")},
                     {QStringLiteral("sessionId"), sessionId},
                     {QStringLiteral("name"), name}});
}

void Backend::deleteSession(const QString &sessionId) {
    enqueueMutation({{QStringLiteral("op"), QStringLiteral("delete_session")},
                     {QStringLiteral("sessionId"), sessionId}});
}

void Backend::clearSession(const QString &sessionId) {
    enqueueMutation({{QStringLiteral("op"), QStringLiteral("clear_session")},
                     {QStringLiteral("sessionId"), sessionId.isEmpty() ? activeSession().value(QStringLiteral("id")).toString() : sessionId}});
}

void Backend::setSessionRole(const QString &roleId) {
    enqueueMutation({{QStringLiteral("op"), QStringLiteral("update_session")},
                     {QStringLiteral("sessionId"), activeSession().value(QStringLiteral("id")).toString()},
                     {QStringLiteral("roleId"), roleId}});
}

void Backend::setSessionRuntime(const QString &runtimeId) {
    enqueueMutation({{QStringLiteral("op"), QStringLiteral("update_session")},
                     {QStringLiteral("sessionId"), activeSession().value(QStringLiteral("id")).toString()},
                     {QStringLiteral("runtime"), runtimeId}});
}

void Backend::setDefaultRuntime(const QString &runtimeId) {
    enqueueMutation({{QStringLiteral("op"), QStringLiteral("set_runtime_config")},
                     {QStringLiteral("sessionId"), activeSession().value(QStringLiteral("id")).toString()},
                     {QStringLiteral("defaultRuntime"), runtimeId}});
}

void Backend::setRuntimeAuthorized(const QString &runtimeId, bool authorized) {
    enqueueMutation({{QStringLiteral("op"), QStringLiteral("set_runtime_config")},
                     {QStringLiteral("runtimeId"), runtimeId},
                     {QStringLiteral("authorized"), authorized}});
}

void Backend::setSessionModel(const QString &modelId) {
    enqueueMutation({{QStringLiteral("op"), QStringLiteral("update_session")},
                     {QStringLiteral("sessionId"), activeSession().value(QStringLiteral("id")).toString()},
                     {QStringLiteral("model"), modelId}});
}

void Backend::setSessionEffort(const QString &effort) {
    enqueueMutation({{QStringLiteral("op"), QStringLiteral("update_session")},
                     {QStringLiteral("sessionId"), activeSession().value(QStringLiteral("id")).toString()},
                     {QStringLiteral("reasoningEffort"), effort}});
}

void Backend::cycleModel() {
    const QVariantList list = availableModels();
    if (list.isEmpty())
        return;
    const QString cur = activeModel();
    int idx = -1;
    for (int i = 0; i < list.size(); ++i) {
        if (list[i].toMap().value(QStringLiteral("id")).toString() == cur) {
            idx = i;
            break;
        }
    }
    const QString next = list[(idx + 1) % list.size()].toMap().value(QStringLiteral("id")).toString();
    setSessionModel(next);
}

void Backend::cycleEffort() {
    static const QStringList order{QStringLiteral("low"), QStringLiteral("medium"), QStringLiteral("high")};
    const int idx = order.indexOf(activeEffort());
    setSessionEffort(order[(idx + 1) % order.size()]);
}

void Backend::saveRole(const QString &id, const QString &name, const QString &title,
                       const QString &instructions, const QString &runtime) {
    QVariantMap req{{QStringLiteral("op"), QStringLiteral("save_role")},
                    {QStringLiteral("id"), id},
                    {QStringLiteral("name"), name},
                    {QStringLiteral("title"), title},
                    {QStringLiteral("instructions"), instructions}};
    if (!runtime.isEmpty())
        req.insert(QStringLiteral("runtime"), runtime);
    enqueueMutation(req);
}

void Backend::restoreStarterRoles() {
    enqueueMutation({{QStringLiteral("op"), QStringLiteral("restore_starter_roles")}});
}

void Backend::deleteRole(const QString &roleId) {
    enqueueMutation({{QStringLiteral("op"), QStringLiteral("delete_role")},
                     {QStringLiteral("roleId"), roleId}});
}

void Backend::addSource(const QString &path) {
    enqueueMutation({{QStringLiteral("op"), QStringLiteral("add_source")},
                     {QStringLiteral("path"), path},
                     {QStringLiteral("sessionId"), activeSession().value(QStringLiteral("id")).toString()}});
}

void Backend::toggleSource(const QString &sourceId) {
    enqueueMutation({{QStringLiteral("op"), QStringLiteral("toggle_source")},
                     {QStringLiteral("sourceId"), sourceId},
                     {QStringLiteral("sessionId"), activeSession().value(QStringLiteral("id")).toString()}});
}

void Backend::removeSource(const QString &sourceId) {
    enqueueMutation({{QStringLiteral("op"), QStringLiteral("remove_source")},
                     {QStringLiteral("sourceId"), sourceId}});
}

bool Backend::hasSourceAttached(const QString &sourceId) const {
    const QVariantList attached = activeSession().value(QStringLiteral("attachedSourceIds")).toList();
    return attached.contains(sourceId);
}

void Backend::listDir(const QString &path) {
    const QString script = coreScriptPath();
    if (script.isEmpty() || m_dirProc.state() != QProcess::NotRunning)
        return;
    m_dirProc.start(QStringLiteral("python3"), {script, QStringLiteral("list-dir"), QStringLiteral("--path"), path});
}

void Backend::toggleCanvasItem(const QString &messageId, int index) {
    enqueueMutation({{QStringLiteral("op"), QStringLiteral("toggle_canvas_item")},
                     {QStringLiteral("sessionId"), activeSession().value(QStringLiteral("id")).toString()},
                     {QStringLiteral("messageId"), messageId},
                     {QStringLiteral("index"), index}});
}

void Backend::saveNoteDirect(const QString &filename, const QString &content) {
    enqueueMutation({{QStringLiteral("op"), QStringLiteral("save_note_direct")},
                     {QStringLiteral("filename"), filename},
                     {QStringLiteral("content"), content}});
}

void Backend::deleteNote(const QString &filename) {
    enqueueMutation({{QStringLiteral("op"), QStringLiteral("delete_note")},
                     {QStringLiteral("filename"), filename}});
}

void Backend::addTrayFile(const QString &path) {
    enqueueMutation({{QStringLiteral("op"), QStringLiteral("add_tray_file")},
                     {QStringLiteral("path"), path}});
}

void Backend::addTraySnippet(const QString &text) {
    enqueueMutation({{QStringLiteral("op"), QStringLiteral("add_tray_snippet")},
                     {QStringLiteral("text"), text}});
}

void Backend::removeTrayItem(const QString &trayId) {
    enqueueMutation({{QStringLiteral("op"), QStringLiteral("remove_tray_item")},
                     {QStringLiteral("trayId"), trayId}});
}

void Backend::clearTray() {
    enqueueMutation({{QStringLiteral("op"), QStringLiteral("clear_tray")}});
}

void Backend::pasteTrayFromClipboard() {
    if (const QClipboard *cb = QGuiApplication::clipboard()) {
        const QString text = cb->text();
        if (!text.trimmed().isEmpty()) {
            addTraySnippet(text);
            return;
        }
    }
    const QString wlPaste = QStandardPaths::findExecutable(QStringLiteral("wl-paste"));
    if (wlPaste.isEmpty()) {
        notify(tr("El portapapeles no tiene texto disponible."));
        return;
    }
    auto *proc = new QProcess(this);
    auto finish = [this, proc](bool ok, const QString &text) {
        if (proc->property("mareaHandled").toBool())
            return;
        proc->setProperty("mareaHandled", true);
        proc->disconnect(this);
        proc->deleteLater();
        if (ok && !text.trimmed().isEmpty())
            addTraySnippet(text);
        else
            notify(tr("El portapapeles no tiene texto disponible."));
    };
    connect(proc, &QProcess::errorOccurred, this, [finish](QProcess::ProcessError) {
        finish(false, {});
    });
    connect(proc, &QProcess::finished, this, [proc, finish](int code, QProcess::ExitStatus status) {
        finish(code == 0 && status == QProcess::NormalExit, QString::fromUtf8(proc->readAllStandardOutput()));
    });
    proc->start(wlPaste, {QStringLiteral("--no-newline")});
}

void Backend::copyToClipboard(const QString &text) {
    if (text.isEmpty())
        return;
    if (QClipboard *cb = QGuiApplication::clipboard()) {
        cb->setText(text);
        notify(tr("Copiado al portapapeles."));
        return;
    }
    const QString wlCopy = QStandardPaths::findExecutable(QStringLiteral("wl-copy"));
    if (wlCopy.isEmpty()) {
        setError(tr("No se pudo copiar al portapapeles."));
        return;
    }
    auto *proc = new QProcess(this);
    connect(proc, &QProcess::finished, this, [this, proc](int code, QProcess::ExitStatus status) {
        proc->deleteLater();
        if (code == 0 && status == QProcess::NormalExit)
            notify(tr("Copiado al portapapeles."));
        else
            setError(tr("No se pudo copiar al portapapeles."));
    });
    connect(proc, &QProcess::errorOccurred, this, [this, proc](QProcess::ProcessError) {
        proc->deleteLater();
        setError(tr("No se pudo copiar al portapapeles."));
    });
    proc->start(wlCopy, {});
    proc->write(text.toUtf8());
    proc->closeWriteChannel();
}

void Backend::runSearch(const QString &query) {
    const QString trimmed = query.trimmed();
    ++m_searchSeq;
    if (m_searchProc.state() != QProcess::NotRunning) {
        m_searchProc.kill();
        m_searchProc.waitForFinished(200);
    }
    if (trimmed.isEmpty()) {
        if (!m_searchResults.isEmpty()) {
            m_searchResults.clear();
            emit searchResultsChanged();
        }
        if (m_searchWorking) {
            m_searchWorking = false;
            emit searchWorkingChanged();
        }
        return;
    }
    const QString script = coreScriptPath();
    if (script.isEmpty()) {
        if (!m_searchResults.isEmpty()) {
            m_searchResults.clear();
            emit searchResultsChanged();
        }
        if (m_searchWorking) {
            m_searchWorking = false;
            emit searchWorkingChanged();
        }
        return;
    }
    const quint64 seq = m_searchSeq;
    m_searchProc.setProperty("mareaSearchSeq", QVariant::fromValue(seq));
    if (!m_searchWorking) {
        m_searchWorking = true;
        emit searchWorkingChanged();
    }
    m_searchProc.start(QStringLiteral("python3"), {script, QStringLiteral("search"), QStringLiteral("--stdin-json")});
    const QVariantMap req{
        {QStringLiteral("query"), trimmed},
        {QStringLiteral("limit"), 30},
    };
    m_searchProc.write(QJsonDocument::fromVariant(req).toJson(QJsonDocument::Compact) + "\n");
    m_searchProc.closeWriteChannel();
}

void Backend::clearSearch() {
    ++m_searchSeq;
    if (m_searchProc.state() != QProcess::NotRunning) {
        m_searchProc.kill();
        m_searchProc.waitForFinished(200);
    }
    if (!m_searchResults.isEmpty()) {
        m_searchResults.clear();
        emit searchResultsChanged();
    }
    if (m_searchWorking) {
        m_searchWorking = false;
        emit searchWorkingChanged();
    }
}

void Backend::saveRoutine(const QString &id, const QString &name, const QString &prompt,
                          const QString &roleId, const QString &scheduleKind, const QString &scheduleValue,
                          const QString &model, const QVariantList &sourceIds) {
    enqueueMutation({{QStringLiteral("op"), QStringLiteral("save_routine")},
                     {QStringLiteral("id"), id},
                     {QStringLiteral("name"), name},
                     {QStringLiteral("prompt"), prompt},
                     {QStringLiteral("roleId"), roleId},
                     {QStringLiteral("scheduleKind"), scheduleKind},
                     {QStringLiteral("scheduleValue"), scheduleValue},
                     {QStringLiteral("model"), model},
                     {QStringLiteral("sourceIds"), sourceIds}});
}

void Backend::toggleRoutineSchedule(const QString &routineId, bool enabled) {
    enqueueMutation({{QStringLiteral("op"), QStringLiteral("toggle_routine_schedule")},
                     {QStringLiteral("routineId"), routineId},
                     {QStringLiteral("enabled"), enabled}});
}

void Backend::deleteRoutine(const QString &routineId) {
    enqueueMutation({{QStringLiteral("op"), QStringLiteral("delete_routine")},
                     {QStringLiteral("routineId"), routineId}});
}

void Backend::approve(const QString &approvalId) {
    QString targetId = approvalId;
    if (targetId.isEmpty()) {
        for (const QVariant &item : approvals()) {
            const QVariantMap map = item.toMap();
            if (map.value(QStringLiteral("status")).toString() == QStringLiteral("pending")) {
                targetId = map.value(QStringLiteral("id")).toString();
                break;
            }
        }
    }
    if (targetId.isEmpty())
        return;
    enqueueMutation({{QStringLiteral("op"), QStringLiteral("resolve_approval")},
                     {QStringLiteral("approvalId"), targetId},
                     {QStringLiteral("decision"), QStringLiteral("approve")}});
}

void Backend::dismissApproval(const QString &approvalId) {
    QString targetId = approvalId;
    if (targetId.isEmpty()) {
        for (const QVariant &item : approvals()) {
            const QVariantMap map = item.toMap();
            if (map.value(QStringLiteral("status")).toString() == QStringLiteral("pending")) {
                targetId = map.value(QStringLiteral("id")).toString();
                break;
            }
        }
    }
    if (targetId.isEmpty())
        return;
    enqueueMutation({{QStringLiteral("op"), QStringLiteral("resolve_approval")},
                     {QStringLiteral("approvalId"), targetId},
                     {QStringLiteral("decision"), QStringLiteral("reject")}});
}

void Backend::clearResolvedApprovals() {
    enqueueMutation({{QStringLiteral("op"), QStringLiteral("clear_resolved_approvals")}});
}

void Backend::wipeAll() {
    enqueueMutation({{QStringLiteral("op"), QStringLiteral("wipe_all")}});
}

void Backend::createReminder(int minutes, const QString &message) {
    const QString trimmed = message.trimmed();
    if (minutes < 1 || minutes > 10080 || trimmed.isEmpty())
        return;
    const QString bin = qEnvironmentVariable("MAREA_REMINDER_BIN", QStringLiteral("omarchy-reminder"));
    auto *proc = new QProcess(this);
    connect(proc, &QProcess::finished, this, [this, proc](int code, QProcess::ExitStatus status) {
        proc->deleteLater();
        if (code == 0 && status == QProcess::NormalExit) {
            notify(tr("Recordatorio programado."));
            refreshReminders();
        } else {
            setError(tr("No se pudo programar el recordatorio."));
        }
    });
    proc->start(bin, {QString::number(minutes), trimmed});
}

bool Backend::hasConversationAttached(const QString &convId) const {
    const QVariantList refs = activeSession().value(QStringLiteral("attachedConversationRefs")).toList();
    for (const QVariant &item : refs) {
        if (item.toMap().value(QStringLiteral("id")).toString() == convId)
            return true;
    }
    return false;
}

void Backend::attachConversation(const QString &convId, const QString &origin, const QString &title,
                                 const QString &path) {
    enqueueMutation({{QStringLiteral("op"), QStringLiteral("attach_conversation")},
                     {QStringLiteral("sessionId"), activeSession().value(QStringLiteral("id")).toString()},
                     {QStringLiteral("conversationId"), convId},
                     {QStringLiteral("origin"), origin},
                     {QStringLiteral("title"), title},
                     {QStringLiteral("path"), path}});
}

void Backend::detachConversation(const QString &convId) {
    enqueueMutation({{QStringLiteral("op"), QStringLiteral("detach_conversation")},
                     {QStringLiteral("sessionId"), activeSession().value(QStringLiteral("id")).toString()},
                     {QStringLiteral("conversationId"), convId}});
}

void Backend::setEcosystem(const QString &ecosystem) {
    enqueueMutation({{QStringLiteral("op"), QStringLiteral("set_ecosystem")},
                     {QStringLiteral("ecosystem"), ecosystem}});
}

void Backend::setCodexContextIndexing(bool enabled) {
    enqueueMutation({{QStringLiteral("op"), QStringLiteral("set_codex_context_indexing")},
                     {QStringLiteral("enabled"), enabled}});
}

void Backend::configureCalendar(bool enabled, const QString &localIcsPaths, const QString &caldavUrl,
                                const QString &username, const QString &password) {
    QVariantList paths;
    for (const QString &part : localIcsPaths.split(QLatin1Char('\n'), Qt::SkipEmptyParts)) {
        const QString clean = part.trimmed();
        if (!clean.isEmpty())
            paths.append(clean);
    }
    enqueueMutation({{QStringLiteral("op"), QStringLiteral("configure_calendar")},
                     {QStringLiteral("enabled"), enabled},
                     {QStringLiteral("localIcsPaths"), paths},
                     {QStringLiteral("caldavUrl"), caldavUrl.trimmed()},
                     {QStringLiteral("username"), username.trimmed()},
                     {QStringLiteral("password"), password}});
}

void Backend::syncCalendar() {
    enqueueMutation({{QStringLiteral("op"), QStringLiteral("sync_calendar")}});
}

void Backend::configureContacts(bool enabled, const QString &localVcfPaths, const QString &carddavUrl,
                                const QString &username, const QString &password) {
    QVariantList paths;
    for (const QString &part : localVcfPaths.split(QLatin1Char('\n'), Qt::SkipEmptyParts)) {
        const QString clean = part.trimmed();
        if (!clean.isEmpty())
            paths.append(clean);
    }
    enqueueMutation({{QStringLiteral("op"), QStringLiteral("configure_contacts")},
                     {QStringLiteral("enabled"), enabled},
                     {QStringLiteral("localVcfPaths"), paths},
                     {QStringLiteral("carddavUrl"), carddavUrl.trimmed()},
                     {QStringLiteral("username"), username.trimmed()},
                     {QStringLiteral("password"), password}});
}

void Backend::syncContacts() {
    enqueueMutation({{QStringLiteral("op"), QStringLiteral("sync_contacts")}});
}

void Backend::configurePhotos(bool enabled, const QString &foldersText) {
    QVariantList folders;
    for (const QString &part : foldersText.split(QLatin1Char('\n'), Qt::SkipEmptyParts)) {
        const QString clean = part.trimmed();
        if (!clean.isEmpty())
            folders.append(clean);
    }
    enqueueMutation({{QStringLiteral("op"), QStringLiteral("configure_photos")},
                     {QStringLiteral("enabled"), enabled},
                     {QStringLiteral("folders"), folders}});
}

void Backend::addTodoItem(const QString &text, const QString &priority) {
    enqueueMutation({{QStringLiteral("op"), QStringLiteral("add_todo")},
                     {QStringLiteral("text"), text.trimmed()},
                     {QStringLiteral("priority"), priority}});
}

void Backend::addTodoForDate(const QString &text, const QString &dueDate, const QString &priority) {
    enqueueMutation({{QStringLiteral("op"), QStringLiteral("add_todo")},
                     {QStringLiteral("text"), text.trimmed()},
                     {QStringLiteral("dueDate"), dueDate.trimmed()},
                     {QStringLiteral("priority"), priority}});
}

void Backend::setTodoDueDate(const QString &todoId, const QString &dueDate) {
    enqueueMutation({{QStringLiteral("op"), QStringLiteral("set_todo_due_date")},
                     {QStringLiteral("todoId"), todoId},
                     {QStringLiteral("dueDate"), dueDate.trimmed()}});
}

void Backend::toggleTodoItem(const QString &todoId) {
    enqueueMutation({{QStringLiteral("op"), QStringLiteral("toggle_todo")},
                     {QStringLiteral("todoId"), todoId}});
}

void Backend::deleteTodoItem(const QString &todoId) {
    enqueueMutation({{QStringLiteral("op"), QStringLiteral("delete_todo")},
                     {QStringLiteral("todoId"), todoId}});
}

void Backend::removeTrayBatch(const QVariantList &trayIds) {
    enqueueMutation({{QStringLiteral("op"), QStringLiteral("remove_tray_batch")},
                     {QStringLiteral("trayIds"), trayIds}});
}

void Backend::setDashboardWidgets(const QVariantList &widgets) {
    enqueueMutation({{QStringLiteral("op"), QStringLiteral("set_dashboard_widgets")},
                     {QStringLiteral("widgets"), widgets}});
}

void Backend::resetDashboardWidgets() {
    enqueueMutation({{QStringLiteral("op"), QStringLiteral("set_dashboard_widgets")},
                     {QStringLiteral("reset"), true}});
}

void Backend::addCalendarEvent(const QString &title, const QString &dateIso, const QString &timeHhmm,
                               int durationMin, const QString &location) {
    enqueueMutation({{QStringLiteral("op"), QStringLiteral("add_calendar_event")},
                     {QStringLiteral("title"), title.trimmed()},
                     {QStringLiteral("date"), dateIso.trimmed()},
                     {QStringLiteral("time"), timeHhmm.trimmed()},
                     {QStringLiteral("durationMin"), durationMin},
                     {QStringLiteral("location"), location.trimmed()}});
}

void Backend::moveCalendarEvent(const QString &eventId, const QString &newDateIso, const QString &newTimeHhmm) {
    enqueueMutation({{QStringLiteral("op"), QStringLiteral("move_calendar_event")},
                     {QStringLiteral("eventId"), eventId},
                     {QStringLiteral("date"), newDateIso.trimmed()},
                     {QStringLiteral("time"), newTimeHhmm.trimmed()}});
}

void Backend::deleteCalendarEvent(const QString &eventId) {
    enqueueMutation({{QStringLiteral("op"), QStringLiteral("delete_calendar_event")},
                     {QStringLiteral("eventId"), eventId}});
}

void Backend::openLocalPath(const QString &path) {
    const QString clean = path.trimmed();
    if (!clean.isEmpty())
        QDesktopServices::openUrl(QUrl::fromLocalFile(clean));
}

void Backend::addTodoWithPillar(const QString &text, const QString &dueDate, const QString &pillar, const QString &priority) {
    enqueueMutation({{QStringLiteral("op"), QStringLiteral("add_todo")},
                     {QStringLiteral("text"), text.trimmed()},
                     {QStringLiteral("dueDate"), dueDate.trimmed()},
                     {QStringLiteral("pillar"), pillar.trimmed()},
                     {QStringLiteral("priority"), priority.trimmed()}});
}

void Backend::addHabit(const QString &name, const QString &pillar, const QString &color) {
    enqueueMutation({{QStringLiteral("op"), QStringLiteral("add_habit")},
                     {QStringLiteral("name"), name.trimmed()},
                     {QStringLiteral("pillar"), pillar.trimmed()},
                     {QStringLiteral("color"), color.trimmed()}});
}

void Backend::toggleHabitDay(const QString &habitId, const QString &dateIso) {
    enqueueMutation({{QStringLiteral("op"), QStringLiteral("toggle_habit_day")},
                     {QStringLiteral("habitId"), habitId},
                     {QStringLiteral("date"), dateIso.trimmed()}});
}

void Backend::deleteHabit(const QString &habitId) {
    enqueueMutation({{QStringLiteral("op"), QStringLiteral("delete_habit")},
                     {QStringLiteral("habitId"), habitId}});
}

void Backend::logPomodoro(int minutes, const QString &label) {
    enqueueMutation({{QStringLiteral("op"), QStringLiteral("log_pomodoro")},
                     {QStringLiteral("minutes"), minutes},
                     {QStringLiteral("label"), label.trimmed()}});
}

void Backend::addFinanceEntry(const QString &kind, const QString &title, double amount, const QString &category, const QString &dateIso) {
    enqueueMutation({{QStringLiteral("op"), QStringLiteral("add_finance_entry")},
                     {QStringLiteral("kind"), kind.trimmed()},
                     {QStringLiteral("title"), title.trimmed()},
                     {QStringLiteral("amount"), amount},
                     {QStringLiteral("category"), category.trimmed()},
                     {QStringLiteral("date"), dateIso.trimmed()}});
}

void Backend::deleteFinanceEntry(const QString &entryId) {
    enqueueMutation({{QStringLiteral("op"), QStringLiteral("delete_finance_entry")},
                     {QStringLiteral("entryId"), entryId}});
}

void Backend::upsertFinanceAsset(const QString &symbol, const QString &name, double amount, double unitPrice) {
    enqueueMutation({{QStringLiteral("op"), QStringLiteral("upsert_finance_asset")},
                     {QStringLiteral("symbol"), symbol.trimmed()},
                     {QStringLiteral("name"), name.trimmed()},
                     {QStringLiteral("amount"), amount},
                     {QStringLiteral("unitPrice"), unitPrice}});
}

void Backend::deleteFinanceAsset(const QString &assetId) {
    enqueueMutation({{QStringLiteral("op"), QStringLiteral("delete_finance_asset")},
                     {QStringLiteral("assetId"), assetId}});
}

void Backend::logHealthDay(const QString &dateIso, double sleepHours, int steps, int heartRate, const QString &mood) {
    enqueueMutation({{QStringLiteral("op"), QStringLiteral("log_health_day")},
                     {QStringLiteral("date"), dateIso.trimmed()},
                     {QStringLiteral("sleepHours"), sleepHours},
                     {QStringLiteral("steps"), steps},
                     {QStringLiteral("heartRate"), heartRate},
                     {QStringLiteral("mood"), mood.trimmed()}});
}

void Backend::exportDeltaBackup(const QString &targetDir) {
    enqueueMutation({{QStringLiteral("op"), QStringLiteral("export_delta_backup")},
                     {QStringLiteral("targetDir"), targetDir.trimmed()}});
}

void Backend::addCalendarEventCategorized(const QString &title, const QString &dateIso, const QString &timeHhmm,
                                          int durationMin, const QString &location, const QString &category) {
    enqueueMutation({{QStringLiteral("op"), QStringLiteral("add_calendar_event")},
                     {QStringLiteral("title"), title.trimmed()},
                     {QStringLiteral("date"), dateIso.trimmed()},
                     {QStringLiteral("time"), timeHhmm.trimmed()},
                     {QStringLiteral("durationMin"), durationMin},
                     {QStringLiteral("location"), location.trimmed()},
                     {QStringLiteral("category"), category.trimmed()}});
}

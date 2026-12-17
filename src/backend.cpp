#include "backend.h"

#include <QCoreApplication>
#include <QDir>
#include <QFileInfo>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QStandardPaths>

Backend::Backend(QObject *parent) : QObject(parent) {
    m_turnTimeout.setSingleShot(true);
    m_watchDebounce.setSingleShot(true);
    m_watchDebounce.setInterval(120);

    connect(&m_watcher, &QFileSystemWatcher::directoryChanged, this, [this] { m_watchDebounce.start(); });
    connect(&m_watcher, &QFileSystemWatcher::fileChanged, this, [this] { m_watchDebounce.start(); });
    connect(&m_watchDebounce, &QTimer::timeout, this, [this] {
        rearmWatcher();
        refreshSnapshot();
    });

    connect(&m_snapshotProc, &QProcess::finished, this, [this](int code, QProcess::ExitStatus status) {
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

    connect(&m_turnProc, &QProcess::readyReadStandardOutput, this, [this] {
        m_turnStdoutBuffer.append(m_turnProc.readAllStandardOutput());
        int nl = -1;
        while ((nl = m_turnStdoutBuffer.indexOf('\n')) >= 0) {
            const QByteArray rawLine = m_turnStdoutBuffer.left(nl).trimmed();
            m_turnStdoutBuffer.remove(0, nl + 1);
            if (rawLine.isEmpty())
                continue;
            const QJsonDocument doc = QJsonDocument::fromJson(rawLine);
            if (!doc.isObject())
                continue;
            const QJsonObject ev = doc.object();
            const QString type = ev.value(QStringLiteral("type")).toString();
            if (type == QStringLiteral("status") || type == QStringLiteral("room_step")) {
                notify(ev.value(QStringLiteral("message")).toString());
                if (type == QStringLiteral("room_step")) {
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
                m_streamError = ev.value(QStringLiteral("message")).toString();
                m_streamErrorCode = QStringLiteral("cancelled");
                if (ev.value(QStringLiteral("snapshot")).isObject())
                    applySnapshot(ev.value(QStringLiteral("snapshot")).toObject().toVariantMap());
            } else if (type == QStringLiteral("error")) {
                m_streamError = ev.value(QStringLiteral("message")).toString();
                m_streamErrorCode = ev.value(QStringLiteral("code")).toString();
                if (ev.value(QStringLiteral("snapshot")).isObject())
                    applySnapshot(ev.value(QStringLiteral("snapshot")).toObject().toVariantMap());
            }
        }
    });

    connect(&m_turnProc, &QProcess::finished, this, [this](int code, QProcess::ExitStatus status) {
        m_turnTimeout.stop();
        m_working = false;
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
        QTimer::singleShot(1000, &m_turnProc, [this] {
            if (m_turnProc.state() != QProcess::NotRunning)
                m_turnProc.kill();
        });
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
    for (QProcess *proc : {&m_snapshotProc, &m_mutateProc, &m_dirProc, &m_reminderProc}) {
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
    const QString pluginCopy = QDir::homePath() + QStringLiteral("/.config/omarchy/plugins/nightmare.marea/marea_core.py");
    if (QFileInfo::exists(pluginCopy))
        return pluginCopy;
#ifdef MAREA_SOURCE_CORE_SCRIPT
    const QString sourceCopy = QStringLiteral(MAREA_SOURCE_CORE_SCRIPT);
    if (QFileInfo::exists(sourceCopy))
        return sourceCopy;
#endif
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
    for (const QString &candidate : {dir, dir + QStringLiteral("/notes"), dir + QStringLiteral("/state.json"),
                                     dir + QStringLiteral("/audit.jsonl")}) {
        if (QFileInfo::exists(candidate))
            m_watcher.addPath(candidate);
    }
}

void Backend::applySnapshot(const QVariantMap &snapshot) {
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
    return runtimes().value(QStringLiteral("models")).toList();
}

bool Backend::codexReady() const {
    return runtimes().value(QStringLiteral("codexReady")).toBool();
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
    m_mutating = true;
    emit busyChanged();
    m_mutateProc.start(QStringLiteral("python3"), {script, QStringLiteral("mutate"), QStringLiteral("--stdin-json")});
    const QByteArray bytes = QJsonDocument::fromVariant(payload).toJson(QJsonDocument::Compact) + "\n";
    m_mutateProc.write(bytes);
    m_mutateProc.closeWriteChannel();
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
        {QStringLiteral("model"), activeModel()},
        {QStringLiteral("reasoningEffort"), activeEffort()},
        {QStringLiteral("timeoutSec"), qMax(1, m_requestTimeoutMs / 1000)},
    };
    const QByteArray stdinBytes = QJsonDocument::fromVariant(req).toJson(QJsonDocument::Compact) + "\n";
    startTurnCommand({QStringLiteral("run-turn"), QStringLiteral("--stdin-json")},
                     stdinBytes, trimmed, tr("Consultando Codex…"));
}

void Backend::sendRoom(const QString &message, const QVariantList &roleIds) {
    const QString trimmed = message.trimmed().left(4000);
    if (trimmed.isEmpty() || m_working)
        return;

    const QVariantMap req{
        {QStringLiteral("sessionId"), activeSession().value(QStringLiteral("id")).toString()},
        {QStringLiteral("prompt"), trimmed},
        {QStringLiteral("roleIds"), roleIds},
        {QStringLiteral("model"), activeModel()},
        {QStringLiteral("reasoningEffort"), activeEffort()},
        {QStringLiteral("timeoutSec"), qMax(5, m_requestTimeoutMs / 1000)},
    };
    const QByteArray stdinBytes = QJsonDocument::fromVariant(req).toJson(QJsonDocument::Compact) + "\n";
    startTurnCommand({QStringLiteral("run-room"), QStringLiteral("--stdin-json")},
                     stdinBytes, trimmed, tr("Iniciando sala colaborativa…"));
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
    m_turnCancelled = true;
    m_turnTimedOut = false;
    m_turnTimeout.stop();
    m_turnProc.terminate();
    QTimer::singleShot(1000, &m_turnProc, [this] {
        if (m_turnProc.state() != QProcess::NotRunning)
            m_turnProc.kill();
    });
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

void Backend::saveRole(const QString &id, const QString &name, const QString &title, const QString &instructions) {
    enqueueMutation({{QStringLiteral("op"), QStringLiteral("save_role")},
                     {QStringLiteral("id"), id},
                     {QStringLiteral("name"), name},
                     {QStringLiteral("title"), title},
                     {QStringLiteral("instructions"), instructions}});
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

void Backend::saveRoutine(const QString &id, const QString &name, const QString &prompt,
                          const QString &roleId, const QString &scheduleKind, const QString &scheduleValue) {
    enqueueMutation({{QStringLiteral("op"), QStringLiteral("save_routine")},
                     {QStringLiteral("id"), id},
                     {QStringLiteral("name"), name},
                     {QStringLiteral("prompt"), prompt},
                     {QStringLiteral("roleId"), roleId},
                     {QStringLiteral("scheduleKind"), scheduleKind},
                     {QStringLiteral("scheduleValue"), scheduleValue}});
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

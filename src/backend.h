#pragma once

#include <QFileSystemWatcher>
#include <QObject>
#include <QProcess>
#include <QQueue>
#include <QString>
#include <QTimer>
#include <QVariantList>
#include <QVariantMap>

class Backend : public QObject {
    Q_OBJECT
    Q_PROPERTY(int pendingCount READ pendingCount NOTIFY stateChanged)
    Q_PROPERTY(int initialSurfaceMode READ initialSurfaceMode CONSTANT)
    Q_PROPERTY(QString currentSection READ currentSection NOTIFY currentSectionChanged)
    Q_PROPERTY(bool working READ working NOTIFY workingChanged)
    Q_PROPERTY(QString notice READ notice NOTIFY noticeChanged)
    Q_PROPERTY(QString errorText READ errorText NOTIFY errorTextChanged)
    Q_PROPERTY(bool composerFocused READ composerFocused WRITE setComposerFocused NOTIFY composerFocusedChanged)
    Q_PROPERTY(bool busy READ busy NOTIFY busyChanged)
    Q_PROPERTY(QString draftRestore READ draftRestore NOTIFY draftRestoreChanged)
    Q_PROPERTY(QString lastTurnOutcome READ lastTurnOutcome NOTIFY workingChanged)

    Q_PROPERTY(QVariantList sessions READ sessions NOTIFY stateChanged)
    Q_PROPERTY(QVariantList roles READ roles NOTIFY stateChanged)
    Q_PROPERTY(QVariantList sources READ sources NOTIFY stateChanged)
    Q_PROPERTY(QVariantList notes READ notes NOTIFY stateChanged)
    Q_PROPERTY(QVariantList tray READ tray NOTIFY stateChanged)
    Q_PROPERTY(QVariantList routines READ routines NOTIFY stateChanged)
    Q_PROPERTY(QVariantList roomLiveSteps READ roomLiveSteps NOTIFY roomLiveStepsChanged)
    Q_PROPERTY(QVariantList approvals READ approvals NOTIFY stateChanged)
    Q_PROPERTY(QVariantList auditEntries READ auditEntries NOTIFY stateChanged)
    Q_PROPERTY(QVariantMap runtimes READ runtimes NOTIFY stateChanged)
    Q_PROPERTY(QVariantMap activeSession READ activeSession NOTIFY stateChanged)
    Q_PROPERTY(QVariantMap activeRole READ activeRole NOTIFY stateChanged)
    Q_PROPERTY(QVariantList conversation READ conversation NOTIFY stateChanged)
    Q_PROPERTY(QVariantList availableModels READ availableModels NOTIFY stateChanged)
    Q_PROPERTY(bool codexReady READ codexReady NOTIFY stateChanged)
    Q_PROPERTY(QString activeModel READ activeModel NOTIFY stateChanged)
    Q_PROPERTY(QString activeEffort READ activeEffort NOTIFY stateChanged)
    Q_PROPERTY(QString dataDir READ dataDir NOTIFY stateChanged)
    Q_PROPERTY(QString storageWarning READ storageWarning NOTIFY stateChanged)
    Q_PROPERTY(QVariantMap dirListing READ dirListing NOTIFY dirListingChanged)
    Q_PROPERTY(QVariantList reminders READ reminders NOTIFY remindersChanged)

public:
    explicit Backend(QObject *parent = nullptr);
    ~Backend() override;

    int pendingCount() const;
    int initialSurfaceMode() const { return m_initialSurfaceMode; }
    void setInitialSurfaceMode(int mode) { m_initialSurfaceMode = mode; }
    QString currentSection() const { return m_currentSection; }
    bool working() const { return m_working; }
    QString notice() const { return m_notice; }
    QString errorText() const { return m_errorText; }
    bool composerFocused() const { return m_composerFocused; }
    bool busy() const { return m_mutating; }
    QString draftRestore() const { return m_draftRestore; }
    QString lastTurnOutcome() const { return m_lastTurnOutcome; }

    QVariantList sessions() const;
    QVariantList roles() const;
    QVariantList sources() const;
    QVariantList notes() const;
    QVariantList tray() const;
    QVariantList routines() const;
    QVariantList roomLiveSteps() const { return m_roomLiveSteps; }
    QVariantList approvals() const;
    QVariantList auditEntries() const;
    QVariantMap runtimes() const;
    QVariantMap activeSession() const;
    QVariantMap activeRole() const;
    QVariantList conversation() const;
    QVariantList availableModels() const;
    bool codexReady() const;
    QString activeModel() const;
    QString activeEffort() const;
    QString dataDir() const;
    QString storageWarning() const;
    QVariantMap dirListing() const { return m_dirListing; }
    QVariantList reminders() const { return m_reminders; }

    void setComposerFocused(bool focused);
    Q_INVOKABLE void setRequestTimeoutMs(int ms);

    Q_INVOKABLE void refreshSnapshot();
    Q_INVOKABLE void refreshReminders();
    Q_INVOKABLE void selectSection(const QString &section);
    Q_INVOKABLE void sendMessage(const QString &message);
    Q_INVOKABLE void sendRoom(const QString &message, const QVariantList &roleIds);
    Q_INVOKABLE void runRoutine(const QString &routineId);
    Q_INVOKABLE void cancelTurn();
    Q_INVOKABLE void notify(const QString &message);
    Q_INVOKABLE void clearError();

    Q_INVOKABLE void selectSession(const QString &sessionId);
    Q_INVOKABLE void createSession(const QString &name, const QString &roleId = {});
    Q_INVOKABLE void renameSession(const QString &sessionId, const QString &name);
    Q_INVOKABLE void deleteSession(const QString &sessionId);
    Q_INVOKABLE void clearSession(const QString &sessionId = {});
    Q_INVOKABLE void setSessionRole(const QString &roleId);
    Q_INVOKABLE void setSessionModel(const QString &modelId);
    Q_INVOKABLE void setSessionEffort(const QString &effort);
    Q_INVOKABLE void cycleModel();
    Q_INVOKABLE void cycleEffort();

    Q_INVOKABLE void saveRole(const QString &id, const QString &name, const QString &title,
                              const QString &instructions);
    Q_INVOKABLE void restoreStarterRoles();
    Q_INVOKABLE void deleteRole(const QString &roleId);

    Q_INVOKABLE void addSource(const QString &path);
    Q_INVOKABLE void toggleSource(const QString &sourceId);
    Q_INVOKABLE void removeSource(const QString &sourceId);
    Q_INVOKABLE bool hasSourceAttached(const QString &sourceId) const;
    Q_INVOKABLE void listDir(const QString &path = {});
    Q_INVOKABLE void toggleCanvasItem(const QString &messageId, int index);
    Q_INVOKABLE void saveNoteDirect(const QString &filename, const QString &content);
    Q_INVOKABLE void deleteNote(const QString &filename);
    Q_INVOKABLE void addTrayFile(const QString &path);
    Q_INVOKABLE void addTraySnippet(const QString &text);
    Q_INVOKABLE void removeTrayItem(const QString &trayId);
    Q_INVOKABLE void saveRoutine(const QString &id, const QString &name, const QString &prompt,
                                 const QString &roleId, const QString &scheduleKind,
                                 const QString &scheduleValue);
    Q_INVOKABLE void toggleRoutineSchedule(const QString &routineId, bool enabled);
    Q_INVOKABLE void deleteRoutine(const QString &routineId);

    Q_INVOKABLE void approve(const QString &approvalId = {});
    Q_INVOKABLE void dismissApproval(const QString &approvalId = {});
    Q_INVOKABLE void clearResolvedApprovals();
    Q_INVOKABLE void wipeAll();
    Q_INVOKABLE void createReminder(int minutes, const QString &message);

signals:
    void stateChanged();
    void currentSectionChanged();
    void workingChanged();
    void noticeChanged();
    void errorTextChanged();
    void composerFocusedChanged();
    void busyChanged();
    void draftRestoreChanged();
    void dirListingChanged();
    void remindersChanged();
    void roomLiveStepsChanged();

private:
    QString coreScriptPath() const;
    QString resolvedDataDir() const;
    void rearmWatcher();
    void applySnapshot(const QVariantMap &snapshot);
    void enqueueMutation(const QVariantMap &payload);
    void startNextMutation();
    bool startTurnCommand(const QStringList &args, const QByteArray &stdinBytes, const QString &draft,
                          const QString &statusMsg);
    void setError(const QString &err);

    QVariantMap m_snapshot;
    QVariantMap m_dirListing;
    QVariantList m_reminders;
    QVariantList m_roomLiveSteps;
    QString m_currentSection = QStringLiteral("overview");
    bool m_working = false;
    QString m_notice;
    QString m_errorText;
    bool m_composerFocused = false;
    bool m_mutating = false;
    QString m_draftRestore;
    QString m_lastDraft;
    QString m_lastTurnOutcome;
    int m_requestTimeoutMs = 120000;
    int m_initialSurfaceMode = 0;

    QProcess m_snapshotProc;
    QProcess m_mutateProc;
    QProcess m_dirProc;
    QProcess m_turnProc;
    QProcess m_reminderProc;
    QQueue<QVariantMap> m_mutationQueue;
    QByteArray m_turnStdoutBuffer;
    bool m_turnTimedOut = false;
    bool m_turnCancelled = false;
    bool m_sawDoneEvent = false;
    QString m_streamError;
    QString m_streamErrorCode;
    QTimer m_turnTimeout;
    QFileSystemWatcher m_watcher;
    QTimer m_watchDebounce;
};

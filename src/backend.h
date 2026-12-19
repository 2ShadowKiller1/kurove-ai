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
    Q_PROPERTY(bool anyRuntimeReady READ anyRuntimeReady NOTIFY stateChanged)
    Q_PROPERTY(QString activeRuntime READ activeRuntime NOTIFY stateChanged)
    Q_PROPERTY(QString activeModel READ activeModel NOTIFY stateChanged)
    Q_PROPERTY(QString activeEffort READ activeEffort NOTIFY stateChanged)
    Q_PROPERTY(QString dataDir READ dataDir NOTIFY stateChanged)
    Q_PROPERTY(QString storageWarning READ storageWarning NOTIFY stateChanged)
    Q_PROPERTY(QVariantMap dirListing READ dirListing NOTIFY dirListingChanged)
    Q_PROPERTY(QVariantList reminders READ reminders NOTIFY remindersChanged)
    Q_PROPERTY(QString streamingText READ streamingText NOTIFY streamingTextChanged)
    Q_PROPERTY(QString streamingRoleName READ streamingRoleName NOTIFY streamingTextChanged)
    Q_PROPERTY(QVariantList searchResults READ searchResults NOTIFY searchResultsChanged)
    Q_PROPERTY(bool searchWorking READ searchWorking NOTIFY searchWorkingChanged)
    Q_PROPERTY(QVariantMap connectors READ connectors NOTIFY stateChanged)
    Q_PROPERTY(QVariantList agentConversations READ agentConversations NOTIFY stateChanged)
    Q_PROPERTY(QVariantMap knowledgeGraph READ knowledgeGraph NOTIFY stateChanged)
    Q_PROPERTY(QString conversationsDir READ conversationsDir NOTIFY stateChanged)
    Q_PROPERTY(QVariantList todos READ todos NOTIFY stateChanged)
    Q_PROPERTY(QVariantList habits READ habits NOTIFY stateChanged)
    Q_PROPERTY(QVariantMap pomodoro READ pomodoro NOTIFY stateChanged)
    Q_PROPERTY(QVariantMap finance READ finance NOTIFY stateChanged)
    Q_PROPERTY(QVariantMap health READ health NOTIFY stateChanged)
    Q_PROPERTY(QVariantMap backups READ backups NOTIFY stateChanged)
    Q_PROPERTY(QVariantList dashboardWidgets READ dashboardWidgets NOTIFY stateChanged)
    Q_PROPERTY(QString initialBrainTab READ initialBrainTab CONSTANT)
    Q_PROPERTY(QString activeEcosystem READ activeEcosystem NOTIFY stateChanged)

public:
    explicit Backend(QObject *parent = nullptr);
    ~Backend() override;

    int pendingCount() const;
    int initialSurfaceMode() const { return m_initialSurfaceMode; }
    Q_INVOKABLE void setInitialSurfaceMode(int mode) { m_initialSurfaceMode = qBound(0, mode, 2); }
    QString initialBrainTab() const { return m_initialBrainTab; }
    void setInitialBrainTab(const QString &tab) { m_initialBrainTab = tab; }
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
    bool anyRuntimeReady() const;
    QString activeRuntime() const;
    QString activeModel() const;
    QString activeEffort() const;
    QString dataDir() const;
    QString storageWarning() const;
    QVariantMap connectors() const;
    QVariantList agentConversations() const;
    QVariantMap knowledgeGraph() const;
    QString conversationsDir() const;
    QVariantList todos() const;
    QVariantList habits() const;
    QVariantMap pomodoro() const;
    QVariantMap finance() const;
    QVariantMap health() const;
    QVariantMap backups() const;
    QVariantList dashboardWidgets() const;
    QString activeEcosystem() const;
    QVariantMap dirListing() const { return m_dirListing; }
    QVariantList reminders() const { return m_reminders; }
    QString streamingText() const { return m_streamingText; }
    QString streamingRoleName() const { return m_streamingRoleName; }
    QVariantList searchResults() const { return m_searchResults; }
    bool searchWorking() const { return m_searchWorking; }

    void setComposerFocused(bool focused);
    Q_INVOKABLE void setRequestTimeoutMs(int ms);

    Q_INVOKABLE void refreshSnapshot();
    Q_INVOKABLE void refreshReminders();
    Q_INVOKABLE void selectSection(const QString &section);
    Q_INVOKABLE void sendMessage(const QString &message);
    Q_INVOKABLE void sendRoom(const QString &message, const QVariantList &roleIds);
    Q_INVOKABLE void sendOrchestration(const QString &message, const QVariantList &roleIds);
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
    Q_INVOKABLE void setSessionRuntime(const QString &runtimeId);
    Q_INVOKABLE void setDefaultRuntime(const QString &runtimeId);
    Q_INVOKABLE void setRuntimeAuthorized(const QString &runtimeId, bool authorized);
    Q_INVOKABLE void setSessionModel(const QString &modelId);
    Q_INVOKABLE void setSessionEffort(const QString &effort);
    Q_INVOKABLE void cycleModel();
    Q_INVOKABLE void cycleEffort();

    Q_INVOKABLE void saveRole(const QString &id, const QString &name, const QString &title,
                              const QString &instructions, const QString &runtime = {});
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
    Q_INVOKABLE void clearTray();
    Q_INVOKABLE void pasteTrayFromClipboard();
    Q_INVOKABLE void copyToClipboard(const QString &text);
    Q_INVOKABLE void runSearch(const QString &query);
    Q_INVOKABLE void clearSearch();
    Q_INVOKABLE void saveRoutine(const QString &id, const QString &name, const QString &prompt,
                                 const QString &roleId, const QString &scheduleKind,
                                 const QString &scheduleValue, const QString &model = {},
                                 const QVariantList &sourceIds = {});
    Q_INVOKABLE void toggleRoutineSchedule(const QString &routineId, bool enabled);
    Q_INVOKABLE void deleteRoutine(const QString &routineId);

    Q_INVOKABLE void approve(const QString &approvalId = {});
    Q_INVOKABLE void dismissApproval(const QString &approvalId = {});
    Q_INVOKABLE void clearResolvedApprovals();
    Q_INVOKABLE void wipeAll();
    Q_INVOKABLE void createReminder(int minutes, const QString &message);

    Q_INVOKABLE bool hasConversationAttached(const QString &convId) const;
    Q_INVOKABLE void attachConversation(const QString &convId, const QString &origin,
                                            const QString &title, const QString &path = {});
    Q_INVOKABLE void detachConversation(const QString &convId);
    Q_INVOKABLE void setEcosystem(const QString &ecosystem);
    Q_INVOKABLE void setCodexContextIndexing(bool enabled);
    Q_INVOKABLE void configureCalendar(bool enabled, const QString &localIcsPaths,
                                           const QString &caldavUrl, const QString &username,
                                           const QString &password);
    Q_INVOKABLE void syncCalendar();
    Q_INVOKABLE void configureContacts(bool enabled, const QString &localVcfPaths,
                                           const QString &carddavUrl, const QString &username,
                                           const QString &password);
    Q_INVOKABLE void syncContacts();
    Q_INVOKABLE void configurePhotos(bool enabled, const QString &foldersText);
    Q_INVOKABLE void addTodoItem(const QString &text, const QString &priority = QStringLiteral("normal"));
    Q_INVOKABLE void addTodoForDate(const QString &text, const QString &dueDate, const QString &priority = QStringLiteral("normal"));
    Q_INVOKABLE void addTodoWithPillar(const QString &text, const QString &dueDate, const QString &pillar, const QString &priority = QStringLiteral("normal"));
    Q_INVOKABLE void addHabit(const QString &name, const QString &pillar, const QString &color);
    Q_INVOKABLE void toggleHabitDay(const QString &habitId, const QString &dateIso);
    Q_INVOKABLE void deleteHabit(const QString &habitId);
    Q_INVOKABLE void logPomodoro(int minutes, const QString &label = {});
    Q_INVOKABLE void addFinanceEntry(const QString &kind, const QString &title, double amount, const QString &category, const QString &dateIso = {});
    Q_INVOKABLE void deleteFinanceEntry(const QString &entryId);
    Q_INVOKABLE void upsertFinanceAsset(const QString &symbol, const QString &name, double amount, double unitPrice);
    Q_INVOKABLE void deleteFinanceAsset(const QString &assetId);
    Q_INVOKABLE void logHealthDay(const QString &dateIso, double sleepHours, int steps, int heartRate, const QString &mood);
    Q_INVOKABLE void exportDeltaBackup(const QString &targetDir = {});
    Q_INVOKABLE void addCalendarEventCategorized(const QString &title, const QString &dateIso, const QString &timeHhmm,
                                                     int durationMin, const QString &location, const QString &category);
    Q_INVOKABLE void setTodoDueDate(const QString &todoId, const QString &dueDate);
    Q_INVOKABLE void toggleTodoItem(const QString &todoId);
    Q_INVOKABLE void deleteTodoItem(const QString &todoId);
    Q_INVOKABLE void removeTrayBatch(const QVariantList &trayIds);
    Q_INVOKABLE void setDashboardWidgets(const QVariantList &widgets);
    Q_INVOKABLE void resetDashboardWidgets();
    Q_INVOKABLE void addCalendarEvent(const QString &title, const QString &dateIso, const QString &timeHhmm,
                                          int durationMin = 60, const QString &location = {});
    Q_INVOKABLE void moveCalendarEvent(const QString &eventId, const QString &newDateIso, const QString &newTimeHhmm);
    Q_INVOKABLE void deleteCalendarEvent(const QString &eventId);
    Q_INVOKABLE void openLocalPath(const QString &path);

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
    void streamingTextChanged();
    void searchResultsChanged();
    void searchWorkingChanged();

private:
    QString coreScriptPath() const;
    QString resolvedDataDir() const;
    void rearmWatcher();
    void applySnapshot(const QVariantMap &snapshot);
    void enqueueMutation(const QVariantMap &payload);
    void startNextMutation();
    bool startTurnCommand(const QStringList &args, const QByteArray &stdinBytes, const QString &draft,
                          const QString &statusMsg);
    void clearStreamingState();
    void processTurnStdout(const QByteArray &chunk, bool flushRemaining);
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
    QString m_streamingText;
    QString m_streamingRoleName;
    QVariantList m_searchResults;
    bool m_searchWorking = false;
    quint64 m_searchSeq = 0;
    quint64 m_snapshotEpoch = 0;
    int m_requestTimeoutMs = 120000;
    int m_initialSurfaceMode = 2;
    QString m_initialBrainTab = QStringLiteral("files");

    QProcess m_snapshotProc;
    QProcess m_mutateProc;
    QProcess m_dirProc;
    QProcess m_turnProc;
    QProcess m_reminderProc;
    QProcess m_searchProc;
    QQueue<QVariantMap> m_mutationQueue;
    QByteArray m_turnStdoutBuffer;
    bool m_turnTimedOut = false;
    bool m_turnCancelled = false;
    bool m_sawDoneEvent = false;
    QString m_streamError;
    QString m_streamErrorCode;
    QTimer m_turnTimeout;
    QTimer m_turnKillTimer;
    QFileSystemWatcher m_watcher;
    QTimer m_watchDebounce;
};

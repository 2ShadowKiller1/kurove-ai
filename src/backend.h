#pragma once

#include <QObject>
#include <QString>

class Backend : public QObject {
    Q_OBJECT
    Q_PROPERTY(int pendingCount READ pendingCount NOTIFY pendingCountChanged)
    Q_PROPERTY(QString currentSection READ currentSection NOTIFY currentSectionChanged)
    Q_PROPERTY(bool working READ working NOTIFY workingChanged)
    Q_PROPERTY(QString notice READ notice NOTIFY noticeChanged)
    Q_PROPERTY(bool composerFocused READ composerFocused WRITE setComposerFocused NOTIFY composerFocusedChanged)

public:
    explicit Backend(QObject *parent = nullptr) : QObject(parent) {}

    int pendingCount() const { return m_pendingCount; }
    QString currentSection() const { return m_currentSection; }
    bool working() const { return m_working; }
    QString notice() const { return m_notice; }
    bool composerFocused() const { return m_composerFocused; }
    void setComposerFocused(bool focused);

    Q_INVOKABLE void approve();
    Q_INVOKABLE void dismissApproval();
    Q_INVOKABLE void selectSection(const QString &section);
    Q_INVOKABLE void startWork();
    Q_INVOKABLE void sendMessage(const QString &message);
    Q_INVOKABLE void notify(const QString &message);

signals:
    void pendingCountChanged();
    void currentSectionChanged();
    void workingChanged();
    void noticeChanged();
    void composerFocusedChanged();

private:
    int m_pendingCount = 1;
    QString m_currentSection = QStringLiteral("overview");
    bool m_working = false;
    QString m_notice;
    bool m_composerFocused = false;
};

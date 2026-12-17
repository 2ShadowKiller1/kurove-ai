#pragma once

#include <QObject>
#include <QPointer>
#include <QString>

class QQuickWindow;

class WindowController : public QObject {
    Q_OBJECT
    Q_PROPERTY(bool compositorPinAvailable READ compositorPinAvailable CONSTANT)

public:
    explicit WindowController(QObject *parent = nullptr);

    bool compositorPinAvailable() const { return m_compositorPinAvailable; }
    void attach(QQuickWindow *window);

    Q_INVOKABLE void pin();
    Q_INVOKABLE void unpin();
    Q_INVOKABLE void setPanelSize(int width, int height);
    Q_INVOKABLE void positionAtTopCenter();

private:
    void findOwnWindow();
    void applyPin(const QString &address, bool pinned);
    void dispatch(const QString &lua);
    QString selector() const;

    QPointer<QQuickWindow> m_window;
    QString m_address;
    bool m_compositorPinAvailable = false;
    bool m_wantsPinned = false;
    int m_panelWidth = 540;
    int m_panelHeight = 82;
};

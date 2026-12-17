#include "windowcontroller.h"

#include <QCoreApplication>
#include <QGuiApplication>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QProcess>
#include <QQuickWindow>
#include <QScreen>
#include <QTimer>

WindowController::WindowController(QObject *parent)
    : QObject(parent),
      m_compositorPinAvailable(qEnvironmentVariableIsSet("HYPRLAND_INSTANCE_SIGNATURE")
                               && QGuiApplication::platformName().contains("wayland")) {}

void WindowController::attach(QQuickWindow *window) {
    m_window = window;
}

QString WindowController::selector() const {
    return QStringLiteral("address:%1").arg(m_address);
}

void WindowController::pin() {
    m_wantsPinned = true;
    if (!m_compositorPinAvailable) {
        if (m_window)
            m_window->setFlag(Qt::WindowStaysOnTopHint, true);
        return;
    }

    if (m_address.isEmpty()) {
        findOwnWindow();
        return;
    }
    applyPin(m_address, true);
}

void WindowController::unpin() {
    m_wantsPinned = false;
    if (!m_compositorPinAvailable) {
        if (m_window)
            m_window->setFlag(Qt::WindowStaysOnTopHint, false);
        return;
    }

    if (m_address.isEmpty()) {
        findOwnWindow();
        return;
    }
    applyPin(m_address, false);
}

void WindowController::setPanelSize(int width, int height) {
    m_panelWidth = qMax(1, width);
    m_panelHeight = qMax(1, height);
}

void WindowController::positionAtTopCenter() {
    if (!m_window)
        return;

    QScreen *screen = m_window->screen() ? m_window->screen() : QGuiApplication::primaryScreen();
    if (!screen)
        return;
    const QRect area = screen->geometry();
    const int targetWidth = m_compositorPinAvailable ? m_panelWidth : m_window->width();
    const int x = area.x() + (area.width() - targetWidth) / 2;
    const int y = area.y() + 4;

    if (!m_compositorPinAvailable || m_address.isEmpty()) {
        m_window->setPosition(x, y);
        return;
    }

    dispatch(QStringLiteral(
        "hl.dispatch(hl.dsp.window.resize({ x = %1, y = %2, relative = false, window = \"%3\" })); "
        "hl.dispatch(hl.dsp.window.move({ x = %4, y = %5, relative = false, window = \"%3\" }))")
                 .arg(m_panelWidth).arg(m_panelHeight).arg(selector()).arg(x).arg(y));
}

void WindowController::findOwnWindow() {
    auto *process = new QProcess(this);
    connect(process, &QProcess::finished, this, [this, process](int exitCode, QProcess::ExitStatus status) {
        const QByteArray output = process->readAllStandardOutput();
        process->deleteLater();
        if (exitCode != 0 || status != QProcess::NormalExit)
            return;

        const QJsonArray clients = QJsonDocument::fromJson(output).array();
        const qint64 pid = QCoreApplication::applicationPid();
        for (const QJsonValue &value : clients) {
            const QJsonObject client = value.toObject();
            if (client.value(QStringLiteral("pid")).toInteger() != pid)
                continue;
            m_address = client.value(QStringLiteral("address")).toString();
            if (m_address.isEmpty())
                return;
            applyPin(m_address, m_wantsPinned);
            return;
        }
    });
    process->start(QStringLiteral("hyprctl"), { QStringLiteral("-j"), QStringLiteral("clients") });
}

void WindowController::applyPin(const QString &address, bool pinned) {
    if (address.isEmpty())
        return;
    const QString selectedWindow = QStringLiteral("address:%1").arg(address);
    dispatch(QStringLiteral(
        "hl.dispatch(hl.dsp.window.set_prop({ prop = \"float\", value = \"1\", window = \"%1\" }))")
                 .arg(selectedWindow));

    // Qt's Wayland toplevel API has no cross-workspace pin state; Hyprland
    // exposes it as a window-scoped dispatcher. The PID lookup above ensures
    // this command can only target Marea's own window.
    QTimer::singleShot(100, this, [this, selectedWindow, pinned] {
        dispatch(QStringLiteral("hl.dispatch(hl.dsp.window.pin({ action = \"%1\", window = \"%2\" }))")
                     .arg(pinned ? QStringLiteral("enable") : QStringLiteral("disable"), selectedWindow));
        if (pinned)
            QTimer::singleShot(100, this, &WindowController::positionAtTopCenter);
    });
}

void WindowController::dispatch(const QString &lua) {
    auto *process = new QProcess(this);
    connect(process, &QProcess::finished, process, &QObject::deleteLater);
    process->start(QStringLiteral("hyprctl"), { QStringLiteral("eval"), lua });
}

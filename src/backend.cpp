#include "backend.h"

void Backend::approve() {
    if (m_pendingCount == 0)
        return;
    m_pendingCount = 0;
    emit pendingCountChanged();
    notify(tr("Listo: la nota se guardaría con tu aprobación."));
}

void Backend::dismissApproval() {
    if (m_pendingCount == 0)
        return;
    m_pendingCount = 0;
    emit pendingCountChanged();
    notify(tr("Decisión pospuesta. No se realizó ningún cambio."));
}

void Backend::selectSection(const QString &section) {
    if (m_currentSection == section)
        return;
    m_currentSection = section;
    emit currentSectionChanged();
}

void Backend::startWork() {
    m_working = !m_working;
    emit workingChanged();
    notify(m_working ? tr("La tarea de demostración está en marcha.")
                     : tr("La tarea de demostración está en pausa."));
}

void Backend::sendMessage(const QString &message) {
    const QString trimmed = message.trimmed();
    if (trimmed.isEmpty())
        return;
    notify(tr("Mensaje de demostración: “%1”").arg(trimmed));
}

void Backend::notify(const QString &message) {
    if (m_notice == message)
        return;
    m_notice = message;
    emit noticeChanged();
}

void Backend::setComposerFocused(bool focused) {
    if (m_composerFocused == focused)
        return;
    m_composerFocused = focused;
    emit composerFocusedChanged();
}

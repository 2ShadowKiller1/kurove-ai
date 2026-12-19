// Marea — a native dashboard prototype for a local-first AI team.

#include <QGuiApplication>
#include <QIcon>
#include <QKeySequence>
#include <QQmlApplicationEngine>
#include <QQmlContext>
#include <QQuickStyle>
#include <QQuickWindow>
#include <QTimer>
#include <QUrl>

#include "backend.h"
#include "theme.h"
#include "translator.h"
#include "windowcontroller.h"

int main(int argc, char *argv[]) {
    QGuiApplication app(argc, argv);
    app.setApplicationName("marea");
    app.setApplicationVersion("0.1.0");

    // Matches the window to marea.desktop, so the compositor (Wayland app_id)
    // and the launcher pick up the installed icon. The compiled-in copy covers
    // a run from build/, and needs qt6-svg's icon engine.
    app.setDesktopFileName("marea");
    app.setWindowIcon(QIcon::fromTheme("marea", QIcon(":/marea.svg")));

    QQuickStyle::setStyle("Material");

    // Installed before anything is translated, and every qsTr() binding is
    // re-evaluated when the Omarchy language changes.
    Translator translator;
    app.installTranslator(&translator);

    Theme theme;
    Backend backend;
    WindowController windowController;
    const bool notchRequested = app.arguments().contains(QStringLiteral("--notch"));
    const bool startWorkspace = !notchRequested;
    backend.setInitialSurfaceMode(startWorkspace ? 2 : 0);
    const QStringList args = app.arguments();
    const int secIdx = args.indexOf(QStringLiteral("--section"));
    if (secIdx != -1 && secIdx + 1 < args.size()) {
        const QString sec = args.at(secIdx + 1).trimmed();
        if (sec == QStringLiteral("graph") || sec == QStringLiteral("brain-graph")) {
            backend.setInitialBrainTab(QStringLiteral("graph"));
            backend.selectSection(QStringLiteral("brain"));
        } else if (sec == QStringLiteral("overview") || sec == QStringLiteral("calendar")
            || sec == QStringLiteral("life") || sec == QStringLiteral("tray")
            || sec == QStringLiteral("inbox") || sec == QStringLiteral("agents")
            || sec == QStringLiteral("brain") || sec == QStringLiteral("routines")
            || sec == QStringLiteral("connectors") || sec == QStringLiteral("search")) {
            backend.selectSection(sec);
        }
    }

    QQmlApplicationEngine engine;
    QObject::connect(&translator, &Translator::changed, &engine, &QQmlEngine::retranslate);
    engine.rootContext()->setContextProperty("translator", &translator);
    engine.rootContext()->setContextProperty("theme", &theme);
    engine.rootContext()->setContextProperty("backend", &backend);
    engine.rootContext()->setContextProperty("windowController", &windowController);
    engine.load(QUrl("qrc:/Main.qml"));
    if (engine.rootObjects().isEmpty())
        return 1;
    if (auto *window = qobject_cast<QQuickWindow *>(engine.rootObjects().constFirst())) {
        windowController.attach(window);
        if (startWorkspace) {
            QMetaObject::invokeMethod(window, "setSurfaceMode", Q_ARG(QVariant, 2));
        } else if (qEnvironmentVariableIsEmpty("OMARCHY_LOOK_SCREENSHOT")) {
            QTimer::singleShot(700, &windowController, [&windowController] {
                windowController.pin();
                windowController.positionAtTopCenter();
            });
        }
    }

    // `omarchy agent look app` runs the app offscreen with these set, to see
    // the window without a display: size it to OMARCHY_LOOK_SIZE when given,
    // press the keys in OMARCHY_LOOK_KEYS through the window's Shortcuts,
    // save it once it has settled, and quit.
    if (const QString shot = qEnvironmentVariable("OMARCHY_LOOK_SCREENSHOT"); !shot.isEmpty()) {
        const QStringList size = qEnvironmentVariable("OMARCHY_LOOK_SIZE").split('x');
        if (auto *window = qobject_cast<QQuickWindow *>(engine.rootObjects().constFirst()); window && size.size() == 2)
            window->resize(size[0].toInt(), size[1].toInt());
        const QStringList keys = qEnvironmentVariable("OMARCHY_LOOK_KEYS").split(' ', Qt::SkipEmptyParts);
        for (int i = 0; i < keys.size(); ++i) {
            QTimer::singleShot(800 + i * 300, &app, [&engine, key = QKeySequence(keys[i])] {
                for (QObject *shortcut : engine.rootObjects().constFirst()->findChildren<QObject *>()) {
                    if (qstrcmp(shortcut->metaObject()->className(), "QQuickShortcut") == 0
                        && shortcut->property("enabled").toBool()
                        && QKeySequence(shortcut->property("sequence").toString()) == key) {
                        QMetaObject::invokeMethod(shortcut, "activated");
                        break;
                    }
                }
            });
        }
        const int delay = qEnvironmentVariableIsSet("OMARCHY_LOOK_DELAY_MS") ? qEnvironmentVariableIntValue("OMARCHY_LOOK_DELAY_MS") : 1500;
        QTimer::singleShot(800 + keys.size() * 300 + delay, &app, [&engine, shot] {
            if (auto *window = qobject_cast<QQuickWindow *>(engine.rootObjects().constFirst()))
                window->grabWindow().save(shot);
            QCoreApplication::quit();
        });
    }

    return app.exec();
}

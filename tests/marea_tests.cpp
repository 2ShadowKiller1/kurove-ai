#include <QClipboard>
#include <QDir>
#include <QDirIterator>
#include <QFile>
#include <QGuiApplication>
#include <QJsonDocument>
#include <QJsonObject>
#include <QLocalServer>
#include <QLocalSocket>
#include <QQmlApplicationEngine>
#include <QQmlContext>
#include <QQuickItem>
#include <QQuickStyle>
#include <QQuickWindow>
#include <QRegularExpression>
#include <QTemporaryDir>
#include <QtTest>

#include "backend.h"
#include "theme.h"
#include "translator.h"
#include "windowcontroller.h"

namespace {

bool write(const QString &path, const QByteArray &contents) {
    QFile file(path);
    return file.open(QIODevice::WriteOnly) && file.write(contents) == contents.size();
}

int lines(const QString &path) {
    QFile file(path);
    return file.open(QIODevice::ReadOnly) ? file.readAll().count('\n') : 0;
}

QQuickItem *item(QQuickItem *from, const QString &name) {
    for (auto *child : from->childItems()) {
        if (child->objectName() == name)
            return child;
        if (auto *found = item(child, name))
            return found;
    }
    return nullptr;
}

bool clickItem(QQuickWindow *window, const QString &name) {
    QPoint prev(-1, -1);
    int stableTicks = 0;
    QPoint clickPt(-1, -1);
    const bool ready = QTest::qWaitFor([&] {
        QQuickItem *target = item(window->contentItem(), name);
        if (!target || !target->isVisible() || target->width() <= 0 || target->height() <= 0)
            return false;
        const QPoint pt = target->mapToScene(QPointF(target->width() / 2.0, target->height() / 2.0)).toPoint();
        if (pt.x() <= 0 || pt.y() <= 0)
            return false;
        if (pt == prev)
            ++stableTicks;
        else {
            prev = pt;
            stableTicks = 0;
        }
        if (stableTicks >= 2) {
            clickPt = pt;
            return true;
        }
        return false;
    }, 3000);
    if (!ready)
        return false;
    QTest::mouseClick(window, Qt::LeftButton, Qt::NoModifier, clickPt);
    return true;
}

QString fakeHyprctl(const QString &directory) {
    const QString command = directory + "/hyprctl";
    write(command, "#!/bin/bash\necho >> '" + directory.toUtf8() + "/calls'\ncat '" + directory.toUtf8()
                       + "/response.json'\n");
    QFile::setPermissions(command, QFile::ReadOwner | QFile::WriteOwner | QFile::ExeOwner);
    return command;
}

QString fakeCodex(const QString &directory, const QByteArray &scriptBody) {
    const QString command = directory + "/fake-codex";
    write(command, "#!/usr/bin/env python3\n" + scriptBody);
    QFile::setPermissions(command, QFile::ReadOwner | QFile::WriteOwner | QFile::ExeOwner);
    return command;
}

QJsonObject readCatalog(const QString &path) {
    QFile file(path);
    return file.open(QIODevice::ReadOnly) ? QJsonDocument::fromJson(file.readAll()).object() : QJsonObject();
}

QStringList placeholders(const QString &text) {
    static const QRegularExpression placeholder("%L?(?:[1-9][0-9]?|n)");
    QStringList found;
    for (auto it = placeholder.globalMatch(text); it.hasNext();)
        found << it.next().captured();
    found.sort();
    return found;
}

QMap<QString, bool> translatables(const QString &folder, QStringList *problems) {
    QMap<QString, bool> found;
    QDirIterator it(folder, {"*.qml", "*.js", "*.cpp", "*.h"}, QDir::Files, QDirIterator::Subdirectories);
    while (it.hasNext()) {
        it.next();
        const QFileInfo info = it.fileInfo();
        QFile file(info.filePath());
        if (!file.open(QIODevice::ReadOnly))
            continue;
        const QString code = QString::fromUtf8(file.readAll());
        qsizetype i = 0;
        auto literal = [&](QString *text) {
            const QChar quote = code[i++];
            for (; i < code.size() && code[i] != quote; ++i) {
                if (code[i] == '\\' && i + 1 < code.size()) {
                    const QChar escaped = code[++i];
                    const int digits = escaped == 'u' ? 4 : escaped == 'x' ? 2 : 0;
                    bool hex = false;
                    const ushort unit = code.mid(i + 1, digits).toUShort(&hex, 16);
                    if (digits && hex) {
                        *text += QChar(unit);
                        i += digits;
                    } else {
                        *text += escaped == 'n' ? QChar('\n') : escaped == 't' ? QChar('\t') : escaped;
                    }
                } else {
                    *text += code[i];
                }
            }
            ++i;
        };
        auto skipSpace = [&] {
            while (i < code.size() && code[i].isSpace())
                ++i;
        };
        while (i < code.size()) {
            const QChar c = code[i];
            if (code.mid(i, 2) == "//") {
                i = code.indexOf('\n', i);
                if (i < 0)
                    break;
            } else if (code.mid(i, 2) == "/*") {
                i = code.indexOf("*/", i + 2);
                if (i < 0)
                    break;
                i += 2;
            } else if (c == '"' || c == '\'') {
                QString skipped;
                literal(&skipped);
            } else if (c.isLetter() || c == '_') {
                const qsizetype start = i;
                while (i < code.size() && (code[i].isLetterOrNumber() || code[i] == '_'))
                    ++i;
                const QString word = code.mid(start, i - start);
                skipSpace();
                if ((word != "qsTr" && word != "tr") || i >= code.size() || code[i] != '(')
                    continue;
                ++i;
                skipSpace();
                if (i >= code.size() || (code[i] != '"' && code[i] != '\'')) {
                    *problems << info.fileName() + ": not a literal: " + code.mid(start, 40);
                    continue;
                }
                QString text;
                do {
                    literal(&text);
                    skipSpace();
                } while (i < code.size() && code[i] == '"');
                int depth = 0, commas = 0;
                while (i < code.size()) {
                    const QChar d = code[i];
                    if (d == '"' || d == '\'') {
                        QString skipped;
                        literal(&skipped);
                        continue;
                    }
                    if (d == '(' || d == '[' || d == '{')
                        ++depth;
                    else if ((d == ')' || d == ']' || d == '}') && depth-- == 0)
                        break;
                    else if (d == ',' && depth == 0)
                        ++commas;
                    ++i;
                }
                found[text] = found.value(text) || commas >= 2;
            } else {
                ++i;
            }
        }
    }
    return found;
}

struct EnvGuard {
    QMap<QByteArray, QByteArray> saved;
    QSet<QByteArray> unset;
    void set(const char *key, const QByteArray &val) {
        QByteArray k(key);
        if (!saved.contains(k) && !unset.contains(k)) {
            if (qEnvironmentVariableIsSet(key))
                saved.insert(k, qgetenv(key));
            else
                unset.insert(k);
        }
        qputenv(key, val);
    }
    ~EnvGuard() {
        for (auto it = saved.begin(); it != saved.end(); ++it)
            qputenv(it.key().constData(), it.value());
        for (const QByteArray &k : unset)
            qunsetenv(k.constData());
    }
};

} // namespace

class MareaTests : public QObject {
    Q_OBJECT

private slots:
    void initTestCase() { QQuickStyle::setStyle("Material"); }

    void realBackendPersistsSessionsRolesSourcesAndApprovals() {
        QTemporaryDir dir;
        QDir(dir.path()).mkpath("home/.ssh");
        QVERIFY(write(dir.path() + "/home/.ssh/id_rsa", "SECRET"));
        QVERIFY(write(dir.path() + "/home/contexto.txt", "Dato clave de prueba."));

        const QString codex = fakeCodex(dir.path(), R"(
import json, os, sys, time
prompt = sys.stdin.read()
mode = open(os.environ["MAREA_TEST_MODE"]).read().strip()
if mode == "error":
    print(json.dumps({"type": "error", "message": "Fallo simulado"}))
    sys.exit(1)
if mode == "sleep":
    time.sleep(10)
    sys.exit(0)
if mode != "routine":
    assert "Dato clave de prueba." in prompt
reply = (
    "Respuesta con cita [Fuente: contexto.txt].\n"
    '<marea_action>{"type":"save_note","title":"Guardar nota","reason":"Respaldo","params":{"filename":"prueba.md","content":"Nota aprobada"}}</marea_action>'
)
print(json.dumps({"type": "item.completed", "item": {"type": "agent_message", "text": reply}}))
)");
        const QString modeFile = dir.path() + "/mode.txt";
        QVERIFY(write(modeFile, "ok"));

        EnvGuard env;
        env.set("HOME", (dir.path() + "/home").toUtf8());
        env.set("MAREA_DATA_DIR", (dir.path() + "/data").toUtf8());
        env.set("MAREA_STATE_DIR", (dir.path() + "/state").toUtf8());
        env.set("MAREA_ALLOW_FAKE_CODEX", "1");
        env.set("MAREA_CODEX_BIN", codex.toUtf8());
        env.set("MAREA_TEST_MODE", modeFile.toUtf8());

        Backend backend;
        QTRY_VERIFY(!backend.sessions().isEmpty());
        QCOMPARE(backend.pendingCount(), 0);

        backend.saveRole("", "Editor", "Síntesis", "Resume brevemente.");
        QTRY_COMPARE(backend.roles().size(), 6);

        backend.addSource(dir.path() + "/home/.ssh/id_rsa");
        QTRY_VERIFY(!backend.errorText().isEmpty());
        QCOMPARE(backend.sources().size(), 0);

        backend.addSource(dir.path() + "/home/contexto.txt");
        QTRY_COMPARE(backend.sources().size(), 1);
        QVERIFY(backend.hasSourceAttached(backend.sources().first().toMap().value("id").toString()));

        backend.sendMessage("Resume y guarda");
        QVERIFY(backend.working());
        QTRY_VERIFY(!backend.working());
        QCOMPARE(backend.conversation().size(), 2);
        QCOMPARE(backend.pendingCount(), 1);

        backend.approve();
        QTRY_COMPARE(backend.pendingCount(), 0);
        QVERIFY(QFileInfo::exists(dir.path() + "/data/notes/prueba.md"));
        QVERIFY(!backend.auditEntries().isEmpty());

        // Error path preserves draft.
        QVERIFY(write(modeFile, "error"));
        backend.sendMessage("Consulta con fallo");
        QTRY_VERIFY(!backend.working());
        QCOMPARE(backend.lastTurnOutcome(), QString("error"));
        QCOMPARE(backend.draftRestore(), QString("Consulta con fallo"));

        // Cancel path.
        QVERIFY(write(modeFile, "sleep"));
        backend.sendMessage("Consulta cancelable");
        QVERIFY(backend.working());
        backend.cancelTurn();
        QTRY_VERIFY(!backend.working());
        QCOMPARE(backend.lastTurnOutcome(), QString("cancelled"));

        // Timeout path.
        backend.setRequestTimeoutMs(900);
        backend.sendMessage("Consulta que expira");
        QTRY_VERIFY_WITH_TIMEOUT(!backend.working(), 4000);
        QCOMPARE(backend.lastTurnOutcome(), QString("timeout"));

        // Direct note + Tray + Canvas + Room + Routine paths.
        backend.saveNoteDirect("escritorio.md", "Nota desde Backend C++.");
        QTRY_COMPARE(backend.notes().size(), 2);

        backend.addTrayFile(dir.path() + "/home/contexto.txt");
        QTRY_COMPARE(backend.tray().size(), 1);
        backend.addTraySnippet("Nota rápida en bandeja");
        QTRY_VERIFY(backend.tray().size() > 1);
        backend.clearTray();
        QTRY_VERIFY(backend.tray().isEmpty());

        QVERIFY(write(modeFile, "ok"));
        backend.setRequestTimeoutMs(10000);
        backend.sendRoom("Coordinar contexto", {"marea-research", "marea-lead"});
        QTRY_VERIFY_WITH_TIMEOUT(!backend.working(), 5000);
        QVERIFY(backend.conversation().last().toMap().value("roomContributions").toList().size() >= 2);

        backend.saveRoutine("", "Chequeo", "Revisa notas", "marea-lead", "manual", "");
        QTRY_COMPARE(backend.routines().size(), 1);
        QVERIFY(write(modeFile, "routine"));
        const QString rid = backend.routines().first().toMap().value("id").toString();
        backend.runRoutine(rid);
        QTRY_VERIFY_WITH_TIMEOUT(!backend.working(), 5000);
        QCOMPARE(backend.routines().first().toMap().value("lastStatus").toString(), QString("ok"));
    }

    void hito2StreamingSearchMemoryAndClipboard() {
        QTemporaryDir dir;
        QDir(dir.path()).mkpath("home");

        const QString codex = fakeCodex(dir.path(), R"(
import json, os, sys, time
sys.stdin.read()
mode = open(os.environ["MAREA_TEST_MODE"]).read().strip()
if mode == "stream":
    chunks = [
        "Inicio stream: ",
        "datos.\n<mar",
        'ea_action>{"type":"save_note","title":"Nota stream","reason":"R","params":{"filename":"stream-cpp.md","content":"ok"}}</marea_action>',
        "\nFinal stream.",
    ]
    for ch in chunks:
        print(json.dumps({"type": "item.agent_message.delta", "delta": ch}), flush=True)
        time.sleep(0.15)
    print(json.dumps({"type": "item.completed", "item": {"type": "agent_message", "text": "".join(chunks)}}), flush=True)
    sys.exit(0)
if mode == "stream_cancel":
    print(json.dumps({"type": "item.agent_message.delta", "delta": "Parcial C++"}), flush=True)
    time.sleep(10)
    sys.exit(0)
if mode == "save_memory":
    reply = (
        "Guardo tu preferencia.\n"
        '<marea_action>{"type":"save_memory","title":"Guardar preferencia","reason":"Memoria curada","params":{"key":"tema_preferido","fact":"Prefiere contraste alto.","noteFile":"memoria.md"}}</marea_action>'
    )
    print(json.dumps({"type": "item.completed", "item": {"type": "agent_message", "text": reply}}), flush=True)
    sys.exit(0)
)");
        const QString modeFile = dir.path() + "/mode.txt";
        QVERIFY(write(modeFile, "stream"));

        EnvGuard env;
        env.set("HOME", (dir.path() + "/home").toUtf8());
        env.set("MAREA_DATA_DIR", (dir.path() + "/data").toUtf8());
        env.set("MAREA_STATE_DIR", (dir.path() + "/state").toUtf8());
        env.set("MAREA_ALLOW_FAKE_CODEX", "1");
        env.set("MAREA_CODEX_BIN", codex.toUtf8());
        env.set("MAREA_TEST_MODE", modeFile.toUtf8());

        Backend backend;
        QTRY_VERIFY(!backend.sessions().isEmpty());

        // 1. Live streamingText deltas + tag suppression + clear on done.
        QSignalSpy streamSpy(&backend, &Backend::streamingTextChanged);
        bool sawStreamText = false;
        bool sawRawTagInStream = false;
        connect(&backend, &Backend::streamingTextChanged, &backend, [&] {
            const QString s = backend.streamingText();
            if (!s.isEmpty())
                sawStreamText = true;
            if (s.contains(QStringLiteral("<mar")) || s.contains(QStringLiteral("<marea_action")))
                sawRawTagInStream = true;
        });
        backend.sendMessage("Prueba stream C++");
        QVERIFY(backend.working());
        QTRY_VERIFY_WITH_TIMEOUT(!backend.working(), 5000);
        QVERIFY2(backend.errorText().isEmpty(), qPrintable(backend.errorText()));
        QCOMPARE(backend.lastTurnOutcome(), QString("done"));
        QVERIFY(sawStreamText);
        QVERIFY(!sawRawTagInStream);
        QVERIFY(streamSpy.count() >= 2);
        QVERIFY(backend.streamingText().isEmpty());
        QVERIFY2(!backend.conversation().isEmpty(), qPrintable(QJsonDocument::fromVariant(backend.activeSession()).toJson(QJsonDocument::Compact)));
        QVERIFY(backend.conversation().last().toMap().value("text").toString().contains(QStringLiteral("Final stream.")));

        // 2. Mid-stream cancel clears streamingText and preserves draft.
        QVERIFY(write(modeFile, "stream_cancel"));
        backend.sendMessage("Cancelar delta");
        QTRY_VERIFY_WITH_TIMEOUT(backend.streamingText().contains(QStringLiteral("Parcial C++")), 3000);
        backend.cancelTurn();
        QTRY_VERIFY(!backend.working());
        QVERIFY(backend.streamingText().isEmpty());
        QCOMPARE(backend.lastTurnOutcome(), QString("cancelled"));
        QCOMPARE(backend.draftRestore(), QString("Cancelar delta"));

        // 3. save_memory proposal: reject does not write, approve writes deterministic block.
        QVERIFY(write(modeFile, "save_memory"));
        backend.sendMessage("Guarda mi tema preferido");
        QTRY_VERIFY(!backend.working());
        QString memAid;
        for (const QVariant &v : backend.approvals()) {
            const QVariantMap m = v.toMap();
            if (m.value("status").toString() == "pending" && m.value("action").toMap().value("type").toString() == "save_memory")
                memAid = m.value("id").toString();
        }
        QVERIFY(!memAid.isEmpty());
        backend.dismissApproval(memAid);
        QTRY_VERIFY(!backend.busy());
        QVERIFY(!QFileInfo::exists(dir.path() + "/data/notes/memoria.md"));

        backend.sendMessage("Guarda mi tema preferido otra vez");
        QTRY_VERIFY(!backend.working());
        memAid.clear();
        for (const QVariant &v : backend.approvals()) {
            const QVariantMap m = v.toMap();
            if (m.value("status").toString() == "pending" && m.value("action").toMap().value("type").toString() == "save_memory")
                memAid = m.value("id").toString();
        }
        QVERIFY(!memAid.isEmpty());
        backend.approve(memAid);
        QTRY_VERIFY(!backend.busy());
        QFile memFile(dir.path() + "/data/notes/memoria.md");
        QVERIFY(memFile.open(QIODevice::ReadOnly));
        const QString memBody = QString::fromUtf8(memFile.readAll());
        QVERIFY(memBody.contains(QStringLiteral("<!-- marea:key=tema_preferido -->")));
        QVERIFY(memBody.contains(QStringLiteral("Prefiere contraste alto.")));

        // 4. FTS5 runSearch, special-character safety, and clearSearch.
        QSignalSpy searchSpy(&backend, &Backend::searchResultsChanged);
        backend.runSearch(QStringLiteral("contraste"));
        QTRY_VERIFY(!backend.searchWorking() && !backend.searchResults().isEmpty());
        QVERIFY(searchSpy.count() >= 1);

        backend.runSearch(QStringLiteral("C++ \"unclosed OR"));
        QTRY_VERIFY(!backend.searchWorking());
        QVERIFY(backend.errorText().isEmpty());

        backend.clearSearch();
        QVERIFY(backend.searchResults().isEmpty());

        // 5. copyToClipboard sets clipboard text and notice.
        backend.copyToClipboard(QStringLiteral("Texto copiado desde Marea"));
        QCOMPARE(backend.notice(), QString("Copiado al portapapeles."));
        if (const QClipboard *cb = QGuiApplication::clipboard())
            QCOMPARE(cb->text(), QString("Texto copiado desde Marea"));
    }

    void themeFallsBack() {
        QTemporaryDir dir;
        Theme theme(dir.path());
        QCOMPARE(theme.accent(), QColor("#FFD60A"));
        QCOMPARE(theme.accentForeground(), QColor("black"));
        QVERIFY(!theme.light());
        QCOMPARE(theme.radius(), 0);
    }

    void themeReadsThePalette() {
        QTemporaryDir dir;
        QVERIFY(QDir(dir.path()).mkpath("theme"));
        QVERIFY(write(dir.path() + "/theme/colors.toml", "mode = \"light\"\n"
                                                         "theme_type = \"dark\"\n"
                                                         "accent = \"#112233\"\n"
                                                         "bg = #fafafa # paper\n"
                                                         "foreground = '#202020'\n"
                                                         "color1 = \"#aa0000\"\n"));

        Theme theme(dir.path());
        QCOMPARE(theme.accent(), QColor("#112233"));
        QCOMPARE(theme.accentForeground(), QColor("white"));
        QCOMPARE(theme.background(), QColor("#fafafa"));
        QCOMPARE(theme.foreground(), QColor("#202020"));
        QCOMPARE(theme.colors().value("red").value<QColor>(), QColor("#aa0000"));
        QVERIFY(theme.light());
    }

    void themeAsksHyprlandAgainOnlyWhenItReloads() {
        QTemporaryDir dir, hypr;
        const QString command = fakeHyprctl(hypr.path());
        QVERIFY(write(hypr.filePath("response.json"), "{\"int\":4}"));
        QLocalServer events;
        QVERIFY(events.listen(hypr.filePath("events.sock")));

        Theme theme(dir.path(), nullptr, command, events.fullServerName());
        QTRY_VERIFY(events.hasPendingConnections());
        QLocalSocket *hyprland = events.nextPendingConnection();
        QTRY_COMPARE(lines(hypr.filePath("calls")), 2);
        QTRY_COMPARE(theme.radius(), 4);

        QVERIFY(write(hypr.filePath("response.json"), "{\"int\":10}"));
        QTest::qWait(300);
        QCOMPARE(lines(hypr.filePath("calls")), 2);
        hyprland->write("activewindow>>kitty,~\nconfigrel");
        hyprland->flush();
        QTest::qWait(100);
        QCOMPARE(lines(hypr.filePath("calls")), 2);
        hyprland->write("oaded>>\n");
        QTRY_COMPARE(theme.radius(), 10);
        QCOMPARE(lines(hypr.filePath("calls")), 3);
    }

    void themeReachesHyprlandOnceItListens() {
        QTemporaryDir dir, hypr;
        const QString command = fakeHyprctl(hypr.path());
        QVERIFY(write(hypr.filePath("response.json"), "{\"int\":4}"));
        Theme theme(dir.path(), nullptr, command, hypr.filePath("events.sock"));
        QTRY_COMPARE(theme.radius(), 4);

        QVERIFY(write(hypr.filePath("response.json"), "{\"int\":8}"));
        QLocalServer events;
        QVERIFY(events.listen(hypr.filePath("events.sock")));
        QTRY_VERIFY_WITH_TIMEOUT(events.hasPendingConnections(), 5000);
        QTRY_COMPARE(theme.radius(), 8);
    }

    void translatorFallsBackToEnglish() {
        QTemporaryDir dir;
        Translator translator(dir.path() + "/language", dir.path());
        QCOMPARE(translator.language(), QString("en"));
        QVERIFY(translator.translate("Main", "Save").isNull());
    }

    void translatorFollowsTheLanguageFile() {
        QTemporaryDir dir;
        QVERIFY(write(dir.path() + "/language", "pt-BR\n"));
        QVERIFY(write(dir.path() + "/pt.json", R"({"Save": "Guardar", "Open": "Abrir"})"));
        QVERIFY(write(dir.path() + "/pt-BR.json", R"({"Save": "Salvar"})"));

        Translator translator(dir.path() + "/language", dir.path());
        QCOMPARE(translator.language(), QString("pt-BR"));
        QCOMPARE(translator.translate("Main", "Save"), QString("Salvar"));
        QCOMPARE(translator.translate("Main", "Open"), QString("Abrir"));
        QVERIFY(translator.translate("Main", "Quit").isNull());
    }

    void translatorSeesAFirstPick() {
        QTemporaryDir dir;
        QVERIFY(write(dir.path() + "/da.json", R"({"Save": "Gem"})"));
        Translator translator(dir.path() + "/omarchy/language", dir.path());
        QVERIFY(QDir(dir.path()).mkpath("omarchy"));
        QVERIFY(write(dir.path() + "/omarchy/language", "da\n"));
        QTRY_COMPARE(translator.translate("Main", "Save"), QString("Gem"));
    }

    void translatorPicksPluralForms() {
        QTemporaryDir dir;
        QVERIFY(write(dir.path() + "/language", "ru\n"));
        QVERIFY(write(dir.path() + "/en.json", R"({"%n clips": {"one": "%n clip", "other": "%n clips"},
                                                   "%n files": {"one": "%n file", "other": "%n files"}})"));
        QVERIFY(write(dir.path() + "/ru.json", R"({"%n clips": {"one": "%n клип", "few": "%n клипа", "many": "%n клипов", "other": "%n клипа"}})"));

        Translator translator(dir.path() + "/language", dir.path());
        QCOMPARE(translator.translate("Main", "%n clips", nullptr, 21), QString("%n клип"));
        QCOMPARE(translator.translate("Main", "%n clips", nullptr, 22), QString("%n клипа"));
        QCOMPARE(translator.translate("Main", "%n clips", nullptr, 25), QString("%n клипов"));
        QCOMPARE(translator.translate("Main", "%n files", nullptr, 21), QString("%n files"));
    }

    void englishCatalogListsEveryString() {
        const QString sources = QFileInfo(QFINDTESTDATA("../src/Main.qml")).absolutePath();
        QStringList problems;
        const QMap<QString, bool> used = translatables(sources, &problems);
        const QVariantMap english = readCatalog(sources + "/i18n/en.json").toVariantMap();
        for (auto it = used.begin(); it != used.end(); ++it) {
            const QVariant value = english.value(it.key());
            if (!value.isValid())
                problems << "missing from en.json: " + it.key();
            else if (it.value() && (value.toMap().keys() != QStringList{"one", "other"}
                                    || value.toMap().value("other").toString() != it.key()))
                problems << "counted, so needs its one and other forms: " + it.key();
            else if (!it.value() && value.toString() != it.key())
                problems << "should be itself: " + it.key();
        }
        for (const QString &key : english.keys())
            if (!used.contains(key))
                problems << "in en.json but no source translates it: " + key;
        QVERIFY2(problems.isEmpty(), qPrintable(problems.join('\n')));
    }

    void catalogsMatchTheEnglishOne() {
        const QString folder = QFileInfo(QFINDTESTDATA("../src/i18n/en.json")).absolutePath();
        const QVariantMap english = readCatalog(folder + "/en.json").toVariantMap();
        QStringList problems;
        for (const QFileInfo &file : QDir(folder).entryInfoList({"*.json"}, QDir::Files)) {
            const QString code = file.completeBaseName();
            const QVariantMap catalog = readCatalog(file.filePath()).toVariantMap();
            if (catalog.isEmpty())
                problems << code + ": not a JSON object, or empty";
            QSet<QString> categories{"other", Translator::pluralCategory(code, 1000000)};
            for (long long n = 0; n <= 1000; ++n)
                categories << Translator::pluralCategory(code, n);
            for (auto it = catalog.begin(); it != catalog.end(); ++it) {
                const QString where = code + ": " + it.key() + ": ";
                const QVariant source = english.value(it.key());
                if (!source.isValid()) {
                    problems << where + "not in en.json";
                } else if (source.typeId() == QMetaType::QString) {
                    if (it.value().typeId() != QMetaType::QString || it.value().toString().isEmpty())
                        problems << where + "needs a translation";
                    else if (placeholders(it.value().toString()) != placeholders(it.key()))
                        problems << where + "has other placeholders than the English";
                } else {
                    const QVariantMap forms = it.value().toMap();
                    const QStringList wanted = placeholders(source.toMap().value("other").toString());
                    for (const QString &category : categories)
                        if (forms.value(category).toString().isEmpty())
                            problems << where + "needs its " + category + " form";
                    for (auto form = forms.begin(); form != forms.end(); ++form) {
                        const QStringList has = placeholders(form.value().toString());
                        QStringList needed = wanted;
                        if (form.key() != "other")
                            needed.removeIf([&](const QString &p) { return p.endsWith('n') && !has.contains(p); });
                        if (has != needed)
                            problems << where + form.key() + " has other placeholders than the English";
                    }
                }
            }
        }
        QVERIFY2(problems.isEmpty(), qPrintable(problems.join('\n')));
    }

    void windowLoadsAndDrivesWorkspace() {
        QTemporaryDir dir;
        const QString codex = fakeCodex(dir.path(), R"(
import json, sys
sys.stdin.read()
print(json.dumps({"type": "item.completed", "item": {"type": "agent_message", "text": "Respuesta desde escritorio."}}))
)");
        EnvGuard env;
        env.set("HOME", dir.path().toUtf8());
        env.set("MAREA_DATA_DIR", (dir.path() + "/data").toUtf8());
        env.set("MAREA_STATE_DIR", (dir.path() + "/state").toUtf8());
        env.set("MAREA_ALLOW_FAKE_CODEX", "1");
        env.set("MAREA_CODEX_BIN", codex.toUtf8());

        Translator translator(dir.path() + "/language");
        QCoreApplication::installTranslator(&translator);
        Theme theme(dir.path());
        Backend backend;
        QCOMPARE(backend.initialSurfaceMode(), 2);
        backend.setInitialSurfaceMode(0);
        WindowController windowController;

        QQmlApplicationEngine engine;
        QStringList warnings;
        connect(&engine, &QQmlEngine::warnings, this, [&](const QList<QQmlError> &errors) {
            for (const auto &error : errors)
                warnings << error.toString();
        });
        engine.rootContext()->setContextProperty("translator", &translator);
        engine.rootContext()->setContextProperty("theme", &theme);
        engine.rootContext()->setContextProperty("backend", &backend);
        engine.rootContext()->setContextProperty("windowController", &windowController);
        engine.load(QUrl("qrc:/Main.qml"));
        QVERIFY(!engine.rootObjects().isEmpty());
        auto *window = qobject_cast<QQuickWindow *>(engine.rootObjects().first());
        QVERIFY(window);
        windowController.attach(window);
        QTRY_VERIFY(!backend.sessions().isEmpty());

        QCOMPARE(window->property("surfaceMode").toInt(), 0);
        auto *notch = item(window->contentItem(), "notchSurface");
        QVERIFY(notch);
        QTest::mouseClick(window, Qt::LeftButton, Qt::NoModifier, QPoint(window->width() / 2, window->height() / 2));
        QTRY_COMPARE(window->property("surfaceMode").toInt(), 1);
        auto *collapseNotch = item(window->contentItem(), "notchCollapseButton");
        QVERIFY(collapseNotch);
        QTest::mouseClick(window, Qt::LeftButton, Qt::NoModifier,
                          collapseNotch->mapToScene(QPointF(collapseNotch->width() / 2,
                                                            collapseNotch->height() / 2)).toPoint());
        QTRY_COMPARE(window->property("surfaceMode").toInt(), 0);

        window->setProperty("surfaceMode", 2);
        window->resize(1280, 800);
        QVERIFY(QTest::qWaitForWindowExposed(window));
        window->requestActivate();
        QVERIFY(QTest::qWaitForWindowActive(window));

        auto *agentsNav = item(window->contentItem(), "nav-agents");
        QVERIFY(agentsNav);
        QTest::mouseClick(window, Qt::LeftButton, Qt::NoModifier,
                          agentsNav->mapToScene(QPointF(agentsNav->width() / 2, agentsNav->height() / 2)).toPoint());
        QCOMPARE(backend.currentSection(), QString("agents"));
        QTRY_COMPARE(item(window->contentItem(), "sectionHeading")->property("text").toString(), QString("Kurove AI · Orquesta y motores"));

        auto *createAgent = item(window->contentItem(), "createAgentButton");
        QVERIFY(createAgent);
        QTRY_VERIFY_WITH_TIMEOUT(createAgent->width() > 0 && createAgent->height() > 0, 3000);
        QTest::mouseClick(window, Qt::LeftButton, Qt::NoModifier,
                          createAgent->mapToScene(QPointF(createAgent->width() / 2, createAgent->height() / 2)).toPoint());
        auto *createDialog = window->findChild<QObject *>("newAgentDialog");
        QVERIFY(createDialog);
        QTRY_VERIFY(createDialog->property("opened").toBool());
        auto *agentName = item(window->contentItem(), "agentName");
        QVERIFY(agentName);
        agentName->forceActiveFocus();
        for (const char key : QByteArray("Atlas"))
            QTest::keyClick(window, key);
        QTest::keyClick(window, Qt::Key_Return);
        QTRY_VERIFY(!createDialog->property("visible").toBool());
        QTRY_COMPARE(backend.roles().size(), 6);

        auto *search = item(window->contentItem(), "topSearch");
        QVERIFY(search);
        auto *overviewNav = item(window->contentItem(), "nav-overview");
        QVERIFY(overviewNav);
        QTest::mouseClick(window, Qt::LeftButton, Qt::NoModifier,
                          overviewNav->mapToScene(QPointF(overviewNav->width() / 2, overviewNav->height() / 2)).toPoint());
        QCOMPARE(backend.currentSection(), QString("overview"));
        search->forceActiveFocus();
        for (const char key : QByteArray("Atlas"))
            QTest::keyClick(window, key);
        QTest::keyClick(window, Qt::Key_Return);
        QCOMPARE(backend.currentSection(), QString("search"));
        QVERIFY(!item(window->contentItem(), "searchEmptyState")->isVisible());
        auto *sectionSearch = item(window->contentItem(), "sectionSearch");
        QVERIFY(sectionSearch);
        sectionSearch->forceActiveFocus();
        QTest::keyClick(window, Qt::Key_A, Qt::ControlModifier);
        for (const char key : QByteArray("no-match"))
            QTest::keyClick(window, key);
        QVERIFY(item(window->contentItem(), "searchEmptyState")->isVisible());

        QTest::mouseClick(window, Qt::LeftButton, Qt::NoModifier,
                          overviewNav->mapToScene(QPointF(overviewNav->width() / 2, overviewNav->height() / 2)).toPoint());
        auto *composer = item(window->contentItem(), "composer");
        QVERIFY(composer);
        composer->forceActiveFocus();
        for (const char key : QByteArray("hola marea"))
            QTest::keyClick(window, key);
        QTest::keyClick(window, Qt::Key_Return);
        QTRY_VERIFY(!backend.working());
        QTRY_COMPARE(backend.conversation().size(), 2);
        QCOMPARE(backend.conversation().at(1).toMap().value("text").toString(), QString("Respuesta desde escritorio."));

        auto *help = window->findChild<QObject *>("help");
        QTest::keyClick(window, '?');
        QTRY_VERIFY(help->property("opened").toBool());
        QTest::keyClick(window, Qt::Key_Escape);
        QTRY_VERIFY(!help->property("visible").toBool());

        window->setWidth(420);
        window->setHeight(740);
        QTRY_COMPARE(window->width(), 420);
        QTRY_COMPARE(window->height(), 740);
        QTRY_VERIFY(window->property("narrowLayout").toBool());
        backend.addTraySnippet(QStringLiteral("Recorte estrecho en DropTrayShelf"));
        QTRY_COMPARE(backend.tray().size(), 1);
        QTest::qWait(150);

        QVERIFY2(warnings.isEmpty(), qPrintable(warnings.join('\n')));
        QCoreApplication::removeTranslator(&translator);
    }

    void hito3ModularUiKeyboardRoutinesAndNarrowLayout() {
        QTemporaryDir dir;
        QDir(dir.path()).mkpath("home/.codex");
        QVERIFY(write(dir.path() + "/home/.codex/auth.json", "{}"));
        QVERIFY(write(dir.path() + "/home/.codex/config.toml", "model = \"gpt-5.4\"\nmodel_reasoning_effort = \"medium\"\n"));
        QVERIFY(write(dir.path() + "/home/.codex/models_cache.json", R"({
            "models": [
                {"slug": "gpt-5.4", "display_name": "GPT-5.4", "visibility": "list", "supported_in_api": true},
                {"slug": "gpt-5.3-codex-spark", "display_name": "GPT-5.3 Spark", "visibility": "list", "supported_in_api": true}
            ]
        })"));
        QVERIFY(write(dir.path() + "/home/contexto.txt", "Contenido local para rutina."));

        const QString codex = fakeCodex(dir.path(), R"(
import json, sys
prompt = sys.stdin.read()
reply = (
    "Resumen de rutina completado.\n"
    '<marea_action>{"type":"save_note","title":"Nota de rutina","reason":"Guardar resumen","params":{"filename":"rutina.md","content":"OK"}}</marea_action>'
)
print(json.dumps({"type": "item.completed", "item": {"type": "agent_message", "text": reply}}))
)");
        EnvGuard env;
        env.set("HOME", (dir.path() + "/home").toUtf8());
        env.set("MAREA_DATA_DIR", (dir.path() + "/data").toUtf8());
        env.set("MAREA_STATE_DIR", (dir.path() + "/state").toUtf8());
        env.set("MAREA_ALLOW_FAKE_CODEX", "1");
        env.set("MAREA_CODEX_BIN", codex.toUtf8());

        Translator translator(dir.path() + "/language");
        QCoreApplication::installTranslator(&translator);
        Theme theme(dir.path());
        Backend backend;
        WindowController windowController;

        QQmlApplicationEngine engine;
        QStringList warnings;
        connect(&engine, &QQmlEngine::warnings, this, [&](const QList<QQmlError> &errors) {
            for (const auto &error : errors)
                warnings << error.toString();
        });
        engine.rootContext()->setContextProperty("translator", &translator);
        engine.rootContext()->setContextProperty("theme", &theme);
        engine.rootContext()->setContextProperty("backend", &backend);
        engine.rootContext()->setContextProperty("windowController", &windowController);
        engine.load(QUrl("qrc:/Main.qml"));
        QVERIFY(!engine.rootObjects().isEmpty());
        auto *window = qobject_cast<QQuickWindow *>(engine.rootObjects().first());
        QVERIFY(window);
        windowController.attach(window);
        window->resize(1280, 800);
        QVERIFY(QTest::qWaitForWindowExposed(window));
        window->requestActivate();
        QVERIFY(QTest::qWaitForWindowActive(window));
        QTRY_VERIFY(!backend.sessions().isEmpty());
        QTRY_COMPARE(backend.availableModels().size(), 2);

        // Verify wide layout shows statusPill and hides compactCodexPill.
        auto *statusPill = item(window->contentItem(), "statusPill");
        auto *compactCodexPill = item(window->contentItem(), "compactCodexPill");
        QVERIFY(statusPill);
        QVERIFY(compactCodexPill);
        QVERIFY(statusPill->isVisible());
        QVERIFY(!compactCodexPill->isVisible());

        // Add local source for routine attachment.
        backend.addSource(dir.path() + "/home/contexto.txt");
        QTRY_COMPARE(backend.sources().size(), 1);
        const QString srcId = backend.sources().first().toMap().value("id").toString();

        // Keyboard Tab + Return navigation from nav-overview -> nav-calendar, plus Bell nav-inbox & Calendar event creation.
        auto *navOverview = item(window->contentItem(), "nav-overview");
        auto *navCalendar = item(window->contentItem(), "nav-calendar");
        auto *navInbox = item(window->contentItem(), "nav-inbox");
        QVERIFY(navOverview);
        QVERIFY(navCalendar);
        QVERIFY(navInbox);
        navOverview->forceActiveFocus();
        QVERIFY(navOverview->hasActiveFocus());
        QTest::keyClick(window, Qt::Key_Tab);
        QTRY_VERIFY(navCalendar->hasActiveFocus());
        QTest::keyClick(window, Qt::Key_Return);
        QCOMPARE(backend.currentSection(), QString("calendar"));

        auto *evTitle = item(window->contentItem(), "calNewEventTitle");
        QVERIFY(evTitle);
        QTRY_VERIFY(evTitle->isVisible());
        evTitle->forceActiveFocus();
        QTRY_VERIFY(evTitle->hasActiveFocus());
        for (const char key : QByteArray("Reunion Marea"))
            QTest::keyClick(window, key);
        QTRY_COMPARE(evTitle->property("text").toString(), QString("Reunion Marea"));
        auto *addEvBtn = item(window->contentItem(), "calAddEventBtn");
        QVERIFY(addEvBtn);
        QTRY_VERIFY(addEvBtn->isEnabled());
        QVERIFY(clickItem(window, "calAddEventBtn"));
        QTRY_VERIFY(!backend.connectors().value("calendar").toMap().value("events").toList().isEmpty());

        navInbox->forceActiveFocus();
        QTRY_VERIFY(navInbox->hasActiveFocus());
        QTest::keyClick(window, Qt::Key_Return);
        QCOMPARE(backend.currentSection(), QString("inbox"));

        QVERIFY(clickItem(window, "nav-tray"));
        QCOMPARE(backend.currentSection(), QString("tray"));
        QVERIFY(clickItem(window, "nav-overview"));
        QVERIFY(clickItem(window, "customizeWidgetsBtn"));
        QVERIFY(clickItem(window, "customizeWidgetsBtn"));

        // Navigate to RoutinesPage via mouseClick on nav-routines.
        QVERIFY(clickItem(window, "nav-routines"));
        QCOMPARE(backend.currentSection(), QString("routines"));

        // Create a routine with daily schedule, custom model, and attached source via UI clicks/keys.
        auto *rName = item(window->contentItem(), "routineNameInput");
        auto *rPrompt = item(window->contentItem(), "routinePromptInput");
        auto *schedVal = item(window->contentItem(), "routineScheduleValueInput");
        QVERIFY(rName && rPrompt && schedVal);

        rName->forceActiveFocus();
        for (const char key : QByteArray("Chequeo diario"))
            QTest::keyClick(window, key);
        rPrompt->forceActiveFocus();
        for (const char key : QByteArray("Resume novedades"))
            QTest::keyClick(window, key);
        QVERIFY(clickItem(window, "routineSchedDaily"));
        QTRY_VERIFY(schedVal->isVisible());
        schedVal->forceActiveFocus();
        QTest::keyClick(window, Qt::Key_A, Qt::ControlModifier);
        for (const char key : QByteArray("08:30"))
            QTest::keyClick(window, key);
        QVERIFY(clickItem(window, "routineModel-gpt-5.3-codex-spark"));
        QVERIFY(clickItem(window, "saveRoutineButton"));

        QTRY_COMPARE(backend.routines().size(), 1);
        QVariantMap rtn = backend.routines().first().toMap();
        const QString rtnId = rtn.value("id").toString();
        QCOMPARE(rtn.value("name").toString(), QString("Chequeo diario"));
        QCOMPARE(rtn.value("scheduleKind").toString(), QString("daily_hhmm"));
        QCOMPARE(rtn.value("scheduleValue").toString(), QString("08:30"));
        QCOMPARE(rtn.value("model").toString(), QString("gpt-5.3-codex-spark"));

        // Edit existing routine: click Editar -> switch to interval_hours -> update via Save -> verify Cancel button visibility.
        auto *cancelEditBtn = item(window->contentItem(), "cancelRoutineEditButton");
        QVERIFY(cancelEditBtn);
        QVERIFY(!cancelEditBtn->isVisible());
        QVERIFY(clickItem(window, "editRoutine-" + rtnId));
        QTRY_VERIFY(cancelEditBtn->isVisible());
        QCOMPARE(rName->property("text").toString(), QString("Chequeo diario"));

        QVERIFY(clickItem(window, "routineSchedInterval"));
        schedVal->forceActiveFocus();
        QTest::keyClick(window, Qt::Key_A, Qt::ControlModifier);
        QTest::keyClick(window, Qt::Key_4);
        QVERIFY(clickItem(window, "saveRoutineButton"));
        QTRY_COMPARE(backend.routines().first().toMap().value("scheduleKind").toString(), QString("interval_hours"));
        QCOMPARE(backend.routines().first().toMap().value("scheduleValue").toString(), QString("4"));
        QVERIFY(!cancelEditBtn->isVisible());

        // Test 8-arg saveRoutine directly with sourceIds.
        backend.saveRoutine(rtnId, "Chequeo diario", "Resume novedades", "marea-lead", "interval_hours", "4",
                            "gpt-5.3-codex-spark", QVariantList{srcId});
        QTRY_COMPARE(backend.routines().first().toMap().value("sourceIds").toList().size(), 1);

        // Run routine and verify expandable run history + "Abrir sesión" + InboxPage approval.
        backend.runRoutine(rtnId);
        QTRY_VERIFY_WITH_TIMEOUT(!backend.working(), 5000);
        QTRY_VERIFY(!backend.routines().first().toMap().value("history").toList().isEmpty());
        const QVariantMap histEntry = backend.routines().first().toMap().value("history").toList().first().toMap();
        const QString histId = histEntry.value("id").toString();
        QCOMPARE(histEntry.value("status").toString(), QString("ok"));

        QVERIFY(clickItem(window, "historyToggle-" + rtnId));
        QVERIFY(clickItem(window, "openHistorySession-" + histId));
        QTRY_COMPARE(backend.currentSection(), QString("overview"));

        // Verify pending approval from routine appears and Overview approveButton clears it.
        QTRY_COMPARE(backend.pendingCount(), 1);
        QVERIFY(clickItem(window, "approveButton"));
        QTRY_COMPARE(backend.pendingCount(), 0);
        QVERIFY(QFileInfo::exists(dir.path() + "/data/notes/rutina.md"));

        // InboxPage interaction: click clearResolvedButton to clear resolved approvals.
        QVERIFY(clickItem(window, "nav-inbox"));
        QCOMPARE(backend.currentSection(), QString("inbox"));
        QVERIFY(clickItem(window, "clearResolvedButton"));
        QTRY_COMPARE(backend.approvals().size(), 0);

        // AgentsPage interaction: click model pill to switch session model.
        QVERIFY(clickItem(window, "nav-agents"));
        QCOMPARE(backend.currentSection(), QString("agents"));
        QVERIFY(clickItem(window, "agentModel-gpt-5.3-codex-spark"));
        QTRY_COMPARE(backend.activeModel(), QString("gpt-5.3-codex-spark"));

        // SearchPage interaction: search for "Chequeo" and click first hit action button.
        QVERIFY(clickItem(window, "nav-overview"));
        auto *topSearch = item(window->contentItem(), "topSearch");
        QVERIFY(topSearch);
        topSearch->forceActiveFocus();
        for (const char key : QByteArray("Chequeo"))
            QTest::keyClick(window, key);
        QTest::keyClick(window, Qt::Key_Return);
        QCOMPARE(backend.currentSection(), QString("search"));
        QTRY_VERIFY(!backend.searchWorking());
        QVERIFY(clickItem(window, "searchHitAction-0"));
        QTRY_VERIFY(backend.currentSection() == QString("routines") || backend.currentSection() == QString("overview"));

        // Narrow 420x740 verification: only compactCodexPill is visible, never statusPill, and BrainPage wraps cleanly.
        window->resize(420, 740);
        QTRY_COMPARE(window->width(), 420);
        QTRY_VERIFY(window->property("narrowLayout").toBool());
        QVERIFY(!window->property("wideLayout").toBool());
        QTRY_VERIFY(compactCodexPill->isVisible());
        QVERIFY(!statusPill->isVisible());

        backend.addTraySnippet(QStringLiteral("Recorte largo en 420px para comprobar que Bandeja local envuelve sin desbordar el borde derecho"));
        QTRY_COMPARE(backend.tray().size(), 1);
        QVERIFY(clickItem(window, "nav-brain"));
        QCOMPARE(backend.currentSection(), QString("brain"));
        QVERIFY(clickItem(window, "brainTabConversations"));
        QTRY_VERIFY(!backend.agentConversations().isEmpty());
        QVERIFY(clickItem(window, "brainTabGraph"));
        QTRY_VERIFY(item(window->contentItem(), "knowledgeGraphCanvas")->isVisible());

        // Connectors & Ecosystem + Delta Backup verification
        QVERIFY(clickItem(window, "nav-connectors"));
        QCOMPARE(backend.currentSection(), QString("connectors"));
        QVERIFY(clickItem(window, "ecoBtn-apple"));
        QTRY_COMPARE(backend.activeEcosystem(), QString("apple"));
        QVERIFY(item(window->contentItem(), "exportDeltaBackupBtn"));

        // LifePage & 3-pillar / Pomodoro / Habits / Finance / Health UI verification (wide layout)
        window->resize(1280, 800);
        QVERIFY(clickItem(window, "nav-life"));
        QCOMPARE(backend.currentSection(), QString("life"));
        QVERIFY(clickItem(window, "pomoLogBtn"));
        QTRY_COMPARE(backend.pomodoro().value("sessions").toList().size(), 1);
        QTest::qWait(100);

        QVERIFY2(warnings.isEmpty(), qPrintable(warnings.join('\n')));
        QCoreApplication::removeTranslator(&translator);
    }
};

QTEST_MAIN(MareaTests)
#include "marea_tests.moc"

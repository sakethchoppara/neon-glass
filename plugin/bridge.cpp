#include "bridge.h"

#include <QDBusConnection>
#include <QDBusError>
#include <QDBusMessage>
#include <QDebug>

namespace {
const QString kService = QStringLiteral("org.neonglass.Shell");
const QString kPath = QStringLiteral("/Shell");
Bridge *current = nullptr;   // a config reload makes the new bridge before the old one goes
}

Bridge::Bridge(QObject *parent) : QObject(parent)
{
    auto bus = QDBusConnection::sessionBus();
    bus.registerService(kService);
    bus.unregisterObject(kPath);
    bus.registerObject(kPath, this, QDBusConnection::ExportScriptableSlots);
    current = this;
}

Bridge::~Bridge()
{
    if (current != this)
        return;
    QDBusConnection::sessionBus().unregisterObject(kPath);
    current = nullptr;
}

void Bridge::event(const QString &line)
{
    Q_EMIT received(line);
}

void Bridge::call(const QString &service, const QString &path, const QString &interface,
                  const QString &method, const QVariantList &args)
{
    auto msg = QDBusMessage::createMethodCall(service, path, interface, method);
    QVariantList out;
    for (const auto &a : args) {
        // QML numbers are doubles; D-Bus methods here take int. Anything else but a bool goes as a string
        // (a QUrl, e.g. from Quickshell.shellPath, cannot be sent as it is)
        if (a.typeId() == QMetaType::Double && a.toDouble() == qint64(a.toDouble()))
            out << a.toInt();
        else if (a.typeId() == QMetaType::Double || a.typeId() == QMetaType::Bool)
            out << a;
        else
            out << a.toString();
    }
    msg.setArguments(out);
    if (!QDBusConnection::sessionBus().send(msg))
        qWarning() << "Bridge.call" << method << "failed:" << QDBusConnection::sessionBus().lastError().message();
}

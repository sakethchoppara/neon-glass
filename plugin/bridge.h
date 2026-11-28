#pragma once
#include <QObject>
#include <QVariantList>
#include <QtQml/qqmlregistration.h>

// The shell's D-Bus side, so nothing goes through extra processes or the journal:
//   kwin/covered.js  callDBus("org.neonglass.Shell", "/Shell", "org.neonglass.Shell", "event", "neon-glass ...")
//                    -> Bridge.received(line) in QML
//   Bridge.call(service, path, interface, method, [args])   fire-and-forget method call (instead of qdbus6)
//                    whole-number arguments go as int, everything else as is
class Bridge : public QObject {
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON
    Q_CLASSINFO("D-Bus Interface", "org.neonglass.Shell")
public:
    explicit Bridge(QObject *parent = nullptr);
    ~Bridge() override;
    Q_INVOKABLE void call(const QString &service, const QString &path, const QString &interface,
                          const QString &method, const QVariantList &args = {});
public Q_SLOTS:
    Q_SCRIPTABLE void event(const QString &line);
Q_SIGNALS:
    void received(const QString &line);
};

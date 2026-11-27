#pragma once
#include <QObject>
#include <QVariantList>
#include <QtQml/qqmlregistration.h>

#include <QWindow>

// Blur.set(item.Window.window, [{ x, y, w, h, r }, ...])  blurs those rounded rectangles behind the window
// Blur.set(window, [])                                     turns the blur off
class Blur : public QObject {
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON
public:
    using QObject::QObject;
    Q_INVOKABLE void set(QWindow *window, const QVariantList &shapes);
};

#include "blur.h"
#include "qwayland-blur.h"
#include <QGuiApplication>
#include <QHash>
#include <QRegion>
#include <QTimer>
#include <QWaylandClientExtensionTemplate>
#include <QWindow>
#include <qpa/qplatformnativeinterface.h>
#include <wayland-client.h>
#include <cmath>

namespace {

class BlurManager : public QWaylandClientExtensionTemplate<BlurManager>, public QtWayland::org_kde_kwin_blur_manager
{
public:
    BlurManager() : QWaylandClientExtensionTemplate<BlurManager>(1) { initialize(); }
};

class BlurObject : public QtWayland::org_kde_kwin_blur
{
public:
    using QtWayland::org_kde_kwin_blur::org_kde_kwin_blur;
    ~BlurObject() { release(); }
};

BlurManager *manager()
{
    static BlurManager *m = new BlurManager;
    return m;
}

// KWin only picks up a blur change when the surface gets a NEW blur object (changing the region of the
// current one is ignored). But releasing the old object straight away drops the blur for a frame, which
// flickers. So each change gets a new object, and old ones are released a little later, once the window
// has committed a frame with the new one.
struct State {
    BlurObject *blur = nullptr;
    QList<BlurObject *> retired;
    QRegion region;
    bool watched = false;
};
QHash<QWindow *, State> states;

// A rounded rectangle as a region: full rows in the middle, inset rows at the corners.
QRegion roundedRect(int x, int y, int w, int h, int r)
{
    r = std::max(0, std::min({r, w / 2, h / 2}));
    if (r == 0)
        return QRegion(x, y, w, h);
    QRegion region(x, y + r, w, h - 2 * r);
    for (int i = 0; i < r; ++i) {
        const double dy = r - i - 0.5;
        const int inset = int(std::ceil(r - std::sqrt(double(r) * r - dy * dy)));
        region += QRect(x + inset, y + i, w - 2 * inset, 1);
        region += QRect(x + inset, y + h - 1 - i, w - 2 * inset, 1);
    }
    return region;
}

} // namespace

void Blur::set(QWindow *window, const QVariantList &shapes)
{
    if (!window)
        return;
    QRegion region;
    for (const QVariant &v : shapes) {
        const QVariantMap s = v.toMap();
        const int w = qRound(s.value("w").toDouble()), h = qRound(s.value("h").toDouble());
        if (w > 0 && h > 0)
            region += roundedRect(qRound(s.value("x").toDouble()), qRound(s.value("y").toDouble()), w, h, qRound(s.value("r").toDouble()));
    }

    State &st = states[window];
    if (st.region == region && (st.blur || region.isEmpty()))
        return;
    st.region = region;
    if (!st.blur && region.isEmpty())
        return;

    auto *native = QGuiApplication::platformNativeInterface();
    auto *surface = static_cast<wl_surface *>(native->nativeResourceForWindow("surface", window));
    auto *compositor = static_cast<wl_compositor *>(native->nativeResourceForIntegration("compositor"));
    if (!surface || !compositor || !manager()->isActive())
        return;     // not on screen yet; the shell sends the shape again once the window is visible

    if (!st.watched) {
        st.watched = true;
        QObject::connect(window, &QObject::destroyed, [window] {
            const State gone = states.take(window);
            qDeleteAll(gone.retired);
            delete gone.blur;
        });
    }
    if (st.blur)
        st.retired.append(st.blur);
    st.blur = nullptr;
    if (region.isEmpty()) {
        manager()->unset(surface);
    } else {
        st.blur = new BlurObject(manager()->create(surface));
        wl_region *wr = wl_compositor_create_region(compositor);
        for (const QRect &r : region)
            wl_region_add(wr, r.x(), r.y(), r.width(), r.height());
        st.blur->set_region(wr);
        st.blur->commit();          // takes effect with the window's next frame
        wl_region_destroy(wr);
    }
    // release the objects this one replaced once a few frames have gone by
    QTimer::singleShot(250, window, [window, old = st.retired] {
        auto it = states.find(window);
        if (it == states.end())
            return;
        for (BlurObject *b : old)
            if (it->retired.removeOne(b))     // an earlier timer may have released it already
                delete b;
    });
    if (qEnvironmentVariableIsSet("NEONGLASS_BLUR_DEBUG"))
        qInfo("neonglass blur: %d rect(s)", int(region.rectCount()));
    QMetaObject::invokeMethod(window, "update");   // make sure a frame follows, even when nothing else moves
}

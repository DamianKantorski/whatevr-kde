#include "service.h"

#include "client.h"

#include <QJSEngine>
#include <QRandomGenerator>

Service *Service::byName(const QString &name)
{
    if (name == whatsapp)
        return Client::instance();
    return nullptr;
}

QString Service::nameForId(const QString &)
{
    return QString(whatsapp);
}

QString Service::nameForParams(const QVariantMap &)
{
    return QString(whatsapp);
}

double Messenger::call(const QString &method, const QVariantMap &params, const QJSValue &callback)
{
    return callOn(Service::nameForParams(params), method, params, callback);
}

double Messenger::callOn(const QString &service, const QString &method, const QVariantMap &params,
                         const QJSValue &callback)
{
    if (Service *s = Service::byName(service))
        return s->call(method, params, callback);
    if (callback.isCallable()) {
        QJSValue cb = callback;
        if (QJSEngine *e = qjsEngine(this))
            cb.call({QJSValue(QJSValue::NullValue),
                     e->toScriptValue(QVariantMap{{QStringLiteral("code"), QStringLiteral("ERROR_CODE_UNAVAILABLE")},
                                                  {QStringLiteral("message"), QStringLiteral("no such service: %1").arg(service)}})});
    }
    return 0;
}

QString Messenger::makeKey()
{
    const quint64 a = QRandomGenerator::system()->generate64();
    const quint64 b = QRandomGenerator::system()->generate64();
    return QString::number(a, 16) + QString::number(b, 16);
}

QColor Messenger::colorOf(const QString &)
{
    return QColor(0x25, 0xa3, 0x5a);
}

bool Messenger::can(const QString &, const QString &) const
{
    return true;
}

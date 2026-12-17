// The messaging service as the rest of the app sees it: views it can feed
// (chats, chat, messages, self, ...) and methods it runs (send_text,
// chat_mark_read, ...), in whatevrd's shapes. whatevr-kde has one, WhatsApp
// through whatevrd (Client); the seam stays so the shared code (views, the
// outbox, the settings) needs no knowledge of it.
#pragma once

#include <QJSValue>
#include <QColor>
#include <QObject>
#include <QQmlEngine>
#include <QVariantMap>

#include <functional>

class View;

class Service : public QObject
{
    Q_OBJECT

public:
    using QObject::QObject;

    // callback(result, error): error is {code, message} or empty
    using Reply = std::function<void(const QVariantMap &result, const QVariantMap &error)>;

    virtual QString serviceName() const = 0;
    virtual bool isConnected() const = 0;

    virtual quint64 subscribe(View *view, const QString &viewName, const QVariantMap &params, uint limit) = 0;
    virtual void unsubscribe(quint64 sub) = 0;
    virtual void extend(quint64 sub, uint count, bool older) = 0;

    virtual double call(const QString &method, const QVariantMap &params, const QJSValue &callback) = 0;
    virtual void call(const QString &method, const QVariantMap &params, Reply reply) = 0;

    static constexpr QLatin1StringView whatsapp{"whatsapp"};

    // by name ("whatsapp")
    static Service *byName(const QString &name);
    // the service an id belongs to
    static QString nameForId(const QString &id);
    // the service a method or a view's params point at: their chat_id,
    // message_id or up_to_message_id
    static QString nameForParams(const QVariantMap &params);

Q_SIGNALS:
    // connected, or gone; views resubscribe
    void serviceConnectedChanged();
};

// The service for QML: Messenger.call() runs a method on it.
class Messenger : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON

public:
    using QObject::QObject;

    Q_INVOKABLE double call(const QString &method, const QVariantMap &params = {},
                            const QJSValue &callback = QJSValue());
    Q_INVOKABLE double callOn(const QString &service, const QString &method, const QVariantMap &params = {},
                              const QJSValue &callback = QJSValue());
    Q_INVOKABLE QString serviceOf(const QString &id) const { return Service::nameForId(id); }
    // what a service does beyond the common things ("star", "media", ...)
    Q_INVOKABLE bool can(const QString &service, const QString &feature) const;
    Q_INVOKABLE QString newKey() const { return makeKey(); }
    // a fresh key for a send (its echo is matched by it)
    static QString makeKey();
    // the service's colour: chat tabs and chat headers
    Q_INVOKABLE static QColor colorOf(const QString &service);
    Q_INVOKABLE static QColor colorForId(const QString &id) { return colorOf(Service::nameForId(id)); }
};

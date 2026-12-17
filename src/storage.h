// The disk the app takes, and keeping it in bounds (Settings, Storage).
//
// Two kinds of files. What can be made again: the app's cache (thumbnails,
// link previews, files being prepared). That is what the limit
// (Settings.cacheLimitMb) keeps down, oldest first, and what "Clear cache"
// empties. And what can't: whatevrd's database and the photos and files it
// saved as the messages came (WhatsApp keeps them on its servers only for a
// while); those are counted, never deleted here.
#pragma once

#include <QObject>
#include <QQmlEngine>
#include <QTimer>

class Storage : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON

    // the app's cache; WhatsApp's data (whatevrd's), kept
    Q_PROPERTY(qint64 cacheBytes READ cacheBytes NOTIFY changed)
    Q_PROPERTY(qint64 keptBytes READ keptBytes NOTIFY changed)
    // counting or clearing
    Q_PROPERTY(bool busy READ busy NOTIFY changed)
    // the limit, in MB (0: none): Settings.cacheLimitMb, bound in Main.qml
    Q_PROPERTY(int limitMb READ limitMb WRITE setLimitMb NOTIFY limitChanged)

public:
    explicit Storage(QObject *parent);
    static Storage *create(QQmlEngine *, QJSEngine *);

    qint64 cacheBytes() const { return m_cache; }
    qint64 keptBytes() const { return m_kept; }
    bool busy() const { return m_busy > 0; }
    int limitMb() const { return m_limitMb; }
    void setLimitMb(int mb);

    // count again (the settings page, when shown)
    Q_INVOKABLE void refresh();
    // everything that can be fetched again, now
    Q_INVOKABLE void clearCache();

Q_SIGNALS:
    void changed();
    void limitChanged();

private:
    // down to the limit (at start, every few hours, when the limit changes)
    void enforce();
    // the cache trimmed to budget bytes (-1: no trimming, only counting)
    void trimCache(qint64 budget, bool all);
    void countKept();
    void begin();
    void end();

    qint64 m_cache = 0;
    qint64 m_kept = 0;
    int m_busy = 0;
    int m_limitMb = 0;
    QTimer m_timer;
};

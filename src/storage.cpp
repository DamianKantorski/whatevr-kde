#include "storage.h"

#include <QCoreApplication>
#include <QDateTime>
#include <QDirIterator>
#include <QFile>
#include <QFileInfo>
#include <QLoggingCategory>
#include <QPointer>
#include <QStandardPaths>
#include <QThreadPool>

#include <algorithm>

Q_LOGGING_CATEGORY(lcStorage, "whatevr.storage", QtInfoMsg)

using namespace Qt::StringLiterals;

namespace {

Storage *s_storage = nullptr;

// a file this fresh may still be in use (a file being prepared or sent, a
// recording, a paste waiting in the composer)
constexpr qint64 kFreshMs = 60 * 60 * 1000;

QString cacheRoot()
{
    return QStandardPaths::writableLocation(QStandardPaths::CacheLocation);
}

// Not ours to trim: Qt's caches (compiled QML, shaders), working state that
// the cache folder happens to hold
bool skipped(const QString &path)
{
    static const QString root = cacheRoot() + u'/';
    static const QStringList kept{u"qmlcache/"_s, u"qtshadercache"_s, u"qtpipelinecache"_s};
    const QString rel = path.mid(root.size());
    return std::any_of(kept.begin(), kept.end(), [&](const QString &k) { return rel.startsWith(k); });
}

struct Entry {
    QString path;
    qint64 size;
    qint64 used;   // the later of read and written
};

struct Trimmed {
    qint64 before = 0;
    qint64 after = 0;
    int removed = 0;
};

// The cache down to budget bytes (budget < 0: only counted), the least
// recently used first. Runs on a pool thread.
Trimmed trim(qint64 budget, bool all)
{
    std::vector<Entry> files;
    Trimmed t;
    QDirIterator it(cacheRoot(), QDir::Files | QDir::Hidden | QDir::NoSymLinks, QDirIterator::Subdirectories);
    while (it.hasNext()) {
        const QFileInfo fi = it.nextFileInfo();
        if (skipped(fi.filePath()))
            continue;
        const qint64 used = std::max(fi.lastRead().toMSecsSinceEpoch(), fi.lastModified().toMSecsSinceEpoch());
        files.push_back({fi.filePath(), fi.size(), used});
        t.before += fi.size();
    }
    t.after = t.before;
    if (budget < 0 || (t.before <= budget && !all))
        return t;
    std::sort(files.begin(), files.end(), [](const Entry &a, const Entry &b) { return a.used < b.used; });
    const qint64 fresh = QDateTime::currentMSecsSinceEpoch() - kFreshMs;
    for (const Entry &e : files) {
        if (!all && t.after <= budget)
            break;
        if (e.used > fresh)
            continue;
        if (QFile::remove(e.path)) {
            t.after -= e.size;
            ++t.removed;
        }
    }
    return t;
}

qint64 dirSize(const QString &dir)
{
    qint64 n = 0;
    QDirIterator it(dir, QDir::Files | QDir::Hidden | QDir::NoSymLinks, QDirIterator::Subdirectories);
    while (it.hasNext())
        n += it.nextFileInfo().size();
    return n;
}

} // namespace

Storage::Storage(QObject *parent)
    : QObject(parent)
{
    s_storage = this;
    // a while after start (the accounts first), then every few hours
    m_timer.setInterval(6 * 60 * 60 * 1000);
    connect(&m_timer, &QTimer::timeout, this, &Storage::enforce);
    m_timer.start();
    QTimer::singleShot(60 * 1000, this, &Storage::enforce);
}

void Storage::setLimitMb(int mb)
{
    mb = std::max(0, mb);
    if (m_limitMb == mb)
        return;
    m_limitMb = mb;
    Q_EMIT limitChanged();
    // a new limit applies at once
    enforce();
}

Storage *Storage::create(QQmlEngine *, QJSEngine *)
{
    auto *s = s_storage ? s_storage : new Storage(nullptr);
    QQmlEngine::setObjectOwnership(s, QQmlEngine::CppOwnership);
    return s;
}

void Storage::begin()
{
    if (m_busy++ == 0)
        Q_EMIT changed();
}

void Storage::end()
{
    if (--m_busy == 0)
        Q_EMIT changed();
}

void Storage::refresh()
{
    trimCache(-1, false);
    countKept();
}

void Storage::enforce()
{
    const qint64 limit = qint64(m_limitMb) * 1024 * 1024;
    if (limit <= 0) {
        refresh();
        return;
    }
    countKept();
    trimCache(limit, false);
}

void Storage::clearCache()
{
    qCInfo(lcStorage) << "clearing the cache";
    trimCache(0, true);
    countKept();
}

void Storage::trimCache(qint64 budget, bool all)
{
    begin();
    QPointer<Storage> self(this);
    QThreadPool::globalInstance()->start([self, budget, all] {
        const Trimmed t = trim(budget, all);
        QMetaObject::invokeMethod(QCoreApplication::instance(), [self, t] {
            if (!self)
                return;
            if (t.removed)
                qCInfo(lcStorage) << "cache" << t.before << "→" << t.after << "bytes," << t.removed << "files removed";
            self->m_cache = t.after;
            self->end();
        }, Qt::QueuedConnection);
    });
}

// WhatsApp's data: ours and whatevrd's (its database, and the media it
// saved in its cache folder)
void Storage::countKept()
{
    begin();
    QPointer<Storage> self(this);
    QThreadPool::globalInstance()->start([self] {
        const QString app = QStandardPaths::writableLocation(QStandardPaths::AppDataLocation);
        const QString data = QStandardPaths::writableLocation(QStandardPaths::GenericDataLocation) + u"/whatevrd"_s;
        const QString media = QStandardPaths::writableLocation(QStandardPaths::GenericCacheLocation) + u"/whatevrd"_s;
        const qint64 kept = dirSize(app) + dirSize(data) + dirSize(media);
        QMetaObject::invokeMethod(QCoreApplication::instance(), [self, kept] {
            if (!self)
                return;
            self->m_kept = kept;
            self->end();
        }, Qt::QueuedConnection);
    });
}

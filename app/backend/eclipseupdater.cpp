#include "eclipseupdater.h"

#include <QCoreApplication>
#include <QCryptographicHash>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QNetworkRequest>
#include <QProcess>
#include <QSettings>
#include <QStandardPaths>
#include <QTextStream>
#include <QUrl>

namespace {
constexpr auto kLatestReleaseApi =
    "https://api.github.com/repos/shad0w77-code/eclipse-windows/releases/latest";
constexpr auto kSettingAutoCheck = "Eclipse/autoUpdateCheck";
constexpr auto kSettingIgnoredTag = "Eclipse/ignoredUpdateTag";
}

EclipseUpdater::EclipseUpdater(QObject* parent)
    : QObject(parent)
{
    QString ver = QString::fromLatin1(VERSION_STR).trimmed();
    // Present "1.1.0" cleanly as "1.1" when patch is zero? Keep exact VERSION_STR without trailing .0 for display
    if (ver.endsWith(".0")) {
        QStringList parts = ver.split('.');
        if (parts.size() == 3 && parts[2] == "0") {
            ver = parts[0] + "." + parts[1];
        }
    }
    m_CurrentVersion = ver.isEmpty() ? QStringLiteral("1.1") : ver;
}

EclipseUpdater::~EclipseUpdater()
{
    cancelDownload();
    if (m_CheckReply) {
        m_CheckReply->abort();
        m_CheckReply->deleteLater();
    }
}

void EclipseUpdater::setDialogOpen(bool open)
{
    if (m_DialogOpen == open) {
        return;
    }
    m_DialogOpen = open;
    emit changed();
}

bool EclipseUpdater::autoCheckEnabled() const
{
    QSettings settings;
    return settings.value(kSettingAutoCheck, true).toBool();
}

void EclipseUpdater::setAutoCheckEnabled(bool enabled)
{
    QSettings settings;
    if (settings.value(kSettingAutoCheck, true).toBool() == enabled) {
        return;
    }
    settings.setValue(kSettingAutoCheck, enabled);
    emit autoCheckChanged();
}

void EclipseUpdater::clearNotice()
{
    if (!m_StatusNotice.isEmpty()) {
        m_StatusNotice.clear();
        m_StatusIsError = false;
        emit changed();
    }
}

void EclipseUpdater::setNotice(const QString& text, bool isError)
{
    m_StatusNotice = text;
    m_StatusIsError = isError;
    emit changed();
}

QString EclipseUpdater::stripVersionPrefix(const QString& tag)
{
    QString s = tag.trimmed();
    if (s.startsWith('v') || s.startsWith('V')) {
        s = s.mid(1);
    }
    return s;
}

int EclipseUpdater::compareVersions(const QString& remote, const QString& local)
{
    const QString rCore = remote.section('-', 0, 0).section('+', 0, 0);
    const QString lCore = local.section('-', 0, 0).section('+', 0, 0);
    const QStringList rParts = rCore.split('.');
    const QStringList lParts = lCore.split('.');
    const int maxLen = qMax(rParts.size(), lParts.size());
    for (int i = 0; i < maxLen; ++i) {
        const int rv = i < rParts.size() ? rParts[i].toInt() : 0;
        const int lv = i < lParts.size() ? lParts[i].toInt() : 0;
        if (rv != lv) {
            return rv > lv ? 1 : -1;
        }
    }
    return 0;
}

QString EclipseUpdater::sha256File(const QString& path)
{
    QFile f(path);
    if (!f.open(QIODevice::ReadOnly)) {
        return {};
    }
    QCryptographicHash hash(QCryptographicHash::Sha256);
    if (!hash.addData(&f)) {
        return {};
    }
    return QString::fromLatin1(hash.result().toHex()).toLower();
}

void EclipseUpdater::checkForUpdates(bool manual)
{
    if (m_Checking || m_Downloading) {
        return;
    }
    m_Checking = true;
    m_StatusNotice.clear();
    m_StatusIsError = false;
    emit changed();

    QNetworkRequest req{QUrl(QString::fromLatin1(kLatestReleaseApi))};
    req.setRawHeader("Accept", "application/vnd.github+json");
    req.setRawHeader("User-Agent", QByteArray("Eclipse-Windows/") + m_CurrentVersion.toUtf8());
    req.setAttribute(QNetworkRequest::RedirectPolicyAttribute, QNetworkRequest::NoLessSafeRedirectPolicy);
    req.setTransferTimeout(15000);

    m_CheckReply = m_Nam.get(req);
    connect(m_CheckReply, &QNetworkReply::finished, this, [this, manual]() {
        QNetworkReply* reply = m_CheckReply;
        m_CheckReply = nullptr;
        if (!reply) {
            m_Checking = false;
            emit changed();
            return;
        }
        reply->deleteLater();

        if (reply->error() != QNetworkReply::NoError) {
            m_Checking = false;
            if (manual) {
                setNotice(QStringLiteral("Não foi possível verificar atualizações (%1)").arg(reply->errorString()), true);
            } else {
                emit changed();
            }
            return;
        }

        const QJsonDocument doc = QJsonDocument::fromJson(reply->readAll());
        if (!doc.isObject()) {
            m_Checking = false;
            if (manual) {
                setNotice(QStringLiteral("Resposta inválida do GitHub."), true);
            } else {
                emit changed();
            }
            return;
        }

        const QJsonObject obj = doc.object();
        if (obj.value(QStringLiteral("draft")).toBool(false)) {
            m_Checking = false;
            emit changed();
            return;
        }

        m_LatestTag = obj.value(QStringLiteral("tag_name")).toString().trimmed();
        m_LatestVersion = stripVersionPrefix(m_LatestTag);
        m_ReleaseTitle = obj.value(QStringLiteral("name")).toString().trimmed();
        if (m_ReleaseTitle.isEmpty()) {
            m_ReleaseTitle = QStringLiteral("Eclipse Windows v%1").arg(m_LatestVersion);
        }
        m_ReleaseNotes = obj.value(QStringLiteral("body")).toString().trimmed();

        QString sumsUrl;
        m_AssetName.clear();
        m_DownloadUrl.clear();
        m_ExpectedSha256.clear();
        m_AssetSize = 0;

        const QJsonArray assets = obj.value(QStringLiteral("assets")).toArray();
        for (const QJsonValue& val : assets) {
            const QJsonObject a = val.toObject();
            const QString name = a.value(QStringLiteral("name")).toString();
            const QString lower = name.toLower();
            if (lower == QStringLiteral("sha256sums.txt")) {
                sumsUrl = a.value(QStringLiteral("browser_download_url")).toString();
            }
            if (lower.endsWith(QStringLiteral(".zip")) &&
                (lower.contains(QStringLiteral("eclipseportable")) || lower.contains(QStringLiteral("eclipse")))) {
                m_AssetName = name;
                m_DownloadUrl = a.value(QStringLiteral("browser_download_url")).toString();
                m_AssetSize = static_cast<qint64>(a.value(QStringLiteral("size")).toDouble(0));
                const QString digest = a.value(QStringLiteral("digest")).toString();
                if (digest.startsWith(QStringLiteral("sha256:"))) {
                    m_ExpectedSha256 = digest.mid(7).trimmed().toLower();
                }
            }
        }

        if (m_AssetSize > 0) {
            m_AssetSizeMb = QString::asprintf("%.1f MB", m_AssetSize / (1024.0 * 1024.0));
        } else {
            m_AssetSizeMb.clear();
        }

        if (m_DownloadUrl.isEmpty() || compareVersions(m_LatestVersion, m_CurrentVersion) <= 0) {
            m_Checking = false;
            m_UpdateAvailable = false;
            if (manual) {
                setNotice(QStringLiteral("O Eclipse Windows já está atualizado (v%1).").arg(m_CurrentVersion), false);
            } else {
                emit changed();
            }
            return;
        }

        if (m_ExpectedSha256.isEmpty() && !sumsUrl.isEmpty()) {
            fetchChecksumsAndFinish(sumsUrl, m_AssetName, manual);
            return;
        }
        finalizeOffer(manual);
    });
}

void EclipseUpdater::fetchChecksumsAndFinish(const QString& sumsUrl, const QString& assetName, bool manual)
{
    QNetworkRequest req{QUrl(sumsUrl)};
    req.setRawHeader("User-Agent", QByteArray("Eclipse-Windows/") + m_CurrentVersion.toUtf8());
    req.setAttribute(QNetworkRequest::RedirectPolicyAttribute, QNetworkRequest::NoLessSafeRedirectPolicy);
    req.setTransferTimeout(10000);
    QNetworkReply* reply = m_Nam.get(req);
    connect(reply, &QNetworkReply::finished, this, [this, reply, assetName, manual]() {
        reply->deleteLater();
        if (reply->error() == QNetworkReply::NoError) {
            const QString body = QString::fromUtf8(reply->readAll());
            for (const QString& line : body.split('\n')) {
                const QString trimmed = line.trimmed();
                if (trimmed.endsWith(assetName)) {
                    const QStringList parts = trimmed.split(' ', Qt::SkipEmptyParts);
                    if (parts.size() >= 2 && parts[0].size() == 64) {
                        m_ExpectedSha256 = parts[0].toLower();
                        break;
                    }
                }
            }
        }
        finalizeOffer(manual);
    });
}

void EclipseUpdater::finalizeOffer(bool manual)
{
    m_Checking = false;
    m_UpdateAvailable = true;

    QSettings settings;
    const QString ignored = settings.value(kSettingIgnoredTag).toString();
    if (manual || m_LatestTag != ignored) {
        m_DialogOpen = true;
    }
    emit changed();
}

void EclipseUpdater::ignoreCurrentUpdate()
{
    if (!m_LatestTag.isEmpty()) {
        QSettings settings;
        settings.setValue(kSettingIgnoredTag, m_LatestTag);
    }
    m_DialogOpen = false;
    emit changed();
}

void EclipseUpdater::cancelDownload()
{
    if (m_DownloadReply) {
        m_DownloadReply->abort();
        m_DownloadReply->deleteLater();
        m_DownloadReply = nullptr;
    }
    if (m_Downloading) {
        m_Downloading = false;
        m_DownloadProgress = 0;
        m_DownloadStatus.clear();
        emit changed();
    }
}

void EclipseUpdater::startDownloadAndApply()
{
    if (m_Downloading || m_DownloadUrl.isEmpty()) {
        return;
    }
    m_Downloading = true;
    m_DownloadProgress = 0;
    m_DownloadStatus = QStringLiteral("Conectando ao GitHub...");
    emit changed();

    const QString tmpDir = QStandardPaths::writableLocation(QStandardPaths::TempLocation) + QStringLiteral("/EclipseUpdate");
    QDir().mkpath(tmpDir);
    const QString zipPath = tmpDir + QStringLiteral("/EclipsePortable.zip");
    QFile::remove(zipPath);

    auto* outFile = new QFile(zipPath, this);
    if (!outFile->open(QIODevice::WriteOnly)) {
        outFile->deleteLater();
        m_Downloading = false;
        m_DownloadStatus = QStringLiteral("Erro ao criar arquivo temporário.");
        emit changed();
        return;
    }

    QNetworkRequest req{QUrl(m_DownloadUrl)};
    req.setRawHeader("User-Agent", QByteArray("Eclipse-Windows/") + m_CurrentVersion.toUtf8());
    req.setAttribute(QNetworkRequest::RedirectPolicyAttribute, QNetworkRequest::NoLessSafeRedirectPolicy);
    req.setTransferTimeout(120000);

    m_DownloadReply = m_Nam.get(req);
    connect(m_DownloadReply, &QNetworkReply::readyRead, this, [this, outFile]() {
        if (m_DownloadReply) {
            outFile->write(m_DownloadReply->readAll());
        }
    });
    connect(m_DownloadReply, &QNetworkReply::downloadProgress, this, [this](qint64 received, qint64 total) {
        const qint64 denom = total > 0 ? total : m_AssetSize;
        if (denom > 0) {
            m_DownloadProgress = static_cast<int>(qBound<qint64>(qint64{0}, (received * 100) / denom, qint64{100}));
            m_DownloadStatus = QString::asprintf("%d%%  ·  %.1f / %.1f MB",
                                                 m_DownloadProgress,
                                                 received / (1024.0 * 1024.0),
                                                 denom / (1024.0 * 1024.0));
        } else {
            m_DownloadStatus = QString::asprintf("%.1f MB baixados...", received / (1024.0 * 1024.0));
        }
        emit changed();
    });
    connect(m_DownloadReply, &QNetworkReply::finished, this, [this, outFile, zipPath]() {
        QNetworkReply* reply = m_DownloadReply;
        m_DownloadReply = nullptr;
        outFile->flush();
        outFile->close();
        outFile->deleteLater();

        if (!reply) {
            return;
        }
        reply->deleteLater();

        if (reply->error() != QNetworkReply::NoError) {
            QFile::remove(zipPath);
            m_Downloading = false;
            m_DownloadProgress = 0;
            if (reply->error() != QNetworkReply::OperationCanceledError) {
                m_DownloadStatus = QStringLiteral("Erro no download: %1").arg(reply->errorString());
            } else {
                m_DownloadStatus.clear();
            }
            emit changed();
            return;
        }

        m_DownloadStatus = QStringLiteral("Verificando integridade (SHA-256)...");
        emit changed();

        if (!m_ExpectedSha256.isEmpty()) {
            const QString actual = sha256File(zipPath);
            if (actual != m_ExpectedSha256) {
                QFile::remove(zipPath);
                m_Downloading = false;
                m_DownloadProgress = 0;
                m_DownloadStatus = QStringLiteral("Arquivo corrompido (SHA-256 inválido).");
                emit changed();
                return;
            }
        }

        m_DownloadStatus = QStringLiteral("Aplicando atualização e reiniciando...");
        m_DownloadProgress = 100;
        emit changed();
        applyDownloadedZip(zipPath);
    });
}

void EclipseUpdater::applyDownloadedZip(const QString& zipPath)
{
    const QString appDir = QDir::toNativeSeparators(QCoreApplication::applicationDirPath());
    const QString exePath = QDir::toNativeSeparators(QCoreApplication::applicationFilePath());
    const QString tmpDir = QFileInfo(zipPath).absolutePath();
    const QString scriptPath = tmpDir + QStringLiteral("/apply_update.ps1");
    const qint64 pid = QCoreApplication::applicationPid();

    QFile script(scriptPath);
    if (!script.open(QIODevice::WriteOnly | QIODevice::Text)) {
        m_Downloading = false;
        m_DownloadStatus = QStringLiteral("Erro ao preparar instalador automático.");
        emit changed();
        return;
    }

    QTextStream out(&script);
    out << "$ErrorActionPreference = 'Stop'\n";
    out << "$pidToWait = " << pid << "\n";
    out << "$zip = '" << QString(QDir::toNativeSeparators(zipPath)).replace("'", "''") << "'\n";
    out << "$dest = '" << QString(appDir).replace("'", "''") << "'\n";
    out << "$exe = '" << QString(exePath).replace("'", "''") << "'\n";
    out << "$stage = '" << QString(QDir::toNativeSeparators(tmpDir + "/stage")).replace("'", "''") << "'\n";
    out << "for ($i = 0; $i -lt 30; $i++) {\n";
    out << "  if (-not (Get-Process -Id $pidToWait -ErrorAction SilentlyContinue)) { break }\n";
    out << "  Start-Sleep -Milliseconds 500\n";
    out << "}\n";
    out << "Remove-Item -LiteralPath $stage -Recurse -Force -ErrorAction SilentlyContinue\n";
    out << "Expand-Archive -LiteralPath $zip -DestinationPath $stage -Force\n";
    out << "$root = $stage\n";
    out << "$sub = Get-ChildItem -LiteralPath $stage -Directory | Select-Object -First 1\n";
    out << "if ($sub -and (Test-Path (Join-Path $sub.FullName 'Eclipse.exe'))) { $root = $sub.FullName }\n";
    out << "Get-ChildItem -LiteralPath $root -Force | Where-Object { $_.Name -ne 'Eclipse.ini' } | ForEach-Object {\n";
    out << "  Copy-Item -LiteralPath $_.FullName -Destination $dest -Recurse -Force\n";
    out << "}\n";
    out << "Remove-Item -LiteralPath $stage,$zip -Recurse -Force -ErrorAction SilentlyContinue\n";
    out << "Start-Process -FilePath $exe -WorkingDirectory $dest\n";
    script.close();

    const bool launched = QProcess::startDetached(
        QStringLiteral("powershell.exe"),
        QStringList() << QStringLiteral("-NoProfile")
                      << QStringLiteral("-ExecutionPolicy") << QStringLiteral("Bypass")
                      << QStringLiteral("-WindowStyle") << QStringLiteral("Hidden")
                      << QStringLiteral("-File") << QDir::toNativeSeparators(scriptPath)
    );
    if (!launched) {
        m_Downloading = false;
        m_DownloadStatus = QStringLiteral("Não foi possível iniciar o atualizador.");
        emit changed();
        return;
    }
    QCoreApplication::quit();
}

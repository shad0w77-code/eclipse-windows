#pragma once

#include <QNetworkAccessManager>
#include <QNetworkReply>
#include <QObject>
#include <QPointer>
#include <QString>

/**
 * GitHub Release auto-updater for Eclipse Windows Portable.
 * Checks shad0w77-code/eclipse-windows latest release, downloads the portable ZIP,
 * verifies SHA-256, and swaps files beside Eclipse.exe while preserving Eclipse.ini.
 */
class EclipseUpdater : public QObject
{
    Q_OBJECT

    Q_PROPERTY(QString currentVersion READ currentVersion CONSTANT)
    Q_PROPERTY(bool checking READ checking NOTIFY changed)
    Q_PROPERTY(bool downloading READ downloading NOTIFY changed)
    Q_PROPERTY(int downloadProgress READ downloadProgress NOTIFY changed)
    Q_PROPERTY(QString downloadStatus READ downloadStatus NOTIFY changed)
    Q_PROPERTY(bool updateAvailable READ updateAvailable NOTIFY changed)
    Q_PROPERTY(bool dialogOpen READ dialogOpen WRITE setDialogOpen NOTIFY changed)
    Q_PROPERTY(QString latestVersion READ latestVersion NOTIFY changed)
    Q_PROPERTY(QString latestTag READ latestTag NOTIFY changed)
    Q_PROPERTY(QString releaseTitle READ releaseTitle NOTIFY changed)
    Q_PROPERTY(QString releaseNotes READ releaseNotes NOTIFY changed)
    Q_PROPERTY(QString assetSizeMb READ assetSizeMb NOTIFY changed)
    Q_PROPERTY(QString statusNotice READ statusNotice NOTIFY changed)
    Q_PROPERTY(bool statusIsError READ statusIsError NOTIFY changed)
    Q_PROPERTY(bool autoCheckEnabled READ autoCheckEnabled WRITE setAutoCheckEnabled NOTIFY autoCheckChanged)

public:
    explicit EclipseUpdater(QObject* parent = nullptr);
    ~EclipseUpdater() override;

    QString currentVersion() const { return m_CurrentVersion; }
    bool checking() const { return m_Checking; }
    bool downloading() const { return m_Downloading; }
    int downloadProgress() const { return m_DownloadProgress; }
    QString downloadStatus() const { return m_DownloadStatus; }
    bool updateAvailable() const { return m_UpdateAvailable; }
    bool dialogOpen() const { return m_DialogOpen; }
    void setDialogOpen(bool open);
    QString latestVersion() const { return m_LatestVersion; }
    QString latestTag() const { return m_LatestTag; }
    QString releaseTitle() const { return m_ReleaseTitle; }
    QString releaseNotes() const { return m_ReleaseNotes; }
    QString assetSizeMb() const { return m_AssetSizeMb; }
    QString statusNotice() const { return m_StatusNotice; }
    bool statusIsError() const { return m_StatusIsError; }

    bool autoCheckEnabled() const;
    void setAutoCheckEnabled(bool enabled);

    Q_INVOKABLE void checkForUpdates(bool manual = true);
    Q_INVOKABLE void ignoreCurrentUpdate();
    Q_INVOKABLE void startDownloadAndApply();
    Q_INVOKABLE void cancelDownload();
    Q_INVOKABLE void clearNotice();

signals:
    void changed();
    void autoCheckChanged();

private:
    static int compareVersions(const QString& remote, const QString& local);
    static QString stripVersionPrefix(const QString& tag);
    static QString sha256File(const QString& path);
    void fetchChecksumsAndFinish(const QString& sumsUrl, const QString& assetName, bool manual);
    void finalizeOffer(bool manual);
    void applyDownloadedZip(const QString& zipPath);
    void setNotice(const QString& text, bool isError);

    QNetworkAccessManager m_Nam;
    QPointer<QNetworkReply> m_CheckReply;
    QPointer<QNetworkReply> m_DownloadReply;

    QString m_CurrentVersion;
    bool m_Checking = false;
    bool m_Downloading = false;
    int m_DownloadProgress = 0;
    QString m_DownloadStatus;
    bool m_UpdateAvailable = false;
    bool m_DialogOpen = false;
    QString m_LatestVersion;
    QString m_LatestTag;
    QString m_ReleaseTitle;
    QString m_ReleaseNotes;
    QString m_AssetName;
    QString m_DownloadUrl;
    QString m_ExpectedSha256;
    qint64 m_AssetSize = 0;
    QString m_AssetSizeMb;
    QString m_StatusNotice;
    bool m_StatusIsError = false;
};

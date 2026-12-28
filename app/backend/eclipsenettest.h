#pragma once

#include <QObject>
#include <QString>
#include <atomic>
#include <thread>

/**
 * UDP 48100 streaming network benchmark talking the exact Solaris / Eclipse
 * helper protocol (PING/PONG + TEST <id> <kbps> <ms> <pktSize> + PCCD/DONE).
 */
class EclipseNetTest : public QObject
{
    Q_OBJECT

    Q_PROPERTY(bool running READ running NOTIFY changed)
    Q_PROPERTY(int progress READ progress NOTIFY changed)
    Q_PROPERTY(QString phase READ phase NOTIFY changed)
    Q_PROPERTY(QString statusMessage READ statusMessage NOTIFY changed)
    Q_PROPERTY(double pingMs READ pingMs NOTIFY changed)
    Q_PROPERTY(double jitterMs READ jitterMs NOTIFY changed)
    Q_PROPERTY(double lossPct READ lossPct NOTIFY changed)
    Q_PROPERTY(double bandwidthMbps READ bandwidthMbps NOTIFY changed)
    Q_PROPERTY(int receivedPackets READ receivedPackets NOTIFY changed)
    Q_PROPERTY(int totalPackets READ totalPackets NOTIFY changed)
    Q_PROPERTY(int recommendedBitrateMbps READ recommendedBitrateMbps NOTIFY changed)
    Q_PROPERTY(QString recommendationText READ recommendationText NOTIFY changed)
    Q_PROPERTY(bool helperMissing READ helperMissing NOTIFY changed)
    Q_PROPERTY(int eclipseHudLevel READ eclipseHudLevel WRITE setEclipseHudLevel NOTIFY hudLevelChanged)

public:
    explicit EclipseNetTest(QObject* parent = nullptr);
    ~EclipseNetTest() override;

    bool running() const { return m_Running; }
    int progress() const { return m_Progress; }
    QString phase() const { return m_Phase; }
    QString statusMessage() const { return m_StatusMessage; }
    double pingMs() const { return m_PingMs; }
    double jitterMs() const { return m_JitterMs; }
    double lossPct() const { return m_LossPct; }
    double bandwidthMbps() const { return m_BandwidthMbps; }
    int receivedPackets() const { return m_ReceivedPackets; }
    int totalPackets() const { return m_TotalPackets; }
    int recommendedBitrateMbps() const { return m_RecommendedBitrateMbps; }
    QString recommendationText() const { return m_RecommendationText; }
    bool helperMissing() const { return m_HelperMissing; }

    Q_INVOKABLE void start(const QString& host);
    Q_INVOKABLE void cancel();

    int eclipseHudLevel() const;
    void setEclipseHudLevel(int level);

signals:
    void changed();
    void hudLevelChanged();

private:
    void runWorker(const QString& host);
    void postUpdate(std::function<void()> fn);

    std::atomic<bool> m_Cancel { false };
    std::thread m_Worker;

    bool m_Running = false;
    bool m_HelperMissing = false;
    int m_Progress = 0;
    QString m_Phase = "idle";
    QString m_StatusMessage = "Pronto para testar a conexão com o Solaris (UDP 48100).";
    double m_PingMs = 0.0;
    double m_JitterMs = 0.0;
    double m_LossPct = 0.0;
    double m_BandwidthMbps = 0.0;
    int m_ReceivedPackets = 0;
    int m_TotalPackets = 0;
    int m_RecommendedBitrateMbps = 0;
    QString m_RecommendationText;
};

#include "eclipsenettest.h"

#include <QHostAddress>
#include <QHostInfo>
#include <QMetaObject>
#include <QSettings>
#include <QTimer>

#include <algorithm>
#include <chrono>
#include <cmath>
#include <cstdio>
#include <cstring>
#include <functional>

#ifdef Q_OS_WIN32
#ifndef WIN32_LEAN_AND_MEAN
#define WIN32_LEAN_AND_MEAN
#endif
#ifndef NOMINMAX
#define NOMINMAX
#endif
#include <WinSock2.h>
#include <WS2tcpip.h>
using eclipse_sock_t = SOCKET;
static inline void closeSock(eclipse_sock_t s) { closesocket(s); }
static inline bool isBadSock(eclipse_sock_t s) { return s == INVALID_SOCKET; }
#else
#include <arpa/inet.h>
#include <netdb.h>
#include <poll.h>
#include <sys/socket.h>
#include <unistd.h>
using eclipse_sock_t = int;
static inline void closeSock(eclipse_sock_t s) { close(s); }
static inline bool isBadSock(eclipse_sock_t s) { return s < 0; }
#endif

namespace {
constexpr uint16_t kHelperPort = 48100;
constexpr uint32_t kStepDurationMs = 900;
constexpr uint32_t kPacketSize = 1200;
constexpr uint32_t kStepsKbps[] = { 20000, 50000, 80000, 120000, 200000, 350000, 500000 };
constexpr int kStepCount = static_cast<int>(sizeof(kStepsKbps) / sizeof(kStepsKbps[0]));

uint64_t steadyUs()
{
    auto now = std::chrono::steady_clock::now().time_since_epoch();
    return static_cast<uint64_t>(std::chrono::duration_cast<std::chrono::microseconds>(now).count());
}

uint32_t readU32Le(const uint8_t* p)
{
    return uint32_t(p[0]) | (uint32_t(p[1]) << 8) | (uint32_t(p[2]) << 16) | (uint32_t(p[3]) << 24);
}

bool waitReadable(eclipse_sock_t sock, int timeoutMs)
{
#ifdef Q_OS_WIN32
    fd_set fds;
    FD_ZERO(&fds);
    FD_SET(sock, &fds);
    timeval tv;
    tv.tv_sec = timeoutMs / 1000;
    tv.tv_usec = (timeoutMs % 1000) * 1000;
    return select(0, &fds, nullptr, nullptr, &tv) > 0;
#else
    pollfd pfd{};
    pfd.fd = sock;
    pfd.events = POLLIN;
    return poll(&pfd, 1, timeoutMs) > 0 && (pfd.revents & POLLIN) != 0;
#endif
}

bool parsePccd(const uint8_t* buf, size_t len, uint32_t* id, uint32_t* seq, uint32_t* total)
{
    if (!buf || len < 16 || std::memcmp(buf, "PCCD", 4) != 0)
        return false;
    if (id) *id = readU32Le(buf + 4);
    if (seq) *seq = readU32Le(buf + 8);
    if (total) *total = readU32Le(buf + 12);
    return true;
}

bool parseDone(const uint8_t* buf, size_t len, uint32_t* id, uint32_t* total)
{
    if (!buf || len < 5 || std::memcmp(buf, "DONE ", 5) != 0)
        return false;
    char tmp[64];
    const size_t n = std::min(len, sizeof(tmp) - 1);
    std::memcpy(tmp, buf, n);
    tmp[n] = '\0';
    unsigned int pid = 0, ptotal = 0;
#ifdef Q_OS_WIN32
    if (sscanf_s(tmp + 5, "%u %u", &pid, &ptotal) == 2) {
#else
    if (std::sscanf(tmp + 5, "%u %u", &pid, &ptotal) == 2) {
#endif
        if (id) *id = pid;
        if (total) *total = ptotal;
        return true;
    }
    return false;
}

bool resolveIpv4(const QString& host, sockaddr_in* out)
{
    std::memset(out, 0, sizeof(*out));
    out->sin_family = AF_INET;
    out->sin_port = htons(kHelperPort);

    const QByteArray utf8 = host.trimmed().toUtf8();
    if (utf8.isEmpty())
        return false;
    if (inet_pton(AF_INET, utf8.constData(), &out->sin_addr) == 1)
        return true;

    addrinfo hints{};
    hints.ai_family = AF_INET;
    hints.ai_socktype = SOCK_DGRAM;
    addrinfo* res = nullptr;
    if (getaddrinfo(utf8.constData(), nullptr, &hints, &res) != 0 || !res)
        return false;

    bool found = false;
    for (addrinfo* it = res; it; it = it->ai_next) {
        if (it->ai_family == AF_INET && it->ai_addrlen >= sizeof(sockaddr_in)) {
            out->sin_addr = reinterpret_cast<sockaddr_in*>(it->ai_addr)->sin_addr;
            found = true;
            break;
        }
    }
    freeaddrinfo(res);
    return found;
}
} // namespace

EclipseNetTest::EclipseNetTest(QObject* parent)
    : QObject(parent)
{
}

EclipseNetTest::~EclipseNetTest()
{
    cancel();
    if (m_Worker.joinable()) {
        m_Worker.join();
    }
}

void EclipseNetTest::postUpdate(std::function<void()> fn)
{
    QMetaObject::invokeMethod(this, [this, fn = std::move(fn)]() {
        fn();
        emit changed();
    }, Qt::QueuedConnection);
}

void EclipseNetTest::start(const QString& host)
{
    if (m_Running) {
        return;
    }
    if (m_Worker.joinable()) {
        m_Worker.join();
    }
    m_Cancel.store(false, std::memory_order_relaxed);
    m_Running = true;
    m_HelperMissing = false;
    m_Progress = 5;
    m_Phase = "pinging";
    m_StatusMessage = QStringLiteral("Enviando PING UDP 48100 para %1...").arg(host);
    m_PingMs = 0.0;
    m_JitterMs = 0.0;
    m_LossPct = 0.0;
    m_BandwidthMbps = 0.0;
    m_ReceivedPackets = 0;
    m_TotalPackets = 0;
    m_RecommendedBitrateMbps = 0;
    m_RecommendationText.clear();
    emit changed();

    m_Worker = std::thread([this, host]() { runWorker(host); });
}

void EclipseNetTest::cancel()
{
    m_Cancel.store(true, std::memory_order_relaxed);
}

int EclipseNetTest::eclipseHudLevel() const
{
    QSettings settings;
    const int lvl = settings.value("eclipse_hud_level", 2).toInt();
    return (lvl >= 1 && lvl <= 3) ? lvl : 2;
}

void EclipseNetTest::setEclipseHudLevel(int level)
{
    const int clamped = (level >= 1 && level <= 3) ? level : 2;
    QSettings settings;
    settings.setValue("eclipse_hud_level", clamped);
    emit hudLevelChanged();
}

void EclipseNetTest::runWorker(const QString& host)
{
    sockaddr_in peer{};
    if (!resolveIpv4(host, &peer)) {
        postUpdate([this]() {
            m_Running = false;
            m_Phase = "error";
            m_Progress = 0;
            m_StatusMessage = QStringLiteral("Não foi possível resolver o endereço do host.");
        });
        return;
    }

    eclipse_sock_t sock = socket(AF_INET, SOCK_DGRAM, IPPROTO_UDP);
    if (isBadSock(sock)) {
        postUpdate([this]() {
            m_Running = false;
            m_Phase = "error";
            m_Progress = 0;
            m_StatusMessage = QStringLiteral("Falha ao abrir socket UDP local.");
        });
        return;
    }

    int rcvBuf = 4 * 1024 * 1024;
    setsockopt(sock, SOL_SOCKET, SO_RCVBUF, reinterpret_cast<const char*>(&rcvBuf), sizeof(rcvBuf));

#ifdef Q_OS_WIN32
    u_long nonblock = 1;
    ioctlsocket(sock, FIONBIO, &nonblock);
#endif

    // 1) PING / PONG latency & jitter
    uint8_t buf[2048];
    double sumMs = 0.0, jitterSum = 0.0, lastMs = -1.0;
    int okPings = 0;

    for (int i = 0; i < 8 && !m_Cancel.load(std::memory_order_relaxed); ++i) {
        char ping[32];
        int plen = std::snprintf(ping, sizeof(ping), "PING %d", i);
        const uint64_t t0 = steadyUs();
        sendto(sock, ping, plen, 0, reinterpret_cast<const sockaddr*>(&peer), sizeof(peer));

        const uint64_t deadline = t0 + 350000ULL;
        while (!m_Cancel.load(std::memory_order_relaxed)) {
            const uint64_t now = steadyUs();
            if (now >= deadline) break;
            if (!waitReadable(sock, 40)) continue;
            sockaddr_in from{};
            int fromLen = sizeof(from);
            int n = recvfrom(sock, reinterpret_cast<char*>(buf), sizeof(buf) - 1, 0,
                             reinterpret_cast<sockaddr*>(&from), &fromLen);
            if (n > 0) {
                buf[n] = '\0';
                if (std::strncmp(reinterpret_cast<const char*>(buf), "PONG", 4) == 0) {
                    const double ms = static_cast<double>(steadyUs() - t0) / 1000.0;
                    sumMs += ms;
                    if (lastMs >= 0.0) jitterSum += std::abs(ms - lastMs);
                    lastMs = ms;
                    ++okPings;
                    break;
                }
            }
        }
        std::this_thread::sleep_for(std::chrono::milliseconds(20));
    }

    if (m_Cancel.load(std::memory_order_relaxed)) {
        closeSock(sock);
        postUpdate([this]() {
            m_Running = false;
            m_Phase = "cancelled";
            m_StatusMessage = QStringLiteral("Teste cancelado.");
        });
        return;
    }

    if (okPings == 0) {
        closeSock(sock);
        postUpdate([this]() {
            m_Running = false;
            m_HelperMissing = true;
            m_Phase = "no_helper";
            m_Progress = 0;
            m_StatusMessage = QStringLiteral("Solaris Network Helper (UDP 48100) não respondeu.");
        });
        return;
    }

    const double avgPing = sumMs / okPings;
    const double avgJitter = okPings > 1 ? jitterSum / (okPings - 1) : 0.0;
    postUpdate([this, avgPing, avgJitter]() {
        m_PingMs = avgPing;
        m_JitterMs = avgJitter;
        m_Progress = 18;
        m_Phase = "testing";
        m_StatusMessage = QStringLiteral("Medindo banda útil até o Solaris...");
    });

    // 2) Throughput ladder
    uint32_t bestKbps = 0;
    double bestMbps = 0.0;
    double lastLoss = 0.0;
    int lastRx = 0, lastTotal = 0;
    uint32_t nextId = 1;

    for (int i = 0; i < kStepCount && !m_Cancel.load(std::memory_order_relaxed); ++i) {
        const uint32_t kbps = kStepsKbps[i];
        const uint32_t id = nextId++;

        char req[64];
        int reqLen = std::snprintf(req, sizeof(req), "TEST %u %u %u %u", id, kbps, kStepDurationMs, kPacketSize);
        sendto(sock, req, reqLen, 0, reinterpret_cast<const sockaddr*>(&peer), sizeof(peer));

        uint64_t rx = 0, bytes = 0;
        uint32_t expectedTotal = 0;
        bool haveDone = false;
        uint64_t firstUs = 0, lastUs = 0;
        const uint64_t startUs = steadyUs();
        const uint64_t deadlineUs = startUs + (kStepDurationMs + 1600ULL) * 1000ULL;

        while (!m_Cancel.load(std::memory_order_relaxed) && !haveDone) {
            if (steadyUs() >= deadlineUs) break;
            if (!waitReadable(sock, 50)) continue;
            for (;;) {
                sockaddr_in from{};
                int fromLen = sizeof(from);
                int n = recvfrom(sock, reinterpret_cast<char*>(buf), sizeof(buf), 0,
                                 reinterpret_cast<sockaddr*>(&from), &fromLen);
                if (n <= 0) break;

                uint32_t pid = 0, pseq = 0, ptotal = 0;
                if (parseDone(buf, static_cast<size_t>(n), &pid, &ptotal)) {
                    if (pid == id) {
                        expectedTotal = ptotal;
                        haveDone = true;
                        break;
                    }
                    continue;
                }
                if (!parsePccd(buf, static_cast<size_t>(n), &pid, &pseq, &ptotal) || pid != id)
                    continue;
                const uint64_t now = steadyUs();
                if (!firstUs) firstUs = now;
                lastUs = now;
                ++rx;
                bytes += static_cast<uint64_t>(n);
                if (ptotal > expectedTotal) expectedTotal = ptotal;
            }
        }

        const double elapsedS = (firstUs && lastUs > firstUs)
            ? std::max(0.05, static_cast<double>(lastUs - firstUs) / 1e6)
            : static_cast<double>(kStepDurationMs) / 1000.0;
        const double mbps = (static_cast<double>(bytes) * 8.0) / elapsedS / 1e6;
        const uint32_t denom = expectedTotal > rx ? expectedTotal : static_cast<uint32_t>(std::max<uint64_t>(1, rx));
        const double loss = expectedTotal > rx ? (static_cast<double>(expectedTotal - rx) * 100.0 / denom) : 0.0;
        const bool passed = (rx > 0) && (loss <= 2.0) && (mbps >= (kbps / 1000.0) * 0.78);

        lastRx = static_cast<int>(rx);
        lastTotal = static_cast<int>(denom);
        lastLoss = loss;
        if (mbps > bestMbps) bestMbps = mbps;
        if (passed) bestKbps = kbps;

        const int pct = 18 + ((i + 1) * 82) / kStepCount;
        postUpdate([this, pct, bestMbps, loss, lastRx, lastTotal, kbps]() {
            m_Progress = pct;
            m_BandwidthMbps = bestMbps;
            m_LossPct = loss;
            m_ReceivedPackets = lastRx;
            m_TotalPackets = lastTotal;
            m_StatusMessage = QStringLiteral("Testando patamar de %1 Mbps...").arg(kbps / 1000);
        });

        if (!passed) break;
        std::this_thread::sleep_for(std::chrono::milliseconds(150));
    }

    closeSock(sock);

    int recMbps = 40;
    QString recText = QStringLiteral("HEVC · 40 Mbps · Wi-Fi Estável");
    if (bestKbps >= 350000) {
        recMbps = 500;
        recText = QStringLiteral("Aprovado para PyroWave 500 Mbps e 4K HDR");
    } else if (bestKbps >= 200000) {
        recMbps = 285;
        recText = QStringLiteral("Aprovado para PyroWave 285 Mbps ou 4K HDR 120 Mbps");
    } else if (bestKbps >= 120000) {
        recMbps = 120;
        recText = QStringLiteral("Aprovado para 4K HDR Cinema (120 Mbps HEVC/AV1)");
    } else if (bestKbps >= 80000) {
        recMbps = 80;
        recText = QStringLiteral("Aprovado para 1440p/4K 60 FPS (80 Mbps HEVC)");
    } else if (bestKbps >= 50000) {
        recMbps = 50;
        recText = QStringLiteral("Aprovado para 1440p 60 FPS (50 Mbps HEVC)");
    }

    postUpdate([this, bestMbps, lastLoss, lastRx, lastTotal, recMbps, recText]() {
        m_Running = false;
        m_Phase = m_Cancel.load(std::memory_order_relaxed) ? "cancelled" : "done";
        m_Progress = m_Cancel.load(std::memory_order_relaxed) ? m_Progress : 100;
        m_BandwidthMbps = bestMbps;
        m_LossPct = lastLoss;
        m_ReceivedPackets = lastRx;
        m_TotalPackets = lastTotal;
        m_RecommendedBitrateMbps = recMbps;
        m_RecommendationText = recText;
        m_StatusMessage = m_Cancel.load(std::memory_order_relaxed)
            ? QStringLiteral("Teste cancelado.")
            : QStringLiteral("Conexão excelente — %1").arg(recText);
    });
}

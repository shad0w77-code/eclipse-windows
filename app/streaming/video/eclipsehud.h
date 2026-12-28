#pragma once

#include <QColor>
#include <QFont>
#include <QFontMetricsF>
#include <QImage>
#include <QLinearGradient>
#include <QPainter>
#include <QPainterPath>
#include <QRectF>
#include <QString>

#include <algorithm>
#include <array>
#include <cmath>
#include <cstdio>
#include <cstring>

#include "SDL_compat.h"

namespace EclipseHud {

constexpr int kModeOff = 0;
constexpr int kModeMinimal = 1;
constexpr int kModeCompact = 2;   // ALWAYS centered at top!
constexpr int kModeDetailed = 3;

struct StatsSnapshot {
    bool valid = false;
    double fps = 0.0;
    double incomingFps = 0.0;
    double targetFps = 60.0;
    int rttMs = 0;
    int rttVarianceMs = 0;
    double hostLatencyMs = -1.0;
    double decodeMs = 0.0;
    double renderMs = 0.0;
    double bitrateMbps = 0.0;
    double targetBitrateMbps = 0.0;
    double lossPct = 0.0;
    uint32_t lostPackets = 0;
    int width = 0;
    int height = 0;
    int refreshRate = 0;
    QString codecName;
    bool hdr = false;
    bool vrrActive = false;
    double totalLatencyMs = 0.0;
    int sampleCount = 0;
    std::array<float, 30> frametimesMs {};
};

inline void drawGlowDot(QPainter& p, qreal cx, qreal cy, qreal r, const QColor& col)
{
    QColor outer = col;
    outer.setAlpha(44);
    p.setPen(Qt::NoPen);
    p.setBrush(outer);
    p.drawEllipse(QPointF(cx, cy), r * 2.3, r * 2.3);

    QColor mid = col;
    mid.setAlpha(98);
    p.setBrush(mid);
    p.drawEllipse(QPointF(cx, cy), r * 1.45, r * 1.45);

    p.setBrush(col);
    p.drawEllipse(QPointF(cx, cy), r, r);
}

inline qreal drawPillRight(QPainter& p, qreal rightX, qreal topY, qreal h,
                           const QString& text, const QColor& bg,
                           const QColor& stroke, const QColor& fg,
                           const QFont& font)
{
    p.setFont(font);
    QFontMetricsF fm(font);
    const qreal w = fm.horizontalAdvance(text) + 16.0;
    const QRectF r(rightX - w, topY, w, h);

    p.setBrush(bg);
    p.setPen(QPen(stroke, 1.0));
    p.drawRoundedRect(r, h * 0.5, h * 0.5);

    p.setPen(fg);
    p.drawText(r, Qt::AlignCenter, text);
    return w;
}

inline void drawGlassCard(QPainter& p, const QRectF& rect, qreal radius,
                          const QColor& top, const QColor& bot, const QColor& rim)
{
    QLinearGradient grad(rect.topLeft(), rect.bottomLeft());
    grad.setColorAt(0.0, top);
    grad.setColorAt(1.0, bot);
    p.setBrush(grad);
    p.setPen(QPen(rim, 1.1));
    p.drawRoundedRect(rect.adjusted(0.5, 0.5, -0.5, -0.5), radius, radius);
}

inline QString shortCodec(const QString& raw)
{
    if (raw.contains("PyroWave", Qt::CaseInsensitive)) return "PyroWave";
    if (raw.contains("AV1", Qt::CaseInsensitive)) return "AV1";
    if (raw.contains("HEVC", Qt::CaseInsensitive) || raw.contains("H.265", Qt::CaseInsensitive)) return "HEVC";
    if (raw.contains("H.264", Qt::CaseInsensitive)) return "H.264";
    return raw.isEmpty() ? "AUTO" : raw.left(8);
}

inline SDL_Surface* qImageToSdlSurface(const QImage& img)
{
    if (img.isNull()) return nullptr;
    QImage argb = img.convertToFormat(QImage::Format_ARGB32);
    SDL_Surface* surface = SDL_CreateRGBSurfaceWithFormat(
        0, argb.width(), argb.height(), 32, SDL_PIXELFORMAT_ARGB8888);
    if (!surface) return nullptr;

    for (int y = 0; y < argb.height(); ++y) {
        std::memcpy(static_cast<uint8_t*>(surface->pixels) + y * surface->pitch,
                    argb.constScanLine(y),
                    static_cast<size_t>(argb.width()) * 4);
    }
    return surface;
}

inline SDL_Surface* renderSurface(int mode, const StatsSnapshot& s, int outputWidth, int outputHeight)
{
    if (mode <= kModeOff) return nullptr;

    // 4K displays get crisp 2x scaling (matching Eclipse PS5); 1440p gets 1.25x.
    const qreal scale = outputWidth >= 3000 || outputHeight >= 2000 ? 2.0
                      : outputHeight >= 1350 ? 1.25 : 1.0;

    int logW = 680;
    int logH = 40;
    if (mode == kModeMinimal) {
        logW = s.hdr ? 278 : 236;
        logH = 40;
    } else if (mode == kModeDetailed) {
        logW = 540;
        logH = 212;
    }

    QImage img((std::max)(1, int(std::lround(logW * scale))),
               (std::max)(1, int(std::lround(logH * scale))),
               QImage::Format_ARGB32_Premultiplied);
    img.fill(Qt::transparent);

    QPainter p(&img);
    p.setRenderHint(QPainter::Antialiasing, true);
    p.setRenderHint(QPainter::TextAntialiasing, true);
    p.scale(scale, scale);

    const QColor cardTop(13, 20, 36, 232);
    const QColor cardBot(7, 11, 22, 242);
    const QColor cardRim(68, 92, 134, 202);
    const QColor tileTop(22, 33, 56, 224);
    const QColor tileBot(15, 24, 42, 232);
    const QColor tileRim(52, 72, 108, 178);

    const QColor white(248, 250, 252);
    const QColor muted(148, 163, 184);
    const QColor cyan(56, 224, 244);
    const QColor okCol(74, 222, 128);
    const QColor warnCol(251, 191, 36);
    const QColor badCol(248, 113, 113);
    const QColor divider(56, 76, 110, 165);

    const double totalMs = s.totalLatencyMs > 0.0
        ? s.totalLatencyMs
        : ((std::max)(0.0, s.hostLatencyMs) + s.rttMs * 0.5 + s.decodeMs + s.renderMs);
    const bool dropWarn = s.lossPct > 0.5;
    const bool fpsWarn = (s.targetFps > 0 && s.fps + 3.0 < s.targetFps) || s.rttMs > 20 || totalMs > 30.0;
    const QColor health = dropWarn ? badCol : fpsWarn ? warnCol : okCol;

    QFont fHero("Segoe UI", 24, QFont::Bold);
    QFont fVal("Segoe UI", 12, QFont::DemiBold);
    QFont fBar("Segoe UI", 11, QFont::DemiBold);
    QFont fLbl("Segoe UI", 8, QFont::Medium);
    QFont fChip("Segoe UI", 8, QFont::Bold);
    fHero.setStyleStrategy(QFont::PreferAntialias);
    fVal.setStyleStrategy(QFont::PreferAntialias);
    fBar.setStyleStrategy(QFont::PreferAntialias);
    fLbl.setStyleStrategy(QFont::PreferAntialias);
    fChip.setStyleStrategy(QFont::PreferAntialias);

    const QString codec = shortCodec(s.codecName);

    if (mode == kModeMinimal) {
        drawGlassCard(p, QRectF(0, 0, logW, logH), 20.0, cardTop, cardBot, cardRim);
        drawGlowDot(p, 20, 20, 3.8, s.valid ? health : warnCol);

        p.setFont(fBar);
        p.setPen(white);
        const QString fpsStr = s.valid ? QString::number(s.fps, 'f', 1) : "--";
        p.drawText(QRectF(34, 0, 56, 40), Qt::AlignVCenter | Qt::AlignLeft, fpsStr);
        p.setFont(fLbl);
        p.setPen(muted);
        p.drawText(QRectF(72, 1, 32, 40), Qt::AlignVCenter | Qt::AlignLeft, "FPS");

        p.setPen(QPen(divider, 1.0));
        p.drawLine(108, 10, 108, 30);

        p.setFont(fBar);
        p.setPen(s.valid ? white : muted);
        const QString msStr = s.valid ? QString("~%1 ms").arg(qRound(totalMs)) : "~-- ms";
        p.drawText(QRectF(118, 0, 96, 40), Qt::AlignVCenter | Qt::AlignLeft, msStr);

        if (s.hdr) {
            drawPillRight(p, logW - 10, 9, 22, "HDR",
                          QColor(72, 46, 14, 232), QColor(245, 158, 11, 185), QColor(252, 211, 77), fChip);
        }
        return qImageToSdlSurface(img);
    }

    if (mode == kModeCompact) {
        drawGlassCard(p, QRectF(0, 0, logW, logH), 14.0, cardTop, cardBot, cardRim);
        drawGlowDot(p, 20, 20, 3.8, s.valid ? health : warnCol);

        qreal rx = logW - 12;
        if (s.hdr) {
            rx -= drawPillRight(p, rx, 9, 22, "HDR",
                                QColor(72, 46, 14, 232), QColor(245, 158, 11, 185), QColor(252, 211, 77), fChip) + 6;
        }
        drawPillRight(p, rx, 9, 22, codec,
                      QColor(14, 58, 78, 232), QColor(34, 211, 238, 175), QColor(103, 232, 249), fChip);

        p.setFont(fBar);
        p.setPen(white);
        p.drawText(QRectF(34, 0, 72, 40), Qt::AlignVCenter | Qt::AlignLeft,
                   s.valid ? QString("%1 FPS").arg(qRound(s.fps)) : "-- FPS");

        p.setPen(QPen(divider, 1.0));
        p.drawLine(108, 10, 108, 30);
        p.setPen(white);
        const double mbps = s.bitrateMbps > 0.1 ? s.bitrateMbps : s.targetBitrateMbps;
        p.drawText(QRectF(120, 0, 92, 40), Qt::AlignVCenter | Qt::AlignLeft,
                   s.valid ? QString("%1 Mbps").arg(qRound(mbps)) : "-- Mbps");

        p.setPen(QPen(divider, 1.0));
        p.drawLine(216, 10, 216, 30);
        p.setPen(white);
        p.drawText(QRectF(228, 0, 102, 40), Qt::AlignVCenter | Qt::AlignLeft,
                   s.valid ? QString("Rede %1 ms").arg(s.rttMs) : "Rede --");

        p.setPen(QPen(divider, 1.0));
        p.drawLine(334, 10, 334, 30);
        p.setPen(cyan);
        p.drawText(QRectF(346, 0, 96, 40), Qt::AlignVCenter | Qt::AlignLeft,
                   s.valid ? QString("Dec %1 ms").arg(QString::number(s.decodeMs, 'f', 1)) : "Dec --");

        p.setPen(QPen(divider, 1.0));
        p.drawLine(444, 10, 444, 30);
        p.setPen(dropWarn ? badCol : okCol);
        p.drawText(QRectF(456, 0, 102, 40), Qt::AlignVCenter | Qt::AlignLeft,
                   s.valid ? QString("Perda %1%").arg(QString::number(s.lossPct, 'f', 1)) : "Perda --");

        return qImageToSdlSurface(img);
    }

    // Mode 3: Detailed rounded glass HUD (540 x 212 px)
    drawGlassCard(p, QRectF(0, 0, logW, logH), 16.0, cardTop, cardBot, cardRim);

    // Top cyan accent line
    QLinearGradient accentGrad(18, 0, logW - 18, 0);
    accentGrad.setColorAt(0.0, QColor(34, 211, 238, 238));
    accentGrad.setColorAt(1.0, QColor(56, 189, 248, 238));
    p.setPen(QPen(QBrush(accentGrad), 2.2, Qt::SolidLine, Qt::RoundCap));
    p.drawLine(QPointF(18, 1.5), QPointF(logW - 18, 1.5));

    // Hero FPS
    drawGlowDot(p, 24, 33, 4.5, s.valid ? health : warnCol);
    p.setFont(fHero);
    p.setPen(white);
    const QString heroFps = s.valid ? QString::number(s.fps, 'f', 1) : "--.-";
    QFontMetricsF fmHero(fHero);
    p.drawText(QPointF(38, 44), heroFps);
    const qreal heroW = fmHero.horizontalAdvance(heroFps);

    p.setFont(fLbl);
    p.setPen(cyan);
    p.drawText(QPointF(46 + heroW, 27), "FPS");
    p.setPen(muted);
    p.drawText(QPointF(46 + heroW, 42),
               s.valid ? QString("%1 rede").arg(QString::number(s.incomingFps, 'f', 1)) : "aguardando");

    // Right status pills
    qreal pillRx = logW - 14;
    if (s.hdr) {
        pillRx -= drawPillRight(p, pillRx, 20, 24, "HDR",
                                QColor(72, 46, 14, 232), QColor(245, 158, 11, 188), QColor(252, 211, 77), fChip) + 6;
    }
    pillRx -= drawPillRight(p, pillRx, 20, 24, codec,
                            QColor(14, 58, 78, 232), QColor(34, 211, 238, 178), QColor(103, 232, 249), fChip) + 6;
    const QString resLabel = s.height >= 2000 ? "4K" : s.height >= 1350 ? "1440p" : s.height > 0 ? "1080p" : "";
    if (!resLabel.isEmpty()) {
        const int hz = s.refreshRate > 0 ? s.refreshRate : qRound(s.targetFps);
        drawPillRight(p, pillRx, 20, 24, QString("%1 %2Hz").arg(resLabel).arg(hz),
                      QColor(28, 40, 66, 232), QColor(72, 92, 130, 195), QColor(203, 213, 225), fChip);
    }

    p.setPen(QPen(QColor(46, 64, 98, 155), 1.0));
    p.drawLine(14, 58, logW - 14, 58);

    // 4 equal telemetry tiles
    const qreal tileW = 122, tileH = 58, tileY = 67, tileGap = 8;
    for (int i = 0; i < 4; ++i) {
        drawGlassCard(p, QRectF(14 + i * (tileW + tileGap), tileY, tileW, tileH),
                      10.0, tileTop, tileBot, tileRim);
    }

    // Tile 1: DECODE
    p.setFont(fLbl); p.setPen(muted); p.drawText(QPointF(24, 83), "DECODE");
    p.setFont(fVal); p.setPen(white);
    p.drawText(QPointF(24, 104), s.valid ? QString("%1 ms").arg(QString::number(s.decodeMs, 'f', 2)) : "-- ms");
    p.setFont(fLbl); p.setPen(muted);
    p.drawText(QPointF(24, 118), s.valid ? QString("GPU %1 ms").arg(QString::number(s.renderMs, 'f', 2)) : "--");

    // Tile 2: REDE
    p.setFont(fLbl); p.setPen(muted); p.drawText(QPointF(154, 83), "REDE");
    p.setFont(fVal); p.setPen(white);
    p.drawText(QPointF(154, 104), s.valid ? QString("%1 ms").arg(s.rttMs) : "-- ms");
    p.setFont(fLbl); p.setPen(muted);
    p.drawText(QPointF(154, 118), s.valid ? QString("jitter %1 ms").arg(s.rttVarianceMs) : "--");

    // Tile 3: BANDA
    p.setFont(fLbl); p.setPen(muted); p.drawText(QPointF(284, 83), "BANDA");
    p.setFont(fVal); p.setPen(white);
    const double mbps = s.bitrateMbps > 0.1 ? s.bitrateMbps : s.targetBitrateMbps;
    p.drawText(QPointF(284, 104), s.valid ? QString("%1 Mbps").arg(qRound(mbps)) : "-- Mbps");
    p.setFont(fLbl); p.setPen(muted);
    p.drawText(QPointF(284, 118), s.vrrActive ? "VRR ativo" : "V-Sync / Paced");

    // Tile 4: PERDA
    p.setFont(fLbl); p.setPen(muted); p.drawText(QPointF(414, 83), "PERDA");
    p.setFont(fVal); p.setPen(dropWarn ? badCol : okCol);
    p.drawText(QPointF(414, 104), s.valid ? QString("%1%").arg(QString::number(s.lossPct, 'f', 1)) : "--%");
    p.setFont(fLbl); p.setPen(muted);
    p.drawText(QPointF(414, 118), QString("%1 pacotes").arg(s.lostPackets));

    // Smooth frametime area graph
    const QRectF gRect(14, 133, logW - 28, 66);
    p.setBrush(QColor(10, 17, 32, 210));
    p.setPen(QPen(QColor(50, 70, 107, 135), 1.0));
    p.drawRoundedRect(gRect, 10.0, 10.0);

    p.setFont(fLbl); p.setPen(muted);
    p.drawText(QPointF(24, 147), "FRAMETIME · 30 s");
    p.setPen(health);
    p.drawText(QRectF(gRect.right() - 120, 136, 110, 16), Qt::AlignRight | Qt::AlignVCenter,
               s.valid ? QString("total ~%1 ms").arg(qRound(totalMs)) : "coletando");

    const qreal pLeft = gRect.left() + 8;
    const qreal pRight = gRect.right() - 8;
    const qreal pTop = gRect.top() + 22;
    const qreal pBot = gRect.bottom() - 6;
    const qreal pW = pRight - pLeft;
    const qreal pH = pBot - pTop;

    const double maxMs = 42.0;
    const double targetMs = 1000.0 / (std::max)(30.0, s.targetFps);
    const qreal refY = pBot - (std::min)(1.0, targetMs / maxMs) * pH;
    QPen dashPen(QColor(148, 163, 184, 100), 1.0, Qt::DashLine);
    p.setPen(dashPen);
    p.drawLine(QPointF(pLeft, refY), QPointF(pRight, refY));

    if (s.sampleCount >= 2) {
        QPainterPath linePath, areaPath;
        QPointF lastPt(pLeft, pBot);
        const int start = 30 - s.sampleCount;
        for (int i = 0; i < s.sampleCount; ++i) {
            const double v = (std::max)(0.0, static_cast<double>(s.frametimesMs[start + i]));
            const qreal x = pLeft + (qreal(i) / (s.sampleCount - 1)) * pW;
            const qreal y = pBot - (std::min)(1.0, v / maxMs) * pH;
            if (i == 0) {
                linePath.moveTo(x, y);
                areaPath.moveTo(x, pBot);
                areaPath.lineTo(x, y);
            } else {
                linePath.lineTo(x, y);
                areaPath.lineTo(x, y);
            }
            lastPt = QPointF(x, y);
        }
        areaPath.lineTo(lastPt.x(), pBot);
        areaPath.closeSubpath();

        QLinearGradient areaGrad(0, pTop, 0, pBot);
        QColor topA = health; topA.setAlpha(95);
        QColor botA = health; botA.setAlpha(6);
        areaGrad.setColorAt(0.0, topA);
        areaGrad.setColorAt(1.0, botA);
        p.setBrush(areaGrad);
        p.setPen(Qt::NoPen);
        p.drawPath(areaPath);

        p.setBrush(Qt::NoBrush);
        p.setPen(QPen(health, 2.0, Qt::SolidLine, Qt::RoundCap, Qt::RoundJoin));
        p.drawPath(linePath);

        drawGlowDot(p, lastPt.x(), lastPt.y(), 2.6, health);
    }

    return qImageToSdlSurface(img);
}

} // namespace EclipseHud

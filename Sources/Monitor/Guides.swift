import SwiftUI

// Guias de enquadramento: só desenho sobre a imagem. O arquivo gravado não muda
// (para gerar o recorte, use Exportar na biblioteca).

struct FrameGuide: Identifiable, Hashable {
    let id: String
    let label: String
    let detail: String
    let ratio: Double // largura / altura; 0 = sem guia; -1 = personalizada
}

enum Guides {
    static let all: [FrameGuide] = [
        FrameGuide(id: "off", label: "Sem guia", detail: "", ratio: 0),
        FrameGuide(id: "2.76", label: "2.76:1", detail: "Ultra Panavision 70", ratio: 2.76),
        FrameGuide(id: "2.39", label: "2.39:1", detail: "Scope, cinema anamórfico atual", ratio: 2.39),
        FrameGuide(id: "2.35", label: "2.35:1", detail: "Scope clássico", ratio: 2.35),
        FrameGuide(id: "2.20", label: "2.20:1", detail: "70 mm (Todd-AO)", ratio: 2.20),
        FrameGuide(id: "2.00", label: "2.00:1", detail: "Univisium, comum em séries", ratio: 2.0),
        FrameGuide(id: "1.90", label: "1.90:1", detail: "IMAX digital / DCI cheio", ratio: 1.90),
        FrameGuide(id: "1.85", label: "1.85:1", detail: "Flat, cinema americano", ratio: 1.85),
        FrameGuide(id: "1.78", label: "16:9", detail: "TV e YouTube", ratio: 16.0 / 9.0),
        FrameGuide(id: "1.66", label: "1.66:1", detail: "Cinema europeu", ratio: 1.66),
        FrameGuide(id: "1.50", label: "3:2", detail: "Fotografia 35 mm", ratio: 1.5),
        FrameGuide(id: "1.43", label: "1.43:1", detail: "IMAX 70 mm", ratio: 1.43),
        FrameGuide(id: "1.37", label: "1.37:1", detail: "Academy, cinema clássico", ratio: 1.37),
        FrameGuide(id: "1.33", label: "4:3", detail: "TV antiga, look de época", ratio: 4.0 / 3.0),
        FrameGuide(id: "1.00", label: "1:1", detail: "Quadrado", ratio: 1),
        FrameGuide(id: "0.80", label: "4:5", detail: "Feed do Instagram", ratio: 0.8),
        FrameGuide(id: "0.56", label: "9:16", detail: "Reels, TikTok, Stories", ratio: 9.0 / 16.0),
        FrameGuide(id: "custom", label: "Personalizada", detail: "Você escolhe a proporção", ratio: -1),
    ]

    static func guide(_ id: String) -> FrameGuide? { all.first { $0.id == id } }

    static func ratio(_ id: String, custom: Double) -> Double {
        guard let g = guide(id) else { return 0 }
        return g.ratio < 0 ? custom : g.ratio
    }

    static func label(_ id: String, custom: Double) -> String {
        guard let g = guide(id) else { return "" }
        if g.ratio < 0 { return String(format: "%.2f:1", custom).replacingOccurrences(of: ".", with: ",") }
        return g.label
    }

    static func fit(_ rect: CGRect, ratio: Double) -> CGRect {
        guard ratio > 0, rect.height > 0 else { return rect }
        let r = rect.width / rect.height
        if r > ratio {
            let w = rect.height * ratio
            return CGRect(x: rect.midX - w / 2, y: rect.minY, width: w, height: rect.height)
        }
        let h = rect.width / ratio
        return CGRect(x: rect.minX, y: rect.midY - h / 2, width: rect.width, height: h)
    }

    static func contentRect(in size: CGSize, video: CGSize) -> CGRect {
        guard video.width > 0, video.height > 0 else { return CGRect(origin: .zero, size: size) }
        let s = min(size.width / video.width, size.height / video.height)
        let w = video.width * s, h = video.height * s
        return CGRect(x: (size.width - w) / 2, y: (size.height - h) / 2, width: w, height: h)
    }
}

struct GuidesOverlay: View {
    let prefs: Prefs
    let videoSize: CGSize
    var focusPoint: CGPoint?

    var body: some View {
        Canvas { ctx, size in
            let img = Guides.contentRect(in: size, video: videoSize)
            let opacity = prefs.guideOpacity
            let mainRatio = Guides.ratio(prefs.guideID, custom: prefs.customRatio)
            let frame = mainRatio > 0 ? Guides.fit(img, ratio: mainRatio) : img

            if mainRatio > 0 {
                var matte = Path()
                matte.addRect(img)
                matte.addRect(frame)
                ctx.fill(matte, with: .color(.black.opacity(opacity)), style: FillStyle(eoFill: true))
                ctx.stroke(Path(frame.insetBy(dx: 0.5, dy: 0.5)), with: .color(.white.opacity(0.75)), lineWidth: 1)
                let t = Text(Guides.label(prefs.guideID, custom: prefs.customRatio)).font(.rounded(11, .medium)).foregroundColor(.white.opacity(0.8))
                ctx.draw(t, at: CGPoint(x: frame.minX + 8, y: frame.minY + 8), anchor: .topLeading)
            }

            let second = Guides.ratio(prefs.secondGuideID, custom: prefs.customRatio)
            if second > 0 && prefs.secondGuideID != prefs.guideID {
                let f2 = Guides.fit(frame, ratio: second)
                ctx.stroke(Path(f2), with: .color(Theme.accent.opacity(0.9)), style: StrokeStyle(lineWidth: 1, dash: [6, 5]))
                let t = Text(Guides.label(prefs.secondGuideID, custom: prefs.customRatio)).font(.rounded(11, .medium)).foregroundColor(Theme.accent)
                ctx.draw(t, at: CGPoint(x: f2.maxX - 8, y: f2.maxY - 8), anchor: .bottomTrailing)
            }

            if prefs.safeAreas {
                let action = frame.insetBy(dx: frame.width * 0.035, dy: frame.height * 0.035)
                let title = frame.insetBy(dx: frame.width * 0.05, dy: frame.height * 0.05)
                ctx.stroke(Path(action), with: .color(.white.opacity(0.35)), style: StrokeStyle(lineWidth: 1, dash: [3, 4]))
                ctx.stroke(Path(title), with: .color(.white.opacity(0.5)), lineWidth: 1)
            }

            var grid = Path()
            switch prefs.grid {
            case .none: break
            case .thirds:
                for f in [1.0 / 3.0, 2.0 / 3.0] { addCross(&grid, frame, f) }
            case .golden:
                for f in [0.382, 0.618] { addCross(&grid, frame, f) }
            case .quarters:
                for f in [0.25, 0.5, 0.75] { addCross(&grid, frame, f) }
            case .diagonals:
                grid.move(to: CGPoint(x: frame.minX, y: frame.minY)); grid.addLine(to: CGPoint(x: frame.maxX, y: frame.maxY))
                grid.move(to: CGPoint(x: frame.maxX, y: frame.minY)); grid.addLine(to: CGPoint(x: frame.minX, y: frame.maxY))
            case .crosshair:
                let c = CGPoint(x: frame.midX, y: frame.midY)
                grid.move(to: CGPoint(x: c.x - 14, y: c.y)); grid.addLine(to: CGPoint(x: c.x + 14, y: c.y))
                grid.move(to: CGPoint(x: c.x, y: c.y - 14)); grid.addLine(to: CGPoint(x: c.x, y: c.y + 14))
            }
            ctx.stroke(grid, with: .color(.white.opacity(0.4)), lineWidth: 1)

            if let p = focusPoint {
                let s: CGFloat = 64
                let r = CGRect(x: img.minX + p.x * img.width - s / 2, y: img.minY + p.y * img.height - s / 2, width: s, height: s)
                ctx.stroke(Path(roundedRect: r, cornerRadius: 6), with: .color(Theme.warning), lineWidth: 1.5)
            }
        }
        .allowsHitTesting(false)
    }

    private func addCross(_ p: inout Path, _ r: CGRect, _ f: Double) {
        let x = r.minX + r.width * f
        let y = r.minY + r.height * f
        p.move(to: CGPoint(x: x, y: r.minY)); p.addLine(to: CGPoint(x: x, y: r.maxY))
        p.move(to: CGPoint(x: r.minX, y: y)); p.addLine(to: CGPoint(x: r.maxX, y: y))
    }
}

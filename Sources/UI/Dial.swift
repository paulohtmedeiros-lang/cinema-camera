import SwiftUI

// Régua de ajuste: arrastar para os lados muda o valor, como o anel de uma lente.
// Cada passo dá um toque leve de vibração.

struct Dial: View {
    let values: [Double]
    let current: Double
    var labelEvery = 5
    var disabled = false
    let format: (Double) -> String
    let onChange: (Double) -> Void

    @State private var position: Double = 0
    @State private var dragStart: Double?
    @State private var lastIndex = -1
    private let spacing: CGFloat = 13
    private let haptic = UISelectionFeedbackGenerator()

    init(values: [Double], current: Double, labelEvery: Int = 5, disabled: Bool = false, format: @escaping (Double) -> String, onChange: @escaping (Double) -> Void) {
        self.values = values
        self.current = current
        self.labelEvery = labelEvery
        self.disabled = disabled
        self.format = format
        self.onChange = onChange
    }

    private func nearest(_ v: Double) -> Int {
        guard !values.isEmpty else { return 0 }
        var best = 0
        var d = Double.infinity
        for (i, x) in values.enumerated() where abs(x - v) < d { d = abs(x - v); best = i }
        return best
    }

    var body: some View {
        VStack(spacing: 6) {
            Text(values.isEmpty ? "—" : format(values[min(max(Int(position.rounded()), 0), values.count - 1)]))
                .font(.rounded(26, .semibold))
                .monospacedDigit()
                .foregroundStyle(disabled ? Theme.tertiary : Theme.label)
                .contentTransition(.numericText())
            Canvas { ctx, size in
                let mid = size.width / 2
                guard !values.isEmpty else { return }
                let first = max(0, Int(position - Double(mid / spacing)) - 1)
                let last = min(values.count - 1, Int(position + Double(mid / spacing)) + 1)
                if first <= last {
                    for i in first...last {
                        let x = mid + CGFloat(Double(i) - position) * spacing
                        let fade = 1 - min(1, abs(x - mid) / mid)
                        let major = labelEvery > 0 && i % labelEvery == 0
                        var p = Path()
                        let top = major ? size.height * 0.42 : size.height * 0.6
                        p.move(to: CGPoint(x: x, y: top))
                        p.addLine(to: CGPoint(x: x, y: size.height - 2))
                        ctx.stroke(p, with: .color(.white.opacity(0.15 + 0.6 * fade)), lineWidth: major ? 1.5 : 1)
                        if major && fade > 0.25 {
                            ctx.draw(Text(format(values[i])).font(.rounded(10)).foregroundColor(.white.opacity(0.25 + 0.5 * fade)),
                                     at: CGPoint(x: x, y: size.height * 0.2))
                        }
                    }
                }
                var marker = Path()
                marker.addRoundedRect(in: CGRect(x: mid - 1.5, y: size.height * 0.3, width: 3, height: size.height * 0.7), cornerSize: CGSize(width: 1.5, height: 1.5))
                ctx.fill(marker, with: .color(Theme.warning))
            }
            .frame(height: 48)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { g in
                        guard !disabled, !values.isEmpty else { return }
                        if dragStart == nil { dragStart = position; haptic.prepare() }
                        let p = (dragStart ?? 0) - Double(g.translation.width / spacing)
                        position = min(max(p, 0), Double(values.count - 1))
                        let i = Int(position.rounded())
                        if i != lastIndex {
                            lastIndex = i
                            haptic.selectionChanged()
                            onChange(values[i])
                        }
                    }
                    .onEnded { _ in
                        guard !values.isEmpty else { return }
                        dragStart = nil
                        withAnimation(.easeOut(duration: 0.15)) { position = position.rounded() }
                    }
            )
            .opacity(disabled ? 0.4 : 1)
        }
        .onAppear {
            position = Double(nearest(current))
            lastIndex = Int(position)
        }
        .onChange(of: current) { _, v in
            if dragStart == nil {
                position = Double(nearest(v))
                lastIndex = Int(position)
            }
        }
    }
}

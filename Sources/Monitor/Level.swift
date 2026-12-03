import SwiftUI
import CoreMotion
import AVKit

// Nível do horizonte: usa o sensor de movimento para mostrar se o celular está reto.
final class LevelModel: ObservableObject {
    @Published private(set) var angle: Double = 0 // graus; 0 = nivelado
    private let motion = CMMotionManager()
    private var running = false

    func start() {
        guard !running, motion.isDeviceMotionAvailable else { return }
        running = true
        motion.deviceMotionUpdateInterval = 1.0 / 20.0
        motion.startDeviceMotionUpdates(to: .main) { [weak self] m, _ in
            guard let self, let g = m?.gravity else { return }
            // ângulo da gravidade no plano da tela, comparado ao "para baixo" mais próximo
            let theta = atan2(g.y, g.x) * 180 / .pi
            let err = theta - (theta / 90).rounded() * 90
            if abs(err - self.angle) > 0.05 { self.angle = err }
        }
    }

    func stop() {
        guard running else { return }
        running = false
        motion.stopDeviceMotionUpdates()
        angle = 0
    }
}

struct LevelOverlay: View {
    @EnvironmentObject var level: LevelModel

    var body: some View {
        let ok = abs(level.angle) < 0.7
        let color = ok ? Theme.ok : Color.white
        GeometryReader { g in
            let w = min(g.size.width, g.size.height) * 0.9
            ZStack {
                // marcas fixas nas pontas
                HStack {
                    Rectangle().fill(color.opacity(0.8)).frame(width: 18, height: 2)
                    Spacer()
                    Rectangle().fill(color.opacity(0.8)).frame(width: 18, height: 2)
                }
                .frame(width: w + 50)
                // linha que mostra o horizonte real
                Rectangle()
                    .fill(color.opacity(ok ? 0.95 : 0.7))
                    .frame(width: w, height: ok ? 2 : 1.5)
                    .rotationEffect(.degrees(level.angle))
                Text(String(format: "%.1f°", abs(level.angle)).replacingOccurrences(of: ".", with: ","))
                    .font(.rounded(12, .semibold))
                    .monospacedDigit()
                    .foregroundStyle(color)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Color.black.opacity(0.5), in: RoundedRectangle(cornerRadius: 5))
                    .offset(y: 18)
            }
            .position(x: g.size.width / 2, y: g.size.height / 2)
            .animation(.easeOut(duration: 0.12), value: level.angle)
        }
    }
}

// Botões de volume como disparador (gravar e parar), como na câmera do iPhone.
struct CaptureButtonListener: UIViewRepresentable {
    let enabled: Bool
    let action: () -> Void

    final class Coordinator {
        var action: () -> Void
        var interaction: UIInteraction?
        init(action: @escaping () -> Void) { self.action = action }
    }

    func makeCoordinator() -> Coordinator { Coordinator(action: action) }

    func makeUIView(context: Context) -> UIView {
        let v = UIView(frame: CGRect(x: 0, y: 0, width: 1, height: 1))
        v.backgroundColor = .clear
        if #available(iOS 17.2, *) {
            let coord = context.coordinator
            let i = AVCaptureEventInteraction { event in
                if event.phase == .ended { coord.action() }
            }
            i.isEnabled = enabled
            v.addInteraction(i)
            coord.interaction = i
        }
        return v
    }

    func updateUIView(_ uiView: UIView, context: Context) {
        context.coordinator.action = action
        if #available(iOS 17.2, *), let i = context.coordinator.interaction as? AVCaptureEventInteraction {
            i.isEnabled = enabled
        }
    }
}

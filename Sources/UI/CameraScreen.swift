import SwiftUI
import AVFoundation

// Tela da câmera. Em pé ou deitado, a imagem ocupa o centro; valores em cima,
// ferramentas de um lado e gravação do outro (ou embaixo, em pé).
// Cada parte observa só o que precisa, para a tela não redesenhar à toa.

enum SheetID: String, Identifiable {
    case library, settings, panel
    var id: String { rawValue }
}

struct CameraScreen: View {
    @EnvironmentObject var app: AppModel
    @EnvironmentObject var settings: SettingsStore
    @State private var open: ControlID?
    @State private var sheet: SheetID?
    @State private var showCrash = false

    var body: some View {
        GeometryReader { geo in
            let landscape = geo.size.width > geo.size.height
            ZStack {
                Theme.background.ignoresSafeArea()
                // botão de volume como disparador: criado uma vez só, fora do layout que gira
                CaptureButtonListener(enabled: settings.p.volumeRecord) { app.toggleRecord() }
                    .frame(width: 1, height: 1)
                    .allowsHitTesting(false)
                if landscape {
                    VStack(spacing: 0) {
                        StatusBar(open: open, compact: false, onSelect: select)
                        HStack(spacing: 0) {
                            ToolRail(vertical: true, open: open, onSelect: select)
                                .frame(width: 70)
                            Viewfinder(open: $open)
                            SideRail(vertical: true, sheet: $sheet)
                                .frame(width: 104)
                        }
                    }
                } else {
                    VStack(spacing: 0) {
                        StatusBar(open: open, compact: true, onSelect: select)
                        Viewfinder(open: $open)
                        ToolRail(vertical: false, open: open, onSelect: select)
                            .frame(height: 62)
                        SideRail(vertical: false, sheet: $sheet)
                            .frame(height: 112)
                    }
                }
                ToastStack()
            }
            .sheet(isPresented: $showCrash) {
                CrashReportView(text: app.lastCrash ?? "").preferredColorScheme(.dark)
            }
        }
        .onAppear { if app.lastCrash != nil { showCrash = true } }
        .sheet(item: $sheet) { s in
            Group {
                switch s {
                case .library: LibraryView()
                case .settings: SettingsView()
                case .panel: PanelView()
                }
            }
            .environmentObject(app)
            .environmentObject(app.engine)
            .environmentObject(app.recorder)
            .environmentObject(app.library)
            .environmentObject(app.audio)
            .environmentObject(app.settings)
            .environmentObject(app.scopes)
            .environmentObject(app.level)
            .presentationDetents([.large])
            .preferredColorScheme(.dark)
        }
    }

    private func select(_ id: ControlID) {
        if settings.p.uiMode == .panel && [.iso, .shutter, .ev, .wb, .focus, .format, .audio].contains(id) {
            sheet = .panel
            return
        }
        withAnimation(.spring(response: 0.3, dampingFraction: 0.86)) { open = open == id ? nil : id }
    }
}

// MARK: faixa de valores

struct StatusBar: View {
    let open: ControlID?
    let compact: Bool
    let onSelect: (ControlID) -> Void
    @EnvironmentObject var engine: CameraEngine
    @EnvironmentObject var settings: SettingsStore

    var body: some View {
        let l = engine.live
        let f = engine.format
        let manualExp = l.exposureMode == .custom
        let cells: [(ControlID, String, String, Bool)] = [
            (.format, "Formato", "\(f.resolution.label) · \(f.fps)", true),
            (.iso, manualExp ? "ISO" : "ISO auto", "\(Int(l.iso))", manualExp),
            (.shutter, manualExp ? "Obturador" : "Obturador auto", shutterText(l.shutter, fps: f.fps, angle: settings.p.shutterAsAngle), manualExp),
            (.wb, l.wbMode == .locked ? "Balanço" : "Balanço auto", "\(Int((l.temperature / 50).rounded() * 50))K", l.wbMode == .locked),
            (.focus, "Foco", focusText(l), l.focusMode != .continuousAutoFocus),
        ]
        return VStack(spacing: 0) {
            if compact { TimecodeView(compact: true).frame(height: 34) }
            HStack(spacing: 0) {
                ForEach(cells, id: \.0) { c in
                    Button { onSelect(c.0) } label: { cell(label: c.1, value: c.2, manual: c.3, isOpen: open == c.0) }
                        .buttonStyle(.plain)
                }
                if !compact { TimecodeView(compact: false).frame(maxWidth: .infinity) }
                Button { onSelect(.audio) } label: { AudioCell(compact: compact, isOpen: open == .audio) }
                    .buttonStyle(.plain)
                if !compact { DeviceInfo() }
            }
            .frame(height: compact ? 46 : 52)
        }
        .padding(.horizontal, 6)
        .background(Theme.background)
        .overlay(alignment: .bottom) { Rectangle().fill(Color.white.opacity(0.08)).frame(height: 1) }
    }

    private func focusText(_ l: LiveState) -> String {
        switch l.focusMode {
        case .continuousAutoFocus: return "AF-C"
        case .autoFocus: return "AF-S"
        case .locked: return "MF " + String(format: "%.2f", l.lensPosition).replacingOccurrences(of: ".", with: ",")
        @unknown default: return "AF"
        }
    }

    private func cell(label: String, value: String, manual: Bool, isOpen: Bool) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(label)
                .font(.rounded(11))
                .foregroundStyle(isOpen ? Theme.warning : Theme.secondary)
                .lineLimit(1)
            Text(value)
                .font(.rounded(compact ? 15 : 17, .semibold))
                .monospacedDigit()
                .foregroundStyle(manual ? Theme.label : Theme.label.opacity(0.72))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .padding(.horizontal, compact ? 6 : 12)
        .frame(maxWidth: compact ? .infinity : nil, maxHeight: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityHint("Toque para ajustar")
    }
}

struct TimecodeView: View {
    let compact: Bool
    @EnvironmentObject var app: AppModel
    @EnvironmentObject var recorder: Recorder
    @EnvironmentObject var engine: CameraEngine

    var body: some View {
        let rec = recorder.state == .recording
        let paused = recorder.state == .paused
        HStack(spacing: 8) {
            Circle().fill(rec ? Theme.record : paused ? Theme.warning : Theme.surface3).frame(width: 8, height: 8)
            Text(timecode(recorder.elapsed, fps: engine.format.fps))
                .font(.rounded(compact ? 19 : 22, .medium))
                .monospacedDigit()
                .foregroundStyle(rec ? Theme.record : paused ? Theme.warning : Theme.label.opacity(0.85))
            Text(recorder.state == .idle ? app.nextName : (app.currentClip?.name ?? ""))
                .font(.rounded(12))
                .foregroundStyle(Theme.secondary)
                .lineLimit(1)
            if recorder.droppedLive > 0 {
                Text("\(recorder.droppedLive) perdidos").font(.rounded(11)).foregroundStyle(Theme.warning)
            }
        }
    }
}

struct AudioCell: View {
    let compact: Bool
    let isOpen: Bool
    @EnvironmentObject var audio: AudioMonitor

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Text("Áudio").font(.rounded(11)).foregroundStyle(isOpen ? Theme.warning : Theme.secondary)
                if audio.clipping {
                    Text("CLIP").font(.rounded(10, .bold)).foregroundStyle(.white)
                        .padding(.horizontal, 4).background(Theme.record, in: RoundedRectangle(cornerRadius: 3))
                }
            }
            AudioMeters().frame(width: compact ? 56 : 86)
        }
        .padding(.horizontal, compact ? 8 : 12)
        .frame(maxHeight: .infinity)
        .contentShape(Rectangle())
    }
}

struct DeviceInfo: View {
    @EnvironmentObject var app: AppModel
    var body: some View {
        HStack(spacing: 14) {
            if app.thermal == .serious || app.thermal == .critical {
                Image(systemName: "thermometer.high").foregroundStyle(app.thermal == .critical ? Theme.record : Theme.warning)
            }
            if app.battery >= 0 {
                VStack(alignment: .leading, spacing: 1) {
                    Text("Bateria").font(.rounded(11)).foregroundStyle(Theme.secondary)
                    Text("\(Int(app.battery * 100))%\(app.charging ? " +" : "")").font(.rounded(15, .semibold)).monospacedDigit()
                        .foregroundStyle(app.battery < 0.15 && !app.charging ? Theme.record : Theme.label)
                }
            }
            VStack(alignment: .leading, spacing: 1) {
                Text("Livre").font(.rounded(11)).foregroundStyle(Theme.secondary)
                Text(app.minutesLeft > 999 ? "999+ min" : "\(app.minutesLeft) min").font(.rounded(15, .semibold)).monospacedDigit()
                    .foregroundStyle(app.minutesLeft < 3 ? Theme.record : Theme.label)
            }
        }
        .padding(.horizontal, 12)
    }
}

// MARK: imagem

struct Viewfinder: View {
    @Binding var open: ControlID?
    @EnvironmentObject var app: AppModel
    @EnvironmentObject var settings: SettingsStore
    @State private var pinchStart: CGFloat?

    var body: some View {
        GeometryReader { geo in
            ZStack {
                Color.black
                if let r = app.renderer {
                    MonitorView(renderer: r)
                } else {
                    Text("Este aparelho não conseguiu iniciar o monitor.").foregroundStyle(Theme.secondary)
                }
                GuidesOverlay(prefs: settings.p, videoSize: app.videoSize, focusPoint: app.focusPoint)
                if settings.p.level { LevelOverlay().allowsHitTesting(false) }

                // camada de toque: foco e pinça (fica abaixo da gaveta, para a gaveta rolar livre)
                Color.clear
                    .contentShape(Rectangle())
                    .gesture(
                        SpatialTapGesture().onEnded { v in
                            if open != nil {
                                withAnimation(.spring(response: 0.3, dampingFraction: 0.86)) { open = nil }
                                return
                            }
                            let img = Guides.contentRect(in: geo.size, video: app.videoSize)
                            guard img.contains(v.location) else { return }
                            app.tapFocus(at: CGPoint(x: (v.location.x - img.minX) / img.width, y: (v.location.y - img.minY) / img.height))
                        }
                    )
                    .simultaneousGesture(
                        MagnifyGesture()
                            .onChanged { v in
                                if pinchStart == nil { pinchStart = app.engine.live.zoom }
                                app.engine.setZoom((pinchStart ?? 1) * v.magnification)
                            }
                            .onEnded { _ in pinchStart = nil }
                    )

                Badges().allowsHitTesting(false)
                if settings.p.histogram {
                    HistogramView()
                        .frame(width: 150, height: 58)
                        .padding(10)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
                        .allowsHitTesting(false)
                }
                if let c = app.countdown {
                    Text("\(c)")
                        .font(.rounded(120, .light))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(Color.black.opacity(0.3))
                        .allowsHitTesting(false)
                }
                if let o = open {
                    Drawer(id: o, maxContentHeight: max(140, geo.size.height - 110),
                           close: { withAnimation(.spring(response: 0.3, dampingFraction: 0.86)) { open = nil } })
                        .frame(maxWidth: 560)
                        .padding(10)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
                RecordingFrame().allowsHitTesting(false)
            }
        }
        .clipped()
    }
}

struct RecordingFrame: View {
    @EnvironmentObject var recorder: Recorder
    var body: some View {
        if recorder.state == .recording {
            Rectangle().stroke(Theme.record, lineWidth: 2)
        }
    }
}

struct Badges: View {
    @EnvironmentObject var app: AppModel
    @EnvironmentObject var settings: SettingsStore
    @EnvironmentObject var engine: CameraEngine

    var body: some View {
        HStack(spacing: 6) {
            if app.lookActive {
                badge(settings.p.recordLook ? "Look gravado: \(app.lookName(settings.p))" : "Look no monitor: \(app.lookName(settings.p))", warn: settings.p.recordLook)
            }
            if settings.p.zebra { badge("Zebra \(settings.p.zebraLevel)%") }
            if let d = app.scheduledAt {
                badge("Programada para \(d.formatted(date: .omitted, time: .shortened))")
            }
            if !engine.hasAudio || !settings.p.recordAudio { badge("Sem som", warn: true) }
            if app.pcClients > 0 { badge("PC conectado") }
        }
        .padding(10)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func badge(_ t: String, warn: Bool = false) -> some View {
        Text(t)
            .font(.rounded(12, .medium))
            .foregroundStyle(warn ? Theme.warning : .white)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(Color.black.opacity(0.55), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
    }
}

struct HistogramView: View {
    @EnvironmentObject var scopes: ScopesModel
    var body: some View {
        Canvas { ctx, size in
            let bins = scopes.histogram.map { sqrt($0) }
            let maxV = max(bins.max() ?? 1, 1)
            var p = Path()
            p.move(to: CGPoint(x: 0, y: size.height))
            for (i, v) in bins.enumerated() {
                let x = size.width * CGFloat(i) / CGFloat(max(bins.count - 1, 1))
                p.addLine(to: CGPoint(x: x, y: size.height - CGFloat(v / maxV) * (size.height - 2)))
            }
            p.addLine(to: CGPoint(x: size.width, y: size.height))
            p.closeSubpath()
            ctx.fill(p, with: .color(.white.opacity(0.6)))
            for f in [0.25, 0.5, 0.75] {
                var l = Path()
                l.move(to: CGPoint(x: size.width * f, y: 0))
                l.addLine(to: CGPoint(x: size.width * f, y: size.height))
                ctx.stroke(l, with: .color(.white.opacity(0.12)), lineWidth: 1)
            }
            if scopes.clipHigh > 0.004 { ctx.fill(Path(CGRect(x: size.width - 3, y: 0, width: 3, height: size.height)), with: .color(Theme.record)) }
            if scopes.clipLow > 0.02 { ctx.fill(Path(CGRect(x: 0, y: 0, width: 3, height: size.height)), with: .color(Theme.accent)) }
        }
        .background(Color.black.opacity(0.5), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
    }
}

private struct ContentHeightKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}

struct Drawer: View {
    let id: ControlID
    let maxContentHeight: CGFloat
    let close: () -> Void
    @EnvironmentObject var settings: SettingsStore
    @State private var contentHeight: CGFloat = 120

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(id.title).font(.rounded(17, .semibold))
                Spacer()
                Button { settings.p.hints.toggle() } label: {
                    Image(systemName: settings.p.hints ? "info.circle.fill" : "info.circle").font(.system(size: 18))
                        .frame(width: 34, height: 34)
                }
                .foregroundStyle(Theme.secondary)
                Button(action: close) {
                    Image(systemName: "xmark").font(.system(size: 15, weight: .semibold)).frame(width: 30, height: 30)
                        .background(Theme.surface2, in: Circle())
                }
                .foregroundStyle(Theme.label)
            }
            // a gaveta tem a altura do conteúdo; se não couber, rola
            ScrollView(.vertical, showsIndicators: true) {
                VStack(alignment: .leading, spacing: 10) {
                    if settings.p.hints { Hint(text: id.explain) }
                    ControlContent(id: id)
                }
                .padding(.bottom, 4)
                .background(GeometryReader { g in Color.clear.preference(key: ContentHeightKey.self, value: g.size.height) })
            }
            .scrollBounceBehavior(.basedOnSize)
            .frame(height: min(max(contentHeight, 60), maxContentHeight))
            .onPreferenceChange(ContentHeightKey.self) { contentHeight = $0 }
        }
        .padding(16)
        .background(Theme.surface.opacity(0.97), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .shadow(color: .black.opacity(0.4), radius: 20, y: 8)
    }
}

// MARK: ferramentas

struct ToolRail: View {
    let vertical: Bool
    let open: ControlID?
    let onSelect: (ControlID) -> Void
    @EnvironmentObject var settings: SettingsStore
    @EnvironmentObject var app: AppModel

    var body: some View {
        let p = settings.p
        let items: [(ControlID, String, String, Bool)] = [
            (.peaking, "scope", "Peaking", p.peaking),
            (.zebra, "circle.lefthalf.filled", "Zebra", p.zebra),
            (.guides, "aspectratio", "Guias", p.guideID != "off"),
            (.grid, "squareshape.split.3x3", "Grade", p.grid != .none || p.safeAreas),
            (.look, "camera.filters", "Cores", app.lookActive),
            (.more, "ellipsis", "Mais", p.falseColor || p.level || p.desqueeze > 1 || app.torchOn),
        ]
        let layout = vertical ? AnyLayout(VStackLayout(spacing: 5)) : AnyLayout(HStackLayout(spacing: 4))
        return layout {
            ForEach(items, id: \.0) { item in
                Button { onSelect(item.0) } label: {
                    VStack(spacing: 2) {
                        Image(systemName: item.1).font(.system(size: 17, weight: .medium))
                        Text(item.2).font(.rounded(10, .medium)).lineLimit(1)
                    }
                    .frame(width: vertical ? 56 : nil, height: vertical ? 46 : 50)
                    .frame(maxWidth: vertical ? nil : .infinity)
                    .foregroundStyle(item.3 ? Color.black : (open == item.0 ? Theme.warning : Theme.label))
                    .background(item.3 ? Theme.label : Theme.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(open == item.0 ? Theme.warning : .clear, lineWidth: 1.5))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(item.2)
                .accessibilityValue(item.3 ? "ligado" : "desligado")
            }
        }
        .padding(vertical ? 7 : 8)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: gravar, lentes, biblioteca

struct SideRail: View {
    let vertical: Bool
    @Binding var sheet: SheetID?
    @EnvironmentObject var app: AppModel
    @EnvironmentObject var engine: CameraEngine
    @EnvironmentObject var recorder: Recorder
    @EnvironmentObject var settings: SettingsStore
    @EnvironmentObject var library: MediaLibrary
    @State private var thumb: UIImage?

    var body: some View {
        let main = vertical ? AnyLayout(VStackLayout(spacing: 16)) : AnyLayout(HStackLayout(spacing: 0))
        return VStack(spacing: 8) {
            lenses
            main {
                if !vertical { Spacer() }
                libraryButton
                if !vertical { Spacer() }
                recordButton
                if !vertical { Spacer() }
                if recorder.state == .recording || recorder.state == .paused {
                    smallButton(recorder.state == .paused ? "play.fill" : "pause.fill", recorder.state == .paused ? "Continuar" : "Pausar") { app.togglePause() }
                } else {
                    smallButton("slider.horizontal.3", "Painel") { sheet = .panel }
                }
                if !vertical { Spacer() }
                smallButton("gearshape", "Ajustes") { sheet = .settings }
                if !vertical { Spacer() }
            }
        }
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .task(id: library.clips.first?.id) { await loadThumb() }
    }

    private var lenses: some View {
        HStack(spacing: 6) {
            ForEach(engine.lenses) { lens in
                Button {
                    guard recorder.state == .idle else { app.show("Pare a gravação para trocar de lente.", .info); return }
                    settings.p.lensID = lens.id
                    engine.reconfigure(prefs: settings.p) { note in if let note { app.show(note, .warn) } }
                } label: {
                    Text(lens.name)
                        .font(.rounded(lens.name.count > 3 ? 10 : 12, .semibold))
                        .frame(width: 34, height: 34)
                        .foregroundStyle(engine.lensID == lens.id ? Theme.warning : Theme.label)
                        .background(Theme.surface2, in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(lens.detail)
            }
        }
        .opacity(recorder.state == .idle ? 1 : 0.4)
    }

    private var recordButton: some View {
        let recording = recorder.state == .recording || recorder.state == .paused
        return Button { app.toggleRecord() } label: {
            ZStack {
                Circle().stroke(Color.white, lineWidth: 4).frame(width: 74, height: 74)
                RoundedRectangle(cornerRadius: recording ? 7 : 30, style: .continuous)
                    .fill(app.countdown != nil ? Theme.warning : Theme.record)
                    .frame(width: recording ? 30 : 60, height: recording ? 30 : 60)
                    .animation(.spring(response: 0.3, dampingFraction: 0.75), value: recording)
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(recording ? "Parar gravação" : "Gravar")
        .sensoryFeedback(.impact(weight: .medium), trigger: recording)
    }

    private var libraryButton: some View {
        Button { sheet = .library } label: {
            VStack(spacing: 4) {
                Group {
                    if let thumb {
                        Image(uiImage: thumb).resizable().scaledToFill()
                    } else {
                        Image(systemName: "film").font(.system(size: 18)).foregroundStyle(Theme.label)
                    }
                }
                .frame(width: 44, height: 44)
                .background(Theme.surface2)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                Text("Clipes").font(.rounded(10, .medium)).foregroundStyle(Theme.secondary)
            }
        }
        .buttonStyle(.plain)
    }

    private func smallButton(_ icon: String, _ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(systemName: icon).font(.system(size: 18, weight: .medium))
                    .frame(width: 44, height: 44)
                    .background(Theme.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                Text(label).font(.rounded(10, .medium)).foregroundStyle(Theme.secondary)
            }
            .foregroundStyle(Theme.label)
        }
        .buttonStyle(.plain)
    }

    private func loadThumb() async {
        guard let c = library.clips.first else { thumb = nil; return }
        thumb = await library.thumbnail(c)
    }
}

// MARK: avisos

struct ToastStack: View {
    @EnvironmentObject var app: AppModel
    var body: some View {
        VStack(spacing: 6) {
            ForEach(app.toasts) { t in
                HStack(alignment: .top, spacing: 10) {
                    RoundedRectangle(cornerRadius: 2).fill(color(t.kind)).frame(width: 3)
                    Text(t.text).font(.rounded(14)).foregroundStyle(Theme.label).fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                }
                .padding(12)
                .background(Theme.surface.opacity(0.97), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .shadow(color: .black.opacity(0.35), radius: 14, y: 6)
                .transition(.move(edge: .top).combined(with: .opacity))
                .onTapGesture { app.toasts.removeAll { $0.id == t.id } }
            }
        }
        .frame(maxWidth: 520)
        .padding(.top, 60)
        .padding(.horizontal, 16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .allowsHitTesting(!app.toasts.isEmpty)
        .animation(.spring(response: 0.35, dampingFraction: 0.85), value: app.toasts)
    }

    private func color(_ k: Toast.Kind) -> Color {
        switch k {
        case .info: return Theme.secondary
        case .ok: return Theme.ok
        case .warn: return Theme.warning
        case .error: return Theme.record
        }
    }
}


// Aparece sozinho depois de o app fechar: mostra o motivo para tirar print e mandar.
struct CrashReportView: View {
    let text: String
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Text("O app fechou sozinho da última vez").font(.rounded(22, .bold))
                    Text("Tire um print desta tela (e role para tirar mais, se tiver) e avise. Com isso dá para corrigir a causa exata.")
                        .font(.rounded(15)).foregroundStyle(Theme.secondary)
                    Text(text)
                        .font(.system(size: 13, design: .monospaced))
                        .textSelection(.enabled)
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .padding(16)
            }
            .background(Theme.background)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Fechar") { dismiss() } }
                ToolbarItem(placement: .cancellationAction) { Button("Copiar") { UIPasteboard.general.string = text } }
            }
        }
    }
}

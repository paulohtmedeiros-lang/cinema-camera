import SwiftUI
import AVFoundation
import UniformTypeIdentifiers

// Conteúdo de cada controle. O mesmo conteúdo aparece na gaveta sobre a imagem
// (modo completo) e no Painel de controles (com as explicações sempre visíveis).

enum ControlID: String, Identifiable, CaseIterable {
    case format, iso, shutter, ev, wb, focus, zoom, audio, peaking, zebra, histogram, guides, grid, look, more
    var id: String { rawValue }

    var title: String {
        switch self {
        case .format: return "Formato"
        case .iso: return "ISO"
        case .shutter: return "Obturador"
        case .ev: return "Compensação"
        case .wb: return "Balanço de branco"
        case .focus: return "Foco"
        case .zoom: return "Zoom"
        case .audio: return "Áudio"
        case .peaking: return "Focus peaking"
        case .zebra: return "Zebra"
        case .histogram: return "Histograma"
        case .guides: return "Enquadramento"
        case .grid: return "Grade"
        case .look: return "Cores e looks"
        case .more: return "Mais opções"
        }
    }

    var explain: String {
        switch self {
        case .format: return "Resolução e quadros por segundo. 24 é o ritmo do cinema. Gravando a 60 ou 120 e usando numa linha do tempo de 24, você tem câmera lenta (2,5× ou 5× mais lenta)."
        case .iso: return "Sensibilidade do sensor. ISO alto clareia, mas traz ruído. Use o menor que ainda dê boa exposição."
        case .shutter: return "Quanto tempo cada quadro fica exposto. A regra do cinema é o dobro dos quadros por segundo: 1/48 a 24 qps, ou 180°. O movimento fica com o borrão natural de filme."
        case .ev: return "Pede à exposição automática para clarear (+) ou escurecer (−). Bom para proteger um céu ou um rosto contra a luz."
        case .wb: return "Diz à câmera qual é a cor da luz, para o branco sair branco. Kelvin baixo para lâmpada quente; alto para sombra e céu nublado. O tint corrige o verde ou o magenta de algumas lâmpadas."
        case .focus: return "AF-C acompanha o assunto sozinho. AF-S foca onde você tocou e para. Manual deixa você puxar o foco durante a cena. Use o peaking para ver o que está nítido."
        case .zoom: return "Zoom da lente em uso. Para imagem melhor, troque de lente (0,5× ou 1×) antes de ampliar."
        case .audio: return "Deixe os picos entre −12 e −6 dB. Se aparecer CLIP, o som distorceu: afaste o microfone ou baixe o ganho."
        case .peaking: return "Contorna em cor as bordas que estão nítidas. Quanto mais contorno no assunto, melhor o foco."
        case .zebra: return "Listras sobre o que passa do limite de exposição. Em 95–100% mostra o que vai estourar e perder detalhe."
        case .histogram: return "Distribuição da luz: à esquerda as sombras, à direita as altas luzes. Barra vermelha à direita é parte estourada; azul à esquerda, pretos sem detalhe."
        case .guides: return "Linhas da proporção final do filme sobre a imagem. Não mudam o arquivo; para gerar o recorte, use Exportar na biblioteca."
        case .more: return "Atalhos de um toque para as ferramentas do monitor e da câmera."
        case .grid: return "Linhas para compor a cena. Terços: coloque o assunto nos cruzamentos. Proporção áurea: parecida, um pouco mais perto do centro. As linhas só aparecem no monitor."
        case .look: return "Aparência de cor no monitor. O arquivo sai com a imagem original da câmera, pronta para corrigir na edição, a não ser que você ligue \"Gravar com o look\"."
        }
    }
}

struct ControlContent: View {
    let id: ControlID
    @EnvironmentObject var settings: SettingsStore

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            switch id {
            case .format: FormatControl()
            case .iso: ISOControl()
            case .shutter: ShutterControl()
            case .ev: EVControl()
            case .wb: WBControl()
            case .focus: FocusControl()
            case .zoom: ZoomControl()
            case .audio: AudioControl()
            case .peaking: PeakingControl()
            case .zebra: ZebraControl()
            case .histogram: Toggle("Mostrar histograma", isOn: $settings.p.histogram).tint(Theme.accent)
            case .guides: GuidesControl()
            case .grid: GridControl()
            case .more: MoreControl()
            case .look: LookControl()
            }
        }
        .font(.rounded(15))
        .foregroundStyle(Theme.label)
    }
}

struct Segmented<T: Hashable>: View {
    let options: [(T, String)]
    let selection: T
    var disabled: Set<T> = []
    let onSelect: (T) -> Void

    var body: some View {
        HStack(spacing: 4) {
            ForEach(Array(options.enumerated()), id: \.offset) { _, opt in
                Button {
                    onSelect(opt.0)
                } label: {
                    Text(opt.1)
                        .font(.rounded(14, .medium))
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .frame(maxWidth: .infinity, minHeight: 34)
                        .foregroundStyle(opt.0 == selection ? Color.black : (disabled.contains(opt.0) ? Theme.tertiary : Theme.label))
                        .background(opt.0 == selection ? Theme.label : Color.clear, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                }
                .disabled(disabled.contains(opt.0))
                .buttonStyle(.plain)
            }
        }
        .padding(3)
        .background(Theme.surface2, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
    }
}

struct Caption: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View { Text(text).font(.rounded(13)).foregroundStyle(Theme.secondary) }
}

struct InfoRow: View {
    let label: String
    let value: String
    var body: some View {
        HStack {
            Text(label).foregroundStyle(Theme.secondary)
            Spacer()
            Text(value).monospacedDigit().multilineTextAlignment(.trailing)
        }
        .font(.rounded(14))
    }
}

private struct Unavailable: View {
    let what: String
    var body: some View {
        Hint(text: "\(what) não está disponível nesta lente. A câmera continua no automático.", warning: true)
    }
}

// MARK: formato

struct FormatControl: View {
    @EnvironmentObject var app: AppModel
    @EnvironmentObject var engine: CameraEngine
    @EnvironmentObject var settings: SettingsStore
    @EnvironmentObject var recorder: Recorder

    var body: some View {
        let modes = engine.supported
        let res = ResolutionChoice.allCases.filter { modes[$0] != nil }
        let fpsList = modes[settings.p.resolution] ?? []
        let locked = recorder.state != .idle
        VStack(alignment: .leading, spacing: 12) {
            if locked { Hint(text: "O formato não muda durante a gravação.", warning: true) }
            Caption("Resolução")
            Segmented(options: res.map { ($0, $0.label) }, selection: settings.p.resolution) { r in
                settings.p.resolution = r
                if let list = modes[r], !list.contains(settings.p.fps) { settings.p.fps = list.contains(24) ? 24 : (list.first ?? 30) }
                apply()
            }
            .disabled(locked)
            Caption("Quadros por segundo")
            Segmented(options: fpsList.map { ($0, "\($0)") }, selection: settings.p.fps) { f in
                settings.p.fps = f
                apply()
            }
            .disabled(locked)
            InfoRow(label: "Câmera entregando", value: "\(engine.format.width)×\(engine.format.height) a \(engine.format.fps) qps")
            InfoRow(label: "Arquivo", value: "\(settings.p.codec.label) · \(app.effectiveBitrate() / 1_000_000) Mbps")
            Hint(text: "Só aparecem as combinações que esta lente grava de verdade. Codec, taxa e estabilização ficam em Ajustes.")
        }
    }

    private func apply() {
        engine.reconfigure(prefs: settings.p) { note in
            if let note { app.show(note, .warn) }
            app.refreshNextName()
        }
    }
}

// MARK: exposição

private let isoStops: [Double] = [25, 32, 40, 50, 64, 80, 100, 125, 160, 200, 250, 320, 400, 500, 640, 800, 1000, 1250, 1600, 2000, 2500, 3200, 4000, 5000, 6400, 8000, 10000, 12800]
private let shutterDenoms: [Double] = [24, 25, 30, 40, 48, 50, 60, 80, 96, 100, 120, 125, 160, 192, 200, 240, 250, 320, 400, 480, 500, 640, 800, 1000, 1250, 1600, 2000, 3200, 4000, 6400, 8000]

private func isoValues(_ f: FormatInfo) -> [Double] {
    var v = isoStops.filter { $0 >= Double(f.minISO) && $0 <= Double(f.maxISO) }
    if v.first != Double(f.minISO) { v.insert(Double(f.minISO), at: 0) }
    if v.last != Double(f.maxISO) { v.append(Double(f.maxISO)) }
    return v
}

private func shutterValues(_ f: FormatInfo) -> [Double] {
    // em segundos, do mais lento para o mais rápido
    shutterDenoms.map { 1 / $0 }.filter { $0 <= f.maxShutter + 1e-6 && $0 >= f.minShutter - 1e-9 }
}

// Lista de valores de uma régua (de "from" a "to", passo "by", arredondada).
func steps(from: Double, to: Double, by step: Double, decimals: Int) -> [Double] {
    var out: [Double] = []
    let scale: Double = pow(10, Double(decimals))
    var v: Double = from
    while v <= to + step * 0.01 {
        out.append((v * scale).rounded() / scale)
        v += step
    }
    return out
}

private func modeIndex(_ m: AVCaptureDevice.ExposureMode) -> Int {
    m == .custom ? 1 : m == .locked ? 2 : 0
}

struct ISOControl: View {
    @EnvironmentObject var engine: CameraEngine
    var body: some View {
        let l = engine.live
        if !l.canCustomExposure {
            Unavailable(what: "ISO manual")
        } else {
            Segmented(options: [(0, "Auto"), (1, "Manual"), (2, "Travar")], selection: modeIndex(l.exposureMode)) { m in
                switch m {
                case 0: engine.exposureAuto()
                case 1: engine.setISO(l.iso)
                default: engine.lockExposure()
                }
            }
            Dial(values: isoValues(engine.format), current: Double(l.iso), labelEvery: 3, format: { "\(Int($0))" }) { engine.setISO(Float($0)) }
            Hint(text: "Mexer na régua coloca ISO e obturador em manual. \"Travar\" congela os valores que a câmera está usando agora.")
        }
    }
}

struct ShutterControl: View {
    @EnvironmentObject var engine: CameraEngine
    @EnvironmentObject var settings: SettingsStore
    var body: some View {
        let l = engine.live
        let fps = engine.format.fps
        if !l.canCustomExposure {
            Unavailable(what: "Obturador manual")
        } else {
            HStack(spacing: 8) {
                Segmented(options: [(false, "1/x"), (true, "Graus")], selection: settings.p.shutterAsAngle) { settings.p.shutterAsAngle = $0 }
                Button("180°") { engine.setShutter(1 / Double(max(fps, 1) * 2)) }.buttonStyle(PlainButtonStyleCC(compact: true))
                Button("Auto") { engine.exposureAuto() }.buttonStyle(PlainButtonStyleCC(compact: true))
            }
            Dial(values: shutterValues(engine.format), current: l.shutter, labelEvery: 4,
                 format: { shutterText($0, fps: fps, angle: settings.p.shutterAsAngle) }) { engine.setShutter($0) }
            Hint(text: "O obturador não pode ser mais lento que um quadro (1/\(fps) a \(fps) qps).")
        }
    }
}

struct EVControl: View {
    @EnvironmentObject var engine: CameraEngine
    var body: some View {
        let l = engine.live
        let values: [Double] = steps(from: Double(l.minBias), to: Double(l.maxBias), by: 1.0 / 3.0, decimals: 2)
        Dial(values: values, current: Double(l.bias), labelEvery: 3, disabled: l.exposureMode == .custom, format: { evText(Float($0)) }) { engine.setBias(Float($0)) }
        HStack {
            Button("Zerar") { engine.setBias(0) }.buttonStyle(PlainButtonStyleCC(compact: true))
            if l.canLockExposure { Button("Travar exposição") { engine.lockExposure() }.buttonStyle(PlainButtonStyleCC(compact: true)) }
        }
        if l.exposureMode == .custom { Hint(text: "Com ISO e obturador em manual a compensação não age. Volte a exposição para Auto.", warning: true) }
    }
}

// MARK: balanço de branco

private let wbPresets: [(String, Float)] = [("Tungstênio", 3200), ("Fluorescente", 4000), ("Luz do dia", 5600), ("Nublado", 6500), ("Sombra", 7500)]

struct WBControl: View {
    @EnvironmentObject var engine: CameraEngine
    var body: some View {
        let l = engine.live
        if !l.canManualWB {
            Unavailable(what: "Balanço manual")
        } else {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    Button("Auto") { engine.wbAuto() }.buttonStyle(PlainButtonStyleCC(selected: l.wbMode == .continuousAutoWhiteBalance, compact: true))
                    Button("Travar") { engine.lockWB() }.buttonStyle(PlainButtonStyleCC(compact: true))
                    ForEach(0..<wbPresets.count, id: \.self) { i in
                        Button("\(wbPresets[i].0) \(Int(wbPresets[i].1))K") { engine.setWB(temperature: wbPresets[i].1, tint: 0) }.buttonStyle(PlainButtonStyleCC(compact: true))
                    }
                }
            }
            Caption("Temperatura")
            Dial(values: steps(from: 2000, to: 10000, by: 100, decimals: 0), current: Double(l.temperature), labelEvery: 10,
                 format: { "\(Int($0))K" }) { engine.setWB(temperature: Float($0), tint: l.tint) }
            Caption("Tint (verde − / magenta +)")
            Dial(values: steps(from: -100, to: 100, by: 5, decimals: 0), current: Double(l.tint), labelEvery: 4,
                 format: { $0 > 0 ? "+\(Int($0))" : "\(Int($0))" }) { engine.setWB(temperature: l.temperature, tint: Float($0)) }
        }
    }
}

// MARK: foco e zoom

struct FocusControl: View {
    @EnvironmentObject var engine: CameraEngine
    @EnvironmentObject var settings: SettingsStore
    var body: some View {
        let l = engine.live
        let sel = l.focusMode == .continuousAutoFocus ? 0 : (l.focusMode == .locked ? 2 : 1)
        Segmented(options: [(0, "AF-C"), (1, "AF-S"), (2, "Manual")], selection: sel, disabled: l.canManualFocus ? [] : [2]) { m in
            switch m {
            case 0: engine.focusAuto()
            case 1: engine.focusLock()
            default: engine.setLensPosition(l.lensPosition)
            }
        }
        if l.canManualFocus {
            Dial(values: steps(from: 0, to: 1, by: 0.01, decimals: 2), current: Double(l.lensPosition), labelEvery: 10,
                 format: { String(format: "%.2f", $0).replacingOccurrences(of: ".", with: ",") }) { engine.setLensPosition(Float($0)) }
            Hint(text: "0 é o mais perto, 1 é o infinito. A escala é da lente, não está em metros.")
        } else {
            Unavailable(what: "Foco manual")
        }
        Toggle("Focus peaking", isOn: $settings.p.peaking).tint(Theme.accent)
        Hint(text: "Toque na imagem para focar e expor naquele ponto.")
    }
}

struct ZoomControl: View {
    @EnvironmentObject var engine: CameraEngine
    var body: some View {
        let l = engine.live
        if l.maxZoom <= l.minZoom + 0.01 {
            Unavailable(what: "Zoom")
        } else {
            Dial(values: steps(from: Double(l.minZoom), to: Double(l.maxZoom), by: 0.1, decimals: 1), current: Double(l.zoom), labelEvery: 10,
                 format: { String(format: "%.1f×", $0).replacingOccurrences(of: ".", with: ",") }) { engine.setZoom(CGFloat($0)) }
            Hint(text: "Também dá para usar dois dedos sobre a imagem. Zoom acima de 2× nesta lente é ampliação digital.")
        }
    }
}

// MARK: áudio

struct AudioControl: View {
    @EnvironmentObject var app: AppModel
    @EnvironmentObject var audio: AudioMonitor
    @EnvironmentObject var settings: SettingsStore
    @EnvironmentObject var engine: CameraEngine

    var body: some View {
        AudioMeters(big: true)
        if !engine.hasAudio { Hint(text: "Sem permissão para o microfone. Libere em Ajustes do iPhone > Cinema Camera.", warning: true) }
        Caption("Microfone")
        Menu {
            ForEach(audio.inputs, id: \.uid) { port in
                Button(port.portName) { audio.select(port) }
            }
        } label: {
            HStack {
                Text(audio.currentInput)
                Spacer()
                Image(systemName: "chevron.up.chevron.down").font(.system(size: 12))
            }
            .padding(.horizontal, 12)
            .frame(minHeight: 40)
            .background(Theme.surface2, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        InfoRow(label: "Canais", value: audio.channels > 1 ? "Estéreo" : "Mono")
        InfoRow(label: "Amostragem", value: String(format: "%.1f kHz", audio.sampleRate / 1000).replacingOccurrences(of: ".", with: ","))
        if audio.gainSettable {
            Caption("Ganho do microfone")
            Slider(value: Binding(get: { Double(audio.gain) }, set: { audio.setGain(Float($0)) }), in: 0...1).tint(Theme.accent)
        } else {
            Hint(text: "Este microfone não deixa ajustar o ganho pelo app. Controle o volume aproximando ou afastando o microfone, ou use um microfone externo com ganho.")
        }
        if audio.stereoAvailable {
            Toggle("Estéreo no microfone do iPhone", isOn: Binding(get: { settings.p.stereo }, set: { v in
                settings.p.stereo = v
                audio.configureStereo(v, rotationAngle: engine.rotationAngle)
            })).tint(Theme.accent)
        }
        Toggle("Gravar áudio com o vídeo", isOn: $settings.p.recordAudio).tint(Theme.accent)
        Caption("Qualidade do áudio (AAC)")
        Segmented(options: [(128_000, "128"), (192_000, "192"), (256_000, "256"), (320_000, "320")], selection: settings.p.audioBitrate) { settings.p.audioBitrate = $0 }
        Button("Zerar aviso de CLIP") { audio.resetClip() }.buttonStyle(PlainButtonStyleCC(compact: true))
    }
}

struct AudioMeters: View {
    @EnvironmentObject var audio: AudioMonitor
    var big = false
    var body: some View {
        VStack(alignment: .leading, spacing: big ? 5 : 3) {
            ForEach(0..<2, id: \.self) { ch in
                GeometryReader { g in
                    let w = g.size.width
                    let level = meterFraction(audio.levels[ch])
                    ZStack(alignment: .leading) {
                        RoundedRectangle(cornerRadius: 1.5).fill(Color.white.opacity(0.12))
                        RoundedRectangle(cornerRadius: 1.5)
                            .fill(audio.levels[ch] > -6 ? Theme.record : audio.levels[ch] > -12 ? Theme.warning : Theme.ok)
                            .frame(width: w * level)
                        Rectangle().fill(Color.white).frame(width: 2).offset(x: max(0, w * meterFraction(audio.holds[ch]) - 2))
                        // marcas de −12 e −6 dB
                        Rectangle().fill(Color.black.opacity(0.6)).frame(width: 1).offset(x: w * 0.8)
                        Rectangle().fill(Color.black.opacity(0.6)).frame(width: 1).offset(x: w * 0.9)
                    }
                }
                .frame(height: big ? 6 : 3.5)
            }
            if big {
                HStack {
                    Text("−60").font(.rounded(10)).foregroundStyle(Theme.tertiary)
                    Spacer()
                    Text("−12").font(.rounded(10)).foregroundStyle(Theme.tertiary)
                    Text("−6").font(.rounded(10)).foregroundStyle(Theme.tertiary).padding(.leading, 18)
                    Text("0").font(.rounded(10)).foregroundStyle(Theme.tertiary).padding(.leading, 14)
                }
            }
        }
    }
}

// MARK: monitor

struct PeakingControl: View {
    @EnvironmentObject var settings: SettingsStore
    var body: some View {
        Toggle("Focus peaking", isOn: $settings.p.peaking).tint(Theme.accent)
        Caption("Cor")
        HStack(spacing: 10) {
            ForEach(Array(AppModel.peakColors.enumerated()), id: \.offset) { i, c in
                Button { settings.p.peakColor = i } label: {
                    Circle().fill(c.color).frame(width: 28, height: 28)
                        .overlay(Circle().stroke(Color.white, lineWidth: settings.p.peakColor == i ? 2.5 : 0).padding(-4))
                }
                .accessibilityLabel(c.name)
            }
        }
        .padding(.leading, 4)
        Caption("Sensibilidade")
        Segmented(options: [(1, "Baixa"), (2, ""), (3, "Média"), (4, ""), (5, "Alta")], selection: settings.p.peakLevel) { settings.p.peakLevel = $0 }
    }
}

struct ZebraControl: View {
    @EnvironmentObject var settings: SettingsStore
    var body: some View {
        Toggle("Zebra", isOn: $settings.p.zebra).tint(Theme.accent)
        Caption("Limite: \(settings.p.zebraLevel)%")
        Slider(value: Binding(get: { Double(settings.p.zebraLevel) }, set: { settings.p.zebraLevel = Int($0) }), in: 50...100, step: 1).tint(Theme.accent)
        Hint(text: "Mede o sinal gravado, antes do look de monitor.")
    }
}

struct GuidesControl: View {
    @EnvironmentObject var settings: SettingsStore
    private let columns = [GridItem(.adaptive(minimum: 96), spacing: 6)]

    var body: some View {
        Caption("Proporção")
        LazyVGrid(columns: columns, alignment: .leading, spacing: 6) {
            ForEach(Guides.all) { g in
                Button { settings.p.guideID = g.id } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(g.label).font(.rounded(14, .semibold))
                        if !g.detail.isEmpty { Text(g.detail).font(.rounded(10)).foregroundStyle(settings.p.guideID == g.id ? Color.black.opacity(0.6) : Theme.secondary).lineLimit(2) }
                    }
                    .frame(maxWidth: .infinity, minHeight: 46, alignment: .leading)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .foregroundStyle(settings.p.guideID == g.id ? Color.black : Theme.label)
                    .background(settings.p.guideID == g.id ? Theme.label : Theme.surface2, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
                .buttonStyle(.plain)
            }
        }
        if settings.p.guideID == "custom" || settings.p.secondGuideID == "custom" {
            Caption("Proporção personalizada: " + String(format: "%.2f:1", settings.p.customRatio).replacingOccurrences(of: ".", with: ","))
            Slider(value: $settings.p.customRatio, in: 0.5...3.0, step: 0.01).tint(Theme.accent)
        }
        Caption("Segunda guia (tracejada, para outro corte)")
        Menu {
            ForEach(Guides.all) { g in Button(g.ratio == 0 ? "Nenhuma" : "\(g.label)  \(g.detail)") { settings.p.secondGuideID = g.id } }
        } label: {
            HStack {
                Text(settings.p.secondGuideID == "off" ? "Nenhuma" : Guides.label(settings.p.secondGuideID, custom: settings.p.customRatio))
                Spacer()
                Image(systemName: "chevron.up.chevron.down").font(.system(size: 12))
            }
            .padding(.horizontal, 12)
            .frame(minHeight: 40)
            .background(Theme.surface2, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        Caption("Escurecer fora da guia")
        Slider(value: $settings.p.guideOpacity, in: 0...1).tint(Theme.accent)
        Hint(text: "A grade (terços, áurea e outras) fica no botão Grade.")
    }
}

struct MoreControl: View {
    @EnvironmentObject var app: AppModel
    @EnvironmentObject var settings: SettingsStore
    @EnvironmentObject var engine: CameraEngine
    private let columns = [GridItem(.adaptive(minimum: 104), spacing: 8)]

    var body: some View {
        LazyVGrid(columns: columns, spacing: 8) {
            quick("scope", "Peaking", settings.p.peaking) { settings.p.peaking.toggle() }
            quick("circle.lefthalf.filled", "Zebra", settings.p.zebra) { settings.p.zebra.toggle() }
            quick("paintpalette", "Falsa cor", settings.p.falseColor) { settings.p.falseColor.toggle() }
            quick("chart.bar.xaxis", "Histograma", settings.p.histogram) { settings.p.histogram.toggle() }
            quick("level", "Nível", settings.p.level) { settings.p.level.toggle() }
            if engine.hasTorch {
                quick(app.torchOn ? "flashlight.on.fill" : "flashlight.off.fill", "Lanterna", app.torchOn) { app.toggleTorch() }
            }
            quick("speaker.wave.2", "Gravar no volume", settings.p.volumeRecord) { settings.p.volumeRecord.toggle() }
            quick("lock.rotation", "Travar giro", settings.p.lockOrientation) { settings.p.lockOrientation.toggle() }
            quick("plus.magnifyingglass", "Zoom", false) { app.show("Use dois dedos sobre a imagem, ou o Painel.", .info) }
        }
        Caption("Desanamorfizar (lente anamórfica)")
        Segmented(options: [(1.0, "1×"), (1.33, "1,33×"), (1.5, "1,5×"), (1.8, "1,8×"), (2.0, "2×")], selection: settings.p.desqueeze) { settings.p.desqueeze = $0 }
        Hint(text: "Falsa cor: roxo e azul são sombras sem detalhe, verde é o meio-tom, rosa é bom para pele, amarelo e vermelho estão estourando. Desanamorfizar só estica o monitor; o arquivo sai como foi filmado.")
    }

    private func quick(_ icon: String, _ label: String, _ on: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 6) {
                Image(systemName: icon).font(.system(size: 20, weight: .medium))
                Text(label).font(.rounded(12, .medium)).lineLimit(1).minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity, minHeight: 64)
            .foregroundStyle(on ? Color.black : Theme.label)
            .background(on ? Theme.label : Theme.surface2, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityValue(on ? "ligado" : "desligado")
    }
}

struct GridControl: View {
    @EnvironmentObject var settings: SettingsStore
    private let columns = [GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6)]

    var body: some View {
        LazyVGrid(columns: columns, spacing: 6) {
            ForEach(GridChoice.allCases) { g in
                Button { settings.p.grid = g } label: {
                    HStack(spacing: 8) {
                        GridIcon(kind: g).frame(width: 30, height: 20)
                        Text(g.label).font(.rounded(14, .medium)).lineLimit(1).minimumScaleFactor(0.8)
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 10)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .foregroundStyle(settings.p.grid == g ? Color.black : Theme.label)
                    .background(settings.p.grid == g ? Theme.label : Theme.surface2, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
                .buttonStyle(.plain)
            }
        }
        Toggle("Áreas seguras (ação 93% e título 90%)", isOn: $settings.p.safeAreas).tint(Theme.accent)
    }
}

// Desenho pequeno de cada grade, para reconhecer sem ler.
struct GridIcon: View {
    let kind: GridChoice
    var body: some View {
        Canvas { ctx, size in
            let r = CGRect(origin: .zero, size: size).insetBy(dx: 1, dy: 1)
            ctx.stroke(Path(roundedRect: r, cornerRadius: 2), with: .foreground, lineWidth: 1)
            var p = Path()
            func cross(_ f: CGFloat) {
                p.move(to: CGPoint(x: r.minX + r.width * f, y: r.minY)); p.addLine(to: CGPoint(x: r.minX + r.width * f, y: r.maxY))
                p.move(to: CGPoint(x: r.minX, y: r.minY + r.height * f)); p.addLine(to: CGPoint(x: r.maxX, y: r.minY + r.height * f))
            }
            switch kind {
            case .none: break
            case .thirds: cross(1 / 3); cross(2 / 3)
            case .golden: cross(0.382); cross(0.618)
            case .quarters: cross(0.25); cross(0.5); cross(0.75)
            case .diagonals:
                p.move(to: CGPoint(x: r.minX, y: r.minY)); p.addLine(to: CGPoint(x: r.maxX, y: r.maxY))
                p.move(to: CGPoint(x: r.maxX, y: r.minY)); p.addLine(to: CGPoint(x: r.minX, y: r.maxY))
            case .crosshair:
                p.move(to: CGPoint(x: r.midX - 4, y: r.midY)); p.addLine(to: CGPoint(x: r.midX + 4, y: r.midY))
                p.move(to: CGPoint(x: r.midX, y: r.midY - 4)); p.addLine(to: CGPoint(x: r.midX, y: r.midY + 4))
            }
            ctx.stroke(p, with: .foreground, lineWidth: 1)
        }
    }
}

struct LookControl: View {
    @EnvironmentObject var app: AppModel
    @EnvironmentObject var settings: SettingsStore
    @State private var importing = false
    private let columns = [GridItem(.adaptive(minimum: 150), spacing: 6)]

    var body: some View {
        Caption("Intensidade: \(Int(settings.p.lookMix * 100))%")
        Slider(value: $settings.p.lookMix, in: 0...1).tint(Theme.accent)
        LazyVGrid(columns: columns, alignment: .leading, spacing: 6) {
            ForEach(Looks.presets) { p in lookButton(id: p.id, name: p.name, detail: p.detail) }
            ForEach(app.customLUTs) { f in lookButton(id: f.id, name: f.name, detail: "LUT importada") }
        }
        Button("Importar LUT .cube") { importing = true }.buttonStyle(PlainButtonStyleCC(compact: true))
        Toggle("Gravar com o look", isOn: $settings.p.recordLook).tint(Theme.accent)
        Hint(text: settings.p.recordLook
             ? "Ligado: o look vai para o arquivo. Para máxima qualidade, grave limpo e aplique o look na exportação."
             : "Desligado (recomendado): o look aparece só no monitor. Não é LOG nem RAW: é a imagem padrão do iPhone, pronta para a correção de cor.")
            .fileImporter(isPresented: $importing, allowedContentTypes: [UTType(filenameExtension: "cube") ?? .data, .plainText, .data]) { result in
                if case .success(let url) = result { app.importLUT(url) }
            }
    }

    private func lookButton(id: String, name: String, detail: String) -> some View {
        let on = settings.p.lookID == id
        return Button { settings.p.lookID = id } label: {
            VStack(alignment: .leading, spacing: 3) {
                Text(name).font(.rounded(14, .semibold))
                Text(detail).font(.rounded(11)).foregroundStyle(on ? Color.black.opacity(0.6) : Theme.secondary).lineLimit(3).multilineTextAlignment(.leading)
            }
            .frame(maxWidth: .infinity, minHeight: 64, alignment: .topLeading)
            .padding(10)
            .foregroundStyle(on ? Color.black : Theme.label)
            .background(on ? Theme.label : Theme.surface2, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain)
    }
}

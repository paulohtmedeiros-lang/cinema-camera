import SwiftUI
import AVFoundation
import Combine

// Liga câmera, monitor, áudio, gravação e biblioteca. Toda a lógica de
// "gravar com segurança" (checagens, pausas, avisos) fica aqui.

struct Toast: Identifiable, Equatable {
    enum Kind { case info, ok, warn, error }
    let id = UUID()
    let text: String
    let kind: Kind
}

final class ScopesModel: ObservableObject {
    @Published var histogram: [Float] = Array(repeating: 0, count: 64)
    @Published var clipHigh: Float = 0
    @Published var clipLow: Float = 0
    @Published var videoSize = CGSize(width: 9, height: 16)
}

final class AppModel: ObservableObject {
    let settings = SettingsStore()
    let engine = CameraEngine()
    let audio = AudioMonitor()
    let library = MediaLibrary()
    let scopes = ScopesModel()
    let level = LevelModel()
    let monitor = MonitorServer()
    private let monitorEncoder = MonitorEncoder()
    @Published var torchOn = false
    @Published var pcAddress: String?
    @Published var pcClients = 0
    @Published var pcError: String?
    private var pcOn = false
    private var pcStatusTimer: Timer?
    private var audioRate: Double = 48_000
    let recorder: Recorder
    let renderer: MonitorRenderer?

    @Published var started = false
    @Published var startMessage: String?
    @Published var toasts: [Toast] = []
    @Published var countdown: Int?
    @Published var scheduledAt: Date?
    @Published var scheduledMinutes = 0
    @Published var battery: Float = -1
    @Published var charging = false
    @Published var freeBytes: Int64 = 0
    @Published var thermal: ProcessInfo.ThermalState = .nominal
    @Published var interruption: String?
    @Published var nextName = ""
    @Published var nextNameEdited = false
    @Published var customLUTs: [LUTFile] = []
    @Published var focusPoint: CGPoint?
    @Published var currentClip: ClipMeta?
    @Published var videoSize = CGSize(width: 9, height: 16)
    @Published var lastCrash: String? = CrashLog.lastCrash()

    private var bag = Set<AnyCancellable>()
    private var frameCount = 0
    private var histogramOn = true
    private var lastVideoSize = CGSize.zero
    private var countdownTimer: Timer?
    private var scheduleTimer: Timer?
    private var scheduleStopTimer: Timer?
    private var statusTimer: Timer?

    init() {
        recorder = Recorder(queue: engine.captureQueue)
        CrashLog.clear() // o texto da última falha já foi lido em lastCrash
        renderer = MonitorRenderer.make()
        engine.sink = recorder
        engine.onVideoFrame = { [weak self] sb in self?.handleVideo(sb) }
        engine.onAudioFrame = { [weak self] sb in
            guard let self else { return }
            self.audio.process(sb)
            if self.pcOn && self.monitor.wantsAudio, let (pcm, rate) = AudioMonitor.pcm16Mono(sb) {
                self.audioRate = rate
                self.monitor.pushAudio(pcm)
            }
        }
        engine.onInterruption = { [weak self] reason in self?.handleInterruption(reason) }

        settings.$p.sink { [weak self] p in self?.applyMonitor(p) }.store(in: &bag)
        engine.$notice.compactMap { $0 }.sink { [weak self] m in
            DispatchQueue.main.async {
                self?.show(m, .warn)
                self?.engine.notice = nil
            }
        }.store(in: &bag)
        engine.$rotationAngle.removeDuplicates().debounce(for: .milliseconds(400), scheduler: RunLoop.main).sink { [weak self] angle in
            guard let self else { return }
            self.audio.configureStereo(self.settings.p.stereo, rotationAngle: angle)
        }.store(in: &bag)
        engine.$isFront.removeDuplicates().receive(on: RunLoop.main).sink { [weak self] _ in
            guard let self else { return }
            DispatchQueue.main.async { self.applyMonitor(self.settings.p) }
        }.store(in: &bag)
        library.$lastRecovered.filter { $0 > 0 }.sink { [weak self] n in
            self?.show(n == 1 ? "Uma gravação interrompida foi recuperada. Está na biblioteca." : "\(n) gravações interrompidas foram recuperadas.", .ok)
        }.store(in: &bag)
        UIDevice.current.isBatteryMonitoringEnabled = true
        NotificationCenter.default.addObserver(forName: ProcessInfo.thermalStateDidChangeNotification, object: nil, queue: .main) { [weak self] _ in
            self?.updateThermal()
        }
    }

    // MARK: início

    func start() {
        guard !started else { return }
        library.load()
        customLUTs = LUTStore.list()
        engine.start(prefs: settings.p) { [weak self] msg in
            guard let self else { return }
            self.started = true
            if let msg { self.show(msg, .warn) }
            if self.lastCrash != nil {
                self.show("O app fechou sozinho da última vez. O motivo ficou salvo em Ajustes > Diagnóstico: copie e me mande.", .warn)
            }
            self.audio.refresh()
            self.audio.configureStereo(self.settings.p.stereo, rotationAngle: self.engine.rotationAngle)
            self.refreshNextName(force: true)
            self.applyMonitor(self.settings.p)
            self.updateStatus()
            self.updateThermal()
            self.statusTimer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in self?.updateStatus() }
            if self.settings.p.pcMonitor { self.startPC() }
        }
    }

    func scenePhaseChanged(_ phase: ScenePhase) {
        switch phase {
        case .background:
            if isRecording { stopRecording(reason: "A gravação foi encerrada porque o app saiu da tela. O vídeo foi salvo.") }
            if pcOn { stopPC(keepPref: true) }
        case .active:
            if started { engine.resumeIfNeeded(); audio.refresh() }
            if started && settings.p.pcMonitor && !pcOn { startPC() }
        default: break
        }
    }

    // MARK: monitor

    private func handleVideo(_ sb: CMSampleBuffer) {
        guard let pb = CMSampleBufferGetImageBuffer(sb) else { return }
        renderer?.push(pb)
        let size = CGSize(width: CVPixelBufferGetWidth(pb), height: CVPixelBufferGetHeight(pb))
        if size != lastVideoSize {
            lastVideoSize = size
            DispatchQueue.main.async { self.scopes.videoSize = size; self.videoSize = size }
        }
        frameCount += 1
        if histogramOn && frameCount % 8 == 0 { computeHistogram(pb) }
        // Monitor no PC: cerca de 15 quadros por segundo, só se algum PC estiver olhando
        if pcOn && frameCount % 2 == 0 && monitor.wantsVideo {
            monitorEncoder.encode(pb) { [weak self] jpeg in self?.monitor.pushFrame(jpeg) }
        }
    }

    private func computeHistogram(_ pb: CVPixelBuffer) {
        CVPixelBufferLockBaseAddress(pb, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(pb, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddress(pb) else { return }
        let w = CVPixelBufferGetWidth(pb)
        let h = CVPixelBufferGetHeight(pb)
        let row = CVPixelBufferGetBytesPerRow(pb)
        let p = base.assumingMemoryBound(to: UInt8.self)
        var bins = [Float](repeating: 0, count: 64)
        var hi = 0, lo = 0, n = 0
        let stepX = max(1, w / 160)
        let stepY = max(1, h / 90)
        var y = 0
        while y < h {
            var x = 0
            let r = p + y * row
            while x < w {
                let o = x * 4
                let b = Int(r[o]), g = Int(r[o + 1]), rr = Int(r[o + 2])
                let l = (54 * rr + 183 * g + 19 * b) >> 8
                bins[min(63, l >> 2)] += 1
                if l >= 250 { hi += 1 } else if l <= 4 { lo += 1 }
                n += 1
                x += stepX
            }
            y += stepY
        }
        let total = Float(max(n, 1))
        DispatchQueue.main.async {
            self.scopes.histogram = bins
            self.scopes.clipHigh = Float(hi) / total
            self.scopes.clipLow = Float(lo) / total
        }
    }

    static let peakColors: [(name: String, rgb: SIMD4<Float>, color: Color)] = [
        ("Vermelho", SIMD4<Float>(1, 0.16, 0.12, 1), Color(red: 1, green: 0.16, blue: 0.12)),
        ("Verde", SIMD4<Float>(0.2, 1, 0.3, 1), Color(red: 0.2, green: 1, blue: 0.3)),
        ("Azul", SIMD4<Float>(0.25, 0.55, 1, 1), Color(red: 0.25, green: 0.55, blue: 1)),
        ("Branco", SIMD4<Float>(1, 1, 1, 1), .white),
    ]

    static func peakThreshold(_ level: Int) -> Float {
        let t: [Float] = [0.42, 0.32, 0.24, 0.17, 0.12]
        return t[min(4, max(0, level - 1))]
    }

    func currentLUT(_ p: Prefs) -> LUTData? {
        if p.lookID.hasPrefix("lut:"), let f = customLUTs.first(where: { $0.id == p.lookID }) { return LUTStore.load(f) }
        return Looks.lut(for: p.lookID)
    }

    func lookName(_ p: Prefs) -> String {
        if let f = customLUTs.first(where: { $0.id == p.lookID }) { return f.name }
        return Looks.presets.first { $0.id == p.lookID }?.name ?? "Neutro"
    }

    var lookActive: Bool { currentLUT(settings.p) != nil && settings.p.lookMix > 0 }

    private var appliedLookID = ""
    private func applyMonitor(_ p: Prefs) {
        histogramOn = p.histogram
        guard let r = renderer else { return }
        var s = MonitorSettings()
        s.peaking = p.peaking
        s.peakColor = Self.peakColors[min(max(p.peakColor, 0), Self.peakColors.count - 1)].rgb
        s.peakThreshold = Self.peakThreshold(p.peakLevel)
        s.zebra = p.zebra
        s.zebraThreshold = Float(p.zebraLevel) / 100
        s.mirror = engine.isFront && p.mirrorFront
        s.lutMix = Float(p.lookMix)
        s.falseColor = p.falseColor
        s.desqueeze = Float(p.desqueeze)
        r.settings = s
        if p.lockOrientation != engine.rotationLocked && !isRecording { engine.setRotationLocked(p.lockOrientation) }
        if p.level { level.start() } else { level.stop() }
        if p.lookID != appliedLookID {
            appliedLookID = p.lookID
            r.setLUT(currentLUT(p))
        }
    }

    func importLUT(_ url: URL) {
        do {
            let f = try LUTStore.importCube(from: url)
            customLUTs = LUTStore.list()
            settings.p.lookID = f.id
            show("LUT \"\(f.name)\" importada.", .ok)
        } catch {
            show(error.localizedDescription, .error)
        }
    }

    // MARK: toque para focar

    // ponto (0 a 1) sobre a imagem mostrada -> coordenadas do sensor
    func tapFocus(at p: CGPoint) {
        guard engine.live.canFocusPoint || engine.live.canExposurePoint else {
            show("Esta lente não aceita toque para focar.", .info)
            return
        }
        var u = p.x
        let v = p.y
        if engine.isFront && settings.p.mirrorFront { u = 1 - u }
        let sensor: CGPoint
        switch Int(engine.rotationAngle) {
        case 0: sensor = CGPoint(x: u, y: v)
        case 180: sensor = CGPoint(x: 1 - u, y: 1 - v)
        case 270: sensor = CGPoint(x: 1 - v, y: u)
        default: sensor = CGPoint(x: v, y: 1 - u)
        }
        engine.focusAndExpose(at: sensor)
        focusPoint = p
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) { [weak self] in
            if self?.focusPoint == p { self?.focusPoint = nil }
        }
    }

    // MARK: gravação

    var isRecording: Bool { recorder.state == .recording || recorder.state == .paused || recorder.state == .starting }

    func effectiveBitrate() -> Int {
        let p = settings.p
        if p.bitrateMbps > 0 { return p.bitrateMbps * 1_000_000 }
        return effectiveBitrateAuto()
    }

    // Taxa sugerida: generosa, para a imagem não "esfarelar" em textura e movimento.
    func effectiveBitrateAuto() -> Int {
        let p = settings.p
        let f = engine.format
        let px = Int(f.width) * Int(f.height)
        var mbps: Double
        if px >= 3840 * 2000 { mbps = 60 } else if px >= 2560 * 1400 { mbps = 40 } else if px >= 1920 * 1000 { mbps = 25 } else { mbps = 12 }
        if f.fps >= 100 { mbps *= 2.2 } else if f.fps >= 48 { mbps *= 1.6 }
        if p.codec == .h264 { mbps *= 1.5 }
        return Int(mbps * 1_000_000)
    }

    func toggleRecord() {
        if countdown != nil { cancelCountdown(); return }
        switch recorder.state {
        case .recording, .paused: stopRecording(reason: nil)
        case .idle:
            if settings.p.countdown > 0 { startCountdown(settings.p.countdown) } else { startRecording() }
        default: break
        }
    }

    func toggleTorch() {
        torchOn.toggle()
        engine.setTorch(torchOn)
    }

    func togglePause() {
        if recorder.state == .recording { recorder.pause() } else if recorder.state == .paused { recorder.resume() }
    }

    private func preflight() -> Bool {
        guard engine.running else { show("A câmera não está ligada.", .error); return false }
        let needOneMinute = Int64(effectiveBitrate() / 8 * 60)
        updateStatus()
        if freeBytes > 0 && freeBytes < needOneMinute {
            show("Espaço livre para menos de 1 minuto. Libere espaço no iPhone antes de gravar.", .error)
            return false
        }
        if thermal == .critical {
            show("O iPhone está quente demais para gravar. Deixe esfriar um pouco.", .error)
            return false
        }
        return true
    }

    func settingsSummary() -> String {
        let l = engine.live
        let fps = engine.format.fps
        var parts: [String] = []
        parts.append(l.exposureMode == .custom ? "ISO \(Int(l.iso))" : "ISO auto")
        parts.append(l.exposureMode == .custom ? shutterText(l.shutter, fps: fps, angle: false) : "obturador auto")
        parts.append(l.wbMode == .locked ? "\(Int(l.temperature))K" : "balanço auto")
        parts.append(l.focusMode == .locked ? "foco travado" : "foco auto")
        parts.append(engine.format.activeStabilization.label.lowercased() == "desligada" ? "sem estabilização" : "estabilização \(engine.format.activeStabilization.label.lowercased())")
        return parts.joined(separator: " · ")
    }

    func startRecording() {
        guard recorder.state == .idle, preflight() else { return }
        let p = settings.p
        if nextName.isEmpty { refreshNextName(force: true) }
        let lens = engine.lenses.first { $0.id == engine.lensID }?.detail ?? ""
        let lookBurned = p.recordLook && lookActive ? lookName(p) : nil
        let audioOn = p.recordAudio && engine.hasAudio
        let clip = library.begin(name: nextName, fps: engine.format.fps, codec: p.codec.label, bitrate: effectiveBitrate(),
                                 audio: audioOn ? audio.currentInput : "sem áudio", lens: lens, settings: settingsSummary(), look: lookBurned)
        currentClip = clip
        engine.setRotationLocked(true)
        let cfg = RecordConfig(url: library.url(for: clip), codec: p.codec, bitrate: effectiveBitrate(), fps: engine.format.fps,
                               audioSettings: audioOn ? engine.recommendedAudioSettings() : nil, audioBitrate: p.audioBitrate,
                               look: lookBurned != nil ? currentLUT(p) : nil, lookMix: p.lookMix)
        audio.resetClip()
        UIApplication.shared.isIdleTimerDisabled = true
        recorder.start(cfg) { [weak self] result in self?.recordingFinished(clip, result) }
    }

    func stopRecording(reason: String?) {
        guard isRecording else { return }
        pendingReason = reason
        scheduleStopTimer?.invalidate()
        recorder.stop()
    }

    private var pendingReason: String?

    private func recordingFinished(_ clip: ClipMeta, _ result: RecordResult) {
        engine.setRotationLocked(settings.p.lockOrientation)
        if scheduledAt == nil { UIApplication.shared.isIdleTimerDisabled = false }
        let saved = library.finish(clip, result: result)
        currentClip = nil
        if saved.bytes == 0 {
            show(result.error ?? "A gravação não gerou dados.", .error)
        } else {
            var text = pendingReason ?? "Salvo: \(saved.name)"
            if let e = result.error { text = "\(saved.name) foi salvo, mas houve um problema: \(e)" }
            if result.dropped > 0 { text += " · \(result.dropped) quadros perdidos" }
            show(text, result.error != nil || result.dropped > 0 || pendingReason != nil ? .warn : .ok)
        }
        pendingReason = nil
        nextNameEdited = false
        refreshNextName(force: true)
        updateStatus()
    }

    func refreshNextName(force: Bool = false) {
        if nextNameEdited && !force { return }
        nextName = library.nextName(reel: settings.p.reel)
    }

    private func startCountdown(_ n: Int) {
        countdown = n
        countdownTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] t in
            guard let self, let c = self.countdown else { t.invalidate(); return }
            if c <= 1 {
                t.invalidate()
                self.countdown = nil
                self.startRecording()
            } else {
                self.countdown = c - 1
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
            }
        }
    }

    func cancelCountdown() {
        countdownTimer?.invalidate()
        countdown = nil
    }

    // MARK: gravação programada (com o app aberto)

    func schedule(at date: Date, minutes: Int) {
        cancelSchedule(silent: true)
        var target = date
        if target <= Date() { target = Calendar.current.date(byAdding: .day, value: 1, to: target) ?? target }
        scheduledAt = target
        scheduledMinutes = minutes
        UIApplication.shared.isIdleTimerDisabled = true
        let t = Timer(fire: target, interval: 0, repeats: false) { [weak self] _ in
            guard let self else { return }
            self.scheduledAt = nil
            if self.recorder.state == .idle {
                self.startRecording()
                if minutes > 0 {
                    self.scheduleStopTimer = Timer.scheduledTimer(withTimeInterval: Double(minutes * 60), repeats: false) { [weak self] _ in
                        self?.stopRecording(reason: nil)
                    }
                }
            }
        }
        RunLoop.main.add(t, forMode: .common)
        scheduleTimer = t
        let f = DateFormatter()
        f.dateFormat = "HH:mm"
        show("Gravação programada para \(f.string(from: target)). Deixe o app aberto e o iPhone desbloqueado.", .ok)
    }

    func cancelSchedule(silent: Bool = false) {
        scheduleTimer?.invalidate()
        scheduleStopTimer?.invalidate()
        if scheduledAt != nil && !silent { show("Programação cancelada.", .info) }
        scheduledAt = nil
        if !isRecording { UIApplication.shared.isIdleTimerDisabled = false }
    }

    // MARK: estado do aparelho

    func updateStatus() {
        battery = UIDevice.current.batteryLevel
        charging = UIDevice.current.batteryState == .charging || UIDevice.current.batteryState == .full
        let home = URL(fileURLWithPath: NSHomeDirectory())
        if let v = try? home.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]), let free = v.volumeAvailableCapacityForImportantUsage {
            freeBytes = free
        }
        if isRecording && freeBytes > 0 && freeBytes < 400_000_000 {
            stopRecording(reason: "O espaço do iPhone acabou. A gravação foi encerrada e salva.")
        }
    }

    var minutesLeft: Int {
        let bps = effectiveBitrate() + settings.p.audioBitrate
        guard freeBytes > 0, bps > 0 else { return 0 }
        return Int(Double(freeBytes) * 8 / Double(bps) / 60)
    }

    private func updateThermal() {
        let t = ProcessInfo.processInfo.thermalState
        thermal = t
        if t == .serious { show("O iPhone está esquentando. Gravações longas em 4K podem perder quadros.", .warn) }
        if t == .critical {
            show("Temperatura crítica. A gravação será encerrada para proteger o aparelho.", .error)
            if isRecording { stopRecording(reason: "A gravação foi encerrada por temperatura alta. O vídeo foi salvo.") }
        }
    }

    private func handleInterruption(_ reason: String) {
        if isRecording { stopRecording(reason: "\(reason) A gravação foi encerrada e salva.") }
        show(reason, .warn)
    }

    // MARK: monitor no PC

    func setPCMonitor(_ on: Bool) {
        settings.p.pcMonitor = on
        if on { startPC() } else { stopPC(keepPref: false) }
    }

    func startPC() {
        guard !pcOn else { return }
        pcOn = true
        pcError = nil
        monitor.onCommand = { [weak self] cmd in
            DispatchQueue.main.async {
                guard let self else { return }
                switch cmd {
                case "record": self.toggleRecord()
                case "pause": self.togglePause()
                case "stop": self.stopRecording(reason: nil)
                default: break
                }
            }
        }
        monitor.onState = { [weak self] err, n in
            DispatchQueue.main.async {
                guard let self else { return }
                self.pcError = err
                if n != self.pcClients {
                    if n > self.pcClients { self.show("PC conectado ao monitor.", .ok) }
                    self.pcClients = n
                }
                self.refreshPCAddress()
            }
        }
        monitor.start()
        refreshPCAddress()
        pcStatusTimer?.invalidate()
        pcStatusTimer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in self?.publishPCStatus() }
    }

    func stopPC(keepPref: Bool) {
        pcOn = false
        pcStatusTimer?.invalidate()
        pcStatusTimer = nil
        monitor.stop()
        pcClients = 0
        if !keepPref { pcAddress = nil }
    }

    func refreshPCAddress() {
        if let ip = MonitorServer.localIPv4() {
            pcAddress = "http://\(ip):\(monitor.port)"
        } else {
            pcAddress = nil
            pcError = "O iPhone não está num Wi-Fi. Conecte no mesmo roteador do PC."
        }
    }

    private func publishPCStatus() {
        let l = engine.live
        let f = engine.format
        let manual = l.exposureMode == .custom
        let recState: String
        switch recorder.state {
        case .recording, .starting: recState = "recording"
        case .paused: recState = "paused"
        default: recState = "idle"
        }
        var focus = "AF"
        switch l.focusMode {
        case .continuousAutoFocus: focus = "AF-C"
        case .autoFocus: focus = "AF-S"
        case .locked: focus = "MF " + String(format: "%.2f", l.lensPosition).replacingOccurrences(of: ".", with: ",")
        @unknown default: break
        }
        let lensName: String = engine.lenses.first(where: { $0.id == engine.lensID })?.name ?? "—"
        let levels: [Double] = audio.levels.map { Double($0) }
        let holds: [Double] = audio.holds.map { Double($0) }
        let bat: String = battery >= 0 ? String(Int(battery * 100)) + "%" : "—"
        let clipName: String = recorder.state == .idle ? nextName : (currentClip?.name ?? "")
        let kelvin: Int = Int((l.temperature / 50).rounded() * 50)
        let look: String = lookActive ? lookName(settings.p) : ""
        let dict: [String: Any] = [
            "rec": recState,
            "tc": timecode(recorder.elapsed, fps: f.fps),
            "clip": clipName,
            "format": "\(f.resolution.label) · \(f.fps) qps",
            "iso": "\(Int(l.iso))",
            "isoAuto": !manual,
            "shutter": shutterText(l.shutter, fps: f.fps, angle: settings.p.shutterAsAngle),
            "shutterAuto": !manual,
            "wb": String(kelvin) + "K",
            "wbAuto": l.wbMode != .locked,
            "focus": focus,
            "lens": lensName,
            "levels": levels,
            "holds": holds,
            "clipping": audio.clipping,
            "battery": bat,
            "free": "\(minutesLeft) min",
            "dropped": recorder.droppedLive,
            "look": look,
            "sampleRate": audioRate,
        ]
        if let data = try? JSONSerialization.data(withJSONObject: dict) { monitor.setStatus(data) }
    }

    // MARK: avisos

    func show(_ text: String, _ kind: Toast.Kind = .info) {
        let t = Toast(text: text, kind: kind)
        toasts.append(t)
        if toasts.count > 3 { toasts.removeFirst() }
        let delay: Double = kind == .error ? 7 : kind == .warn ? 5.5 : 3.2
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            self?.toasts.removeAll { $0.id == t.id }
        }
    }
}

// MARK: formatação

func shutterText(_ seconds: Double, fps: Int, angle: Bool) -> String {
    guard seconds > 0 else { return "—" }
    if angle && fps > 0 {
        let a = 360 * Double(fps) * seconds
        return a >= 99.5 ? "\(Int(a.rounded()))°" : String(format: "%.1f°", a).replacingOccurrences(of: ".", with: ",")
    }
    if seconds >= 0.5 { return String(format: "%.1f s", seconds).replacingOccurrences(of: ".", with: ",") }
    return "1/\(Int((1 / seconds).rounded()))"
}

func evText(_ v: Float) -> String {
    let r = (v * 10).rounded() / 10
    let s = String(format: "%.1f", abs(r)).replacingOccurrences(of: ".", with: ",")
    return r > 0 ? "+\(s)" : r < 0 ? "−\(s)" : "0"
}

func bytesText(_ b: Int64) -> String {
    if b >= 1_000_000_000 { return String(format: "%.1f GB", Double(b) / 1e9).replacingOccurrences(of: ".", with: ",") }
    return String(format: "%.0f MB", Double(b) / 1e6)
}

func durationText(_ s: Double) -> String {
    let t = Int(s.rounded())
    let h = t / 3600, m = (t % 3600) / 60, sec = t % 60
    return h > 0 ? String(format: "%d:%02d:%02d", h, m, sec) : String(format: "%d:%02d", m, sec)
}

func timecode(_ seconds: Double, fps: Int) -> String {
    let f = max(fps, 1)
    let total = Int(seconds)
    let frames = Int((seconds - Double(total)) * Double(f))
    return String(format: "%02d:%02d:%02d:%02d", total / 3600, (total % 3600) / 60, total % 60, min(frames, f - 1))
}

import AVFoundation
import UIKit
import Combine

// Camera Engine: sessão de captura, lentes, formatos (resolução + quadros por
// segundo), estabilização, rotação e controles manuais reais do AVFoundation.

protocol CaptureSink: AnyObject {
    func captureVideo(_ sampleBuffer: CMSampleBuffer)
    func captureAudio(_ sampleBuffer: CMSampleBuffer)
    func droppedVideoFrame()
}

struct Lens: Identifiable, Equatable {
    let id: String
    let name: String
    let detail: String
    let position: AVCaptureDevice.Position
}

struct FormatInfo: Equatable {
    var width: Int32 = 0
    var height: Int32 = 0
    var fps: Int = 0
    var resolution: ResolutionChoice = .hd1080
    var minISO: Float = 0
    var maxISO: Float = 0
    var minShutter: Double = 0
    var maxShutter: Double = 0
    var stabilization: [StabilizationChoice] = []
    var activeStabilization: StabilizationChoice = .off
    var binned = false
}

struct LiveState: Equatable {
    var iso: Float = 0
    var shutter: Double = 0
    var bias: Float = 0
    var minBias: Float = -2
    var maxBias: Float = 2
    var lensPosition: Float = 0
    var temperature: Float = 0
    var tint: Float = 0
    var zoom: CGFloat = 1
    var minZoom: CGFloat = 1
    var maxZoom: CGFloat = 1
    var exposureMode: AVCaptureDevice.ExposureMode = .continuousAutoExposure
    var focusMode: AVCaptureDevice.FocusMode = .continuousAutoFocus
    var wbMode: AVCaptureDevice.WhiteBalanceMode = .continuousAutoWhiteBalance
    var adjustingFocus = false
    var canCustomExposure = false
    var canLockExposure = false
    var canManualFocus = false
    var canLockFocus = false
    var canManualWB = false
    var canFocusPoint = false
    var canExposurePoint = false
}

final class CameraEngine: NSObject, ObservableObject {
    let session = AVCaptureSession()
    let sessionQueue = DispatchQueue(label: "cinema.session")
    let captureQueue = DispatchQueue(label: "cinema.capture", qos: .userInteractive)
    private let videoOutput = AVCaptureVideoDataOutput()
    private let audioOutput = AVCaptureAudioDataOutput()
    private var videoInput: AVCaptureDeviceInput?
    private var audioInput: AVCaptureDeviceInput?
    private(set) var device: AVCaptureDevice?
    private var rotationCoordinator: AVCaptureDevice.RotationCoordinator?
    private var rotationObservation: NSKeyValueObservation?
    private var pollTimer: Timer?
    private var observers: [NSObjectProtocol] = []

    // chamados na fila de captura
    weak var sink: CaptureSink?
    var onVideoFrame: ((CMSampleBuffer) -> Void)?
    var onAudioFrame: ((CMSampleBuffer) -> Void)?
    var onInterruption: ((String) -> Void)?

    @Published private(set) var lenses: [Lens] = []
    @Published private(set) var lensID = ""
    @Published private(set) var isFront = false
    @Published private(set) var format = FormatInfo()
    @Published private(set) var live = LiveState()
    @Published private(set) var supported: [ResolutionChoice: [Int]] = [:]
    @Published private(set) var running = false
    @Published private(set) var rotationAngle: CGFloat = 90
    @Published private(set) var hasAudio = false
    @Published var notice: String?
    var rotationLocked = false

    static let fpsCandidates = [24, 25, 30, 48, 50, 60, 100, 120, 240]

    // MARK: início

    func start(prefs: Prefs, completion: @escaping (String?) -> Void) {
        AVCaptureDevice.requestAccess(for: .video) { videoOK in
            AVCaptureDevice.requestAccess(for: .audio) { audioOK in
                guard videoOK else {
                    DispatchQueue.main.async { completion("Sem permissão para a câmera. Libere em Ajustes do iPhone > Cinema Camera > Câmera.") }
                    return
                }
                self.sessionQueue.async {
                    self.discoverLenses()
                    self.configureAudioSession()
                    self.session.beginConfiguration()
                    self.session.automaticallyConfiguresApplicationAudioSession = false
                    self.session.automaticallyConfiguresCaptureDeviceForWideColor = false
                    self.setupOutputs()
                    if audioOK { self.setupAudioInput() }
                    self.session.commitConfiguration()
                    let note = self.applyLensAndFormat(prefs: prefs)
                    self.session.startRunning()
                    let running = self.session.isRunning
                    DispatchQueue.main.async {
                        self.running = running
                        self.hasAudio = audioOK && self.audioInput != nil
                        self.startPolling()
                        self.observeSession()
                        var msg = note
                        if !audioOK { msg = (msg.map { $0 + " " } ?? "") + "Sem permissão para o microfone: o vídeo sai sem som. Libere em Ajustes do iPhone > Cinema Camera." }
                        completion(running ? msg : "A câmera não iniciou.")
                    }
                }
            }
        }
    }

    func resumeIfNeeded() {
        sessionQueue.async {
            if !self.session.isRunning { self.session.startRunning() }
            let r = self.session.isRunning
            DispatchQueue.main.async { self.running = r }
        }
    }

    private func configureAudioSession() {
        let s = AVAudioSession.sharedInstance()
        do {
            try s.setCategory(.playAndRecord, mode: .videoRecording, options: [.defaultToSpeaker])
            try s.setPreferredSampleRate(48_000)
            try s.setActive(true)
        } catch {
            DispatchQueue.main.async { self.notice = "Áudio: \(error.localizedDescription)" }
        }
    }

    private func discoverLenses() {
        let types: [AVCaptureDevice.DeviceType] = [.builtInUltraWideCamera, .builtInWideAngleCamera, .builtInTelephotoCamera]
        let found = AVCaptureDevice.DiscoverySession(deviceTypes: types, mediaType: .video, position: .unspecified).devices
        var list: [Lens] = []
        for d in found where d.position == .back {
            switch d.deviceType {
            case .builtInUltraWideCamera: list.append(Lens(id: d.uniqueID, name: "0,5×", detail: "Ultra grande-angular", position: .back))
            case .builtInWideAngleCamera: list.append(Lens(id: d.uniqueID, name: "1×", detail: "Grande-angular (principal)", position: .back))
            case .builtInTelephotoCamera: list.append(Lens(id: d.uniqueID, name: "Tele", detail: "Teleobjetiva", position: .back))
            default: break
            }
        }
        list.sort { order($0.name) < order($1.name) }
        if let f = found.first(where: { $0.position == .front && $0.deviceType == .builtInWideAngleCamera }) {
            list.append(Lens(id: f.uniqueID, name: "Frontal", detail: "Câmera frontal", position: .front))
        }
        DispatchQueue.main.async { self.lenses = list }
        lensesCache = list
    }

    private var lensesCache: [Lens] = []
    private func order(_ name: String) -> Int { name == "0,5×" ? 0 : name == "1×" ? 1 : 2 }

    private func setupOutputs() {
        videoOutput.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
        videoOutput.alwaysDiscardsLateVideoFrames = true
        videoOutput.setSampleBufferDelegate(self, queue: captureQueue)
        if session.canAddOutput(videoOutput) { session.addOutput(videoOutput) }
        audioOutput.setSampleBufferDelegate(self, queue: captureQueue)
        if session.canAddOutput(audioOutput) { session.addOutput(audioOutput) }
    }

    private func setupAudioInput() {
        guard let mic = AVCaptureDevice.default(for: .audio), let input = try? AVCaptureDeviceInput(device: mic) else { return }
        if session.canAddInput(input) {
            session.addInput(input)
            audioInput = input
        }
    }

    func recommendedAudioSettings() -> [String: Any]? {
        audioOutput.recommendedAudioSettingsForAssetWriter(writingTo: .mov) as? [String: Any]
    }

    // MARK: lentes e formatos

    func reconfigure(prefs: Prefs, completion: ((String?) -> Void)? = nil) {
        sessionQueue.async {
            let note = self.applyLensAndFormat(prefs: prefs)
            DispatchQueue.main.async { completion?(note) }
        }
    }

    static func supportedModes(_ d: AVCaptureDevice) -> [ResolutionChoice: [Int]] {
        var out: [ResolutionChoice: [Int]] = [:]
        for r in ResolutionChoice.allCases {
            var set = Set<Int>()
            for f in d.formats {
                let dims = CMVideoFormatDescriptionGetDimensions(f.formatDescription)
                guard dims.width == r.width && dims.height == r.height, isSDR(f) else { continue }
                for range in f.videoSupportedFrameRateRanges {
                    for fps in fpsCandidates where Double(fps) >= range.minFrameRate - 0.01 && Double(fps) <= range.maxFrameRate + 0.01 {
                        set.insert(fps)
                    }
                }
            }
            if !set.isEmpty { out[r] = set.sorted() }
        }
        return out
    }

    // 8 bits (420v / 420f). Os formatos de 10 bits ficam de fora: o app grava SDR Rec.709.
    private static func isSDR(_ f: AVCaptureDevice.Format) -> Bool {
        let sub = CMFormatDescriptionGetMediaSubType(f.formatDescription)
        return sub == kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange || sub == kCVPixelFormatType_420YpCbCr8BiPlanarFullRange
    }

    private static func bestFormat(_ d: AVCaptureDevice, res: ResolutionChoice, fps: Int) -> AVCaptureDevice.Format? {
        let matches = d.formats.filter { f in
            let dims = CMVideoFormatDescriptionGetDimensions(f.formatDescription)
            return dims.width == res.width && dims.height == res.height && isSDR(f) &&
                f.videoSupportedFrameRateRanges.contains { Double(fps) >= $0.minFrameRate - 0.01 && Double(fps) <= $0.maxFrameRate + 0.01 }
        }
        // prefere sem binning (mais detalhe), faixa de vídeo (420v) e com estabilização de cinema
        return matches.sorted { a, b in
            func score(_ f: AVCaptureDevice.Format) -> Int {
                var s = 0
                if !f.isVideoBinned { s += 4 }
                if CMFormatDescriptionGetMediaSubType(f.formatDescription) == kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange { s += 2 }
                if f.isVideoStabilizationModeSupported(.cinematicExtended) { s += 1 }
                return s
            }
            return score(a) > score(b)
        }.first
    }

    @discardableResult
    private func applyLensAndFormat(prefs: Prefs) -> String? {
        let lenses = lensesCache
        let wanted = lenses.first { $0.id == prefs.lensID } ?? lenses.first { $0.name == "1×" } ?? lenses.first
        guard let lens = wanted, let dev = AVCaptureDevice(uniqueID: lens.id) else { return "Nenhuma câmera encontrada." }

        session.beginConfiguration()
        session.sessionPreset = .inputPriority
        if let old = videoInput { session.removeInput(old) }
        do {
            let input = try AVCaptureDeviceInput(device: dev)
            guard session.canAddInput(input) else {
                session.commitConfiguration()
                return "Não foi possível usar esta lente."
            }
            session.addInput(input)
            videoInput = input
        } catch {
            session.commitConfiguration()
            return "Não foi possível abrir a câmera: \(error.localizedDescription)"
        }
        device = dev

        let modes = Self.supportedModes(dev)
        var res = prefs.resolution
        var fps = prefs.fps
        var note: String?
        if modes[res]?.contains(fps) != true {
            if let list = modes[res], let near = list.min(by: { abs($0 - fps) < abs($1 - fps) }) {
                note = "Esta lente não grava \(res.label) a \(fps) qps. Usando \(near) qps."
                fps = near
            } else if let r = ResolutionChoice.allCases.reversed().first(where: { modes[$0]?.contains(fps) == true }) {
                note = "Esta lente não grava em \(res.label). Usando \(r.label)."
                res = r
            } else {
                res = .hd1080
                fps = modes[.hd1080]?.first ?? 30
                note = "Formato indisponível nesta lente. Usando 1080p a \(fps) qps."
            }
        }
        guard let fmt = Self.bestFormat(dev, res: res, fps: fps) else {
            session.commitConfiguration()
            return "Formato indisponível."
        }
        var lockError: Error?
        let formatException = ObjCCatch.run {
            do {
                try dev.lockForConfiguration()
                dev.activeFormat = fmt
                let d = CMTime(value: 1, timescale: CMTimeScale(fps))
                dev.activeVideoMinFrameDuration = d
                dev.activeVideoMaxFrameDuration = d
                if fmt.supportedColorSpaces.contains(.sRGB) { dev.activeColorSpace = .sRGB }
                if dev.isFocusModeSupported(.continuousAutoFocus) { dev.focusMode = .continuousAutoFocus }
                if dev.isExposureModeSupported(.continuousAutoExposure) { dev.exposureMode = .continuousAutoExposure }
                if dev.isWhiteBalanceModeSupported(.continuousAutoWhiteBalance) { dev.whiteBalanceMode = .continuousAutoWhiteBalance }
                dev.isSubjectAreaChangeMonitoringEnabled = false
                dev.unlockForConfiguration()
            } catch {
                lockError = error
            }
        }
        if let formatException {
            session.commitConfiguration()
            return "A câmera recusou o formato (\(formatException))."
        }
        if let lockError {
            session.commitConfiguration()
            return "A câmera recusou o formato: \(lockError.localizedDescription)"
        }

        var stab: [StabilizationChoice] = [.off]
        for s in [StabilizationChoice.standard, .cinematic, .cinematicExtended] where fmt.isVideoStabilizationModeSupported(s.mode) { stab.append(s) }
        var activeStab = StabilizationChoice.off
        if let conn = videoOutput.connection(with: .video) {
            if conn.isVideoStabilizationSupported {
                let choice = stab.contains(prefs.stabilization) ? prefs.stabilization : (stab.last ?? .off)
                if ObjCCatch.run({ conn.preferredVideoStabilizationMode = choice.mode }) == nil { activeStab = choice }
            }
            if conn.isVideoMirroringSupported {
                _ = ObjCCatch.run {
                    conn.automaticallyAdjustsVideoMirroring = false
                    conn.isVideoMirrored = false
                }
            }
        }
        session.commitConfiguration()

        let dims = CMVideoFormatDescriptionGetDimensions(fmt.formatDescription)
        let info = FormatInfo(width: dims.width, height: dims.height, fps: fps, resolution: res,
                              minISO: fmt.minISO, maxISO: fmt.maxISO,
                              minShutter: fmt.minExposureDuration.seconds,
                              maxShutter: min(fmt.maxExposureDuration.seconds, 1.0 / Double(fps)),
                              stabilization: stab, activeStabilization: activeStab, binned: fmt.isVideoBinned)
        DispatchQueue.main.async {
            self.format = info
            self.supported = modes
            self.lensID = lens.id
            self.isFront = lens.position == .front
            self.setupRotation(for: dev)
        }
        return note
    }

    // MARK: rotação (o quadro já chega girado conforme o aparelho)

    private func setupRotation(for dev: AVCaptureDevice) {
        rotationObservation = nil
        let rc = AVCaptureDevice.RotationCoordinator(device: dev, previewLayer: nil)
        rotationCoordinator = rc
        applyRotation(rc.videoRotationAngleForHorizonLevelCapture)
        rotationObservation = rc.observe(\.videoRotationAngleForHorizonLevelCapture, options: [.new]) { [weak self] coord, _ in
            let angle = coord.videoRotationAngleForHorizonLevelCapture
            DispatchQueue.main.async { self?.applyRotation(angle) }
        }
    }

    private func applyRotation(_ angle: CGFloat) {
        guard !rotationLocked, [0, 90, 180, 270].contains(Int(angle)) else { return }
        if rotationAngle != angle { rotationAngle = angle }
        sessionQueue.async {
            if let conn = self.videoOutput.connection(with: .video), conn.isVideoRotationAngleSupported(angle) {
                _ = ObjCCatch.run { conn.videoRotationAngle = angle }
            }
        }
    }

    func setRotationLocked(_ locked: Bool) {
        rotationLocked = locked
        if !locked, let rc = rotationCoordinator { applyRotation(rc.videoRotationAngleForHorizonLevelCapture) }
    }

    // MARK: leitura dos valores ao vivo

    private func startPolling() {
        pollTimer?.invalidate()
        pollTimer = Timer.scheduledTimer(withTimeInterval: 0.2, repeats: true) { [weak self] _ in self?.poll() }
    }

    // Lê na fila da sessão (a mesma que troca de lente), nunca no meio de uma troca.
    private func poll() {
        guard !polling else { return }
        polling = true
        sessionQueue.async {
            var result: LiveState?
            _ = ObjCCatch.run { result = self.readLive() }
            DispatchQueue.main.async {
                self.polling = false
                if let s = result, s != self.live { self.live = s }
            }
        }
    }

    private var polling = false

    private func readLive() -> LiveState? {
        guard let d = device else { return nil }
        var s = LiveState()
        s.iso = d.iso
        s.shutter = d.exposureDuration.seconds
        s.bias = d.exposureTargetBias
        s.minBias = d.minExposureTargetBias
        s.maxBias = d.maxExposureTargetBias
        s.lensPosition = d.lensPosition
        // converter ganhos em Kelvin só vale com ganhos válidos (entre 1 e o máximo);
        // fora disso o iOS lança exceção e o app fecharia
        let g = d.deviceWhiteBalanceGains
        let maxG = d.maxWhiteBalanceGain
        if g.redGain >= 1, g.greenGain >= 1, g.blueGain >= 1, g.redGain <= maxG, g.greenGain <= maxG, g.blueGain <= maxG {
            let tt = d.temperatureAndTintValues(for: g)
            s.temperature = tt.temperature
            s.tint = tt.tint
        } else {
            s.temperature = live.temperature
            s.tint = live.tint
        }
        s.zoom = d.videoZoomFactor
        s.minZoom = d.minAvailableVideoZoomFactor
        s.maxZoom = min(d.maxAvailableVideoZoomFactor, 10)
        s.exposureMode = d.exposureMode
        s.focusMode = d.focusMode
        s.wbMode = d.whiteBalanceMode
        s.adjustingFocus = d.isAdjustingFocus
        s.canCustomExposure = d.isExposureModeSupported(.custom)
        s.canLockExposure = d.isExposureModeSupported(.locked)
        s.canManualFocus = d.isFocusModeSupported(.locked) && d.isLockingFocusWithCustomLensPositionSupported
        s.canLockFocus = d.isFocusModeSupported(.locked)
        s.canManualWB = d.isWhiteBalanceModeSupported(.locked) && d.isLockingWhiteBalanceWithCustomDeviceGainsSupported
        s.canFocusPoint = d.isFocusPointOfInterestSupported
        s.canExposurePoint = d.isExposurePointOfInterestSupported
        return s
    }

    // MARK: controles manuais

    private func withDevice(_ what: String, _ body: @escaping (AVCaptureDevice) throws -> Void) {
        sessionQueue.async {
            guard let d = self.device else { return }
            var swiftError: Error?
            var locked = false
            let exception = ObjCCatch.run {
                do {
                    try d.lockForConfiguration()
                    locked = true
                    try body(d)
                } catch {
                    swiftError = error
                }
            }
            if locked { d.unlockForConfiguration() }
            if let msg = exception ?? swiftError?.localizedDescription {
                DispatchQueue.main.async { self.notice = "A câmera recusou \(what): \(msg)" }
            }
        }
    }

    func setISO(_ iso: Float) {
        withDevice("o ISO") { d in
            guard d.isExposureModeSupported(.custom) else { return }
            let v = min(max(iso, d.activeFormat.minISO), d.activeFormat.maxISO)
            d.setExposureModeCustom(duration: AVCaptureDevice.currentExposureDuration, iso: v, completionHandler: nil)
        }
    }

    func setShutter(_ seconds: Double) {
        withDevice("o obturador") { d in
            guard d.isExposureModeSupported(.custom) else { return }
            let f = d.activeFormat
            let maxT = min(f.maxExposureDuration.seconds, d.activeVideoMaxFrameDuration.seconds)
            let t = min(max(seconds, f.minExposureDuration.seconds), maxT)
            d.setExposureModeCustom(duration: CMTime(seconds: t, preferredTimescale: 1_000_000), iso: AVCaptureDevice.currentISO, completionHandler: nil)
        }
    }

    func exposureAuto() {
        withDevice("a exposição automática") { d in
            if d.isExposureModeSupported(.continuousAutoExposure) { d.exposureMode = .continuousAutoExposure }
        }
    }

    func lockExposure() {
        withDevice("a trava de exposição") { d in
            if d.isExposureModeSupported(.locked) { d.exposureMode = .locked }
        }
    }

    func setBias(_ v: Float) {
        withDevice("a compensação") { d in
            d.setExposureTargetBias(min(max(v, d.minExposureTargetBias), d.maxExposureTargetBias), completionHandler: nil)
        }
    }

    func focusAuto() {
        withDevice("o foco automático") { d in
            if d.isFocusModeSupported(.continuousAutoFocus) { d.focusMode = .continuousAutoFocus }
        }
    }

    func focusLock() {
        withDevice("a trava de foco") { d in
            if d.isFocusModeSupported(.locked) { d.focusMode = .locked }
        }
    }

    func setLensPosition(_ p: Float) {
        withDevice("o foco manual") { d in
            guard d.isLockingFocusWithCustomLensPositionSupported else { return }
            d.setFocusModeLocked(lensPosition: min(max(p, 0), 1), completionHandler: nil)
        }
    }

    // ponto em coordenadas do sensor (0 a 1, paisagem)
    func focusAndExpose(at p: CGPoint) {
        withDevice("o ponto de foco") { d in
            if d.isFocusPointOfInterestSupported && d.isFocusModeSupported(.autoFocus) {
                d.focusPointOfInterest = p
                d.focusMode = .autoFocus
            }
            if d.isExposurePointOfInterestSupported && d.exposureMode != .custom && d.isExposureModeSupported(.continuousAutoExposure) {
                d.exposurePointOfInterest = p
                d.exposureMode = .continuousAutoExposure
            }
        }
    }

    func wbAuto() {
        withDevice("o balanço automático") { d in
            if d.isWhiteBalanceModeSupported(.continuousAutoWhiteBalance) { d.whiteBalanceMode = .continuousAutoWhiteBalance }
        }
    }

    func lockWB() {
        withDevice("a trava de balanço") { d in
            if d.isWhiteBalanceModeSupported(.locked) { d.whiteBalanceMode = .locked }
        }
    }

    func setWB(temperature: Float, tint: Float) {
        withDevice("o balanço de branco") { d in
            guard d.isLockingWhiteBalanceWithCustomDeviceGainsSupported else { return }
            let values = AVCaptureDevice.WhiteBalanceTemperatureAndTintValues(temperature: temperature, tint: tint)
            var g = d.deviceWhiteBalanceGains(for: values)
            let maxG = d.maxWhiteBalanceGain
            g.redGain = min(max(g.redGain, 1), maxG)
            g.greenGain = min(max(g.greenGain, 1), maxG)
            g.blueGain = min(max(g.blueGain, 1), maxG)
            d.setWhiteBalanceModeLocked(with: g, completionHandler: nil)
        }
    }

    var hasTorch: Bool { device?.hasTorch ?? false }

    func setTorch(_ on: Bool) {
        withDevice("a lanterna") { d in
            guard d.hasTorch else { return }
            if on, d.isTorchModeSupported(.on) { try d.setTorchModeOn(level: 0.6) } else if d.isTorchModeSupported(.off) { d.torchMode = .off }
        }
    }

    func setZoom(_ z: CGFloat, smooth: Bool = false) {
        withDevice("o zoom") { d in
            let v = min(max(z, d.minAvailableVideoZoomFactor), min(d.maxAvailableVideoZoomFactor, 10))
            if smooth { d.ramp(toVideoZoomFactor: v, withRate: 4) } else { d.videoZoomFactor = v }
        }
    }

    // MARK: interrupções

    private func observeSession() {
        guard observers.isEmpty else { return }
        let nc = NotificationCenter.default
        observers.append(nc.addObserver(forName: NSNotification.Name("AVCaptureSessionWasInterruptedNotification"), object: session, queue: .main) { [weak self] n in
            var reason = "A câmera foi interrompida."
            if let raw = n.userInfo?["AVCaptureSessionInterruptionReasonKey"] as? Int, let r = AVCaptureSession.InterruptionReason(rawValue: raw) {
                switch r {
                case .audioDeviceInUseByAnotherClient, .videoDeviceInUseByAnotherClient: reason = "Outro app passou a usar a câmera ou o microfone."
                case .videoDeviceNotAvailableWithMultipleForegroundApps: reason = "A câmera não funciona com dois apps na tela."
                case .videoDeviceNotAvailableDueToSystemPressure: reason = "O iPhone desligou a câmera por aquecimento."
                default: break
                }
            }
            self?.onInterruption?(reason)
        })
        observers.append(nc.addObserver(forName: NSNotification.Name("AVCaptureSessionRuntimeErrorNotification"), object: session, queue: .main) { [weak self] n in
            let err = n.userInfo?["AVCaptureSessionErrorKey"] as? NSError
            self?.onInterruption?("Erro da câmera: \(err?.localizedDescription ?? "desconhecido"). Religando.")
            self?.resumeIfNeeded()
        })
    }

    // MARK: diagnóstico

    func diagnostics() -> String {
        var lines: [String] = []
        lines.append("Aparelho: \(UIDevice.current.model), iOS \(UIDevice.current.systemVersion)")
        for lens in lensesCache {
            guard let d = AVCaptureDevice(uniqueID: lens.id) else { continue }
            lines.append("")
            lines.append("\(lens.name) · \(lens.detail)")
            let modes = Self.supportedModes(d)
            for r in ResolutionChoice.allCases {
                if let f = modes[r] { lines.append("  \(r.label): \(f.map(String.init).joined(separator: ", ")) qps") }
            }
            lines.append("  Exposição manual: \(d.isExposureModeSupported(.custom) ? "sim" : "não") · Foco manual: \(d.isLockingFocusWithCustomLensPositionSupported ? "sim" : "não") · Balanço manual: \(d.isLockingWhiteBalanceWithCustomDeviceGainsSupported ? "sim" : "não")")
            lines.append("  Zoom: \(String(format: "%.1f", d.minAvailableVideoZoomFactor)) a \(String(format: "%.1f", d.maxAvailableVideoZoomFactor))")
        }
        let f = format
        lines.append("")
        lines.append("Em uso: \(f.width)×\(f.height) a \(f.fps) qps · ISO \(Int(f.minISO))–\(Int(f.maxISO)) · obturador 1/\(Int(1 / max(f.maxShutter, 0.0001))) a 1/\(Int(1 / max(f.minShutter, 0.000001)))")
        lines.append("Estabilização disponível: \(f.stabilization.map { $0.label }.joined(separator: ", ")) · em uso: \(f.activeStabilization.label)")
        lines.append("Binning: \(f.binned ? "sim (menos detalhe, mais sensível)" : "não")")
        return lines.joined(separator: "\n")
    }
}

extension CameraEngine: AVCaptureVideoDataOutputSampleBufferDelegate, AVCaptureAudioDataOutputSampleBufferDelegate {
    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        if output === videoOutput {
            onVideoFrame?(sampleBuffer)
            sink?.captureVideo(sampleBuffer)
        } else {
            onAudioFrame?(sampleBuffer)
            sink?.captureAudio(sampleBuffer)
        }
    }

    func captureOutput(_ output: AVCaptureOutput, didDrop sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        if output === videoOutput { sink?.droppedVideoFrame() }
    }
}

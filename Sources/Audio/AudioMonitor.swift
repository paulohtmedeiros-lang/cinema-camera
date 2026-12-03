import AVFoundation
import Combine

// Audio Monitor: escolha de microfone, ganho (quando o microfone permite),
// estéreo no microfone embutido e medidor de pico em dBFS com aviso de clipping.

final class AudioMonitor: ObservableObject {
    @Published private(set) var inputs: [AVAudioSessionPortDescription] = []
    @Published private(set) var currentInput = ""
    @Published private(set) var currentUID = ""
    @Published private(set) var gainSettable = false
    @Published private(set) var gain: Float = 0.5
    @Published private(set) var stereoAvailable = false
    @Published private(set) var sampleRate: Double = 0
    @Published private(set) var channels = 1
    @Published private(set) var levels: [Float] = [-90, -90]
    @Published private(set) var holds: [Float] = [-90, -90]
    @Published private(set) var clipping = false
    @Published private(set) var clipCount = 0

    private var peakAccum: [Float] = [0, 0]
    private var lastPublish = CACurrentMediaTime()
    private var holdTime: [CFTimeInterval] = [0, 0]
    private var clipAt: CFTimeInterval = 0
    private var routeObserver: NSObjectProtocol?

    init() {
        routeObserver = NotificationCenter.default.addObserver(forName: AVAudioSession.routeChangeNotification, object: nil, queue: .main) { [weak self] _ in
            self?.refresh()
        }
    }

    func refresh() {
        let s = AVAudioSession.sharedInstance()
        inputs = s.availableInputs ?? []
        let cur = s.currentRoute.inputs.first
        currentInput = cur?.portName ?? "Nenhum"
        currentUID = cur?.uid ?? ""
        gainSettable = s.isInputGainSettable
        gain = s.inputGain
        sampleRate = s.sampleRate
        stereoAvailable = builtInStereoSource() != nil
    }

    func select(_ port: AVAudioSessionPortDescription) {
        try? AVAudioSession.sharedInstance().setPreferredInput(port)
        refresh()
    }

    func setGain(_ v: Float) {
        let s = AVAudioSession.sharedInstance()
        guard s.isInputGainSettable else { return }
        try? s.setInputGain(min(max(v, 0), 1))
        gain = s.inputGain
    }

    private func builtInStereoSource() -> (AVAudioSessionPortDescription, AVAudioSessionDataSourceDescription)? {
        let s = AVAudioSession.sharedInstance()
        guard let mic = s.availableInputs?.first(where: { $0.portType == .builtInMic }),
              let sources = mic.dataSources else { return nil }
        guard let src = sources.first(where: { $0.supportedPolarPatterns?.contains(.stereo) == true }) else { return nil }
        return (mic, src)
    }

    // Estéreo só existe no microfone embutido e precisa saber a orientação do aparelho.
    private var lastStereo: Bool?
    private var lastOrientation: Int?

    func configureStereo(_ on: Bool, rotationAngle: CGFloat) {
        let key = Int(rotationAngle)
        // só mexe no microfone quando algo mudou de verdade
        if lastStereo == on && lastOrientation == key { return }
        lastStereo = on
        lastOrientation = key
        guard let (mic, src) = builtInStereoSource() else { return }
        // só o microfone do próprio iPhone tem estéreo; com microfone externo, não mexe
        let s = AVAudioSession.sharedInstance()
        if let cur = s.currentRoute.inputs.first, cur.portType != .builtInMic { return }
        _ = ObjCCatch.run { self.applyStereo(on, key, mic, src, s) }
        refresh()
    }

    private func applyStereo(_ on: Bool, _ key: Int, _ mic: AVAudioSessionPortDescription, _ src: AVAudioSessionDataSourceDescription, _ s: AVAudioSession) {
        do {
            try src.setPreferredPolarPattern(on ? .stereo : (src.supportedPolarPatterns?.first(where: { $0 != .stereo }) ?? .omnidirectional))
            try mic.setPreferredDataSource(src)
            let orientation: AVAudioSession.StereoOrientation
            switch key {
            case 0: orientation = .landscapeRight
            case 180: orientation = .landscapeLeft
            case 270: orientation = .portraitUpsideDown
            default: orientation = .portrait
            }
            try s.setPreferredInputOrientation(orientation)
        } catch { }
    }

    func resetClip() {
        clipCount = 0
        clipping = false
    }

    // Chamado na fila de captura para cada pedaço de áudio.
    func process(_ sb: CMSampleBuffer) {
        guard let fmt = CMSampleBufferGetFormatDescription(sb),
              let asbdPtr = CMAudioFormatDescriptionGetStreamBasicDescription(fmt) else { return }
        let asbd = asbdPtr.pointee
        let chCount = Int(asbd.mChannelsPerFrame)
        guard chCount > 0 else { return }
        let listSize = AudioBufferList.sizeInBytes(maximumBuffers: chCount)
        let abl = AudioBufferList.allocate(maximumBuffers: chCount)
        defer { free(abl.unsafeMutablePointer) }
        var block: CMBlockBuffer?
        let status = CMSampleBufferGetAudioBufferListWithRetainedBlockBuffer(
            sb, bufferListSizeNeededOut: nil, bufferListOut: abl.unsafeMutablePointer, bufferListSize: listSize,
            blockBufferAllocator: nil, blockBufferMemoryAllocator: nil,
            flags: kCMSampleBufferFlag_AudioBufferList_Assure16ByteAlignment, blockBufferOut: &block)
        guard status == noErr else { return }

        let isFloat = (asbd.mFormatFlags & kAudioFormatFlagIsFloat) != 0
        let nonInterleaved = (asbd.mFormatFlags & kAudioFormatFlagIsNonInterleaved) != 0
        let bits = Int(asbd.mBitsPerChannel)
        var peaks: [Float] = [0, 0]

        for (bi, buf) in abl.enumerated() {
            guard let mData = buf.mData else { continue }
            let bytes = Int(buf.mDataByteSize)
            let stride = nonInterleaved ? 1 : max(1, Int(buf.mNumberChannels))
            if isFloat && bits == 32 {
                let p = mData.assumingMemoryBound(to: Float.self)
                let n = bytes / 4
                for i in 0..<n {
                    let ch = nonInterleaved ? min(bi, 1) : min(i % stride, 1)
                    let v = abs(p[i])
                    if v > peaks[ch] { peaks[ch] = v }
                }
            } else if bits == 16 {
                let p = mData.assumingMemoryBound(to: Int16.self)
                let n = bytes / 2
                for i in 0..<n {
                    let ch = nonInterleaved ? min(bi, 1) : min(i % stride, 1)
                    let v = abs(Float(p[i])) / 32768
                    if v > peaks[ch] { peaks[ch] = v }
                }
            } else if bits == 32 {
                let p = mData.assumingMemoryBound(to: Int32.self)
                let n = bytes / 4
                for i in 0..<n {
                    let ch = nonInterleaved ? min(bi, 1) : min(i % stride, 1)
                    let v = abs(Float(p[i])) / 2_147_483_648
                    if v > peaks[ch] { peaks[ch] = v }
                }
            }
        }
        if chCount == 1 { peaks[1] = peaks[0] }
        peakAccum[0] = max(peakAccum[0], peaks[0])
        peakAccum[1] = max(peakAccum[1], peaks[1])

        let now = CACurrentMediaTime()
        guard now - lastPublish > 0.045 else { return }
        lastPublish = now
        let acc = peakAccum
        peakAccum = [0, 0]
        let clippedNow = acc[0] >= 0.989 || acc[1] >= 0.989
        DispatchQueue.main.async {
            self.channels = chCount
            for c in 0..<2 {
                let db: Float = acc[c] > 0 ? 20 * log10(acc[c]) : -90
                self.levels[c] = max(db, self.levels[c] - 1.5)
                if db >= self.holds[c] || now - self.holdTime[c] > 1.5 {
                    self.holds[c] = db
                    self.holdTime[c] = now
                }
            }
            if clippedNow {
                if now - self.clipAt > 0.3 { self.clipCount += 1 }
                self.clipAt = now
            }
            self.clipping = now - self.clipAt < 2
        }
    }
}

extension AudioMonitor {
    // Áudio para o Monitor no PC: 16 bits, mono (primeiro canal), na taxa original.
    static func pcm16Mono(_ sb: CMSampleBuffer) -> (Data, Double)? {
        guard let fmt = CMSampleBufferGetFormatDescription(sb),
              let asbdPtr = CMAudioFormatDescriptionGetStreamBasicDescription(fmt) else { return nil }
        let asbd = asbdPtr.pointee
        let chCount = Int(asbd.mChannelsPerFrame)
        let frames = CMSampleBufferGetNumSamples(sb)
        guard chCount > 0, frames > 0 else { return nil }
        let abl = AudioBufferList.allocate(maximumBuffers: chCount)
        defer { free(abl.unsafeMutablePointer) }
        var block: CMBlockBuffer?
        let status = CMSampleBufferGetAudioBufferListWithRetainedBlockBuffer(
            sb, bufferListSizeNeededOut: nil, bufferListOut: abl.unsafeMutablePointer,
            bufferListSize: AudioBufferList.sizeInBytes(maximumBuffers: chCount),
            blockBufferAllocator: nil, blockBufferMemoryAllocator: nil,
            flags: kCMSampleBufferFlag_AudioBufferList_Assure16ByteAlignment, blockBufferOut: &block)
        guard status == noErr, let first = abl.first, let mData = first.mData else { return nil }
        let isFloat = (asbd.mFormatFlags & kAudioFormatFlagIsFloat) != 0
        let nonInterleaved = (asbd.mFormatFlags & kAudioFormatFlagIsNonInterleaved) != 0
        let stride = nonInterleaved ? 1 : max(1, Int(first.mNumberChannels))
        let bits = Int(asbd.mBitsPerChannel)
        var out = [Int16](repeating: 0, count: frames)
        if isFloat && bits == 32 {
            let p = mData.assumingMemoryBound(to: Float.self)
            let n = min(frames, Int(first.mDataByteSize) / 4 / stride)
            for i in 0..<n { out[i] = Int16(max(-1, min(1, p[i * stride])) * 32767) }
        } else if bits == 16 {
            let p = mData.assumingMemoryBound(to: Int16.self)
            let n = min(frames, Int(first.mDataByteSize) / 2 / stride)
            for i in 0..<n { out[i] = p[i * stride] }
        } else if bits == 32 {
            let p = mData.assumingMemoryBound(to: Int32.self)
            let n = min(frames, Int(first.mDataByteSize) / 4 / stride)
            for i in 0..<n { out[i] = Int16(truncatingIfNeeded: p[i * stride] >> 16) }
        } else {
            return nil
        }
        let data = out.withUnsafeBufferPointer { Data(buffer: $0) }
        return (data, asbd.mSampleRate)
    }
}

func meterFraction(_ db: Float) -> CGFloat {
    CGFloat(max(0, min(1, (db + 60) / 60)))
}

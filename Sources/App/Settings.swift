import Foundation
import AVFoundation

enum ResolutionChoice: String, Codable, CaseIterable, Identifiable {
    case hd720, hd1080, qhd1440, uhd4k
    var id: String { rawValue }
    var width: Int32 {
        switch self {
        case .hd720: return 1280
        case .hd1080: return 1920
        case .qhd1440: return 2560
        case .uhd4k: return 3840
        }
    }
    var height: Int32 {
        switch self {
        case .hd720: return 720
        case .hd1080: return 1080
        case .qhd1440: return 1440
        case .uhd4k: return 2160
        }
    }
    var label: String {
        switch self {
        case .hd720: return "720p"
        case .hd1080: return "1080p"
        case .qhd1440: return "1440p"
        case .uhd4k: return "4K"
        }
    }
}

enum CodecChoice: String, Codable, CaseIterable, Identifiable {
    case hevc, h264
    var id: String { rawValue }
    var label: String { self == .hevc ? "HEVC (H.265)" : "H.264" }
}

enum StabilizationChoice: String, Codable, CaseIterable, Identifiable {
    case off, standard, cinematic, cinematicExtended
    var id: String { rawValue }
    var label: String {
        switch self {
        case .off: return "Desligada"
        case .standard: return "Padrão"
        case .cinematic: return "Cinema"
        case .cinematicExtended: return "Cinema estendida"
        }
    }
    var mode: AVCaptureVideoStabilizationMode {
        switch self {
        case .off: return .off
        case .standard: return .standard
        case .cinematic: return .cinematic
        case .cinematicExtended: return .cinematicExtended
        }
    }
}

enum GridChoice: String, Codable, CaseIterable, Identifiable {
    case none, thirds, golden, quarters, diagonals, crosshair
    var id: String { rawValue }
    var label: String {
        switch self {
        case .none: return "Nenhuma"
        case .thirds: return "Terços"
        case .golden: return "Proporção áurea"
        case .quarters: return "Quartos"
        case .diagonals: return "Diagonais"
        case .crosshair: return "Cruz central"
        }
    }
}

enum UIModeChoice: String, Codable {
    case full, panel
}

struct Prefs: Codable, Equatable {
    var lensID: String = ""
    var resolution: ResolutionChoice = .uhd4k
    var fps: Int = 24
    var codec: CodecChoice = .hevc
    var bitrateMbps: Int = 0
    var stabilization: StabilizationChoice = .standard
    var stereo: Bool = true
    var audioBitrate: Int = 256_000
    var recordAudio: Bool = true
    var recordLook: Bool = false
    var countdown: Int = 0
    var reel: String = "A001"
    var shutterAsAngle: Bool = false
    var peaking: Bool = false
    var peakColor: Int = 0
    var peakLevel: Int = 3
    var zebra: Bool = false
    var zebraLevel: Int = 95
    var histogram: Bool = true
    var guideID: String = "off"
    var secondGuideID: String = "off"
    var customRatio: Double = 2.0
    var guideOpacity: Double = 0.6
    var grid: GridChoice = .none
    var safeAreas: Bool = false
    var lookID: String = "neutro"
    var lookMix: Double = 1
    var mirrorFront: Bool = true
    var hints: Bool = true
    var uiMode: UIModeChoice = .full
    var falseColor: Bool = false
    var level: Bool = false
    var desqueeze: Double = 1
    var lockOrientation: Bool = false
    var volumeRecord: Bool = true
    var pcMonitor: Bool = false
}

// Guarda as preferências no aparelho. Se uma versão nova do app acrescentar
// campos, os valores antigos são mantidos e os novos entram com o padrão.
final class SettingsStore: ObservableObject {
    private static let key = "cinema.prefs.v1"
    @Published var p: Prefs { didSet { save() } }

    init() {
        p = SettingsStore.load()
    }

    private static func load() -> Prefs {
        guard let stored = UserDefaults.standard.data(forKey: key),
              let storedDict = try? JSONSerialization.jsonObject(with: stored) as? [String: Any],
              let defaultsData = try? JSONEncoder().encode(Prefs()),
              var merged = try? JSONSerialization.jsonObject(with: defaultsData) as? [String: Any]
        else { return Prefs() }
        for (k, v) in storedDict where merged[k] != nil { merged[k] = v }
        guard let data = try? JSONSerialization.data(withJSONObject: merged),
              let prefs = try? JSONDecoder().decode(Prefs.self, from: data)
        else { return Prefs() }
        return prefs
    }

    private func save() {
        if let d = try? JSONEncoder().encode(p) { UserDefaults.standard.set(d, forKey: SettingsStore.key) }
    }
}

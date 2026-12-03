import Foundation

// Looks em LUT 3D. Os presets são gerados por funções de cor (curva em S, split
// toning, saturação, fade). Servem para o monitor; só vão para o arquivo se o
// usuário ligar "Gravar com o look" ou exportar com look.

struct LUTData {
    let size: Int
    let data: [Float] // RGBA, R varia mais rápido, depois G, depois B (mesma ordem do .cube e do Core Image)
}

struct LookPreset: Identifiable {
    let id: String
    let name: String
    let detail: String
    let transform: (([Float]) -> [Float])?
}

struct LookParams {
    var gain: [Float] = [1, 1, 1]
    var contrast: Float = 1
    var shadow: [Float] = [0, 0, 0]
    var highlight: [Float] = [0, 0, 0]
    var sat: Float = 1
    var lift: Float = 0
    var top: Float = 1
    var warmBoost: Float = 0
    var finalGain: [Float] = [1, 1, 1] // aplicado no fim (tinge o preto e branco, por exemplo)
}

enum Looks {
    static func clamp01(_ x: Float) -> Float { min(1, max(0, x)) }
    static func luma(_ c: [Float]) -> Float { 0.2126 * c[0] + 0.7152 * c[1] + 0.0722 * c[2] }

    static func sCurve(_ x: Float, _ c: Float, pivot: Float = 0.42) -> Float {
        let v = clamp01(x)
        if v < pivot { return pivot * pow(v / pivot, c) }
        return 1 - (1 - pivot) * pow((1 - v) / (1 - pivot), c)
    }

    static func saturate(_ c: [Float], _ s: Float) -> [Float] {
        let y = luma(c)
        return c.map { y + ($0 - y) * s }
    }

    static func make(_ p: LookParams) -> ([Float]) -> [Float] {
        return { rgb in
            var c: [Float] = [rgb[0] * p.gain[0], rgb[1] * p.gain[1], rgb[2] * p.gain[2]]
            c = c.map { sCurve($0, p.contrast) }
            let y = clamp01(luma(c))
            let ws = (1 - y) * (1 - y)
            let wh = y * y
            c = [c[0] + p.shadow[0] * ws + p.highlight[0] * wh,
                 c[1] + p.shadow[1] * ws + p.highlight[1] * wh,
                 c[2] + p.shadow[2] * ws + p.highlight[2] * wh]
            if p.warmBoost != 0 {
                let warm = clamp01((c[0] - c[2]) * 2)
                c = saturate(c, 1 + p.warmBoost * warm)
            }
            c = saturate(c, p.sat)
            c = c.map { p.lift + clamp01($0) * (p.top - p.lift) }
            c = [c[0] * p.finalGain[0], c[1] * p.finalGain[1], c[2] * p.finalGain[2]]
            return c.map { clamp01($0) }
        }
    }

    static let presets: [LookPreset] = [
        LookPreset(id: "neutro", name: "Neutro", detail: "A imagem como a câmera entrega.", transform: nil),
        LookPreset(id: "cinema-natural", name: "Cinema natural", detail: "Contraste suave, cores fiéis, altas luzes um pouco mais quentes.",
                   transform: make(LookParams(contrast: 1.1, highlight: [0.012, 0.004, -0.01], sat: 0.94))),
        LookPreset(id: "kodak", name: "Kodak Film", detail: "Inspirado em negativo de cinema: meios-tons quentes, vermelhos ricos, sombras com leve ciano.",
                   transform: make(LookParams(gain: [1.03, 1.0, 0.95], contrast: 1.18, shadow: [-0.012, 0, 0.016], highlight: [0.02, 0.008, -0.015], sat: 1.04, lift: 0.015, warmBoost: 0.15))),
        LookPreset(id: "fuji", name: "Fuji Film", detail: "Inspirado em película Fuji: verdes marcados, sombras esverdeadas, pele limpa.",
                   transform: make(LookParams(gain: [0.99, 1.01, 1.0], contrast: 1.1, shadow: [-0.01, 0.014, 0.008], highlight: [0.006, -0.002, -0.004], sat: 0.96, lift: 0.01))),
        LookPreset(id: "teal-orange", name: "Teal & Orange", detail: "Sombras azul-petróleo, altas luzes alaranjadas, pele preservada.",
                   transform: make(LookParams(contrast: 1.12, shadow: [-0.035, 0.008, 0.04], highlight: [0.035, 0.008, -0.04], sat: 1.04, warmBoost: 0.2))),
        LookPreset(id: "desaturado", name: "Desaturated Cinema", detail: "Cor contida e contraste firme, para drama e documentário.",
                   transform: make(LookParams(contrast: 1.12, shadow: [-0.006, 0, 0.01], sat: 0.58))),
        LookPreset(id: "warm-film", name: "Warm Film", detail: "Tom quente de fim de tarde, pretos levemente lavados.",
                   transform: make(LookParams(gain: [1.05, 1.01, 0.9], contrast: 1.05, sat: 0.95, lift: 0.035, top: 0.97))),
        LookPreset(id: "cold-thriller", name: "Cold Thriller", detail: "Frio e esverdeado, pouca saturação, sombras densas.",
                   transform: make(LookParams(gain: [0.95, 1.0, 1.04], contrast: 1.2, shadow: [-0.012, 0.016, 0.01], highlight: [-0.01, 0, 0.02], sat: 0.66))),
        LookPreset(id: "vintage", name: "Vintage Film", detail: "Película antiga: baixo contraste, pretos lavados, amarelado.",
                   transform: make(LookParams(gain: [1.03, 1.0, 0.86], contrast: 0.9, shadow: [0.015, 0, 0.01], sat: 0.74, lift: 0.07, top: 0.93))),
        LookPreset(id: "pb", name: "Preto e branco", detail: "Monocromático limpo, contraste natural.",
                   transform: make(LookParams(contrast: 1.08, sat: 0))),
        LookPreset(id: "noir", name: "Noir", detail: "Preto e branco duro, pretos profundos, de filme policial.",
                   transform: make(LookParams(contrast: 1.38, sat: 0, top: 0.98))),
        LookPreset(id: "sepia", name: "Sépia", detail: "Preto e branco envelhecido em tom marrom, de foto antiga.",
                   transform: make(LookParams(contrast: 1.02, sat: 0, lift: 0.05, top: 0.95, finalGain: [1.07, 0.95, 0.78]))),
        LookPreset(id: "anos70", name: "Anos 70", detail: "Retrô quente e desbotado, verdes puxando para o oliva.",
                   transform: make(LookParams(gain: [1.06, 1.0, 0.85], contrast: 0.92, shadow: [0.02, 0.012, -0.01], sat: 0.85, lift: 0.06, top: 0.95))),
        LookPreset(id: "polaroid", name: "Polaroid", detail: "Foto instantânea: sombras esverdeadas, luzes quentes, tudo um pouco lavado.",
                   transform: make(LookParams(contrast: 0.95, shadow: [-0.01, 0.02, 0.02], highlight: [0.03, 0.02, -0.02], sat: 0.9, lift: 0.05, top: 0.96))),
        LookPreset(id: "super8", name: "Super 8", detail: "Filme caseiro dos anos 60 e 70: quente, saturado e contrastado.",
                   transform: make(LookParams(gain: [1.05, 1.0, 0.88], contrast: 1.15, sat: 1.1, lift: 0.04, top: 0.96, warmBoost: 0.2))),
        LookPreset(id: "vhs", name: "VHS", detail: "Fita de vídeo: pouco contraste, cor exagerada, sombras arroxeadas.",
                   transform: make(LookParams(contrast: 0.88, shadow: [0.02, -0.01, 0.035], sat: 1.15, lift: 0.06, top: 0.92))),
        LookPreset(id: "bleach", name: "Bleach Bypass", detail: "Prata mantida no filme: pouca cor, muito contraste, de filme de guerra.",
                   transform: make(LookParams(contrast: 1.3, sat: 0.4))),
        LookPreset(id: "noite", name: "Noite americana", detail: "Transforma dia em noite: azul, escuro e sem saturação. Grave subexposto.",
                   transform: make(LookParams(gain: [0.75, 0.85, 1.1], contrast: 1.1, sat: 0.5, top: 0.75))),
        LookPreset(id: "golden", name: "Golden hour", detail: "Luz dourada de fim de tarde, pele quente.",
                   transform: make(LookParams(gain: [1.08, 1.02, 0.88], sat: 1.08, warmBoost: 0.15))),
        LookPreset(id: "cross", name: "Cross process", detail: "Revelação trocada: sombras azuladas, luzes amarelo-esverdeadas, cor forte.",
                   transform: make(LookParams(contrast: 1.2, shadow: [-0.02, 0, 0.05], highlight: [0.03, 0.05, -0.06], sat: 1.15))),
    ]

    static func build(_ f: ([Float]) -> [Float], size: Int = 33) -> LUTData {
        var data = [Float](repeating: 0, count: size * size * size * 4)
        var i = 0
        let n = Float(size - 1)
        for b in 0..<size {
            for g in 0..<size {
                for r in 0..<size {
                    let o = f([Float(r) / n, Float(g) / n, Float(b) / n])
                    data[i] = o[0]; data[i + 1] = o[1]; data[i + 2] = o[2]; data[i + 3] = 1
                    i += 4
                }
            }
        }
        return LUTData(size: size, data: data)
    }

    private static var cache: [String: LUTData] = [:]
    private static let cacheLock = NSLock()

    static func lut(for presetID: String) -> LUTData? {
        cacheLock.lock(); defer { cacheLock.unlock() }
        if let c = cache[presetID] { return c }
        guard let p = presets.first(where: { $0.id == presetID }), let t = p.transform else { return nil }
        let l = build(t)
        cache[presetID] = l
        return l
    }

    enum CubeError: LocalizedError {
        case oneD, noSize, short(Int, Int)
        var errorDescription: String? {
            switch self {
            case .oneD: return "Esta é uma LUT 1D. O app usa LUT 3D (LUT_3D_SIZE)."
            case .noSize: return "O arquivo não tem LUT_3D_SIZE válido."
            case .short(let got, let need): return "O arquivo tem \(got) entradas; eram esperadas \(need)."
            }
        }
    }

    // Leitor de .cube (padrão Adobe/Resolve).
    static func parseCube(_ text: String) throws -> (LUTData, String) {
        var size = 0
        var title = ""
        var dmin: [Float] = [0, 0, 0]
        var dmax: [Float] = [1, 1, 1]
        var values: [Float] = []
        values.reserveCapacity(36000 * 3)
        for raw in text.split(whereSeparator: { $0 == "\n" || $0 == "\r" }) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.isEmpty || line.hasPrefix("#") { continue }
            let parts = line.split(whereSeparator: { $0 == " " || $0 == "\t" })
            guard let first = parts.first else { continue }
            let key = first.uppercased()
            if key == "TITLE" { title = line.dropFirst(5).trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "\"", with: ""); continue }
            if key == "LUT_1D_SIZE" { throw CubeError.oneD }
            if key == "LUT_3D_SIZE" { size = parts.count > 1 ? Int(parts[1]) ?? 0 : 0; continue }
            if key == "DOMAIN_MIN" { dmin = parts.dropFirst().prefix(3).compactMap { Float($0) }; continue }
            if key == "DOMAIN_MAX" { dmax = parts.dropFirst().prefix(3).compactMap { Float($0) }; continue }
            if let f = first.first, f.isLetter { continue }
            if parts.count >= 3, let r = Float(parts[0]), let g = Float(parts[1]), let b = Float(parts[2]) {
                values.append(r); values.append(g); values.append(b)
            }
        }
        guard size >= 2, size <= 129 else { throw CubeError.noSize }
        if dmin.count != 3 { dmin = [0, 0, 0] }
        if dmax.count != 3 { dmax = [1, 1, 1] }
        let n = size * size * size
        guard values.count >= n * 3 else { throw CubeError.short(values.count / 3, n) }
        var data = [Float](repeating: 1, count: n * 4)
        for i in 0..<n {
            for k in 0..<3 {
                let range = dmax[k] - dmin[k]
                data[i * 4 + k] = (values[i * 3 + k] - dmin[k]) / (range == 0 ? 1 : range)
            }
        }
        return (LUTData(size: size, data: data), title)
    }
}

// LUTs importadas pelo usuário: ficam em Documentos/.luts como .cube.
struct LUTFile: Identifiable, Hashable {
    let id: String
    let name: String
    let url: URL
}

enum LUTStore {
    static var folder: URL {
        let u = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent(".luts", isDirectory: true)
        try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        return u
    }

    static func list() -> [LUTFile] {
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        return files.filter { $0.pathExtension.lowercased() == "cube" }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
            .map { LUTFile(id: "lut:" + $0.lastPathComponent, name: $0.deletingPathExtension().lastPathComponent, url: $0) }
    }

    static func importCube(from source: URL) throws -> LUTFile {
        let scoped = source.startAccessingSecurityScopedResource()
        defer { if scoped { source.stopAccessingSecurityScopedResource() } }
        let text = try String(contentsOf: source, encoding: .utf8)
        _ = try Looks.parseCube(text) // valida antes de guardar
        let dest = folder.appendingPathComponent(source.lastPathComponent)
        try? FileManager.default.removeItem(at: dest)
        try text.write(to: dest, atomically: true, encoding: .utf8)
        return LUTFile(id: "lut:" + dest.lastPathComponent, name: dest.deletingPathExtension().lastPathComponent, url: dest)
    }

    private static var cache: [String: LUTData] = [:]
    static func load(_ file: LUTFile) -> LUTData? {
        if let c = cache[file.id] { return c }
        guard let text = try? String(contentsOf: file.url, encoding: .utf8), let parsed = try? Looks.parseCube(text) else { return nil }
        cache[file.id] = parsed.0
        return parsed.0
    }
}

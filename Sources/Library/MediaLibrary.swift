import AVFoundation
import UIKit
import Photos
import CoreImage
import Combine

// Media Library: os vídeos ficam em Documentos/Clipes (aparecem no app Arquivos,
// em "No meu iPhone > Cinema Camera"). Os dados de cada clipe ficam em
// Documentos/.dados como JSON.

struct ClipMeta: Codable, Identifiable, Hashable {
    var id: String
    var name: String
    var fileName: String
    var createdAt: Date
    var duration: Double
    var width: Int
    var height: Int
    var fps: Int
    var codec: String
    var bitrate: Int
    var audio: String
    var lens: String
    var settings: String
    var look: String?
    var recovered: Bool
    var exported: Bool
    var dropped: Int
    var bytes: Int64
    var status: String // "gravando" | "pronto"
}

final class MediaLibrary: ObservableObject {
    @Published private(set) var clips: [ClipMeta] = []
    @Published var lastRecovered = 0

    let clipsFolder: URL
    private let metaFolder: URL
    private let thumbFolder: URL
    private let fm = FileManager.default

    init() {
        let docs = fm.urls(for: .documentDirectory, in: .userDomainMask)[0]
        clipsFolder = docs.appendingPathComponent("Clipes", isDirectory: true)
        metaFolder = docs.appendingPathComponent(".dados", isDirectory: true)
        thumbFolder = docs.appendingPathComponent(".miniaturas", isDirectory: true)
        for f in [clipsFolder, metaFolder, thumbFolder] { try? fm.createDirectory(at: f, withIntermediateDirectories: true) }
    }

    func url(for clip: ClipMeta) -> URL { clipsFolder.appendingPathComponent(clip.fileName) }
    private func metaURL(_ id: String) -> URL { metaFolder.appendingPathComponent(id + ".json") }

    private func write(_ c: ClipMeta) {
        let enc = JSONEncoder()
        enc.dateEncodingStrategy = .iso8601
        if let d = try? enc.encode(c) { try? d.write(to: metaURL(c.id), options: .atomic) }
    }

    // Lê tudo; clipes que ficaram "gravando" (app fechou no meio) viram recuperados.
    func load() {
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        let files = (try? fm.contentsOfDirectory(at: metaFolder, includingPropertiesForKeys: nil)) ?? []
        var list: [ClipMeta] = []
        var recovered = 0
        for f in files where f.pathExtension == "json" {
            guard let d = try? Data(contentsOf: f), var c = try? dec.decode(ClipMeta.self, from: d) else { continue }
            let file = url(for: c)
            guard fm.fileExists(atPath: file.path) else { try? fm.removeItem(at: f); continue }
            if c.status == "gravando" {
                c.status = "pronto"
                c.recovered = true
                c.bytes = fileSize(file)
                let asset = AVURLAsset(url: file)
                let dur = CMTimeGetSeconds(asset.duration)
                c.duration = dur.isFinite ? dur : 0
                write(c)
                recovered += 1
            }
            list.append(c)
        }
        clips = list.sorted { $0.createdAt > $1.createdAt }
        if recovered > 0 { lastRecovered = recovered }
    }

    func fileSize(_ url: URL) -> Int64 {
        (try? fm.attributesOfItem(atPath: url.path)[.size] as? NSNumber)?.int64Value ?? 0
    }

    func uniqueFileName(_ base: String, ext: String = "mov") -> String {
        var name = "\(base).\(ext)"
        var n = 2
        while fm.fileExists(atPath: clipsFolder.appendingPathComponent(name).path) {
            name = "\(base) (\(n)).\(ext)"
            n += 1
        }
        return name
    }

    func begin(name: String, fps: Int, codec: String, bitrate: Int, audio: String, lens: String, settings: String, look: String?) -> ClipMeta {
        let id = UUID().uuidString
        let clip = ClipMeta(id: id, name: name, fileName: uniqueFileName(sanitize(name)), createdAt: Date(), duration: 0, width: 0, height: 0,
                            fps: fps, codec: codec, bitrate: bitrate, audio: audio, lens: lens, settings: settings, look: look,
                            recovered: false, exported: false, dropped: 0, bytes: 0, status: "gravando")
        write(clip)
        return clip
    }

    func finish(_ clip: ClipMeta, result: RecordResult) -> ClipMeta {
        var c = clip
        c.status = "pronto"
        c.duration = result.duration
        c.width = result.width
        c.height = result.height
        c.dropped = result.dropped
        c.bytes = fileSize(url(for: c))
        if c.bytes == 0 {
            try? fm.removeItem(at: metaURL(c.id))
            try? fm.removeItem(at: url(for: c))
            return c
        }
        write(c)
        clips.insert(c, at: 0)
        return c
    }

    func add(_ clip: ClipMeta) {
        write(clip)
        clips.insert(clip, at: 0)
    }

    func rename(_ clip: ClipMeta, to newName: String) -> ClipMeta? {
        let clean = sanitize(newName)
        guard !clean.isEmpty else { return nil }
        var c = clip
        let ext = (clip.fileName as NSString).pathExtension
        let newFile = uniqueFileName(clean, ext: ext.isEmpty ? "mov" : ext)
        do {
            try fm.moveItem(at: url(for: clip), to: clipsFolder.appendingPathComponent(newFile))
        } catch { return nil }
        c.name = clean
        c.fileName = newFile
        write(c)
        if let i = clips.firstIndex(where: { $0.id == c.id }) { clips[i] = c }
        return c
    }

    func delete(_ clip: ClipMeta) {
        try? fm.removeItem(at: url(for: clip))
        try? fm.removeItem(at: metaURL(clip.id))
        try? fm.removeItem(at: thumbFolder.appendingPathComponent(clip.id + ".jpg"))
        clips.removeAll { $0.id == clip.id }
    }

    func sanitize(_ s: String) -> String {
        let bad = CharacterSet(charactersIn: "/\\:*?\"<>|")
        return s.components(separatedBy: bad).joined(separator: "-").trimmingCharacters(in: .whitespacesAndNewlines).prefix(80).description
    }

    func nextName(reel: String) -> String {
        var maxN = 0
        for c in clips {
            if let r = c.name.range(of: "_C", options: .backwards) {
                let digits = c.name[r.upperBound...].prefix { $0.isNumber }
                if let n = Int(digits) { maxN = max(maxN, n) }
            }
        }
        return "\(reel)_C\(String(format: "%03d", maxN + 1))"
    }

    func totalBytes() -> Int64 { clips.reduce(0) { $0 + $1.bytes } }

    // MARK: miniaturas

    func thumbnail(_ clip: ClipMeta) async -> UIImage? {
        let t = thumbFolder.appendingPathComponent(clip.id + ".jpg")
        if let img = UIImage(contentsOfFile: t.path) { return img }
        let gen = AVAssetImageGenerator(asset: AVURLAsset(url: url(for: clip)))
        gen.appliesPreferredTrackTransform = true
        gen.maximumSize = CGSize(width: 480, height: 480)
        let time = CMTime(seconds: min(0.5, max(0, clip.duration / 2)), preferredTimescale: 600)
        guard let cg = try? await gen.image(at: time).image else { return nil }
        let img = UIImage(cgImage: cg)
        if let d = img.jpegData(compressionQuality: 0.8) { try? d.write(to: t) }
        return img
    }

    // MARK: Fotos

    func saveToPhotos(_ clip: ClipMeta, completion: @escaping (String) -> Void) {
        let file = url(for: clip)
        PHPhotoLibrary.requestAuthorization(for: .addOnly) { status in
            guard status == .authorized || status == .limited else {
                DispatchQueue.main.async { completion("Sem permissão para salvar na Fotos. Libere em Ajustes do iPhone > Cinema Camera > Fotos.") }
                return
            }
            PHPhotoLibrary.shared().performChanges({
                PHAssetChangeRequest.creationRequestForAssetFromVideo(atFileURL: file)
            }) { ok, err in
                DispatchQueue.main.async { completion(ok ? "Salvo na Fotos." : "Não foi possível salvar: \(err?.localizedDescription ?? "erro")") }
            }
        }
    }

    // MARK: exportação com recorte e/ou look (gera um arquivo novo)

    func export(_ clip: ClipMeta, ratio: Double, look: LUTData?, lookName: String?, mix: Double, progress: @escaping (Double) -> Void, completion: @escaping (Result<ClipMeta, Error>) -> Void) {
        let asset = AVURLAsset(url: url(for: clip))
        guard let track = asset.tracks(withMediaType: .video).first else {
            completion(.failure(NSError(domain: "cc", code: 1, userInfo: [NSLocalizedDescriptionKey: "O clipe não tem vídeo."])))
            return
        }
        let natural = track.naturalSize
        let full = CGRect(origin: .zero, size: natural)
        let crop = ratio > 0 ? Guides.fit(full, ratio: ratio) : full
        let w = (Int(crop.width) / 2) * 2
        let h = (Int(crop.height) / 2) * 2
        let cropRect = CGRect(x: crop.minX.rounded(), y: crop.minY.rounded(), width: CGFloat(w), height: CGFloat(h))
        let cube = look.flatMap { Recorder.makeCube($0) }
        let filterLock = NSLock()

        let comp = AVMutableVideoComposition(asset: asset) { req in
            var img = req.sourceImage
            if let cube {
                filterLock.lock()
                cube.setValue(img, forKey: kCIInputImageKey)
                var graded = cube.outputImage ?? img
                filterLock.unlock()
                if mix < 0.999, let blend = CIFilter(name: "CIDissolveTransition") {
                    blend.setValue(img, forKey: kCIInputImageKey)
                    blend.setValue(graded, forKey: kCIInputTargetImageKey)
                    blend.setValue(mix, forKey: kCIInputTimeKey)
                    graded = blend.outputImage ?? graded
                }
                img = graded
            }
            img = img.cropped(to: cropRect).transformed(by: CGAffineTransform(translationX: -cropRect.minX, y: -cropRect.minY))
            req.finish(with: img, context: nil)
        }
        comp.renderSize = CGSize(width: w, height: h)

        let suffix = ratio > 0 ? String(format: "%.2f", ratio).replacingOccurrences(of: ".", with: ",") : "look"
        let name = "\(clip.name)_\(suffix)"
        let fileName = uniqueFileName(sanitize(name))
        let out = clipsFolder.appendingPathComponent(fileName)
        let preset = clip.codec.contains("264") ? AVAssetExportPresetHighestQuality : AVAssetExportPresetHEVCHighestQuality
        guard let session = AVAssetExportSession(asset: asset, presetName: preset) else {
            completion(.failure(NSError(domain: "cc", code: 2, userInfo: [NSLocalizedDescriptionKey: "Exportação indisponível."])))
            return
        }
        session.videoComposition = comp
        session.outputURL = out
        session.outputFileType = .mov
        let timer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { _ in progress(Double(session.progress)) }
        session.exportAsynchronously {
            DispatchQueue.main.async {
                timer.invalidate()
                if session.status == .completed {
                    var c = clip
                    c.id = UUID().uuidString
                    c.name = name
                    c.fileName = fileName
                    c.createdAt = Date()
                    c.width = w
                    c.height = h
                    c.exported = true
                    c.recovered = false
                    c.look = lookName ?? clip.look
                    c.bytes = self.fileSize(out)
                    self.add(c)
                    completion(.success(c))
                } else {
                    try? FileManager.default.removeItem(at: out)
                    completion(.failure(session.error ?? NSError(domain: "cc", code: 3, userInfo: [NSLocalizedDescriptionKey: "A exportação foi cancelada."])))
                }
            }
        }
    }
}

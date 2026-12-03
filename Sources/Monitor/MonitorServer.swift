import Foundation
import Network
import CoreImage
import CoreMedia
import ImageIO

// Monitor no PC: o iPhone vira um pequeno servidor na rede local.
// O navegador do PC abre http://IP-do-iPhone:8080 e recebe:
//   /        a página do monitor
//   /video   a imagem ao vivo (JPEG em sequência)
//   /audio   o som ao vivo (PCM 16 bits mono)
//   /status  os valores da câmera (JSON)
//   /record /pause   comandos de gravar e pausar

final class MonitorServer {
    private final class Client {
        let conn: NWConnection
        var busy = false
        init(_ c: NWConnection) { conn = c }
    }

    private var listener: NWListener?
    private let queue = DispatchQueue(label: "cinema.monitor", qos: .userInitiated)
    private var videoClients: [Client] = []
    private var audioClients: [Client] = []
    private var status = Data("{}".utf8)
    private let lock = NSLock()
    private(set) var port: UInt16 = 8080

    var onCommand: ((String) -> Void)?
    var onState: ((String?, Int) -> Void)? // (erro, número de PCs conectados)

    var wantsVideo: Bool { lock.lock(); defer { lock.unlock() }; return !videoClients.isEmpty }
    var wantsAudio: Bool { lock.lock(); defer { lock.unlock() }; return !audioClients.isEmpty }

    func start(port: UInt16 = 8080) {
        stop()
        self.port = port
        guard let p = NWEndpoint.Port(rawValue: port), let l = try? NWListener(using: .tcp, on: p) else {
            onState?("Não foi possível abrir a porta \(port).", 0)
            return
        }
        l.newConnectionHandler = { [weak self] c in self?.accept(c) }
        l.stateUpdateHandler = { [weak self] st in
            guard let self else { return }
            switch st {
            case .failed(let e):
                if port < 8090 { self.start(port: port + 1) } else { self.onState?("Rede: \(e.localizedDescription)", 0) }
            case .ready:
                self.onState?(nil, self.clientCount())
            default: break
            }
        }
        listener = l
        l.start(queue: queue)
    }

    func stop() {
        listener?.cancel()
        listener = nil
        lock.lock()
        for c in videoClients + audioClients { c.conn.cancel() }
        videoClients.removeAll()
        audioClients.removeAll()
        lock.unlock()
    }

    func setStatus(_ data: Data) {
        lock.lock(); status = data; lock.unlock()
    }

    private func clientCount() -> Int {
        lock.lock(); defer { lock.unlock() }
        return videoClients.count
    }

    // MARK: conexões

    private func accept(_ c: NWConnection) {
        c.start(queue: queue)
        c.receive(minimumIncompleteLength: 1, maximumLength: 16_384) { [weak self] data, _, _, _ in
            guard let self, let data, let req = String(data: data, encoding: .utf8) else { c.cancel(); return }
            let first = req.split(separator: "\r\n").first ?? ""
            let parts = first.split(separator: " ")
            let path = parts.count > 1 ? String(parts[1]).split(separator: "?").first.map(String.init) ?? "/" : "/"
            self.route(path, c)
        }
    }

    private func route(_ path: String, _ c: NWConnection) {
        switch path {
        case "/":
            reply(c, type: "text/html; charset=utf-8", body: Data(MonitorPage.html.utf8))
        case "/status":
            lock.lock(); let s = status; lock.unlock()
            reply(c, type: "application/json", body: s)
        case "/record", "/pause", "/stop":
            onCommand?(String(path.dropFirst()))
            reply(c, type: "application/json", body: Data("{\"ok\":true}".utf8))
        case "/video":
            let head = "HTTP/1.1 200 OK\r\nContent-Type: multipart/x-mixed-replace; boundary=quadro\r\nCache-Control: no-cache\r\nConnection: close\r\n\r\n"
            c.send(content: Data(head.utf8), completion: .contentProcessed { _ in })
            add(c, video: true)
        case "/audio":
            let head = "HTTP/1.1 200 OK\r\nContent-Type: application/octet-stream\r\nCache-Control: no-cache\r\nConnection: close\r\n\r\n"
            c.send(content: Data(head.utf8), completion: .contentProcessed { _ in })
            add(c, video: false)
        default:
            reply(c, status: "404 Not Found", type: "text/plain", body: Data("não encontrado".utf8))
        }
    }

    private func reply(_ c: NWConnection, status: String = "200 OK", type: String, body: Data) {
        var d = Data("HTTP/1.1 \(status)\r\nContent-Type: \(type)\r\nContent-Length: \(body.count)\r\nCache-Control: no-cache\r\nConnection: close\r\n\r\n".utf8)
        d.append(body)
        c.send(content: d, completion: .contentProcessed { _ in c.cancel() })
    }

    private func add(_ c: NWConnection, video: Bool) {
        let client = Client(c)
        lock.lock()
        if video { videoClients.append(client) } else { audioClients.append(client) }
        lock.unlock()
        c.stateUpdateHandler = { [weak self] st in
            switch st {
            case .failed, .cancelled: self?.remove(c)
            default: break
            }
        }
        onState?(nil, clientCount())
    }

    private func remove(_ c: NWConnection) {
        lock.lock()
        videoClients.removeAll { $0.conn === c }
        audioClients.removeAll { $0.conn === c }
        lock.unlock()
        onState?(nil, clientCount())
    }

    // MARK: envio

    func pushFrame(_ jpeg: Data) {
        var packet = Data("--quadro\r\nContent-Type: image/jpeg\r\nContent-Length: \(jpeg.count)\r\n\r\n".utf8)
        packet.append(jpeg)
        packet.append(Data("\r\n".utf8))
        send(packet, to: { $0.videoClients })
    }

    func pushAudio(_ pcm: Data) {
        send(pcm, to: { $0.audioClients }, dropWhenBusy: false)
    }

    private func send(_ data: Data, to pick: @escaping (MonitorServer) -> [Client], dropWhenBusy: Bool = true) {
        queue.async {
            self.lock.lock()
            let clients = pick(self)
            self.lock.unlock()
            for cl in clients {
                // se o PC ainda não recebeu o quadro anterior, pula este (evita atraso acumulado)
                if dropWhenBusy && cl.busy { continue }
                cl.busy = true
                cl.conn.send(content: data, completion: .contentProcessed { [weak self] err in
                    cl.busy = false
                    if err != nil { cl.conn.cancel(); self?.remove(cl.conn) }
                })
            }
        }
    }

    // MARK: endereço do iPhone na rede local

    static func localIPv4() -> String? {
        var addr: String?
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0, let first = ifaddr else { return nil }
        defer { freeifaddrs(ifaddr) }
        var ptr: UnsafeMutablePointer<ifaddrs>? = first
        while let p = ptr {
            let ifa = p.pointee
            if let sa = ifa.ifa_addr, sa.pointee.sa_family == UInt8(AF_INET) {
                let name = String(cString: ifa.ifa_name)
                if name == "en0" || (addr == nil && name.hasPrefix("en")) || (addr == nil && name.hasPrefix("bridge")) {
                    var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                    if getnameinfo(sa, socklen_t(sa.pointee.sa_len), &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST) == 0 {
                        let ip = String(cString: host)
                        if name == "en0" { return ip }
                        addr = ip
                    }
                }
            }
            ptr = ifa.ifa_next
        }
        return addr
    }
}

// Converte quadros da câmera em JPEG pequeno para o PC (fila própria, sem travar a gravação).
final class MonitorEncoder {
    private let queue = DispatchQueue(label: "cinema.monitor.jpeg", qos: .utility)
    private let context = CIContext(options: [.cacheIntermediates: false])
    private var busy = false
    private let lock = NSLock()

    func encode(_ pb: CVPixelBuffer, maxWidth: CGFloat = 960, done: @escaping (Data) -> Void) {
        lock.lock()
        if busy { lock.unlock(); return }
        busy = true
        lock.unlock()
        queue.async {
            defer { self.lock.lock(); self.busy = false; self.lock.unlock() }
            let img = CIImage(cvPixelBuffer: pb)
            let w = img.extent.width
            let scale = w > maxWidth ? maxWidth / w : 1
            let scaled = img.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
            let opts: [CIImageRepresentationOption: Any] = [CIImageRepresentationOption(rawValue: kCGImageDestinationLossyCompressionQuality as String): 0.6]
            if let cs = CGColorSpace(name: CGColorSpace.sRGB),
               let data = self.context.jpegRepresentation(of: scaled, colorSpace: cs, options: opts) {
                done(data)
            }
        }
    }
}

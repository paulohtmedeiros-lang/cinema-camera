import Foundation
import Darwin

// Registro de falhas: se o app fechar sozinho, o motivo fica salvo e aparece na
// próxima abertura (aviso na tela e em Ajustes > Diagnóstico).
//
// Na hora de uma falha só dá para usar funções simples do sistema (nada de criar
// textos em Swift): por isso o arquivo é aberto antes e a pilha é escrita direto nele.

enum CrashLog {
    static let folder: URL = {
        let u = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent(".dados", isDirectory: true)
        try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        return u
    }()
    static let signalURL = folder.appendingPathComponent("falha-sinal.txt")
    static let exceptionURL = folder.appendingPathComponent("falha-excecao.txt")
    static let logURL = folder.appendingPathComponent("registro.txt")
    static let previousLogURL = folder.appendingPathComponent("registro-anterior.txt")

    // texto da falha da sessão anterior (lido antes de preparar os arquivos novos)
    private(set) static var previous: String?

    static var signalFD: Int32 = -1
    static var frames = UnsafeMutablePointer<UnsafeMutableRawPointer?>.allocate(capacity: 128)
    static var header: [CChar] = Array("\n--- O app fechou (sinal) ---\n".utf8CString)

    static func install() {
        let fm = FileManager.default
        previous = readPrevious()

        try? fm.removeItem(at: previousLogURL)
        try? fm.moveItem(at: logURL, to: previousLogURL)
        try? fm.removeItem(at: exceptionURL)
        // mensagens de erro do Swift (ex.: "Index out of range") vão para o registro
        freopen(logURL.path, "a", stderr)
        setvbuf(stderr, nil, _IONBF, 0)

        // arquivo do sinal: aberto já, vazio; só recebe texto se houver falha
        _ = frames // prepara a memória antes de qualquer falha
        _ = header.count
        signalFD = open(signalURL.path, O_WRONLY | O_CREAT | O_TRUNC, 0o644)

        NSSetUncaughtExceptionHandler { e in
            let text = "Exceção: \(e.name.rawValue)\n\(e.reason ?? "")\n\n" + e.callStackSymbols.joined(separator: "\n")
            try? text.write(to: CrashLog.exceptionURL, atomically: false, encoding: .utf8)
        }
        for s in [SIGABRT, SIGILL, SIGSEGV, SIGFPE, SIGBUS, SIGTRAP] {
            signal(s) { sig in
                let fd = CrashLog.signalFD
                if fd >= 0 {
                    CrashLog.header.withUnsafeBufferPointer { b in _ = write(fd, b.baseAddress, b.count - 1) }
                    var code = sig
                    // número do sinal em texto simples (até 2 dígitos)
                    var digits: (CChar, CChar, CChar) = (CChar(48 + (code / 10) % 10), CChar(48 + code % 10), 10)
                    withUnsafePointer(to: &digits) { p in _ = write(fd, p, 3) }
                    let n = backtrace(CrashLog.frames, 128)
                    backtrace_symbols_fd(CrashLog.frames, n, fd)
                    fsync(fd)
                }
                signal(sig, SIG_DFL)
                raise(sig)
            }
        }
    }

    private static func readPrevious() -> String? {
        var parts: [String] = []
        if let e = try? String(contentsOf: exceptionURL, encoding: .utf8), !e.isEmpty { parts.append(e) }
        if let s = try? String(contentsOf: signalURL, encoding: .utf8), !s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { parts.append(s) }
        if let log = try? String(contentsOf: logURL, encoding: .utf8) {
            let tail = String(log.suffix(2500)).trimmingCharacters(in: .whitespacesAndNewlines)
            if !parts.isEmpty || tail.contains("Fatal error") || tail.contains("fatal error") {
                if !tail.isEmpty { parts.insert("Mensagens do sistema:\n" + tail, at: 0) }
            }
        }
        return parts.isEmpty ? nil : parts.joined(separator: "\n\n")
    }

    static func lastCrash() -> String? { previous }

    static func clear() {}
}

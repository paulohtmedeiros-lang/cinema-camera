import Foundation

// Registro de falhas: se o app fechar sozinho, o motivo fica salvo e aparece
// na próxima abertura (Ajustes > Diagnóstico), para poder ser corrigido.

enum CrashLog {
    static let folder: URL = {
        let u = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent(".dados", isDirectory: true)
        try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        return u
    }()
    static let crashURL = folder.appendingPathComponent("ultima-falha.txt")
    static let logURL = folder.appendingPathComponent("registro.txt")
    static let previousLogURL = folder.appendingPathComponent("registro-anterior.txt")
    static var crashPath = [CChar]()

    static func install() {
        let fm = FileManager.default
        try? fm.removeItem(at: previousLogURL)
        try? fm.moveItem(at: logURL, to: previousLogURL)
        // mensagens de erro do Swift (ex.: "Index out of range") vão para este arquivo
        freopen(logURL.path, "a", stderr)
        setvbuf(stderr, nil, _IONBF, 0)
        crashPath = Array(crashURL.path.utf8CString)

        NSSetUncaughtExceptionHandler { e in
            let text = "Exceção: \(e.name.rawValue)\n\(e.reason ?? "")\n\n" + e.callStackSymbols.joined(separator: "\n")
            try? text.write(to: CrashLog.crashURL, atomically: true, encoding: .utf8)
        }
        for s in [SIGABRT, SIGILL, SIGSEGV, SIGFPE, SIGBUS, SIGTRAP] {
            signal(s) { sig in
                let text = "Sinal \(sig)\n\n" + Thread.callStackSymbols.joined(separator: "\n")
                try? text.write(to: CrashLog.crashURL, atomically: false, encoding: .utf8)
                signal(sig, SIG_DFL)
                raise(sig)
            }
        }
    }

    // Texto da última falha (com o fim do registro de erros), ou nil se não houve.
    static func lastCrash() -> String? {
        guard let crash = try? String(contentsOf: crashURL, encoding: .utf8) else { return nil }
        var text = crash
        if let log = try? String(contentsOf: previousLogURL, encoding: .utf8), !log.isEmpty {
            text = "Mensagens antes de fechar:\n" + String(log.suffix(3000)) + "\n\n" + text
        }
        return text
    }

    static func clear() {
        try? FileManager.default.removeItem(at: crashURL)
    }
}

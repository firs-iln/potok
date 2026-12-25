import Foundation

enum Runtime {
    static func worker(_ name: String) -> Process? {
        guard let script = Bundle.main.url(forResource:name, withExtension:"py"),
              let root = Bundle.main.resourceURL else { return nil }
        let bin = root.appendingPathComponent("runtime/bin",isDirectory:true)
        let python = bin.appendingPathComponent("python3.12")
        guard FileManager.default.isExecutableFile(atPath:python.path) else { return nil }
        let process = Process()
        process.executableURL = python
        process.arguments = ["-I","-B","-u",script.path]
        var env = ProcessInfo.processInfo.environment
        env["PATH"] = bin.path + ":/usr/bin:/bin:/usr/sbin:/sbin"
        env["LANG"] = "en_US.UTF-8"
        env["DENO_NO_UPDATE_CHECK"] = "1"
        env["YTDLP_NO_PLUGINS"] = "1"
        env["OPENBLAS_NUM_THREADS"] = "1"
        process.environment = env
        process.standardError = FileHandle.nullDevice
        process.currentDirectoryURL = FileManager.default.temporaryDirectory
        return process
    }

    static let damaged = "Не удалось запустить встроенные компоненты. Заново скопируйте «Поток» из полного архива."
}

enum Setup {
    case checking, fetching, ready, unavailable, broken
    var busy:Bool { self == .checking || self == .fetching }
    var failed:Bool { self == .broken || self == .unavailable }
}

struct LoginPrompt: Identifiable {
    let id = UUID()
    let audio:Bool?
    let reason:String
    init(audio:Bool? = nil, reason:String = "") {
        self.audio = audio
        self.reason = reason
    }
}

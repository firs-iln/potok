import AppKit
import SwiftUI
import Darwin

struct FormatRow: Decodable {
    let id, kind, ext, details, size, rate: String
    let chosen: Bool
}

struct Preview: Decodable {
    let title, subtitle, ext, size, rate, ids, audio, video: String
    let splitAvailable: Bool
    let extraSize: String
    let notes: [String]
    let formats: [FormatRow]
}

private struct Event: Decodable {
    let event: String
    let preview: Preview?
    let message, path, warning: String?
    let stems, versions: [String]?
    let kind:String?
    let value: Double?
}

enum Phase { case home, reading, review, saving, done }

@MainActor
final class Session: ObservableObject {
    @Published var link = "" {
        didSet {
            if oldValue != link { browser = ""; error = "" }
        }
    }
    @Published var login:LoginPrompt?
    @Published var showComponents = false
    @Published private(set) var setup:Setup = .checking
    @Published private(set) var componentMessage = ""
    @Published private(set) var installProgress = 0.0
    @Published private(set) var versions:[String] = []
    private var installer:Process?
    private var installID = UUID()
    private var started = false
    @Published private(set) var phase: Phase = .home
    @Published private(set) var audioOnly = false
    @Published private(set) var error = ""
    @Published private(set) var preview: Preview?
    @Published private(set) var message = ""
    @Published private(set) var fraction: Double?
    @Published private(set) var saved: URL?
    @Published private(set) var stems: [URL] = []
    @Published private(set) var warning = ""
    private var originalDetail = ""
    @AppStorage("Potok.splitVocals") var splitVocals = false
    var willSeparate: Bool { audioOnly && splitVocals }
    var canConfirm:Bool { !willSeparate || setup == .ready }
    var separating: Bool { phase == .saving && saved != nil }
    @AppStorage("Potok.destination") var folder = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask)[0].path
    // This preference is a suggestion, never a grant of access.
    @AppStorage("Potok.browser") var preferredBrowser = ""
    @Published private(set) var browser = ""
    private var child: Process?
    private var input: FileHandle?
    private var generation = UUID()

    var folderURL: URL { URL(fileURLWithPath: folder, isDirectory: true) }

    func chooseFolder() {
        let picker = NSOpenPanel()
        picker.canChooseFiles = false
        picker.canChooseDirectories = true
        picker.allowsMultipleSelection = false
        picker.canCreateDirectories = true
        picker.directoryURL = folderURL
        picker.prompt = "Выбрать"
        if picker.runModal() == .OK, let url = picker.url { folder = url.path }
    }

    private func normalizedLink() -> String? {
        var s = link.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.hasPrefix("["), s.hasSuffix(")"), let bracket = s.range(of: "](") {
            s = String(s[bracket.upperBound...].dropLast())
        }
        guard !s.contains(where: { $0.isWhitespace }),
              let u = URLComponents(string: s), let scheme = u.scheme?.lowercased(),
              ["http", "https"].contains(scheme), u.host?.isEmpty == false,
              u.user == nil, u.password == nil else { return nil }
        return s
    }

    var loginOrigin:URL? {
        guard let link = normalizedLink(), var origin = URLComponents(string:link),
              origin.scheme?.lowercased() == "https", let host = origin.host?.lowercased(),
              !host.contains("%"), !host.contains("\\"), !link.contains("\\"),
              origin.port.map({ (1...65535).contains($0) }) ?? true else { return nil }
        origin.path = "/"
        origin.query = nil
        origin.fragment = nil
        if ["youtu.be","www.youtu.be","youtube.com","m.youtube.com","music.youtube.com"].contains(host) {
            origin.host = "www.youtube.com"
        }
        return origin.url
    }

    func useBrowser(_ name:String) {
        guard let prompt = login, !name.isEmpty, let address = normalizedLink(), loginOrigin != nil else { return }
        link = address
        preferredBrowser = name
        browser = name
        error = ""
        login = nil
        if let mode = prompt.audio { inspect(audio:mode) }
    }

    func forgetBrowser() { browser = ""; login = nil }

    func start() {
        guard !started else { return }
        started = true
        prepare()
    }

    func prepare() {
        guard installer == nil else { return }
        setup = .checking
        componentMessage = ""
        installProgress = 0
        versions = []
        guard let process = Runtime.worker("components") else { setupFailed(); return }
        let reader = Pipe()
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = reader
        do { try process.run() } catch { setupFailed(); return }
        installer = process
        installID = UUID()
        let token = installID
        readEvents(reader) { [weak self] event in
            guard let self, self.installID == token else { return }
            guard let event else {
                self.installer = nil
                if self.setup.busy { self.setupFailed() }
                return
            }
            switch event.event {
            case "core": self.versions = event.versions ?? []
            case "fetching":
                self.setup = .fetching
                self.installProgress = event.value ?? 0
            case "ready", "unavailable", "broken":
                self.setup = event.event == "ready" ? .ready : event.event == "broken" ? .broken : .unavailable
                self.componentMessage = event.message ?? ""
            default: break
            }
        }
    }

    private func setupFailed() {
        setup = versions.isEmpty ? .broken : .unavailable
        componentMessage = Runtime.damaged
    }

    func shutdown() {
        stop()
        installID = UUID()
        if let installer, installer.isRunning { installer.terminate() }
        installer = nil
        started = false
    }

    func inspect(audio: Bool) {
        guard phase == .home else { return }
        guard let address = normalizedLink() else {
            error = "Вставьте одну ссылку, начинающуюся с https:// или http://."
            return
        }
        guard setup != .broken, let process = Runtime.worker("engine") else {
            setupFailed()
            showComponents = true
            return
        }
        generation = UUID()
        let token = generation
        link = address
        audioOnly = audio
        error = ""
        preview = nil
        fraction = nil
        saved = nil
        stems = []
        warning = ""
        originalDetail = ""
        phase = .reading

        let writer = Pipe(), reader = Pipe()
        process.standardInput = writer
        process.standardOutput = reader
        process.standardError = FileHandle.nullDevice
        child = process
        input = writer.fileHandleForWriting
        do {
            try process.run()
        } catch {
            fail(Runtime.damaged)
            return
        }

        readEvents(reader) { [weak self] event in
            if let event { self?.receive(event,token:token) }
            else { self?.ended(token:token) }
        }
        write(["url":address, "mode":audio ? "audio" : "video", "browser":browser])
    }

    // One background reader per process. Nil is EOF, ordered after the last complete line.
    private func readEvents(_ pipe:Pipe, _ handler:@escaping @MainActor (Event?) -> Void) {
        let stream = pipe.fileHandleForReading
        DispatchQueue.global(qos:.userInitiated).async {
            var buffer = Data()
            while true {
                let chunk = stream.availableData
                if chunk.isEmpty { break }
                buffer.append(chunk)
                while let last = buffer.firstIndex(of:10) {
                    let line = Data(buffer[..<last])
                    buffer.removeSubrange(...last)
                    if let response = try? JSONDecoder().decode(Event.self,from:line) {
                        DispatchQueue.main.async { handler(response) }
                    }
                }
            }
            DispatchQueue.main.async { handler(nil) }
        }
    }

    private func write(_ data: [String:Any]) {
        do {
            guard let input else { throw CocoaError(.fileNoSuchFile) }
            var bytes = try JSONSerialization.data(withJSONObject: data)
            bytes.append(10)
            try input.write(contentsOf: bytes)
        } catch {
            fail("Соединение с загрузчиком прервалось. Проверьте ссылку повторно.")
        }
    }

    func confirm() {
        guard phase == .review, preview != nil, canConfirm else { return }
        phase = .saving
        fraction = nil
        message = "Начинаем загрузку"
        write(["confirm":true, "folder":folder, "split":willSeparate])
    }

    private func receive(_ e: Event, token: UUID) {
        guard generation == token else { return }
        switch e.event {
        case "preview":
            guard phase == .reading, let item = e.preview else { return }
            preview = item
            phase = .review
        case "progress":
            guard phase == .saving else { return }
            fraction = e.value
            message = e.message ?? "Загрузка"
        case "original":
            guard phase == .saving, let path = e.path else { return }
            saved = URL(fileURLWithPath:path)
            originalDetail = e.message ?? ""
            fraction = nil
            message = "Подготавливаем модель Inst HQ 3"
        case "done":
            guard let path = e.path else { return }
            saved = URL(fileURLWithPath: path)
            stems = (e.stems ?? []).map { URL(fileURLWithPath:$0) }
            warning = e.warning ?? ""
            message = e.message ?? ""
            phase = .done
        case "error":
            if (e.kind == "login" || e.kind == "browser"), !separating, loginOrigin != nil {
                let reason = e.kind == "browser"
                    ? "Сеанс недоступен. Проверьте разрешения macOS или выберите другой браузер."
                    : browser.isEmpty ? "Сайт просит подтвердить вход или доступ к записи."
                    : "Сайт снова запросил вход. Проверьте доступ к записи в выбранном браузере и активный профиль."
                stop()
                login = LoginPrompt(audio:audioOnly, reason:reason)
            } else {
                fail(e.message ?? "Не удалось получить запись.")
            }
        default: break
        }
    }

    private func ended(token: UUID) {
        guard generation == token else { return }
        child = nil
        input = nil
        if separating {
            endWithOriginal("Разделение прервалось. Оригинал доступен в Finder.")
        } else if phase != .done && phase != .home {
            fail("Загрузчик завершился без ответа. Откройте «Поток → Компоненты» и повторите проверку.")
        }
    }

    private func fail(_ reason: String) {
        if separating {
            endWithOriginal(reason)
            return
        }
        stop()
        error = reason
    }

    func cancel() {
        if separating {
            endWithOriginal("Разделение остановлено.")
        } else {
            stop()
        }
    }

    private func endWithOriginal(_ reason: String) {
        stop()
        warning = reason
        message = originalDetail
        phase = .done
    }

    func stop(clear: Bool = false) {
        generation = UUID()
        try? input?.close()
        input = nil
        if let process = child, process.isRunning, phase != .done {
            let pid = process.processIdentifier
            if pid > 1, getpgid(pid) == pid {
                Darwin.kill(-pid, SIGTERM)
            } else {
                process.terminate()
            }
        }
        child = nil
        browser = ""
        phase = .home
        preview = nil
        error = ""
        login = nil
        if clear { link = "" }
    }
}

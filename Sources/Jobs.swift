import Foundation
import Darwin

// Keep every process and its input together. The inspector can hand a live
// session to a download without resolving a second set of formats.
@MainActor
final class Worker {
    private let process: Process
    private let input: FileHandle
    var receive: ((Event?) -> Void)?

    init?(separating: Bool = false) {
        guard let process = Runtime.worker("engine") else { return nil }
        let writer = Pipe(), reader = Pipe()
        self.process = process
        input = writer.fileHandleForWriting
        process.standardInput = writer
        process.standardOutput = reader
        if separating {
            let system = ProcessInfo.processInfo
            let limited = system.isLowPowerModeEnabled || system.physicalMemory <= 8 * 1024 * 1024 * 1024
                || system.thermalState == .serious || system.thermalState == .critical
            let threads = Self.threadLimit(cores:system.activeProcessorCount, limited:limited)
            process.qualityOfService = .utility
            process.environment?["POTOK_UVR_THREADS"] = String(threads)
            process.environment?["VECLIB_MAXIMUM_THREADS"] = "1"
            process.environment?["OMP_NUM_THREADS"] = "1"
        }
        do { try process.run() } catch { return nil }
        readEvents(reader, process:process) { [weak self] event in self?.receive?(event) }
    }

    static func threadLimit(cores:Int, limited:Bool) -> Int {
        max(1, min(cores / 2, limited ? 2 : 4))
    }

    func send(_ data: [String:Any]) -> Bool {
        do {
            var bytes = try JSONSerialization.data(withJSONObject:data)
            bytes.append(10)
            try input.write(contentsOf:bytes)
            return true
        } catch { return false }
    }

    func stop() {
        try? input.close()
        guard process.isRunning else { return }
        let pid = process.processIdentifier
        if pid > 1, getpgid(pid) == pid {
            Darwin.kill(-pid, SIGTERM)
        } else {
            process.terminate()
        }
    }
}

struct Source {
    let url, browser: String
    let audio: Bool
    var request: [String:Any] { ["url":url, "mode":audio ? "audio" : "video", "browser":browser] }
}

// A long queue holds neither yt-dlp interpreters nor expiring stream URLs.
// Recheck the confirmed selection when a download slot becomes available.
struct Selection: Equatable {
    let title, ext, size, rate, ids, audio, video: String
    let sourceID: String?
    let seconds: Double?

    init(_ p: Preview) {
        title = p.title
        ext = p.ext
        size = p.size
        rate = p.rate
        ids = p.ids
        audio = p.audio
        video = p.video
        sourceID = p.sourceID
        seconds = p.seconds
    }
}

@MainActor
final class Job: ObservableObject, Identifiable {
    enum Stage {
        case queued, downloading, waitingUVR, separating, cancelling, complete, cancelled, failed
        var active: Bool {
            switch self {
            case .complete, .failed, .cancelled: return false
            default: return true
            }
        }
    }

    let id = UUID()
    let selection: Selection
    let folder: String
    let split, audio: Bool
    @Published fileprivate(set) var stage: Stage = .queued
    @Published fileprivate(set) var fraction: Double?
    @Published fileprivate(set) var message = ""
    @Published fileprivate(set) var saved: URL?
    @Published fileprivate(set) var stems: [URL] = []
    @Published fileprivate(set) var detail = ""
    @Published fileprivate(set) var warning = ""
    fileprivate var source: Source?
    fileprivate var worker: Worker?
    fileprivate var completed = false
    fileprivate var identity = ""

    fileprivate init(_ source:Source, preview:Preview, folder:String, split:Bool) {
        self.source = source
        selection = Selection(preview)
        self.folder = folder
        self.split = split
        audio = source.audio
    }

    fileprivate var decision: [String:Any] { ["confirm":true, "folder":folder, "split":split] }
    var files: [URL] { saved.map { [$0] + stems } ?? [] }
}

@MainActor
final class JobQueue: ObservableObject {
    static let downloadLimit = 2
    @Published private(set) var jobs: [Job] = []
    @Published private(set) var activeCount = 0
    // Slots are released only after EOF and process exit, including on cancel.
    @Published private var downloads = Set<UUID>()
    private var waitingUVR: [Job] = []
    private var separating: Job?

    var full: Bool { downloads.count >= Self.downloadLimit }

    func enqueue(_ source:Source, preview:Preview, folder:String, split:Bool, inspector:Worker) {
        let job = Job(source, preview:preview, folder:folder, split:split)
        jobs.append(job)
        activeCount += 1
        if full {
            inspector.receive = nil
            inspector.stop()
        } else {
            startDownload(job, inspector:inspector)
        }
    }

    func clearFinished() { jobs.removeAll { !$0.stage.active } }

    func cancel(_ job:Job) {
        guard job.stage.active, job.stage != .cancelling, !job.completed else { return }
        if let worker = job.worker {
            job.stage = .cancelling
            worker.stop()
        } else {
            waitingUVR.removeAll { $0 === job }
            finish(job, .cancelled)
        }
    }

    func retryUVR(_ job:Job) {
        guard jobs.contains(where:{ $0 === job }), !job.stage.active,
              job.split, job.saved != nil, job.stems.isEmpty else { return }
        job.completed = false
        job.warning = ""
        job.stage = .waitingUVR
        activeCount += 1
        waitingUVR.append(job)
        schedule()
    }

    func shutdown() {
        for job in jobs where job.worker == nil { cancel(job) }
        for job in jobs where job.worker != nil { cancel(job) }
    }

    private func schedule() {
        while !full, let next = jobs.first(where:{ $0.stage == .queued }) {
            startDownload(next, inspector:nil)
        }
        while separating == nil, !waitingUVR.isEmpty {
            let job = waitingUVR.removeFirst()
            guard let saved = job.saved, let worker = Worker(separating:true) else {
                failToStart(job)
                continue
            }
            separating = job
            job.stage = .separating
            job.message = "UVR · Подготавливаем модель"
            attach(worker, to:job)
            send(["operation":"separate", "path":saved.path, "identity":job.identity,
                  "seconds":job.selection.seconds ?? 0], to:job)
        }
    }

    private func startDownload(_ job:Job, inspector:Worker?) {
        guard let source = job.source, let worker = inspector ?? Worker() else {
            failToStart(job)
            return
        }
        job.source = nil
        downloads.insert(job.id)
        job.stage = .downloading
        job.message = inspector == nil ? "Проверяем формат заново" : "Начинаем загрузку"
        attach(worker, to:job)
        send(inspector == nil ? source.request : job.decision, to:job)
    }

    private func attach(_ worker:Worker, to job:Job) {
        job.worker = worker
        worker.receive = { [weak self, weak job] event in
            guard let self, let job else { return }
            if let event { self.receive(event, for:job) }
            else { self.ended(job) }
        }
    }

    private func send(_ request:[String:Any], to job:Job) {
        if job.worker?.send(request) != true {
            job.warning = "Связь с обработчиком прервалась."
            job.worker?.stop()
        }
    }

    private func receive(_ e:Event, for job:Job) {
        switch e.event {
        case "preview":
            guard job.stage == .downloading else { return }
            guard let preview = e.preview, Selection(preview) == job.selection else {
                job.warning = "Источник или формат изменился. Проверьте ссылку и подтвердите качество заново."
                job.worker?.stop()
                return
            }
            job.message = "Начинаем загрузку"
            send(job.decision, to:job)
        case "progress":
            guard job.stage != .cancelling else { return }
            job.fraction = e.value
            job.message = e.message ?? "Загрузка"
        case "original", "done":
            guard let path = e.path else { return }
            job.saved = URL(fileURLWithPath:path)
            job.fraction = nil
            if let detail = e.message { job.detail = detail }
            if let identity = e.identity { job.identity = identity }
            if e.event == "done" {
                job.stems = (e.stems ?? []).map { URL(fileURLWithPath:$0) }
                job.warning = e.warning ?? ""
                job.completed = true
            }
        case "error":
            job.warning = e.message ?? "Не удалось выполнить задачу."
        default: break
        }
    }

    private func ended(_ job:Job) {
        job.worker = nil
        let wasDownload = downloads.remove(job.id) != nil
        if separating === job { separating = nil }
        if job.completed && job.warning.isEmpty {
            finish(job, .complete)
        } else if job.stage == .cancelling {
            finish(job, .cancelled)
        } else if wasDownload, job.split, job.saved != nil, job.warning.isEmpty {
            job.stage = .waitingUVR
            waitingUVR.append(job)
        } else {
            if job.warning.isEmpty { job.warning = "Обработчик завершился без ответа." }
            finish(job, .failed)
        }
        schedule()
    }

    private func failToStart(_ job:Job) {
        job.warning = Runtime.damaged
        finish(job, .failed)
    }

    private func finish(_ job:Job, _ stage:Job.Stage) {
        job.source = nil
        job.fraction = nil
        job.stage = stage
        activeCount -= 1
    }
}

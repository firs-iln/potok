// Run from test.sh, linked against the real session with isolated, offline worker scripts.
import Foundation

@main
struct SessionTests {
    @MainActor static func wait(_ condition: () -> Bool) async throws {
        for _ in 0..<250 {
            if condition() { return }
            try await Task.sleep(nanoseconds:20_000_000)
        }
        fatalError("Timed out waiting for a worker event")
    }

    @MainActor static func main() async throws {
        let session = Session()
        let updates = Updates()
        var restarts = 0
        precondition(!updates.waitIfBusy(session) { restarts += 1 })
        session.showComponents = true
        precondition(!session.canRestartForUpdate)
        session.showComponents = false
        session.preferredBrowser = "firefox"
        session.splitVocals = false
        precondition(session.browser.isEmpty)
        for link in ["", "http://example.test/a", "file:///etc/hosts", "https://a:b@example.test/", "https://example.test\\@other.test/"] {
            session.link = link
            precondition(session.loginOrigin == nil)
        }
        session.link = "[recording](https://youtu.be/id?param=1#fragment)"
        precondition(session.loginOrigin?.absoluteString == "https://www.youtube.com/")
        session.link = "https://example.test/recording?token=sample#unused"
        precondition(session.loginOrigin?.absoluteString == "https://example.test/")
        session.start()
        try await wait { session.setup == .unavailable }
        precondition(session.versions.count == 3)
        for audio in [true,false] {
            session.inspect(audio:audio)
            precondition(!session.canRestartForUpdate)
            precondition(updates.waitIfBusy(session) { restarts += 1 })
            try await wait { session.login != nil }
            precondition(!session.canRestartForUpdate)
            precondition(session.phase == .home && session.login?.audio == audio && session.browser.isEmpty)
            session.useBrowser("safari")
            try await wait { session.login != nil }
            precondition(session.login?.audio == audio && session.login!.reason.contains("macOS"))
            session.useBrowser("chrome")
            try await wait { session.phase == .review }
            precondition(!session.canRestartForUpdate && restarts == (audio ? 0 : 1))
            precondition(session.login == nil && session.audioOnly == audio)
            precondition(session.preview?.title == (audio ? "audio" : "video"))
            session.splitVocals = true
            precondition(session.canConfirm == !audio)
            if audio {
                session.confirm()
                precondition(session.phase == .review)
            }
            session.splitVocals = false
            precondition(session.canConfirm)
            session.stop()
            try await wait { restarts == (audio ? 1 : 2) }
            precondition(session.canRestartForUpdate)
            precondition(session.browser.isEmpty && session.preferredBrowser == "chrome")
        }
        session.login = LoginPrompt()
        session.useBrowser("chrome")
        precondition(session.browser == "chrome" && session.phase == .home)
        session.link += "new"
        precondition(session.browser.isEmpty)
        session.shutdown()
        precondition(restarts == 2)
        print("OK · update relaunch deferred until the session is idle")
        print("OK · browser grant, retry, modes, cancellation and offline UVR")
        try await checkQueue(session, updates)
        session.shutdown()
        print("OK · two downloads, cold queue, selection, cancellation, serial UVR, deferred update")
    }

    @MainActor static func checkQueue(_ session:Session, _ updates:Updates) async throws {
        precondition(Worker.threadLimit(cores:1, limited:false) == 1)
        precondition(Worker.threadLimit(cores:6, limited:false) == 3)
        precondition(Worker.threadLimit(cores:16, limited:false) == 4)
        precondition(Worker.threadLimit(cores:8, limited:true) == 2)
        let root = Bundle.main.resourceURL!
        func release(_ name:String) throws { try Data().write(to:root.appendingPathComponent(name)) }
        try release("ready")
        session.start()
        try await wait { session.setup == .ready }
        let queue = session.queue
        @MainActor func add(_ name:String, audio:Bool = true) async throws -> Job {
            session.folder = root.path
            session.splitVocals = audio
            session.link = "https://example.test/" + name
            if name == "job3" {
                session.login = LoginPrompt()
                session.useBrowser("chrome")
            }
            session.inspect(audio:audio)
            try await wait { session.phase == .review }
            session.confirm()
            precondition(session.phase == .home && session.link.isEmpty && session.browser.isEmpty)
            return queue.jobs.last!
        }
        let first = try await add("job1")
        let second = try await add("job2")
        try await wait { first.fraction == 0.5 && second.fraction == 0.5 }
        var restarts = 0
        precondition(updates.waitIfBusy(session) { restarts += 1 })
        let third = try await add("job3")
        let fourth = try await add("job4", audio:false)
        let cancelled = try await add("job5")
        let changed = try await add("job6")
        let failed = try await add("jobError",audio:false)
        precondition(queue.activeCount == 7 && queue.full)
        precondition(queue.jobs.dropFirst(2).allSatisfy { $0.stage == .queued })
        session.folder = "/"
        session.splitVocals = false
        queue.cancel(cancelled)
        queue.cancel(cancelled)
        precondition(queue.activeCount == 6 && cancelled.stage == .cancelled)
        try release("job6-changed")
        try release("job2")
        try await wait { second.stage == .separating && second.fraction == 0.25 && third.fraction == 0.5 }
        precondition(first.stage == .downloading && fourth.stage == .queued)
        try release("job1")
        try await wait { first.stage == .waitingUVR && fourth.fraction == 0.5 }
        try release("job3")
        try await wait { third.stage == .waitingUVR && changed.stage == .failed && failed.fraction == 0.5 }
        precondition(changed.warning.contains("изменился") && changed.saved == nil)
        queue.cancel(fourth)
        try release("jobError")
        try await wait { failed.stage == .failed && fourth.stage == .cancelled }
        precondition(failed.warning == "Simulated failure" && second.stage == .separating)
        queue.clearFinished()
        precondition(queue.jobs.count == 3 && queue.activeCount == 3 && restarts == 0)
        queue.cancel(second)
        try await wait { second.stage == .cancelled && first.fraction == 0.25 }
        precondition(second.saved != nil && second.stems.isEmpty && third.stage == .waitingUVR)
        queue.cancel(third)
        precondition(third.saved != nil && third.stage == .cancelled && !session.canRestartForUpdate)
        try release("job1-uvr")
        try await wait { first.stage == .complete && restarts == 1 }
        precondition(first.files.count == 3 && first.detail == "Result")
        precondition(queue.activeCount == 0 && session.canRestartForUpdate)
        queue.retryUVR(second)
        queue.retryUVR(second)
        precondition(queue.activeCount == 1 && !session.canRestartForUpdate)
        try release("job2-uvr")
        try await wait { second.stage == .complete }
        precondition(second.stems.count == 2 && queue.activeCount == 0)
        queue.clearFinished()
        precondition(queue.jobs.isEmpty)
    }
}

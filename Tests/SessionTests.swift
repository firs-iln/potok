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
    }
}

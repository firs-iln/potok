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
            try await wait { session.login != nil }
            precondition(session.phase == .home && session.login?.audio == audio && session.browser.isEmpty)
            session.useBrowser("safari")
            try await wait { session.login != nil }
            precondition(session.login?.audio == audio && session.login!.reason.contains("macOS"))
            session.useBrowser("chrome")
            try await wait { session.phase == .review }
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
            precondition(session.browser.isEmpty && session.preferredBrowser == "chrome")
        }
        session.login = LoginPrompt()
        session.useBrowser("chrome")
        precondition(session.browser == "chrome" && session.phase == .home)
        session.link += "new"
        precondition(session.browser.isEmpty)
        session.shutdown()
        print("OK · browser grant, retry, modes, cancellation and offline UVR")
    }
}

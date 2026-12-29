import SwiftUI
import AppKit

@main
struct Potok: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var delegate
    @Environment(\.openWindow) private var openWindow
    @StateObject private var session = Session()
    @StateObject private var updates = Updates()
    @AppStorage("Potok.panel") private var style = PanelStyle.player
    var body: some Scene {
        Window("Поток", id: "main") {
            MainView(model: session)
                .onAppear {
                    delegate.session = session
                    delegate.reopen = { [openWindow] in openWindow(id:"main") }
                    updates.start(session)
                }
        }
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentSize)
        .commands {
            CommandGroup(replacing: .newItem) {}
            CommandGroup(after: .appInfo) {
                UpdateMenu(updates: updates, session: session)
                Divider()
                Button("Компоненты…") { session.showComponents = true }.keyboardShortcut(",", modifiers:.command)
            }
            CommandMenu("Оформление") {
                ForEach(PanelStyle.allCases,id:\.self) { choice in
                    Button {
                        style = choice
                    } label: {
                        if style == choice {
                            Label(choice.name,systemImage:"checkmark")
                        } else {
                            Text(choice.name)
                        }
                    }
                    .keyboardShortcut(KeyEquivalent(Character(String(choice.rawValue))), modifiers:.command)
                }
            }
        }
    }
}
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    weak var session: Session?
    var reopen: (() -> Void)?

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard let session, session.queue.activeCount > 0 else { return .terminateNow }
        let alert = NSAlert()
        alert.messageText = "Остановить очередь и выйти?"
        alert.informativeText = "Сохранённые файлы останутся на диске. Незавершённые задачи придётся добавить заново."
        alert.addButton(withTitle:"Продолжить работу")
        alert.addButton(withTitle:"Остановить и выйти")
        guard alert.runModal() == .alertSecondButtonReturn else {
            reopen?()
            return .terminateCancel
        }
        return .terminateNow
    }

    func applicationWillTerminate(_ notification: Notification) { session?.shutdown() }

    func applicationDidFinishLaunching(_ notification: Notification) {
        signal(SIGPIPE, SIG_IGN)
        NSApp.activate(ignoringOtherApps: true)
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

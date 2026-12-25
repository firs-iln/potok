import SwiftUI
import AppKit

@main
struct Potok: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var delegate
    @StateObject private var session = Session()
    @StateObject private var updates = Updates()
    @AppStorage("Potok.panel") private var style = PanelStyle.player
    var body: some Scene {
        Window("Поток", id: "main") {
            MainView(model: session)
                .onAppear { updates.start(session) }
                .onDisappear { session.shutdown() }
                .onReceive(NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)) { _ in
                    session.shutdown()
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
final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        signal(SIGPIPE, SIG_IGN)
        NSApp.activate(ignoringOtherApps: true)
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

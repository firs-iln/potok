import AppKit
import Combine
import Sparkle
import SwiftUI

@MainActor
final class Updates: NSObject, ObservableObject, SPUUpdaterDelegate {
    @Published private(set) var canCheck = false
    @Published private(set) var automatic = false
    private var controller: SPUStandardUpdaterController?
    private weak var session: Session?
    private var deferredInstall: AnyCancellable?

    func start(_ session: Session) {
        guard controller == nil else { return }
        self.session = session
        let controller = SPUStandardUpdaterController(startingUpdater:true, updaterDelegate:self, userDriverDelegate:nil)
        self.controller = controller
        let updater = controller.updater
        updater.publisher(for: \.canCheckForUpdates).assign(to: &$canCheck)
        updater.publisher(for: \.automaticallyChecksForUpdates).assign(to: &$automatic)
    }

    func setAutomatic(_ enabled: Bool) {
        controller?.updater.automaticallyChecksForUpdates = enabled
    }

    func checkNow() {
        guard canCheck, session?.canRestartForUpdate == true else { return }
        controller?.checkForUpdates(nil)
    }

    // Work may have started while an update was downloading. Never interrupt it.
    func updater(_ updater: SPUUpdater, shouldPostponeRelaunchForUpdate item: SUAppcastItem,
                 untilInvokingBlock installHandler: @escaping () -> Void) -> Bool {
        guard let session else { return false }
        return waitIfBusy(session, then:installHandler)
    }

    func waitIfBusy(_ session: Session, then installHandler: @escaping () -> Void) -> Bool {
        guard !session.canRestartForUpdate else { return false }
        deferredInstall = Publishers.CombineLatest4(session.$phase, session.$login, session.$setup, session.$showComponents)
            .combineLatest(session.queue.$activeCount)
            .receive(on: DispatchQueue.main)
            .filter { [weak session] _ in session?.canRestartForUpdate == true }
            .prefix(1)
            .sink { [weak self] _ in
                self?.deferredInstall = nil
                installHandler()
            }
        return true
    }
}

extension Session {
    var canRestartForUpdate: Bool {
        phase == .home && queue.activeCount == 0 && login == nil && !showComponents && setup != .fetching
    }
}

struct UpdateMenu: View {
    @ObservedObject var updates: Updates
    @ObservedObject var session: Session

    var body: some View {
        Button("Проверить обновления…") { updates.checkNow() }
            .disabled(!updates.canCheck || !session.canRestartForUpdate)
        Toggle("Проверять обновления автоматически",
               isOn: Binding(get:{ updates.automatic }, set:updates.setAutomatic))
    }
}

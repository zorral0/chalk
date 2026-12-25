import ChalkCore
import SwiftUI

@main struct ChalkApp: App {
    @State private var model = AppModel()
    @Environment(\.scenePhase) private var phase

    init() {
        // iOS also opens the app in the background to hand over a run from the watch, so this can't wait for a screen.
        WatchInbox.shared.start()
    }

    var body: some Scene {
        WindowGroup {
            Stage()
                .environment(model)
                .onOpenURL { url in
                    if url.isFileURL { Task { await model.open(); await Bringer.shared.open(url, into: model) } } else if url.host() == "record" { model.record() }
                }
                .onChange(of: phase) { if phase == .active { model.refresh() } }
        }
    }
}

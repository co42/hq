import SwiftUI

/// The main window's root: the app, or the parts gallery; in a test run its task starts the seed, the self-test and snapshots.
struct RootView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        let _ = LaunchLog.mark("root")
        Group {
            if let root = LaunchHooks.root {
                root()
            } else {
                CockpitView()
            }
        }
        .task {
            LaunchHooks.rootTask(model, openSettings)
        }
    }
}

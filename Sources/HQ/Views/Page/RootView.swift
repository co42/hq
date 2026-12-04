import SwiftUI

/// The main window's root: the app, or the parts gallery. Starts the socket, seed data, self-test and snapshots.
struct RootView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        Group {
            if KitGallery.enabled {
                KitGallery()
            } else {
                CockpitView()
            }
        }
        .task {
            SeedData.insertIfRequested(into: model)
            SelfTest.runIfRequested(model: model)
            Snapshot.runIfRequested(model: model, openSettings: openSettings)
        }
    }
}

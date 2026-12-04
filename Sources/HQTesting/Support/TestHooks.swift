import SwiftUI
@testable import HQCore

/// Test code's part of the launch: fills `LaunchHooks` before the app starts.
public enum TestHooks {
    public static func install() {
        LaunchHooks.launched = { model in
            Store.openWindowIfMissing(model)
            // The recorded Ghostty answers whatever HQ asks.
            model.setup.ghosttyAllowed = true
            UITest.runIfRequested(model: model)
            if Store.background { Store.keepInBackground() }
        }
        LaunchHooks.windowAdopted = { PerfOpen.start($0) }
        LaunchHooks.rootTask = { model, openSettings in
            SeedData.insertIfRequested(into: model)
            SelfTest.runIfRequested(model: model)
            Snapshot.runIfRequested(model: model, openSettings: openSettings)
        }
        if KitGallery.enabled { LaunchHooks.root = { AnyView(KitGallery()) } }
        LaunchHooks.exitCode = { SelfTest.exitCode }
        LaunchHooks.world = RecordedWorld.world
        LaunchHooks.countsWork = true
        // A started session never times out in a test copy unless a check shortens the wait.
        AppModel.startDeadline = 600
    }
}

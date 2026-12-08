import HQKit
import SwiftUI

/// What a test run is, as the app reads it: its flags here, its code through `LaunchHooks`.
enum TestRun {
    /// `--uitest`: the UI test runs.
    static let uiTest = CommandLine.arguments.contains("--uitest")
    /// `--selftest`: the self-test runs.
    static var selfTest: Bool { CommandLine.arguments.contains("--selftest") }
    /// The UI test group running, for what a test copy logs.
    static var group: String?
    /// A UI test's background window counts as key: the outline's ring, focus fill and fade are judged without the focus.
    static var keyWindow = false
    /// Pages are being captured: the clock stays on the seed's.
    static var snapshotting = false
    /// While a measure runs: the model's clock skips its tick, which refreshes every row (T-993).
    static var measuring = false
    /// A check that judges ages against its own time: the model's clock skips its tick.
    static var clockHeld = false
    /// Pages that showed This Item Is Gone: a page that names an item the seed doesn't have.
    static var goneShown = 0
}

/// Where test code joins the app, filled before it starts; each does nothing in the user's HQ.
enum LaunchHooks {
    /// The app is up, before its window: the UI test starts.
    static var launched: (AppModel) -> Void = { _ in }
    /// The main window is in: a perf run starts.
    static var windowAdopted: (AppModel) -> Void = { _ in }
    /// The root view's task: the seed, the self-test and snapshots start.
    static var rootTask: (AppModel, OpenSettingsAction) -> Void = { _, _ in }
    /// Shown in the window instead of the page: the parts gallery.
    static var root: (() -> AnyView)?
    /// The code a test run quits with.
    static var exitCode: () -> Int32 = { 0 }
    /// The outside world a test copy records instead of reaching.
    static var world = World.live
    /// PerfCount counts and times the page's work.
    static var countsWork = false
}

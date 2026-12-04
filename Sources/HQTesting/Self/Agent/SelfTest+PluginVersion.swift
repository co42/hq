import Foundation
@testable import HQCore

/// T-931: the plugin carries the app's version, and Settings compares the installed one to it.
extension SelfTest {
    static func pluginVersionChecks() {
        check("a release's plugin is its version", AppModel.pluginVersion(app: "20.2", build: "202612021023") == "20.2")
        check("a test copy's plugin is its version", AppModel.pluginVersion(app: "20.2-dev", build: "202612021023") == "20.2-dev")
        check("an unreleased plugin carries the build", AppModel.pluginVersion(app: "20.2-unreleased", build: "202612021023") == "20.2-unreleased.202612021023")
        let info = Bundle.main.infoDictionary
        let expected = AppModel.pluginVersion(app: info?["CFBundleShortVersionString"] as? String ?? "", build: info?["CFBundleVersion"] as? String ?? "")
        let bundled = AppModel.bundledPluginVersion()
        check("the bundled plugin has the app's version", bundled == expected, "\(bundled ?? "none") for \(expected)")
        check("an installed plugin of another version is not current", !AppModel.pluginCurrent(installed: "20.1", bundled: "20.2"))
        check("an installed plugin of the bundled version is current", AppModel.pluginCurrent(installed: "20.2", bundled: "20.2"))
        check("no installed plugin is not current", !AppModel.pluginCurrent(installed: nil, bundled: "20.2"))
        check("an installed plugin of another version is not Ready, in Setup and Settings alike", !SetupCheck.plugin.ready(SetupStatus(pluginInstalled: true, pluginCurrent: false))
              && SetupCheck.plugin.ready(SetupStatus(pluginInstalled: true, pluginCurrent: true)))
    }
}

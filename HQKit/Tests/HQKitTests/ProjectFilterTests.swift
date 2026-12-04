import Foundation
import Testing
@testable import HQKit

private let keys = ["hq", "registry", "jobs", ProjectFilter.defaultKey]

@Test func clicksHideAndShowProjects() {
    var filter = ProjectFilter.all
    #expect(keys.allSatisfy(filter.shows))
    filter = filter.toggled("jobs", among: keys)
    #expect(filter == .hiding(["jobs"]) && !filter.shows("jobs") && filter.shows("hq"))
    filter = filter.toggled(ProjectFilter.defaultKey, among: keys)
    #expect(!filter.shows(ProjectFilter.defaultKey) && filter.shownCount(among: keys) == 2)
    // Showing the last hidden ones again is All.
    filter = filter.toggled("jobs", among: keys).toggled(ProjectFilter.defaultKey, among: keys)
    #expect(filter == .all)
}

@Test func onlyKeepsNewProjectsHidden() {
    var filter = ProjectFilter.only(["hq"])
    #expect(filter.shows("hq") && !filter.shows("registry") && !filter.shows("new"))
    filter = filter.toggled("registry", among: keys)
    #expect(filter == .only(["hq", "registry"]))
    // Only every project is All.
    #expect(filter.toggled("jobs", among: keys).toggled(ProjectFilter.defaultKey, among: keys) == .all)
    // Hiding never keeps a new project out.
    #expect(ProjectFilter.hiding(["jobs"]).shows("new"))
}

@Test func goneProjectsLeaveAndRenamedOnesKeepTheirPlace() {
    #expect(ProjectFilter.hiding(["gone"]).normalized(among: keys) == .all)
    #expect(ProjectFilter.only(["hq", "gone"]).normalized(among: keys) == .only(["hq"]))
    #expect(ProjectFilter.hiding(["jobs"]).renamed("jobs", to: "batch") == .hiding(["batch"]))
}

@Test func foldersMatchTheLongestAndReposIgnoreCase() {
    let places = [
        ProjectPlace(key: "billing", folders: ["/u/work/shop"], repos: []),
        ProjectPlace(key: "shop", folders: ["/u/work/shop"], repos: ["example/shop"]),
        ProjectPlace(key: "jobs", folders: ["/u/work/shop/app"], repos: []),
    ]
    #expect(ProjectPlace.project(holding: "/u/work/shop/app/src", in: places) == "jobs")
    #expect(ProjectPlace.project(holding: "/u/work/shop", in: places) == "billing")
    #expect(ProjectPlace.project(holding: "/u/work/shop-old", in: places) == nil)
    #expect(ProjectPlace.project(ofRepo: "Example/Shop", in: places) == "shop")
    #expect(ProjectPlace.project(ofRepo: "", in: places) == nil)
}

/// The filter as Settings stored it: a renamed case would drop the user's choice.
@Test(arguments: [
    (#"{"all":{}}"#, ProjectFilter.all),
    (#"{"hiding":{"_0":["shop"]}}"#, .hiding(["shop"])),
    (#"{"only":{"_0":["hq",""]}}"#, .only(["hq", ProjectFilter.defaultKey])),
])
func filterReadsWhatWasStored(_ json: String, _ filter: ProjectFilter) throws {
    #expect(try JSONDecoder().decode(ProjectFilter.self, from: Data(json.utf8)) == filter)
    #expect(try JSONDecoder().decode(ProjectFilter.self, from: JSONEncoder().encode(filter)) == filter)
}

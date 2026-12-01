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
        ProjectPlace(key: "endpoints", folders: ["/u/hf/workloads"], repos: []),
        ProjectPlace(key: "workloads", folders: ["/u/hf/workloads"], repos: ["huggingface/workloads"]),
        ProjectPlace(key: "jobs", folders: ["/u/hf/workloads/app"], repos: []),
    ]
    #expect(ProjectPlace.project(holding: "/u/hf/workloads/app/src", in: places) == "jobs")
    #expect(ProjectPlace.project(holding: "/u/hf/workloads", in: places) == "endpoints")
    #expect(ProjectPlace.project(holding: "/u/hf/workloads-old", in: places) == nil)
    #expect(ProjectPlace.project(ofRepo: "HuggingFace/Workloads", in: places) == "workloads")
    #expect(ProjectPlace.project(ofRepo: "", in: places) == nil)
}

@Test func filterRoundTripsAsJSON() throws {
    let filter = ProjectFilter.only(["hq", ProjectFilter.defaultKey])
    let data = try JSONEncoder().encode(filter)
    #expect(try JSONDecoder().decode(ProjectFilter.self, from: data) == filter)
}

import Foundation
@testable import HQCore

extension AppModel {
    /// A session changed in place, as a fixture sets it: nothing when HQ doesn't have it.
    func edit(session id: SessionItem.ID, _ change: (inout SessionItem) -> Void) {
        guard var item = session(id) else { return }
        change(&item)
        put(item)
    }
}

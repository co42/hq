import Foundation
import HQKit
import HQKitTestSupport
@testable import HQCore

extension GitHubService {
    /// The fixture's poll, its dates moved to now (seed data and test runs).
    static func fixture(now: Date = .now) -> GitHubSnapshot? {
        guard var snapshot = try? GitHubQuery.parse([GitHubFixture.poll], linked: GitHubFixture.linked, now: now) else { return nil }
        let shift = now.timeIntervalSince(GitHubFixture.reference)
        snapshot.items = snapshot.items.map { item in
            var moved = item
            moved.updatedAt += shift
            moved.lastCommitAt = moved.lastCommitAt.map { $0 + shift }
            moved.myReviewAt = moved.myReviewAt.map { $0 + shift }
            moved.reviewRequestedAt = moved.reviewRequestedAt.map { $0 + shift }
            return moved
        }
        return snapshot
    }
}

import AppKit
import HQKit
import SwiftUI

/// What a macOS banner shows small on its right (T-911): the face of the session it's about, a reminder's tile, a PR's.
enum BannerPicture: Hashable {
    case face(FaceSpec, ended: Bool)
    case reminder
    case review(GitHubItem)

    /// "face", "reminder", "pull request": what notices.log and the self-test call it.
    var name: String {
        switch self {
        case .face: "face"
        case .reminder: "reminder"
        case .review: "pull request"
        }
    }

    /// Its PNG, `side` points at 3×: the banner shows it small and its expanded view larger.
    func png(side: CGFloat = 64) -> Data? {
        let cg: CGImage? = switch self {
        case .face(let spec, let ended):
            FaceArt.image(spec, size: side, ended: ended)
                .cgImage(forProposedRect: nil, context: nil, hints: [.ctm: AffineTransform(scale: Self.scale)])
        case .reminder:
            Self.render(KindTile(icon: .reminder, tint: Ink.attention.mark.color), side: side)
        case .review(let item):
            Self.render(GitHubStateIcon.tile(item), side: side)
        }
        return cg.flatMap { NSBitmapImageRep(cgImage: $0).representation(using: .png, properties: [:]) }
    }

    private static let scale: CGFloat = 3

    /// A tile drawn at its own size and scaled to `side`, so its corner and glyph keep their proportions.
    private static func render(_ tile: some View, side: CGFloat) -> CGImage? {
        let renderer = ImageRenderer(content: tile.environment(\.colorScheme, .light)) // perf: ok once per banner
        renderer.scale = scale * side / Metric.kindTile
        return renderer.cgImage
    }
}

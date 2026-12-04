import AppKit

/// Tokens side by side on one line, each with its tooltip: the layout, hit test and tips the task list's blocker chips and
/// link tokens share. A strip says how many tokens it has, how wide each is, how each draws and what its tip says.
class TokenStripView: NSView, NSViewToolTipOwner {
    private var tipFrames: [NSRect] = []

    nonisolated override var isFlipped: Bool { true }

    var count: Int { 0 }
    /// Between two tokens.
    var gap: CGFloat { Space.xs }
    /// How far past its drawn edge on each side a token takes the pointer.
    var reach: CGFloat { 0 }
    func tokenWidth(_ index: Int) -> CGFloat { 0 }
    func drawToken(_ index: Int, in frame: NSRect) {}
    func tip(_ index: Int) -> String { "" }

    /// The tokens' width, side by side.
    var naturalWidth: CGFloat { Self.sum((0..<count).map(tokenWidth), gap: gap) }

    static func sum(_ widths: [CGFloat], gap: CGFloat) -> CGFloat {
        widths.isEmpty ? 0 : widths.reduce(0, +) + gap * CGFloat(widths.count - 1)
    }

    /// Each token as drawn, in this view's coordinates.
    func drawnFrames() -> [NSRect] {
        var x: CGFloat = 0
        return (0..<count).map { index in
            let width = tokenWidth(index)
            defer { x += width + gap }
            return NSRect(x: x, y: 0, width: width, height: bounds.height)
        }
    }

    /// Each token as the pointer takes it: their hover plates.
    var hitFrames: [NSRect] { drawnFrames().map { $0.insetBy(dx: -reach, dy: 0) } }

    /// The token under a point in this view.
    func index(at point: NSPoint) -> Int? { hitFrames.firstIndex { $0.contains(point) } }

    /// The middle of a token, in window coordinates, for the UI test.
    func windowPoint(ofToken index: Int) -> NSPoint {
        let frame = drawnFrames()[index]
        return convert(NSPoint(x: frame.midX, y: frame.midY), to: nil)
    }

    /// After the tokens or their widths change.
    func tokensChanged() {
        needsDisplay = true
        refreshTips()
    }

    override func draw(_ dirtyRect: NSRect) {
        for (index, frame) in drawnFrames().enumerated() { drawToken(index, in: frame) }
    }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        refreshTips()
    }

    private func refreshTips() {
        removeAllToolTips()
        tipFrames = drawnFrames()
        for frame in tipFrames { addToolTip(frame, owner: self, userData: nil) }
    }

    func view(_ view: NSView, stringForToolTip tag: NSView.ToolTipTag, point: NSPoint, userData data: UnsafeMutableRawPointer?) -> String {
        tipFrames.firstIndex { $0.contains(point) }.flatMap { $0 < count ? tip($0) : nil } ?? ""
    }
}

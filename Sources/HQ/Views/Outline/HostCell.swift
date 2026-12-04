import AppKit
import HQKit
import SwiftUI

// MARK: Hosted rows

/// SwiftUI in a row (headers, the filter bar, an empty line), with its clicks.
final class HostCell: NSTableCellView {
    private let host = HostedRoot()

    init() {
        super.init(frame: .zero)
        addSubview(host)
    }

    required init?(coder: NSCoder) { fatalError() }

    // The SwiftUI fills the cell whatever its row did: a header with no size shows nothing.
    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        if host.frame != bounds { host.frame = bounds }
    }

    override func layout() {
        super.layout()
        if host.frame != bounds { host.frame = bounds }
    }

    func show(_ key: AnyHashable, _ view: () -> AnyView) { host.show(key, view) }
}

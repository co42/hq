import AppKit
import HQKit
import SwiftUI

extension NSMenuItem {
    /// An item named by a link's or a task's title: one line, cut at a word (an address in the middle), the whole title in its tooltip (T-429).
    convenience init(cutting title: String, middle: Bool = false, action: Selector?) {
        let line = LineCut.line(title, middle: middle)
        self.init(title: line, action: action, keyEquivalent: "")
        if line != title { toolTip = LineCut.wrap(title) }
    }
}

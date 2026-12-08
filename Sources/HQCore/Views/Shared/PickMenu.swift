import AppKit
import HQKit
import SwiftUI

/// A "+N" menu: the links or tasks behind it, each by its title cut to one line, the whole one in its tooltip; a pick
/// opens it.
struct PickMenu: View {
    let routes: [ModalRoute]
    let open: (ModalRoute) -> Void
    @Environment(AppModel.self) private var model

    var body: some View {
        ForEach(routes, id: \.self) { route in
            let title = Self.title(route, model)
            let line = LineCut.line(title, middle: route.isWeb)
            Button(line) { open(route) }
                .help(line == title ? "" : LineCut.wrap(title))
        }
    }

    /// A task by its key and title, a link by its title.
    static func title(_ route: ModalRoute, _ model: AppModel) -> String {
        route.taskID.map { "T-\($0) " + model.title(of: route) } ?? model.title(of: route)
    }
}

extension AppModel {
    /// A "+N" menu for an AppKit view.
    func pickMenu(_ routes: [ModalRoute], open: @escaping (ModalRoute) -> Void) -> NSMenu {
        let menu = NSHostingMenu(rootView: PickMenu(routes: routes, open: open).environment(self))
        menu.update()
        return menu
    }
}

/// "2 Blocked Under T-16": the tasks blocked under a task, each with its reason or what blocks it; a pick shows it.
struct BlockedMenu: View {
    let parent: Int
    let ids: [Int]
    let pick: (Int) -> Void
    @Environment(AppModel.self) private var model

    var body: some View {
        Section("\(ids.count) Blocked Under T-\(String(parent))") {
            ForEach(ids, id: \.self) { id in
                let title = PickMenu.title(.task(id), model)
                Button {
                    pick(id)
                } label: {
                    Text(LineCut.line(title, middle: false))
                    if let why = model.whyBlocked(id) { Text(LineCut.line(why, middle: false)) }
                }
            }
        }
    }
}

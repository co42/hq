import AppKit
import HQKit
import SwiftUI
@testable import HQCore

extension SelfTest {
    // MARK: Faces

    static func faceChecks(_ model: AppModel) async {
        let open = model.sessions.filter { $0.closedAt == nil }
        let signatures = open.map(\.face.signature)
        check("no two open sessions share an animal and background (T-862)", Set(signatures).count == signatures.count, "\(signatures)")
        check("faces are animals by default (T-862)", open.allSatisfy { $0.face.style == .animals } && Look.shared.faces == .animals)
        check("the open sessions are all different animals", Set(open.map(\.face.animal.animal)).count == open.count,
              "\(open.map(\.face.animal.animal))")
        let covered = AnimalArt.eyesUnderHats()
        check("no hat's brim reaches an animal's eyes (T-903)", covered.isEmpty, "\(covered)")
        let offArt = AnimalArt.mainsOffArt()
        check("each animal's main color is its main shape's, for its background (T-1077)", offArt.isEmpty, "\(offArt)")
        let offCenter = Animal.allCases.compactMap { animal -> String? in
            let box = AnimalArt.drawn(animal)
            return abs(box.minY - (40 - box.maxY)) < 0.2 ? nil : "\(animal) \(String(format: "%.1f above, %.1f below", box.minY, 40 - box.maxY))"
        }
        check("every animal's drawing is centered in its tile, top to bottom", offCenter.isEmpty, offCenter.joined(separator: "; "))
        model.storage.flush()
        let stored = Storage().load().sessions
        check("a session's face salt survives a relaunch",
              open.allSatisfy { session in stored.first { $0.id == session.id }?.faceSalt == session.faceSalt } && !stored.isEmpty)
        // A new session's salt is the one set apart from the open faces (T-862); HQKit's AnimalFace and FaceTone tests hold the rules.
        let id = "5eed0000-face-4000-8000-000000000001"
        let faces = open.map(\.face)
        check("a new session's animal shares neither animal nor background with an open one",
              model.faceSalt(for: id) == FaceSpec.salt(for: id, among: faces, style: .animals),
              "salt \(model.faceSalt(for: id)) among \(faces.map(\.animal.signature))")
        // Settings › Appearance › Faces: People turns every session into its person, the same salt; Animals back.
        Look.shared.faces = .people
        model.refreshFaces()
        check("Faces › People draws every session as its person", model.sessions.allSatisfy { $0.face.style == .people }
              && open.allSatisfy { model.session($0.id)?.face == FaceSpec(id: $0.cardID, salt: $0.faceSalt) })
        Look.shared.faces = .animals
        model.refreshFaces()
        // Randomize Face (T-334): another face at once, the open sessions not looked at; Undo gives the old one back.
        if let first = require("an open task in the seed", open.first) {
            let menu = NSHostingMenu(rootView: SessionMenu(session: first).environment(model))
            menu.update()
            check("Randomize Face is out of a session's menu: a button in its window", !menu.items.contains { $0.title == "Randomize Face" })
            await undoStep(model)
            model.randomizeFace(first.id)
            let changed = model.session(first.id)?.faceSalt ?? first.faceSalt
            check("Randomize Face gives the session another face", changed != first.faceSalt && changed >= FaceSpec.tries)
            model.undoManager?.undo()
            check("and Undo gives the old one back", model.session(first.id)?.faceSalt == first.faceSalt || model.undoManager == nil)
            model.edit(session: first.id) { $0.faceSalt = first.faceSalt }
        }
    }
}

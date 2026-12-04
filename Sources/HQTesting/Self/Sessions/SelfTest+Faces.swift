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
        model.saveSessionsNow()
        model.waitForSessionSave()
        check("the sessions are saved off the main thread (T-683)", Storage.savedOnMain == false, String(describing: Storage.savedOnMain))
        let stored = (try? Storage(url: Store.url))?.sessions() ?? []
        check("a session's face salt survives a relaunch",
              open.allSatisfy { session in stored.first { $0.id == session.id }?.faceSalt == session.faceSalt } && !stored.isEmpty)
        // A new session's face is set apart from the open ones: its animal and background (T-862).
        let id = "5eed0000-face-4000-8000-000000000001"
        let faces = open.map(\.face)
        let new = AnimalFace(id: id, salt: model.faceSalt(for: id))
        check("a new session's animal shares neither animal nor background with an open one",
              model.faceSalt(for: id) == FaceSpec.salt(for: id, among: faces, style: .animals)
              && !faces.map(\.animal.animal).contains(new.animal) && !faces.map(\.animal.background).contains(new.background),
              "\(new.animal) on \(new.background) among \(faces.map(\.animal.signature))")
        // People: background and headwear, skin tone, skin group (T-293). Six open faces leave a skin tone free of the nine.
        let few = Array(open.prefix(6).map { FaceSpec(id: $0.cardID, salt: $0.faceSalt) })
        let person = FaceSpec(id: id, salt: FaceSpec.salt(for: id, among: few))
        let groups = Dictionary(grouping: few) { FacePalette.group(ofSkin: $0.skin) }.mapValues(\.count)
        check("with people, a new face shares no background and headwear, nor skin tone, with an open one, in the group they show least",
              !few.map(\.signature).contains(person.signature) && !few.map(\.skin).contains(person.skin)
              && groups[FacePalette.group(ofSkin: person.skin), default: 0] == FacePalette.SkinGroup.allCases.map { groups[$0] ?? 0 }.min(),
              "skin \(person.skin + 1) among \(few.map { $0.skin + 1 })")
        // Settings › Appearance › Faces: People turns every session into its person, the same salt; Animals back.
        Look.shared.faces = .people
        model.refreshFaces()
        check("Faces › People draws every session as its person", model.sessions.allSatisfy { $0.face.style == .people }
              && open.allSatisfy { model.session($0.id)?.face == FaceSpec(id: $0.cardID, salt: $0.faceSalt) })
        Look.shared.faces = .animals
        model.refreshFaces()
        // Randomize Face (T-334): another face at once, the open sessions not looked at; Undo gives the old one back.
        if let first = open.first {
            let menu = NSHostingMenu(rootView: SessionMenu(session: first).environment(model))
            menu.update()
            check("Randomize Face is out of a session's menu: a button in its window", !menu.items.contains { $0.title == "Randomize Face" })
            await undoStep(model)
            model.randomizeFace(first.id)
            let changed = model.session(first.id)?.faceSalt ?? first.faceSalt
            check("Randomize Face gives the session another face", changed != first.faceSalt && changed >= FaceSpec.tries)
            model.undoManager?.undo()
            check("and Undo gives the old one back", model.session(first.id)?.faceSalt == first.faceSalt || model.undoManager == nil)
            if var back = model.session(first.id) { back.faceSalt = first.faceSalt; model.put(back) }
        }
    }
}

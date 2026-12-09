import Foundation
import Testing
@testable import HQKit

// MARK: People

/// Every part of a face, people and animal, as one line.
private func parts(_ face: FaceSpec) -> String {
    let people = [face.background, face.pattern.rawValue, face.skin, face.shape.rawValue, face.hair.rawValue, face.hairColor,
                  face.headwear.rawValue, face.headwearColor, face.eyes.rawValue, face.eyewear.rawValue, face.facialHair.rawValue,
                  face.mouth.rawValue, face.clothes] + face.extras.map(\.rawValue).sorted()
    let animal = [face.animal.animal.rawValue, face.animal.background, face.animal.prop.rawValue, face.animal.propColor]
    return (people + [-1] + animal).map(String.init).joined(separator: " ")
}

/// A change to how faces are drawn from an id changes every user's faces, unseen: this digest says so.
@Test func facesFromAnIdArePinned() {
    let all = (0..<2000).map { parts(FaceSpec(id: "session-\($0)", salt: $0 % 3)) }.joined(separator: "\n")
    #expect(FaceSpec.hash(all) == 12_376_236_173_173_304_164)
}

@Test func facesSpreadTheirParts() {
    let faces = (0..<10_000).map { FaceSpec(id: "session-\($0)") }
    /// No part shows up more than twice as often as its weight's share.
    func check<T: Hashable>(_ name: String, _ values: [T], weights: [T: Double]) {
        let counts = Dictionary(grouping: values, by: { $0 }).mapValues(\.count)
        let total = weights.values.reduce(0, +)
        for (value, weight) in weights {
            let share = weight / total
            let observed = Double(counts[value] ?? 0) / Double(values.count)
            #expect(observed <= share * 2, "\(name) \(value): \(observed) over twice \(share)")
        }
    }
    let even = { (count: Int) -> [Int: Double] in Dictionary(uniqueKeysWithValues: (0..<count).map { ($0, 1) }) }
    check("background", faces.map(\.background), weights: even(FacePalette.backgrounds.count))
    check("skin", faces.map(\.skin), weights: even(FacePalette.skins.count))
    let hair: [FaceSpec.Hair: Double] = [.bald: 1, .short: 3, .swoop: 3, .curly: 3, .bun: 2, .long: 3, .bob: 3, .afro: 2, .mohawk: 1, .spikes: 1]
    check("hair", faces.map(\.hair), weights: hair)
    let headwear: [FaceSpec.Headwear: Double] = [.none: 12, .beanie: 2, .cap: 2, .topHat: 1, .beret: 1, .party: 1, .headband: 1, .crown: 1, .bucket: 1, .hood: 1]
    check("headwear", faces.map(\.headwear), weights: headwear)
    let eyewear: [FaceSpec.Eyewear: Double] = [.none: 10, .round: 2, .square: 2, .shades: 1, .visor: 1, .monocle: 1]
    check("eyewear", faces.map(\.eyewear), weights: eyewear)
    // Every part shows up.
    #expect(Set(faces.map(\.hair)).count == FaceSpec.Hair.allCases.count)
    #expect(Set(faces.map(\.headwear)).count == FaceSpec.Headwear.allCases.count)
    #expect(Set(faces.map(\.mouth)).count == FaceSpec.Mouth.allCases.count)
}

@Test func facesMeetTheirRules() {
    let bad = (0..<10_000).map { FaceSpec(id: "session-\($0)") }.filter { face in
        let skin = FacePalette.skins[face.skin]
        let headphones = face.headwear != .none && face.headwear != .headband && face.extras.contains(.headphones)
        return skin.contrast(with: FacePalette.backgrounds[face.background]) < FaceSpec.skinContrast
            || skin.contrast(with: FacePalette.ink(on: face.skin)) < FaceSpec.featureContrast
            || !FaceSpec.fits(face.hair, under: face.headwear) || headphones
    }
    #expect(bad.isEmpty, "\(bad.prefix(3))")
}

// MARK: Skin tones

@Test func skinTonesComeInThreeEvenGroups() {
    let skins = FacePalette.skins
    #expect(skins.count == 9)
    #expect(zip(skins, skins.dropFirst()).allSatisfy { $0.lab.l > $1.lab.l }, "light to deep")
    for (index, skin) in skins.enumerated() {
        switch FacePalette.group(ofSkin: index) {
        case .light: #expect(skin.lab.l >= 75, "tone \(index + 1) is light")
        case .medium: #expect((56..<74).contains(skin.lab.l), "tone \(index + 1) is medium, not dark")
        case .deep: #expect(skin.lab.l < 46, "tone \(index + 1) is deep")
        }
    }
    #expect(FacePalette.SkinGroup.allCases.allSatisfy { group in skins.indices.filter { FacePalette.group(ofSkin: $0) == group }.count == 3 })
}

@Test func aNewFaceTakesAToneAndGroupTheOpenSessionsLack() {
    let deep = (0..<200).compactMap { index -> FaceSpec? in
        let face = FaceSpec(id: "deep-\(index)")
        return FacePalette.group(ofSkin: face.skin) == .deep ? face : nil
    }
    let open = Array(deep.prefix(3))
    let bad = (0..<300).map { "new-\($0)" }.map { FaceSpec(id: $0, salt: FaceSpec.salt(for: $0, among: open)) }.filter { face in
        FacePalette.group(ofSkin: face.skin) == .deep || open.map(\.skin).contains(face.skin) || open.map(\.signature).contains(face.signature)
    }
    #expect(bad.isEmpty, "\(bad.prefix(3))")
}

/// Six sessions opened one by one: every group shows and no tone repeats; two of each group but when 16 tries can't.
@Test func sixSessionsOpenedOneByOneShowEveryGroup() {
    var even = 0
    var bad: [String] = []
    for run in 0..<100 {
        var open: [FaceSpec] = []
        for index in 0..<6 {
            let id = "run-\(run)-\(index)"
            open.append(FaceSpec(id: id, salt: FaceSpec.salt(for: id, among: open)))
        }
        let groups = Dictionary(grouping: open) { FacePalette.group(ofSkin: $0.skin) }.mapValues(\.count)
        if groups.count != 3 || Set(open.map(\.skin)).count != 6 || Set(open.map(\.signature)).count != 6 { bad.append("run \(run): \(groups)") }
        if FacePalette.SkinGroup.allCases.allSatisfy({ groups[$0] == 2 }) { even += 1 }
    }
    #expect(bad.isEmpty, "\(bad.prefix(3))")
    #expect(even >= 90, "\(even) of 100 runs two of each")
}

// MARK: Animals

@Test func animalFaceIsStableAndKeepsThePerson() {
    let id = "1d2f7a0e-5c74-4592-a463-b41398dc5b55"
    #expect(AnimalFace(id: id) == AnimalFace(id: id))
    #expect(FaceSpec(id: id, style: .animals).animal == AnimalFace(id: id))
    // The style only says which one is drawn: the person of an id stays the same.
    var person = FaceSpec(id: id, style: .animals)
    person.style = .people
    #expect(person == FaceSpec(id: id))
}

@Test func animalFacesSpreadOverEveryAnimalAndProp() {
    let faces = (0..<10_000).map { AnimalFace(id: "session-\($0)") }
    #expect(Set(faces.map(\.animal)).count == Animal.allCases.count)
    #expect(Set(faces.map(\.prop)).count == Prop.allCases.count)
    let bare = Double(faces.filter { $0.prop == .none }.count) / Double(faces.count)
    #expect(abs(bare - 0.6) < 0.03, "share with no prop: \(bare)")
}

@Test func animalStandsOutFromItsBackground() {
    let bad = (0..<4_000).map { AnimalFace(id: "session-\($0)") }.filter { face in
        !face.animal.standsOut(on: FacePalette.backgrounds[face.background])
            || FacePalette.clothes[face.propColor].contrast(with: face.animal.main) < FaceSpec.propContrast
    }
    #expect(bad.isEmpty, "\(bad.prefix(3))")
}

@Test func newAnimalSharesNeitherAnimalNorBackgroundWithAnOpenOne() {
    let open = (0..<5).map { FaceSpec(id: "open-\($0)", style: .animals) }
    let id = "new-session"
    let face = AnimalFace(id: id, salt: FaceSpec.salt(for: id, among: open, style: .animals))
    #expect(!open.map(\.animal.animal).contains(face.animal))
    #expect(!open.map(\.animal.background).contains(face.background))
    #expect(FaceSpec(id: id, style: .animals).signature == AnimalFace(id: id).signature)
}

@Test func everyAnimalKeepsSixBackgrounds() {
    let bad = Animal.allCases.filter { FacePalette.backgrounds.filter($0.standsOut).count < 6 }
    #expect(bad.isEmpty, "\(bad.prefix(3))")
    #expect(!Animal.frog.standsOut(on: FacePalette.backgrounds[6]), "a green frog on green")
}

@Test func facesKeepTheirAnimal() {
    let pinned: [(String, Animal)] = [
        ("1d2f7a0e-5c74-4592-a463-b41398dc5b55", .tiger), ("session-0", .tiger), ("session-1", .rabbit),
        ("session-2", .redPanda), ("session-7", .dragon), ("session-42", .giraffe), ("gallery-12", .axolotl),
    ]
    for (id, animal) in pinned { #expect(AnimalFace(id: id).animal == animal, "\(id)") }
    #expect(AnimalFace(id: "open-3").animal == .skunk, "the snail's place")
    #expect(Animal.allCases.count == 50)
}

@Test func themeFaceColorsKeepTheReferenceRules() {
    #expect(FaceColors.reference.violations.isEmpty)
    #expect(FaceColors.reference.backgrounds == FacePalette.backgrounds && FaceColors.reference.clothes == FacePalette.clothes)
    // A pale tile made dark drops the deep skins its index keeps.
    var dark = FaceColors.reference
    dark.backgrounds[0] = SRGB(hex: 0x4B2D1D)
    #expect(dark.violations.contains("background 0: skin 8") && dark.violations.allSatisfy { $0.hasPrefix("background 0:") })
    #expect(FaceColors(backgrounds: [0], clothes: []).violations.count == 1)
}

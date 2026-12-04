import Testing
@testable import HQKit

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
    for index in 0..<4_000 {
        let face = AnimalFace(id: "session-\(index)")
        #expect(face.animal.standsOut(on: FacePalette.backgrounds[face.background]), "\(face)")
        #expect(FacePalette.clothes[face.propColor].contrast(with: face.animal.main) >= FaceSpec.propContrast, "\(face)")
    }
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
    for animal in Animal.allCases {
        #expect(FacePalette.backgrounds.filter(animal.standsOut).count >= 6, "\(animal)")
    }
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

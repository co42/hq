import Testing
@testable import HQKit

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
    #expect(FaceSpec.hash(all) == 8_067_757_903_843_281_909)
}

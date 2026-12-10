import Foundation

/// How sessions' faces look: animal heads (the default) or people (Settings › Appearance › Faces).
public enum FaceStyle: String, Sendable, CaseIterable {
    case animals, people
}

/// The animals a face can be, each with its main fur color for the background's contrast rule. Their art is in DesignKit.
public enum Animal: Int, Sendable, CaseIterable {
    case fox, cat, dog, bear, panda, koala, rabbit, mouse, pig, cow
    case lion, tiger, owl, penguin, frog, monkey, raccoon, hedgehog, sheep, chick
    case elephant, giraffe, deer, unicorn, duck, sloth, hamster, redPanda, wolf, axolotl
    case octopus, otter, seal, bee, walrus, turtle, shark, dragon, alpaca, beaver
    case parrot, bat, capybara, skunk, zebra, hippo, flamingo, toucan, ram, rhino

    /// Its main color: what has to stand out from the background.
    public var main: SRGB {
        SRGB(hex: Self.mains[rawValue])
    }

    /// It reads on `background`: lighter or darker by 1.4:1, and a hue apart (CIELAB ΔE 24), so a green head never sits on green.
    public func standsOut(on background: SRGB) -> Bool {
        main.contrast(with: background) >= FaceSpec.skinContrast && main.difference(background) >= FaceSpec.hueDifference
    }

    public var name: String {
        switch self {
        case .redPanda: "Red panda"
        default: String(describing: self).prefix(1).uppercased() + String(describing: self).dropFirst()
        }
    }

    private static let mains: [UInt32] = [
        0xE9823A, 0x2F2C35, 0xD4A06A, 0x8B5A3A, 0xF7F6F2, 0x9EA4AB, 0xE8DED2, 0xB3AEBF, 0xF5AFC0, 0xF8F5EF,
        0xA85A22, 0xF2902E, 0x94704F, 0x25262E, 0x6CBF5B, 0x7A4E32, 0x8E8A93, 0x7A5A44, 0xF4F1EA, 0xF8D24A,
        0x93A7BC, 0xF1BF4C, 0xB57A48, 0xF7F2FB, 0x2F8060, 0xA88A6C, 0xE8A85C, 0xC4542C, 0x7E8896, 0xF6A8C2,
        0x9B6BD3, 0x7A5640, 0x9DB0C2, 0xF6C445, 0xC08A70, 0x93C46A, 0x5689B5, 0x3BAE92, 0xE2C39A, 0x9A6A42,
        0x2F7FD0, 0x4B3F63, 0xA8784C, 0x2B2A33, 0xF7F7F4, 0xB4A9C8, 0xF59AB4, 0x24242A, 0xD9C2A0, 0x9C958C,
    ]
}

/// What an animal wears: a hat on its head's top, eyewear on its eyes, headphones on its sides, a band or antennae on its
/// forehead, a helmet around it, a cursor at its cheek, or something at its chin. Neon shades, the visor and the sweatband are
/// synthwave's, in every theme; the helmet and antennae space's, the dev cap and cursor a developer's. `none` is the gallery's
/// bare head.
public enum Prop: Int, Sendable, CaseIterable {
    case none, beanie, cap, capBack, topHat, beret, party, crown, flowerCrown, wizard, chef, pirate, bandana
    case headphones, headset, glasses, shades, monocle, bowTie, scarf, flower
    case neonShades, visor, sweatband
    case helmet, antennae, devCap, cursor

    /// Worn on the head's top, under antlers and horns.
    public var isHat: Bool { (Prop.beanie.rawValue...Prop.bandana.rawValue).contains(rawValue) || self == .devCap }
    /// Drawn under the parts that go over a hat (antlers, horns): hats and what goes over the head.
    public var isUnder: Bool { isHat || [.headphones, .headset, .sweatband, .antennae].contains(self) }
    /// What a face wears: one of these, each as likely.
    public static let worn = allCases.filter { $0 != .none }
}

/// A session's animal: which animal, its background, and what it wears, from its id and salt. Pure and stable.
public struct AnimalFace: Sendable, Hashable {
    public var animal: Animal
    public var background: Int
    public var prop: Prop
    public var propColor: Int

    public init(id: String, salt: Int = 0) {
        var random = SeededRandom(seed: FaceSpec.hash("\(id)#\(salt)#animal"))
        animal = Animal(rawValue: random.index(Animal.allCases.count)) ?? .fox
        background = random.index(FacePalette.backgrounds.count)
        prop = random.pick(Dictionary(uniqueKeysWithValues: Prop.worn.map { ($0, 1) }))
        propColor = random.index(FacePalette.clothes.count)
        for _ in 0..<12 where !animal.standsOut(on: FacePalette.backgrounds[background]) {
            background = random.index(FacePalette.backgrounds.count)
        }
        if !animal.standsOut(on: FacePalette.backgrounds[background]) {
            background = FacePalette.bestBackground(for: animal.main)
        }
        propColor = Self.propColor(from: propColor, on: animal)
    }

    /// The traits two open sessions must not share.
    public var signature: Int { animal.rawValue * 16 + background }

    /// The first clothes color from `start` that stands out from the animal's fur.
    public static func propColor(from start: Int, on animal: Animal) -> Int {
        let count = FacePalette.clothes.count
        return (0..<count).map { (start + $0) % count }
            .first { FacePalette.clothes[$0].contrast(with: animal.main) >= FaceSpec.propContrast } ?? start
    }
}

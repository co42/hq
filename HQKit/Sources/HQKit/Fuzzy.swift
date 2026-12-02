import Foundation

/// Fuzzy matching for Quick Open: whole words first, then the query inside a word, then its characters in order anywhere.
public enum Fuzzy {
    public struct Match: Sendable, Hashable {
        /// How it matched: every tier ranks above the ones under it, whatever their scores.
        public enum Tier: Int, Sendable, Comparable {
            /// The query's characters in order, scattered.
            case scattered
            /// The query whole, inside a word.
            case inside
            /// Every typed word starts a word of the text.
            case words

            public static func < (lhs: Tier, rhs: Tier) -> Bool { lhs.rawValue < rhs.rawValue }
        }

        public var tier: Tier
        /// Orders matches within a tier: word starts, runs, earlier and shorter texts.
        public var score: Int
        /// Offsets of the matched characters in the text.
        public var offsets: [Int]

        /// Tier, then score, as one number to sort by.
        public var rank: Int { tier.rawValue * 100_000 + score }
    }

    public static func match(_ query: String, in text: String) -> Match? {
        let folded = fold(query)
        let needle = Array(folded.filter { !$0.isWhitespace })
        guard !needle.isEmpty else { return Match(tier: .words, score: 0, offsets: []) }
        let hay = Array(fold(text))
        if let words = words(folded.split(whereSeparator: \.isWhitespace).map(Array.init), in: hay) { return words }
        // The query whole, as typed: "retry" inside "autoretry", not r-e from "registry" and t-r-y after (2026-11-11).
        if let whole = contiguous(Array(folded.trimmingCharacters(in: .whitespaces)), in: hay) {
            return Match(tier: .inside, score: whole.count * 20 - whole.first! - hay.count / 4, offsets: whole)
        }
        // Word starts make better highlights; plain left-to-right always finds a match if one exists.
        guard let offsets = scan(needle, in: hay, preferWordStarts: true) ?? scan(needle, in: hay, preferWordStarts: false) else {
            return nil
        }
        var score = 0
        for (position, found) in offsets.enumerated() {
            score += 1
            if position > 0, found == offsets[position - 1] + 1 { score += 4 }
            if found == 0 || isBoundary(hay[found - 1]) { score += 6 }
        }
        // Shorter texts and earlier matches rank higher.
        score -= offsets[0] / 4 + hay.count / 32
        return Match(tier: .scattered, score: score, offsets: offsets)
    }

    /// Each typed word at the start of a word of the text ("ret bud" in "Retry budget"); a word found whole scores more than a
    /// prefix, the earliest place first.
    private static func words(_ words: [[Character]], in hay: [Character]) -> Match? {
        var offsets: Set<Int> = []
        var score = 0
        for word in words {
            guard word.count <= hay.count,
                  let start = (0...(hay.count - word.count)).first(where: { start in
                      (start == 0 || isBoundary(hay[start - 1])) && hay[start..<(start + word.count)].elementsEqual(word)
                  }) else { return nil }
            let end = start + word.count
            score += word.count * 20 + (end == hay.count || isBoundary(hay[end]) ? 40 : 0) - start
            offsets.formUnion(start..<end)
        }
        return Match(tier: .words, score: score - hay.count / 4, offsets: offsets.sorted())
    }

    /// Where the query sits whole in the text, first.
    private static func contiguous(_ needle: [Character], in hay: [Character]) -> [Int]? {
        guard !needle.isEmpty, needle.count <= hay.count else { return nil }
        let start = (0...(hay.count - needle.count)).first { hay[$0..<($0 + needle.count)].elementsEqual(needle) }
        return start.map { Array($0..<($0 + needle.count)) }
    }

    /// Each query character in order: the next character first, then (optionally) a word start, then any.
    private static func scan(_ needle: [Character], in hay: [Character], preferWordStarts: Bool) -> [Int]? {
        var offsets: [Int] = []
        var index = 0
        for char in needle {
            let next = !offsets.isEmpty && index < hay.count && hay[index] == char ? index : nil
            let wordStart = preferWordStarts
                ? hay.indices[index...].first { hay[$0] == char && ($0 == 0 || isBoundary(hay[$0 - 1])) }
                : nil
            guard let found = next ?? wordStart ?? hay[index...].firstIndex(of: char) else { return nil }
            offsets.append(found)
            index = found + 1
        }
        return offsets
    }

    private static func fold(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US_POSIX"))
    }

    private static func isBoundary(_ char: Character) -> Bool {
        char == " " || char == "-" || char == "_" || char == "/" || char == ":" || char == "." || char == "#"
    }
}

/// Quick Open's lists: a top hit, then each kind's best few, kinds ordered by their best.
public enum QuickRank {
    public struct Group<Item, Kind> {
        public var kind: Kind
        public var items: [Item]
        /// How many more the kind has past those shown.
        public var more: Int
    }

    /// `items` in their order within a kind (ties keep it), `kinds` the order of kinds whose best ranks alike. With `topHit`,
    /// the best item of all comes out first and leaves its kind; a kind shows `perKind`, the `expanded` one up to `most`.
    public static func arrange<Item, Kind: Hashable>(_ items: [Item], kinds: [Kind], kind: (Item) -> Kind, rank: (Item) -> Int,
                                                     perKind: Int, topHit: Bool, expanded: Kind? = nil,
                                                     most: Int = 50) -> (top: Item?, groups: [Group<Item, Kind>]) {
        let ranked = items.enumerated().map { (offset: $0.offset, item: $0.element, kind: kind($0.element), rank: rank($0.element)) }
        let order = Dictionary(kinds.enumerated().map { ($1, $0) }, uniquingKeysWith: { first, _ in first })
        let sorted = ranked.sorted { ($0.rank, -(order[$0.kind] ?? .max), -$0.offset) > ($1.rank, -(order[$1.kind] ?? .max), -$1.offset) }
        let top = topHit ? sorted.first : nil
        var groups: [(group: Group<Item, Kind>, best: Int)] = []
        for each in kinds {
            let all = sorted.filter { $0.kind == each && $0.offset != top?.offset }
            guard let first = all.first else { continue }
            let shown = each == expanded ? max(perKind, most) : perKind
            groups.append((Group(kind: each, items: all.prefix(shown).map(\.item), more: max(all.count - shown, 0)), first.rank))
        }
        // Typed, the kind with the best match comes first; at rest, the kinds' own order.
        guard topHit else { return (nil, groups.map(\.group)) }
        let ordered = groups.enumerated().sorted { ($0.element.best, -$0.offset) > ($1.element.best, -$1.offset) }
        return (top?.item, ordered.map(\.element.group))
    }
}

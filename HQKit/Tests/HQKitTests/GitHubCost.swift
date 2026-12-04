import Foundation
@testable import HQKit

extension GitHubQuery {
    /// Points one poll may cost, by GitHub's formula (`points(_:)`): it measured 9 on 2026-12-01.
    static let pollBudget = 10

    /// The points GitHub charges a query, by its documented formula: each connection's requests, every parent assumed
    /// full (`first`/`last`), summed, divided by 100 and rounded, at least 1. A connection asked twice counts twice, as GitHub does.
    static func points(_ query: String) -> Int {
        var reader = QueryReader(query)
        let root = reader.document()
        var requests = 0
        func walk(_ node: QueryReader.Node, _ parents: Int) {
            for child in node.children {
                if let limit = child.limit {
                    requests += parents
                    walk(child, parents * limit)
                } else {
                    walk(child, parents)
                }
            }
        }
        walk(root, 1)
        return max(1, Int((Double(requests) / 100).rounded()))
    }
}

/// Reads the GraphQL HQ writes into one tree of fields, fragments spread in place.
struct QueryReader {
    final class Node {
        var children: [Node] = []
        /// Its `first` or `last`: a connection.
        var limit: Int?
    }

    indirect enum Selection {
        case field(limit: Int?, [Selection])
        case spread(String)
        case inline([Selection])
    }

    private let text: [Character]
    private var at = 0

    init(_ query: String) { text = Array(query) }

    /// Its operations' fields, each fragment spread where it's used.
    mutating func document() -> Node {
        var operations: [[Selection]] = []
        var fragments: [String: [Selection]] = [:]
        while true {
            skip()
            guard at < text.count else { break }
            switch name() {
            case "fragment":
                let fragment = name()
                _ = name() // on
                _ = name() // its type
                fragments[fragment] = selections()
            case "query":
                if peek() != "{" { _ = name() }
                operations.append(selections())
            default:
                at = text.count
            }
        }
        let root = Node()
        func add(_ list: [Selection], to node: Node, depth: Int) {
            guard depth < 32 else { return }
            for selection in list {
                switch selection {
                case let .field(limit, children):
                    let child = Node()
                    child.limit = limit
                    node.children.append(child)
                    add(children, to: child, depth: depth + 1)
                case let .spread(fragment): add(fragments[fragment] ?? [], to: node, depth: depth + 1)
                case let .inline(children): add(children, to: node, depth: depth + 1)
                }
            }
        }
        for operation in operations { add(operation, to: root, depth: 0) }
        return root
    }

    private mutating func selections() -> [Selection] {
        skip()
        guard peek() == "{" else { return [] }
        at += 1
        var list: [Selection] = []
        while true {
            skip()
            guard at < text.count else { return list }
            if peek() == "}" {
                at += 1
                return list
            }
            if text[at...].starts(with: "...") {
                at += 3
                skip()
                let word = name()
                if word == "on" {
                    _ = name()
                    list.append(.inline(selections()))
                } else {
                    list.append(.spread(word))
                }
                continue
            }
            let field = name()
            guard !field.isEmpty else {
                at += 1
                continue
            }
            skip()
            if peek() == ":" {
                at += 1
                _ = name() // the field an alias names
                skip()
            }
            var arguments = ""
            if peek() == "(" { arguments = argumentText() }
            let limit = arguments.firstMatch(of: /(?:first|last):\s*(\d+)/).flatMap { Int($0.1) }
            skip()
            let children = peek() == "{" ? selections() : []
            list.append(.field(limit: limit, children))
        }
    }

    /// `(…)` whole, strings included.
    private mutating func argumentText() -> String {
        let start = at
        var depth = 0
        var inString = false
        while at < text.count {
            let character = text[at]
            at += 1
            if inString {
                if character == "\\" { at += 1 } else if character == "\"" { inString = false }
            } else if character == "\"" {
                inString = true
            } else if character == "(" {
                depth += 1
            } else if character == ")" {
                depth -= 1
                if depth == 0 { break }
            }
        }
        return String(text[start..<at])
    }

    private mutating func name() -> String {
        skip()
        let start = at
        while at < text.count, text[at].isLetter || text[at].isNumber || text[at] == "_" { at += 1 }
        return String(text[start..<at])
    }

    private mutating func skip() {
        while at < text.count, text[at].isWhitespace || text[at] == "," { at += 1 }
    }

    private func peek() -> Character? { at < text.count ? text[at] : nil }
}

import Foundation

struct WordContext: Equatable, Sendable {
    let prefix: String
    let previous: String

    init(_ before: String?) {
        guard let before else {
            prefix = ""
            previous = ""
            return
        }
        let context = before.suffix(180)
        prefix = String(context.reversed().prefix(while: Self.isWord).reversed())
        let preceding = context.dropLast(prefix.count)
        let separator = preceding.reversed().prefix { !Self.isWord($0) }
        if separator.contains(where: { ".!?\n\r".contains($0) }) {
            previous = ""
        } else {
            previous = String(preceding.dropLast(separator.count).reversed()
                .prefix(while: Self.isWord).reversed())
        }
    }

    static func key(_ value: String) -> String {
        value.replacingOccurrences(of: "’", with: "'").lowercased()
            .precomposedStringWithCanonicalMapping
    }

    private static func isWord(_ character: Character) -> Bool {
        character.isLetter || character == "'" || character == "’"
    }
}

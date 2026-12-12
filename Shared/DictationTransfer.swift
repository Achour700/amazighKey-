import Foundation

enum DictationTransfer {
    private struct Draft: Codable {
        let text: String
        let date: Date
    }

    static func send(_ text: String) throws {
        try SharedContainer.write(Draft(text: String(text.prefix(8_000)), date: Date()), to: file())
    }

    static func current() -> String? {
        guard let draft = try? SharedContainer.read(Draft.self, from: file()),
              Date().timeIntervalSince(draft.date) < 15 * 60, !draft.text.isEmpty else { return nil }
        return draft.text
    }

    private static func file() throws -> URL {
        try SharedContainer.directory("Dictation").appendingPathComponent("draft.json")
    }
}

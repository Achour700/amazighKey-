import Foundation

enum SharedContainer {
    static let identifier = "group.com.amazighkey.shared"

    static func directory(_ name: String) throws -> URL {
        guard let container = FileManager.default.containerURL(
            forSecurityApplicationGroupIdentifier: identifier
        ) else { throw CocoaError(.fileNoSuchFile) }
        let directory = container.appendingPathComponent(name, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }

    static func write<Value: Encodable>(_ value: Value, to url: URL) throws {
        try JSONEncoder().encode(value).write(to: url, options: [
            .atomic, .completeFileProtectionUntilFirstUserAuthentication
        ])
    }

    static func read<Value: Decodable>(_ type: Value.Type, from url: URL) throws -> Value {
        try JSONDecoder().decode(type, from: Data(contentsOf: url))
    }
}

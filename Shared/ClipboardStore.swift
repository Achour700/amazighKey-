import Foundation
import UniformTypeIdentifiers

struct ClipItem: Codable, Identifiable, Sendable {
    enum Kind: String, Codable, Sendable {
        case text, url, image
    }

    let id: UUID
    let createdAt: Date
    let kind: Kind
    let text: String?
    let type: String?

    var originalName: String { "\(id.uuidString).original" }
    var thumbnailName: String { "\(id.uuidString).thumbnail.jpg" }
}

enum ClipboardStore {
    static let capacity = 30
    static let maximumImageBytes = 8 * 1024 * 1024

    static func items() -> [ClipItem] {
        guard let root = try? directory(),
              let entries = try? SharedContainer.read([ClipItem].self, from: manifest(in: root)) else {
            return []
        }
        return entries
    }

    static func addText(_ text: String, kind: ClipItem.Kind) throws {
        let text = String(text.prefix(8_000))
        guard !text.isEmpty else { return }
        var entries = items()
        guard entries.first?.text != text || entries.first?.kind != kind else { return }
        entries.insert(ClipItem(id: UUID(), createdAt: Date(), kind: kind, text: text, type: nil), at: 0)
        try save(entries, in: directory())
    }

    static func addImage(_ original: Data, thumbnail: Data, type: UTType) throws {
        guard original.count <= maximumImageBytes else { throw CocoaError(.fileWriteOutOfSpace) }
        let root = try directory()
        var entries = items()
        if let latest = entries.first, latest.type == type.identifier,
           (try? Data(contentsOf: root.appendingPathComponent(latest.originalName), options: .mappedIfSafe)) == original {
            return
        }
        let item = ClipItem(id: UUID(), createdAt: Date(), kind: .image, text: nil, type: type.identifier)
        let originalURL = root.appendingPathComponent(item.originalName)
        let thumbnailURL = root.appendingPathComponent(item.thumbnailName)
        do {
            let options: Data.WritingOptions = [.atomic, .completeFileProtectionUntilFirstUserAuthentication]
            try original.write(to: originalURL, options: options)
            try thumbnail.write(to: thumbnailURL, options: options)
            entries.insert(item, at: 0)
            try save(entries, in: root)
        } catch {
            try? FileManager.default.removeItem(at: originalURL)
            try? FileManager.default.removeItem(at: thumbnailURL)
            throw error
        }
    }

    static func thumbnailURL(for item: ClipItem) -> URL? {
        (try? directory())?.appendingPathComponent(item.thumbnailName)
    }

    static func original(for item: ClipItem) throws -> Data {
        let url = try directory().appendingPathComponent(item.originalName)
        let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
        guard (1...maximumImageBytes).contains(size) else { throw CocoaError(.fileReadTooLarge) }
        return try Data(contentsOf: url, options: .mappedIfSafe)
    }

    static func clear() throws { try save([], in: directory()) }

    private static func directory() throws -> URL { try SharedContainer.directory("Clipboard") }

    private static func manifest(in root: URL) -> URL { root.appendingPathComponent("items.json") }

    private static func save(_ entries: [ClipItem], in root: URL) throws {
        let kept = Array(entries.prefix(capacity))
        try SharedContainer.write(kept, to: manifest(in: root))
        let names = Set(kept.filter { $0.kind == .image }.flatMap { [$0.originalName, $0.thumbnailName] })
        let files = (try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? []
        for file in files where file.lastPathComponent != "items.json" && !names.contains(file.lastPathComponent) {
            try? FileManager.default.removeItem(at: file)
        }
    }
}

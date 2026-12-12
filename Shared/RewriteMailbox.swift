import CoreFoundation
import Foundation

enum RewriteOperation: String, Codable, CaseIterable, Identifiable, Sendable {
    case correct, punctuate, rephrase

    var id: String { rawValue }

    var title: String {
        switch self {
        case .correct: "Corriger"
        case .punctuate: "Ponctuer"
        case .rephrase: "Reformuler"
        }
    }

    var instruction: String {
        switch self {
        case .correct: "Corrige seulement l’orthographe et la grammaire."
        case .punctuate: "Corrige seulement la ponctuation et les majuscules."
        case .rephrase: "Reformule pour améliorer la clarté sans changer le sens ni la langue."
        }
    }
}

struct RewriteRequest: Codable, Identifiable, Sendable {
    let id: UUID
    let createdAt: Date
    let operation: RewriteOperation
    let text: String

    enum CodingKeys: String, CodingKey { case id, createdAt, operation, text }

    init(operation: RewriteOperation, text: String) {
        id = UUID()
        createdAt = Date()
        self.operation = operation
        self.text = text
    }

    init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decode(UUID.self, forKey: .id)
        createdAt = try values.decode(Date.self, forKey: .createdAt)
        operation = try values.decode(RewriteOperation.self, forKey: .operation)
        text = try values.decode(String.self, forKey: .text)
    }
}

struct RewriteResponse: Codable, Sendable {
    let id: UUID
    let text: String
    let notice: String?
}

enum RewriteMailbox {
    static let requestSignal = "com.amazighkey.shared.rewrite.request"
    static let responseSignal = "com.amazighkey.shared.rewrite.response"
    static let lifetime: TimeInterval = 10 * 60
    static let maximumLength = 600

    static func send(_ request: RewriteRequest) throws {
        let directory = try SharedContainer.directory("RewriteRequests")
        try SharedContainer.write(request, to: file(request.id, in: directory))
        signal(requestSignal)
    }

    static func pending() throws -> [RewriteRequest] {
        let directory = try SharedContainer.directory("RewriteRequests")
        let files = try FileManager.default.contentsOfDirectory(
            at: directory, includingPropertiesForKeys: nil, options: .skipsHiddenFiles
        )
        return files.filter { $0.pathExtension == "json" }.compactMap { url in
            guard let request = try? SharedContainer.read(RewriteRequest.self, from: url),
                  url.deletingPathExtension().lastPathComponent == request.id.uuidString,
                  Date().timeIntervalSince(request.createdAt) < lifetime,
                  request.text.count <= maximumLength, !request.text.isEmpty else {
                try? FileManager.default.removeItem(at: url)
                return nil
            }
            return request
        }.sorted { $0.createdAt < $1.createdAt }
    }

    static func reply(_ response: RewriteResponse) throws {
        let directory = try SharedContainer.directory("RewriteResponses")
        try SharedContainer.write(response, to: file(response.id, in: directory))
        let requests = try SharedContainer.directory("RewriteRequests")
        try? FileManager.default.removeItem(at: file(response.id, in: requests))
        signal(responseSignal)
        pruneResponses(in: directory)
    }

    static func takeResponse(id: UUID) -> RewriteResponse? {
        guard let directory = try? SharedContainer.directory("RewriteResponses") else { return nil }
        let url = file(id, in: directory)
        guard let response = try? SharedContainer.read(RewriteResponse.self, from: url),
              response.id == id else { return nil }
        try? FileManager.default.removeItem(at: url)
        return response
    }

    @MainActor
    static func registerDarwinBridge() {
        _ = registration
    }

    @MainActor
    private static let registration: Void = {
        let observer = Unmanaged.passUnretained(NotificationCenter.default).toOpaque()
        let center = CFNotificationCenterGetDarwinNotifyCenter()
        for name in [requestSignal, responseSignal] {
            CFNotificationCenterAddObserver(
                center, observer, relayDarwinNotification, name as CFString, nil, .deliverImmediately
            )
        }
    }()

    private static func signal(_ name: String) {
        CFNotificationCenterPostNotification(
            CFNotificationCenterGetDarwinNotifyCenter(),
            CFNotificationName(name as CFString), nil, nil, true
        )
    }

    private static func file(_ id: UUID, in directory: URL) -> URL {
        directory.appendingPathComponent(id.uuidString).appendingPathExtension("json")
    }

    private static func pruneResponses(in directory: URL) {
        let files = (try? FileManager.default.contentsOfDirectory(
            at: directory, includingPropertiesForKeys: [.contentModificationDateKey]
        )) ?? []
        for url in files where url.pathExtension == "json" {
            let modified = try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
            if let modified, Date().timeIntervalSince(modified) > lifetime {
                try? FileManager.default.removeItem(at: url)
            }
        }
    }
}

private func relayDarwinNotification(
    _ center: CFNotificationCenter?, _ observer: UnsafeMutableRawPointer?,
    _ name: CFNotificationName?, _ object: UnsafeRawPointer?, _ userInfo: CFDictionary?
) {
    guard let name else { return }
    let signal = Notification.Name(name.rawValue as String)
    DispatchQueue.main.async {
        NotificationCenter.default.post(name: signal, object: nil)
    }
}

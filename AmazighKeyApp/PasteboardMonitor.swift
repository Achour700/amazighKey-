import ImageIO
import Observation
import UIKit
import UniformTypeIdentifiers

@MainActor
@Observable
final class PasteboardMonitor {
    private(set) var count = 0
    private(set) var notice: String?
    private var lastChange: Int?

    func refresh() { count = ClipboardStore.items().count }

    func setMonitoring(_ enabled: Bool) {
        lastChange = enabled ? UIPasteboard.general.changeCount : nil
    }

    func monitorForeground() async {
        while !Task.isCancelled {
            let current = UIPasteboard.general.changeCount
            if let lastChange, current != lastChange {
                self.lastChange = current
                importCurrent()
            }
            do { try await Task.sleep(for: .seconds(1)) }
            catch { return }
        }
    }

    func importCurrent() {
        let pasteboard = UIPasteboard.general
        notice = nil
        do {
            if pasteboard.hasImages {
                try importImage(from: pasteboard)
            } else if let url = pasteboard.url {
                try ClipboardStore.addText(url.absoluteString, kind: .url)
            } else if let text = pasteboard.string {
                try ClipboardStore.addText(text, kind: .text)
            } else {
                notice = "Aucun texte, lien ou image accessible."
            }
            refresh()
        } catch {
            notice = "Import impossible. La taille maximale d’une image est de 8 Mio."
        }
    }

    func clear() {
        do {
            try ClipboardStore.clear()
            notice = nil
            refresh()
        } catch {
            notice = "Impossible d’effacer l’historique."
        }
    }

    private func importImage(from pasteboard: UIPasteboard) throws {
        if let data = pasteboard.data(forPasteboardType: UTType.png.identifier),
           let thumbnail = Self.thumbnail(data, expectedType: .png) {
            try ClipboardStore.addImage(data, thumbnail: thumbnail, type: .png)
            return
        }
        if let data = pasteboard.data(forPasteboardType: UTType.jpeg.identifier),
           let thumbnail = Self.thumbnail(data, expectedType: .jpeg) {
            try ClipboardStore.addImage(data, thumbnail: thumbnail, type: .jpeg)
            return
        }
        guard let image = pasteboard.image else { throw CocoaError(.fileReadCorruptFile) }
        let isOpaque: Bool
        switch image.cgImage?.alphaInfo {
        case .none?, .noneSkipFirst?, .noneSkipLast?: isOpaque = true
        default: isOpaque = false
        }
        let type: UTType = isOpaque ? .jpeg : .png
        let data = isOpaque ? image.jpegData(compressionQuality: 0.9) : image.pngData()
        guard let data, let thumbnail = Self.thumbnail(data, expectedType: type) else {
            throw CocoaError(.fileReadCorruptFile)
        }
        try ClipboardStore.addImage(data, thumbnail: thumbnail, type: type)
    }

    private static func thumbnail(_ data: Data, expectedType: UTType) -> Data? {
        guard data.count <= ClipboardStore.maximumImageBytes,
              let source = CGImageSourceCreateWithData(data as CFData, [
                kCGImageSourceShouldCache: false
              ] as CFDictionary),
              let type = CGImageSourceGetType(source), type as String == expectedType.identifier,
              let thumbnail = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: 300
              ] as CFDictionary) else { return nil }
        return UIImage(cgImage: thumbnail).jpegData(compressionQuality: 0.68)
    }
}

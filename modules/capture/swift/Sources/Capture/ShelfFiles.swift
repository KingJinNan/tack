import AppKit
import ImageIO
import UniformTypeIdentifiers

// Use real files for Finder, web upload fields and apps that read the URL
// after the drag session ends. Each drag owns an independent directory.
final class ShelfFiles {
    private static let prefix = "Tack-Shelf-"
    let directory: URL
    let urls: [URL]
    @MainActor var writers: [NSPasteboardItem] {
        urls.map { url in
            let item = NSPasteboardItem()
            item.setString(url.absoluteString, forType: .fileURL)
            // Some drop targets only accept image data. Map the already encoded
            // file so this path does not render or compress the image again.
            if let data = try? Data(contentsOf: url, options: .mappedIfSafe) {
                item.setData(data, forType: .png)
            }
            return item
        }
    }

    init(images: [CGImage], root: URL = FileManager.default.temporaryDirectory) throws {
        let folder = root.appendingPathComponent(Self.prefix + UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false,
                                               attributes: [.posixPermissions: 0o700])
        do {
            let stamp = String(UUID().uuidString.prefix(8))
            urls = try images.enumerated().map { index, image in
                let url = folder.appendingPathComponent("Tack-\(stamp)-\(index + 1).png")
                guard let writer = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)
                else { throw CocoaError(.fileWriteUnknown) }
                CGImageDestinationAddImage(writer, image, nil)
                guard CGImageDestinationFinalize(writer) else { throw CocoaError(.fileWriteUnknown) }
                return url
            }
            directory = folder
        } catch {
            try? FileManager.default.removeItem(at: folder)
            throw error
        }
    }

    func finish(accepted: Bool) {
        let folder = directory
        if accepted {
            DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 300) {
                try? FileManager.default.removeItem(at: folder)
            }
        } else {
            try? FileManager.default.removeItem(at: folder)
        }
    }

    // Recover files left behind by a process exit during the grace period.
    static func prune(root: URL = FileManager.default.temporaryDirectory, now: Date = Date()) {
        let keys: Set<URLResourceKey> = [.isDirectoryKey, .isSymbolicLinkKey, .creationDateKey]
        guard let entries = try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: Array(keys))
        else { return }
        for url in entries where url.lastPathComponent.hasPrefix(prefix) {
            guard UUID(uuidString: String(url.lastPathComponent.dropFirst(prefix.count))) != nil,
                  let values = try? url.resourceValues(forKeys: keys),
                  values.isDirectory == true, values.isSymbolicLink == false,
                  let date = values.creationDate, now.timeIntervalSince(date) > 3600 else { continue }
            try? FileManager.default.removeItem(at: url)
        }
    }
}

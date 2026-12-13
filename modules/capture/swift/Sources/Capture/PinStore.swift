import Foundation
import ImageIO
import UniformTypeIdentifiers

// All file operations run in order, including deletion and a subsequent re-enable.
struct PinStore {
    private static let io = DispatchQueue(label: "dev.sgaxun.tack.capture.pins", qos: .utility)
    let directory: URL

    init(directory: URL = URL.applicationSupportDirectory.appending(path: "Tack/Capture/Pins")) {
        self.directory = directory
    }

    private func file(_ id: UUID, _ ext: String) -> URL {
        directory.appendingPathComponent(id.uuidString).appendingPathExtension(ext)
    }

    func load(_ completion: @escaping @MainActor ([(PinState, CGImage)]) -> Void) {
        Self.io.async {
            let files = (try? FileManager.default.contentsOfDirectory(at: directory,
                includingPropertiesForKeys: nil)) ?? []
            let pins: [(PinState, CGImage)] = files.compactMap { url in
                guard url.pathExtension == "json",
                      let id = UUID(uuidString: url.deletingPathExtension().lastPathComponent),
                      let data = try? Data(contentsOf: url),
                      let state = try? JSONDecoder().decode(PinState.self, from: data),
                      state.id == id, state.valid,
                      let source = CGImageSourceCreateWithURL(file(id, "png") as CFURL, nil),
                      let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return nil }
                return (state, image)
            }
            DispatchQueue.main.async { completion(pins) }
        }
    }

    func save(_ state: PinState, image: CGImage) {
        Self.io.async {
            do {
                let manager = FileManager.default
                try manager.createDirectory(at: directory, withIntermediateDirectories: true,
                                            attributes: [.posixPermissions: 0o700])
                let url = file(state.id, "png")
                if !manager.fileExists(atPath: url.path) {
                    let data = NSMutableData()
                    guard let dest = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil)
                    else { throw CocoaError(.fileWriteUnknown) }
                    CGImageDestinationAddImage(dest, image, nil)
                    guard CGImageDestinationFinalize(dest) else { throw CocoaError(.fileWriteUnknown) }
                    try (data as Data).write(to: url, options: .atomic)
                }
                try JSONEncoder().encode(state).write(to: file(state.id, "json"), options: .atomic)
            } catch {
                NSLog("Tack pin save failed: %@", error.localizedDescription)
            }
        }
    }

    func remove(_ id: UUID? = nil) {
        Self.io.async {
            let urls = id.map { [file($0, "json"), file($0, "png")] } ?? [directory]
            for url in urls where FileManager.default.fileExists(atPath: url.path) {
                do { try FileManager.default.removeItem(at: url) }
                catch CocoaError.fileNoSuchFile { }
                catch { NSLog("Tack pin removal failed: %@", error.localizedDescription) }
            }
        }
    }

    func flush() {
        Self.io.sync {}
    }
}

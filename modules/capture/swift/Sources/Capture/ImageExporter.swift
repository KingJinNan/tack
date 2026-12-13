import AppKit
import ImageIO
import UniformTypeIdentifiers

enum ImageExporter {
    static func bordered(_ image: CGImage, radius: CGFloat = 0) -> CGImage {
        let w = image.width, h = image.height
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue |
                                    CGBitmapInfo.byteOrder32Little.rawValue) else { return image }
        let bounds = CGRect(x: 0, y: 0, width: w, height: h)
        ctx.setBlendMode(.copy)
        ctx.draw(image, in: bounds)
        ctx.setBlendMode(.normal)
        ctx.setStrokeColor(gray: 0.5, alpha: 0.7)
        let inset = bounds.insetBy(dx: 0.5, dy: 0.5)
        let corner = max(0, radius - 0.5)
        ctx.addPath(CGPath(roundedRect: inset, cornerWidth: corner, cornerHeight: corner, transform: nil))
        ctx.strokePath()
        return ctx.makeImage() ?? image
    }

    @MainActor static func clipboardImage(from board: NSPasteboard = .general) -> CGImage? {
        for type in [NSPasteboard.PasteboardType.png, .tiff] {
            if let data = board.data(forType: type),
               let src = CGImageSourceCreateWithData(data as CFData, nil),
               let image = CGImageSourceCreateImageAtIndex(src, 0, nil) { return image }
        }
        return NSImage(pasteboard: board)?.cgImage(forProposedRect: nil, context: nil, hints: nil)
    }

    @MainActor static func copy(_ image: CGImage, to board: NSPasteboard = .general) -> Bool {
        board.clearContents()
        return board.writeObjects([NSImage(cgImage: image, size: .zero)])
    }

    static func baseName(_ options: Options, date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd_HH.mm.ss"
        return options.prefix + "_" + formatter.string(from: date)
    }

    static func save(_ image: CGImage, options: Options, date: Date = Date(), to chosen: URL? = nil) throws -> URL {
        let jpeg = options.format == "jpeg"
        let type: UTType = jpeg ? .jpeg : .png
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, type.identifier as CFString, 1, nil)
        else { throw CocoaError(.fileWriteUnknown) }
        let properties: [CFString: Any] = jpeg ? [
            kCGImageDestinationLossyCompressionQuality: Double(options.quality) / 100,
            kCGImageDestinationBackgroundColor: CGColor(gray: 1, alpha: 1)
        ] : [:]
        CGImageDestinationAddImage(destination, image, properties as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { throw CocoaError(.fileWriteUnknown) }
        if let chosen {
            try (data as Data).write(to: chosen, options: .atomic)
            return chosen
        }
        let dir = URL(fileURLWithPath: (options.directory as NSString).expandingTildeInPath, isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let name = baseName(options, date: date)
        for index in 0..<10000 {
            let suffix = index == 0 ? "" : "_\(index)"
            let url = dir.appendingPathComponent(name + suffix).appendingPathExtension(jpeg ? "jpg" : "png")
            do {
                try (data as Data).write(to: url, options: .withoutOverwriting)
                return url
            } catch CocoaError.fileWriteFileExists { continue }
        }
        throw CocoaError(.fileWriteFileExists)
    }
}

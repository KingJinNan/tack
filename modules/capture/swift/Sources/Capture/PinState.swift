import AppKit
import CoreImage

// Apply rotation first, then mirror in screen coordinates. Keep the original PNG intact.
struct PinOrientation: Codable, Equatable {
    var quarterTurns = 0
    var mirrored = false

    mutating func rotate(clockwise: Bool) {
        quarterTurns = (quarterTurns + (clockwise != mirrored ? 1 : 3)) % 4
    }

    mutating func flip(vertical: Bool) {
        mirrored.toggle()
        if vertical { quarterTurns = (quarterTurns + 2) % 4 }
    }

    private static let context = CIContext()

    func render(_ image: CGImage) -> CGImage? {
        if self == PinOrientation() { return image }
        let rotation: [CGImagePropertyOrientation] = [.up, .right, .down, .left]
        guard rotation.indices.contains(quarterTurns) else { return nil }
        var result = CIImage(cgImage: image).oriented(rotation[quarterTurns])
        if mirrored { result = result.oriented(.upMirrored) }
        return Self.context.createCGImage(result, from: result.extent, format: .RGBA8,
            colorSpace: image.colorSpace?.model == .rgb ? image.colorSpace : CGColorSpaceCreateDeviceRGB())
    }
}

struct PinState: Codable {
    let id: UUID
    let baseSize: CGSize
    var origin: CGPoint
    var scale: CGFloat
    var opacity: CGFloat
    var locked = false
    var passthrough = false
    var floating = true
    var border: Bool?
    var borderColor: String?
    var borderPixels: Int?
    var snap: Bool?
    var rounded: Bool?
    var shadow: Bool?
    var orientation: PinOrientation?
    private var beforeThumbnail: CGFloat?
    private var beforeOriginal: CGFloat?

    var isThumbnail: Bool { beforeThumbnail != nil }

    var frame: CGRect {
        let rotated = (orientation?.quarterTurns ?? 0) % 2 != 0
        return CGRect(x: origin.x, y: origin.y,
                      width: (rotated ? baseSize.height : baseSize.width) * scale,
                      height: (rotated ? baseSize.width : baseSize.height) * scale)
    }

    var valid: Bool {
        (0...3).contains(orientation?.quarterTurns ?? 0) &&
        baseSize.width > 0 && baseSize.height > 0 &&
        (0.1...1).contains(opacity) && (0.05...10).contains(scale) &&
        !frame.isEmpty && frame.width.isFinite && frame.height.isFinite &&
        frame.minX.isFinite && frame.minY.isFinite && frame.maxX.isFinite && frame.maxY.isFinite
    }

    init(size: CGSize, center: CGPoint, scale: CGFloat, opacity: CGFloat) {
        id = UUID()
        baseSize = size
        origin = CGPoint(x: center.x - size.width / 2, y: center.y - size.height / 2)
        self.scale = 1
        self.opacity = min(1, max(0.1, opacity))
        zoom(to: scale, around: center)
    }

    mutating func unlock() {
        locked = false
        passthrough = false
    }

    mutating func zoom(to value: CGFloat, around anchor: CGPoint) {
        beforeThumbnail = nil
        if scale != 1 { beforeOriginal = scale }
        let next = min(10, max(0.05, value))
        let factor = next / scale
        origin = CGPoint(x: anchor.x + (origin.x - anchor.x) * factor,
                         y: anchor.y + (origin.y - anchor.y) * factor)
        scale = next
    }

    mutating func toggleSize(thumbnail: Bool) {
        guard !locked else { return }
        let center = CGPoint(x: frame.midX, y: frame.midY)
        if thumbnail {
            if let previous = beforeThumbnail {
                let original = beforeOriginal
                zoom(to: previous, around: center)
                beforeOriginal = original
            } else {
                let previous = scale
                zoom(to: min(scale / 2, 160 / max(baseSize.width, baseSize.height)), around: center)
                beforeThumbnail = previous
            }
        } else {
            zoom(to: scale == 1 ? beforeOriginal ?? 1 : 1, around: center)
        }
    }

    mutating func orient(_ value: PinOrientation) {
        let old = frame
        orientation = value
        origin = CGPoint(x: old.midX - frame.width / 2, y: old.midY - frame.height / 2)
    }

    mutating func scroll(amount: CGFloat, command: Bool, swapped: Bool, anchor: CGPoint) {
        if command != swapped {
            opacity = min(1, max(0.1, opacity + amount))
        } else if !locked {
            zoom(to: scale * exp(amount), around: anchor)
        }
    }

    // Preserve intentional straddling, including displays left of or below the main one.
    mutating func recover(on screens: [CGRect], fallback: CGRect) {
        let rect = frame
        guard !screens.contains(where: {
            let visible = rect.intersection($0)
            return !visible.isNull && visible.width >= min(32, rect.width)
                && visible.height >= min(32, rect.height)
        }) else { return }
        origin = CGPoint(x: fallback.midX - rect.width / 2, y: fallback.midY - rect.height / 2)
    }
}

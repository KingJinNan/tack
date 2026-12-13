import AppKit

// A selection can be exported unchanged, or replaced by a newly rendered
// annotation bitmap. Only the exact source and effects may reuse a result.
struct SelectionOutput: Equatable {
    let image: CGImage
    let radius: CGFloat
    let shadowScale: CGFloat?
    let border: Bool

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.image === rhs.image && lhs.radius == rhs.radius &&
            lhs.shadowScale == rhs.shadowScale && lhs.border == rhs.border
    }

    func render() -> CGImage? {
        guard var result = SelectionGeometry.rounded(image, radius: radius) else { return nil }
        if let shadowScale {
            guard let shaded = SelectionGeometry.shadow(result, scale: shadowScale) else { return nil }
            result = shaded
        }
        return border ? ImageExporter.bordered(result, radius: radius) : result
    }
}

@MainActor
final class SelectionOutputCache {
    private var task: Task<Void, Never>?
    private var cached: (SelectionOutput, CGImage)?

    func clear() {
        task?.cancel()
        task = nil
        cached = nil
    }

    func prepare(_ output: SelectionOutput) {
        clear()
        guard output.border || output.radius > 0 || output.shadowScale != nil,
              output.image.bytesPerRow * output.image.height <= 64 * 1024 * 1024 else { return }
        task = Task { [weak self] in
            // Avoid starting a full render for every tick of a moving slider.
            try? await Task.sleep(for: .milliseconds(20))
            guard !Task.isCancelled else { return }
            let image = await Task.detached(priority: .userInitiated) { output.render() }.value
            guard !Task.isCancelled, let image else { return }
            self?.cached = (output, image)
        }
    }

    func result(for output: SelectionOutput) -> CGImage? {
        if let cached, cached.0 == output { return cached.1 }
        return output.render()
    }
}

enum SelectionGeometry {
    // Quartz window frames and CGImage crops both measure y from the top.
    static func appKit(_ rect: CGRect, primaryTop: CGFloat) -> CGRect {
        CGRect(x: rect.minX, y: primaryTop - rect.maxY, width: rect.width, height: rect.height)
    }

    static func pixels(_ rect: CGRect, in bounds: CGRect, image: CGImage) -> CGRect {
        let area = rect.intersection(bounds)
        guard !area.isNull else { return .null }
        let sx = CGFloat(image.width) / bounds.width
        let sy = CGFloat(image.height) / bounds.height
        let x = ((area.minX - bounds.minX) * sx).rounded()
        let y = ((bounds.maxY - area.maxY) * sy).rounded()
        return CGRect(x: x, y: y,
                      width: ((area.maxX - bounds.minX) * sx).rounded() - x,
                      height: ((bounds.maxY - area.minY) * sy).rounded() - y)
    }

    static func move(_ rect: CGRect, dx: CGFloat, dy: CGFloat, in bounds: CGRect) -> CGRect {
        CGRect(x: min(max(rect.minX + dx, bounds.minX), bounds.maxX - rect.width),
               y: min(max(rect.minY + dy, bounds.minY), bounds.maxY - rect.height),
               width: rect.width, height: rect.height)
    }

    // Handle coordinates are fractions of the selection, including edge midpoints.
    static let handles: [CGPoint] = [
        .init(x: 0, y: 0), .init(x: 0.5, y: 0), .init(x: 1, y: 0),
        .init(x: 0, y: 0.5), .init(x: 1, y: 0.5),
        .init(x: 0, y: 1), .init(x: 0.5, y: 1), .init(x: 1, y: 1)
    ]

    static func point(_ handle: CGPoint, in rect: CGRect) -> CGPoint {
        CGPoint(x: rect.minX + rect.width * handle.x, y: rect.minY + rect.height * handle.y)
    }

    static func resize(_ rect: CGRect, handle: CGPoint, dx: CGFloat, dy: CGFloat,
                       in bounds: CGRect) -> CGRect {
        let left = handle.x == 0 ? min(rect.maxX - 1, max(bounds.minX, rect.minX + dx)) : rect.minX
        let right = handle.x == 1 ? max(rect.minX + 1, min(bounds.maxX, rect.maxX + dx)) : rect.maxX
        let bottom = handle.y == 0 ? min(rect.maxY - 1, max(bounds.minY, rect.minY + dy)) : rect.minY
        let top = handle.y == 1 ? max(rect.minY + 1, min(bounds.maxY, rect.maxY + dy)) : rect.maxY
        return CGRect(x: left, y: bottom, width: right - left, height: top - bottom)
    }

    static func loupe(at point: CGPoint, in bounds: CGRect) -> CGRect {
        let x = point.x - bounds.minX >= 134 ? point.x - 134 : point.x + 22
        let y = point.y - bounds.minY >= 170 ? point.y - 170 : point.y + 22
        return move(CGRect(x: x, y: y, width: 112, height: 148), dx: 0, dy: 0, in: bounds)
    }

    static func toolbar(_ size: CGSize, below rect: CGRect, in bounds: CGRect, live: Bool = false) -> CGRect {
        let area = bounds.insetBy(dx: 6, dy: 6)
        let lower = rect.minY - 7 - size.height
        let upper = rect.maxY + 10
        let y = lower >= area.minY ? lower : (upper + size.height <= area.maxY ? upper : rect.minY + 10)
        let x = live ? rect.maxX - size.width : max(rect.minX, rect.maxX - size.width)
        return move(CGRect(origin: CGPoint(x: x, y: y), size: size),
                    dx: 0, dy: 0, in: area)
    }

    static func rounded(_ image: CGImage, radius: CGFloat) -> CGImage? {
        guard radius > 0 else { return image }
        guard let context = CGContext(data: nil, width: image.width, height: image.height,
                                      bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        let rect = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        context.addPath(CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil))
        context.clip()
        context.draw(image, in: rect)
        return context.makeImage()
    }

    // Apply the shadow after rendering so a toggle never discards annotations.
    static func shadow(_ image: CGImage, scale: CGFloat) -> CGImage? {
        let padding = Int(ceil(32 * scale))
        guard let context = CGContext(data: nil, width: image.width + padding * 2,
                                      height: image.height + padding * 2, bitsPerComponent: 8,
                                      bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.setShadow(offset: CGSize(width: 0, height: -5 * scale), blur: 16 * scale,
                          color: CGColor(gray: 0, alpha: 0.42))
        context.draw(image, in: CGRect(x: padding, y: padding, width: image.width, height: image.height))
        return context.makeImage()
    }
}

import AppKit
import XCTest
import CoreGraphics
@testable import Capture

final class PinTests: XCTestCase {
    private let primary = CGRect(x: 0, y: 0, width: 1440, height: 900)
    private let left = CGRect(x: -1280, y: -100, width: 1280, height: 800)

    @MainActor func testPanelMenuAndCallbacks() throws {
        _ = NSApplication.shared
        let manager = PinManager()
        defer { manager.shutdown() }
        let image = try XCTUnwrap(CGContext(data: nil, width: 80, height: 50, bitsPerComponent: 8,
            bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)?.makeImage())
        let state = PinState(size: CGSize(width: 80, height: 50), center: .zero, scale: 1, opacity: 1)
        let pin = PinPanel(state: state, image: image, manager: manager)
        defer { pin.close() }
        manager.style(pin)
        var actions: [String] = []
        manager.onAction = { action, received, _ in
            XCTAssertTrue(received === image)
            actions.append(action)
        }
        let event = try XCTUnwrap(NSEvent.mouseEvent(with: .rightMouseDown, location: .zero, modifierFlags: [],
             timestamp: 0, windowNumber: pin.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
        let menu = try XCTUnwrap(pin.contentView?.menu(for: event))
        for (title, id) in [("边框颜色", "紫色"), ("边框宽度", "2px"), ("不透明度", "80"), ("尺寸", "size:50")] {
            let child = try XCTUnwrap(menu.item(withTitle: title)?.submenu)
            child.performActionForItem(at: try XCTUnwrap(child.items.firstIndex { $0.representedObject as? String == id }))
        }
        XCTAssertEqual(pin.state.borderColor, "紫色")
        XCTAssertEqual(pin.state.borderPixels, 2)
        XCTAssertEqual(pin.state.opacity, 0.8, accuracy: 0.001)
        XCTAssertEqual(pin.state.scale, 0.5, accuracy: 0.001)
        for id in ["copy", "save", "edit", "qr", "shadow", "rounded", "lock", "pass"] {
            let index = try XCTUnwrap(menu.items.firstIndex { $0.representedObject as? String == id })
            menu.performActionForItem(at: index)
        }
        XCTAssertEqual(actions, ["copy", "save", "edit", "qr"])
        XCTAssertTrue(pin.state.locked && pin.state.passthrough)
        XCTAssertEqual(pin.state.shadow, false)
        XCTAssertEqual(pin.state.rounded, true)
    }

    func testScrollModesAndLock() {
        for swapped in [false, true] {
            var pin = PinState(size: primary.size, center: .zero, scale: 1, opacity: 0.5)
            pin.scroll(amount: log(2), command: swapped, swapped: swapped, anchor: .zero)
            XCTAssertEqual(pin.scale, 2, accuracy: 0.0001)
            XCTAssertEqual(pin.opacity, 0.5)
            pin.scroll(amount: -1, command: !swapped, swapped: swapped, anchor: .zero)
            XCTAssertEqual(pin.opacity, 0.1)
            pin.locked = true
            let frame = pin.frame
            pin.scroll(amount: -1, command: swapped, swapped: swapped, anchor: .zero)
            pin.toggleSize(thumbnail: true)
            pin.toggleSize(thumbnail: false)
            XCTAssertEqual(pin.frame, frame)
        }
    }

    @MainActor func testPinShortcutsAndRotatedOutput() throws {
        _ = NSApplication.shared
        let manager = PinManager()
        defer { manager.shutdown() }
        func bitmap(_ width: Int, _ height: Int) throws -> CGContext {
            try XCTUnwrap(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        }
        let source = try bitmap(4, 2)
        source.setFillColor(CGColor(red: 1, green: 0, blue: 0, alpha: 1))
        source.fill(CGRect(x: 0, y: 1, width: 1, height: 1))
        let image = try XCTUnwrap(source.makeImage())
        let state = PinState(size: CGSize(width: 800, height: 400), center: .zero, scale: 0.75, opacity: 1)
        let pin = PinPanel(state: state, image: image, manager: manager)
        defer { pin.close() }
        let canvas = try XCTUnwrap(pin.contentView)
        for key in ["s", "z"] {
            let event = try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [],
                timestamp: 0, windowNumber: pin.windowNumber, context: nil, characters: key,
                charactersIgnoringModifiers: key, isARepeat: false, keyCode: key == "s" ? 1 : 6))
            canvas.keyDown(with: event)
            XCTAssertEqual(pin.state.frame.width, key == "s" ? 160 : 800, accuracy: 0.01)
            canvas.keyDown(with: event)
            XCTAssertEqual(pin.state.frame, state.frame)
        }
        let event = try XCTUnwrap(NSEvent.mouseEvent(with: .rightMouseDown, location: .zero, modifierFlags: [],
            timestamp: 0, windowNumber: pin.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
        let menu = try XCTUnwrap(canvas.menu(for: event))
        var output: CGImage?
        manager.onAction = { _, result, _ in output = result }
        for (action, x, y) in [("right", 1, 0), ("horizontal", 0, 0), ("vertical", 0, 3), ("right", 0, 0)] {
            for id in [action, "copy"] {
                let group = id == "copy" ? menu : try XCTUnwrap(menu.item(withTitle: "旋转与翻转")?.submenu)
                group.performActionForItem(at: try XCTUnwrap(group.items.firstIndex { $0.representedObject as? String == id }))
            }
            let result = try XCTUnwrap(output)
            XCTAssertEqual(pin.state.frame.width, CGFloat(result.width) * 150)
            XCTAssertEqual(pin.state.frame.midX, 0)
            XCTAssertEqual(pin.state.frame.midY, 0)
            let rendered = try bitmap(result.width, result.height)
            rendered.draw(result, in: CGRect(x: 0, y: 0, width: result.width, height: result.height))
            let bytes = try XCTUnwrap(rendered.data).assumingMemoryBound(to: UInt8.self)
            XCTAssertEqual(bytes[y * rendered.bytesPerRow + x * 4 + 3], 255, action)
        }
        XCTAssertTrue(output === image)
    }

    func testZoomKeepsGlobalAnchor() {
        var state = PinState(size: CGSize(width: 600, height: 300),
                             center: CGPoint(x: -400, y: 200), scale: 0.5, opacity: 0.65)
        XCTAssertEqual(state.frame, CGRect(x: -550, y: 125, width: 300, height: 150))
        state.zoom(to: 2, around: CGPoint(x: -500, y: 150))
        XCTAssertEqual(state.frame, CGRect(x: -700, y: 50, width: 1200, height: 600))
        XCTAssertEqual(state.opacity, 0.65)
    }

    func testCrossScreenAndDisconnect() {
        var state = PinState(size: CGSize(width: 320, height: 200),
                             center: CGPoint(x: 0, y: 150), scale: 1, opacity: 1)
        let original = state.frame
        state.recover(on: [left, primary], fallback: primary)
        XCTAssertEqual(state.frame, original)
        state.origin = CGPoint(x: -640, y: -80)
        state.recover(on: [left, primary], fallback: primary)
        XCTAssertEqual(state.origin, CGPoint(x: -640, y: -80))
        state.recover(on: [primary], fallback: primary)
        XCTAssertEqual(state.frame.midX, primary.midX)
        XCTAssertEqual(state.frame.midY, primary.midY)
    }

    func testUnlockPreservesAppearance() {
        var state = PinState(size: primary.size, center: .zero, scale: 0.6, opacity: 0.3)
        state.locked = true
        state.passthrough = true
        state.floating = false
        state.unlock()
        XCTAssertFalse(state.locked || state.passthrough || state.floating)
        XCTAssertEqual(state.scale, 0.6)
        XCTAssertEqual(state.opacity, 0.3)
        state.origin.x = .infinity
        XCTAssertFalse(state.valid)
    }

    func testStoreRoundTripAndDeletion() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let store = PinStore(directory: directory)
        defer {
            store.remove()
            store.flush()
        }
        let context = try XCTUnwrap(CGContext(data: nil, width: 32, height: 16, bitsPerComponent: 8,
            bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        let image = try XCTUnwrap(context.makeImage())
        var state = PinState(size: CGSize(width: 16, height: 8), center: .zero, scale: 1, opacity: 1)
        store.save(state, image: image)
        state.toggleSize(thumbnail: true)
        state.locked = true
        state.passthrough = true
        state.opacity = 0.5
        state.orient(PinOrientation(quarterTurns: 1, mirrored: true))
        store.save(state, image: image)
        store.flush()
        try Data("bad".utf8).write(to: directory.appendingPathComponent(UUID().uuidString + ".json"))
        let loaded = expectation(description: "restore valid pins only")
        store.load { pins in
            XCTAssertEqual(pins.count, 1)
            XCTAssertEqual(pins.first?.0.id, state.id)
            XCTAssertEqual(pins.first?.0.opacity, 0.5)
            XCTAssertEqual(pins.first?.0.orientation, state.orientation)
            XCTAssertEqual(pins.first?.0.isThumbnail, true)
            XCTAssertEqual(pins.first?.0.locked, true)
            XCTAssertEqual(pins.first?.0.passthrough, true)
            XCTAssertEqual(pins.first?.1.width, 32)
            loaded.fulfill()
        }
        wait(for: [loaded], timeout: 5)
        store.remove(state.id)
        store.flush()
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: directory.path).count, 1)
        store.remove()
        store.flush()
        XCTAssertFalse(FileManager.default.fileExists(atPath: directory.path))
    }
}

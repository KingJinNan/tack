import AppKit
import XCTest
@testable import Capture

@MainActor
final class CounterCanvasTests: XCTestCase {
    private func makeCanvas() -> AnnotationCanvas {
        _ = NSApplication.shared
        let context = CGContext(data: nil, width: 800, height: 400, bitsPerComponent: 8,
                                bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        let canvas = AnnotationCanvas(frame: CGRect(x: 0, y: 0, width: 400, height: 200))
        canvas.load(context.makeImage()!)
        return canvas
    }

    private func key(_ code: UInt16) -> NSEvent {
        NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                         windowNumber: 0, context: nil, characters: "", charactersIgnoringModifiers: "",
                         isARepeat: false, keyCode: code)!
    }

    func testOptionsByToolAndSelection() throws {
        let canvas = makeCanvas()
        let arrow = MarkOptions(thick: true, path: 2, opacity: 0.5)
        canvas.choose(.arrow)
        canvas.configure(arrow)
        canvas.begin(CGPoint(x: 10, y: 20))
        canvas.update(CGPoint(x: 120, y: 20))
        canvas.complete()
        canvas.choose(.number)
        XCTAssertEqual(canvas.options, MarkOptions())
        let counter = MarkOptions(letters: true, pointed: true, start: 26)
        canvas.configure(counter)
        canvas.begin(CGPoint(x: 50, y: 140))
        canvas.begin(CGPoint(x: 150, y: 140))
        XCTAssertEqual(canvas.marks.dropFirst().map(\.text), ["26", "27"])
        XCTAssertEqual(canvas.marks.last?.options, counter)
        canvas.choose(.arrow)
        XCTAssertEqual(canvas.options, arrow)
        canvas.begin(CGPoint(x: 50, y: 140))
        canvas.complete()
        XCTAssertEqual(canvas.options, counter)
        canvas.configure(MarkOptions(start: 5))
        XCTAssertEqual(canvas.marks[1].text, "5")
        canvas.performAction("undo")
        XCTAssertEqual(canvas.marks[1].options, counter)
        XCTAssertEqual(canvas.options, arrow)
        var document = try XCTUnwrap(canvas.document(shadow: false))
        XCTAssertEqual(document.radius, 0)
        document.radius = 7
        canvas.restore(document)
        XCTAssertEqual(canvas.marks.first?.options, arrow)
        XCTAssertEqual(canvas.marks.last?.options, counter)
    }

    func testOrderedNotesAndUndo() throws {
        let canvas = makeCanvas()
        canvas.choose(.number)
        canvas.configure(MarkOptions(notes: true, start: 3))
        for (x, color, note) in [(300, NSColor.red, "第一条"), (50, .blue, "Second\nline")] {
            canvas.choose(nil)
            canvas.choose(.number)
            canvas.style(color: color)
            canvas.begin(CGPoint(x: x, y: 150))
            let editor = try XCTUnwrap(canvas.subviews.first as? NSTextView)
            XCTAssertTrue(canvas.bounds.contains(editor.frame))
            editor.string = note
            XCTAssertTrue(canvas.handleKey(key(36)))
        }
        XCTAssertEqual(canvas.marks.map(\.text), ["3", "4"])
        XCTAssertEqual(canvas.marks.map(\.note), ["第一条", "Second\nline"])
        let result = try XCTUnwrap(canvas.rendered())
        XCTAssertGreaterThan(result.width, 800)
        XCTAssertEqual(result.height, 400)
        let pixels = NSBitmapImageRep(cgImage: result)
        XCTAssertGreaterThan(try XCTUnwrap(pixels.colorAt(x: 837, y: 52)).redComponent, 0.8)
        XCTAssertLessThan(try XCTUnwrap(pixels.colorAt(x: 837, y: 52)).blueComponent, 0.2)
        XCTAssertGreaterThan(try XCTUnwrap(pixels.colorAt(x: 837, y: 132)).blueComponent, 0.8)
        XCTAssertLessThan(try XCTUnwrap(pixels.colorAt(x: 837, y: 132)).redComponent, 0.2)
        canvas.performAction("undo")
        XCTAssertEqual(canvas.marks.map(\.note), ["第一条"])
        canvas.performAction("redo")
        XCTAssertEqual(canvas.marks.count, 2)
    }

    func testCancelNewAndExistingNoteAndText() throws {
        let canvas = makeCanvas()
        let p = CGPoint(x: 40, y: 120)
        canvas.choose(.number)
        canvas.configure(MarkOptions(notes: true))
        canvas.begin(p)
        XCTAssertTrue(canvas.handleKey(key(53)))
        XCTAssertTrue(canvas.marks.isEmpty)
        XCTAssertEqual(canvas.tool, .number)
        canvas.begin(p)
        try XCTUnwrap(canvas.subviews.first as? NSTextView).string = "保留"
        _ = canvas.rendered()
        canvas.begin(p, clicks: 2)
        try XCTUnwrap(canvas.subviews.first as? NSTextView).string = "取消修改"
        XCTAssertTrue(canvas.handleKey(key(53)))
        XCTAssertEqual(canvas.marks.first?.note, "保留")
        canvas.configure(MarkOptions())
        XCTAssertEqual(canvas.rendered()?.width, 800)
        canvas.choose(.text)
        canvas.begin(CGPoint(x: 30, y: 40))
        try XCTUnwrap(canvas.subviews.first as? NSTextView).string = "文字"
        XCTAssertTrue(canvas.handleKey(key(53)))
        XCTAssertEqual(canvas.marks.count, 1)
    }
}

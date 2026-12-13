import AppKit
import XCTest
@testable import Capture

final class AnnotationOptionsTests: XCTestCase {
    func testCounterNumericInputAndLetterBoundaries() {
        var mark = AnnotationMark(tool: .number, points: [.zero], color: .red, width: 2)
        for (input, expected) in [("1", "A"), ("26", "Z"), ("27", "AA"), ("52", "AZ"),
                                  ("53", "BA"), ("702", "ZZ"), ("703", "AAA")] {
            mark.text = input
            mark.options.letters = true
            XCTAssertEqual(mark.counterLabel, expected)
            mark.options.letters = false
            XCTAssertEqual(mark.counterLabel, input)
        }
    }

    func testArrowHitFollowsPathAndHead() {
        var arrow = AnnotationMark(tool: .arrow, points: [CGPoint(x: 10, y: 20), CGPoint(x: 110, y: 20)],
                                   color: .red, width: 3)
        let midpoint = CGPoint(x: 60, y: 20), bend = CGPoint(x: 60, y: 40)
        XCTAssertTrue(arrow.contains(midpoint))
        XCTAssertFalse(arrow.contains(bend))
        arrow.options.path = 1
        XCTAssertFalse(arrow.contains(midpoint))
        XCTAssertTrue(arrow.contains(bend))
        XCTAssertEqual(arrow.rect.maxY, 40, accuracy: 0.01)
        arrow.points[1].y = 80
        arrow.options.path = 2
        XCTAssertTrue(arrow.contains(CGPoint(x: 10, y: 80)))
        XCTAssertFalse(arrow.contains(CGPoint(x: 60, y: 50)))
        arrow.options.thick = true
        XCTAssertTrue(arrow.contains(CGPoint(x: 89, y: 89)))
        XCTAssertTrue(arrow.contains(CGPoint(x: 89, y: 71)))
    }

    @MainActor func testArrowOpacityAtHeadAndShaft() throws {
        let context = try XCTUnwrap(CGContext(data: nil, width: 120, height: 80, bitsPerComponent: 8,
            bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        let area = CGRect(x: 0, y: 0, width: 120, height: 80)
        let arrow = AnnotationMark(tool: .arrow, points: [CGPoint(x: 10, y: 40), CGPoint(x: 110, y: 40)],
                                   color: .black, width: 4, options: MarkOptions(thick: true, opacity: 0.5))
        arrow.draw(in: context, mosaic: nil, bounds: area)
        let pixels = NSBitmapImageRep(cgImage: try XCTUnwrap(context.makeImage()))
        for x in [30, 96] {
            let sample = try XCTUnwrap(pixels.colorAt(x: x, y: 40))
            XCTAssertEqual(sample.alphaComponent, 0.5, accuracy: 0.01)
        }
    }

    @MainActor func testCounterPointAndCircularHit() {
        let center = CGPoint(x: 40, y: 40)
        var mark = AnnotationMark(tool: .number, points: [center, center], color: .blue, width: 2, text: "A")
        let point = CGPoint(x: 55, y: 25)
        XCTAssertFalse(mark.contains(point))
        mark.options.pointed = true
        XCTAssertTrue(mark.contains(point))
        XCTAssertTrue(mark.rect.contains(point))
        XCTAssertFalse(mark.contains(CGPoint(x: 55, y: 55)))
    }

    @MainActor func testWheelUsesSliderOrder() {
        _ = NSApplication.shared
        let canvas = AnnotationCanvas(frame: CGRect(x: 0, y: 0, width: 700, height: 400))
        canvas.choose(.rectangle)
        let initial = canvas.width
        canvas.adjustSlider(2, modifiers: [])
        canvas.adjustSlider(3, modifiers: .command)
        canvas.adjustSlider(3, modifiers: .option)
        XCTAssertEqual(canvas.width, initial + 1)
        XCTAssertEqual(canvas.options.corner, 19)
        canvas.configure(MarkOptions(fill: .solid))
        canvas.adjustSlider(4, modifiers: [])
        canvas.adjustSlider(3, modifiers: .command)
        XCTAssertEqual(canvas.options.corner, 20)
        XCTAssertEqual(canvas.width, initial + 1)
        canvas.choose(.arrow)
        canvas.adjustSlider(-3, modifiers: .command)
        XCTAssertEqual(canvas.options.opacity, 0.9, accuracy: 0.001)
    }

    @MainActor func testOptionControlsAndHeights() throws {
        _ = NSApplication.shared
        let canvas = AnnotationCanvas(frame: CGRect(x: 0, y: 0, width: 700, height: 400))
        let bar = canvas.toolbar
        canvas.choose(.arrow)
        bar.layoutSubtreeIfNeeded()
        let rows = bar.subviews.compactMap { $0 as? NSVisualEffectView }.filter { !$0.isHidden }
        XCTAssertEqual(rows.map { $0.frame.height }, [38, 40])
        let centers = bar.subviews.compactMap { $0 as? NSButton }.filter { !$0.isHidden }.map { $0.frame.midX }.sorted()
        XCTAssertEqual(centers.count, AnnotationTool.allCases.count + 6)
        for (a, b) in zip(centers, centers.dropFirst()) { XCTAssertEqual(b - a, 36) }
        let controls = rows.flatMap { $0.subviews }.compactMap { $0 as? NSControl }
        XCTAssertEqual(controls.filter { !$0.isHidden && $0.toolTip == "颜色" }.count, 1)
        XCTAssertEqual(controls.compactMap { $0 as? NSSlider }.filter { !$0.isHidden }.count, 1)
        canvas.configure(MarkOptions(opacity: 0.8))
        bar.layoutSubtreeIfNeeded()
        let sliders = controls.compactMap { $0 as? NSSlider }.filter { !$0.isHidden }
        XCTAssertEqual(sliders.count, 2)
        let opacity = try XCTUnwrap(sliders.first { $0.toolTip == "不透明度" })
        opacity.integerValue = 37
        XCTAssertTrue(opacity.sendAction(opacity.action, to: opacity.target))
        XCTAssertEqual(canvas.options.opacity, 0.37, accuracy: 0.001)
        let groups = controls.compactMap { $0 as? NSSegmentedControl }
        for group in groups where !group.isHidden {
            group.selectedSegment = group.segmentCount - 1
            XCTAssertTrue(group.sendAction(group.action, to: group.target))
        }
        XCTAssertEqual(canvas.options, MarkOptions(thick: true, path: 2, opacity: 0.37))
        canvas.choose(.number)
        bar.layoutSubtreeIfNeeded()
        XCTAssertTrue(opacity.isHidden)
        for group in groups where !group.isHidden {
            group.selectedSegment = 1
            XCTAssertTrue(group.sendAction(group.action, to: group.target))
        }
        let start = try XCTUnwrap(controls.compactMap { $0 as? NSStepper }.first)
        start.integerValue = 27
        XCTAssertTrue(start.sendAction(start.action, to: start.target))
        let notes = try XCTUnwrap(controls.first { $0.toolTip == "备注" })
        XCTAssertTrue(notes.sendAction(notes.action, to: notes.target))
        XCTAssertEqual(canvas.options, MarkOptions(letters: true, pointed: true, notes: true, start: 27))
    }
}

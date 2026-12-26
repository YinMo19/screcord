import AppKit
import SwiftUI
import XCTest
@testable import screcord

final class InterfaceTests: XCTestCase {
    @MainActor
    func testGlobalShortcutCanBeRebound() throws {
        let shortcut = GlobalShortcut {}
        XCTAssertEqual(Shortcut.standard.label, "⌃⌘R")
        XCTAssertTrue(shortcut.register(.standard))
        let event = try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero,
            modifierFlags: [.command, .control, .option, .shift], timestamp: 0, windowNumber: 0,
            context: nil, characters: "Z", charactersIgnoringModifiers: "Z", isARepeat: false, keyCode: 6))
        let replacement = try XCTUnwrap(Shortcut.from(event))
        XCTAssertEqual(replacement.label, "⌃⌥⇧⌘Z")
        XCTAssertTrue(shortcut.register(replacement))
        XCTAssertTrue(shortcut.register(.standard))
    }

    @MainActor
    func testFileClipboardRoundTrip() throws {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let url = FileManager.default.temporaryDirectory.appending(path: "Screcord \(UUID()).mp4")
        XCTAssertTrue(board.copyRecording(url))
        let files = board.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL]
        XCTAssertEqual(files, [url])
    }

    @MainActor
    func testHoverClickAndDragShareOneGesture() throws {
        let picker = try PickerFixture()
        picker.overlay.preview(at: CGPoint(x: 70, y: 60))
        XCTAssertEqual(picker.overlay.hover?.id, 1)
        XCTAssertNil(picker.selection)
        picker.overlay.preview(at: CGPoint(x: 270, y: 200))
        XCTAssertEqual(picker.overlay.hover?.id, 2)
        try picker.send(.leftMouseDown, 70, 60)
        try picker.send(.leftMouseDragged, 72, 61)
        XCTAssertNil(picker.selection)
        try picker.send(.leftMouseUp, 72, 61)
        XCTAssertEqual(picker.selection?.target, .window(picker.front))
        picker.overlay.preview(at: CGPoint(x: 270, y: 200))
        XCTAssertNil(picker.overlay.hover)
        XCTAssertEqual(picker.selection?.target, .window(picker.front))

        try picker.send(.leftMouseDown, 80, 70)
        try picker.send(.leftMouseDragged, 200, 150)
        XCTAssertNil(picker.selection)
        XCTAssertNotNil(picker.overlay.draft)
        try picker.send(.leftMouseUp, 200, 150)
        XCTAssertEqual(picker.selection?.target, .area(CGRect(x: 80, y: 70, width: 120, height: 80)))
        XCTAssertNil(picker.overlay.draft)
        try picker.send(.leftMouseDown, 410, 300)
        try picker.send(.leftMouseUp, 410, 300)
        XCTAssertEqual(picker.selection?.target, .display)
    }

    @MainActor
    func testPickerAndToolbarDoNotTakeKeyFocus() throws {
        let picker = try PickerFixture()
        let screen = picker.overlay.screen
        let selection = Selection(screen: screen, target: .window(picker.front))
        let bar = FloatingPanel(on: screen) { ContentView(recorder: Recorder(), selection: selection) }
        XCTAssertFalse(picker.panel.canBecomeKey)
        XCTAssertFalse(bar.canBecomeKey)
        XCTAssertEqual(picker.panel.frame, screen.frame)
        XCTAssertGreaterThanOrEqual(picker.panel.level.rawValue, NSWindow.Level.popUpMenu.rawValue)
        let settings = FloatingPanel(on: screen, acceptsKeyboard: true) { SettingsView(recorder: Recorder()) }
        XCTAssertTrue(settings.canBecomeKey)
    }

    @MainActor
    func testMenuAndStatusPopoverUseDisplayRegions() throws {
        for level in [NSWindow.Level.mainMenu, .statusBar, .popUpMenu] {
            let picker = try PickerFixture(layer: level.rawValue)
            let point = CGPoint(x: 50, y: 24)
            picker.overlay.preview(at: point)
            XCTAssertEqual(picker.overlay.hover, picker.front)
            XCTAssertEqual(picker.overlay.target(at: point), .area(picker.front.frame))
            try picker.send(.leftMouseDown, point.x, point.y)
            try picker.send(.leftMouseUp, point.x, point.y)
            XCTAssertEqual(picker.selection?.target, .area(picker.front.frame))
        }
    }

    @MainActor
    func testStatusItemCanBeCroppedFromTopEdge() throws {
        let picker = try PickerFixture(layer: NSWindow.Level.statusBar.rawValue)
        try picker.send(.leftMouseDown, 200, 0)
        try picker.send(.leftMouseDragged, 260, 32)
        try picker.send(.leftMouseUp, 260, 32)
        XCTAssertEqual(picker.selection?.target, .area(CGRect(x: 200, y: 0, width: 60, height: 32)))
        let external = CGRect(x: -1300, y: 120, width: 1300, height: 900)
        let menu = WindowChoice(id: 3, frame: CGRect(x: -180, y: 150, width: 160, height: 150),
                                layer: NSWindow.Level.popUpMenu.rawValue)
        let local = try XCTUnwrap(menu.local(to: external))
        XCTAssertEqual(local.frame, CGRect(x: 1120, y: 30, width: 160, height: 150))
        XCTAssertEqual(local.layer, menu.layer)
    }

    @MainActor
    func testAreaDrawMoveResizeAndClipping() throws {
        let picker = try PickerFixture()
        try picker.send(.leftMouseDown, 330, 220)
        try picker.send(.leftMouseDragged, 30, 20)
        try picker.send(.leftMouseUp, 30, 20)
        XCTAssertEqual(picker.selection?.rect, CGRect(x: 30, y: 20, width: 300, height: 200))
        try picker.send(.leftMouseDown, 180, 120)
        try picker.send(.leftMouseDragged, 200, 180)
        XCTAssertNil(picker.selection)
        try picker.send(.leftMouseUp, 200, 180)
        XCTAssertEqual(picker.selection?.rect, CGRect(x: 50, y: 80, width: 300, height: 200))
        try picker.send(.leftMouseDown, 50, 80)
        try picker.send(.leftMouseDragged, -10, 55)
        try picker.send(.leftMouseUp, -10, 55)
        XCTAssertEqual(picker.selection?.rect, CGRect(x: 0, y: 55, width: 350, height: 225))
    }

    @MainActor
    func testToolbarFollowsSelectionAndStaysOnScreen() throws {
        let screen = try XCTUnwrap(NSScreen.main)
        let selection = Selection(screen: screen, target: .display)
        let bar = FloatingPanel(on: screen) { ContentView(recorder: Recorder(), selection: selection) }
        XCTAssertLessThanOrEqual(bar.frame.height, 42)
        XCTAssertLessThanOrEqual(bar.frame.width, 380)
        let display = CGRect(x: -1200, y: 90, width: 1200, height: 780)
        func position(_ rect: CGRect) -> CGRect {
            let origin = FloatingPanel.toolbarOrigin(size: bar.frame.size, target: rect, visible: display)
            return CGRect(origin: origin, size: bar.frame.size)
        }
        let center = CGRect(x: -920, y: 350, width: 400, height: 300)
        XCTAssertEqual(position(center).maxY, center.minY - 10)
        let bottom = CGRect(x: -110, y: 95, width: 110, height: 120)
        XCTAssertEqual(position(bottom).minY, bottom.maxY + 10)
        XCTAssertTrue(display.contains(position(bottom)))
        XCTAssertTrue(display.contains(position(display)))
    }
}

@MainActor
private final class PickerFixture {
    let front: WindowChoice
    let panel: FloatingPanel
    let overlay: SelectionOverlay
    var selection: Selection?

    init(layer: Int = 0) throws {
        front = WindowChoice(id: 1, frame: CGRect(x: 20, y: 10, width: 160, height: 120), layer: layer)
        let screen = try XCTUnwrap(NSScreen.screens.first { CGDisplayIsMain($0.displayID) != 0 })
        let back = WindowChoice(id: 2, frame: CGRect(x: 10, y: 10, width: 320, height: 240))
        overlay = SelectionOverlay(screen: screen, windows: [front, back])
        panel = FloatingPanel(overlay: overlay)
        overlay.onSelect = { [weak self] choice in
            self?.selection = choice
            self?.overlay.show(choice)
        }
    }

    func send(_ type: NSEvent.EventType, _ x: CGFloat, _ y: CGFloat) throws {
        let event = try XCTUnwrap(NSEvent.mouseEvent(with: type,
            location: CGPoint(x: x, y: overlay.bounds.height - y), modifierFlags: [], timestamp: 0,
            windowNumber: panel.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
        switch type {
        case .leftMouseDown: overlay.mouseDown(with: event)
        case .leftMouseDragged: overlay.mouseDragged(with: event)
        default: overlay.mouseUp(with: event)
        }
    }
}

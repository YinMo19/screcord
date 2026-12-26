import AppKit

extension NSScreen {
    var displayID: CGDirectDisplayID {
        (deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? 0
    }

    static var underPointer: NSScreen? {
        screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? main
    }
}

struct WindowChoice: Equatable {
    let id: CGWindowID
    let frame: CGRect
    let layer: Int

    init(id: CGWindowID, frame: CGRect, layer: Int = 0) {
        self.id = id
        self.frame = frame
        self.layer = layer
    }

    // Snapshot the front-to-back order once per invocation, before showing any overlays.
    static func visible() -> [Self] {
        let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
        return (windows as? [[String: Any]] ?? []).compactMap { info in
            guard let layer = info[kCGWindowLayer as String] as? Int,
                  (0...NSWindow.Level.popUpMenu.rawValue).contains(layer),
                  info[kCGWindowOwnerPID as String] as? pid_t != getpid(),
                  (info[kCGWindowAlpha as String] as? CGFloat ?? 1) > 0,
                  let id = info[kCGWindowNumber as String] as? CGWindowID,
                  let rect = info[kCGWindowBounds as String] as? NSDictionary,
                  let frame = CGRect(dictionaryRepresentation: rect),
                  frame.width > 16, frame.height > 16 else { return nil }
            return WindowChoice(id: id, frame: frame, layer: layer)
        }
    }

    func local(to display: CGRect) -> Self? {
        guard frame.intersects(display), layer == 0 || !frame.contains(display) else { return nil }
        let local = frame.offsetBy(dx: -display.minX, dy: -display.minY)
        return WindowChoice(id: id, frame: local, layer: layer)
    }
}

struct Selection: Equatable {
    enum Target: Equatable {
        case display
        case window(WindowChoice)
        case area(CGRect)
    }

    let screen: NSScreen
    let target: Target

    var rect: CGRect {
        switch target {
        case .display: CGRect(origin: .zero, size: screen.frame.size)
        case .window(let window): window.frame
        case .area(let rect): rect
        }
    }
}

/// Flipped coordinates match ScreenCaptureKit's display-local points.
final class SelectionOverlay: NSView {
    let screen: NSScreen
    private let windows: [WindowChoice]
    private(set) var hover: WindowChoice?
    private(set) var draft: CGRect?
    private var selection: Selection?
    private var anchor: CGPoint?
    private var original = CGRect.zero
    private var handle: CGPoint?
    private var moving = false

    var onSelect: ((Selection?) -> Void)?

    init(screen: NSScreen, windows: [WindowChoice]) {
        self.screen = screen
        let display = CGDisplayBounds(screen.displayID)
        self.windows = windows.compactMap { $0.local(to: display) }
        super.init(frame: CGRect(origin: .zero, size: screen.frame.size))
        addTrackingArea(NSTrackingArea(rect: bounds, options: [.activeAlways, .mouseMoved, .mouseEnteredAndExited,
                                                               .inVisibleRect], owner: self, userInfo: nil))
    }

    required init?(coder: NSCoder) { nil }
    override var isFlipped: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    func show(_ selection: Selection?) {
        self.selection = selection
        hover = nil
        needsDisplay = true
    }

    private var selected: Selection? { selection?.screen == screen ? selection : nil }

    private var area: CGRect {
        if case .area(let rect) = selected?.target { return rect }
        return .zero
    }

    private var handles: [CGPoint] {
        let rect = area
        guard !rect.isEmpty else { return [] }
        return [rect.minX, rect.midX, rect.maxX].flatMap { x in
            [rect.minY, rect.midY, rect.maxY].compactMap { y in
                x == rect.midX && y == rect.midY ? nil : CGPoint(x: x, y: y)
            }
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.black.withAlphaComponent(0.38).setFill()
        bounds.fill(using: .copy)
        guard let rect = draft ?? selected?.rect ?? hover?.frame, !rect.isEmpty else { return }
        // Transparent windows must still receive clicks inside the highlighted rectangle.
        NSColor.black.withAlphaComponent(0.01).setFill()
        rect.fill(using: .copy)
        NSColor.systemBlue.setStroke()
        let path = NSBezierPath(rect: rect.insetBy(dx: 1, dy: 1))
        path.lineWidth = 2
        path.stroke()
        if draft == nil {
            NSColor.white.setFill()
            for point in handles {
                let knob = NSBezierPath(ovalIn: NSRect(x: point.x - 4, y: point.y - 4, width: 8, height: 8))
                knob.fill()
                knob.lineWidth = 1.5
                knob.stroke()
            }
        }
    }

    private func candidate(at point: CGPoint) -> WindowChoice? {
        windows.first { $0.frame.contains(point) }
    }

    // Menus and status panels may vanish or acquire a new window ID between clicks.
    // Capture their display region so reopening a panel keeps it in the recording.
    func target(at point: CGPoint) -> Selection.Target? {
        guard let window = candidate(at: point) else { return nil }
        if window.layer == 0 { return .window(window) }
        let rect = window.frame.intersection(bounds)
        guard rect.width >= 16, rect.height >= 16 else { return nil }
        return .area(rect)
    }

    func confirmUnderPointer() {
        guard anchor == nil, let window else { return }
        let point = convert(window.mouseLocationOutsideOfEventStream, from: nil)
        guard bounds.contains(point), let target = target(at: point) else { return }
        onSelect?(Selection(screen: screen, target: target))
    }

    private func knob(at point: CGPoint) -> CGPoint? {
        handles.first { hypot($0.x - point.x, $0.y - point.y) < 9 }
    }

    func preview(at point: CGPoint) {
        guard anchor == nil else { return }
        let next = selection == nil && bounds.contains(point) ? candidate(at: point) : nil
        if hover != next {
            hover = next
            needsDisplay = true
        }
        let inside = area.contains(point) && knob(at: point) == nil
        (inside ? NSCursor.openHand : .crosshair).set()
    }

    override func mouseMoved(with event: NSEvent) {
        preview(at: convert(event.locationInWindow, from: nil))
    }

    override func mouseEntered(with event: NSEvent) { mouseMoved(with: event) }

    override func mouseExited(with event: NSEvent) {
        if hover != nil { hover = nil; needsDisplay = true }
        NSCursor.arrow.set()
    }

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        anchor = point
        original = area
        handle = knob(at: point)
        moving = handle == nil && original.contains(point)
        if moving { NSCursor.closedHand.set() }
    }

    override func mouseDragged(with event: NSEvent) {
        guard let anchor else { return }
        let point = convert(event.locationInWindow, from: nil)
        let dx = point.x - anchor.x, dy = point.y - anchor.y
        // A little pointer motion during a click should still pick the window.
        if draft == nil {
            guard hypot(dx, dy) >= 4 else { return }
            onSelect?(nil)
        }
        let rect: CGRect
        if moving {
            let x = min(max(original.minX + dx, 0), bounds.width - original.width)
            let y = min(max(original.minY + dy, 0), bounds.height - original.height)
            rect = CGRect(origin: CGPoint(x: x, y: y), size: original.size)
        } else if let handle {
            let left = original.minX + (handle.x == original.minX ? dx : 0)
            let top = original.minY + (handle.y == original.minY ? dy : 0)
            let right = original.maxX + (handle.x == original.maxX ? dx : 0)
            let bottom = original.maxY + (handle.y == original.maxY ? dy : 0)
            rect = CGRect(x: left, y: top, width: right - left, height: bottom - top)
        } else {
            rect = CGRect(origin: anchor, size: CGSize(width: dx, height: dy))
        }
        draft = rect.standardized.integral.intersection(bounds)
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        guard let anchor else { return }
        self.anchor = nil
        if let draft {
            self.draft = nil
            if draft.width >= 16 && draft.height >= 16 {
                onSelect?(Selection(screen: screen, target: .area(draft)))
            }
        } else if !moving && handle == nil {
            onSelect?(Selection(screen: screen, target: target(at: anchor) ?? .display))
        }
        mouseMoved(with: event)
    }
}

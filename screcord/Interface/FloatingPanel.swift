import SwiftUI

final class FloatingPanel: NSPanel {
    // A nonactivating panel can still steal key focus from another app's popover.
    private var acceptsKeyboard = false
    override var canBecomeKey: Bool { acceptsKeyboard }
    override var canBecomeMain: Bool { false }

    init(on screen: NSScreen, acceptsKeyboard: Bool = false, @ViewBuilder content: () -> some View) {
        let view = NSHostingView(rootView: content())
        let size = view.fittingSize
        let frame = screen.visibleFrame
        let rect = CGRect(x: frame.midX - size.width / 2, y: frame.minY + 42, width: size.width, height: size.height)
        super.init(contentRect: rect.integral, styleMask: [.borderless, .nonactivatingPanel],
                   backing: .buffered, defer: false)
        self.acceptsKeyboard = acceptsKeyboard
        configure()
        level = .popUpMenu
        isMovableByWindowBackground = true
        contentView = view
    }

    func anchor(to selection: Selection) {
        let screen = selection.screen
        let local = selection.rect
        let rect = CGRect(x: screen.frame.minX + local.minX, y: screen.frame.maxY - local.maxY,
                          width: local.width, height: local.height).intersection(screen.frame)
        setFrameOrigin(Self.toolbarOrigin(size: frame.size, target: rect, visible: screen.visibleFrame))
    }

    static func toolbarOrigin(size: CGSize, target: CGRect, visible: CGRect) -> CGPoint {
        let limit = visible.insetBy(dx: 8, dy: 8)
        let x = min(max(target.midX - size.width / 2, limit.minX), limit.maxX - size.width)
        let below = target.minY - size.height - 10
        let above = target.maxY + 10
        let y: CGFloat
        if below >= limit.minY { y = below }
        else if above + size.height <= limit.maxY { y = above }
        else { y = max(limit.minY, target.minY + 10) }
        return CGPoint(x: x.rounded(), y: min(y, limit.maxY - size.height).rounded())
    }

    init(overlay: SelectionOverlay) {
        super.init(contentRect: overlay.screen.frame, styleMask: [.borderless, .nonactivatingPanel],
                   backing: .buffered, defer: false)
        configure()
        hasShadow = false
        level = .popUpMenu
        acceptsMouseMovedEvents = true
        contentView = overlay
    }

    private func configure() {
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        isOpaque = false
        backgroundColor = .clear
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
    }
}

struct PanelSurface<Content: View>: View {
    var cornerRadius: CGFloat = 21
    @ViewBuilder var content: () -> Content

    var body: some View {
        content()
            .fixedSize()
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: cornerRadius))
            .overlay(RoundedRectangle(cornerRadius: cornerRadius).strokeBorder(.primary.opacity(0.12)))
            .buttonStyle(.plain)
    }
}

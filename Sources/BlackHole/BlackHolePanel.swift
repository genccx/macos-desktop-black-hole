import AppKit
import MetalKit

final class DraggableMetalView: MTKView {
    override var mouseDownCanMoveWindow: Bool { true }
}

final class BlackHolePanel: NSPanel {
    let metalView: DraggableMetalView
    let renderer: BlackHoleRenderer

    init(size: CGFloat = 420) {
        metalView = DraggableMetalView(frame: NSRect(x: 0, y: 0, width: size, height: size))
        guard let renderer = BlackHoleRenderer(view: metalView) else {
            fatalError("This Mac does not provide a compatible Metal device.")
        }
        self.renderer = renderer

        super.init(
            contentRect: NSRect(x: 0, y: 0, width: size, height: size),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )

        contentView = metalView
        backgroundColor = .clear
        isOpaque = false
        hasShadow = false
        // Keep the overlay above normal, floating, and full-screen application windows.
        level = .screenSaver
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        isMovableByWindowBackground = true
        hidesOnDeactivate = false
        animationBehavior = .none
        ignoresMouseEvents = true
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    func resize(to side: CGFloat) {
        let center = NSPoint(x: frame.midX, y: frame.midY)
        setFrame(
            NSRect(x: center.x - side / 2, y: center.y - side / 2, width: side, height: side),
            display: true,
            animate: true
        )
    }
}

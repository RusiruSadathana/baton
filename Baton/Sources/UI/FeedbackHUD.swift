import AppKit

/// A brief glyph confirming which action fired. Gestures are invisible, so
/// without this the user cannot tell a missed swipe from a silent app.
@MainActor
final class FeedbackHUD {

    private var panel: NSPanel?
    private var imageView: NSImageView?
    private var hideWorkItem: DispatchWorkItem?

    private let side: CGFloat = 96

    func show(_ action: MediaAction) {
        guard action != .none else { return }
        let panel = ensurePanel()

        imageView?.image = NSImage(systemSymbolName: action.symbolName,
                                   accessibilityDescription: action.displayName)?
            .withSymbolConfiguration(.init(pointSize: 34, weight: .medium))

        if let screen = NSScreen.main {
            let frame = screen.visibleFrame
            let origin = NSPoint(x: frame.midX - side / 2,
                                 y: frame.minY + frame.height * 0.16)
            panel.setFrame(NSRect(origin: origin, size: NSSize(width: side, height: side)),
                           display: false)
        }

        hideWorkItem?.cancel()
        panel.alphaValue = 1
        panel.orderFrontRegardless()

        let work = DispatchWorkItem { [weak self] in self?.fadeOut() }
        hideWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.55, execute: work)
    }

    func hideImmediately() {
        hideWorkItem?.cancel()
        panel?.orderOut(nil)
    }

    private func fadeOut() {
        guard let panel else { return }
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = 0.22
            panel.animator().alphaValue = 0
        }, completionHandler: { [weak panel] in
            panel?.orderOut(nil)
        })
    }

    private func ensurePanel() -> NSPanel {
        if let panel { return panel }

        let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: side, height: side),
                            styleMask: [.borderless, .nonactivatingPanel],
                            backing: .buffered,
                            defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = .statusBar
        panel.ignoresMouseEvents = true
        panel.isMovable = false
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]

        let effect = NSVisualEffectView(frame: NSRect(x: 0, y: 0, width: side, height: side))
        effect.material = .hudWindow
        effect.blendingMode = .behindWindow
        effect.state = .active
        effect.wantsLayer = true
        effect.layer?.cornerRadius = 18
        effect.layer?.masksToBounds = true

        let image = NSImageView(frame: NSRect(x: 0, y: 0, width: side, height: side))
        image.imageScaling = .scaleProportionallyUpOrDown
        image.contentTintColor = .labelColor
        image.autoresizingMask = [.width, .height]
        effect.addSubview(image)

        panel.contentView = effect
        self.panel = panel
        self.imageView = image
        return panel
    }
}

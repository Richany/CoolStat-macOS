import AppKit

/// Draws the merged fan readout and resource strip beside the status button's
/// icon without exposing an intrinsic size, avoiding AppKit replicant redraw loops.
@MainActor
final class MenuBarMergedStripView: NSView {
    private struct CachedTemplate {
        let state: MenuBarMergedStripState
        let normalOnly: Bool
        let image: NSImage
    }

    var state: MenuBarMergedStripState? {
        didSet {
            guard state != oldValue else { return }
            cachedTemplate = nil
            needsDisplay = true
        }
    }

    private var cachedTemplate: CachedTemplate?
    private var appearsDisabledObservation: NSKeyValueObservation?

    override var isFlipped: Bool { true }

    override func hitTest(_ point: NSPoint) -> NSView? {
        nil
    }

    override func viewDidMoveToSuperview() {
        super.viewDidMoveToSuperview()
        appearsDisabledObservation = (superview as? NSButton).flatMap { button in
            MenuBarButtonTint.observeAppearsDisabled(on: button) { [weak self] in
                self?.needsDisplay = true
            }
        }
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let state, bounds.width > 0, bounds.height > 0 else { return }
        let stripHeight = MenuBarResourceRenderer.canvasHeight
        let imageRect = NSRect(
            x: 0,
            y: ((bounds.height - stripHeight) / 2).rounded(),
            width: state.tailWidth,
            height: stripHeight
        )
        let hasAccent = state.items.contains { $0.accentTone != .normal }
        if let button = superview as? NSButton, let cell = button.cell as? NSButtonCell {
            let image = templateImage(for: state, normalOnly: hasAccent)
            cell.drawImage(image, withFrame: imageRect, in: button)
            if hasAccent {
                let isDark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
                let alpha: CGFloat = (button as? NSStatusBarButton)?.appearsDisabled == true ? 0.45 : 1.0
                MenuBarResourceRenderer.drawMergedAccentedItems(
                    state,
                    in: imageRect,
                    isDarkMenuBar: isDark,
                    alpha: alpha
                )
            }
            return
        }
        MenuBarResourceRenderer.drawMergedTail(state, in: imageRect, ink: .labelColor, normalOnly: hasAccent)
        if hasAccent {
            let isDark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            MenuBarResourceRenderer.drawMergedAccentedItems(state, in: imageRect, isDarkMenuBar: isDark)
        }
    }

    private func templateImage(for state: MenuBarMergedStripState, normalOnly: Bool) -> NSImage {
        if let cachedTemplate, cachedTemplate.state == state, cachedTemplate.normalOnly == normalOnly {
            return cachedTemplate.image
        }
        let image = MenuBarResourceRenderer.renderMergedTailImage(state, normalOnly: normalOnly)
        cachedTemplate = CachedTemplate(state: state, normalOnly: normalOnly, image: image)
        return image
    }
}

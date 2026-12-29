import AppKit
import SwiftUI

/// Clamp both edges independently of the primary display's origin.
enum PanelPlacement {
    static let inputWidth: CGFloat = 376

    static func readingWidth(for text: String) -> CGFloat {
        // Pick the width once per selection, before the first result arrives.
        let sample = text.prefix(65)
        if sample.contains(where: \.isNewline) || sample.count > 64 { return 376 }
        return sample.count <= 16 ? 274 : 326
    }

    static func frame(near point: CGPoint, size: CGSize, in screen: CGRect) -> CGRect {
        let bounds = screen.insetBy(dx: 10, dy: 10)
        let below = point.y - 18 - size.height
        let y = below >= bounds.minY ? below : point.y + 22
        return clamped(CGRect(x: point.x - 28, y: y, width: size.width, height: size.height), in: screen)
    }

    static func clamped(_ frame: CGRect, in screen: CGRect) -> CGRect {
        let bounds = screen.insetBy(dx: 10, dy: 10)
        var rect = frame
        rect.origin.x = max(bounds.minX, min(frame.minX, bounds.maxX - frame.width))
        rect.origin.y = max(bounds.minY, min(frame.minY, bounds.maxY - frame.height))
        return rect
    }
}

private final class FloatingPanel: NSPanel {
    var onClose: (() -> Void)?
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
    override func close() {
        onClose?()
        super.close()
    }
}

@MainActor
final class TranslationPanel {
    let state = TranslationState()
    private let preferences: Preferences
    private var window: FloatingPanel?
    private var anchor: NSPoint?
    private var lastFrame: NSRect?
    private var retainedTop: NSPoint?
    private var lastLayoutFrame: NSRect?
    private var width = PanelPlacement.inputWidth

    init(preferences: Preferences) { self.preferences = preferences }

    private func panel() -> FloatingPanel {
        if let window { return window }
        let panel = FloatingPanel(
            contentRect: NSRect(x: 0, y: 0, width: width, height: 92),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered, defer: true
        )
        panel.identifier = NSUserInterfaceItemIdentifier("Psst.translation")
        panel.title = "Psst"
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = true
        panel.isMovableByWindowBackground = true
        panel.isReleasedWhenClosed = false
        panel.isFloatingPanel = true
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        panel.hidesOnDeactivate = false
        panel.becomesKeyOnlyIfNeeded = true
        panel.onClose = { [weak self] in self?.dismiss() }
        let host = NSHostingView(rootView: TranslationView(
            state: state, preferences: preferences,
            close: { [weak panel] in panel?.close() },
            resize: { [weak self, weak panel] size in
                guard let self, panel === self.window, abs(size.width - self.width) < 1 else { return }
                self.resize(to: size.height)
            }
        ))
        host.sizingOptions = []
        let surface = NSGlassEffectView(frame: NSRect(origin: .zero, size: panel.frame.size))
        surface.cornerRadius = 18
        surface.contentView = host
        panel.contentView = surface
        self.window = panel
        return panel
    }

    func input(_ draft: String = "", translate: Bool = false) {
        let panel = panel()
        guard panel.attachedSheet == nil else { return }
        if panel.isVisible && state.isInput && draft.isEmpty {
            panel.makeKeyAndOrderFront(nil)
            return
        }
        width = PanelPlacement.inputWidth
        let reusingEditor = state.isInput
        state.input(draft)
        if translate { state.submit(draft, preferences: preferences, manual: true) }
        anchor = nil
        if !reusingEditor {
            panel.setContentSize(NSSize(width: width, height: 130))
            panel.center()
        }
        retainedTop = NSPoint(x: panel.frame.minX, y: panel.frame.maxY)
        lastLayoutFrame = panel.frame
        panel.makeKeyAndOrderFront(nil)
    }

    func hideForCapture() { window?.orderOut(nil) }
    func restoreAfterCapture() { window?.orderFrontRegardless() }

    func select(_ text: String, near point: NSPoint) {
        let panel = panel()
        guard panel.attachedSheet == nil else { return }
        // A manual draft must never be discarded by a stray selection in another app.
        if panel.isVisible && state.isInput && !state.draft.isEmpty { return }
        let previous = panel.isVisible && !state.isInput ? panel.frame : lastFrame
        state.submit(text, preferences: preferences, manual: false)
        lastLayoutFrame = nil
        if preferences.pinned, let previous, NSScreen.screens.contains(where: { $0.visibleFrame.intersects(previous) }) {
            width = previous.width
            anchor = nil
            retainedTop = NSPoint(x: previous.minX, y: previous.maxY)
        } else {
            width = PanelPlacement.readingWidth(for: text)
            anchor = point
            retainedTop = nil
        }
        resize(to: panel.isVisible ? panel.contentLayoutRect.height : 82)
        panel.orderFrontRegardless()
    }

    func dismissSelectionIfNeeded() {
        guard let window, window.isVisible, window.attachedSheet == nil, NSApp.modalWindow == nil,
              !preferences.pinned, !state.isInput else { return }
        dismiss()
    }

    func dismiss() {
        if let window, !state.isInput && window.isVisible { lastFrame = window.frame }
        window?.orderOut(nil)
        window?.onClose = nil
        window = nil
        state.clear()
        anchor = nil
        retainedTop = nil
        lastLayoutFrame = nil
    }

    private func resize(to height: CGFloat) {
        guard let window, height.isFinite, height > 0 else { return }
        // Keep a user-dragged panel in place while toggling the source or updating results.
        if let lastLayoutFrame, window.frame.origin != lastLayoutFrame.origin {
            anchor = nil
            retainedTop = NSPoint(x: window.frame.minX, y: window.frame.maxY)
        }
        let content = NSRect(x: 0, y: 0, width: width, height: max(68, ceil(height)))
        let size = window.frameRect(forContentRect: content).size
        let screen = anchor.flatMap { point in NSScreen.screens.first { $0.frame.contains(point) } }
            ?? retainedTop.flatMap { point in NSScreen.screens.first { $0.frame.contains(point) } }
            ?? window.screen ?? NSScreen.main
        guard let screen else { return }
        let frame: NSRect
        if let anchor {
            frame = PanelPlacement.frame(near: anchor, size: size, in: screen.visibleFrame)
        } else {
            let top = retainedTop ?? NSPoint(x: window.frame.minX, y: window.frame.maxY)
            frame = PanelPlacement.clamped(
                NSRect(x: top.x, y: top.y - size.height, width: size.width, height: size.height),
                in: screen.visibleFrame
            )
        }
        if frame != window.frame { window.setFrame(frame, display: true) }
        lastLayoutFrame = window.frame
    }
}

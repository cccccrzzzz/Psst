import AppKit
import ApplicationServices

/// A single mouse gesture triggers at most one read. No polling or synthetic copy.
@MainActor
final class SelectionMonitor {
    var onSelection: ((String, NSPoint) -> Void)?
    var onOutsideClick: (() -> Void)?
    var onPermissionLost: (() -> Void)?

    private let reader = SelectionReader()
    private var mouseMonitor: Any?
    private var activationObserver: NSObjectProtocol?
    private var mouseDown: NSPoint?
    private var pending: Task<Void, Never>?

    func start() {
        guard mouseMonitor == nil, checkPermission() else { return }
        // AppKit delivers global mouse monitor callbacks on the main thread.
        mouseMonitor = NSEvent.addGlobalMonitorForEvents(
            matching: [.leftMouseDown, .leftMouseUp, .rightMouseDown, .otherMouseDown]
        ) { [weak self] event in
            MainActor.assumeIsolated { self?.handle(event) }
        }
        guard mouseMonitor != nil else {
            onPermissionLost?()
            return
        }
        activationObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.cancelRead()
                self?.mouseDown = nil
            }
        }
    }

    func stop() {
        cancelRead()
        mouseDown = nil
        if let mouseMonitor { NSEvent.removeMonitor(mouseMonitor) }
        if let activationObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(activationObserver)
        }
        mouseMonitor = nil
        activationObserver = nil
    }

    private func cancelRead() {
        pending?.cancel()
        pending = nil
    }

    private func checkPermission() -> Bool {
        guard AXIsProcessTrusted() else {
            stop()
            onPermissionLost?()
            return false
        }
        return true
    }

    private func handle(_ event: NSEvent) {
        guard mouseMonitor != nil, checkPermission() else { return }
        // The cursor may already be elsewhere by the time the main queue runs.
        // Quartz and AX share a top-left origin on the primary display.
        let top = NSScreen.screens.first?.frame.maxY ?? 0
        let point = event.cgEvent.map { NSPoint(x: $0.location.x, y: top - $0.location.y) }
            ?? NSEvent.mouseLocation
        if event.type != .leftMouseUp {
            cancelRead()
            mouseDown = event.type == .leftMouseDown ? point : nil
            onOutsideClick?()
            return
        }

        guard let origin = mouseDown else { return }
        mouseDown = nil
        guard Self.isSelectionGesture(from: origin, to: point, clicks: event.clickCount),
              let app = NSWorkspace.shared.frontmostApplication,
              app.processIdentifier != ProcessInfo.processInfo.processIdentifier,
              !Self.isSensitive(app.bundleIdentifier) else { return }

        let pid = app.processIdentifier
        let axOrigin = CGPoint(x: origin.x, y: top - origin.y)
        let axPoint = CGPoint(x: point.x, y: top - point.y)
        pending = Task { [weak self, reader] in
            // Let the source application finish committing its selection on mouse-up.
            do { try await Task.sleep(for: .milliseconds(95)) } catch { return }
            guard NSWorkspace.shared.frontmostApplication?.processIdentifier == pid else { return }
            let result = await reader.read(pid: pid, from: axOrigin, to: axPoint)
            guard !Task.isCancelled, let self, self.mouseMonitor != nil, self.checkPermission(),
                  NSWorkspace.shared.frontmostApplication?.processIdentifier == pid,
                  let result else { return }
            self.onSelection?(result, point)
        }
    }

    nonisolated static func isSelectionGesture(from: NSPoint, to: NSPoint, clicks: Int) -> Bool {
        clicks >= 2 || hypot(from.x - to.x, from.y - to.y) >= 3
    }

    nonisolated static func isSensitive(_ bundle: String?) -> Bool {
        guard let name = bundle?.lowercased() else { return false }
        return ["com.apple.passwords", "com.apple.keychainaccess", "com.agilebits.",
                "com.1password.", "com.bitwarden.", "org.keepassxc.", "com.dashlane.",
                "com.lastpass.", "com.enpass.", "in.sinew.walletx", "com.protonmail.pass",
                "com.strongbox.", "com.nordpass."].contains {
            name.hasPrefix($0)
        }
    }
}

/// AX calls are synchronous IPC. Keep them off the UI thread and bound both
/// individual message timeouts and the total work per selection.
private actor SelectionReader {
    func read(pid: pid_t, from origin: CGPoint, to point: CGPoint) -> String? {
        guard !Task.isCancelled, AXIsProcessTrusted() else { return nil }
        let clock = ContinuousClock()
        let deadline = clock.now + .milliseconds(550)
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.12)

        func canRead() -> Bool { !Task.isCancelled && clock.now < deadline }
        func attribute(_ element: AXUIElement, _ key: String) -> CFTypeRef? {
            guard canRead() else { return nil }
            var value: CFTypeRef?
            guard AXUIElementCopyAttributeValue(element, key as CFString, &value) == .success
            else { return nil }
            return value
        }
        func related(_ element: AXUIElement, _ key: String) -> AXUIElement? {
            guard let value = attribute(element, key),
                  CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
            return (value as! AXUIElement)
        }
        func protected(_ element: AXUIElement) -> Bool {
            AXUIElementSetMessagingTimeout(element, 0.12)
            return attribute(element, kAXSubroleAttribute) as? String == "AXSecureTextField"
                || attribute(element, "AXProtectedContent") as? Bool == true
                || attribute(element, kAXRoleAttribute) as? String == "AXSecureTextField"
        }
        func clean(_ value: CFTypeRef?) -> String? {
            guard let text = (value as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !text.isEmpty else { return nil }
            return text
        }
        func selection(_ element: AXUIElement, requireOverlap: Bool = false) -> String? {
            let direct = clean(attribute(element, kAXSelectedTextAttribute))
            if !requireOverlap, let direct { return direct }
            // Some readers only expose a text range and a range-to-string operation.
            guard let range = attribute(element, kAXSelectedTextRangeAttribute),
                  CFGetTypeID(range) == AXValueGetTypeID(), canRead() else { return nil }
            let value = range as! AXValue
            var span = CFRange()
            guard AXValueGetValue(value, .cfRange, &span), span.length > 0 else { return nil }
            if requireOverlap {
                // A focused editor can retain its selection after a click elsewhere.
                // Only reuse an unrelated focus if its range actually touches this gesture.
                var bounds: CFTypeRef?
                var rect = CGRect.zero
                guard AXUIElementCopyParameterizedAttributeValue(
                    element, kAXBoundsForRangeParameterizedAttribute as CFString, value, &bounds
                ) == .success, let bounds, CFGetTypeID(bounds) == AXValueGetTypeID(),
                      AXValueGetValue(bounds as! AXValue, .cgRect, &rect), !rect.isEmpty
                else { return nil }
                let padded = rect.insetBy(dx: -12, dy: -12)
                guard padded.contains(origin) || padded.contains(point) else { return nil }
                if let direct { return direct }
            }
            var text: CFTypeRef?
            guard canRead(), AXUIElementCopyParameterizedAttributeValue(
                element, kAXStringForRangeParameterizedAttribute as CFString, value, &text
            ) == .success else { return nil }
            return clean(text)
        }

        let focus = related(app, kAXFocusedUIElementAttribute)
        if let focus, protected(focus) { return nil }
        var hit: AXUIElement?
        if canRead() {
            AXUIElementCopyElementAtPosition(app, Float(point.x), Float(point.y), &hit)
        }
        if hit == nil, origin != point, canRead() {
            AXUIElementCopyElementAtPosition(app, Float(origin.x), Float(origin.y), &hit)
        }

        // Web and PDF readers often expose selections on the hit node's container.
        // Check the chain for secure wrappers before asking for any selected text.
        var chain: [AXUIElement] = []
        var current = hit
        var hitWindow: AXUIElement?
        let activeWindow = related(app, kAXFocusedWindowAttribute)
        for _ in 0..<6 {
            guard let node = current, canRead() else { break }
            if focus.map({ !CFEqual($0, node) }) ?? true, protected(node) { return nil }
            if chain.isEmpty {
                hitWindow = related(node, kAXWindowAttribute)
                if let hitWindow, let activeWindow, !CFEqual(hitWindow, activeWindow) { return nil }
            }
            if let hitWindow, CFEqual(node, hitWindow) { break }
            chain.append(node)
            current = related(node, kAXParentAttribute)
        }
        for node in chain {
            if let text = selection(node) { return text }
        }

        guard let focus, canRead(), !chain.contains(where: { CFEqual($0, focus) }) else { return nil }
        if let window = related(focus, kAXWindowAttribute) {
            if let activeWindow, !CFEqual(activeWindow, window) { return nil }
            if let hitWindow, !CFEqual(hitWindow, window) { return nil }
        }
        // Web content can be deeper than the bounded walk and lack range geometry.
        let role = attribute(focus, kAXRoleAttribute) as? String
        let document = role == "AXWebArea" || role == "AXDocument"
        return selection(focus, requireOverlap: hit != nil && !document)
    }
}

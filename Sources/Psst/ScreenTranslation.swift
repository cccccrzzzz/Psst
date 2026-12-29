import AppKit
import ScreenCaptureKit
import Vision

private enum CaptureError: LocalizedError {
    case permission, capture, recognition, empty

    var errorDescription: String? {
        switch self {
        case .permission: "请在「系统设置 › 隐私与安全性 › 屏幕与系统音频录制」中允许 Psst 录制屏幕。"
        case .capture: "无法截取这个区域，请重新框选。"
        case .recognition: "文字识别失败，请重新框选。"
        case .empty: "未识别到文字，请框选清晰的文字区域。"
        }
    }
}

@MainActor
final class ScreenTranslation {
    private var panels: [NSPanel] = []
    private var task: Task<Void, Never>?
    private var callback: (@MainActor (Result<String, Error>?) -> Void)?

    func start(completion: @escaping @MainActor (Result<String, Error>?) -> Void) {
        cancel()
        callback = completion
        guard CGPreflightScreenCaptureAccess() || CGRequestScreenCaptureAccess() else {
            finish(.failure(CaptureError.permission))
            return
        }
        let screens = NSScreen.screens
        guard let top = screens.first?.frame.maxY else {
            finish(.failure(CaptureError.capture))
            return
        }
        for screen in screens {
            let panel = NSPanel(contentRect: screen.frame, styleMask: [.borderless, .nonactivatingPanel],
                                backing: .buffered, defer: false)
            panel.isOpaque = false
            panel.hasShadow = false
            panel.backgroundColor = .clear
            panel.hidesOnDeactivate = false
            panel.level = .screenSaver
            panel.animationBehavior = .none
            panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
            let view = RegionView(frame: NSRect(origin: .zero, size: screen.frame.size))
            view.onSelect = { [weak self] rect in
                guard let rect else { self?.cancel(); return }
                // AppKit starts at the primary display's lower left. ScreenCaptureKit starts at its upper left.
                self?.capture(CGRect(x: rect.minX, y: top - rect.maxY, width: rect.width, height: rect.height))
            }
            panel.contentView = view
            panels.append(panel)
            panel.orderFrontRegardless()
        }
    }

    func cancel() {
        task?.cancel()
        finish(nil)
    }

    private func dismissPanels() {
        for panel in panels { panel.orderOut(nil) }
        panels.removeAll()
    }

    private func finish(_ result: Result<String, Error>?) {
        dismissPanels()
        task = nil
        let completion = callback
        callback = nil
        completion?(result)
    }

    private func capture(_ rect: CGRect) {
        guard !panels.isEmpty else { return }
        dismissPanels()
        task = Task { [weak self] in
            do {
                // Give the window server time to remove the dimming layer before taking the still.
                try await Task.sleep(for: .milliseconds(80))
                let image = try await SCScreenshotManager.captureImage(in: rect)
                try Task.checkCancellation()
                let text = try await Self.recognize(image)
                if !Task.isCancelled { self?.finish(.success(text)) }
            } catch {
                guard !Task.isCancelled else { return }
                let fallback: CaptureError = CGPreflightScreenCaptureAccess() ? .capture : .permission
                self?.finish(.failure((error as? CaptureError) ?? fallback))
            }
        }
    }

    @concurrent
    nonisolated static func recognize(_ image: CGImage) async throws -> String {
        try Task.checkCancellation()
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.recognitionLanguages = ["zh-Hans", "zh-Hant", "en-US"]
        do {
            try VNImageRequestHandler(cgImage: image, options: [:]).perform([request])
        } catch {
            throw CaptureError.recognition
        }
        try Task.checkCancellation()
        let text = (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }
            .joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { throw CaptureError.empty }
        return text
    }
}

private final class RegionView: NSView {
    var onSelect: ((CGRect?) -> Void)?
    private var origin: CGPoint?
    private var region: CGRect = .zero

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .crosshair)
    }

    override func mouseDown(with event: NSEvent) {
        origin = convert(event.locationInWindow, from: nil)
        needsDisplay = true
    }

    override func mouseDragged(with event: NSEvent) {
        guard let origin else { return }
        let point = convert(event.locationInWindow, from: nil)
        region = CGRect(x: origin.x, y: origin.y, width: point.x - origin.x, height: point.y - origin.y)
            .standardized.intersection(bounds)
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        mouseDragged(with: event)
        guard region.width >= 4, region.height >= 4, let window else { onSelect?(nil); return }
        onSelect?(window.convertToScreen(convert(region, to: nil)))
    }

    override func rightMouseDown(with event: NSEvent) { onSelect?(nil) }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        ctx.setFillColor(CGColor(gray: 0, alpha: 0.32))
        ctx.fill(bounds)
        if origin != nil {
            guard !region.isEmpty else { return }
            ctx.clear(region)
            ctx.setStrokeColor(CGColor(gray: 1, alpha: 0.96))
            ctx.stroke(region, width: 1.5)
            return
        }
        let prompt: NSString = "拖动框选要翻译的文字，单击或右键取消"
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 14, weight: .medium), .foregroundColor: NSColor.white
        ]
        let size = prompt.size(withAttributes: attributes)
        let box = CGRect(x: bounds.midX - size.width / 2, y: bounds.midY - size.height / 2,
                         width: size.width, height: size.height)
        NSColor.black.withAlphaComponent(0.72).setFill()
        NSBezierPath(roundedRect: box.insetBy(dx: -18, dy: -10), xRadius: 19, yRadius: 19).fill()
        prompt.draw(at: box.origin, withAttributes: attributes)
    }
}

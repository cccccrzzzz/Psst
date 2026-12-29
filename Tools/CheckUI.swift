import AppKit
import SwiftUI
import Translation
import ScreenCaptureKit

/// Standalone integration check. Does not request permissions, install language
/// packs, modify the clipboard, or start a selection monitor.
@main @MainActor
enum CheckUI {
    static let folder = URL(fileURLWithPath: ".build/snapshots", isDirectory: true)

    static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        app.applicationIconImage = NSImage(contentsOfFile: ".build/AppIcon.icns")
        let controller = AppController()
        Task { @MainActor in
            do {
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                try await check(controller)
                print("UI checks passed")
                exit(0)
            } catch {
                print("UI check failed: \(error)")
                exit(1)
            }
        }
        app.run()
    }

    struct Failure: Error, CustomStringConvertible {
        var description: String
        init(_ description: String) { self.description = description }
    }

    static func check(_ controller: AppController) async throws {
        let settingsOnly = CommandLine.arguments.contains("--settings-only")
        if CommandLine.arguments.contains("--selection-only") {
            NSApp.appearance = NSAppearance(named: .aqua)
            try await checkSelection()
            return
        }
        if !settingsOnly { try await testRecognition() }
        let prefs = controller.preferences
        let menu = controller.makeMenu()
        guard menu.items.allSatisfy({ $0.keyEquivalent.isEmpty && ($0.submenu?.items.allSatisfy { $0.keyEquivalent.isEmpty } ?? true) }),
              !controller.enabled else { throw Failure("Unexpected shortcuts or initial state") }
        print("Menu", menu.items.map(\.title))
        controller.showSettings()
        guard let settings = NSApp.windows.first(where: { $0.identifier?.rawValue == "Psst.settings" && $0.isVisible }) else {
            throw Failure("Missing settings")
        }
        let originalFrame = settings.frame
        settings.setContentSize(SettingsView.initialSize)
        settings.center()
        for mode in [NSAppearance.Name.aqua, .darkAqua] {
            settings.appearance = NSAppearance(named: mode)
            for page in SettingsPage.allCases {
                controller.page = page
                try await snapshot(settings, "\(mode.rawValue)-\(page.rawValue)")
                guard settings.title == page.rawValue, settings.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == mode else {
                    throw Failure("Settings title or theme mismatch")
                }
            }
        }
        guard settings.styleMask.contains(.resizable),
              let toolbar = settings.toolbar, toolbar.items.count >= 2 else {
            throw Failure("Expected a resizable settings window with a split-view toolbar")
        }
        print("Settings title", settings.title, "toolbar items", toolbar.items.count)
        NSApp.appearance = NSAppearance(named: .aqua)
        settings.appearance = nil
        controller.page = .general
        settings.setContentSize(NSSize(width: 564, height: 358))
        if !AXIsProcessTrusted() {
            controller.setEnabled(true)
            guard controller.needsPermission && !controller.enabled else { throw Failure("Permission gate") }
            try await snapshot(settings, "permission")
        }
        settings.setFrame(originalFrame, display: false)
        settings.close()
        controller.showSettings()
        guard NSApp.windows.filter({ $0.identifier?.rawValue == "Psst.settings" && $0.isVisible }).count == 1,
              let reopened = NSApp.windows.first(where: { $0.identifier?.rawValue == "Psst.settings" && $0.isVisible }) else {
            throw Failure("Reopening settings")
        }
        reopened.close()
        if settingsOnly { return }
        try await checkInput(prefs)
        try await checkSelection()
    }

    static func checkInput(_ prefs: Preferences) async throws {
        let panel = TranslationPanel(preferences: prefs)
        panel.input()
        guard let input = NSApp.windows.first(where: { $0.identifier?.rawValue == "Psst.translation" && $0.isVisible }) else {
            throw Failure("Missing panel")
        }
        try await snapshot(input, "input")
        guard input.toolbar == nil, !input.styleMask.contains(.titled),
              input.contentView is NSGlassEffectView else { throw Failure("Unexpected window chrome") }
        panel.state.draft = "Good morning."
        panel.state.submit(panel.state.draft, preferences: prefs, manual: true)
        if let request = panel.state.request {
            panel.state.finish(id: request.id, outcome: .success("早上好。"))
        }
        try await setAppearance(.darkAqua, on: input)
        try await snapshot(input, "input-layout-dark")
        input.close()
        guard !input.isVisible, !panel.state.isInput else { throw Failure("Panel did not dismiss") }
    }

    static func checkSelection() async throws {
        let suite = "Psst.ui.\(UUID().uuidString)"
        let store = UserDefaults(suiteName: suite)!
        defer { store.removePersistentDomain(forName: suite) }
        let prefs = Preferences(store: store)
        let panel = TranslationPanel(preferences: prefs)
        let screen = NSScreen.main!.visibleFrame
        let point = CGPoint(x: screen.midX, y: screen.midY)
        panel.select("12345", near: point)
        try await Task.sleep(for: .milliseconds(400))
        guard panel.state.issue != nil, let output = NSApp.windows.first(where: {
            $0.identifier?.rawValue == "Psst.translation" && $0.isVisible
        }) else { throw Failure("Error not shown") }
        try await snapshot(output, "unsupported")
        let status = await LanguageAvailability().status(from: .init(identifier: "en"), to: .init(identifier: "zh-Hans"))
        print("en to zh-Hans:", status)
        if status == .installed {
            panel.select("Tomorrow", near: point)
            for _ in 0..<80 {
                if panel.state.request == nil { break }
                try await Task.sleep(for: .milliseconds(100))
            }
            try await snapshot(output, "word")
            guard output.frame.width == PanelPlacement.readingWidth(for: "Tomorrow"),
                  panel.state.source == "en", panel.state.translation?.isEmpty == false,
                  !output.isKeyWindow else { throw Failure("Short selection, language, or focus") }
            prefs.deepSeekAvailable = true
            try await snapshot(output, "compact-actions")
            prefs.deepSeekAvailable = false
            try await setAppearance(.darkAqua, on: output)
            panel.select("This is a quiet moment between the lines.", near: point)
            for _ in 0..<80 {
                if panel.state.request == nil { break }
                try await Task.sleep(for: .milliseconds(100))
            }
            try await snapshot(output, "translated")
            guard let result = panel.state.translation, !result.isEmpty else {
                throw Failure("No result: \(panel.state.issue ?? "timeout")")
            }
            print("Translation:", result)
            try await setAppearance(.aqua, on: output)
            try await snapshot(output, "sentence")
        } else {
            // Exercise layout with a marked fixture, only in this test binary.
            panel.state.submit("A quiet moment between the lines.", preferences: prefs, manual: false)
            panel.state.finish(id: panel.state.request!.id, outcome: .success("字里行间，片刻宁静。"))
            try await snapshot(output, "layout-fixture")
        }
        panel.state.showSource = true
        try await snapshot(output, "source")
        prefs.pinned = true
        defer { prefs.pinned = false }
        let originalTop = NSPoint(x: output.frame.minX, y: output.frame.maxY)
        panel.dismissSelectionIfNeeded()
        guard output.isVisible else { throw Failure("Pinned panel disappeared") }
        let alternate = NSPoint(x: screen.minX + 48, y: screen.maxY - 30)
        if await LanguageAvailability().status(from: .init(identifier: "zh-Hans"), to: .init(identifier: "en")) == .installed {
            panel.select("早上好，今天天气很好。", near: alternate)
            for _ in 0..<80 {
                if panel.state.request == nil { break }
                try await Task.sleep(for: .milliseconds(100))
            }
            try await snapshot(output, "reverse")
            guard let result = panel.state.translation, result.contains(where: { $0.isASCII && $0.isLetter }) else {
                throw Failure("Missing reverse translation")
            }
            print("Reverse translation:", result)
        }
        guard originalTop == NSPoint(x: output.frame.minX, y: output.frame.maxY) else {
            throw Failure("Lost pinned position")
        }
        output.setFrameOrigin(NSPoint(x: screen.midX - 220, y: screen.midY - 100))
        let moved = NSPoint(x: output.frame.minX, y: output.frame.maxY)
        panel.state.showSource = true
        try await Task.sleep(for: .milliseconds(220))
        guard moved == NSPoint(x: output.frame.minX, y: output.frame.maxY) else {
            throw Failure("Moved panel jumped back")
        }
        prefs.pinned = false
        let longSample = String(repeating: "Long sample. ", count: 8)
        panel.select(longSample, near: point)
        panel.state.finish(id: panel.state.request!.id, outcome: .success(String(repeating: "检查长文本的滚动和窗口边界。", count: 85)))
        try await snapshot(output, "long")
        guard screen.contains(output.frame), output.frame.width == PanelPlacement.readingWidth(for: longSample),
              output.frame.height <= 320 else { throw Failure("Long translation exceeded bounds") }
        panel.dismissSelectionIfNeeded()
        guard !output.isVisible, panel.state.original.isEmpty else { throw Failure("Did not clear selection") }
    }

    static func testRecognition() async throws {
        let image = NSImage(size: .init(width: 880, height: 144), flipped: false) { rect in
            NSColor.white.setFill()
            rect.fill()
            ("Hello Psst   你好世界" as NSString).draw(at: .init(x: 50, y: 34), withAttributes: [
                .foregroundColor: NSColor.black, .font: NSFont.systemFont(ofSize: 56, weight: .medium)
            ])
            return true
        }
        guard let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
            throw Failure("OCR fixture")
        }
        let result = try await ScreenTranslation.recognize(cg)
        print("OCR:", result)
        let cleaned = result.filter { !$0.isWhitespace }
        guard cleaned.contains("Hello") && cleaned.contains("你好世界") else { throw Failure("Bad OCR") }
    }

    static func setAppearance(_ name: NSAppearance.Name, on window: NSWindow) async throws {
        window.appearance = NSAppearance(named: name)
        // AppKit cross-fades the old and new appearances using a snapshot.
        try await Task.sleep(for: .milliseconds(700))
    }

    static func snapshot(_ window: NSWindow, _ name: String, retries: Int = 2) async throws {
        try await Task.sleep(for: .milliseconds(360))
        guard let view = window.contentView else { throw Failure("Missing content") }
        let url = folder.appendingPathComponent(name + ".png")
        let rep: NSBitmapImageRep
        if CGPreflightScreenCaptureAccess(), let shareable = try? await SCShareableContent.current,
           let own = shareable.windows.first(where: {
               $0.windowID == CGWindowID(window.windowNumber)
           }) {
            let filter: SCContentFilter
            let config = SCStreamConfiguration()
            let dark = window.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            let backdrop = CGColor(gray: dark ? 0.18 : 0.98, alpha: 1)
            defer { withExtendedLifetime(backdrop) {} }
            var frame = window.frame
            if window.contentView is NSGlassEffectView,
               let screen = window.screen,
               let display = shareable.displays.first(where: { $0.displayID == screen.deviceDescription[.init("NSScreenNumber")] as? CGDirectDisplayID }) {
                // Capture the composited glass, excluding all other apps and desktop contents.
                filter = SCContentFilter(display: display, including: [own])
                frame = frame.insetBy(dx: -26, dy: -26)
                config.sourceRect = CGRect(x: frame.minX - screen.frame.minX, y: screen.frame.maxY - frame.maxY,
                                           width: frame.width, height: frame.height)
                config.backgroundColor = backdrop
            } else {
                filter = SCContentFilter(desktopIndependentWindow: own)
            }
            config.width = Int(frame.width * 2)
            config.height = Int(frame.height * 2)
            config.showsCursor = false
            config.ignoreShadowsSingleWindow = true
            let image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
            rep = NSBitmapImageRep(cgImage: image)
            if window.contentView is NSGlassEffectView {
                let pixels = stride(from: 0, to: rep.pixelsWide, by: 12).compactMap {
                    rep.colorAt(x: $0, y: rep.pixelsHigh / 2)?.usingColorSpace(.sRGB)?.brightnessComponent
                }
                if let low = pixels.min(), let high = pixels.max(), high - low < 0.02 {
                    guard retries > 0 else { throw Failure("Empty panel screenshot: \(name)") }
                    try await snapshot(window, name, retries: retries - 1)
                    return
                }
            }
        } else {
            guard let image = view.bitmapImageRepForCachingDisplay(in: view.bounds) else {
                throw Failure("No native preview for \(name)")
            }
            view.cacheDisplay(in: view.bounds, to: image)
            rep = image
        }
        try rep.representation(using: .png, properties: [:])?.write(to: url)
        print(name, window.frame)
    }
}

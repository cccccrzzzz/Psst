import AppKit
import ApplicationServices
import Observation
import SwiftUI

@MainActor @Observable
final class AppController: NSObject, NSApplicationDelegate, NSWindowDelegate {
    let preferences = Preferences()
    private(set) var enabled = false
    private(set) var trusted = false
    private(set) var needsPermission = false
    var page: SettingsPage = .general

    @ObservationIgnored private var item: NSStatusItem?
    @ObservationIgnored private var settings: NSWindow?
    @ObservationIgnored private let monitor = SelectionMonitor()
    @ObservationIgnored private var capture: ScreenTranslation?
    @ObservationIgnored private lazy var resultPanel = TranslationPanel(preferences: preferences)
    @ObservationIgnored private var awaitingGrant = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.appearance = preferences.theme.appearance
        trusted = AXIsProcessTrusted()
        let status = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        self.item = status
        if let button = status.button {
            button.target = self
            button.action = #selector(statusClicked(_:))
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }
        updateIcon()
        monitor.onOutsideClick = { [weak self] in self?.resultPanel.dismissSelectionIfNeeded() }
        monitor.onSelection = { [weak self] text, point in
            guard let self, self.enabled else { return }
            self.resultPanel.select(text, near: point)
        }
        monitor.onPermissionLost = { [weak self] in
            self?.setEnabled(false)
            self?.trusted = false
        }
        if !UserDefaults.standard.bool(forKey: "welcomed") {
            showSettings()
            UserDefaults.standard.set(true, forKey: "welcomed")
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showSettings()
        return false
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        refreshPermission()
    }

    func applicationWillTerminate(_ notification: Notification) {
        monitor.stop()
        capture?.cancel()
        if let item { NSStatusBar.system.removeStatusItem(item) }
    }

    func setEnabled(_ value: Bool) {
        trusted = AXIsProcessTrusted()
        if value && !trusted {
            if enabled { setEnabled(false) }
            needsPermission = true
            page = .general
            showSettings()
            return
        }
        needsPermission = false
        awaitingGrant = false
        enabled = value
        if value {
            monitor.start()
        } else {
            monitor.stop()
            if !resultPanel.state.isInput { resultPanel.dismiss() }
        }
        updateIcon()
    }

    func refreshPermission() {
        trusted = AXIsProcessTrusted()
        if trusted {
            needsPermission = false
            if awaitingGrant { setEnabled(true) }
        } else if enabled {
            setEnabled(false)
        }
    }

    func openAccessibility() {
        // Only request system permission after the user clicks the explicit button.
        awaitingGrant = needsPermission
        // The SDK exposes kAXTrustedCheckOptionPrompt as a mutable C global.
        let options = ["AXTrustedCheckOptionPrompt": true]
        if AXIsProcessTrustedWithOptions(options as CFDictionary) {
            refreshPermission()
        } else if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    private func updateIcon() {
        guard let button = item?.button else { return }
        let name = enabled ? "quote.bubble.fill" : "quote.bubble"
        let label = enabled ? "Psst，划词翻译已开启" : "Psst，划词翻译已关闭"
        button.image = NSImage(systemSymbolName: name, accessibilityDescription: label)
        button.image?.isTemplate = true
        button.toolTip = label + "\n单击切换，右键打开菜单"
        button.setAccessibilityLabel(label)
    }

    @objc private func statusClicked(_ sender: NSStatusBarButton) {
        if NSApp.currentEvent?.type == .rightMouseUp {
            refreshPermission()
            let menu = makeMenu()
            item?.menu = menu
            sender.performClick(nil)
            item?.menu = nil
        } else {
            setEnabled(!enabled)
        }
    }

    func makeMenu() -> NSMenu {
        let menu = NSMenu(title: "Psst")
        func add(_ title: String, _ symbol: String, _ action: Selector, check: Bool = false) {
            let entry = menu.addItem(withTitle: title, action: action, keyEquivalent: "")
            entry.target = self
            entry.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
            entry.state = check ? .on : .off
        }
        add("划词翻译", "quote.bubble", #selector(toggleSelection), check: enabled)
        add("固定译文窗口", "pin", #selector(togglePin), check: preferences.pinned)
        menu.addItem(.separator())
        add("输入翻译…", "square.and.pencil", #selector(showInput))
        add("截图翻译…", "viewfinder", #selector(translateScreen))
        add("翻译剪贴板", "clipboard", #selector(translateClipboard))
        let languages = NSMenu(title: "目标语言")
        for language in OutputLanguage.allCases {
            let entry = languages.addItem(withTitle: language.title, action: #selector(chooseLanguage(_:)), keyEquivalent: "")
            entry.target = self
            entry.representedObject = language
            entry.state = language == preferences.target ? .on : .off
        }
        let languageItem = menu.addItem(withTitle: "目标语言", action: nil, keyEquivalent: "")
        languageItem.image = NSImage(systemSymbolName: "translate", accessibilityDescription: nil)
        languageItem.submenu = languages
        menu.addItem(.separator())
        add("设置…", "gearshape", #selector(showSettings))
        add("退出 Psst", "power", #selector(quit))
        return menu
    }

    @objc private func toggleSelection() { setEnabled(!enabled) }
    @objc private func togglePin() { preferences.pinned.toggle() }
    @objc private func quit() { NSApp.terminate(nil) }
    @objc func showInput() { resultPanel.input() }
    @objc private func chooseLanguage(_ sender: NSMenuItem) {
        if let language = sender.representedObject as? OutputLanguage { preferences.target = language }
    }

    @objc private func translateScreen() {
        guard capture == nil else { return }
        let session = ScreenTranslation()
        capture = session
        resultPanel.hideForCapture()
        session.start { [weak self] result in
            guard let self else { return }
            self.capture = nil
            switch result {
            case .success(let text): self.resultPanel.input(text, translate: true)
            case .failure(let error):
                self.resultPanel.restoreAfterCapture()
                let alert = NSAlert()
                alert.messageText = "截图翻译未完成"
                alert.informativeText = error.localizedDescription
                alert.addButton(withTitle: "好")
                NSApp.activate()
                alert.runModal()
            case nil: self.resultPanel.restoreAfterCapture()
            }
        }
    }

    @objc private func translateClipboard() {
        let text = NSPasteboard.general.string(forType: .string) ?? ""
        resultPanel.input(text, translate: !text.isEmpty)
    }

    @objc func showSettings() {
        refreshPermission()
        if let settings {
            NSApp.activate()
            if settings.isMiniaturized { settings.deminiaturize(nil) }
            settings.makeKeyAndOrderFront(nil)
            return
        }
        let host = NSHostingController(rootView: SettingsView(app: self, preferences: preferences))
        host.sizingOptions = [.minSize]
        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: SettingsView.initialSize),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered, defer: false
        )
        window.identifier = NSUserInterfaceItemIdentifier("Psst.settings")
        window.isReleasedWhenClosed = false
        window.title = "Psst 设置"
        window.contentViewController = host
        window.delegate = self
        window.setContentSize(SettingsView.initialSize)
        window.center()
        window.setFrameAutosaveName("Psst.settings.split")
        settings = window
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ notification: Notification) {
        if let window = notification.object as? NSWindow, window === settings {
            settings = nil
            awaitingGrant = false
            needsPermission = false
        }
    }
}

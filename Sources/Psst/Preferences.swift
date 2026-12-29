import AppKit
import Observation

enum ColorMode: String, CaseIterable, Identifiable {
    case system, light, dark
    var id: Self { self }
    var title: String {
        switch self {
        case .system: "跟随系统"
        case .light: "浅色"
        case .dark: "深色"
        }
    }
    var appearance: NSAppearance? {
        switch self {
        case .system: nil
        case .light: NSAppearance(named: .aqua)
        case .dark: NSAppearance(named: .darkAqua)
        }
    }
}

/// Only presentation preferences are persisted. Listening starts off at each launch.
@MainActor @Observable
final class Preferences {
    private let store: UserDefaults
    var pinned: Bool { didSet { store.set(pinned, forKey: "pinned") } }
    var showSource: Bool { didSet { store.set(showSource, forKey: "showSource") } }
    var joinLines: Bool { didSet { store.set(joinLines, forKey: "joinLines") } }
    var target: OutputLanguage { didSet { store.set(target.rawValue, forKey: "target") } }
    var theme: ColorMode {
        didSet {
            store.set(theme.rawValue, forKey: "theme")
            NSApp.appearance = theme.appearance
        }
    }
    var fontSize: Double { didSet { store.set(fontSize, forKey: "fontSize") } }
    // A hint so navigation and local translations never need a Keychain query.
    var deepSeekAvailable: Bool { didSet { store.set(deepSeekAvailable, forKey: "deepSeekAvailable") } }

    init(store: UserDefaults = .standard) {
        self.store = store
        pinned = store.bool(forKey: "pinned")
        showSource = store.bool(forKey: "showSource")
        joinLines = store.bool(forKey: "joinLines")
        deepSeekAvailable = store.bool(forKey: "deepSeekAvailable")
        theme = ColorMode(rawValue: store.string(forKey: "theme") ?? "") ?? .system
        target = OutputLanguage(rawValue: store.string(forKey: "target") ?? "") ?? .automatic
        let size = store.double(forKey: "fontSize")
        fontSize = (13...22).contains(size) ? size : 16
    }
}

enum SelectionText {
    static let limit = 12_000

    static func prepare(_ source: String, joinLines: Bool) -> String {
        let text = source.trimmingCharacters(in: .whitespacesAndNewlines)
        guard joinLines, text.contains(where: \.isNewline) else { return text }
        // Retain real hyphens, remove discretionary ones, and keep paragraph breaks.
        var result = ""
        var paragraphBreak = false
        for line in text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline) {
            let next = line.trimmingCharacters(in: .whitespaces)
            if next.isEmpty {
                paragraphBreak = !result.isEmpty
                continue
            }
            if paragraphBreak {
                result += "\n\n"
            } else if result.last == "\u{00ad}" {
                result.removeLast()
            } else if let last = result.last, last != "-", let first = next.first,
                      !(isCJK(last) && isCJK(first)) {
                result += " "
            }
            result += next
            paragraphBreak = false
        }
        return result
    }

    private static func isCJK(_ char: Character) -> Bool {
        guard let scalar = char.unicodeScalars.first else { return false }
        return (0x3000...0x9FFF).contains(scalar.value)
    }
}

@MainActor @Observable
final class TranslationState {
    var draft = "" {
        didSet {
            if isInput && draft != oldValue && !original.isEmpty {
                resetResult()
            }
        }
    }
    private(set) var isInput = false
    private(set) var original = ""
    private(set) var source: String?
    private(set) var request: TranslationRequest?
    private(set) var translation: String?
    private(set) var issue: String?
    var showSource = false
    private(set) var remoteResult: String?
    private(set) var remoteIssue: String?
    private(set) var refining = false
    var showRefinement = false
    @ObservationIgnored private var remoteTask: Task<Void, Never>?

    func input(_ value: String = "") {
        clear()
        isInput = true
        draft = value
    }

    func submit(_ value: String, preferences: Preferences, manual: Bool) {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        isInput = manual
        resetResult()
        showSource = preferences.showSource
        guard !trimmed.isEmpty else {
            issue = "请先输入或粘贴文字。"
            return
        }
        guard trimmed.count <= SelectionText.limit else {
            issue = "文字过长，请分段翻译，每次最多 12,000 字。"
            return
        }
        if !manual { draft = "" }
        original = trimmed
        let text = SelectionText.prepare(trimmed, joinLines: preferences.joinLines)
        let next = TranslationRequest(id: UUID(), text: text, target: preferences.target)
        source = next.source == "und" ? nil : next.source
        request = next
    }

    func finish(id: UUID, outcome: TranslationOutcome) {
        guard request?.id == id else { return }
        request = nil
        switch outcome {
        case .success(let text): translation = text
        case .failure(let reason): issue = reason
        }
    }

    func clear() {
        isInput = false
        draft = ""
        resetResult()
    }

    func refine(preferences: Preferences) {
        guard preferences.deepSeekAvailable, !original.isEmpty, !refining else { return }
        guard remoteResult == nil else { showRefinement.toggle(); return }
        let text = SelectionText.prepare(original, joinLines: preferences.joinLines)
        let target = preferences.target
        refining = true
        remoteIssue = nil
        remoteTask = Task { [weak self] in
            do {
                let value = try await DeepSeek.translate(text, target: target)
                guard !Task.isCancelled, let self else { return }
                remoteResult = value
                showRefinement = true
            } catch {
                guard !Task.isCancelled else { return }
                self?.remoteIssue = error.localizedDescription
            }
            self?.refining = false
            self?.remoteTask = nil
        }
    }

    func discardRefinement() {
        remoteTask?.cancel()
        remoteTask = nil
        remoteResult = nil
        remoteIssue = nil
        refining = false
        showRefinement = false
    }

    private func resetResult() {
        discardRefinement()
        request = nil
        original = ""
        source = nil
        translation = nil
        issue = nil
    }
}

import Foundation
import AppKit
import Testing
@testable import Psst

@Test func readingPanelSizes() {
    #expect(PanelPlacement.readingWidth(for: "Tomorrow") == 274)
    #expect(PanelPlacement.readingWidth(for: "This is a quiet moment between the lines.") == 326)
    #expect(PanelPlacement.readingWidth(for: "one\ntwo") == 376)
    #expect(PanelPlacement.readingWidth(for: String(repeating: "文", count: 80)) == 376)
}

@Test func mouseGesturesAndProtectedApps() {
    let start = NSPoint(x: 10, y: 30)
    #expect(!SelectionMonitor.isSelectionGesture(from: start, to: .init(x: 11, y: 32), clicks: 1))
    #expect(SelectionMonitor.isSelectionGesture(from: start, to: start, clicks: 2))
    #expect(SelectionMonitor.isSelectionGesture(from: start, to: .init(x: 7, y: 30), clicks: 1))
    #expect(SelectionMonitor.isSensitive("com.apple.Passwords"))
    #expect(SelectionMonitor.isSensitive("com.1password.1password"))
    #expect(!SelectionMonitor.isSensitive("com.apple.Preview"))
}

@Test func placementOnDisplaysWithNegativeOrigins() {
    let size = CGSize(width: 388, height: 398)
    for display in [
        CGRect(x: -1920, y: 140, width: 1920, height: 1030),
        CGRect(x: 0, y: 40, width: 1440, height: 816),
        CGRect(x: 360, y: -1100, width: 1440, height: 970)
    ] {
        for x in [display.minX, display.midX, display.maxX] {
            for y in [display.minY, display.midY, display.maxY] {
                let rect = PanelPlacement.frame(near: .init(x: x, y: y), size: size, in: display)
                #expect(display.insetBy(dx: 9, dy: 9).contains(rect))
            }
        }
    }
}

@Test func deepSeekUsesFixedEndpointAndOnlyRequestedText() throws {
    let req = try DeepSeek.makeRequest("测试", target: .automatic, key: "fake-key")
    #expect(req.url?.absoluteString == "https://api.deepseek.com/chat/completions")
    #expect(req.value(forHTTPHeaderField: "Authorization") == "Bearer fake-key")
    let data = try #require(req.httpBody)
    let json = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
    let messages = try #require(json["messages"] as? [[String: String]])
    #expect(!String(decoding: data, as: UTF8.self).contains("fake-key"))
    #expect(messages.count == 2)
    #expect(messages.last == ["role": "user", "content": "测试"])
    #expect(messages.first?["content"]?.contains("en") == true)
    #expect(throws: (any Error).self) {
        try DeepSeek.makeRequest("test", target: .french, key: "a\nb")
    }
}

@Test func deepSeekRejectsRedirectsAndIncompleteReplies() throws {
    let response = Data(#"{"choices":[{"finish_reason":"stop","message":{"content":"  译文  "}}]}"#.utf8)
    #expect(try DeepSeek.parseResponse(response, statusCode: 200) == "译文")
    for status in [301, 307, 401, 402, 429, 503] {
        #expect(throws: (any Error).self) { try DeepSeek.parseResponse(response, statusCode: status) }
    }
    let partial = Data(#"{"choices":[{"finish_reason":"length","message":{"content":"partial"}}]}"#.utf8)
    #expect(throws: (any Error).self) { try DeepSeek.parseResponse(partial, statusCode: 200) }
}

@MainActor @Test func editingDraftInvalidatesOldResult() throws {
    let state = TranslationState()
    let prefs = Preferences(store: .init(suiteName: "Psst.tests.draft")!)
    state.input("Example")
    state.submit(state.draft, preferences: prefs, manual: true)
    let request = try #require(state.request)
    #expect(state.source == request.source)
    state.draft = "Edited"
    state.finish(id: request.id, outcome: .success("旧译文"))
    #expect(state.translation == nil && state.original.isEmpty && state.draft == "Edited")
    #expect(!state.refining && state.remoteResult == nil && state.source == nil)
}

@Test func joinsWrappedLinesWithoutCorruptingRealHyphens() {
    let source = " \tBeam-\nforming and multi\u{00ad}\nmodal\nsensing.\n \n新的\n段落。  "
    #expect(SelectionText.prepare(source, joinLines: true) == "Beam-forming and multimodal sensing.\n\n新的段落。")
    #expect(SelectionText.prepare(source, joinLines: false) == source.trimmingCharacters(in: .whitespacesAndNewlines))
    #expect(SelectionText.prepare("one\r\ntwo\r\n\r\nthree", joinLines: true) == "one two\n\nthree")
}

@Test func detectsReadingLanguages() {
    #expect(TranslationRequest.sourceCode(for: "To be or not to be, that is the question.") == "en")
    #expect(TranslationRequest.sourceCode(for: "UAV") == "en")
    #expect(TranslationRequest.sourceCode(for: "毫米波通信系统").hasPrefix("zh"))
    #expect(TranslationRequest.sourceCode(for: "こんにちは、世界") == "ja")
    #expect(TranslationRequest.sourceCode(for: "한국어") == "ko")
    #expect(TranslationRequest.sourceCode(for: "123.45 %") == "und")
    #expect(OutputLanguage.automatic.targetCode(for: "zh-Hant") == "en")
    #expect(OutputLanguage.automatic.targetCode(for: "ja") == "zh-Hans")
    #expect(OutputLanguage.french.targetCode(for: "en") == "fr")
}

@MainActor @Test func ignoresStaleResultsAndClearsSensitiveText() throws {
    let domain = "Psst.tests." + UUID().uuidString
    let store = try #require(UserDefaults(suiteName: domain))
    defer { store.removePersistentDomain(forName: domain) }
    let prefs = Preferences(store: store)
    let state = TranslationState()
    #expect(!prefs.pinned && !prefs.showSource && !prefs.joinLines)
    #expect(prefs.target == .automatic)
    prefs.pinned = true
    prefs.fontSize = 18
    #expect(Preferences(store: store).pinned && Preferences(store: store).fontSize == 18)
    state.submit("old", preferences: prefs, manual: false)
    let oldID = try #require(state.request?.id)
    state.submit("new", preferences: prefs, manual: false)
    let newID = try #require(state.request?.id)
    state.finish(id: oldID, outcome: .failure("stale"))
    #expect(state.request?.id == newID && state.issue == nil)
    state.finish(id: newID, outcome: .success("新"))
    #expect(state.translation == "新" && state.source == "en")
    state.clear()
    state.finish(id: newID, outcome: .success("stale"))
    #expect(state.translation == nil && state.original.isEmpty && state.draft.isEmpty && state.source == nil)
    state.submit("  \n", preferences: prefs, manual: false)
    #expect(state.request == nil && state.issue != nil)
    state.submit(String(repeating: "a", count: 12001), preferences: prefs, manual: false)
    #expect(state.request == nil && state.issue != nil)
    #expect(store.persistentDomain(forName: domain)?.keys.sorted() == ["fontSize", "pinned"])
}

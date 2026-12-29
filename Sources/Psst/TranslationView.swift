import SwiftUI

struct TranslationView: View {
    @Bindable var state: TranslationState
    @Bindable var preferences: Preferences
    let close: () -> Void
    let resize: (CGSize) -> Void
    @State private var copied = false
    @FocusState private var editing: Bool

    private var displayedText: String? {
        state.showRefinement ? state.remoteResult : state.translation
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            actionBar
            if state.isInput {
                editor
                if state.request != nil || displayedText != nil || state.issue != nil { Divider() }
            } else if state.showSource && !state.original.isEmpty {
                limitedText(state.original, maxHeight: 80, size: 13)
                    .foregroundStyle(.secondary)
                Divider()
            }
            result
            if let failure = state.remoteIssue {
                Text(failure).foregroundStyle(.secondary).font(.callout)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 10)
        .padding(.bottom, 15)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .fixedSize(horizontal: false, vertical: true)
        .onGeometryChange(for: CGSize.self) { $0.size } action: { size in
            Task { @MainActor in resize(size) }
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .background {
            LocalTranslationTask(request: state.request) { id, outcome in
                state.finish(id: id, outcome: outcome)
            }
        }
        .onChange(of: state.isInput, initial: true) { _, active in editing = active }
        .onChange(of: displayedText) { copied = false }
        .task(id: copied) {
            guard copied else { return }
            do { try await Task.sleep(for: .seconds(1.4)) } catch { return }
            copied = false
        }
        .onChange(of: preferences.deepSeekAvailable) { _, available in
            if !available { state.discardRefinement() }
        }
        .onChange(of: preferences.target) { _, _ in
            if !state.original.isEmpty { submit() }
        }
    }

    private var actionBar: some View {
        HStack(spacing: 3) {
            ViewThatFits(in: .horizontal) {
                directionMenu(direction)
                if let source = state.source {
                    directionMenu(Self.languageName(preferences.target.targetCode(for: source)))
                }
            }
            .padding(.leading, -3)
            .layoutPriority(1)
            Color.clear
                .frame(minWidth: 4, maxWidth: .infinity, minHeight: 24)
                .contentShape(Rectangle())
                .gesture(WindowDragGesture())
                .accessibilityHidden(true)
            if !state.isInput && !state.original.isEmpty {
                PanelAction(state.showSource ? "收起原文" : "查看原文", symbol: "text.quote",
                            selected: state.showSource) { state.showSource.toggle() }
            }
            if preferences.deepSeekAvailable && !state.original.isEmpty && state.request == nil {
                if state.refining {
                    ProgressView().controlSize(.small).frame(width: 24, height: 24)
                } else {
                    PanelAction(state.showRefinement ? "切换到本机译文" : "DeepSeek 精译", symbol: "sparkles",
                                selected: state.showRefinement) { state.refine(preferences: preferences) }
                }
            }
            if let text = displayedText {
                PanelAction(copied ? "已复制" : "复制译文", symbol: copied ? "checkmark" : "doc.on.doc",
                            selected: copied) {
                    NSPasteboard.general.clearContents()
                    copied = NSPasteboard.general.setString(text, forType: .string)
                }
            }
            PanelAction(preferences.pinned ? "取消固定" : "固定译文窗口",
                        symbol: preferences.pinned ? "pin.fill" : "pin", selected: preferences.pinned) {
                preferences.pinned.toggle()
            }
            PanelAction("关闭", symbol: "xmark", action: close)
        }
        .frame(height: 24)
        .padding(.trailing, -5)
    }

    private var direction: String {
        guard let source = state.source else {
            return preferences.target == .automatic ? "自动翻译" : preferences.target.title
        }
        let target = preferences.target.targetCode(for: source)
        return "\(Self.languageName(source)) → \(Self.languageName(target))"
    }

    private func directionMenu(_ title: String) -> some View {
        Menu {
            Picker("目标语言", selection: $preferences.target) {
                ForEach(OutputLanguage.allCases) { Text($0.title).tag($0) }
            }.pickerStyle(.inline)
        } label: {
            // AppKit uses only the first image and text of a composite Menu label.
            Text(verbatim: title)
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.visible)
        .controlSize(.small)
        .foregroundStyle(.secondary)
        .frame(height: 24)
        .fixedSize(horizontal: true, vertical: false)
        .help("更改目标语言")
        .accessibilityLabel("目标语言")
        .accessibilityValue(direction)
    }

    static func languageName(_ code: String) -> String {
        if code == "zh-Hans" { return "中文" }
        if code == "zh-Hant" { return "繁中" }
        let name = Locale(identifier: "zh-Hans").localizedString(forLanguageCode: code) ?? code.uppercased()
        return name.count > 4 ? String(code.prefix(3)).uppercased() : name
    }

    private var editor: some View {
        VStack(alignment: .leading, spacing: 8) {
            TextField("输入或粘贴要翻译的文字…", text: $state.draft, axis: .vertical)
                .textFieldStyle(.plain)
                .font(.system(size: 15))
                .lineLimit(2...6)
                .focused($editing)
            HStack {
                Button("粘贴", systemImage: "clipboard") {
                    if let clip = NSPasteboard.general.string(forType: .string) { state.draft = clip }
                }.buttonStyle(.plain).foregroundStyle(.secondary).font(.callout)
                Spacer()
                Button("翻译", action: submit)
                    .buttonStyle(.borderedProminent)
                    .disabled(state.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
    }

    @ViewBuilder private var result: some View {
        if let text = displayedText {
            if state.showRefinement {
                Label("DeepSeek", systemImage: "sparkles").font(.caption).foregroundStyle(.secondary)
            }
            limitedText(text, maxHeight: 230, size: preferences.fontSize)
        } else if let error = state.issue {
            HStack {
                Text(error).font(.callout).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                if !state.isInput && !state.original.isEmpty {
                    Spacer(minLength: 3)
                    Button("重试", action: submit).controlSize(.small)
                }
            }
        } else if state.request != nil {
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text("正在翻译…").font(.callout).foregroundStyle(.secondary)
            }.frame(height: 22)
        }
    }

    private func submit() {
        state.submit(state.isInput ? state.draft : state.original, preferences: preferences, manual: state.isInput)
    }

    private func limitedText(_ text: String, maxHeight: CGFloat, size: Double) -> some View {
        let content = Text(verbatim: text).font(.system(size: size)).lineSpacing(4)
            .frame(maxWidth: .infinity, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
        return ViewThatFits(in: .vertical) {
            content
            ScrollView { content }.frame(height: maxHeight)
        }.frame(maxHeight: maxHeight, alignment: .topLeading)
    }
}

private struct PanelAction: View {
    let title: String
    let symbol: String
    let selected: Bool
    let action: () -> Void
    @State private var hovered = false

    init(_ title: String, symbol: String, selected: Bool = false, action: @escaping () -> Void) {
        self.title = title
        self.symbol = symbol
        self.selected = selected
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .regular))
                .symbolRenderingMode(.monochrome)
                .foregroundStyle(selected ? Color.accentColor : hovered ? .primary : .secondary)
                .frame(width: 24, height: 24)
                .contentShape(Circle())
                .background(hovered ? AnyShapeStyle(.quaternary) : AnyShapeStyle(.clear), in: Circle())
        }
        .buttonStyle(.plain)
        .onHover { hovered = $0 }
        .accessibilityLabel(title)
        .help(title)
    }
}

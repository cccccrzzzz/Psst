import SwiftUI

enum SettingsPage: String, CaseIterable, Identifiable {
    case general = "通用"
    case translation = "翻译"
    case appearance = "外观"
    case refinement = "精译"

    var id: Self { self }
    var symbol: String {
        switch self {
        case .general: "gearshape"
        case .translation: "translate"
        case .appearance: "circle.lefthalf.filled"
        case .refinement: "sparkles"
        }
    }
}

struct SettingsView: View {
    static let initialSize = NSSize(width: 612, height: 370)
    @Bindable var app: AppController
    @Bindable var preferences: Preferences

    private var selection: Binding<SettingsPage?> {
        Binding(get: { app.page }, set: { if let page = $0 { app.page = page } })
    }

    var body: some View {
        NavigationSplitView {
            List(selection: selection) {
                Section("Psst") {
                    ForEach(SettingsPage.allCases) { page in
                        Label(page.rawValue, systemImage: page.symbol).tag(page)
                    }
                }
            }
            .navigationSplitViewColumnWidth(min: 140, ideal: 164, max: 220)
        } detail: {
            Form {
                switch app.page {
                case .general: general
                case .translation: translation
                case .appearance: appearance
                case .refinement: RefinementSettings(preferences: preferences)
                }
            }
            .formStyle(.grouped)
            .navigationTitle(app.page.rawValue)
            .frame(minWidth: 395, minHeight: 260)
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button("输入翻译", systemImage: "square.and.pencil", action: app.showInput)
                        .help("输入翻译")
                }
            }
        }
    }

    @ViewBuilder private var general: some View {
        Section {
            Toggle(isOn: Binding(get: { app.enabled }, set: app.setEnabled)) {
                Text("划词翻译")
                Text("双击或拖选文字后，在选区旁显示译文。")
            }
            Toggle(isOn: $preferences.pinned) {
                Text("固定译文窗口")
                Text("连续划词时在同一位置更新，点别处也不收起。")
            }
        } footer: {
            Text("单击菜单栏的引号图标切换划词，右键打开菜单。")
        }
        Section {
            LabeledContent("辅助功能") {
                if app.trusted {
                    Label("已授权", systemImage: "checkmark.circle")
                } else {
                    Button("前往授权…", action: app.openAccessibility)
                }
            }
            if app.needsPermission && !app.trusted {
                LabeledContent("请在「辅助功能」中允许 Psst") {
                    Button("重新检查") { app.setEnabled(true) }
                }
            }
        } footer: {
            Text("仅划词翻译需要读取其他应用的选区。输入翻译无需授权。")
        }
    }

    @ViewBuilder private var translation: some View {
        Section {
            Picker("目标语言", selection: $preferences.target) {
                ForEach(OutputLanguage.allCases) { Text($0.title).tag($0) }
            }
        } footer: {
            Text(preferences.target == .automatic
                 ? "中文译为英语，其他语言译为简体中文。"
                 : "自动识别原文语言。")
        }
        Section {
            Toggle(isOn: $preferences.joinLines) {
                Text("合并 PDF 换行")
                Text("连接段内换行，保留空行和普通连字符。")
            }
            Toggle("在译文上方显示原文", isOn: $preferences.showSource)
        } footer: {
            Text("Apple 翻译在本机运行。首次使用可能需要下载语言包。Psst 不保存翻译历史。")
        }
    }

    @ViewBuilder private var appearance: some View {
        Section {
            Picker("外观", selection: $preferences.theme) {
                ForEach(ColorMode.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            LabeledContent("译文字号") {
                Slider(value: $preferences.fontSize, in: 13...22, step: 1)
                    .accessibilityLabel("译文字号")
                    .accessibilityValue("\(Int(preferences.fontSize)) 磅")
                Text("\(Int(preferences.fontSize)) pt").monospacedDigit()
            }
        }
        Section("译文预览") {
            if preferences.showSource {
                Text("A quiet moment between the lines.").foregroundStyle(.secondary)
            }
            Text("字里行间，片刻宁静。").font(.system(size: preferences.fontSize))
        }
    }
}

private struct RefinementSettings: View {
    @Bindable var preferences: Preferences
    @State private var key = ""
    @State private var error: String?
    @State private var confirmingRemoval = false

    var body: some View {
        Section {
            LabeledContent("DeepSeek", value: preferences.deepSeekAvailable ? "已配置" : "未配置")
            SecureField("API 密钥", text: $key,
                        prompt: Text(preferences.deepSeekAvailable ? "输入新密钥以替换" : "粘贴密钥"))
            HStack {
                if preferences.deepSeekAvailable {
                    Button("移除密钥…", role: .destructive) { confirmingRemoval = true }
                }
                Spacer()
                Button("保存到钥匙串", action: save)
                    .disabled(key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            if let error { Text(error).foregroundStyle(.red) }
        } header: {
            Text("可选服务")
        } footer: {
            Text("默认使用 Apple 本机翻译。保存密钥后，点击浮窗中的「精译」才会将当前原文发送到 DeepSeek，并按你的 API 用量计费。")
        }
        .onAppear {
            let saved = DeepSeek.hasKey()
            if preferences.deepSeekAvailable != saved { preferences.deepSeekAvailable = saved }
        }
        .onDisappear { key = "" }
        .confirmationDialog("移除这台 Mac 上保存的 DeepSeek 密钥？", isPresented: $confirmingRemoval) {
            Button("移除", role: .destructive, action: remove)
            Button("取消", role: .cancel) {}
        }
    }

    private func save() {
        do {
            try DeepSeek.saveKey(key)
            preferences.deepSeekAvailable = true
            key = ""
            error = nil
        } catch { self.error = error.localizedDescription }
    }

    private func remove() {
        do {
            try DeepSeek.removeKey()
            preferences.deepSeekAvailable = false
            key = ""
            error = nil
        } catch { self.error = error.localizedDescription }
    }
}

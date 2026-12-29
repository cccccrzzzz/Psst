import Foundation
import NaturalLanguage
import SwiftUI
import Translation

enum OutputLanguage: String, CaseIterable, Identifiable, Sendable {
    case automatic, chinese, english, japanese, korean, french, german, spanish

    var id: String { rawValue }

    var title: String {
        switch self {
        case .automatic: "自动"
        case .chinese: "简体中文"
        case .english: "英语"
        case .japanese: "日语"
        case .korean: "韩语"
        case .french: "法语"
        case .german: "德语"
        case .spanish: "西班牙语"
        }
    }

    func targetCode(for source: String) -> String {
        switch self {
        case .automatic: source.hasPrefix("zh") ? "en" : "zh-Hans"
        case .chinese: "zh-Hans"
        case .english: "en"
        case .japanese: "ja"
        case .korean: "ko"
        case .french: "fr"
        case .german: "de"
        case .spanish: "es"
        }
    }
}

struct TranslationRequest: Identifiable, Equatable, Sendable {
    let id: UUID
    let text: String
    let target: OutputLanguage
    let source: String

    init(id: UUID, text: String, target: OutputLanguage) {
        self.id = id
        self.text = text
        self.target = target
        self.source = Self.sourceCode(for: text)
    }

    static func sourceCode(for text: String) -> String {
        let sample = String(text.prefix(1200))
        let letters = sample.unicodeScalars.filter { CharacterSet.letters.contains($0) }
        guard !letters.isEmpty else { return "und" }

        let recognizer = NLLanguageRecognizer()
        recognizer.processString(sample)
        let language = recognizer.dominantLanguage

        // The recognizer often confuses isolated Chinese characters with Japanese.
        if letters.contains(where: { (0x3040...0x30FF).contains($0.value) }) { return "ja" }
        if letters.contains(where: { (0xAC00...0xD7A3).contains($0.value) }) { return "ko" }
        let han = letters.count(where: { (0x3400...0x9FFF).contains($0.value) })
        if han * 4 >= letters.count {
            return language == .traditionalChinese ? "zh-Hant" : "zh-Hans"
        }

        // Prefer English for ambiguous short Latin terms such as technical acronyms.
        if letters.allSatisfy(\.isASCII), sample.split(whereSeparator: \.isWhitespace).count <= 2 {
            let confidence = recognizer.languageHypotheses(withMaximum: 1).values.first ?? 0
            if confidence < 0.8 || letters.count < 4 { return "en" }
        }
        return language?.rawValue ?? "und"
    }
}

enum TranslationOutcome: Sendable {
    case success(String)
    case failure(String)
}

struct LocalTranslationTask: View {
    let request: TranslationRequest?
    let completion: @MainActor (UUID, TranslationOutcome) -> Void

    var body: some View {
        if let request {
            // Give each selection its own lifetime, even when the languages don't change.
            TranslationJob(request: request, completion: completion)
                .id(request.id)
        }
    }
}

private struct TranslationJob: View {
    let request: TranslationRequest
    let completion: @MainActor (UUID, TranslationOutcome) -> Void
    @State private var configuration: TranslationSession.Configuration?

    var body: some View {
        Color.clear
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .task {
                let source = request.source
                let target = request.target.targetCode(for: source)
                guard !Task.isCancelled else { return }
                guard source != "und" else {
                    completion(request.id, .failure("无法识别语言，请多选几个字。"))
                    return
                }
                guard source != target else {
                    completion(request.id, .failure("原文已是\(request.target.title)，请切换目标语言。"))
                    return
                }
                configuration = .init(
                    source: Locale.Language(identifier: source),
                    target: Locale.Language(identifier: target)
                )
            }
            .translationTask(configuration) { @Sendable [request, completion] session in
                let result: TranslationOutcome
                do {
                    // A view-bound session can ask for missing language packs on first use.
                    let response = try await session.translate(request.text)
                    result = .success(response.targetText)
                } catch {
                    result = .failure(Self.message(for: error))
                }
                await MainActor.run {
                    guard !Task.isCancelled else { return }
                    completion(request.id, result)
                }
            }
    }

    nonisolated private static func message(for error: any Error) -> String {
        switch error {
        case TranslationError.unsupportedSourceLanguage, TranslationError.unsupportedTargetLanguage,
             TranslationError.unsupportedLanguagePairing:
            "Apple 翻译暂不支持这组语言，请切换目标语言。"
        case TranslationError.unableToIdentifyLanguage, TranslationError.nothingToTranslate:
            "无法识别原文，请选择包含完整词句的文字。"
        case TranslationError.notInstalled:
            "尚未安装所需语言包，请在系统设置的「语言与地区」中下载翻译语言。"
        case is CancellationError, TranslationError.alreadyCancelled, CocoaError.userCancelled:
            "已取消翻译。首次使用时，请允许系统下载语言包。"
        default:
            "本机翻译未完成，请确认系统翻译语言包已下载后重试。"
        }
    }
}

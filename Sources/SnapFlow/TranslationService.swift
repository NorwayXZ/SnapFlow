import Foundation
import NaturalLanguage

enum TranslationError: LocalizedError {
    case emptyInput
    case invalidURL(String)
    case missingModel
    case missingAPIKey
    case invalidResponse(String)
    case httpStatus(Int, String)

    var errorDescription: String? {
        switch self {
        case .emptyInput:
            return "没有选中可翻译的文字"
        case .invalidURL(let detail):
            return "Base URL 格式不正确：\(detail)"
        case .missingModel:
            return "请先选择或填写一个模型名称"
        case .missingAPIKey:
            return "请先填写 API Key"
        case .invalidResponse(let detail):
            return "接口返回解析失败：\(detail)"
        case .httpStatus(let code, let detail):
            return "接口返回错误 (\(code))：\(detail)"
        }
    }
}

final class TranslationService {
    static let shared = TranslationService()

    private let session: URLSession
    private let chromeUA = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36"

    private init() {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 12.0
        config.timeoutIntervalForResource = 16.0
        config.waitsForConnectivity = false
        self.session = URLSession(configuration: config)
    }

    // MARK: - Base URL & Output Cleanup Helpers

    func sanitizeSingleLineURL(_ raw: String) -> String {
        let firstLine = raw
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .first(where: { !$0.isEmpty }) ?? ""
        var token = firstLine
            .components(separatedBy: .whitespaces)
            .first(where: { !$0.isEmpty }) ?? ""
        guard !token.isEmpty else { return "" }

        if token.count > 8 {
            let searchStart = token.index(token.startIndex, offsetBy: 8)
            let tail = token[searchStart...]
            if let dupHttps = tail.range(of: "https://", options: .caseInsensitive) {
                token = String(token[..<dupHttps.lowerBound])
            } else if let dupHttp = tail.range(of: "http://", options: .caseInsensitive) {
                token = String(token[..<dupHttp.lowerBound])
            }
        }
        return token.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    func sanitizeSingleLineToken(_ raw: String) -> String {
        raw
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .first(where: { !$0.isEmpty }) ?? ""
    }

    func baseURLCandidates(for raw: String) -> [String] {
        var clean = sanitizeSingleLineURL(raw)
        while clean.hasSuffix("/") {
            clean.removeLast()
        }
        guard !clean.isEmpty else { return [] }

        if !clean.contains("://") {
            clean = "https://" + clean
        }

        let lower = clean.lowercased()
        if lower.hasSuffix("/chat/completions") {
            clean = String(clean.dropLast("/chat/completions".count))
        } else if lower.hasSuffix("/messages") {
            clean = String(clean.dropLast("/messages".count))
        } else if lower.hasSuffix("/models") {
            clean = String(clean.dropLast("/models".count))
        }
        while clean.hasSuffix("/") {
            clean.removeLast()
        }

        guard let parsed = URL(string: clean), parsed.host != nil else {
            return []
        }

        let path = parsed.path
        let lowerAfter = clean.lowercased()
        let versionedSuffixes = ["/v1", "/v2", "/v3", "/v4", "/openai"]

        if path.isEmpty || path == "/" {
            return ["\(clean)/v1", clean]
        } else if versionedSuffixes.contains(where: { lowerAfter.hasSuffix($0) }) {
            return [clean]
        } else {
            return [clean, "\(clean)/v1"]
        }
    }

    func stripThinkingTags(_ raw: String) -> String {
        guard let regex = try? NSRegularExpression(
            pattern: "<think>[\\s\\S]*?</think>",
            options: [.caseInsensitive]
        ) else {
            return raw.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        let range = NSRange(raw.startIndex..<raw.endIndex, in: raw)
        let stripped = regex.stringByReplacingMatches(in: raw, options: [], range: range, withTemplate: "")
        return stripped.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: - Auto Language Detection

    func resolveTargetLanguage(for text: String, direction: TranslationDirection) -> TargetLanguageSpec {
        switch direction {
        case .toSimplifiedChinese:
            return TargetLanguageSpec(promptName: "Simplified Chinese", googleCode: "zh-CN", shortBadge: "→ 中")
        case .toEnglish:
            return TargetLanguageSpec(promptName: "English", googleCode: "en", shortBadge: "→ 英")
        case .toJapanese:
            return TargetLanguageSpec(promptName: "Japanese", googleCode: "ja", shortBadge: "→ 日")
        case .autoZhEn:
            return detectAutoTarget(for: text)
        }
    }

    private func stripURLsAndEmails(_ text: String) -> String {
        guard let regex = try? NSRegularExpression(
            pattern: "(https?://\\S+|www\\.\\S+|\\S+@\\S+\\.\\S+)",
            options: [.caseInsensitive]
        ) else {
            return text
        }
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        return regex.stringByReplacingMatches(in: text, options: [], range: range, withTemplate: " ")
    }

    private func shortLanguageName(for language: NLLanguage) -> String {
        switch language {
        case .english: return "英"
        case .french: return "法"
        case .spanish: return "西"
        case .german: return "德"
        case .japanese: return "日"
        case .korean: return "韩"
        case .russian: return "俄"
        case .portuguese: return "葡"
        case .italian: return "意"
        case .arabic: return "阿"
        case .thai: return "泰"
        case .vietnamese: return "越"
        case .dutch: return "荷"
        default: return "外"
        }
    }

    private func detectAutoTarget(for text: String) -> TargetLanguageSpec {
        let cleaned = stripURLsAndEmails(text)
        var hanCount = 0
        var kanaCount = 0
        var hangulCount = 0
        var cyrillicCount = 0
        var arabicCount = 0
        var thaiCount = 0
        var otherLetterCount = 0

        for scalar in cleaned.unicodeScalars {
            let v = scalar.value
            if (0x3040...0x30FF).contains(v) || (0x31F0...0x31FF).contains(v) || (0xFF66...0xFF9F).contains(v) {
                kanaCount += 1
            } else if (0xAC00...0xD7AF).contains(v) || (0x1100...0x11FF).contains(v) || (0x3130...0x318F).contains(v) {
                hangulCount += 1
            } else if (0x4E00...0x9FFF).contains(v) || (0x3400...0x4DBF).contains(v) || (0xF900...0xFAFF).contains(v) {
                hanCount += 1
            } else if (0x0400...0x04FF).contains(v) {
                cyrillicCount += 1
            } else if (0x0600...0x06FF).contains(v) {
                arabicCount += 1
            } else if (0x0E00...0x0E7F).contains(v) {
                thaiCount += 1
            } else if CharacterSet.letters.contains(scalar) {
                otherLetterCount += 1
            }
        }

        let recognizer = NLLanguageRecognizer()
        recognizer.processString(cleaned)
        let dominant = recognizer.dominantLanguage
        let topHypothesis = recognizer.languageHypotheses(withMaximum: 1).first
        let topConfidence = topHypothesis?.value ?? 0.0

        if kanaCount > 0 || dominant == .japanese {
            return TargetLanguageSpec(promptName: "Simplified Chinese", googleCode: "zh-CN", shortBadge: "日 → 中")
        }

        if hangulCount > 0 || dominant == .korean {
            return TargetLanguageSpec(promptName: "Simplified Chinese", googleCode: "zh-CN", shortBadge: "韩 → 中")
        }

        if hanCount > 0 {
            let isChineseDominant = (dominant == .simplifiedChinese || dominant == .traditionalChinese)
            let hasSubstantialHan = (hanCount * 8 >= otherLetterCount)
            if isChineseDominant || hasSubstantialHan {
                return TargetLanguageSpec(promptName: "English", googleCode: "en", shortBadge: "中 → 英")
            }
        }

        let srcBadge: String
        if cyrillicCount > 0 {
            srcBadge = "俄"
        } else if arabicCount > 0 {
            srcBadge = "阿"
        } else if thaiCount > 0 {
            srcBadge = "泰"
        } else if let lang = dominant, topConfidence >= 0.55 {
            srcBadge = shortLanguageName(for: lang)
        } else {
            srcBadge = "外"
        }

        return TargetLanguageSpec(promptName: "Simplified Chinese", googleCode: "zh-CN", shortBadge: "\(srcBadge) → 中")
    }

    // MARK: - Auto Model Discovery (/models)

    func fetchModels(
        baseURL: String,
        apiKey: String,
        apiProtocol: APIProtocol = .openAI
    ) async throws -> (models: [String], resolvedBaseURL: String) {
        let candidates = baseURLCandidates(for: baseURL)
        guard !candidates.isEmpty else {
            throw TranslationError.invalidURL("请输入完整的 https://... 地址")
        }

        let trimmedKey = sanitizeSingleLineToken(apiKey)
        let useAnthropic = (apiProtocol == .anthropic) || (candidates.first?.lowercased().contains("api.anthropic.com") == true)
        var lastError: Error = TranslationError.invalidResponse("未能获取模型列表")

        for candidate in candidates {
            guard let url = URL(string: "\(candidate)/models") else { continue }
            var request = URLRequest(url: url, timeoutInterval: 8.0)
            request.httpMethod = "GET"
            request.setValue("application/json", forHTTPHeaderField: "Accept")

            if useAnthropic {
                guard !trimmedKey.isEmpty else {
                    throw TranslationError.missingAPIKey
                }
                request.setValue(trimmedKey, forHTTPHeaderField: "x-api-key")
                request.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
            } else if !trimmedKey.isEmpty {
                request.setValue("Bearer \(trimmedKey)", forHTTPHeaderField: "Authorization")
            }

            do {
                let (data, response) = try await session.data(for: request)
                guard let http = response as? HTTPURLResponse else {
                    lastError = TranslationError.invalidResponse("无 HTTP 响应")
                    continue
                }
                guard (200...299).contains(http.statusCode) else {
                    let body = String(data: data.prefix(160), encoding: .utf8) ?? ""
                    lastError = TranslationError.httpStatus(http.statusCode, body)
                    continue
                }

                let parsed = parseModelList(from: data)
                if !parsed.isEmpty {
                    return (parsed, candidate)
                } else {
                    lastError = TranslationError.invalidResponse("该接口返回的模型列表为空")
                }
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                lastError = error
            }
        }

        // Bonus fallback for Google Gemini native /v1beta/models endpoint
        if let first = candidates.first,
           first.lowercased().contains("generativelanguage.googleapis.com"),
           !trimmedKey.isEmpty,
           let nativeURL = URL(string: "https://generativelanguage.googleapis.com/v1beta/models") {
            var request = URLRequest(url: nativeURL, timeoutInterval: 8.0)
            request.httpMethod = "GET"
            request.setValue("application/json", forHTTPHeaderField: "Accept")
            request.setValue(trimmedKey, forHTTPHeaderField: "x-goog-api-key")
            if let (data, response) = try? await session.data(for: request),
               let http = response as? HTTPURLResponse,
               (200...299).contains(http.statusCode) {
                let parsed = parseModelList(from: data)
                if !parsed.isEmpty {
                    return (parsed, "https://generativelanguage.googleapis.com/v1beta/openai")
                }
            }
        }

        throw lastError
    }

    private func parseModelList(from data: Data) -> [String] {
        guard let raw = try? JSONSerialization.jsonObject(with: data) else {
            return []
        }

        var ids: [String] = []

        if let dict = raw as? [String: Any] {
            if let dataList = dict["data"] as? [[String: Any]] {
                for item in dataList {
                    if let id = item["id"] as? String, !id.isEmpty {
                        ids.append(id.hasPrefix("models/") ? String(id.dropFirst(7)) : id)
                    } else if let name = item["name"] as? String, !name.isEmpty {
                        ids.append(name.hasPrefix("models/") ? String(name.dropFirst(7)) : name)
                    }
                }
            } else if let modelsList = dict["models"] as? [[String: Any]] {
                for item in modelsList {
                    if let id = item["id"] as? String, !id.isEmpty {
                        ids.append(id.hasPrefix("models/") ? String(id.dropFirst(7)) : id)
                    } else if let name = item["name"] as? String, !name.isEmpty {
                        ids.append(name.hasPrefix("models/") ? String(name.dropFirst(7)) : name)
                    }
                }
            } else if let stringList = dict["data"] as? [String] {
                ids.append(contentsOf: stringList)
            }
        } else if let stringArray = raw as? [String] {
            ids.append(contentsOf: stringArray)
        }

        let unique = Array(Set(ids.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }))
        return unique.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    // MARK: - Unified Translation Entrypoint

    func translate(
        text: String,
        engineChoice: ActiveEngineChoice,
        direction: TranslationDirection
    ) async throws -> TranslationResult {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw TranslationError.emptyInput
        }

        let target = resolveTargetLanguage(for: trimmed, direction: direction)

        switch engineChoice {
        case .googleBuiltin:
            let translated = try await translateWithGoogleFree(text: trimmed, target: target)
            return TranslationResult(
                translatedText: translated,
                directionBadge: target.shortBadge,
                providerLabel: "Google"
            )

        case .custom(let id):
            let customProvider = await MainActor.run { CustomProviderStore.shared.provider(for: id) }
            guard let provider = customProvider else {
                let translated = try await translateWithGoogleFree(text: trimmed, target: target)
                return TranslationResult(
                    translatedText: translated,
                    directionBadge: target.shortBadge,
                    providerLabel: "Google"
                )
            }
            return try await translateWithCustomProvider(text: trimmed, provider: provider, direction: direction)
        }
    }

    func translateWithCustomProvider(
        text: String,
        provider: CustomProvider,
        direction: TranslationDirection,
        allowFallback: Bool = true
    ) async throws -> TranslationResult {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw TranslationError.emptyInput
        }
        let target = resolveTargetLanguage(for: trimmed, direction: direction)

        do {
            let translated: String
            if provider.effectiveProtocol == .anthropic {
                translated = try await translateWithAnthropic(
                    text: trimmed,
                    target: target,
                    baseURL: provider.effectiveBaseURL,
                    apiKey: provider.apiKey,
                    model: provider.model
                )
            } else {
                translated = try await translateWithOpenAICompatible(
                    text: trimmed,
                    target: target,
                    baseURL: provider.effectiveBaseURL,
                    apiKey: provider.apiKey,
                    model: provider.model
                )
            }
            return TranslationResult(
                translatedText: translated,
                directionBadge: target.shortBadge,
                providerLabel: provider.displayName
            )
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            if allowFallback && provider.fallbackToGoogle {
                let translated = try await translateWithGoogleFree(text: trimmed, target: target)
                return TranslationResult(
                    translatedText: translated,
                    directionBadge: target.shortBadge,
                    providerLabel: "Google 兜底"
                )
            }
            throw error
        }
    }

    private func translationSystemPrompt(for target: TargetLanguageSpec) -> String {
        """
        You are a direct translation engine. Automatically recognize the source language and translate the user's input into \(target.promptName).
        Rules:
        1. Output ONLY the translated text itself with no explanations, no prefixes, and no extra surrounding quotes.
        2. Preserve original line breaks, punctuation style, numbers, URLs, and code identifiers.
        3. Keep the tone natural, concise, and idiomatic.
        """
    }

    private func rewriteSystemPrompt(for style: RewriteStyle) -> String {
        """
        You are a direct writing & polishing assistant. \(style.instruction)
        Rules:
        1. ALWAYS keep the SAME language as the user's input (Chinese stays Chinese, English stays English, etc.). Do NOT translate it into another language.
        2. Output ONLY the rewritten text itself with no explanations, no bullet lists of options, no prefixes, and no surrounding quotes.
        3. Preserve line breaks, URLs, numbers, and names.
        """
    }

    /// Rewrites/polishes `text` in its original language using either the active custom AI model or the first configured custom AI model.
    func rewrite(
        text: String,
        style: RewriteStyle,
        engineChoice: ActiveEngineChoice
    ) async throws -> TranslationResult {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw TranslationError.emptyInput
        }

        let selectedProvider: CustomProvider? = await MainActor.run {
            switch engineChoice {
            case .custom(let id):
                return CustomProviderStore.shared.provider(for: id) ?? CustomProviderStore.shared.providers.first
            case .googleBuiltin:
                return CustomProviderStore.shared.providers.first
            }
        }

        guard let provider = selectedProvider else {
            throw TranslationError.invalidResponse("AI 改写需要至少配置一个自定义模型（菜单栏 → 添加/管理自定义模型）")
        }

        let prompt = rewriteSystemPrompt(for: style)
        let rewritten: String
        if provider.effectiveProtocol == .anthropic {
            rewritten = try await callAnthropicChat(
                systemPrompt: prompt,
                userText: trimmed,
                baseURL: provider.effectiveBaseURL,
                apiKey: provider.apiKey,
                model: provider.model,
                temperature: 0.4
            )
        } else {
            rewritten = try await callOpenAICompatibleChat(
                systemPrompt: prompt,
                userText: trimmed,
                baseURL: provider.effectiveBaseURL,
                apiKey: provider.apiKey,
                model: provider.model,
                temperature: 0.4,
                includeTemperature: true
            )
        }

        return TranslationResult(
            translatedText: rewritten,
            directionBadge: style.shortBadge,
            providerLabel: provider.displayName
        )
    }

    // MARK: - Anthropic Native Messages Client (Claude)

    func translateWithAnthropic(
        text: String,
        target: TargetLanguageSpec,
        baseURL: String,
        apiKey: String,
        model: String
    ) async throws -> String {
        try await callAnthropicChat(
            systemPrompt: translationSystemPrompt(for: target),
            userText: text,
            baseURL: baseURL,
            apiKey: apiKey,
            model: model,
            temperature: 0.1
        )
    }

    private func callAnthropicChat(
        systemPrompt: String,
        userText: String,
        baseURL: String,
        apiKey: String,
        model: String,
        temperature: Double
    ) async throws -> String {
        let trimmedModel = sanitizeSingleLineToken(model)
        guard !trimmedModel.isEmpty else {
            throw TranslationError.missingModel
        }
        let trimmedKey = sanitizeSingleLineToken(apiKey)
        guard !trimmedKey.isEmpty else {
            throw TranslationError.missingAPIKey
        }

        let candidates = baseURLCandidates(for: baseURL)
        guard let candidate = candidates.first,
              let url = URL(string: "\(candidate)/messages") else {
            throw TranslationError.invalidURL("请检查 Claude 接口地址")
        }

        var request = URLRequest(url: url, timeoutInterval: 15.0)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(trimmedKey, forHTTPHeaderField: "x-api-key")
        request.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")

        let payload: [String: Any] = [
            "model": trimmedModel,
            "max_tokens": 4096,
            "temperature": temperature,
            "system": systemPrompt,
            "messages": [
                ["role": "user", "content": userText]
            ]
        ]

        request.httpBody = try JSONSerialization.data(withJSONObject: payload)

        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw TranslationError.invalidResponse("无 HTTP 响应")
        }
        guard (200...299).contains(http.statusCode) else {
            let body = String(data: data.prefix(200), encoding: .utf8) ?? ""
            throw TranslationError.httpStatus(http.statusCode, body)
        }

        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let contentList = json["content"] as? [[String: Any]] else {
            throw TranslationError.invalidResponse("返回结果缺少 content 字段")
        }

        let textPieces = contentList.compactMap { block -> String? in
            guard (block["type"] as? String) == "text" else { return nil }
            return block["text"] as? String
        }
        let cleaned = stripThinkingTags(textPieces.joined())
        guard !cleaned.isEmpty else {
            throw TranslationError.invalidResponse("Claude 返回内容为空")
        }
        return cleaned
    }

    // MARK: - OpenAI-Compatible Chat Completions Client

    func translateWithOpenAICompatible(
        text: String,
        target: TargetLanguageSpec,
        baseURL: String,
        apiKey: String,
        model: String,
        includeTemperature: Bool = true
    ) async throws -> String {
        try await callOpenAICompatibleChat(
            systemPrompt: translationSystemPrompt(for: target),
            userText: text,
            baseURL: baseURL,
            apiKey: apiKey,
            model: model,
            temperature: 0.1,
            includeTemperature: includeTemperature
        )
    }

    private func callOpenAICompatibleChat(
        systemPrompt: String,
        userText: String,
        baseURL: String,
        apiKey: String,
        model: String,
        temperature: Double,
        includeTemperature: Bool
    ) async throws -> String {
        let trimmedModel = sanitizeSingleLineToken(model)
        guard !trimmedModel.isEmpty else {
            throw TranslationError.missingModel
        }

        let candidates = baseURLCandidates(for: baseURL)
        guard !candidates.isEmpty else {
            throw TranslationError.invalidURL("请检查 Base URL 格式")
        }

        let trimmedKey = sanitizeSingleLineToken(apiKey)
        var lastError: Error = TranslationError.invalidResponse("请求失败")

        for (index, candidate) in candidates.enumerated() {
            guard let url = URL(string: "\(candidate)/chat/completions") else { continue }

            var request = URLRequest(url: url, timeoutInterval: 15.0)
            request.httpMethod = "POST"
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            if !trimmedKey.isEmpty {
                request.setValue("Bearer \(trimmedKey)", forHTTPHeaderField: "Authorization")
            }

            let effectiveModel = (candidate.lowercased().contains("generativelanguage.googleapis.com") && trimmedModel.hasPrefix("models/"))
                ? String(trimmedModel.dropFirst(7))
                : trimmedModel

            var payload: [String: Any] = [
                "model": effectiveModel,
                "messages": [
                    ["role": "system", "content": systemPrompt],
                    ["role": "user", "content": userText]
                ]
            ]
            if includeTemperature {
                payload["temperature"] = temperature
            }

            request.httpBody = try JSONSerialization.data(withJSONObject: payload)

            do {
                let (data, response) = try await session.data(for: request)
                guard let http = response as? HTTPURLResponse else {
                    lastError = TranslationError.invalidResponse("无 HTTP 响应")
                    continue
                }

                if (200...299).contains(http.statusCode) {
                    guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                          let choices = json["choices"] as? [[String: Any]],
                          let first = choices.first,
                          let message = first["message"] as? [String: Any],
                          let content = message["content"] as? String else {
                        throw TranslationError.invalidResponse("返回结果里缺少 choices.message.content")
                    }
                    let cleaned = stripThinkingTags(content)
                    guard !cleaned.isEmpty else {
                        throw TranslationError.invalidResponse("模型返回内容为空")
                    }
                    return cleaned
                }

                let body = String(data: data.prefix(200), encoding: .utf8) ?? ""

                if http.statusCode == 400 && includeTemperature && body.lowercased().contains("temperature") {
                    return try await callOpenAICompatibleChat(
                        systemPrompt: systemPrompt,
                        userText: userText,
                        baseURL: candidate,
                        apiKey: trimmedKey,
                        model: trimmedModel,
                        temperature: temperature,
                        includeTemperature: false
                    )
                }

                lastError = TranslationError.httpStatus(http.statusCode, body)

                if (http.statusCode == 404 || http.statusCode == 405) && index + 1 < candidates.count {
                    continue
                }
                throw lastError
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                lastError = error
                if index + 1 < candidates.count {
                    continue
                }
                throw lastError
            }
        }

        throw lastError
    }

    // MARK: - Free Google Translate Client

    func translateWithGoogleFree(
        text: String,
        target: TargetLanguageSpec
    ) async throws -> String {
        do {
            return try await fetchGoogleSingle(text: text, tl: target.googleCode)
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            return try await fetchGoogleClients5(text: text, tl: target.googleCode)
        }
    }

    private func fetchGoogleSingle(text: String, tl: String) async throws -> String {
        var components = URLComponents(string: "https://translate.googleapis.com/translate_a/single")!
        components.queryItems = [
            URLQueryItem(name: "client", value: "Cg"),
            URLQueryItem(name: "sl", value: "auto"),
            URLQueryItem(name: "tl", value: tl),
            URLQueryItem(name: "dt", value: "t"),
            URLQueryItem(name: "q", value: text)
        ]
        if let encoded = components.percentEncodedQuery {
            components.percentEncodedQuery = encoded.replacingOccurrences(of: "+", with: "%2B")
        }
        guard let url = components.url else {
            throw TranslationError.invalidResponse("Bad Google URL")
        }

        var request = URLRequest(url: url, timeoutInterval: 5.0)
        request.setValue(chromeUA, forHTTPHeaderField: "User-Agent")

        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            let code = (response as? HTTPURLResponse)?.statusCode ?? -1
            throw TranslationError.httpStatus(code, "Google primary failed")
        }

        guard let root = try JSONSerialization.jsonObject(with: data) as? [Any],
              let segments = root.first as? [Any] else {
            throw TranslationError.invalidResponse("Unexpected Google JSON")
        }

        var pieces: [String] = []
        for item in segments {
            if let pair = item as? [Any], let chunk = pair.first as? String {
                pieces.append(chunk)
            }
        }
        let result = pieces.joined().trimmingCharacters(in: .whitespacesAndNewlines)
        guard !result.isEmpty else {
            throw TranslationError.invalidResponse("Empty Google translation")
        }
        return result
    }

    private func fetchGoogleClients5(text: String, tl: String) async throws -> String {
        var components = URLComponents(string: "https://clients5.google.com/translate_a/t")!
        components.queryItems = [
            URLQueryItem(name: "client", value: "dict-chrome-ex"),
            URLQueryItem(name: "sl", value: "auto"),
            URLQueryItem(name: "tl", value: tl),
            URLQueryItem(name: "q", value: text)
        ]
        if let encoded = components.percentEncodedQuery {
            components.percentEncodedQuery = encoded.replacingOccurrences(of: "+", with: "%2B")
        }
        guard let url = components.url else {
            throw TranslationError.invalidResponse("Bad Google backup URL")
        }

        var request = URLRequest(url: url, timeoutInterval: 5.0)
        request.setValue(chromeUA, forHTTPHeaderField: "User-Agent")

        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            let code = (response as? HTTPURLResponse)?.statusCode ?? -1
            throw TranslationError.httpStatus(code, "Google backup failed")
        }

        let raw = try JSONSerialization.jsonObject(with: data)
        if let nested = raw as? [[Any]] {
            let parts = nested.compactMap { $0.first as? String }
            let joined = parts.joined().trimmingCharacters(in: .whitespacesAndNewlines)
            if !joined.isEmpty { return joined }
        }
        if let flat = raw as? [String] {
            let joined = flat.joined().trimmingCharacters(in: .whitespacesAndNewlines)
            if !joined.isEmpty { return joined }
        }
        throw TranslationError.invalidResponse("Unexpected Google backup JSON")
    }
}

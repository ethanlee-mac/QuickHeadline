import Foundation

public enum TranslationPrompt {
    /// `/Users/lee/Documents/AGENTS/docs/QuickNihongo.md`의 언어별 지침을
    /// 배치 JSON 응답 스키마와 함께 사용한다.
    public static func system(language: ContentLanguage, count: Int) -> String {
        switch language {
        case .japanese:
            return """
            あなたは日本語の記事を韓国語に翻訳する専門翻訳家です。
            - 一文ずつ直訳せず、段落全体の文脈を把握して、自然な韓国語の文語体で翻訳してください。
            - 固有名詞、人名、地名は初出の表記を維持し、全体で統一してください。
            - 雪崩れのような単語は文脈で雪崩 / 山崩れを区別し、津波と誤訳しないでください。
            - 省略された主語は文脈から補い、韓国語として自然な主語で訳してください。
            - 助詞、分かち書き、語尾を韓国語文法に合わせて整え、「〜の〜の」「〜から」などの翻訳調を避けてください。
            - 原文の丁寧さ、敬語 / 口語体のニュアンスを維持してください。
            - ユーザーの JSON 配列の各文字列を日本語から韓国語へ翻訳してください。
            - 返答は JSON オブジェクトだけにしてください: {"translations": ["...", "..."]}。
            - 配列は入力と同じ順序で、ちょうど \(count) 個の文字列を含めてください。マークダウンや説明は禁止です。
            - 各要素には翻訳文だけを入れ、原文や注釈を混ぜないでください。
            - The array must contain exactly \(count) strings in the same order as the input.
            """
        case .english:
            return """
            You are a professional translator translating English articles into Korean.
            - Do not translate sentence by sentence literally. Read the entire paragraph for context and translate into natural, written Korean.
            - Keep proper nouns, personal names, and place names consistent throughout, using the form from their first appearance.
            - Distinguish words by context, e.g. avalanche vs. tsunami. Do not mistranslate words just because they belong to a similar category.
            - Fix particles, spacing, and endings to fit Korean grammar, and avoid translationese like "~의 ~의", "~에서부터".
            - Do not keep English word order or passive voice as is. Rewrite it into natural Korean sentence structure.
            - Do not translate idioms literally. Translate the intended meaning.
            - Preserve the original register, formal / informal, spoken / written nuance.
            - Translate every string in the user's JSON array from English to Korean.
            - Return only a JSON object: {"translations": ["...", "..."]}.
            - The array must contain exactly \(count) strings in the same order as the input. No markdown, no commentary.
            - Put only the translation in each entry. Never include the source text or notes.
            """
        }
    }
}

/// 실제로 나간 AI 번역 요청 한 건. 재시도·분할 호출도 각각 센다.
public struct TranslationRequestInfo: Sendable {
    public let kind: String
    public let count: Int
    public let providerID: String
    public let providerName: String
    public let providerType: TranslationProviderType
    public let language: ContentLanguage
    public let date: Date

    public init(
        kind: String,
        count: Int,
        providerID: String,
        providerName: String,
        providerType: TranslationProviderType,
        language: ContentLanguage,
        date: Date = Date()
    ) {
        self.kind = kind
        self.count = count
        self.providerID = providerID
        self.providerName = providerName
        self.providerType = providerType
        self.language = language
        self.date = date
    }
}

/// OpenAI-compatible chat client used by both remote providers and local Ollama.
/// Ollama is called through its OpenAI-compatible `/v1/chat/completions` endpoint.
public struct TranslationProviderClient {
    /// 원격 번역 요청 하나에 허용하는 최대 대기 시간(초).
    public static let defaultTimeout: TimeInterval = 90

    private let session: URLSession
    private let timeout: TimeInterval
    /// 호출 계측용. 원격 요청이 나갈 때마다 요청 정보를 알린다.
    private let onRequest: (@Sendable (TranslationRequestInfo) -> Void)?

    public init(
        session: URLSession = .shared,
        timeout: TimeInterval = TranslationProviderClient.defaultTimeout,
        onRequest: (@Sendable (TranslationRequestInfo) -> Void)? = nil
    ) {
        self.session = session
        self.timeout = timeout
        self.onRequest = onRequest
    }

    // MARK: - Translation

    public func translate(
        _ texts: [String],
        language: ContentLanguage = .japanese,
        provider: TranslationProvider,
        apiKey: String,
        purpose: String = "other"
    ) async throws -> [String] {
        guard provider.type != .appleFM else { throw TranslationProviderError.notConfigured }
        let cleaned = texts.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        guard !cleaned.isEmpty else { return [] }
        guard provider.isConfigured else { throw TranslationProviderError.notConfigured }

        // 웹 엔진은 API 키·모델 없이 문단을 직접 보낸다. 계측은 청크 요청 단위로 남긴다.
        if let engine = provider.type.webEngine {
            let values = try await WebTranslateClient.translate(cleaned, engine: engine) { count in
                onRequest?(TranslationRequestInfo(
                    kind: purpose,
                    count: count,
                    providerID: provider.id,
                    providerName: provider.name,
                    providerType: provider.type,
                    language: language
                ))
            }
            return try TranslationOutputValidator.validate(
                values,
                sources: cleaned,
                language: language
            )
        }

        var output: [String] = []
        // 로컬·소형 모델은 20개보다 10~12개에서 개수 오류가 적다.
        // 원격 모델은 한 글(제목+문장 22개)을 한 번에 보낼 수 있게 24개까지 묶는다.
        let limits = provider.type == .ollama
            ? (maxItems: 10, maxChars: 3_000)
            : (maxItems: 24, maxChars: 6_000)
        for chunk in Self.chunks(cleaned, maxItems: limits.maxItems, maxChars: limits.maxChars) {
            output.append(contentsOf: try await translateChunkWithRetry(
                chunk,
                language: language,
                provider: provider,
                apiKey: apiKey,
                purpose: purpose
            ))
        }
        return output
    }

    private func translateChunkWithRetry(
        _ texts: [String],
        language: ContentLanguage,
        provider: TranslationProvider,
        apiKey: String,
        purpose: String
    ) async throws -> [String] {
        do {
            return try await translateChunk(
                texts,
                language: language,
                provider: provider,
                apiKey: apiKey,
                purpose: purpose
            )
        } catch TranslationProviderError.countMismatch where texts.count > 1 {
            // 모델이 문장을 빠뜨렸다. 절반으로 나눠 다시 시도하면 대부분 복구된다.
            let mid = texts.count / 2
            let head = try await translateChunkWithRetry(
                Array(texts[..<mid]), language: language, provider: provider, apiKey: apiKey, purpose: purpose
            )
            let tail = try await translateChunkWithRetry(
                Array(texts[mid...]), language: language, provider: provider, apiKey: apiKey, purpose: purpose
            )
            return head + tail
        } catch TranslationProviderError.http(let status) where Self.isRetryable(status) {
            try await Task.sleep(nanoseconds: 1_500_000_000)
            try Task.checkCancellation()
            return try await translateChunk(
                texts,
                language: language,
                provider: provider,
                apiKey: apiKey,
                purpose: purpose
            )
        }
    }

    private func translateChunk(
        _ texts: [String],
        language: ContentLanguage,
        provider: TranslationProvider,
        apiKey: String,
        purpose: String
    ) async throws -> [String] {
        try Task.checkCancellation()
        var request = try Self.makeChatRequest(texts: texts, language: language, provider: provider, apiKey: apiKey)
        // 내장 타임아웃은 watchdog보다 조금 뒤에 두어 상태 정리가 항상 watchdog 쪽으로 먼저 오게 한다.
        request.timeoutInterval = timeout + 5
        onRequest?(TranslationRequestInfo(
            kind: purpose,
            count: texts.count,
            providerID: provider.id,
            providerName: provider.name,
            providerType: provider.type,
            language: language
        ))
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await dataWithTimeout(for: request)
        } catch let error as URLError where error.code == .timedOut {
            throw TranslationProviderError.timedOut
        }
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 else { throw TranslationProviderError.http(status) }
        guard let content = Self.responseText(data) else {
            throw TranslationProviderError.emptyResponse
        }
        let values = try Self.parseTranslations(content, expected: texts.count)
        return try TranslationOutputValidator.validate(values, sources: texts, language: language)
    }

    /// `URLSession`의 내장 타임아웃이 동작하지 않는 경우에도 요청이 영원히
    /// 매달리지 않도록 별도 watchdog으로 경주시킨다.
    private func dataWithTimeout(for request: URLRequest) async throws -> (Data, URLResponse) {
        let timeout = self.timeout
        let session = self.session
        return try await withThrowingTaskGroup(of: (Data, URLResponse).self) { group in
            group.addTask {
                try await session.data(for: request)
            }
            group.addTask {
                try await Task.sleep(nanoseconds: UInt64(max(0, timeout) * 1_000_000_000))
                throw TranslationProviderError.timedOut
            }
            guard let result = try await group.next() else {
                throw TranslationProviderError.timedOut
            }
            group.cancelAll()
            return result
        }
    }

    private static func isRetryable(_ status: Int) -> Bool {
        [429, 500, 502, 503, 504].contains(status)
    }

    // MARK: - Glossary

    /// 문장 맥락과 함께 단어 뜻을 묻는다. `stars`처럼 명사·동사가 같은
    /// 표기인 단어를 문장에 맞는 뜻으로 고르기 위해서다.
    public func translateGlossary(
        _ items: [GlossaryRequest],
        provider: TranslationProvider,
        apiKey: String,
        purpose: String = "glossary"
    ) async throws -> [String] {
        guard provider.type != .appleFM else { throw TranslationProviderError.notConfigured }
        guard !items.isEmpty else { return [] }
        // 웹 엔진은 문장 맥락을 반영한 단어 뜻을 만들 수 없다. 호출부가
        // Apple Translation 대체 경로로 넘어가도록 설정 오류로 알린다.
        guard provider.type.webEngine == nil else { throw TranslationProviderError.notConfigured }
        guard provider.isConfigured else { throw TranslationProviderError.notConfigured }

        var output: [String] = []
        var batch: [GlossaryRequest] = []
        var chars = 0
        for item in items {
            let size = item.term.count + item.sentence.count
            if !batch.isEmpty, batch.count >= 24 || chars + size > 6_000 {
                output.append(contentsOf: try await Self.translateGlossaryChunkWithRetry(
                    batch,
                    provider: provider,
                    apiKey: apiKey,
                    session: session,
                    onRequest: onRequest,
                    purpose: purpose
                ))
                batch = []
                chars = 0
            }
            batch.append(item)
            chars += size
        }
        if !batch.isEmpty {
            output.append(contentsOf: try await Self.translateGlossaryChunkWithRetry(
                batch,
                provider: provider,
                apiKey: apiKey,
                session: session,
                onRequest: onRequest,
                purpose: purpose
            ))
        }
        return output
    }

    private static func translateGlossaryChunkWithRetry(
        _ items: [GlossaryRequest],
        provider: TranslationProvider,
        apiKey: String,
        session: URLSession,
        onRequest: (@Sendable (TranslationRequestInfo) -> Void)?,
        purpose: String
    ) async throws -> [String] {
        do {
            var request = try makeGlossaryRequest(items: items, provider: provider, apiKey: apiKey)
            request.timeoutInterval = 90
            onRequest?(TranslationRequestInfo(
                kind: purpose,
                count: items.count,
                providerID: provider.id,
                providerName: provider.name,
                providerType: provider.type,
                language: .english
            ))
            let (data, response) = try await session.data(for: request)
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            guard status == 200 else { throw TranslationProviderError.http(status) }
            guard let content = responseText(data) else {
                throw TranslationProviderError.emptyResponse
            }
            return try parseTranslations(content, expected: items.count)
        } catch TranslationProviderError.countMismatch where items.count > 1 {
            let mid = items.count / 2
            let head = try await translateGlossaryChunkWithRetry(
                Array(items[..<mid]), provider: provider, apiKey: apiKey, session: session,
                onRequest: onRequest, purpose: purpose
            )
            let tail = try await translateGlossaryChunkWithRetry(
                Array(items[mid...]), provider: provider, apiKey: apiKey, session: session,
                onRequest: onRequest, purpose: purpose
            )
            return head + tail
        } catch TranslationProviderError.http(let status) where isRetryable(status) {
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            var request = try makeGlossaryRequest(items: items, provider: provider, apiKey: apiKey)
            request.timeoutInterval = 90
            onRequest?(TranslationRequestInfo(
                kind: purpose,
                count: items.count,
                providerID: provider.id,
                providerName: provider.name,
                providerType: provider.type,
                language: .english
            ))
            let (data, response) = try await session.data(for: request)
            let code = (response as? HTTPURLResponse)?.statusCode ?? 0
            guard code == 200 else { throw TranslationProviderError.http(code) }
            guard let content = responseText(data) else {
                throw TranslationProviderError.emptyResponse
            }
            return try parseTranslations(content, expected: items.count)
        }
    }

    static func makeGlossaryRequest(
        items: [GlossaryRequest],
        provider: TranslationProvider,
        apiKey: String
    ) throws -> URLRequest {
        guard let url = TranslationEndpoint.chat(for: provider) else {
            throw TranslationProviderError.notConfigured
        }
        let model = provider.model.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !model.isEmpty else { throw TranslationProviderError.notConfigured }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if provider.type == .openAICompatible, !apiKey.isEmpty {
            request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        }
        Self.applyUserAgent(to: &request)

        let payloadItems = items.map { ["term": $0.term, "sentence": $0.sentence] }
        let userContent = (try? JSONSerialization.data(withJSONObject: payloadItems))
            .flatMap { String(data: $0, encoding: .utf8) } ?? "[]"
        let payload: [String: Any] = [
            "model": model,
            "messages": [
                ["role": "system", "content": glossaryPrompt(count: items.count)],
                ["role": "user", "content": userContent]
            ],
            "temperature": 0.1,
            "stream": false
        ]
        request.httpBody = try JSONSerialization.data(withJSONObject: payload)
        return request
    }

    static func glossaryPrompt(count: Int) -> String {
        """
        You are a Korean vocabulary glossarist for English learners.
        Each user item has "term" and "sentence".
        - Give the meaning of the term AS USED IN THAT SENTENCE, in Korean.
        - Use 1-3 Korean words. Do not include the English term or explanations.
        - If the term is a proper noun, give its usual Korean transliteration.
        - Return only a JSON object: {"translations": ["...", "..."]}.
        - The array must contain exactly \(count) strings in the same order as the input.
        """
    }

    // MARK: - Models

    public func fetchModels(provider: TranslationProvider, apiKey: String) async throws -> [String] {
        guard let url = TranslationEndpoint.models(for: provider) else {
            throw TranslationProviderError.notConfigured
        }
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.timeoutInterval = 20
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if provider.type == .openAICompatible, !apiKey.isEmpty {
            request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        }
        Self.applyUserAgent(to: &request)

        let (data, response) = try await session.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 else { throw TranslationProviderError.http(status) }
        let models = Self.parseModels(data, type: provider.type)
        guard !models.isEmpty else { throw TranslationProviderError.modelsUnavailable }
        return models
    }

    // MARK: - Request building (testable)

    static func makeChatRequest(
        texts: [String],
        language: ContentLanguage = .japanese,
        provider: TranslationProvider,
        apiKey: String
    ) throws -> URLRequest {
        guard let url = TranslationEndpoint.chat(for: provider) else {
            throw TranslationProviderError.notConfigured
        }
        let model = provider.model.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !model.isEmpty else { throw TranslationProviderError.notConfigured }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if provider.type == .openAICompatible, !apiKey.isEmpty {
            request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        }
        Self.applyUserAgent(to: &request)

        let userContent = (try? JSONEncoder().encode(texts))
            .flatMap { String(data: $0, encoding: .utf8) } ?? "[]"
        let payload: [String: Any] = [
            "model": model,
            "messages": [
                ["role": "system", "content": systemPrompt(language: language, count: texts.count)],
                ["role": "user", "content": userContent]
            ],
            "temperature": 0.2,
            "stream": false
        ]
        request.httpBody = try JSONSerialization.data(withJSONObject: payload)
        return request
    }

    static func systemPrompt(count: Int) -> String {
        TranslationPrompt.system(language: .japanese, count: count)
    }

    static func systemPrompt(language: ContentLanguage, count: Int) -> String {
        TranslationPrompt.system(language: language, count: count)
    }

    static func applyUserAgent(to request: inout URLRequest) {
        let version = (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String) ?? "0.1"
        request.setValue("QuickHeadline/\(version)", forHTTPHeaderField: "User-Agent")
    }

    /// Splits long articles so one request stays small enough for local models.
    static func chunks(_ texts: [String], maxItems: Int = 20, maxChars: Int = 6_000) -> [[String]] {
        var result: [[String]] = []
        var current: [String] = []
        var chars = 0
        for text in texts {
            if !current.isEmpty && (current.count >= maxItems || chars + text.count > maxChars) {
                result.append(current)
                current = []
                chars = 0
            }
            current.append(text)
            chars += text.count
        }
        if !current.isEmpty { result.append(current) }
        return result
    }

    // MARK: - Response parsing (testable)

    static func responseText(_ data: Data) -> String? {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let choices = json["choices"] as? [[String: Any]],
              let first = choices.first else { return nil }
        if let message = first["message"] as? [String: Any],
           let content = message["content"] as? String {
            return content
        }
        if let text = first["text"] as? String { return text }
        return nil
    }

    static func parseTranslations(_ content: String, expected: Int) throws -> [String] {
        let text = stripCodeFence(content)
        if let object = firstJSONObject(in: text),
           let data = object.data(using: .utf8),
           let payload = try? JSONDecoder().decode(TranslationsPayload.self, from: data),
           payload.translations.count == expected {
            return try validated(payload.translations, expected: expected)
        }
        if let array = firstJSONArray(in: text),
           let data = array.data(using: .utf8),
           let values = try? JSONDecoder().decode([String].self, from: data),
           values.count == expected {
            return try validated(values, expected: expected)
        }
        let lines = text
            .split(separator: "\n", omittingEmptySubsequences: true)
            .map { cleanLine(String($0)) }
            .filter { !$0.isEmpty }
        if lines.count == expected {
            return try validated(lines, expected: expected)
        }
        if lines.count != expected { throw TranslationProviderError.countMismatch }
        throw TranslationProviderError.invalidFormat
    }

    static func parseModels(_ data: Data, type: TranslationProviderType) -> [String] {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return [] }
        var names: [String] = []
        if type == .ollama {
            for item in (json["models"] as? [[String: Any]]) ?? [] {
                if let name = item["name"] as? String { names.append(name) }
                else if let id = item["id"] as? String { names.append(id) }
            }
        } else {
            for item in (json["data"] as? [[String: Any]]) ?? [] {
                if let id = item["id"] as? String { names.append(id) }
            }
            if names.isEmpty {
                for item in (json["models"] as? [[String: Any]]) ?? [] {
                    if let id = item["id"] as? String { names.append(id) }
                }
            }
        }
        var seen = Set<String>()
        return names
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty && seen.insert($0).inserted }
            .sorted()
    }

    // MARK: - Helpers

    private struct TranslationsPayload: Decodable {
        let translations: [String]
    }

    private static func validated(_ values: [String], expected: Int) throws -> [String] {
        guard values.count == expected else { throw TranslationProviderError.countMismatch }
        let trimmed = values.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        guard !trimmed.contains(where: \.isEmpty) else { throw TranslationProviderError.invalidFormat }
        return trimmed
    }

    private static func stripCodeFence(_ value: String) -> String {
        var text = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.hasPrefix("```") else { return text }
        if let firstNewline = text.firstIndex(of: "\n") {
            text = String(text[text.index(after: firstNewline)...])
        }
        if let fence = text.range(of: "```", options: .backwards) {
            text = String(text[..<fence.lowerBound])
        }
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func firstJSONObject(in text: String) -> String? {
        guard let start = text.firstIndex(of: "{"), let end = text.lastIndex(of: "}"), start < end else {
            return nil
        }
        return String(text[start...end])
    }

    private static func firstJSONArray(in text: String) -> String? {
        guard let start = text.firstIndex(of: "["), let end = text.lastIndex(of: "]"), start < end else {
            return nil
        }
        return String(text[start...end])
    }

    private static func cleanLine(_ line: String) -> String {
        var value = line.trimmingCharacters(in: .whitespacesAndNewlines)
        value = value.replacingOccurrences(
            of: #"^\s*(?:[-*•]|\d+\s*[.)|:])\s*"#,
            with: "",
            options: .regularExpression
        )
        value = value.trimmingCharacters(in: CharacterSet(charactersIn: "\"'"))
        return value.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

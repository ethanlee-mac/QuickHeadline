import XCTest
@testable import QuickHeadlineCore

final class TranslationProviderTests: XCTestCase {
    // MARK: - Endpoints

    func testOllamaEndpoints() {
        let provider = TranslationProvider(name: "Ollama", type: .ollama,
                                           baseURL: "http://localhost:11434", model: "qwen2.5")
        XCTAssertEqual(TranslationEndpoint.chat(for: provider)?.absoluteString,
                       "http://localhost:11434/v1/chat/completions")
        XCTAssertEqual(TranslationEndpoint.models(for: provider)?.absoluteString,
                       "http://localhost:11434/api/tags")

        let v1 = TranslationProvider(name: "Ollama", type: .ollama,
                                     baseURL: "http://localhost:11434/v1/", model: "qwen2.5")
        XCTAssertEqual(TranslationEndpoint.chat(for: v1)?.absoluteString,
                       "http://localhost:11434/v1/chat/completions")
        XCTAssertEqual(TranslationEndpoint.models(for: v1)?.absoluteString,
                       "http://localhost:11434/api/tags")
    }

    func testOpenAIEndpoints() {
        let provider = TranslationProvider(name: "OpenAI", type: .openAICompatible,
                                           baseURL: "https://api.openai.com/v1/", model: "gpt-4.1-mini")
        XCTAssertEqual(TranslationEndpoint.chat(for: provider)?.absoluteString,
                       "https://api.openai.com/v1/chat/completions")
        XCTAssertEqual(TranslationEndpoint.models(for: provider)?.absoluteString,
                       "https://api.openai.com/v1/models")

        let full = TranslationProvider(name: "Proxy", type: .openAICompatible,
                                       baseURL: "http://127.0.0.1:8080/v1/chat/completions", model: "m")
        XCTAssertEqual(TranslationEndpoint.chat(for: full)?.absoluteString,
                       "http://127.0.0.1:8080/v1/chat/completions")
    }

    func testAppleProviderHasNoNetworkEndpoint() {
        let provider = TranslationProvider(name: "Apple", type: .appleFM)
        XCTAssertNil(TranslationEndpoint.chat(for: provider))
        XCTAssertNil(TranslationEndpoint.models(for: provider))
        XCTAssertTrue(provider.isConfigured)
    }

    // MARK: - Request

    func testChatRequestCarriesModelAndAuthorization() throws {
        let provider = TranslationProvider(name: "OpenAI", type: .openAICompatible,
                                           baseURL: "https://api.openai.com/v1", model: "gpt-test")
        let request = try TranslationProviderClient.makeChatRequest(
            texts: ["こんにちは", "さようなら"],
            provider: provider,
            apiKey: "sk-test"
        )
        XCTAssertEqual(request.httpMethod, "POST")
        XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer sk-test")
        XCTAssertTrue(request.value(forHTTPHeaderField: "User-Agent")?.hasPrefix("QuickHeadline/") == true)

        let body = try XCTUnwrap(request.httpBody)
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: body) as? [String: Any])
        XCTAssertEqual(json["model"] as? String, "gpt-test")
        let messages = try XCTUnwrap(json["messages"] as? [[String: Any]])
        XCTAssertEqual(messages.count, 2)
        XCTAssertTrue((messages[0]["content"] as? String)?.contains("exactly 2") == true)
        XCTAssertEqual(messages[1]["content"] as? String, "[\"こんにちは\",\"さようなら\"]")
    }

    func testOllamaRequestOmitsAuthorization() throws {
        let provider = TranslationProvider(name: "Ollama", type: .ollama,
                                           baseURL: "http://localhost:11434", model: "qwen2.5")
        let request = try TranslationProviderClient.makeChatRequest(
            texts: ["こんにちは"], provider: provider, apiKey: "ignored"
        )
        XCTAssertNil(request.value(forHTTPHeaderField: "Authorization"))
    }

    func testUnconfiguredProviderThrows() {
        let provider = TranslationProvider(name: "OpenAI", type: .openAICompatible,
                                           baseURL: "https://api.openai.com/v1", model: "")
        XCTAssertThrowsError(try TranslationProviderClient.makeChatRequest(
            texts: ["a"], provider: provider, apiKey: "k"
        )) { error in
            XCTAssertEqual(error as? TranslationProviderError, .notConfigured)
        }
    }

    // MARK: - Response parsing

    func testParseJSONObject() throws {
        let content = #"{"translations":["안녕하세요","잘 가"]}"#
        XCTAssertEqual(try TranslationProviderClient.parseTranslations(content, expected: 2),
                       ["안녕하세요", "잘 가"])
    }

    func testParseFencedJSON() throws {
        let content = """
        ```json
        {"translations": ["아침", "저녁"]}
        ```
        """
        XCTAssertEqual(try TranslationProviderClient.parseTranslations(content, expected: 2),
                       ["아침", "저녁"])
    }

    func testParseJSONArray() throws {
        let content = #"["하나", "둘"]"#
        XCTAssertEqual(try TranslationProviderClient.parseTranslations(content, expected: 2),
                       ["하나", "둘"])
    }

    func testParseNumberedLines() throws {
        let content = """
        1. 첫 문장
        2) 두 번째
        3| 세 번째
        """
        XCTAssertEqual(try TranslationProviderClient.parseTranslations(content, expected: 3),
                       ["첫 문장", "두 번째", "세 번째"])
    }

    func testParseRejectsCountMismatch() {
        let content = #"{"translations":["하나"]}"#
        XCTAssertThrowsError(try TranslationProviderClient.parseTranslations(content, expected: 2)) { error in
            XCTAssertEqual(error as? TranslationProviderError, .countMismatch)
        }
    }

    func testParseRejectsEmptyEntry() {
        let content = #"{"translations":["하나",""]}"#
        XCTAssertThrowsError(try TranslationProviderClient.parseTranslations(content, expected: 2)) { error in
            XCTAssertEqual(error as? TranslationProviderError, .invalidFormat)
        }
    }

    func testParseModels() throws {
        let openAI = Data(#"{"data":[{"id":"gpt-b"},{"id":"gpt-a"},{"id":"gpt-a"}]}"#.utf8)
        XCTAssertEqual(TranslationProviderClient.parseModels(openAI, type: .openAICompatible),
                       ["gpt-a", "gpt-b"])

        let ollama = Data(#"{"models":[{"name":"qwen2.5:latest"},{"name":"llama3:latest"}]}"#.utf8)
        XCTAssertEqual(TranslationProviderClient.parseModels(ollama, type: .ollama),
                       ["llama3:latest", "qwen2.5:latest"])
    }

    func testChunksRespectLimits() {
        let texts = (1...45).map { "문장 \($0)" }
        let chunks = TranslationProviderClient.chunks(texts, maxItems: 20, maxChars: 6_000)
        XCTAssertEqual(chunks.map(\.count), [20, 20, 5])
    }

    // MARK: - Settings

    func testProviderSettingsActiveFallback() {
        var settings = TranslationProviderSettings.default
        XCTAssertEqual(settings.active?.type, .appleFM)

        if let index = settings.providers.firstIndex(where: { $0.type == .appleFM }) {
            settings.providers[index].enabled = false
        }
        if let index = settings.providers.firstIndex(where: { $0.type == .ollama }) {
            settings.providers[index].enabled = true
        }
        settings.activeID = "missing-id"
        XCTAssertEqual(settings.active?.type, .ollama)
    }

    func testLanguageRoutesChooseProviderAndModel() throws {
        let apple = try XCTUnwrap(TranslationProvider.defaults().first(where: { $0.type == .appleFM }))
        var ollama = try XCTUnwrap(TranslationProvider.defaults().first(where: { $0.type == .ollama }))
        ollama.enabled = true
        ollama.model = "qwen2.5"
        var settings = TranslationProviderSettings(providers: [apple, ollama], activeID: apple.id)

        // 경로가 없으면 기존 단일 선택(Apple)을 쓴다.
        XCTAssertEqual(settings.provider(for: .japanese)?.id, apple.id)
        XCTAssertEqual(settings.provider(for: .english)?.id, apple.id)

        settings.setProvider(ollama.id, for: .english)
        settings.setModel("llama3:latest", for: .english)
        XCTAssertEqual(settings.provider(for: .english)?.id, ollama.id)
        XCTAssertEqual(settings.effectiveProvider(for: .english)?.model, "llama3:latest")
        XCTAssertEqual(settings.effectiveModel(for: .english), "llama3:latest")

        // 일본어는 그대로 Apple, 영어만 원격.
        XCTAssertEqual(settings.provider(for: .japanese)?.id, apple.id)
        XCTAssertEqual(settings.appleFallback(for: .english)?.id, apple.id)
        XCTAssertNil(settings.appleFallback(for: .japanese))

        // 프로바이더를 바꾸면 모델 재정의는 지운다.
        settings.setProvider(apple.id, for: .english)
        XCTAssertEqual(settings.effectiveModel(for: .english), "")
    }

    func testLanguageRouteFallsBackWhenProviderIsDisabled() throws {
        let apple = try XCTUnwrap(TranslationProvider.defaults().first(where: { $0.type == .appleFM }))
        var ollama = try XCTUnwrap(TranslationProvider.defaults().first(where: { $0.type == .ollama }))
        ollama.enabled = true
        var settings = TranslationProviderSettings(providers: [apple, ollama], activeID: apple.id)
        settings.setProvider(ollama.id, for: .english)

        if let index = settings.providers.firstIndex(where: { $0.id == ollama.id }) {
            settings.providers[index].enabled = false
        }
        XCTAssertEqual(settings.provider(for: .english)?.id, apple.id)
    }

    func testLegacyProviderSettingsWithoutRoutesDecode() throws {
        let settings = TranslationProviderSettings.default
        let encoded = try JSONEncoder().encode(settings)
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        object.removeValue(forKey: "routes")
        let legacy = try JSONSerialization.data(withJSONObject: object)
        let decoded = try JSONDecoder().decode(TranslationProviderSettings.self, from: legacy)
        XCTAssertTrue(decoded.routes.isEmpty)
        XCTAssertEqual(decoded.provider(for: .japanese)?.id, TranslationProvider.appleID)
    }

    func testProviderSettingsRoundTrip() throws {
        let suite = "qn.tests.providers.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        var settings = TranslationProviderSettings.default
        settings.activeID = TranslationProvider.ollamaID
        TranslationProviderStore.save(settings, defaults: defaults)
        XCTAssertEqual(TranslationProviderStore.load(defaults: defaults), settings)
    }

    // MARK: - Secret store

    func testSecretStoreRoundTripAndPermissions() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("qn-secrets-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer {
            SecretStore.fileURLOverride = nil
            try? FileManager.default.removeItem(at: dir)
        }
        SecretStore.fileURLOverride = dir.appendingPathComponent("secrets.json")

        XCTAssertFalse(SecretStore.save(account: "p1", secret: "  "))
        XCTAssertTrue(SecretStore.save(account: "p1", secret: " sk-test "))
        XCTAssertEqual(SecretStore.load(account: "p1"), "sk-test")
        XCTAssertTrue(SecretStore.has(account: "p1"))

        let attributes = try FileManager.default.attributesOfItem(atPath: SecretStore.fileURL.path)
        XCTAssertEqual((attributes[.posixPermissions] as? NSNumber)?.intValue, 0o600)

        XCTAssertTrue(SecretStore.delete(account: "p1"))
        XCTAssertNil(SecretStore.load(account: "p1"))
        XCTAssertFalse(FileManager.default.fileExists(atPath: SecretStore.fileURL.path))
    }
}

// MARK: - URLProtocol stub

final class StubURLProtocol: URLProtocol {
    static var handler: ((URLRequest) -> (Int, Data))?

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let handler = Self.handler else {
            client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
            return
        }
        let (status, data) = handler(request)
        let response = HTTPURLResponse(
            url: request.url!,
            statusCode: status,
            httpVersion: "HTTP/1.1",
            headerFields: ["Content-Type": "application/json"]
        )!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: data)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}

func makeStubbedSession() -> URLSession {
    let configuration = URLSessionConfiguration.ephemeral
    configuration.protocolClasses = [StubURLProtocol.self]
    return URLSession(configuration: configuration)
}

final class TranslationProviderClientTests: XCTestCase {
    override func tearDown() {
        StubURLProtocol.handler = nil
        super.tearDown()
    }

    func testTranslateSendsAndParses() async throws {
        StubURLProtocol.handler = { request in
            XCTAssertEqual(request.url?.absoluteString, "https://api.openai.com/v1/chat/completions")
            XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer sk-test")
            let body = #"{"choices":[{"message":{"content":"{\"translations\":[\"안녕\",\"잘 가\"]}"}}]}"#
            return (200, Data(body.utf8))
        }
        let provider = TranslationProvider(name: "OpenAI", type: .openAICompatible,
                                           baseURL: "https://api.openai.com/v1", model: "gpt-test")
        let client = TranslationProviderClient(session: makeStubbedSession())
        let result = try await client.translate(["こんにちは", "さようなら"], provider: provider, apiKey: "sk-test")
        XCTAssertEqual(result, ["안녕", "잘 가"])
    }

    func testTranslateReportsHTTPFailure() async {
        StubURLProtocol.handler = { _ in (401, Data(#"{"error":"invalid key"}"#.utf8)) }
        let provider = TranslationProvider(name: "OpenAI", type: .openAICompatible,
                                           baseURL: "https://api.openai.com/v1", model: "gpt-test")
        let client = TranslationProviderClient(session: makeStubbedSession())
        do {
            _ = try await client.translate(["こんにちは"], provider: provider, apiKey: "bad")
            XCTFail("expected error")
        } catch {
            XCTAssertEqual(error as? TranslationProviderError, .http(401))
        }
    }

    func testFetchOllamaModels() async throws {
        StubURLProtocol.handler = { request in
            XCTAssertEqual(request.url?.absoluteString, "http://localhost:11434/api/tags")
            XCTAssertNil(request.value(forHTTPHeaderField: "Authorization"))
            return (200, Data(#"{"models":[{"name":"qwen2.5:latest"}]}"#.utf8))
        }
        let provider = TranslationProvider(name: "Ollama", type: .ollama,
                                           baseURL: "http://localhost:11434", model: "qwen2.5")
        let client = TranslationProviderClient(session: makeStubbedSession())
        let models = try await client.fetchModels(provider: provider, apiKey: "")
        XCTAssertEqual(models, ["qwen2.5:latest"])
    }

    func testTranslateReportsRequestInfo() async throws {
        StubURLProtocol.handler = { _ in
            let body = #"{"choices":[{"message":{"content":"{\"translations\":[\"안녕\",\"잘 가\",\"고마워\"]}"}}]}"#
            return (200, Data(body.utf8))
        }
        let provider = TranslationProvider(name: "Local", type: .ollama,
                                           baseURL: "http://localhost:11434", model: "qwen2.5")
        let box = RequestInfoBox()
        let reported = expectation(description: "request info")
        let client = TranslationProviderClient(session: makeStubbedSession()) { info in
            box.info = info
            reported.fulfill()
        }
        _ = try await client.translate(
            ["こんにちは", "さようなら", "ありがとう"],
            language: .english,
            provider: provider,
            apiKey: "",
            purpose: "body"
        )
        await fulfillment(of: [reported], timeout: 2)
        let info = try XCTUnwrap(box.info)
        XCTAssertEqual(info.kind, "body")
        XCTAssertEqual(info.count, 3)
        XCTAssertEqual(info.providerID, provider.id)
        XCTAssertEqual(info.providerName, "Local")
        XCTAssertEqual(info.providerType, .ollama)
        XCTAssertEqual(info.language, .english)
    }

    func testTranslateRejectsJapaneseRewrite() async {
        StubURLProtocol.handler = { _ in
            let body = #"{"choices":[{"message":{"content":"{\"translations\":[\"※今回は初めてエッセイを書かせていただきます。\"]}"}}]}"#
            return (200, Data(body.utf8))
        }
        let provider = TranslationProvider(name: "Local", type: .openAICompatible,
                                           baseURL: "http://127.0.0.1:8795/v1", model: "m")
        let client = TranslationProviderClient(session: makeStubbedSession())
        do {
            _ = try await client.translate(
                ["※今回は初めてのエッセイを書かせていただきます。"],
                language: .japanese,
                provider: provider,
                apiKey: ""
            )
            XCTFail("expected invalidTranslationLanguage")
        } catch {
            XCTAssertEqual(error as? TranslationProviderError, .invalidTranslationLanguage)
        }
    }

    func testTranslateTimesOutWhenServerNeverResponds() async {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [HangingURLProtocol.self]
        let client = TranslationProviderClient(
            session: URLSession(configuration: configuration),
            timeout: 0.2
        )
        let provider = TranslationProvider(name: "Hang", type: .openAICompatible,
                                           baseURL: "http://127.0.0.1:8795/v1", model: "m")
        let started = Date()
        do {
            _ = try await client.translate(["こんにちは"], provider: provider, apiKey: "")
            XCTFail("expected timedOut")
        } catch {
            XCTAssertEqual(error as? TranslationProviderError, .timedOut)
        }
        XCTAssertLessThan(Date().timeIntervalSince(started), 5)
    }
}

final class HangingURLProtocol: URLProtocol {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {}
    override func stopLoading() {}
}

final class TranslationOutputValidatorTests: XCTestCase {
    func testRejectsJapaneseRewriteWithoutHangul() {
        let value = "※今回は初めてエッセイを書かせていただきます。"
        XCTAssertFalse(TranslationOutputValidator.isAcceptable(value, language: .japanese))
        XCTAssertThrowsError(try TranslationOutputValidator.validate(
            [value],
            sources: ["※今回は初めてのエッセイを書かせていただきます。"],
            language: .japanese
        )) { error in
            XCTAssertEqual(error as? TranslationProviderError, .invalidTranslationLanguage)
        }
    }

    func testAcceptsKoreanTranslationAndMixedProperNoun() {
        XCTAssertTrue(TranslationOutputValidator.isAcceptable(
            "※이번에는 처음으로 에세이를 쓰게 되었습니다.",
            language: .japanese
        ))
        XCTAssertTrue(TranslationOutputValidator.isAcceptable(
            "아리스(ありす)가 웃었다.",
            language: .japanese
        ))
        XCTAssertEqual(
            try TranslationOutputValidator.validate(
                ["안녕", "아리스(ありす)가 웃었다."],
                sources: ["こんにちは", "ありすが笑った。"],
                language: .japanese
            ),
            ["안녕", "아리스(ありす)가 웃었다."]
        )
    }

    func testRejectsKanjiOnlyJapaneseRewriteButKeepsLatinNames() {
        XCTAssertFalse(TranslationOutputValidator.isAcceptable("東京", language: .japanese))
        XCTAssertTrue(TranslationOutputValidator.isAcceptable("ChatGPT", language: .japanese))
        XCTAssertTrue(TranslationOutputValidator.isAcceptable("ChatGPT", language: .english))
        XCTAssertFalse(TranslationOutputValidator.isAcceptable("こんにちは", language: .english))
        XCTAssertFalse(TranslationOutputValidator.isAcceptable("   ", language: .japanese))
    }

    func testCountMismatchIsReported() {
        XCTAssertThrowsError(try TranslationOutputValidator.validate(
            ["안녕"],
            sources: ["こんにちは", "さようなら"],
            language: .japanese
        )) { error in
            XCTAssertEqual(error as? TranslationProviderError, .countMismatch)
        }
    }

    func testCacheLookupIgnoresStoredJapaneseRewrite() {
        let translations = [
            TranslationCache.key("こんにちは", language: .japanese): "こんにちは",
            TranslationCache.key("さようなら", language: .japanese): "안녕히 가세요"
        ]
        XCTAssertNil(TranslationCache.lookup(translations, text: "こんにちは", language: .japanese))
        XCTAssertEqual(
            TranslationCache.lookup(translations, text: "さようなら", language: .japanese),
            "안녕히 가세요"
        )
    }
}

private final class RequestInfoBox: @unchecked Sendable {
    private let lock = NSLock()
    private var storage: TranslationRequestInfo?

    var info: TranslationRequestInfo? {
        get {
            lock.lock()
            defer { lock.unlock() }
            return storage
        }
        set {
            lock.lock()
            storage = newValue
            lock.unlock()
        }
    }
}

import Foundation

// MARK: - Provider type

public enum TranslationProviderType: String, Codable, CaseIterable, Identifiable, Sendable {
    case appleFM
    case ollama
    case openAICompatible
    /// 비공식 웹 번역 엔드포인트. API 키·모델·주소 없이 문단을 직접 보낸다.
    case googleWeb
    case edgeWeb
    case papagoWeb

    public var id: String { rawValue }

    /// 웹 번역 엔진 여부. 문단이 외부 서비스로 나가는 것을 UI에서 고지한다.
    public var isWebEngine: Bool {
        switch self {
        case .googleWeb, .edgeWeb, .papagoWeb: return true
        case .appleFM, .ollama, .openAICompatible: return false
        }
    }

    /// Local/system/web engines do not need a network address.
    public var needsBaseURL: Bool {
        switch self {
        case .ollama, .openAICompatible: return true
        case .appleFM, .googleWeb, .edgeWeb, .papagoWeb: return false
        }
    }
    public var needsModel: Bool {
        switch self {
        case .ollama, .openAICompatible: return true
        case .appleFM, .googleWeb, .edgeWeb, .papagoWeb: return false
        }
    }
    /// Ollama normally runs without a key; OpenAI-compatible servers usually need one.
    public var needsAPIKey: Bool { self == .openAICompatible }
}

// MARK: - Provider configuration

/// One translation provider. The API key is **not** stored here — only the
/// `secretID` that names an entry in `SecretStore`.
public struct TranslationProvider: Codable, Identifiable, Equatable, Sendable {
    public var id: String
    public var name: String
    public var type: TranslationProviderType
    public var baseURL: String
    public var model: String
    public var secretID: String
    public var enabled: Bool

    public init(
        id: String = UUID().uuidString,
        name: String,
        type: TranslationProviderType,
        baseURL: String = "",
        model: String = "",
        secretID: String = "",
        enabled: Bool = true
    ) {
        self.id = id
        self.name = name
        self.type = type
        self.baseURL = baseURL
        self.model = model
        self.secretID = secretID
        self.enabled = enabled
    }

    public static let appleID = "local-apple"
    public static let ollamaID = "local-ollama"
    public static let openAIID = "openai-compatible"

    public static func defaults() -> [TranslationProvider] {
        [
            TranslationProvider(
                id: appleID,
                name: "Apple Translation",
                type: .appleFM
            ),
            TranslationProvider(
                id: ollamaID,
                name: "Ollama (로컬)",
                type: .ollama,
                baseURL: "http://localhost:11434",
                model: "",
                enabled: false
            ),
            TranslationProvider(
                id: openAIID,
                name: "OpenAI 호환",
                type: .openAICompatible,
                baseURL: "https://api.openai.com/v1",
                model: "",
                secretID: openAIID,
                enabled: false
            )
        ]
    }

    /// True when the provider has everything needed to build a request.
    public var isConfigured: Bool {
        switch type {
        case .appleFM, .googleWeb, .edgeWeb, .papagoWeb:
            return true
        case .ollama, .openAICompatible:
            return TranslationEndpoint.chat(for: self) != nil
                && !model.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
    }

    /// Template used by the "add provider" menu.
    public static func newProvider(type: TranslationProviderType, existing: [TranslationProvider]) -> TranslationProvider {
        let base: String
        switch type {
        case .appleFM: base = "Apple Translation"
        case .ollama: base = "Ollama (로컬)"
        case .openAICompatible: base = "OpenAI 호환"
        case .googleWeb: base = "구글 웹 번역"
        case .edgeWeb: base = "엣지 웹 번역"
        case .papagoWeb: base = "파파고"
        }
        var name = base
        var n = 2
        while existing.contains(where: { $0.name == name }) {
            name = "\(base) \(n)"
            n += 1
        }
        let id = UUID().uuidString
        return TranslationProvider(
            id: id,
            name: name,
            type: type,
            baseURL: type == .ollama ? "http://localhost:11434" : type == .openAICompatible ? "https://api.openai.com/v1" : "",
            model: "",
            secretID: type == .openAICompatible ? id : ""
        )
    }
}

public struct TranslationProviderSettings: Codable, Equatable, Sendable {
    /// 언어별 번역 경로. 키는 `ContentLanguage.rawValue`(ja/en).
    public struct Route: Codable, Equatable, Sendable {
        public var providerID: String
        /// 비어 있으면 프로바이더에 저장된 모델을 쓴다.
        public var model: String

        public init(providerID: String, model: String = "") {
            self.providerID = providerID
            self.model = model
        }
    }

    public var providers: [TranslationProvider]
    public var activeID: String
    public var routes: [String: Route]

    public init(
        providers: [TranslationProvider],
        activeID: String,
        routes: [String: Route] = [:]
    ) {
        self.providers = providers
        self.activeID = activeID
        self.routes = routes
    }

    private enum CodingKeys: String, CodingKey {
        case providers, activeID, routes
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        providers = try c.decodeIfPresent([TranslationProvider].self, forKey: .providers)
            ?? TranslationProvider.defaults()
        activeID = try c.decodeIfPresent(String.self, forKey: .activeID)
            ?? TranslationProvider.appleID
        routes = try c.decodeIfPresent([String: Route].self, forKey: .routes) ?? [:]
    }

    public static let `default` = TranslationProviderSettings(
        providers: TranslationProvider.defaults(),
        activeID: TranslationProvider.appleID
    )

    public var enabledProviders: [TranslationProvider] {
        providers.filter(\.enabled)
    }

    /// 기존 단일 선택. 마이그레이션 전 데이터와 테스트 호환용이다.
    public var active: TranslationProvider? {
        if let selected = providers.first(where: { $0.id == activeID }), selected.enabled {
            return selected
        }
        return providers.first(where: \.enabled)
    }

    /// 언어에 배정된 경로. 없으면 기존 단일 선택을 그대로 쓴다.
    public func route(for language: ContentLanguage) -> Route {
        routes[language.rawValue] ?? Route(providerID: activeID)
    }

    /// 언어에 실제로 쓸 프로바이더. 배정된 프로바이더가 꺼졌거나 없으면
    /// 기존 단일 선택 → 첫 사용 프로바이더 순으로 물러난다.
    public func provider(for language: ContentLanguage) -> TranslationProvider? {
        let route = route(for: language)
        if let selected = providers.first(where: { $0.id == route.providerID }), selected.enabled {
            return selected
        }
        if let fallback = providers.first(where: { $0.id == activeID }), fallback.enabled {
            return fallback
        }
        return providers.first(where: \.enabled)
    }

    /// 모델 재정의를 적용한 프로바이더. 원격 호출은 이 값을 쓴다.
    public func effectiveProvider(for language: ContentLanguage) -> TranslationProvider? {
        guard var provider = provider(for: language) else { return nil }
        let override = route(for: language).model.trimmingCharacters(in: .whitespacesAndNewlines)
        if !override.isEmpty {
            provider.model = override
        }
        return provider
    }

    public func effectiveModel(for language: ContentLanguage) -> String {
        let override = route(for: language).model.trimmingCharacters(in: .whitespacesAndNewlines)
        if !override.isEmpty { return override }
        return provider(for: language)?.model ?? ""
    }

    /// 현재 라우팅에서 Apple Translation 언어팩이 필요한 언어만 추린다.
    /// 첫 실행 게이트와 번역 호출이 이 목록을 기준으로 판단한다.
    public func appleRoutedLanguages(in languages: [ContentLanguage]) -> [ContentLanguage] {
        languages.filter { effectiveProvider(for: $0)?.type == .appleFM }
    }

    /// 원격 번역이 실패했을 때 쓸 Apple 폴백. 이미 Apple이면 nil.
    public func appleFallback(for language: ContentLanguage) -> TranslationProvider? {
        guard effectiveProvider(for: language)?.type != .appleFM,
              let apple = providers.first(where: {
                  $0.id == TranslationProvider.appleID && $0.enabled
              }) else { return nil }
        return apple
    }

    public mutating func setProvider(_ id: String, for language: ContentLanguage) {
        var route = route(for: language)
        route.providerID = id
        route.model = ""
        routes[language.rawValue] = route
    }

    public mutating func setModel(_ model: String, for language: ContentLanguage) {
        var route = route(for: language)
        route.model = model
        routes[language.rawValue] = route
    }
}

public enum TranslationProviderStore {
    public static let key = "qh.translation.providers.v1"

    public static func load(defaults: UserDefaults = .standard) -> TranslationProviderSettings {
        if let data = defaults.data(forKey: key),
           let value = try? JSONDecoder().decode(TranslationProviderSettings.self, from: data),
           !value.providers.isEmpty {
            return value
        }
        if defaults === UserDefaults.standard,
           let data = LegacyDefaults.suite()?.data(forKey: LegacyDefaults.providersKey),
           let value = try? JSONDecoder().decode(TranslationProviderSettings.self, from: data),
           !value.providers.isEmpty {
            save(value, defaults: defaults)
            return value
        }
        return .default
    }

    public static func save(_ settings: TranslationProviderSettings, defaults: UserDefaults = .standard) {
        guard let data = try? JSONEncoder().encode(settings) else { return }
        defaults.set(data, forKey: key)
    }
}

// MARK: - Endpoint resolution

public enum TranslationEndpoint {
    /// Accepts a base URL or a complete `/chat/completions` URL.
    public static func chat(for provider: TranslationProvider) -> URL? {
        switch provider.type {
        case .ollama, .openAICompatible: break
        case .appleFM, .googleWeb, .edgeWeb, .papagoWeb: return nil
        }
        let base = normalized(provider.baseURL)
        guard !base.isEmpty else { return nil }
        if base.hasSuffix("/chat/completions") { return URL(string: base) }
        if provider.type == .ollama {
            if base.hasSuffix("/v1") { return URL(string: base + "/chat/completions") }
            return URL(string: base + "/v1/chat/completions")
        }
        return URL(string: base + "/chat/completions")
    }

    /// Ollama exposes `/api/tags`; OpenAI-compatible servers expose `/models`.
    public static func models(for provider: TranslationProvider) -> URL? {
        switch provider.type {
        case .ollama, .openAICompatible: break
        case .appleFM, .googleWeb, .edgeWeb, .papagoWeb: return nil
        }
        let base = normalized(provider.baseURL)
        guard !base.isEmpty else { return nil }
        if base.hasSuffix("/models") { return URL(string: base) }
        if provider.type == .ollama {
            let host = base.hasSuffix("/v1") ? String(base.dropLast(3)) : base
            return URL(string: host + "/api/tags")
        }
        return URL(string: base + "/models")
    }

    public static func normalized(_ value: String) -> String {
        var text = value.trimmingCharacters(in: .whitespacesAndNewlines)
        while text.hasSuffix("/") { text.removeLast() }
        return text
    }
}

// MARK: - Errors

public enum TranslationProviderError: Error, LocalizedError, Equatable, Sendable {
    case notConfigured
    case http(Int)
    case network
    case emptyResponse
    case invalidFormat
    case countMismatch
    case modelsUnavailable
    case timedOut
    case invalidTranslationLanguage

    public var errorDescription: String? {
        switch self {
        case .notConfigured: return "번역 서버 설정을 확인해 주세요."
        case .http(let code): return "번역 서버가 응답하지 않았어요. (\(code))"
        case .network: return "번역 서버에 연결하지 못했어요. 네트워크를 확인해 주세요."
        case .emptyResponse: return "번역 서버가 빈 응답을 보냈어요."
        case .invalidFormat: return "번역 결과 형식이 올바르지 않아요."
        case .countMismatch: return "번역 문장 수가 원문과 맞지 않아요."
        case .modelsUnavailable: return "모델 목록을 불러오지 못했어요."
        case .timedOut: return "번역 서버 응답이 시간 안에 오지 않았어요."
        case .invalidTranslationLanguage: return "번역 결과가 한국어로 번역되지 않았어요."
        }
    }

    public var code: String {
        switch self {
        case .notConfigured: return "E-MACOS-MODEL-0503"
        case .http, .network, .timedOut: return "E-MACOS-MODEL-0502"
        case .emptyResponse, .invalidFormat, .countMismatch, .invalidTranslationLanguage:
            return "E-MACOS-MODEL-0504"
        case .modelsUnavailable: return "E-MACOS-MODEL-0505"
        }
    }
}

// MARK: - API keys on disk

/// API keys live in `~/Library/Application Support/QuickHeadline/secrets.json`
/// with 0700 directory / 0600 file permissions. Ad-hoc signed builds must not
/// use the legacy Keychain ACL because the signature changes on every build.
public enum SecretStore {
    /// Test hook — never set in app code.
    static var fileURLOverride: URL?

    public static var fileURL: URL {
        if let fileURLOverride { return fileURLOverride }
        let base = (try? QNPaths.appSupport())
            ?? FileManager.default.temporaryDirectory.appendingPathComponent("QuickHeadline", isDirectory: true)
        return base.appendingPathComponent("secrets.json")
    }

    public static func load(account: String) -> String? {
        guard !account.isEmpty else { return nil }
        guard let value = all()[account], !value.isEmpty else { return nil }
        return value
    }

    public static func has(account: String) -> Bool { load(account: account) != nil }

    @discardableResult
    public static func save(account: String, secret: String) -> Bool {
        let trimmed = secret.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !account.isEmpty, !trimmed.isEmpty else { return false }
        var dict = all()
        dict[account] = trimmed
        return write(dict)
    }

    @discardableResult
    public static func delete(account: String) -> Bool {
        guard !account.isEmpty else { return true }
        var dict = all()
        guard dict.removeValue(forKey: account) != nil else { return true }
        return write(dict)
    }

    static func all() -> [String: String] {
        guard let data = try? Data(contentsOf: fileURL),
              let dict = try? JSONDecoder().decode([String: String].self, from: data) else { return [:] }
        return dict
    }

    static func write(_ dict: [String: String]) -> Bool {
        let fm = FileManager.default
        let dir = fileURL.deletingLastPathComponent()
        do {
            try fm.createDirectory(at: dir, withIntermediateDirectories: true,
                                   attributes: [.posixPermissions: 0o700])
            if dict.isEmpty {
                try? fm.removeItem(at: fileURL)
                return true
            }
            let data = try JSONEncoder().encode(dict)
            try data.write(to: fileURL, options: [.atomic])
            try? fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: fileURL.path)
            return true
        } catch {
            return false
        }
    }
}

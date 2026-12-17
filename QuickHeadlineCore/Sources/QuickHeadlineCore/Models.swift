import Foundation

// MARK: - Content

public struct Source: Codable, Identifiable, Hashable, Sendable {
    public enum Kind: String, Codable, Sendable {
        case creator, magazine, hashtag, article, bundled, feed
    }

    public var id: UUID
    public var kind: Kind
    public var url: String
    public var title: String
    public var category: String
    public var addedAt: Date
    public var lastFetchedAt: Date?
    public var etag: String?
    public var isEnabled: Bool
    /// 이 소스가 제공하는 콘텐츠 언어. 기존 데이터는 일본어로 디코드한다.
    public var language: ContentLanguage

    public init(
        id: UUID = UUID(),
        kind: Kind,
        url: String,
        title: String,
        category: String,
        addedAt: Date = Date(),
        lastFetchedAt: Date? = nil,
        etag: String? = nil,
        isEnabled: Bool = true,
        language: ContentLanguage = .japanese
    ) {
        self.id = id
        self.kind = kind
        self.url = url
        self.title = title
        self.category = category
        self.addedAt = addedAt
        self.lastFetchedAt = lastFetchedAt
        self.etag = etag
        self.isEnabled = isEnabled
        self.language = language
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        kind = try c.decode(Kind.self, forKey: .kind)
        url = try c.decode(String.self, forKey: .url)
        title = try c.decode(String.self, forKey: .title)
        category = try c.decode(String.self, forKey: .category)
        addedAt = try c.decode(Date.self, forKey: .addedAt)
        lastFetchedAt = try c.decodeIfPresent(Date.self, forKey: .lastFetchedAt)
        etag = try c.decodeIfPresent(String.self, forKey: .etag)
        isEnabled = try c.decodeIfPresent(Bool.self, forKey: .isEnabled) ?? true
        language = try c.decodeIfPresent(ContentLanguage.self, forKey: .language) ?? .japanese
    }
}

public struct Token: Codable, Hashable, Sendable, Identifiable {
    public var id: String { surface + "|" + reading }
    public var surface: String
    public var reading: String
    public var meaning: String?

    public init(surface: String, reading: String, meaning: String? = nil) {
        self.surface = surface
        self.reading = reading
        self.meaning = meaning
    }
}

public struct GlossaryEntry: Codable, Hashable, Sendable, Identifiable {
    public var id: String { term }
    public var term: String
    public var meaning: String

    public init(term: String, meaning: String) {
        self.term = term
        self.meaning = meaning
    }
}

public struct Sentence: Codable, Identifiable, Hashable, Sendable {
    public var id: UUID
    public var index: Int
    public var text: String
    public var reading: String
    public var meaning: String
    public var tokens: [Token]
    /// 영어 3줄의 가운데 줄. 일본어에서는 비어 있다.
    public var glossary: [GlossaryEntry]

    public init(
        id: UUID = UUID(),
        index: Int,
        text: String,
        reading: String,
        meaning: String,
        tokens: [Token] = [],
        glossary: [GlossaryEntry] = []
    ) {
        self.id = id
        self.index = index
        self.text = text
        self.reading = reading
        self.meaning = meaning
        self.tokens = tokens
        self.glossary = glossary
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        index = try c.decode(Int.self, forKey: .index)
        text = try c.decode(String.self, forKey: .text)
        reading = try c.decodeIfPresent(String.self, forKey: .reading) ?? ""
        meaning = try c.decodeIfPresent(String.self, forKey: .meaning) ?? ""
        tokens = try c.decodeIfPresent([Token].self, forKey: .tokens) ?? []
        glossary = try c.decodeIfPresent([GlossaryEntry].self, forKey: .glossary) ?? []
    }
}

public struct Article: Codable, Identifiable, Hashable, Sendable {
    public var id: UUID
    public var sourceID: UUID?
    public var noteKey: String
    public var title: String
    public var titleReading: String
    public var titleMeaning: String
    public var author: String
    public var url: String
    public var publishedAt: Date
    public var thumbnailURL: String?
    public var sentences: [Sentence]
    public var category: String
    public var isPaid: Bool
    public var isSample: Bool
    public var fetchedAt: Date
    public var bodyPath: String?
    public var initialPercent: Double?
    public var currentPercent: Double
    public var needsTranslation: Bool
    /// 글의 콘텐츠 언어. 기존 데이터는 일본어로 디코드한다.
    public var language: ContentLanguage

    public init(
        id: UUID = UUID(),
        sourceID: UUID? = nil,
        noteKey: String,
        title: String,
        titleReading: String,
        titleMeaning: String,
        author: String,
        url: String,
        publishedAt: Date,
        thumbnailURL: String? = nil,
        sentences: [Sentence],
        category: String,
        isPaid: Bool = false,
        isSample: Bool = false,
        fetchedAt: Date = Date(),
        bodyPath: String? = nil,
        initialPercent: Double? = nil,
        currentPercent: Double = 0,
        needsTranslation: Bool = false,
        language: ContentLanguage = .japanese
    ) {
        self.id = id
        self.sourceID = sourceID
        self.noteKey = noteKey
        self.title = title
        self.titleReading = titleReading
        self.titleMeaning = titleMeaning
        self.author = author
        self.url = url
        self.publishedAt = publishedAt
        self.thumbnailURL = thumbnailURL
        self.sentences = sentences
        self.category = category
        self.isPaid = isPaid
        self.isSample = isSample
        self.fetchedAt = fetchedAt
        self.bodyPath = bodyPath
        self.initialPercent = initialPercent
        self.currentPercent = currentPercent
        self.needsTranslation = needsTranslation
        self.language = language
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        sourceID = try c.decodeIfPresent(UUID.self, forKey: .sourceID)
        noteKey = try c.decode(String.self, forKey: .noteKey)
        title = try c.decode(String.self, forKey: .title)
        titleReading = try c.decodeIfPresent(String.self, forKey: .titleReading) ?? ""
        titleMeaning = try c.decodeIfPresent(String.self, forKey: .titleMeaning) ?? ""
        author = try c.decodeIfPresent(String.self, forKey: .author) ?? ""
        url = try c.decode(String.self, forKey: .url)
        publishedAt = try c.decode(Date.self, forKey: .publishedAt)
        thumbnailURL = try c.decodeIfPresent(String.self, forKey: .thumbnailURL)
        sentences = try c.decodeIfPresent([Sentence].self, forKey: .sentences) ?? []
        category = try c.decodeIfPresent(String.self, forKey: .category) ?? ""
        isPaid = try c.decodeIfPresent(Bool.self, forKey: .isPaid) ?? false
        isSample = try c.decodeIfPresent(Bool.self, forKey: .isSample) ?? false
        fetchedAt = try c.decodeIfPresent(Date.self, forKey: .fetchedAt) ?? publishedAt
        bodyPath = try c.decodeIfPresent(String.self, forKey: .bodyPath)
        initialPercent = try c.decodeIfPresent(Double.self, forKey: .initialPercent)
        currentPercent = try c.decodeIfPresent(Double.self, forKey: .currentPercent) ?? 0
        needsTranslation = try c.decodeIfPresent(Bool.self, forKey: .needsTranslation) ?? false
        language = try c.decodeIfPresent(ContentLanguage.self, forKey: .language) ?? .japanese
    }

    public var uniqueCharacters: Set<String> {
        guard language.usesCharacterCoverage else { return [] }
        return ReadingModel.uniqueCharacters(in: title + "。" + sentences.map(\.text).joined(separator: "。"))
    }

    public var readingMinutes: Int {
        let text = sentences.reduce(0) { $0 + $1.text.count }
        switch language {
        case .japanese:
            return max(1, Int((Double(text) / 420.0).rounded(.up)))
        case .english:
            let words = sentences.reduce(0) { $0 + $1.text.split(whereSeparator: \.isWhitespace).count }
            return max(1, Int((Double(words) / 220.0).rounded(.up)))
        }
    }

    public var displayPercent: Double {
        currentPercent
    }
}

public struct KnownCharacter: Codable, Hashable, Sendable {
    public var character: String
    public var firstSeenAt: Date
    public var sourceArticleID: UUID?
    public var count: Int

    public init(character: String, firstSeenAt: Date = Date(), sourceArticleID: UUID? = nil, count: Int = 1) {
        self.character = character
        self.firstSeenAt = firstSeenAt
        self.sourceArticleID = sourceArticleID
        self.count = count
    }
}

public struct WordTap: Codable, Identifiable, Hashable, Sendable {
    public var id: UUID
    public var word: String
    public var reading: String
    public var meaning: String
    public var articleID: UUID
    public var tappedAt: Date
    public var language: ContentLanguage

    public init(id: UUID = UUID(), word: String, reading: String, meaning: String, articleID: UUID, tappedAt: Date = Date(), language: ContentLanguage = .japanese) {
        self.id = id
        self.word = word
        self.reading = reading
        self.meaning = meaning
        self.articleID = articleID
        self.tappedAt = tappedAt
        self.language = language
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        word = try c.decode(String.self, forKey: .word)
        reading = try c.decodeIfPresent(String.self, forKey: .reading) ?? ""
        meaning = try c.decodeIfPresent(String.self, forKey: .meaning) ?? ""
        articleID = try c.decode(UUID.self, forKey: .articleID)
        tappedAt = try c.decodeIfPresent(Date.self, forKey: .tappedAt) ?? Date()
        language = try c.decodeIfPresent(ContentLanguage.self, forKey: .language) ?? .japanese
    }
}

public struct ExposureEvent: Codable, Identifiable, Hashable, Sendable {
    public enum Surface: String, Codable, Sendable { case floating, menubar, manual }

    public var id: UUID
    public var articleID: UUID
    /// 노출 당시 글의 언어. 글이 정리돼도 플로팅 언어 로테이션을 이어 간다.
    public var language: ContentLanguage?
    public var shownAt: Date
    public var dismissedAt: Date?
    public var clicked: Bool
    public var surface: Surface

    public init(id: UUID = UUID(), articleID: UUID, language: ContentLanguage? = nil, shownAt: Date = Date(), dismissedAt: Date? = nil, clicked: Bool = false, surface: Surface = .floating) {
        self.id = id
        self.articleID = articleID
        self.language = language
        self.shownAt = shownAt
        self.dismissedAt = dismissedAt
        self.clicked = clicked
        self.surface = surface
    }
}

public struct DailyStat: Codable, Hashable, Sendable {
    public var dateKey: String
    public var sentencesRead: Int
    public var newChars: Int
    public var topCategory: String
    public var floatingsShown: Int

    public init(dateKey: String, sentencesRead: Int = 0, newChars: Int = 0, topCategory: String = "—", floatingsShown: Int = 0) {
        self.dateKey = dateKey
        self.sentencesRead = sentencesRead
        self.newChars = newChars
        self.topCategory = topCategory
        self.floatingsShown = floatingsShown
    }
}

// MARK: - Persisted file

public struct AppDataSet: Codable, Sendable {
    public static let currentVersion = 2

    public var version: Int
    public var articles: [Article]
    public var sources: [Source]
    public var knownCharacters: [String: KnownCharacter]
    public var wordTaps: [WordTap]
    public var exposures: [ExposureEvent]
    public var dailyStats: [String: DailyStat]
    public var translations: [String: String]

    public init(
        version: Int = AppDataSet.currentVersion,
        articles: [Article] = [],
        sources: [Source] = [],
        knownCharacters: [String: KnownCharacter] = [:],
        wordTaps: [WordTap] = [],
        exposures: [ExposureEvent] = [],
        dailyStats: [String: DailyStat] = [:],
        translations: [String: String] = [:]
    ) {
        self.version = version
        self.articles = articles
        self.sources = sources
        self.knownCharacters = knownCharacters
        self.wordTaps = wordTaps
        self.exposures = exposures
        self.dailyStats = dailyStats
        self.translations = translations
    }

    public static let empty = AppDataSet()

    public var sortedArticles: [Article] {
        articles.sorted { $0.publishedAt > $1.publishedAt }
    }
}

// MARK: - Display

/// 언어별로 무엇을 함께 보여줄지 정한다. 기본은 도움 표시를 모두 켠 상태라
/// 원문과 함께 후리가나·발음·뜻·핵심 단어가 붙는다. 사용자가 언어별로 끌 수 있다.
public struct LanguageDisplay: Codable, Equatable, Sendable {
    public var showFurigana: Bool
    public var showPronunciation: Bool
    public var showMeaning: Bool
    public var showGlossary: Bool

    public init(
        showFurigana: Bool = true,
        showPronunciation: Bool = true,
        showMeaning: Bool = true,
        showGlossary: Bool = true
    ) {
        self.showFurigana = showFurigana
        self.showPronunciation = showPronunciation
        self.showMeaning = showMeaning
        self.showGlossary = showGlossary
    }

    /// 일본어 기본: 후리가나·한국어 발음·뜻 모두 켜짐.
    public static let recommendedJapanese = LanguageDisplay(
        showFurigana: true,
        showPronunciation: true,
        showMeaning: true
    )
    /// 영어 기본: 핵심 단어·뜻 모두 켜짐.
    public static let recommendedEnglish = LanguageDisplay(
        showMeaning: true,
        showGlossary: true
    )

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        showFurigana = try c.decodeIfPresent(Bool.self, forKey: .showFurigana) ?? true
        showPronunciation = try c.decodeIfPresent(Bool.self, forKey: .showPronunciation) ?? true
        showMeaning = try c.decodeIfPresent(Bool.self, forKey: .showMeaning) ?? true
        showGlossary = try c.decodeIfPresent(Bool.self, forKey: .showGlossary) ?? true
    }
}

// MARK: - Settings

public struct AppSettings: Codable, Equatable, Sendable {
    public var intervalMinutes: Int
    public var holdSeconds: Int
    /// 일본어 표시 형식.
    public var japaneseDisplay: LanguageDisplay
    /// 영어 표시 형식.
    public var englishDisplay: LanguageDisplay
    public var autoSpeak: Bool
    public var speechRate: Double
    public var voiceIdentifier: String?
    public var quietHoursEnabled: Bool
    public var quietStartHour: Int
    public var quietEndHour: Int
    /// 일본어 카테고리. v1 데이터와 호환을 위해 이름을 유지한다.
    public var categories: [String]
    public var paused: Bool
    public var pausedUntil: Date?
    public var floatingCorner: String
    /// 플로팅 카드의 언어 선택 방식(로테이션/무작위).
    public var floatingLanguageMode: FloatingLanguageMode
    public var skipFullscreen: Bool
    public var skipLowPower: Bool
    public var focusAware: Bool
    public var collectIntervalMinutes: Int
    public var hasOnboarded: Bool
    public var hiraganaLevel: Int
    public var reduceMotion: Bool
    /// 영어 카테고리.
    public var englishCategories: [String]
    /// 현재 화면·플로팅·자동 읽기가 따르는 언어.
    public var selectedLanguage: ContentLanguage
    /// 사용자가 켠 콘텐츠 언어.
    public var enabledLanguages: [ContentLanguage]
    public var ttsEngine: TTSEngine
    public var edgeJapaneseVoice: String
    public var edgeEnglishVoice: String
    /// Edge TTS 배속. 0.8 / 1.0 / 1.2.
    public var edgeRate: Double
    public var englishVoiceIdentifier: String?
    /// Dock에 아이콘을 보일지. 기본은 메뉴 막대에만 상주한다.
    public var showInDock: Bool
    /// 로그인할 때 앱을 자동으로 시작할지.
    public var launchAtLogin: Bool
    /// 앱을 시작할 때 메인 창을 열지.
    public var openMainWindowAtLaunch: Bool
    /// GitHub Releases를 얼마나 자주 확인할지.
    public var updateCheckFrequency: UpdateCheckFrequency

    public init(
        intervalMinutes: Int = 30,
        holdSeconds: Int = 12,
        japaneseDisplay: LanguageDisplay = .recommendedJapanese,
        englishDisplay: LanguageDisplay = .recommendedEnglish,
        autoSpeak: Bool = true,
        speechRate: Double = 0.7,
        voiceIdentifier: String? = nil,
        quietHoursEnabled: Bool = true,
        quietStartHour: Int = 22,
        quietEndHour: Int = 8,
        categories: [String] = ["旅行", "暮らし", "食べ物"],
        paused: Bool = false,
        pausedUntil: Date? = nil,
        floatingCorner: String = "topRight",
        floatingLanguageMode: FloatingLanguageMode = .rotation,
        skipFullscreen: Bool = true,
        skipLowPower: Bool = true,
        focusAware: Bool = false,
        collectIntervalMinutes: Int = 30,
        hasOnboarded: Bool = false,
        hiraganaLevel: Int = 18,
        reduceMotion: Bool = false,
        englishCategories: [String] = ["Travel", "Life", "Culture", "News"],
        selectedLanguage: ContentLanguage = .japanese,
        enabledLanguages: [ContentLanguage] = [.japanese, .english],
        ttsEngine: TTSEngine = .automatic,
        edgeJapaneseVoice: String = "ja-JP-NanamiNeural",
        edgeEnglishVoice: String = "en-US-AriaNeural",
        edgeRate: Double = 1.0,
        englishVoiceIdentifier: String? = nil,
        showInDock: Bool = false,
        launchAtLogin: Bool = false,
        openMainWindowAtLaunch: Bool = false,
        updateCheckFrequency: UpdateCheckFrequency = .weekly
    ) {
        self.intervalMinutes = intervalMinutes
        self.holdSeconds = holdSeconds
        self.japaneseDisplay = japaneseDisplay
        self.englishDisplay = englishDisplay
        self.autoSpeak = autoSpeak
        self.speechRate = speechRate
        self.voiceIdentifier = voiceIdentifier
        self.quietHoursEnabled = quietHoursEnabled
        self.quietStartHour = quietStartHour
        self.quietEndHour = quietEndHour
        self.categories = categories
        self.paused = paused
        self.pausedUntil = pausedUntil
        self.floatingCorner = floatingCorner
        self.floatingLanguageMode = floatingLanguageMode
        self.skipFullscreen = skipFullscreen
        self.skipLowPower = skipLowPower
        self.focusAware = focusAware
        self.collectIntervalMinutes = collectIntervalMinutes
        self.hasOnboarded = hasOnboarded
        self.hiraganaLevel = hiraganaLevel
        self.reduceMotion = reduceMotion
        self.englishCategories = englishCategories
        self.selectedLanguage = selectedLanguage
        self.enabledLanguages = enabledLanguages
        self.ttsEngine = ttsEngine
        self.edgeJapaneseVoice = edgeJapaneseVoice
        self.edgeEnglishVoice = edgeEnglishVoice
        self.edgeRate = edgeRate
        self.englishVoiceIdentifier = englishVoiceIdentifier
        self.showInDock = showInDock
        self.launchAtLogin = launchAtLogin
        self.openMainWindowAtLaunch = openMainWindowAtLaunch
        self.updateCheckFrequency = updateCheckFrequency
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        intervalMinutes = try c.decodeIfPresent(Int.self, forKey: .intervalMinutes) ?? 30
        holdSeconds = try c.decodeIfPresent(Int.self, forKey: .holdSeconds) ?? 12
        japaneseDisplay = try c.decodeIfPresent(LanguageDisplay.self, forKey: .japaneseDisplay) ?? .recommendedJapanese
        englishDisplay = try c.decodeIfPresent(LanguageDisplay.self, forKey: .englishDisplay) ?? .recommendedEnglish
        autoSpeak = try c.decodeIfPresent(Bool.self, forKey: .autoSpeak) ?? true
        speechRate = try c.decodeIfPresent(Double.self, forKey: .speechRate) ?? 0.7
        voiceIdentifier = try c.decodeIfPresent(String.self, forKey: .voiceIdentifier)
        quietHoursEnabled = try c.decodeIfPresent(Bool.self, forKey: .quietHoursEnabled) ?? true
        quietStartHour = try c.decodeIfPresent(Int.self, forKey: .quietStartHour) ?? 22
        quietEndHour = try c.decodeIfPresent(Int.self, forKey: .quietEndHour) ?? 8
        categories = try c.decodeIfPresent([String].self, forKey: .categories) ?? ["旅行", "暮らし", "食べ物"]
        paused = try c.decodeIfPresent(Bool.self, forKey: .paused) ?? false
        pausedUntil = try c.decodeIfPresent(Date.self, forKey: .pausedUntil)
        floatingCorner = try c.decodeIfPresent(String.self, forKey: .floatingCorner) ?? "topRight"
        floatingLanguageMode = try c.decodeIfPresent(FloatingLanguageMode.self, forKey: .floatingLanguageMode) ?? .rotation
        skipFullscreen = try c.decodeIfPresent(Bool.self, forKey: .skipFullscreen) ?? true
        skipLowPower = try c.decodeIfPresent(Bool.self, forKey: .skipLowPower) ?? true
        focusAware = try c.decodeIfPresent(Bool.self, forKey: .focusAware) ?? false
        collectIntervalMinutes = try c.decodeIfPresent(Int.self, forKey: .collectIntervalMinutes) ?? 30
        hasOnboarded = try c.decodeIfPresent(Bool.self, forKey: .hasOnboarded) ?? false
        hiraganaLevel = try c.decodeIfPresent(Int.self, forKey: .hiraganaLevel) ?? 18
        reduceMotion = try c.decodeIfPresent(Bool.self, forKey: .reduceMotion) ?? false
        englishCategories = try c.decodeIfPresent([String].self, forKey: .englishCategories) ?? ["Travel", "Life", "Culture", "News"]
        selectedLanguage = try c.decodeIfPresent(ContentLanguage.self, forKey: .selectedLanguage) ?? .japanese
        enabledLanguages = try c.decodeIfPresent([ContentLanguage].self, forKey: .enabledLanguages) ?? [.japanese, .english]
        ttsEngine = try c.decodeIfPresent(TTSEngine.self, forKey: .ttsEngine) ?? .automatic
        edgeJapaneseVoice = try c.decodeIfPresent(String.self, forKey: .edgeJapaneseVoice) ?? "ja-JP-NanamiNeural"
        edgeEnglishVoice = try c.decodeIfPresent(String.self, forKey: .edgeEnglishVoice) ?? "en-US-AriaNeural"
        edgeRate = try c.decodeIfPresent(Double.self, forKey: .edgeRate) ?? 1.0
        englishVoiceIdentifier = try c.decodeIfPresent(String.self, forKey: .englishVoiceIdentifier)
        showInDock = try c.decodeIfPresent(Bool.self, forKey: .showInDock) ?? false
        launchAtLogin = try c.decodeIfPresent(Bool.self, forKey: .launchAtLogin) ?? false
        openMainWindowAtLaunch = try c.decodeIfPresent(Bool.self, forKey: .openMainWindowAtLaunch) ?? false
        updateCheckFrequency = try c.decodeIfPresent(UpdateCheckFrequency.self, forKey: .updateCheckFrequency) ?? .weekly
    }

    public static let `default` = AppSettings()

    public var interval: TimeInterval { TimeInterval(max(5, intervalMinutes) * 60) }
    public var hold: TimeInterval { TimeInterval(min(max(4, holdSeconds), 60)) }

    /// 언어별 표시 형식. 기본값은 일본어 원문+후리가나, 영어 원문만.
    public func display(for language: ContentLanguage) -> LanguageDisplay {
        switch language {
        case .japanese: return japaneseDisplay
        case .english: return englishDisplay
        }
    }

    public mutating func setDisplay(_ value: LanguageDisplay, for language: ContentLanguage) {
        switch language {
        case .japanese: japaneseDisplay = value
        case .english: englishDisplay = value
        }
    }

    public func categories(for language: ContentLanguage) -> [String] {
        switch language {
        case .japanese: return categories
        case .english: return englishCategories
        }
    }

    public mutating func setCategories(_ values: [String], for language: ContentLanguage) {
        switch language {
        case .japanese: categories = values
        case .english: englishCategories = values
        }
    }

    public func voiceIdentifier(for language: ContentLanguage) -> String? {
        switch language {
        case .japanese: return voiceIdentifier
        case .english: return englishVoiceIdentifier
        }
    }

    public mutating func setVoiceIdentifier(_ value: String?, for language: ContentLanguage) {
        switch language {
        case .japanese: voiceIdentifier = value
        case .english: englishVoiceIdentifier = value
        }
    }

    public func edgeVoice(for language: ContentLanguage) -> String {
        switch language {
        case .japanese: return edgeJapaneseVoice
        case .english: return edgeEnglishVoice
        }
    }

    public mutating func setEdgeVoice(_ value: String, for language: ContentLanguage) {
        switch language {
        case .japanese: edgeJapaneseVoice = value
        case .english: edgeEnglishVoice = value
        }
    }

    public func isPaused(at date: Date = Date()) -> Bool {
        if paused { return true }
        if let pausedUntil, pausedUntil > date { return true }
        return false
    }

    public func isQuiet(at date: Date = Date(), calendar: Calendar = .current) -> Bool {
        guard quietHoursEnabled else { return false }
        let hour = calendar.component(.hour, from: date)
        if quietStartHour == quietEndHour { return false }
        if quietStartHour < quietEndHour {
            return hour >= quietStartHour && hour < quietEndHour
        }
        return hour >= quietStartHour || hour < quietEndHour
    }
}

// MARK: - Helpers

public enum QNDate {
    public static let dayKeyFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    public static func dayKey(_ date: Date = Date()) -> String {
        dayKeyFormatter.string(from: date)
    }
}

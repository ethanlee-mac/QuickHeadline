import Foundation
import SwiftUI
import AppKit
import QuickHeadlineCore

enum SidebarSection: String, CaseIterable, Identifiable {
    case feed
    case allArticles
    case games
    case collection

    var id: String { rawValue }

    var title: String {
        switch self {
        case .feed: return L("새 소식")
        case .allArticles: return L("전체 글")
        case .games: return L("한 판")
        case .collection: return L("글자 도감")
        }
    }

    var symbol: String {
        switch self {
        case .feed: return "sparkles"
        case .allArticles: return "text.book.closed"
        case .games: return "puzzlepiece"
        case .collection: return "character.book.closed"
        }
    }
}

/// Pages shown in the separate Settings window (⌘,).
enum SettingsPage: String, CaseIterable, Identifiable {
    case general, language, exposure, categories, reading, collection, sources

    var id: String { rawValue }

    var title: String {
        switch self {
        case .general: return L("일반")
        case .language: return L("언어")
        case .exposure: return L("노출")
        case .categories: return L("카테고리")
        case .reading: return L("읽기")
        case .collection: return L("수집")
        case .sources: return L("소스")
        }
    }

    var symbol: String {
        switch self {
        case .general: return "gearshape"
        case .language: return "globe"
        case .exposure: return "rectangle.on.rectangle"
        case .categories: return "square.grid.2x2"
        case .reading: return "textformat"
        case .collection: return "arrow.down.circle"
        case .sources: return "dot.radiowaves.left.and.right"
        }
    }
}

struct QNToast: Identifiable, Equatable {
    let id = UUID()
    var title: String
    var detail: String?
}

enum RecordReason {
    case playback
    case sentence
    case wordTap
}

@MainActor
final class AppModel: ObservableObject {
    static let shared = AppModel()

    // MARK: - Published state

    @Published var data: AppDataSet {
        didSet {
            gameContentCache = nil
            scheduleSave()
        }
    }

    @Published var settings: AppSettings {
        didSet {
            gameContentCache = nil
            settingsChanged()
        }
    }

    @Published var section: SidebarSection = .feed
    /// 별도 게임창에서 열려 있는 한 판. 창을 닫아도 마지막 판은 남겨 둔다.
    @Published var activeGame: CollectionGame?
    @Published var settingsPage: SettingsPage = .exposure
    @Published var showingUnreadOnly = true
    @Published var selectedCategory: String?
    @Published var readingArticleID: UUID?
    @Published var isCollecting = false
    @Published var lastError: String?
    @Published var lastErrorCode: String?
    @Published var translationAvailable = true
    /// 원격 프로바이더가 실패해 Apple Translation으로 대신했을 때의 안내.
    @Published var translationNotice: String?
    /// Apple Translation이 필요한 활성 언어별 언어팩 상태. 첫 실행 게이트·설정 UI가 쓴다.
    @Published private(set) var translationPackStates: [ContentLanguage: TranslationPackState] = [:]
    /// 첫 실행 번역 준비 상태를 확인하는 중인지.
    @Published private(set) var isCheckingTranslationSetup = false
    /// 준비 상태 확인을 한 번이라도 마쳤는지. 게이트의 '확인 중' 표시에 쓴다.
    @Published private(set) var didCheckTranslationSetup = false
    private var translationRefreshGeneration = 0
    /// 로그인 항목 승인·실패 안내. 메인 창이 없어도 설정 화면에서 보이게 한다.
    @Published var loginItemNotice: String?
    @Published var translationProviders: TranslationProviderSettings {
        didSet { TranslationProviderStore.save(translationProviders) }
    }
    @Published var isTranslating = false
    /// 본문 뜻·glossary를 준비 중인 글. 리더의 도움 상태에 쓴다.
    @Published private(set) var preparingArticleIDs: Set<UUID> = []
    /// 리더에서 프로바이더를 골라 다시 번역 중인 글. 기본 번역의 정리 작업이
    /// 이 글의 진행 상태를 지우지 않도록 따로 표시한다.
    @Published private(set) var retranslateArticleIDs: Set<UUID> = []
    /// 본문 번역을 시도했지만 여전히 뜻이 비어 있는 글. 리더에서 실패 표시와
    /// '다시 시도' 버튼을 보여 주는 데 쓴다. 번역이 채워지면 자동으로 무시된다.
    @Published private(set) var failedArticleTranslations: Set<UUID> = []
    /// 본문 번역을 기다리는 문장 수. 리더의 ‘번역 중’ 배너에 보여 준다.
    @Published private(set) var bodyTranslationPending: [UUID: Int] = [:]
    @Published var toast: QNToast?
    @Published var recentlyNewCharacters: Set<String> = []
    @Published var nextCollectAt: Date?
    @Published var knownRevision = 0
    @Published var showingAddSource = false
    @Published var showingDebugPanel = false

    // MARK: - Update state

    /// GitHub Releases 확인 결과. 인앱 설치 없이 새 버전 안내만 한다.
    @Published private(set) var updateState: UpdateState = .idle
    /// 앱이 실행된 시각. `atLaunch` 주기 판정에 쓴다.
    private let launchDate = Date()
    private static let updateCheckedAtKey = "qh.update.checkedAt"

    /// Cached game material. Invalidated whenever reading data or settings change.
    private var gameContentCache: GameContent?

    // MARK: - Services

    let translator: TranslationService
    let speech: SpeechService
    let focusMonitor = FocusMonitor()
    lazy var scheduler = ExposureScheduler(model: self)

    private let providerClient = TranslationProviderClient { info in
        DebugLogger.info(
            "MODEL",
            "번역 요청 · \(info.kind) \(info.count)개 · \(info.providerName) · \(info.language.rawValue)"
        )
        Task { @MainActor in
            TranslationUsageStore.shared.record(info)
        }
    }
    private let client = NoteClient()
    private var saveTask: Task<Void, Never>?
    /// 20MB 데이터 인코딩·쓰기를 메인 스레드 밖에서 하고, 진행 중이면 마지막
    /// 스냅샷 하나로 합친다.
    private let saveQueue = DispatchQueue(
        label: "com.borasarang.QuickHeadline.save",
        qos: .utility
    )
    private var saveInFlight = false
    private var latestSnapshot: AppDataSet?
    private var collectTask: Task<Void, Never>?
    private var toastTask: Task<Void, Never>?
    private var translatingCount = 0
    private var translationBatchRunning = false
    private let articleTranslationJobs = KeyedTaskRegistry<UUID>()
    /// 글별 영어 glossary 후보. `NLTagger`는 문장마다 새로 만들면 비용이 커서
    /// 리더를 열 때마다 돌리지 않고, 글당 한 번만 계산해 재사용한다.
    private var articleGlossaryTerms: [UUID: Set<String>] = [:]
    /// 글 열기 → 리더 표시까지 걸린 시간을 재기 위한 기준 시각. 진단용.
    private(set) var lastOpenStartedAt: Date?
    private var translationPumpScheduled = false
    private var translationPumpFailures = 0
    private var didFallbackToApple = false
    private var lastRefreshAttempt: Date?
    private var lastCategories: String = ""
    private var lastCollectInterval: Int = 30
    private var overallCache: (revision: Int, articleCount: Int, collected: Int, known: Int, percent: Double)?

    var openWindowAction: OpenWindowAction?

    // MARK: - Init

    init() {
        let loadStarted = Date()
        let loadedSettings = SettingsStore.load()
        let loadedProviders = TranslationProviderStore.load()
        var loadedData = JSONStore.load(from: (try? QNPaths.dataFile()) ?? URL(fileURLWithPath: "/dev/null"))
        DebugLogger.perf(
            "STORE",
            "데이터 로드 · \(loadedData.articles.count)편 · \(Int(Date().timeIntervalSince(loadStarted) * 1000))ms"
        )

        if loadedData.articles.isEmpty {
            loadedData.articles = SampleContent.makeArticles()
        }
        if loadedData.sources.isEmpty {
            loadedData.sources = SeedSources.defaultSources()
        } else {
            // Merge categories introduced by a later app version.
            let existing = Set(loadedData.sources.map(\.url))
            for source in SeedSources.defaultSources() where !existing.contains(source.url) {
                loadedData.sources.append(source)
            }
        }

        if loadedData.knownCharacters.isEmpty {
            for kana in ReadingModel.seededHiragana(level: 1) {
                loadedData.knownCharacters[kana] = KnownCharacter(character: kana, firstSeenAt: Date())
            }
        }

        // Nothing is collected before onboarding finishes.
        if !loadedSettings.hasOnboarded {
            for index in loadedData.sources.indices {
                loadedData.sources[index].isEnabled = false
            }
        }

        loadedData = Self.cleaningEnglishMetadata(in: loadedData)
        loadedData = Self.refreshingEnglishGlossaries(in: loadedData)

        self.settings = loadedSettings
        self.data = loadedData
        self.translationProviders = loadedProviders
        self.translator = TranslationService()
        self.speech = SpeechService()
        self.lastCategories = ContentLanguage.allCases
            .map { loadedSettings.categories(for: $0).joined(separator: ",") }
            .joined(separator: "|")
        self.lastCollectInterval = loadedSettings.collectIntervalMinutes

        configureSpeechCallbacks()
        bootstrap()
    }

    /// BBC·Guardian 메타데이터가 문장으로 섞여 들어온 초기 영어 글을 한 번 정리한다.
    /// 새 수집분은 `ArticleExtractor`가 걸러내므로 이 정리는 v1에서만 필요하다.
    private static func cleaningEnglishMetadata(in dataset: AppDataSet) -> AppDataSet {
        let key = "qh.cleanup.englishMetadata.v1"
        guard !UserDefaults.standard.bool(forKey: key) else { return dataset }
        var copy = dataset
        for index in copy.articles.indices where copy.articles[index].language == .english {
            let before = copy.articles[index].sentences.count
            copy.articles[index].sentences.removeAll { sentence in
                let text = sentence.text
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                    .lowercased()
                return (text.hasPrefix("published") && text.contains("ago"))
                    || text.hasPrefix("updated")
                    || text.hasPrefix("media caption")
                    || text.hasPrefix("image source")
                    || text.hasPrefix("getty images")
            }
            guard copy.articles[index].sentences.count != before else { continue }
            for offset in copy.articles[index].sentences.indices {
                copy.articles[index].sentences[offset].index = offset
            }
            copy.articles[index].needsTranslation = true
        }
        UserDefaults.standard.set(true, forKey: key)
        return copy
    }

    /// 영어 glossary를 문맥 번역 캐시(`gl|en|`)로 다시 채운다.
    /// 예전 단어 캐시(`en|term`)는 `stars`를 '별'로 번역하는 식의 오류가 있어
    /// 한 번 비우고 새 파이프라인으로 다시 받는다.
    private static func refreshingEnglishGlossaries(in dataset: AppDataSet) -> AppDataSet {
        let key = "qh.glossary.context.v2"
        guard !UserDefaults.standard.bool(forKey: key) else { return dataset }
        var copy = dataset
        for index in copy.articles.indices where copy.articles[index].language == .english {
            let article = copy.articles[index]
            var terms = Set(GlossaryBuilder.candidates(in: article.title))
            for sentence in article.sentences {
                terms.formUnion(GlossaryBuilder.candidates(in: sentence.text))
            }
            let missing = terms.contains {
                TranslationCache.glossaryLookup(copy.translations, term: $0) == nil
            }
            for offset in copy.articles[index].sentences.indices {
                copy.articles[index].sentences[offset].glossary = []
            }
            copy.articles[index].titleReading = ""
            // 이미 받아 둔 문맥 번역은 바로 다시 붙이고, 빠진 단어가 있을 때만
            // 번역 대기열에 넣는다.
            copy.articles[index] = ArticleFactory.applyingGlossary(
                copy.articles[index],
                translations: copy.translations
            )
            if missing {
                copy.articles[index].needsTranslation = true
            }
        }
        UserDefaults.standard.set(true, forKey: key)
        return copy
    }

    private func bootstrap() {
        DebugLogger.info("APP", "QuickHeadline \(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0.1.0") 시작")
        if speech.availableVoices.isEmpty {
            DebugLogger.warn("AUDIO", "일본어 음성을 찾지 못했어요", code: "E-MACOS-AUDIO-0301")
        }
        focusMonitor.startPolling()
        scheduler.start()

        // 시스템 로그인 항목이 사용자에 의해 제거됐다면 설정도 실제 상태를 따른다.
        let loginEnabled = AppLifecycle.isLaunchAtLoginEnabled
        if settings.launchAtLogin != loginEnabled {
            updateSettings { $0.launchAtLogin = loginEnabled }
        }

        if settings.hasOnboarded {
            syncSources()
            reparseBrokenNPRArticlesIfNeeded()
            let last = lastCollectedAt
            let interval = TimeInterval(max(5, settings.collectIntervalMinutes) * 60)
            if let last, Date().timeIntervalSince(last) < interval {
                scheduleNextCollection(after: interval - Date().timeIntervalSince(last))
            } else {
                scheduleNextCollection(after: 4)
            }
        }

        Task { [weak self] in
            guard let self else { return }
            // `data.translations`가 이미 캐시다. 8천 개를 액터에 복제하지 않는다.
            await refreshTranslationSetup()
            if translationSetupReady && settings.hasOnboarded {
                await translatePending(limit: 4)
            }
            // 첫 플로팅 카드부터 자동 읽기가 바로 나오도록 다음 카드의 제목을 먼저 합성한다.
            // 피드 제목 5개를 곧바로 합성하면 첫 카드의 Edge 합성과 경쟁해 늦어질 수 있다.
            if let next = nextArticleForExposure() {
                speech.prefetch(
                    texts: [next.title],
                    configuration: speechConfiguration(for: next.language),
                    limit: 1
                )
            }
            Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: 30_000_000_000)
                guard let self else { return }
                self.prefetchSpeech(for: self.data.sortedArticles)
            }
        }

        if settings.hasOnboarded {
            // 시작 경로에서 20MB 저장을 기다리지 않는다.
            persistInBackground()
        }
    }

    private func configureSpeechCallbacks() {
        speech.onSentenceStarted = { [weak self] sentence, articleID in
            self?.handleSentenceStarted(sentence, articleID: articleID)
        }
        speech.onTitleStarted = { [weak self] title, articleID in
            // 제목은 문장 수에는 넣지 않고, 읽은 글자로만 기록한다.
            self?.recordCharacters(from: title, articleID: articleID, reason: .playback)
        }
        speech.onEdgeFallback = { [weak self] message in
            DebugLogger.warn(
                "AUDIO",
                "Edge TTS 실패 — Apple 음성으로 전환 · \(message)",
                code: "E-MACOS-AUDIO-0103"
            )
            self?.showToast(
                L("Apple 음성으로 읽어요"),
                detail: L("Edge 음성을 불러오지 못했어요.")
            )
        }
    }

    func speechConfiguration(for language: ContentLanguage) -> SpeechConfiguration {
        SpeechConfiguration(
            language: language,
            engine: settings.ttsEngine,
            appleRate: settings.speechRate,
            appleVoice: settings.voiceIdentifier(for: language),
            edgeVoice: language == .japanese ? settings.edgeJapaneseVoice : settings.edgeEnglishVoice,
            edgeRate: settings.edgeRate
        )
    }

    /// 지금 읽는 언어의 앞쪽 글 제목을 미리 합성해 첫 재생 지연을 줄인다.
    /// 플로팅처럼 특정 언어의 글 하나만 미리 읽을 때는 language를 넘긴다.
    func prefetchSpeech(for articles: [Article], limit: Int = 5, language: ContentLanguage? = nil) {
        let target = language ?? settings.selectedLanguage
        let titles = articles
            .filter { $0.language == target }
            .prefix(max(0, limit))
            .map(\.title)
        guard !titles.isEmpty else { return }
        speech.prefetch(
            texts: Array(titles),
            configuration: speechConfiguration(for: target),
            limit: titles.count
        )
    }

    // MARK: - Derived content

    /// 현재 탭의 언어에 속한 글만 노출한다. 제목 뜻이 준비된 글만 목록에 쓴다.
    var articles: [Article] {
        data.sortedArticles.filter {
            $0.language == settings.selectedLanguage && !$0.titleMeaning.isEmpty
        }
    }

    var readingArticle: Article? {
        guard let id = readingArticleID else { return nil }
        return article(with: id)
    }

    var knownSet: Set<String> { Set(data.knownCharacters.keys) }

    var openedArticleIDs: Set<UUID> {
        Set(data.exposures.filter(\.clicked).map(\.articleID))
    }

    var unreadCount: Int {
        let opened = openedArticleIDs
        return articles.filter { !opened.contains($0.id) }.count
    }

    var currentFeedArticles: [Article] {
        var pool = articles
        if let category = selectedCategory {
            pool = pool.filter { $0.category == category }
        }
        if showingUnreadOnly {
            let opened = openedArticleIDs
            pool = pool.filter { !opened.contains($0.id) }
        }
        return pool
    }

    var sourceCategories: [String] { settings.categories(for: settings.selectedLanguage) }

    var enabledSources: [Source] {
        let enabledLanguages = Set(settings.enabledLanguages)
        return data.sources.filter { source in
            source.isEnabled
                && enabledLanguages.contains(source.language)
                && settings.categories(for: source.language).contains(source.category)
        }
    }

    /// 설정에서 켠 언어 중 실제로 사용할 수 있는 목록. 최소 1개는 남긴다.
    var availableLanguages: [ContentLanguage] {
        let enabled = ContentLanguage.allCases.filter { settings.enabledLanguages.contains($0) }
        return enabled.isEmpty ? [settings.selectedLanguage] : enabled
    }

    func setSelectedLanguage(_ language: ContentLanguage) {
        guard settings.selectedLanguage != language else { return }
        updateSettings { $0.selectedLanguage = language }
        selectedCategory = nil
        readingArticleID = nil
        if section == .collection, !language.usesCharacterCoverage {
            section = .feed
        }
        speech.stop()
        prefetchSpeech(for: data.sortedArticles)
        Task { await refresh(force: false) }
    }

    func setLanguageEnabled(_ language: ContentLanguage, enabled: Bool) {
        var languages = settings.enabledLanguages
        if enabled {
            if !languages.contains(language) { languages.append(language) }
        } else {
            guard languages.count > 1 else { return }
            languages.removeAll { $0 == language }
        }
        updateSettings { value in
            value.enabledLanguages = ContentLanguage.allCases.filter { languages.contains($0) }
            if !value.enabledLanguages.contains(value.selectedLanguage) {
                value.selectedLanguage = value.enabledLanguages[0]
            }
        }
        if !settings.enabledLanguages.contains(settings.selectedLanguage) {
            selectedCategory = nil
            readingArticleID = nil
        }
        if section == .collection, !settings.selectedLanguage.usesCharacterCoverage {
            section = .feed
        }
        syncSources()
    }

    var lastCollectedAt: Date? {
        data.sources.compactMap(\.lastFetchedAt).max()
    }

    var todayStats: DailyStat {
        data.dailyStats[QNDate.dayKey()] ?? DailyStat(dateKey: QNDate.dayKey())
    }

    var todayExposureCount: Int {
        data.exposures.filter { Calendar.current.isDateInToday($0.shownAt) }.count
    }

    var todayClickedCount: Int {
        data.exposures.filter { $0.clicked && Calendar.current.isDateInToday($0.shownAt) }.count
    }

    var knownCharacterCount: Int { data.knownCharacters.count }

    var knownHiraganaCount: Int {
        let known = knownSet
        return ReadingModel.hiragana.filter { known.contains($0) }.count
    }

    var knownKanji: [KnownCharacter] {
        data.knownCharacters.values
            .filter { $0.character.count == 1 && isKanji($0.character) }
            .sorted { $0.firstSeenAt > $1.firstSeenAt }
    }

    var knownKatakanaCount: Int {
        let known = knownSet
        return ReadingModel.hiragana.map(katakana).filter { known.contains($0) }.count
    }

    var recentWordTaps: [WordTap] {
        data.wordTaps.sorted { $0.tappedAt > $1.tappedAt }
    }

    /// Material for the "한 판" games. Built only from what the reader has
    /// already met: known kana, tapped words, glossary words and sentences
    /// from opened stories. Cached because it now builds five puzzle sets.
    var gameContent: GameContent {
        if let gameContentCache { return gameContentCache }
        let content = GameContent(
            knownCharacters: Array(data.knownCharacters.values),
            wordTaps: data.wordTaps,
            articles: articles,
            openedArticleIDs: openedArticleIDs,
            preferredLanguage: settings.selectedLanguage
        )
        gameContentCache = content
        return content
    }

    /// Today's round, picked from the modes the reader can actually play.
    var dailyChallenge: DailyChallenge? {
        DailyChallenge.today(available: gameContent.availableModes)
    }

    /// This week's three-board collection. The theme rotates by ISO week.
    var weeklyChallenge: WeeklyChallenge {
        WeeklyCatalog.challenge(for: Date())
    }

    /// Called by a game screen when a round is finished. Gives a star and, if
    /// this was the day's mode, stamps today. A curated or weekly board is
    /// marked cleared instead of stamping the day. Finishing all three weekly
    /// steps leaves one bookmark.
    func recordGameFinish(
        _ mode: GameMode,
        clearedID: String? = nil,
        weekly: WeeklyChallenge? = nil
    ) {
        let daily = clearedID == nil ? dailyChallenge : nil
        let store = GameProgressStore.shared
        store.record(
            mode: mode,
            dailyMode: daily?.mode,
            dateKey: DailyChallenge.dateKey(for: Date()),
            clearedBoardID: clearedID
        )
        if let weekly, weekly.isComplete(cleared: store.clearedBoards) {
            store.addBookmark(weekly.bookmarkID)
        }
    }

    /// The game card stays hidden until reading actually happened.
    var canSeeGames: Bool {
        !openedArticleIDs.isEmpty || data.wordTaps.count >= 3
    }

    var topCategory: String {
        CategoryTally.top(articles: articles)
    }

    var categoryCounts: [String: Int] {
        CategoryTally.counts(articles: articles)
    }

    var isPaused: Bool { settings.isPaused() }

    var isSnoozed: Bool {
        guard let until = settings.pausedUntil else { return false }
        return until > Date()
    }

    var isQuietNow: Bool { settings.isQuiet() }

    var statusText: String {
        if isSnoozed { return L("쉬는 중") }
        if settings.paused { return L("일시정지 중") }
        if isQuietNow { return L("조용한 시간") }
        if !settings.hasOnboarded { return L("준비 중") }
        return L("조용히 노출 중")
    }

    var nextExposureText: String {
        if isSnoozed, let until = settings.pausedUntil {
            return QNFormat.minutes(until.timeIntervalSinceNow)
        }
        if settings.paused { return L("쉬는 중") }
        if isQuietNow { return L("아침에 다시") }
        return QNFormat.minutes(scheduler.secondsUntilNext)
    }

    var nextCollectionText: String {
        guard let next = nextCollectAt else { return L("대기 중") }
        return QNFormat.minutes(next.timeIntervalSinceNow)
    }

    func localizedCategory(_ japanese: String) -> String {
        CategoryCatalog.label(japanese, language: settings.selectedLanguage)
    }

    func article(with id: UUID) -> Article? {
        data.articles.first { $0.id == id }
    }

    func isUnread(_ article: Article) -> Bool {
        !openedArticleIDs.contains(article.id)
    }

    func percent(for article: Article) -> Double {
        ReadingModel.percent(article: article, known: knownSet)
    }

    func overall() -> (percent: Double, collected: Int, known: Int) {
        if let cache = overallCache,
           cache.revision == knownRevision,
           cache.articleCount == data.articles.count {
            return (cache.percent, cache.collected, cache.known)
        }
        let summary = CoverageCalculator.summary(articles: data.articles, known: knownSet)
        overallCache = (knownRevision, data.articles.count, summary.collected, summary.known, summary.percent)
        return (summary.percent, summary.collected, summary.known)
    }

    func categoryCount(_ category: String) -> Int {
        categoryCounts[category] ?? 0
    }

    func nextArticle(after article: Article) -> Article? {
        // 리더는 피드에서 고른 글뿐 아니라 플로팅 카드·최근 글에서도 열린다.
        // 이때 `articles`(현재 탭 언어)를 쓰면 읽는 글과 다른 언어의 다음 글이
        // 나온다. 읽는 글의 언어를 기준으로 같은 언어 안에서만 넘긴다.
        ArticleQueue.next(after: article, in: data.sortedArticles)
    }

    // MARK: - Navigation

    func open(article: Article) {
        open(articleID: article.id)
    }

    func open(articleID: UUID) {
        guard let article = article(with: articleID) else { return }
        lastOpenStartedAt = Date()
        // 다른 글을 여는 순간 이전 글의 읽기는 멈춘다.
        if readingArticleID != articleID {
            speech.stop()
        }
        readingArticleID = articleID
        recentlyNewCharacters.removeAll()
        if let index = data.articles.firstIndex(where: { $0.id == articleID }) {
            let current = percent(for: article)
            if data.articles[index].initialPercent == nil {
                data.articles[index].initialPercent = current
            }
            data.articles[index].currentPercent = current
        }
        recordOpen(articleID: articleID)
        DebugLogger.info("READER", "글 열기 \(article.noteKey)")
        // 본문은 항상 원문으로 바로 보여 준다. 문장 뜻과 glossary는
        // 독자가 '도움 보기'를 펼칠 때만 준비한다.
        activateMainWindow()
        section = .feed
    }

    func closeReader() {
        // 목록으로 돌아가면 읽던 음성도 함께 멈춘다.
        speech.stop()
        if let id = readingArticleID, let article = article(with: id), let index = data.articles.firstIndex(where: { $0.id == id }) {
            data.articles[index].currentPercent = percent(for: article)
        }
        readingArticleID = nil
        recentlyNewCharacters.removeAll()
    }

    func activateMainWindow() {
        // Dock 아이콘 설정을 유지한 채 창만 앞으로 가져온다.
        AppLifecycle.applyDockVisibility(show: settings.showInDock)
        NSApp.activate(ignoringOtherApps: true)
        // 설정 창과 구분해 메인 창만 앞으로 가져온다.
        if let window = NSApp.windows.first(where: { $0.title == "QuickHeadline" }) {
            if window.isMiniaturized {
                window.deminiaturize(nil)
            }
            window.makeKeyAndOrderFront(nil)
            return
        }
        guard let openWindowAction else {
            DebugLogger.warn("APP", "메인 창을 열 수 없어요 · openWindow 미준비", code: "E-MACOS-APP-0702")
            return
        }
        openWindowAction(id: "main")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
            NSApp.windows
                .first(where: { $0.title == "QuickHeadline" })?
                .makeKeyAndOrderFront(nil)
        }
    }

    // MARK: - Settings

    func updateSettings(_ mutate: (inout AppSettings) -> Void) {
        var copy = settings
        mutate(&copy)
        settings = copy
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        do {
            try AppLifecycle.setLaunchAtLogin(enabled)
            updateSettings { $0.launchAtLogin = enabled }
            if enabled, AppLifecycle.launchAtLoginNeedsApproval {
                loginItemNotice = L("시스템 설정 → 일반 → 로그인 항목에서 QuickHeadline을 허용해 주세요.")
                showToast(
                    L("로그인 항목 승인이 필요해요"),
                    detail: L("시스템 설정 → 일반 → 로그인 항목에서 QuickHeadline을 허용해 주세요.")
                )
            } else {
                loginItemNotice = nil
            }
        } catch {
            DebugLogger.error(
                "APP",
                "로그인 항목 설정 실패 · \(error.localizedDescription)",
                code: "E-MACOS-APP-0701"
            )
            updateSettings { $0.launchAtLogin = AppLifecycle.isLaunchAtLoginEnabled }
            loginItemNotice = L("시스템 설정의 로그인 항목을 확인해 주세요.")
            showToast(
                L("로그인 자동 시작을 바꾸지 못했어요"),
                detail: L("시스템 설정의 로그인 항목을 확인해 주세요.")
            )
        }
    }

    private func settingsChanged() {
        SettingsStore.save(settings)
        AppLifecycle.applyDockVisibility(show: settings.showInDock)
        let signature = ContentLanguage.allCases
            .map { settings.categories(for: $0).joined(separator: ",") }
            .joined(separator: "|")
        if signature != lastCategories {
            lastCategories = signature
            syncSources()
        }
        scheduler.settingsChanged()
        if settings.hasOnboarded, settings.collectIntervalMinutes != lastCollectInterval {
            lastCollectInterval = settings.collectIntervalMinutes
            scheduleNextCollection(after: TimeInterval(max(5, settings.collectIntervalMinutes) * 60))
        }
        Task { await refreshTranslationSetup() }
    }

    // MARK: - Update

    /// 번들에 박힌 표시용 버전. `project.yml`의 MARKETING_VERSION이 정본이다.
    var currentVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0.1.0"
    }

    /// 새 버전을 찾았을 때만 값이 있다.
    var availableUpdate: AvailableUpdate? {
        if case .updateAvailable(let update) = updateState { return update }
        return nil
    }

    /// 수동 확인. 확인 중이면 중복 요청을 보내지 않는다.
    func checkForUpdate() async {
        if case .checking = updateState { return }
        updateState = .checking
        do {
            let release = try await ReleaseChecker.fetchLatest(currentVersion: currentVersion)
            updateCheckedAt = Date()
            if ReleaseChecker.isNewer(tag: release.tagName, than: currentVersion) {
                let notes = (release.body ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                let update = AvailableUpdate(
                    tag: ReleaseChecker.normalizedVersion(release.tagName),
                    htmlURL: release.htmlURL,
                    notes: notes
                )
                updateState = .updateAvailable(update)
                DebugLogger.info("UPDATE", "새 버전 \(update.version) 발견 · 설치 \(currentVersion)")
            } else {
                updateState = .upToDate
            }
        } catch let error as ReleaseCheckError {
            // 릴리스가 아직 없는 것도 확인을 마친 상태로 기록한다.
            if case .noPublishedRelease = error {
                updateCheckedAt = Date()
            }
            updateState = .unavailable(Self.updateMessage(for: error))
            DebugLogger.warn("UPDATE", "업데이트 확인 실패 · \(error)", code: "E-UPDATE-0101")
        } catch {
            updateState = .unavailable(L("업데이트를 확인하지 못했어요."))
            DebugLogger.warn("UPDATE", "업데이트 확인 실패 · \(error.localizedDescription)", code: "E-UPDATE-0101")
        }
    }

    /// 설정한 주기에 맞춰 조용히 확인한다. 앱 시작과 메뉴바 팝오버가 열릴 때 호출.
    func maybeAutoCheckForUpdate() async {
        guard settings.updateCheckFrequency != .never else { return }
        if case .checking = updateState { return }
        if case .updateAvailable = updateState { return }
        let now = Date()
        let due: Bool
        switch settings.updateCheckFrequency {
        case .never:
            due = false
        case .atLaunch:
            due = updateCheckedAt.map { $0 < launchDate } ?? true
        case .daily:
            due = updateCheckedAt.map { now.timeIntervalSince($0) >= 86_400 } ?? true
        case .weekly:
            due = updateCheckedAt.map { now.timeIntervalSince($0) >= 604_800 } ?? true
        }
        guard due else { return }
        await checkForUpdate()
    }

    /// 릴리스 페이지를 기본 브라우저로 연다. 다운로드는 사용자가 직접 고른다.
    func openReleasePage(_ update: AvailableUpdate) {
        guard let url = URL(string: update.htmlURL) else { return }
        NSWorkspace.shared.open(url)
    }

    /// Core 에러는 한국어 문자열을 들고 있지 않고, UI 언어에 맞춰 여기서 번역한다.
    private static func updateMessage(for error: ReleaseCheckError) -> String {
        switch error {
        case .noPublishedRelease:
            return L("아직 게시된 릴리스가 없어요.")
        case .httpStatus(let code):
            return L("릴리스 정보를 받지 못했어요. (HTTP %d)", code)
        case .invalidResponse:
            return L("릴리스 정보를 확인할 수 없어요.")
        case .decodingFailed:
            return L("릴리스 정보를 읽지 못했어요.")
        }
    }

    private var updateCheckedAt: Date? {
        get { UserDefaults.standard.object(forKey: Self.updateCheckedAtKey) as? Date }
        set {
            if let newValue {
                UserDefaults.standard.set(newValue, forKey: Self.updateCheckedAtKey)
            } else {
                UserDefaults.standard.removeObject(forKey: Self.updateCheckedAtKey)
            }
        }
    }

    func setFocusAware(_ enabled: Bool) {
        updateSettings { $0.focusAware = enabled }
        if enabled {
            Task { await focusMonitor.requestAccessIfNeeded() }
        }
    }

    func setCategories(_ categories: [String], language: ContentLanguage? = nil) {
        let language = language ?? settings.selectedLanguage
        var unique: [String] = []
        for category in categories where !unique.contains(category) {
            unique.append(category)
        }
        updateSettings { $0.setCategories(unique, for: language) }
        syncSources()
        if settings.hasOnboarded {
            Task { await refresh(force: true) }
        }
    }

    func toggleCategory(_ category: String, language: ContentLanguage? = nil) {
        let language = language ?? settings.selectedLanguage
        let current = settings.categories(for: language)
        if current.contains(category) {
            guard current.count > 1 else { return }
            setCategories(current.filter { $0 != category }, language: language)
        } else {
            setCategories(current + [category], language: language)
        }
    }

    private func syncSources() {
        var dataset = data
        for index in dataset.sources.indices {
            let source = dataset.sources[index]
            guard isSeededDefault(source) else { continue }
            dataset.sources[index].isEnabled = settings.categories(for: source.language).contains(source.category)
        }
        data = dataset
    }

    func pause() {
        updateSettings {
            $0.paused = true
            $0.pausedUntil = nil
        }
        scheduler.didPauseOrResume()
        DebugLogger.info("EXPOSURE", "일시정지")
    }

    func resume() {
        updateSettings {
            $0.paused = false
            $0.pausedUntil = nil
        }
        scheduler.didPauseOrResume()
        DebugLogger.info("EXPOSURE", "다시 시작")
    }

    func snooze(minutes: Int = 30) {
        updateSettings {
            $0.paused = false
            $0.pausedUntil = Date().addingTimeInterval(TimeInterval(minutes * 60))
        }
        scheduler.didPauseOrResume()
        showToast(L("%d분 동안 조용히 쉴게요", minutes), detail: L("다시 시작하면 그때부터 보여드려요."))
    }

    // MARK: - Onboarding

    func completeOnboarding(
        categories: [String],
        englishCategories: [String],
        enabledLanguages: [ContentLanguage],
        customURLs: [String],
        intervalMinutes: Int,
        holdSeconds: Int,
        autoSpeak: Bool,
        quietHours: Bool
    ) {
        var added: [Source] = []
        for raw in customURLs {
            if let source = makeSource(from: raw), !data.sources.contains(where: { $0.url == source.url }) {
                added.append(source)
            }
        }

        let languages = enabledLanguages.isEmpty ? [ContentLanguage.japanese] : enabledLanguages
        updateSettings {
            $0.categories = categories.isEmpty ? ["旅行"] : categories
            $0.englishCategories = englishCategories.isEmpty ? ["Travel", "Life", "Culture"] : englishCategories
            $0.enabledLanguages = languages
            $0.selectedLanguage = languages.contains($0.selectedLanguage) ? $0.selectedLanguage : languages[0]
            $0.intervalMinutes = intervalMinutes
            $0.holdSeconds = holdSeconds
            $0.autoSpeak = autoSpeak
            $0.quietHoursEnabled = quietHours
            $0.hasOnboarded = true
        }
        lastCategories = ContentLanguage.allCases
            .map { settings.categories(for: $0).joined(separator: ",") }
            .joined(separator: "|")

        if !added.isEmpty {
            var dataset = data
            dataset.sources.append(contentsOf: added)
            data = dataset
        }
        syncSources()
        ensureSeededCharacters()
        scheduler.resetAfterOnboarding()
        persistInBackground()
        showToast(L("소스를 준비했어요"), detail: L("새 글은 조용히, 헤드라인으로 도착해요."))
        DebugLogger.info("ONBOARD", "온보딩 완료 · \(languages.map(\.rawValue).joined(separator: ",")) · ja \(categories.joined(separator: ",")) · en \(englishCategories.joined(separator: ","))")
        Task {
            await refreshTranslationSetup()
            await refresh(force: true)
        }
    }

    private func ensureSeededCharacters() {
        guard data.knownCharacters.isEmpty else { return }
        var dataset = data
        for kana in ReadingModel.seededHiragana(level: max(1, settings.hiraganaLevel)) {
            dataset.knownCharacters[kana] = KnownCharacter(character: kana, firstSeenAt: Date())
        }
        data = dataset
    }

    // MARK: - Sources

    /// Returns nil on success, or a localized message on failure.
    func addSource(urlString: String, category: String? = nil) -> String? {
        guard let source = makeSource(from: urlString, category: category) else {
            return L("주소를 확인해 주세요.")
        }
        if data.sources.contains(where: { $0.url == source.url }) {
            return L("이미 추가한 소스예요.")
        }
        var dataset = data
        dataset.sources.append(source)
        data = dataset
        let language = source.language
        let target = source.category
        if !settings.categories(for: language).contains(target) {
            updateSettings { $0.setCategories(settings.categories(for: language) + [target], for: language) }
        }
        showToast(L("소스를 추가했어요"), detail: source.title)
        Task { await refresh(force: true) }
        return nil
    }

    private func makeSource(from raw: String, category: String? = nil) -> Source? {
        guard let parsed = SourceURLParser.parse(raw) else { return nil }
        let allowed = Set(SeedSources.categories(for: parsed.language).map(\.name))
        let target = category.flatMap { allowed.contains($0) ? $0 : nil } ?? parsed.suggestedCategory
        return Source(
            kind: parsed.kind,
            url: parsed.canonicalURL.absoluteString,
            title: parsed.suggestedTitle,
            category: target,
            isEnabled: true,
            language: parsed.language
        )
    }

    func toggleSource(_ source: Source) {
        // Seeded category sources follow the category picker; toggling one is
        // the same action as adding or removing its category.
        if isSeededDefault(source) {
            toggleCategory(source.category, language: source.language)
            return
        }
        guard let index = data.sources.firstIndex(where: { $0.id == source.id }) else { return }
        var dataset = data
        dataset.sources[index].isEnabled.toggle()
        data = dataset
    }

    func isSeededDefault(_ source: Source) -> Bool {
        switch source.kind {
        case .hashtag:
            guard let seeded = SeedSources.source(for: source.category, language: .japanese) else { return false }
            return seeded.url == source.url && source.title == source.category
        case .feed:
            return SeedSources.englishFeeds.contains { $0.tag == source.url && $0.name == source.title }
        default:
            return false
        }
    }

    func removeSource(_ source: Source) {
        guard !isSeededDefault(source) else { return }
        var dataset = data
        dataset.sources.removeAll { $0.id == source.id }
        data = dataset
        showToast(L("소스를 삭제했어요"), detail: source.title)
    }

    func sourceSubtitle(_ source: Source) -> String {
        switch source.kind {
        case .hashtag: return source.url.replacingOccurrences(of: "https://", with: "")
        case .creator: return L("크리에이터 RSS")
        case .magazine: return L("매거진 RSS")
        case .article: return L("개별 글")
        case .bundled: return L("번들")
        case .feed: return L("RSS 피드")
        }
    }

    // MARK: - Collection

    /// NPR 오디오 모듈만 본문으로 저장된 예전 글을 캐시 HTML에서 다시 추출한다.
    /// 1회만 실행하고, 새 문장이 더 많을 때만 교체한다.
    private func reparseBrokenNPRArticlesIfNeeded() {
        let key = "qh.reparse.npr.v1"
        guard !UserDefaults.standard.bool(forKey: key) else { return }
        var changed = false
        for index in data.articles.indices {
            let article = data.articles[index]
            guard article.language == .english,
                  article.url.contains("npr.org"),
                  article.sentences.count <= 2,
                  let url = URL(string: article.url),
                  let html = ArticleBodyCache.load(noteKey: article.noteKey) else { continue }
            let extracted = ArticleExtractor.extract(html: html, url: url)
            let sentences = SentenceSplitter.sentences(from: extracted.body, language: .english)
            guard sentences.count > article.sentences.count else { continue }
            var updated = article
            updated.sentences = sentences
            updated.titleMeaning = ""
            updated.titleReading = ""
            updated.needsTranslation = true
            data.articles[index] = updated
            changed = true
            DebugLogger.info(
                "SYNC",
                "NPR 본문 재추출 · \(sentences.count)문장 · \(article.title.prefix(40))"
            )
        }
        if changed {
            scheduleSave()
            DebugLogger.info("SYNC", "NPR 본문 재추출 완료")
        }
        UserDefaults.standard.set(true, forKey: key)
    }

    func scheduleNextCollection(after seconds: TimeInterval? = nil) {
        collectTask?.cancel()
        guard settings.hasOnboarded else {
            nextCollectAt = nil
            return
        }
        let delay = max(1, seconds ?? TimeInterval(max(5, settings.collectIntervalMinutes) * 60))
        nextCollectAt = Date().addingTimeInterval(delay)
        collectTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
            guard !Task.isCancelled else { return }
            await self?.refresh()
        }
    }

    func refreshNow() {
        Task { await refresh(force: true) }
    }

    func refresh(force: Bool = false) async {
        guard settings.hasOnboarded else { return }
        guard !isCollecting else { return }
        if !force, let last = lastRefreshAttempt, Date().timeIntervalSince(last) < 10 { return }

        isCollecting = true
        lastRefreshAttempt = Date()
        lastError = nil
        lastErrorCode = nil
        defer {
            isCollecting = false
            scheduleNextCollection(after: TimeInterval(max(5, settings.collectIntervalMinutes) * 60))
        }

        let sources = enabledSources
        if sources.isEmpty {
            DebugLogger.info("SYNC", "활성 소스 없음")
            return
        }

        DebugLogger.info("SYNC", "수집 시작 · 소스 \(sources.count)개")
        var dataset = data
        var newArticles: [Article] = []
        var failure: Error?

        for source in sources {
            if Task.isCancelled { break }
            do {
                if source.kind == .article {
                    if let url = URL(string: source.url) {
                        let key = ArticleFactory.noteKey(from: url)
                        if dataset.articles.contains(where: { $0.noteKey == key }) { continue }
                    }
                    guard let url = URL(string: source.url) else { continue }
                    let fetched = try await client.fetchArticle(url: url, language: source.language)
                    let item = FeedItem(
                        title: fetched.article.title,
                        link: source.url,
                        publishedAt: fetched.article.publishedAt ?? source.addedAt,
                        summaryHTML: "",
                        thumbnailURL: fetched.article.imageURL,
                        creator: fetched.article.author
                    )
                    let article = ArticleFactory.make(
                        item: item,
                        extracted: fetched.article,
                        source: source,
                        category: source.category
                    )
                    _ = ArticleBodyCache.save(html: fetched.rawHTML, noteKey: article.noteKey)
                    newArticles.append(article)
                    if let index = dataset.sources.firstIndex(where: { $0.id == source.id }) {
                        dataset.sources[index].lastFetchedAt = Date()
                    }
                    continue
                }

                guard let parsed = SourceURLParser.parse(source.url), let rssURL = parsed.rssURL else {
                    throw NoteError.invalidURL
                }
                let feed = try await client.fetchFeed(rssURL: rssURL, etag: source.etag, language: source.language)
                if feed.notModified {
                    DebugLogger.cache("SYNC", "RSS 304 · \(source.title)")
                    if let index = dataset.sources.firstIndex(where: { $0.id == source.id }) {
                        dataset.sources[index].lastFetchedAt = Date()
                    }
                    continue
                }
                if let index = dataset.sources.firstIndex(where: { $0.id == source.id }) {
                    dataset.sources[index].etag = feed.etag ?? source.etag
                    dataset.sources[index].lastFetchedAt = Date()
                }

                let knownKeys = Set(dataset.articles.map(\.noteKey)).union(newArticles.map(\.noteKey))
                var candidates = feed.items.filter { item in
                    guard let url = URL(string: item.link) else { return false }
                    return !knownKeys.contains(ArticleFactory.noteKey(from: url))
                }
                if candidates.count > 4 {
                    candidates = Array(candidates.prefix(4))
                }

                for item in candidates {
                    do {
                        guard let url = URL(string: item.link) else { continue }
                        let fetched = try await client.fetchArticle(url: url, language: source.language)
                        let article = ArticleFactory.make(
                            item: item,
                            extracted: fetched.article,
                            source: source,
                            category: source.category
                        )
                        _ = ArticleBodyCache.save(html: fetched.rawHTML, noteKey: article.noteKey)
                        newArticles.append(article)
                        DebugLogger.cache("SYNC", "본문 캐시 · \(article.noteKey)")
                    } catch {
                        failure = failure ?? error
                        log(error, feature: "SYNC", context: item.link)
                    }
                }
            } catch {
                failure = failure ?? error
                log(error, feature: "SYNC", context: source.url)
            }
        }

        if !newArticles.isEmpty {
            dataset.articles.append(contentsOf: newArticles)
            dataset.articles = dataset.sortedArticles
            DebugLogger.info("SYNC", "새 글 \(newArticles.count)편 저장")
        }
        data = dataset
        nextCollectAt = nil

        if let failure, newArticles.isEmpty {
            lastError = friendlyMessage(failure)
            lastErrorCode = (failure as? NoteError)?.code ?? "E-MACOS-NET-0001"
        }

        if !newArticles.isEmpty {
            await translateTitles(for: newArticles)
            Task { await self.translatePending(limit: 3) }
        }
        prefetchSpeech(for: data.sortedArticles)

        DebugLogger.info("SYNC", "수집 완료 · 새 글 \(newArticles.count)편")
    }

    private func noteKey(from link: String) -> String? {
        guard let url = URL(string: link) else { return nil }
        return ArticleFactory.noteKey(from: url)
    }

    private func log(_ error: Error, feature: String, context: String) {
        let code = (error as? NoteError)?.code ?? "E-MACOS-NET-0001"
        DebugLogger.error(feature, "\(error.localizedDescription) · \(context)", code: code)
    }

    private func friendlyMessage(_ error: Error) -> String {
        if let note = error as? NoteError, let message = note.errorDescription {
            return message
        }
        if (error as NSError).domain == NSURLErrorDomain {
            return L("인터넷에 연결되어 있지 않아요.")
        }
        return L("글을 가져오지 못했어요. 잠시 뒤 다시 시도할게요.")
    }

    // MARK: - Translation

    /// 첫 실행 게이트·번역 호출이 공유하는 Apple Translation 언어팩 상태 조회.
    /// 활성 언어 중 현재 라우팅이 Apple Translation인 언어만 필수 팩이다.
    var requiredTranslationPacks: [ContentLanguage] {
        translationProviders.appleRoutedLanguages(in: availableLanguages)
    }

    /// 필수 Apple Translation 언어팩이 모두 설치됐는지. 첫 실행 게이트 통과 조건.
    var translationSetupReady: Bool {
        requiredTranslationPacks.allSatisfy { translationPackStates[$0] == .installed }
    }

    func translationPackState(for language: ContentLanguage) -> TranslationPackState? {
        translationPackStates[language]
    }

    /// 언어팩 설치 상태를 다시 조회한다. 세대 카운터로 겹친 호출 중 마지막 결과만 반영한다.
    func refreshTranslationSetup() async {
        translationRefreshGeneration &+= 1
        let generation = translationRefreshGeneration
        isCheckingTranslationSetup = true
        await translator.refresh()
        var states: [ContentLanguage: TranslationPackState] = [:]
        for language in ContentLanguage.allCases {
            states[language] = await translator.packState(for: language)
        }
        guard generation == translationRefreshGeneration else { return }
        translationPackStates = states
        isCheckingTranslationSetup = false
        didCheckTranslationSetup = true
        let required = requiredTranslationPacks
        translationAvailable = required.allSatisfy { states[$0] == .installed }
        for language in required where states[language] != .installed {
            DebugLogger.warn(
                "MODEL",
                "\(language.rawValue)→ko 번역 언어팩을 사용할 수 없어요 · \(states[language]?.rawValue ?? "unknown")",
                code: "E-MACOS-MODEL-0501"
            )
        }
    }

    private func applePackNotice(_ state: TranslationPackState) -> String {
        switch state {
        case .installed:
            return ""
        case .needsDownload:
            return L("Apple 번역 언어팩을 먼저 받아야 해요. 설정 > 번역 언어팩에서 받을 수 있어요.")
        case .unsupported:
            return L("이 기기에서는 Apple 번역 언어팩을 쓸 수 없어요. 다른 번역 프로바이더를 선택해 주세요.")
        }
    }

    private func appleFailureNotice(_ failure: TranslationFailure?) -> String {
        switch failure {
        case .missingPack(let state):
            return applePackNotice(state)
        case .session:
            return L("Apple 번역을 불러오지 못했어요. 잠시 뒤 다시 시도해 주세요.")
        case .none:
            return L("번역하지 못했어요. 잠시 뒤 다시 시도해 주세요.")
        }
    }

    /// 선택한 언어(탭)에 배정된 번역 프로바이더.
    var activeTranslationProvider: TranslationProvider? {
        translationProviders.effectiveProvider(for: settings.selectedLanguage)
    }

    /// 언어별로 배정된 번역 경로. UI에서 언어마다 프로바이더·모델을 고른다.
    func translationProvider(for language: ContentLanguage) -> TranslationProvider? {
        translationProviders.effectiveProvider(for: language)
    }

    func setTranslationProvider(_ id: String, for language: ContentLanguage) {
        translationProviders.setProvider(id, for: language)
        Task {
            await refreshTranslationSetup()
            if translationSetupReady {
                await translatePending(limit: 4)
            }
        }
    }

    func setTranslationModel(_ model: String, for language: ContentLanguage) {
        translationProviders.setModel(model, for: language)
    }

    func addProvider(_ provider: TranslationProvider) {
        translationProviders.providers.append(provider)
        translationProviders.activeID = provider.id
    }

    func updateProvider(_ provider: TranslationProvider) {
        guard let index = translationProviders.providers.firstIndex(where: { $0.id == provider.id }) else { return }
        translationProviders.providers[index] = provider
    }

    func removeProvider(id: String) {
        guard id != TranslationProvider.appleID else { return }
        let removed = translationProviders.providers.first(where: { $0.id == id })
        translationProviders.providers.removeAll { $0.id == id }
        translationProviders.routes = translationProviders.routes.filter { $0.value.providerID != id }
        if translationProviders.activeID == id {
            translationProviders.activeID = translationProviders.providers.first(where: \.enabled)?.id
                ?? TranslationProvider.appleID
        }
        if let secretID = removed?.secretID, !secretID.isEmpty {
            SecretStore.delete(account: secretID)
        } else {
            SecretStore.delete(account: id)
        }
    }

    func apiKey(for provider: TranslationProvider) -> String {
        guard !provider.secretID.isEmpty else { return "" }
        return SecretStore.load(account: provider.secretID) ?? ""
    }

    @discardableResult
    func saveAPIKey(_ key: String, for provider: TranslationProvider) -> Bool {
        guard !provider.secretID.isEmpty else { return false }
        return SecretStore.save(account: provider.secretID, secret: key)
    }

    func fetchModels(for provider: TranslationProvider) async -> Result<[String], Error> {
        do {
            let models = try await providerClient.fetchModels(
                provider: provider,
                apiKey: apiKey(for: provider)
            )
            return .success(models)
        } catch {
            return .failure(error)
        }
    }

    func testProvider(_ provider: TranslationProvider, language: ContentLanguage = .japanese) async -> Result<Double, Error> {
        let started = Date()
        let sample = language == .japanese
            ? "こんにちは。今日はいい天気ですね。"
            : "The morning train was quiet, and the city looked new."
        do {
            let values = try await providerClient.translate(
                [sample],
                language: language,
                provider: provider,
                apiKey: apiKey(for: provider),
                purpose: "test"
            )
            guard values.first?.isEmpty == false else {
                return .failure(TranslationProviderError.emptyResponse)
            }
            return .success(Date().timeIntervalSince(started))
        } catch {
            TranslationUsageStore.shared.recordFailure(
                kind: "test",
                count: 1,
                provider: provider.name,
                providerType: provider.type.rawValue,
                language: language.rawValue,
                reason: (error as? TranslationProviderError)?.code ?? "E-MACOS-MODEL-0502"
            )
            return .failure(error)
        }
    }

    /// Routes one batch through the provider assigned to this language.
    /// Apple Translation keeps its own cache; online providers rely on
    /// `data.translations` as cache.
    private func translateTexts(
        _ texts: [String],
        language: ContentLanguage,
        purpose: String = "other",
        provider override: TranslationProvider? = nil
    ) async -> [String: String] {
        guard let provider = override ?? translationProviders.effectiveProvider(for: language) else {
            return [:]
        }

        // Apple·원격 모두 `data.translations`를 먼저 본다. 캐시된 문장은
        // 엔진을 부르지 않으므로 호출 수와 메모리 사용이 함께 줄어든다.
        var pending: [String] = []
        var out: [String: String] = [:]
        for text in texts {
            if let value = TranslationCache.lookup(data.translations, text: text, language: language) {
                out[text] = value
            } else {
                pending.append(text)
            }
        }
        guard !pending.isEmpty else { return out }

        switch provider.type {
        case .appleFM:
            let packState = await translator.packState(for: language)
            translationPackStates[language] = packState
            guard packState == .installed else {
                translationAvailable = false
                translationNotice = applePackNotice(packState)
                DebugLogger.warn(
                    "MODEL",
                    "Apple Translation 언어팩 미설치 · \(language.rawValue)→ko · \(packState.rawValue) · purpose \(purpose)",
                    code: "E-MACOS-MODEL-0501"
                )
                return [:]
            }
            translationAvailable = true
            TranslationUsageStore.shared.record(
                kind: purpose,
                count: pending.count,
                provider: provider.name,
                providerType: provider.type.rawValue,
                language: language.rawValue
            )
            let batch = await translator.translateBatch(
                pending,
                language: language,
                limit: pending.count
            )
            if let failure = await translator.lastFailure(for: language) {
                translationNotice = appleFailureNotice(failure)
                DebugLogger.warn(
                    "MODEL",
                    "Apple Translation 실패 · \(language.rawValue)→ko · \(failure)",
                    code: "E-MACOS-MODEL-0502"
                )
            } else if !batch.isEmpty {
                translationNotice = nil
            }
            for (source, value) in batch {
                out[source] = value
            }
            return out
        case .ollama, .openAICompatible, .googleWeb, .edgeWeb, .papagoWeb:
            translationAvailable = true
            do {
                let values = try await providerClient.translate(
                    pending,
                    language: language,
                    provider: provider,
                    apiKey: apiKey(for: provider),
                    purpose: purpose
                )
                for (index, key) in pending.enumerated() where index < values.count {
                    out[key] = values[index]
                }
                translationNotice = nil
                return out
            } catch is CancellationError {
                return out
            } catch let error as URLError where error.code == .cancelled {
                return out
            } catch {
                if Task.isCancelled { return out }
                let code = (error as? TranslationProviderError)?.code ?? "E-MACOS-MODEL-0502"
                TranslationUsageStore.shared.recordFailure(
                    kind: purpose,
                    count: pending.count,
                    provider: provider.name,
                    providerType: provider.type.rawValue,
                    language: language.rawValue,
                    reason: code
                )
                DebugLogger.error(
                    "MODEL",
                    "번역 프로바이더 실패 · \(provider.name) · \(language.rawValue) · \(error.localizedDescription)",
                    code: code
                )
                // 재번역으로 고른 프로바이더가 실패해도 읽기는 막히지 않도록
                // Apple 폴백을 한 번만 시도한다. 언어별 설정 대신 이번 요청의
                // override를 기준으로 폴백 가능 여부를 판단한다.
                let appleFallback: TranslationProvider? = override == nil
                    ? translationProviders.appleFallback(for: language)
                    : translationProviders.providers.first {
                        $0.id == TranslationProvider.appleID && $0.enabled
                    }
                var fallbackNote: String?
                if let appleFallback {
                    let packState = await translator.packState(for: language)
                    translationPackStates[language] = packState
                    if packState == .installed {
                        TranslationUsageStore.shared.record(
                            kind: purpose,
                            count: pending.count,
                            provider: appleFallback.name,
                            providerType: TranslationProviderType.appleFM.rawValue,
                            language: language.rawValue
                        )
                        let fallback = await translator.translateBatch(
                            pending,
                            language: language,
                            limit: pending.count
                        )
                        for (source, value) in fallback {
                            out[source] = value
                        }
                        if !fallback.isEmpty {
                            translationAvailable = true
                            translationNotice = L("번역 서버에 연결하지 못해 Apple Translation으로 대신 번역했어요.")
                            if !didFallbackToApple {
                                didFallbackToApple = true
                                showToast(
                                    L("Apple Translation으로 번역했어요"),
                                    detail: L("%@ · 설정에서 프로바이더를 확인해 주세요.", provider.name)
                                )
                            }
                            return out
                        }
                        fallbackNote = appleFailureNotice(await translator.lastFailure(for: language))
                    } else {
                        fallbackNote = applePackNotice(packState)
                        DebugLogger.warn(
                            "MODEL",
                            "Apple Translation 폴백 불가 · \(language.rawValue)→ko · 언어팩 \(packState.rawValue)",
                            code: "E-MACOS-MODEL-0501"
                        )
                    }
                }
                translationAvailable = false
                if let fallbackNote {
                    translationNotice = L("번역 서버에 연결하지 못했어요. %@", fallbackNote)
                } else {
                    translationNotice = L("번역 서버에 연결하지 못했어요. 설정에서 프로바이더를 확인해 주세요.")
                }
                return out
            }
        }
    }

    private func storeTranslations(_ result: [String: String], language: ContentLanguage) {
        for (source, value) in result where !source.isEmpty && !value.isEmpty {
            data.translations[TranslationCache.key(source, language: language)] = value
        }
    }

    /// 문맥을 포함해 단어 뜻을 번역한다. 원격 프로바이더가 실패하면
    /// 온디바이스 번역으로 단어만이라도 채운다.
    private func translateGlossaryItems(
        _ requests: [GlossaryRequest],
        provider override: TranslationProvider? = nil
    ) async -> [String: String] {
        var output: [String: String] = [:]
        var missing: [GlossaryRequest] = []
        var seen = Set<String>()
        for request in requests {
            let key = request.term.lowercased()
            guard seen.insert(key).inserted else { continue }
            if let value = TranslationCache.glossaryLookup(data.translations, term: request.term),
               !value.isEmpty {
                output[request.term] = value
            } else {
                missing.append(request)
            }
        }
        guard !missing.isEmpty else { return output }

        let provider = override ?? translationProviders.effectiveProvider(for: .english)
        if let provider,
           provider.type != .appleFM,
           !provider.type.isWebEngine {
            do {
                let values = try await providerClient.translateGlossary(
                    missing,
                    provider: provider,
                    apiKey: apiKey(for: provider)
                )
                for (index, request) in missing.enumerated() where index < values.count {
                    output[request.term] = values[index]
                }
                return output
            } catch {
                let code = (error as? TranslationProviderError)?.code ?? "E-MACOS-MODEL-0505"
                TranslationUsageStore.shared.recordFailure(
                    kind: "glossary",
                    count: missing.count,
                    provider: provider.name,
                    providerType: provider.type.rawValue,
                    language: ContentLanguage.english.rawValue,
                    reason: code
                )
                DebugLogger.error(
                    "MODEL",
                    "단어 뜻 번역 실패 · \(provider.name) · \(error.localizedDescription)",
                    code: code
                )
            }
        }

        let appleAllowed: Bool
        if let override {
            appleAllowed = override.type == .appleFM
                || translationProviders.providers.contains {
                    $0.id == TranslationProvider.appleID && $0.enabled
                }
        } else {
            appleAllowed = translationProviders.appleFallback(for: .english) != nil
                || translationProviders.effectiveProvider(for: .english)?.type == .appleFM
        }
        if appleAllowed {
            let packState = await translator.packState(for: .english)
            translationPackStates[.english] = packState
            if packState == .installed {
                let terms = missing.map(\.term)
                TranslationUsageStore.shared.record(
                    kind: "glossary",
                    count: terms.count,
                    provider: "Apple Translation",
                    providerType: TranslationProviderType.appleFM.rawValue,
                    language: ContentLanguage.english.rawValue
                )
                let values = await translator.translateBatch(terms, language: .english, limit: terms.count)
                for term in terms {
                    if let value = values[term], !value.isEmpty {
                        output[term] = value
                    }
                }
                if let failure = await translator.lastFailure(for: .english) {
                    DebugLogger.warn(
                        "MODEL",
                        "영어 glossary Apple Translation 실패 · \(failure)",
                        code: "E-MACOS-MODEL-0502"
                    )
                    if translationProviders.effectiveProvider(for: .english)?.type == .appleFM {
                        translationNotice = appleFailureNotice(failure)
                    }
                }
            } else {
                DebugLogger.warn(
                    "MODEL",
                    "영어 glossary Apple Translation 언어팩 미설치 · \(packState.rawValue)",
                    code: "E-MACOS-MODEL-0501"
                )
                if translationProviders.effectiveProvider(for: .english)?.type == .appleFM {
                    translationAvailable = false
                    translationNotice = applePackNotice(packState)
                }
            }
        }
        return output
    }

    private func translateTitles(for articles: [Article]) async {
        guard translationAvailable, !articles.isEmpty else { return }
        // 번역 결과를 먼저 모은다. await 중에 다른 작업이 data 를 바꿀 수 있으므로
        // 스냅샷을 미리 떠 두고 마지막에 덮어쓰면 그 변경을 잃는다.
        var results: [(language: ContentLanguage, values: [String: String])] = []
        for language in ContentLanguage.allCases {
            let group = articles.filter { $0.language == language }
            let pending = group.filter {
                TranslationCache.lookup(data.translations, text: $0.title, language: language) == nil
            }
            guard !pending.isEmpty else { continue }
            let result = await translateTexts(pending.map(\.title), language: language, purpose: "title")
            if !result.isEmpty {
                results.append((language, result))
            }
        }
        guard !results.isEmpty else { return }

        // 제목 24편을 한 번에 번역하면 data 를 24번 갱신하게 된다. 리더가 열려
        // 있을 때 그때마다 본문 전체가 다시 그려지므로 한 번만 반영한다.
        var next = data
        var changed = false
        for (language, result) in results {
            for (source, value) in result where !source.isEmpty && !value.isEmpty {
                next.translations[TranslationCache.key(source, language: language)] = value
                changed = true
            }
            for article in articles where article.language == language {
                guard let value = result[article.title],
                      let index = next.articles.firstIndex(where: { $0.id == article.id }),
                      next.articles[index].titleMeaning != value else { continue }
                next.articles[index].titleMeaning = value
                changed = true
            }
        }
        if changed { data = next }
    }

    /// 배경 번역은 제목만 처리한다. 피드·플로팅 카드에 바로 필요하고,
    /// 문장 뜻과 glossary는 독자가 '도움 보기'를 펼칠 때 `translateArticleOnDemand`가 맡는다.
    /// `full`은 설정의 "전체 다시 번역"처럼 사용자가 명시적으로 요청한 경우에만 쓴다.
    func translatePending(limit: Int = 6, full: Bool = false) async {
        guard !translationBatchRunning else { return }
        // 읽고 있는 글의 본문 번역이 끝나기 전에는 배경 제목 번역을 멈춘다.
        // 같은 프로바이더를 두고 경쟁하면 정작 화면에 필요한 뜻이 늦어진다.
        if !full, !preparingArticleIDs.isEmpty { return }
        translationBatchRunning = true
        let translationCountBefore = data.translations.count
        beginTranslating()
        defer {
            translationBatchRunning = false
            endTranslating()
            scheduleTranslationPumpIfNeeded(progressed: data.translations.count > translationCountBefore)
        }
        translationAvailable = true
        // 제목만 번역할 때는 한 번에 24개까지 모아 호출 수를 줄인다.
        let pending = pendingArticles(
            limit: full ? limit : max(limit, 24),
            includeSentences: full
        )
        DebugLogger.info(
            "MODEL",
            full
                ? "번역 대기 \(pending.count)편 · \(pending.map(\.language.rawValue).joined(separator: ","))"
                : "제목 번역 대기 \(pending.count)편"
        )
        guard !pending.isEmpty else { return }

        if full {
            for article in pending {
                await translateArticleBody(article)
            }
        } else {
            await translateTitles(for: pending)
            applyTranslations(articleIDs: pending.map(\.id))
        }
        DebugLogger.info("MODEL", "번역 캐시 \(data.translations.count)개")
    }

    /// 한 글의 제목·문장·glossary를 번역하고 데이터에 한 번만 반영한다.
    private func translateArticleBody(
        _ article: Article,
        provider override: TranslationProvider? = nil
    ) async {
        let language = article.language
        var texts = [article.title] + article.sentences.map(\.text)
        texts = texts.filter {
            TranslationCache.lookup(data.translations, text: $0, language: language) == nil
        }

        var translations: [String: String] = [:]
        if !texts.isEmpty {
            translations = await translateTexts(
                texts,
                language: language,
                purpose: "body",
                provider: override
            )
        }
        // 영어 3줄의 가운데 줄 — 문장당 최대 3단어, 문맥과 함께 번역하고 캐시를 우선한다.
        var glossary: [String: String] = [:]
        if language == .english {
            // NLTagger 후보 추출은 문장마다 비용이 들어 메인 액터에서 돌리면
            // 리더 첫 프레임을 막는다. 글당 한 번만 백그라운드에서 뽑아 캐시한다.
            let requests = await Self.glossaryRequests(for: article)
            articleGlossaryTerms[article.id] = Set(requests.map(\.term))
            glossary = await translateGlossaryItems(requests, provider: override)
        }

        // 취소된 작업이 늦게 끝나 새 번역 결과를 덮어쓰지 않게 막는다.
        guard !Task.isCancelled else { return }
        var next = data
        var changed = false
        for (source, value) in translations where !source.isEmpty && !value.isEmpty {
            next.translations[TranslationCache.key(source, language: language)] = value
            changed = true
        }
        for (term, value) in glossary where !term.isEmpty && !value.isEmpty {
            next.translations[TranslationCache.glossaryKey(term)] = value
            changed = true
        }
        if let index = next.articles.firstIndex(where: { $0.id == article.id }) {
            var updated = ArticleFactory.applyingTranslations(
                next.articles[index],
                translations: next.translations
            )
            updated = ArticleFactory.applyingGlossary(updated, translations: next.translations)
            if updated != next.articles[index] {
                next.articles[index] = updated
                changed = true
            }
        }
        if changed { data = next }
    }

    /// 글의 제목·문장에서 glossary 후보를 뽑는다. `NLTagger`는 비용이 커서
    /// 메인 액터 밖에서 실행한다.
    nonisolated private static func glossaryRequests(for article: Article) async -> [GlossaryRequest] {
        await Task.detached(priority: .utility) {
            var requests: [GlossaryRequest] = []
            for sentence in article.sentences {
                requests.append(contentsOf: GlossaryBuilder.requests(in: sentence.text))
            }
            requests.append(contentsOf: GlossaryBuilder.requests(in: article.title))
            return requests
        }.value
    }

    nonisolated private static func glossaryTerms(for article: Article) async -> Set<String> {
        Set(await glossaryRequests(for: article).map(\.term))
    }

    /// 여러 글의 뜻을 한 번에 반영한다. 글마다 `data` 를 갱신하면 리더가
    /// 그 횟수만큼 다시 그려진다.
    private func applyTranslations(articleIDs: [UUID]) {
        guard !articleIDs.isEmpty else { return }
        var next = data
        var changed = false
        for id in articleIDs {
            guard let index = next.articles.firstIndex(where: { $0.id == id }) else { continue }
            var updated = ArticleFactory.applyingTranslations(
                next.articles[index],
                translations: next.translations
            )
            updated = ArticleFactory.applyingGlossary(updated, translations: next.translations)
            if updated != next.articles[index] {
                next.articles[index] = updated
                changed = true
            }
        }
        if changed { data = next }
    }

    /// 독자가 연 글만 문장 뜻과 glossary를 번역한다.
    /// 같은 글을 두 번 요청하지 않고, 이미 다 번역된 글은 즉시 돌아간다.
    func translateArticleOnDemand(
        _ articleID: UUID,
        provider: TranslationProvider? = nil,
        force: Bool = false
    ) async {
        if let running = articleTranslationJobs.job(for: articleID) {
            if !force {
                await running.task.value
                return
            }
            // 응답 없이 매달린 요청이 있어도 새 번역이 바로 출발하게 한다.
            running.task.cancel()
        }
        let job = articleTranslationJobs.start(articleID, replacing: force) {
            await self.performArticleTranslation(articleID, provider: provider, force: force)
        }
        await job.task.value
        articleTranslationJobs.finish(articleID, token: job.token)
    }

    /// 리더에서 도움을 펼 때 호출한다. 번역이 이미 있으면 아무 일도 하지 않는다.
    /// 무거운 glossary 후보 계산은 메인 액터에서 돌리지 않는다.
    func prepareBodyTranslation(_ articleID: UUID) {
        guard let article = article(with: articleID) else { return }
        let bodyMissing = meaningNeedsTranslation(article.titleMeaning, language: article.language)
            || article.sentences.contains {
                meaningNeedsTranslation($0.meaning, language: article.language)
            }
        if bodyMissing || bodyTranslationPending(for: article) {
            startBodyTranslation(articleID, article: article)
            return
        }
        // 뜻은 이미 있는데 glossary 후보를 아직 계산하지 않은 영어 글.
        // 리더가 뜨는 런루프에서 `NLTagger`를 돌리면 진입이 느려지므로
        // 백그라운드로 미루고, 실제로 비어 있을 때만 번역을 시작한다.
        guard article.language == .english,
              articleGlossaryTerms[articleID] == nil,
              preparingArticleIDs.insert(articleID).inserted else { return }
        Task { [weak self] in
            let terms = await Self.glossaryTerms(for: article)
            guard let self else { return }
            self.articleGlossaryTerms[articleID] = terms
            self.preparingArticleIDs.remove(articleID)
            let translations = self.data.translations
            guard TranslationCache.hasMissingGlossary(terms, translations: translations) else {
                return
            }
            self.startBodyTranslation(articleID, article: article)
        }
    }

    /// `prepareBodyTranslation`의 실제 시작 경로. 같은 글을 이미 준비 중이면 무시한다.
    private func startBodyTranslation(_ articleID: UUID, article: Article) {
        guard preparingArticleIDs.insert(articleID).inserted else { return }
        let pending = article.sentences.filter {
            meaningNeedsTranslation($0.meaning, language: article.language)
        }.count
            + (meaningNeedsTranslation(article.titleMeaning, language: article.language) ? 1 : 0)
        bodyTranslationPending[articleID] = pending
        DebugLogger.info("READER", "도움 번역 시작 · \(article.noteKey) · 문장 \(pending)개")
        Task {
            await translateArticleOnDemand(articleID)
            // 같은 글을 다시 번역하는 중이면 그쪽에서 상태를 관리한다.
            if !retranslateArticleIDs.contains(articleID) {
                preparingArticleIDs.remove(articleID)
                bodyTranslationPending[articleID] = nil
            }
            // 본문 번역이 끝나면 밀려 있던 제목 번역을 이어서 처리한다.
            scheduleTranslationPumpIfNeeded(progressed: true)
        }
    }

    /// 리더 배너에 보여 줄 ‘아직 번역되지 않은 문장 수’.
    func bodyTranslationPendingCount(_ articleID: UUID) -> Int {
        bodyTranslationPending[articleID] ?? 0
    }

    private func performArticleTranslation(
        _ articleID: UUID,
        provider: TranslationProvider? = nil,
        force: Bool = false
    ) async {
        guard let article = data.articles.first(where: { $0.id == articleID }) else { return }
        guard force
            || meaningNeedsTranslation(article.titleMeaning, language: article.language)
            || bodyTranslationPending(for: article) else {
            return
        }

        let started = Date()
        beginTranslating()
        defer { endTranslating() }
        translationAvailable = true
        await translateArticleBody(article, provider: provider)
        // 재번역이 이 작업을 취소·대체했으면 실패로 기록하지 않는다.
        if Task.isCancelled { return }
        // 프로바이더 오류는 translateTexts 안에서 삼켜지므로, 결과가 실제로
        // 채워졌는지로 성패를 판정한다. 실패하면 리더가 멈춘 것처럼 보이지 않게
        // 실패 상태를 남겨 '다시 시도' 경로를 제공한다.
        if let updated = data.articles.first(where: { $0.id == articleID }),
           bodyTranslationPending(for: updated)
            || meaningNeedsTranslation(updated.titleMeaning, language: updated.language) {
            failedArticleTranslations.insert(articleID)
            DebugLogger.info("MODEL", "글 번역 미완료 · \(article.noteKey)")
        } else {
            failedArticleTranslations.remove(articleID)
        }
        DebugLogger.info(
            "MODEL",
            "글 번역 완료 · \(article.noteKey) · \(Int(Date().timeIntervalSince(started) * 1000))ms"
        )
    }

    /// 리더의 도움 보기에 문장 뜻과 영어 glossary를 그리려면 번역이 더 필요한지.
    /// 문장 뜻이 비었으면 즉시 true. 영어 glossary는 후보 추출이 무거우므로
    /// (`NLTagger`) 캐시된 후보로만 판정하고, 아직 계산 전이면 false로 둔다.
    /// 실제 glossary 확인은 `prepareBodyTranslation`이 백그라운드에서 한 번 한다.
    /// 저장된 뜻이 비었거나 한국어 번역이 아니면 다시 번역할 대상으로 본다.
    /// 예전에 일본어 원문이 그대로 저장된 문장도 다음 번역에서 한국어로 덮어쓴다.
    private func meaningNeedsTranslation(_ meaning: String, language: ContentLanguage) -> Bool {
        meaning.isEmpty || !TranslationOutputValidator.isAcceptable(meaning, language: language)
    }

    func bodyTranslationPending(for article: Article) -> Bool {
        if article.sentences.contains(where: {
            meaningNeedsTranslation($0.meaning, language: article.language)
        }) { return true }
        guard article.language == .english,
              let terms = articleGlossaryTerms[article.id] else { return false }
        return TranslationCache.hasMissingGlossary(terms, translations: data.translations)
    }

    func isPreparingArticle(_ articleID: UUID) -> Bool {
        preparingArticleIDs.contains(articleID) || retranslateArticleIDs.contains(articleID)
    }

    /// 리더가 화면에 붙을 때 호출한다. `open`부터 리더 표시까지의 지연을 남겨
    /// '본문 진입이 느리다'는 제보를 추측 없이 좁힌다.
    /// onAppear 시점과 그 다음 런루프 시점을 따로 남겨, 지연이 모델 작업인지
    /// 첫 레이아웃인지 구분한다.
    func noteReaderAppeared(_ articleID: UUID) {
        guard let started = lastOpenStartedAt else { return }
        lastOpenStartedAt = nil
        let ms = Int(Date().timeIntervalSince(started) * 1000)
        DebugLogger.perf("READER", "리더 onAppear \(ms)ms · \(articleID.uuidString.prefix(8))")
        DispatchQueue.main.async {
            let firstLayout = Int(Date().timeIntervalSince(started) * 1000)
            DebugLogger.perf("READER", "리더 첫 런루프 \(firstLayout)ms · \(articleID.uuidString.prefix(8))")
        }
    }

    /// 번역을 시도했는데도 뜻이 남아 있는 글인지. 번역 캐시가 나중에 채워지면
    /// (백그라운드 펌프 등) 자동으로 false가 되어 실패 표시가 사라진다.
    func isArticleTranslationFailed(_ articleID: UUID) -> Bool {
        guard let article = article(with: articleID) else { return false }
        if translationProviders.effectiveProvider(for: article.language)?.type == .appleFM,
           translationPackStates[article.language] != .installed {
            return true
        }
        guard failedArticleTranslations.contains(articleID) else { return false }
        return bodyTranslationPending(for: article)
            || meaningNeedsTranslation(article.titleMeaning, language: article.language)
    }

    /// 리더의 '다시 시도'. 실패 표시를 지우고 번역을 새로 요청한다.
    /// Apple 번역 팩이 없으면 요청하지 않고 다운로드 안내로 바꾼다.
    func retryBodyTranslation(_ articleID: UUID) {
        failedArticleTranslations.remove(articleID)
        translationAvailable = true
        guard let article = article(with: articleID) else { return }
        if translationProviders.effectiveProvider(for: article.language)?.type == .appleFM,
           translationPackStates[article.language] != .installed {
            let state = translationPackStates[article.language] ?? .needsDownload
            translationAvailable = false
            translationNotice = applePackNotice(state)
            DebugLogger.warn(
                "MODEL",
                "다시 시도 보류 · \(article.noteKey) · Apple Translation 언어팩 미설치 · \(article.language.rawValue)→ko · \(state.rawValue)",
                code: "E-MACOS-MODEL-0501"
            )
            Task { await refreshTranslationSetup() }
            return
        }
        prepareBodyTranslation(articleID)
    }

    /// 리더에서 고른 프로바이더·모델로 이 글만 다시 번역한다. 선택 조합은
    /// 이번 요청에만 쓰고 언어별 설정은 바꾸지 않는다. 기존 제목·문장·glossary
    /// 캐시를 지운 뒤 같은 키에 새 결과를 덮어쓴다.
    func retranslateArticle(_ articleID: UUID, providerID: String, model overrideModel: String) {
        guard let article = article(with: articleID),
              var provider = translationProviders.providers.first(where: { $0.id == providerID }) else {
            translationNotice = L("다시 번역할 프로바이더를 찾지 못했어요. 설정에서 프로바이더를 확인해 주세요.")
            DebugLogger.warn("MODEL", "다시 번역 실패 · 프로바이더 없음 · \(providerID)", code: "E-MACOS-MODEL-0503")
            return
        }
        let model = overrideModel.trimmingCharacters(in: .whitespacesAndNewlines)
        if !model.isEmpty { provider.model = model }
        guard retranslateArticleIDs.insert(articleID).inserted else {
            translationNotice = L("이미 다시 번역하고 있어요.")
            return
        }
        // 재번역이 끝날 때까지 기본 번역 경로가 같은 글을 다시 시작하지 않게 막는다.
        preparingArticleIDs.insert(articleID)
        failedArticleTranslations.remove(articleID)
        translationAvailable = true
        DebugLogger.info(
            "MODEL",
            "다시 번역 · \(article.noteKey) · \(provider.name)\(model.isEmpty ? "" : " · \(model)")"
        )
        Task {
            defer {
                retranslateArticleIDs.remove(articleID)
                preparingArticleIDs.remove(articleID)
                bodyTranslationPending[articleID] = nil
                scheduleTranslationPumpIfNeeded(progressed: true)
            }
            if provider.type == .appleFM {
                let packState = await translator.packState(for: article.language)
                translationPackStates[article.language] = packState
                guard packState == .installed else {
                    translationAvailable = false
                    translationNotice = applePackNotice(packState)
                    DebugLogger.warn(
                        "MODEL",
                        "다시 번역 보류 · \(article.noteKey) · Apple Translation 언어팩 미설치 · \(article.language.rawValue)→ko · \(packState.rawValue)",
                        code: "E-MACOS-MODEL-0501"
                    )
                    return
                }
            }
            // 진행 중인 기본 번역이 있으면 취소한다. 응답이 늦게 와도 취소된
            // 작업은 결과를 저장하지 않으므로 새 캐시를 덮어쓰지 않는다.
            articleTranslationJobs.job(for: articleID)?.task.cancel()
            let terms = await Self.glossaryTerms(for: article)
            articleGlossaryTerms[articleID] = terms
            invalidateArticleTranslations(article, glossaryTerms: terms)
            bodyTranslationPending[articleID] = article.sentences.count + 1
            await translateArticleOnDemand(articleID, provider: provider, force: true)
        }
    }

    /// 한 글의 제목·문장·glossary 캐시와 화면에 채워진 뜻을 비운다.
    /// 다른 글의 캐시는 건드리지 않는다.
    private func invalidateArticleTranslations(_ article: Article, glossaryTerms: Set<String>) {
        var next = data
        let language = article.language
        let cacheKeys = TranslationCache.articleCacheKeys(
            title: article.title,
            sentences: article.sentences.map(\.text),
            glossaryTerms: glossaryTerms,
            language: language
        )
        for cacheKey in cacheKeys {
            next.translations.removeValue(forKey: cacheKey)
        }
        if let index = next.articles.firstIndex(where: { $0.id == article.id }) {
            next.articles[index].titleMeaning = ""
            next.articles[index].needsTranslation = true
            if language == .english {
                next.articles[index].titleReading = ""
            }
            for sentenceIndex in next.articles[index].sentences.indices {
                next.articles[index].sentences[sentenceIndex].meaning = ""
                if language == .english {
                    next.articles[index].sentences[sentenceIndex].glossary = []
                }
            }
        }
        data = next
        scheduleSave()
    }

    /// 선택한 언어를 먼저, 나머지 사용 언어를 번갈아 처리한다.
    /// 한 언어의 대기 글이 많아도 다른 언어가 굶지 않는다.
    /// `includeSentences`가 false면 제목만 필요한 글을 고른다.
    private func pendingArticles(limit: Int, includeSentences: Bool = true) -> [Article] {
        let order = translationLanguageOrder()
        let buckets = order.map { language in
            data.articles.filter {
                guard $0.language == language else { return false }
                return includeSentences
                    ? ($0.needsTranslation || $0.titleMeaning.isEmpty)
                    : $0.titleMeaning.isEmpty
            }
        }
        var result: [Article] = []
        var index = 0
        while result.count < limit {
            var added = false
            for bucket in buckets where index < bucket.count {
                result.append(bucket[index])
                added = true
                if result.count >= limit { break }
            }
            guard added else { break }
            index += 1
        }
        return result
    }

    private func translationLanguageOrder() -> [ContentLanguage] {
        let enabled = availableLanguages
        let selected = settings.selectedLanguage
        return [selected] + enabled.filter { $0 != selected }
    }

    var pendingTranslationCount: Int {
        data.articles.filter { $0.titleMeaning.isEmpty }.count
    }

    /// 한 배치가 끝난 뒤 제목이 남아 있으면 짧게 이어서 처리한다.
    /// 문장·glossary는 독자가 글을 열 때만 번역하므로 백그라운드에서 돌지 않는다.
    /// 일시적인 프로바이더 오류로 진전이 없으면 짧게 재시도하고,
    /// 3회 연속 실패하면 다음 수집·실행까지 기다린다.
    private func scheduleTranslationPumpIfNeeded(progressed: Bool) {
        guard !translationPumpScheduled else { return }
        guard !pendingArticles(limit: 1, includeSentences: false).isEmpty else {
            translationPumpFailures = 0
            return
        }
        if progressed {
            translationPumpFailures = 0
        } else {
            translationPumpFailures += 1
            guard translationPumpFailures <= 3 else { return }
        }
        translationPumpScheduled = true
        let delay: UInt64 = progressed ? 1_200_000_000 : 20_000_000_000
        Task { [weak self] in
            try? await Task.sleep(nanoseconds: delay)
            guard let self else { return }
            self.translationPumpScheduled = false
            await self.translatePending(limit: progressed ? 3 : 2)
        }
    }

    /// Discards cached meanings and rebuilds the library with the active
    /// provider. Pass a language to retranslate only that tab.
    func retranslateAll(language: ContentLanguage? = nil) async {
        beginTranslating()
        defer { endTranslating() }
        if let language {
            let prefix = "\(language.rawValue)|"
            data.translations = data.translations.filter { !$0.key.hasPrefix(prefix) }
            if language == .english {
                data.translations = data.translations.filter { !$0.key.hasPrefix("gl|en|") }
            }
            if language == .japanese {
                // v1의 접두사 없는 키는 모두 일본어 캐시였다.
                data.translations = data.translations.filter { $0.key.contains("|") }
            }
        } else {
            data.translations = [:]
        }
        await translator.clearCache()
        for index in data.articles.indices {
            guard language == nil || data.articles[index].language == language else { continue }
            data.articles[index].titleMeaning = ""
            if data.articles[index].language == .english {
                data.articles[index].titleReading = ""
            }
            data.articles[index].needsTranslation = true
            for sentence in data.articles[index].sentences.indices {
                data.articles[index].sentences[sentence].meaning = ""
                data.articles[index].sentences[sentence].glossary = []
            }
        }
        scheduleSave()

        var guardCount = 0
        while guardCount < 200 {
            let pending = data.articles.filter {
                (language == nil || $0.language == language)
                    && ($0.needsTranslation || $0.titleMeaning.isEmpty)
            }
            guard !pending.isEmpty else { break }
            let before = data.translations.count
            await translatePending(limit: 4, full: true)
            guard data.translations.count > before else { break }
            guardCount += 1
        }
        let remainingArticles = data.articles.filter {
            (language == nil || $0.language == language)
                && ($0.needsTranslation || $0.titleMeaning.isEmpty)
        }
        // 일괄 재번역이 끝났는데도 뜻이 비어 있으면 실패로 남긴다. 실패 표시는
        // 번역이 나중에 채워지면 자동으로 풀리므로(isArticleTranslationFailed),
        // 리더가 '뜻 준비 중'에 머무는 대신 '다시 시도'를 보여 줄 수 있다.
        failedArticleTranslations.formUnion(remainingArticles.map(\.id))
        DebugLogger.info("MODEL", "다시 번역 · \(language?.rawValue ?? "all") · 남은 글 \(remainingArticles.count)편")
    }

    private func beginTranslating() {
        translatingCount += 1
        isTranslating = true
    }

    private func endTranslating() {
        translatingCount = max(0, translatingCount - 1)
        isTranslating = translatingCount > 0
    }

    // MARK: - Exposure bookkeeping

    /// 플로팅 카드의 언어는 선택한 탭과 무관하게 영어↔일본어를 번갈아 쓰거나
    /// 무작위로 고른다. 마지막 플로팅 글의 언어를 기준으로 다음 언어를 정한다.
    func nextFloatingLanguage() -> ContentLanguage {
        let languagesWithArticles = Set(data.articles.map(\.language))
        let rotationPool = availableLanguages.filter { languagesWithArticles.contains($0) }
        let pool = rotationPool.isEmpty ? availableLanguages : rotationPool
        return FloatingLanguageRotation.choose(
            mode: settings.floatingLanguageMode,
            after: lastFloatingLanguage(),
            among: pool
        ) ?? settings.selectedLanguage
    }

    /// 최근 플로팅의 언어. 노출 기록에 언어가 없던 예전 데이터는 글에서 찾는다.
    private func lastFloatingLanguage() -> ContentLanguage? {
        for event in data.exposures.reversed() where event.surface == .floating {
            if let language = event.language { return language }
            if let language = article(with: event.articleID)?.language { return language }
        }
        return nil
    }

    func nextArticleForExposure() -> Article? {
        let language = nextFloatingLanguage()
        return ExposurePicker.nextArticle(
            language: language,
            categories: settings.categories(for: language),
            articles: data.sortedArticles,
            exposures: data.exposures
        )
    }

    @discardableResult
    func recordFloatingShown(article: Article) -> UUID {
        let event = ExposureEvent(
            articleID: article.id,
            language: article.language,
            shownAt: Date(),
            surface: .floating
        )
        var dataset = data
        dataset.exposures.append(event)
        let key = QNDate.dayKey()
        var stat = dataset.dailyStats[key] ?? DailyStat(dateKey: key)
        stat.floatingsShown += 1
        stat.topCategory = article.category
        dataset.dailyStats[key] = stat
        data = dataset
        DebugLogger.info("EXPOSURE", "플로팅 표시 · \(article.language.rawValue) · \(article.noteKey)")
        return event.id
    }

    func recordFloatingDismissed(exposureID: UUID, clicked: Bool) {
        guard let index = data.exposures.firstIndex(where: { $0.id == exposureID }) else { return }
        var dataset = data
        dataset.exposures[index].dismissedAt = Date()
        dataset.exposures[index].clicked = clicked
        data = dataset
    }

    func recordFloatingClicked(exposureID: UUID) {
        recordFloatingDismissed(exposureID: exposureID, clicked: true)
    }

    private func recordOpen(articleID: UUID) {
        let already = data.exposures.contains { $0.articleID == articleID && $0.clicked }
        guard !already else { return }
        var dataset = data
        dataset.exposures.append(
            ExposureEvent(articleID: articleID, shownAt: Date(), dismissedAt: Date(), clicked: true, surface: .manual)
        )
        data = dataset
    }

    func autoReadFloatingTitle(_ article: Article) {
        guard settings.autoSpeak else { return }
        // 소리를 먼저 시작하고, 글자 기록은 다음 런루프로 미뤄 첫 재생 지연을 줄인다.
        speech.speakText(
            article.title,
            configuration: speechConfiguration(for: article.language),
            articleID: article.id
        )
        Task { @MainActor [weak self] in
            self?.recordCharacters(from: article.title, articleID: article.id, reason: .playback)
        }
    }

    /// 플로팅 카드의 "다시 읽기". 같은 제목을 두 번 세지 않도록 글자 기록은
    /// 건드리지 않고 음성만 처음부터 다시 재생한다.
    func replayFloatingTitle(_ article: Article) {
        speakTitle(article, record: false)
    }

    // MARK: - Character recording

    @discardableResult
    func recordCharacters(from text: String, articleID: UUID?, reason: RecordReason) -> [String] {
        // 영어는 글자 도감을 쓰지 않는다. 읽은 문장 수만 기록한다.
        if let articleID,
           let article = data.articles.first(where: { $0.id == articleID }),
           !article.language.usesCharacterCoverage {
            if reason == .sentence {
                var dataset = data
                let key = QNDate.dayKey()
                var stat = dataset.dailyStats[key] ?? DailyStat(dateKey: key)
                stat.sentencesRead += 1
                stat.topCategory = article.category
                dataset.dailyStats[key] = stat
                data = dataset
            }
            return []
        }
        let chars = ReadingModel.uniqueCharacters(in: text)
        guard !chars.isEmpty else { return [] }
        var dataset = data
        var added: [String] = []

        for character in chars {
            if var existing = dataset.knownCharacters[character] {
                existing.count += 1
                dataset.knownCharacters[character] = existing
            } else {
                dataset.knownCharacters[character] = KnownCharacter(
                    character: character,
                    firstSeenAt: Date(),
                    sourceArticleID: articleID
                )
                added.append(character)
            }
        }

        if let articleID, let article = dataset.articles.first(where: { $0.id == articleID }) {
            let key = QNDate.dayKey()
            var stat = dataset.dailyStats[key] ?? DailyStat(dateKey: key)
            if reason == .sentence {
                stat.sentencesRead += 1
            }
            stat.newChars += added.count
            stat.topCategory = article.category
            dataset.dailyStats[key] = stat
            if let index = dataset.articles.firstIndex(where: { $0.id == articleID }) {
                let known = Set(dataset.knownCharacters.keys)
                dataset.articles[index].currentPercent = ReadingModel.percent(
                    article: dataset.articles[index],
                    known: known
                )
            }
        }

        data = dataset
        knownRevision += 1
        overallCache = nil

        if !added.isEmpty {
            recentlyNewCharacters.formUnion(added)
            let sample = added.prefix(4).joined(separator: "·")
            showToast(
                L("%@를 만났어요", sample),
                detail: L("점수는 없어요. 읽으면서 자동으로 담겼어요.")
            )
        }
        return added
    }

    func handleSentenceStarted(_ sentence: Sentence, articleID: UUID) {
        recordCharacters(from: sentence.text, articleID: articleID, reason: .sentence)
    }

    func speakTitle(_ article: Article, record: Bool = true) {
        if record {
            recordCharacters(from: article.title, articleID: article.id, reason: .playback)
        }
        speech.speakText(
            article.title,
            configuration: speechConfiguration(for: article.language),
            articleID: article.id
        )
    }

    func playArticle(_ article: Article, from sentence: Sentence? = nil) {
        let sentences: [Sentence]
        if let sentence {
            sentences = [sentence]
        } else {
            sentences = article.sentences
        }
        let configuration = speechConfiguration(for: article.language)
        // '이 글 듣기'는 제목부터 읽는다. 특정 문장만 다시 들을 때는 제목을 넣지 않는다.
        speech.play(
            sentences: sentences,
            articleID: article.id,
            intro: sentence == nil ? article.title : nil,
            configuration: configuration
        )
        speech.prefetch(
            texts: (sentence == nil ? [article.title] : []) + article.sentences.map(\.text),
            configuration: configuration
        )
    }

    func saveWordTap(articleID: UUID, token: Token, reading: String, meaning: String) {
        let language = data.articles.first(where: { $0.id == articleID })?.language ?? settings.selectedLanguage
        let tap = WordTap(
            word: token.surface,
            reading: reading,
            meaning: meaning,
            articleID: articleID,
            language: language
        )
        var dataset = data
        dataset.wordTaps.append(tap)
        data = dataset
        showToast(L("단어장에 담았어요"), detail: language.usesFurigana ? "\(token.surface) · \(reading)" : token.surface)
    }

    func tokenMeaning(_ token: Token, articleID: UUID) async -> String {
        let language = data.articles.first(where: { $0.id == articleID })?.language ?? settings.selectedLanguage
        if language.usesFurigana, let meaning = MiniDictionary.meaning(for: token) {
            return meaning
        }
        if let cached = TranslationCache.lookup(data.translations, text: token.surface, language: language) {
            return cached
        }
        let result = await translateTexts([token.surface], language: language, purpose: "word")
        if let translated = result[token.surface], !translated.isEmpty {
            storeTranslations([token.surface: translated], language: language)
            scheduleSave()
            return translated
        }
        if translationProviders.appleFallback(for: language) != nil {
            let packState = await translator.packState(for: language)
            translationPackStates[language] = packState
            if packState == .installed {
                if let translated = await translator.translate(token.surface, language: language) {
                    TranslationUsageStore.shared.record(
                        kind: "word",
                        count: 1,
                        provider: "Apple Translation",
                        providerType: TranslationProviderType.appleFM.rawValue,
                        language: language.rawValue
                    )
                    storeTranslations([token.surface: translated], language: language)
                    scheduleSave()
                    return translated
                }
                if let failure = await translator.lastFailure(for: language),
                   translationProviders.effectiveProvider(for: language)?.type == .appleFM {
                    translationNotice = appleFailureNotice(failure)
                    DebugLogger.warn(
                        "MODEL",
                        "단어 뜻 Apple Translation 실패 · \(language.rawValue)→ko · \(failure)",
                        code: "E-MACOS-MODEL-0502"
                    )
                }
            } else {
                DebugLogger.warn(
                    "MODEL",
                    "단어 뜻 Apple Translation 언어팩 미설치 · \(language.rawValue)→ko · \(packState.rawValue)",
                    code: "E-MACOS-MODEL-0501"
                )
                if translationProviders.effectiveProvider(for: language)?.type == .appleFM {
                    translationAvailable = false
                    translationNotice = applePackNotice(packState)
                }
            }
        }
        return L("뜻 준비 중")
    }

    func tokenReading(_ token: Token) -> String {
        MiniDictionary.reading(for: token)
    }

    // MARK: - Toast

    func showToast(_ title: String, detail: String? = nil, duration: TimeInterval = 3.6) {
        toastTask?.cancel()
        toast = QNToast(title: title, detail: detail)
        toastTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(duration * 1_000_000_000))
            guard !Task.isCancelled else { return }
            self?.toast = nil
        }
    }

    // MARK: - Cache & persistence

    func clearBodyCache() {
        ArticleBodyCache.clear()
        showToast(L("본문 캐시를 비웠어요"), detail: L("모은 글과 글자는 그대로예요."))
        DebugLogger.cache("CACHE", "본문 캐시 비우기")
    }

    private func scheduleSave() {
        saveTask?.cancel()
        saveTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            guard !Task.isCancelled else { return }
            self?.persistInBackground()
        }
    }

    private func persistInBackground() {
        latestSnapshot = data
        guard !saveInFlight else { return }
        drainSaveQueue()
    }

    /// 저장 큐가 비어 있을 때만 시작하고, 그 사이 들어온 변경은 마지막 하나로 합친다.
    private func drainSaveQueue() {
        guard let snapshot = latestSnapshot, let url = try? QNPaths.dataFile() else { return }
        latestSnapshot = nil
        saveInFlight = true
        saveQueue.async { [weak self] in
            let started = Date()
            do {
                try JSONStore.save(snapshot, to: url, pretty: false)
                Self.logSave(started, url: url)
            } catch {
                DebugLogger.error(
                    "STORE",
                    "데이터 저장 실패 · \(error.localizedDescription)",
                    code: "E-MACOS-STORE-0601"
                )
            }
            Task { @MainActor in
                self?.saveInFlight = false
                self?.drainSaveQueue()
            }
        }
    }

    nonisolated private static func logSave(_ started: Date, url: URL) {
        let ms = Int(Date().timeIntervalSince(started) * 1000)
        let bytes = (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? NSNumber)?.doubleValue ?? 0
        DebugLogger.perf("STORE", "저장 완료 · \(ms)ms · \(String(format: "%.1f", bytes / 1_048_576))MB")
    }

    /// 사용자가 명시적으로 저장하거나 앱을 종료할 때는 최신 스냅샷을 기다린다.
    func saveNow() {
        saveTask?.cancel()
        latestSnapshot = nil
        guard let url = try? QNPaths.dataFile() else { return }
        let snapshot = data
        saveQueue.sync {
            let started = Date()
            do {
                try JSONStore.save(snapshot, to: url, pretty: false)
                Self.logSave(started, url: url)
            } catch {
                DebugLogger.error(
                    "STORE",
                    "데이터 저장 실패 · \(error.localizedDescription)",
                    code: "E-MACOS-STORE-0601"
                )
            }
        }
        SettingsStore.save(settings)
    }

    // MARK: - Helpers

    private func isKanji(_ text: String) -> Bool {
        guard let scalar = text.unicodeScalars.first else { return false }
        return (0x4E00...0x9FFF).contains(scalar.value) || (0x3400...0x4DBF).contains(scalar.value)
    }

    private func katakana(_ hiragana: String) -> String {
        guard let scalar = hiragana.unicodeScalars.first,
              scalar.value >= 0x3041, scalar.value <= 0x3096,
              let converted = UnicodeScalar(scalar.value + 0x60) else { return hiragana }
        return String(Character(converted))
    }
}

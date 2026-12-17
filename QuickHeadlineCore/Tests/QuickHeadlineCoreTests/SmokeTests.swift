import XCTest
@testable import QuickHeadlineCore

final class KanaHangulTests: XCTestCase {
    func testBasicWords() {
        XCTAssertEqual(KanaHangul.transcribe("きょうと"), "쿄-토")
        XCTAssertEqual(KanaHangul.transcribe("とうきょう"), "토-쿄-")
        XCTAssertEqual(KanaHangul.transcribe("おおさか"), "오-사카")
        XCTAssertEqual(KanaHangul.transcribe("きっさてん"), "킷사텐")
        XCTAssertEqual(KanaHangul.transcribe("がっこう"), "갓코-")
        XCTAssertEqual(KanaHangul.transcribe("しんぶん"), "신분")
        XCTAssertEqual(KanaHangul.transcribe("せんせい"), "센세-")
        XCTAssertEqual(KanaHangul.transcribe("おいしい"), "오이시-")
        XCTAssertEqual(KanaHangul.transcribe("こい"), "코이")
        XCTAssertEqual(KanaHangul.transcribe("コーヒー"), "코-히-")
    }

    func testDigraphs() {
        XCTAssertEqual(KanaHangul.transcribe("しゃしん"), "샤신")
        XCTAssertEqual(KanaHangul.transcribe("じゃ"), "자")
        XCTAssertEqual(KanaHangul.transcribe("きゅう"), "큐-")
        XCTAssertEqual(KanaHangul.transcribe("ふぁん"), "판")
    }

    func testParticles() {
        let tokens = [
            Token(surface: "あさ", reading: "あさ"),
            Token(surface: "は", reading: "は"),
            Token(surface: "、", reading: "、"),
            Token(surface: "ほん", reading: "ほん"),
            Token(surface: "を", reading: "を")
        ]
        XCTAssertEqual(KanaHangul.transcribe(tokens: tokens), "아사와, 혼오")
    }

    func testSentenceLine() {
        let tokens = FuriganaEngine.tokenize("京都の朝は、少し静かでした。")
        XCTAssertEqual(KanaHangul.transcribe(tokens: tokens), "쿄-토노 아사와, 스코시 시즈카데시타.")
    }
}

final class FuriganaTests: XCTestCase {
    func testReading() {
        XCTAssertEqual(FuriganaEngine.reading(for: "京都"), "きょうと")
        XCTAssertEqual(FuriganaEngine.reading(for: "喫茶店"), "きっさてん")
    }

    func testRubyRunsKeepOkurigana() {
        let runs = FuriganaEngine.rubyRuns(for: "静か")
        XCTAssertEqual(runs.map(\.text).joined(), "静か")
        XCTAssertEqual(runs.first?.ruby, "しず")
    }
}

final class ReadingModelTests: XCTestCase {
    func testUniqueCharactersExcludePunctuation() {
        let chars = ReadingModel.uniqueCharacters(in: "京都の朝は、少し静かでした。ABC 123")
        XCTAssertTrue(chars.contains("京"))
        XCTAssertTrue(chars.contains("の"))
        XCTAssertFalse(chars.contains("、"))
        XCTAssertFalse(chars.contains("A"))
        XCTAssertFalse(chars.contains("1"))
    }

    func testPercent() {
        let chars: Set<String> = ["京", "都", "の"]
        XCTAssertEqual(ReadingModel.percent(of: chars, known: ["京", "の"]), 200.0 / 3.0, accuracy: 0.001)
        XCTAssertEqual(ReadingModel.percent(of: [], known: []), 0)
    }

    func testSeededHiragana() {
        XCTAssertEqual(ReadingModel.seededHiragana(level: 0).count, 0)
        XCTAssertEqual(ReadingModel.seededHiragana(level: 1).count, 18)
        XCTAssertEqual(ReadingModel.seededHiragana(level: 2).count, 46)
    }
}

final class NoteURLParserTests: XCTestCase {
    func testCreator() {
        let parsed = NoteURLParser.parse("https://note.com/haruka")
        XCTAssertEqual(parsed?.kind, .creator)
        XCTAssertEqual(parsed?.rssURL?.absoluteString, "https://note.com/haruka/rss")
    }

    func testMagazine() {
        let parsed = NoteURLParser.parse("note.com/haruka/m/12345")
        XCTAssertEqual(parsed?.kind, .magazine)
        XCTAssertEqual(parsed?.rssURL?.absoluteString, "https://note.com/haruka/m/12345/rss")
    }

    func testHashtag() {
        let parsed = NoteURLParser.parse("https://note.com/hashtag/%E6%97%85%E8%A1%8C")
        XCTAssertEqual(parsed?.kind, .hashtag)
        XCTAssertEqual(parsed?.hashtag, "旅行")
        XCTAssertEqual(parsed?.rssURL?.path, "/hashtag/旅行/rss")
    }

    func testArticle() {
        let parsed = NoteURLParser.parse("https://note.com/haruka/n/nabc123")
        XCTAssertEqual(parsed?.kind, .article)
        XCTAssertEqual(parsed?.noteKey, "nabc123")
    }

    func testRejectsSearchAndForeignHosts() {
        XCTAssertNil(NoteURLParser.parse("https://note.com/search?q=test"))
        XCTAssertNil(NoteURLParser.parse("https://example.com/haruka"))
    }
}

final class AppSettingsTests: XCTestCase {
    func testQuietHoursWrapMidnight() {
        var settings = AppSettings.default
        settings.quietHoursEnabled = true
        settings.quietStartHour = 22
        settings.quietEndHour = 8
        let calendar = Calendar(identifier: .gregorian)
        let night = calendar.date(from: DateComponents(year: 2026, month: 11, day: 19, hour: 23))!
        let morning = calendar.date(from: DateComponents(year: 2026, month: 11, day: 19, hour: 7))!
        let noon = calendar.date(from: DateComponents(year: 2026, month: 11, day: 19, hour: 12))!
        XCTAssertTrue(settings.isQuiet(at: night, calendar: calendar))
        XCTAssertTrue(settings.isQuiet(at: morning, calendar: calendar))
        XCTAssertFalse(settings.isQuiet(at: noon, calendar: calendar))
    }

    func testExposurePolicy() {
        var settings = AppSettings.default
        settings.quietHoursEnabled = false
        XCTAssertTrue(ExposurePolicy.canShow(settings: settings))
        settings.paused = true
        XCTAssertFalse(ExposurePolicy.canShow(settings: settings))
        settings.paused = false
        XCTAssertFalse(ExposurePolicy.canShow(settings: settings, isFullscreen: true))
        XCTAssertTrue(ExposurePolicy.canShow(settings: settings, isFocusMode: true))
        settings.focusAware = true
        XCTAssertFalse(ExposurePolicy.canShow(settings: settings, isFocusMode: true))
    }

    func testRecommendedDisplayDefaults() {
        let settings = AppSettings.default
        XCTAssertEqual(
            settings.japaneseDisplay,
            LanguageDisplay(showFurigana: true, showPronunciation: true, showMeaning: true)
        )
        XCTAssertEqual(
            settings.englishDisplay,
            LanguageDisplay(showMeaning: true, showGlossary: true)
        )
        XCTAssertTrue(settings.display(for: .japanese).showFurigana)
        XCTAssertTrue(settings.display(for: .japanese).showPronunciation)
        XCTAssertTrue(settings.display(for: .japanese).showMeaning)
        XCTAssertTrue(settings.display(for: .english).showGlossary)
        XCTAssertTrue(settings.display(for: .english).showMeaning)
    }

    func testDisplayPerLanguageIsIndependent() {
        var settings = AppSettings.default
        var japanese = settings.display(for: .japanese)
        japanese.showMeaning = false
        settings.setDisplay(japanese, for: .japanese)
        var english = settings.display(for: .english)
        english.showGlossary = false
        settings.setDisplay(english, for: .english)

        XCTAssertFalse(settings.japaneseDisplay.showMeaning)
        XCTAssertTrue(settings.japaneseDisplay.showGlossary)
        XCTAssertFalse(settings.englishDisplay.showGlossary)
        XCTAssertTrue(settings.englishDisplay.showMeaning)
    }
}

final class ParsingTests: XCTestCase {
    func testRSSParser() {
        let xml = """
        <?xml version="1.0" encoding="UTF-8"?>
        <rss version="2.0" xmlns:media="http://search.yahoo.com/mrss/">
        <channel><title>t</title>
        <item>
          <title>京都の朝</title>
          <link>https://note.com/a/n/n1</link>
          <pubDate>Thu, 19 Nov 2026 11:00:00 +0900</pubDate>
          <description><![CDATA[<p>本文です。</p>]]></description>
          <media:thumbnail url="https://example.com/a.jpg" />
        </item>
        </channel></rss>
        """
        let items = RSSParser.parse(data: Data(xml.utf8))
        XCTAssertEqual(items.count, 1)
        XCTAssertEqual(items[0].title, "京都の朝")
        XCTAssertEqual(items[0].thumbnailURL, "https://example.com/a.jpg")
    }

    func testArticleExtractor() {
        let html = """
        <html><head>
        <meta property="og:title" content="京都で、ひとり旅｜はるか">
        <script type="application/ld+json">
        {"@context":"http://schema.org","@graph":[{"@type":"BlogPosting","headline":"京都で、ひとり旅","author":{"@type":"Person","name":"はるか"},"datePublished":"2026-11-19T11:00:00.000+09:00"}]}
        </script></head>
        <body><article><div id="note-body" class="note-common-styles__textnote-body">
        <p>京都の朝は、少し静かでした。<br/>喫茶店の窓から光が入ってきます。</p>
        <p>今日は本を読もうと思います。</p>
        </div></article></body></html>
        """
        let article = ArticleExtractor.extract(html: html, url: URL(string: "https://note.com/a/n/n1")!)
        XCTAssertEqual(article.title, "京都で、ひとり旅")
        XCTAssertEqual(article.author, "はるか")
        XCTAssertTrue(article.body.contains("喫茶店"))
        XCTAssertTrue(article.body.contains("\n"))
    }

    func testSentenceSplitter() {
        let sentences = SentenceSplitter.sentences(from: "京都の朝は、少し静かでした。喫茶店の窓から光が入ってきます。今日は本を読もうと思います。")
        XCTAssertEqual(sentences.count, 3)
        XCTAssertFalse(sentences[0].reading.isEmpty)
        XCTAssertEqual(sentences[0].index, 0)
    }

    func testSampleContent() {
        let articles = SampleContent.makeArticles()
        XCTAssertEqual(articles.count, 6)
        for article in articles {
            XCTAssertFalse(article.sentences.isEmpty)
            XCTAssertFalse(article.titleMeaning.isEmpty)
            XCTAssertTrue(article.sentences.allSatisfy { !$0.meaning.isEmpty })
            XCTAssertFalse(article.uniqueCharacters.isEmpty)
        }
    }

    func testJSONStoreRoundTrip() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("qn-test-\(UUID().uuidString).json")
        let article = SampleContent.makeArticles()[0]
        let data = AppDataSet(articles: [article], knownCharacters: ["京": KnownCharacter(character: "京")])
        try JSONStore.save(data, to: url)
        let loaded = JSONStore.load(from: url)
        XCTAssertEqual(loaded.articles.first?.title, article.title)
        XCTAssertEqual(loaded.knownCharacters["京"]?.character, "京")
        try? FileManager.default.removeItem(at: url)
    }
}

final class QuickHeadlineCompatibilityTests: XCTestCase {
    func testEnglishSentenceSplitting() {
        let body = """
        The Guardian's travel desk picks the best coastal walks for autumn. \
        Each route is short enough for an afternoon, with a pub at the end. \
        Bring sturdy shoes and check the tide before you set off.
        """
        let sentences = SentenceSplitter.sentences(from: body, language: .english)
        XCTAssertGreaterThanOrEqual(sentences.count, 2)
        XCTAssertTrue(sentences.allSatisfy { $0.reading.isEmpty })
        XCTAssertTrue(sentences.allSatisfy { !$0.tokens.isEmpty })
        XCTAssertEqual(sentences.first?.index, 0)
    }

    func testJapaneseSentenceSplittingStillWorks() {
        let sentences = SentenceSplitter.sentences(from: "京都の朝は、少し静かでした。喫茶店の窓から光が入ってきます。")
        XCTAssertEqual(sentences.count, 2)
        XCTAssertFalse(sentences[0].reading.isEmpty)
    }

    func testLegacyDatasetDecodesWithDefaults() throws {
        let article = SampleContent.makeArticles()[0]
        let source = Source(kind: .hashtag, url: "https://note.com/hashtag/旅行", title: "旅行", category: "旅行")
        let dataset = AppDataSet(version: 1, articles: [article], sources: [source])
        let encoded = try JSONEncoder().encode(dataset)
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: encoded) as? [String: Any])

        // v1에는 language/glossary/영어 설정 키가 없다.
        var articles = try XCTUnwrap(object["articles"] as? [[String: Any]])
        articles[0].removeValue(forKey: "language")
        var sentences = try XCTUnwrap(articles[0]["sentences"] as? [[String: Any]])
        for index in sentences.indices { sentences[index].removeValue(forKey: "glossary") }
        articles[0]["sentences"] = sentences
        object["articles"] = articles
        var sources = try XCTUnwrap(object["sources"] as? [[String: Any]])
        sources[0].removeValue(forKey: "language")
        object["sources"] = sources

        let legacy = try JSONSerialization.data(withJSONObject: object)
        var decoded = try JSONDecoder().decode(AppDataSet.self, from: legacy)
        XCTAssertEqual(decoded.articles[0].language, .japanese)
        XCTAssertEqual(decoded.sources[0].language, .japanese)
        XCTAssertEqual(decoded.articles[0].sentences[0].glossary, [])
        if decoded.version < AppDataSet.currentVersion { decoded.version = AppDataSet.currentVersion }
        XCTAssertEqual(decoded.version, 2)
    }

    func testLegacySettingsDecodeWithDefaults() throws {
        let settings = AppSettings.default
        let encoded = try JSONEncoder().encode(settings)
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        for key in ["englishCategories", "selectedLanguage", "enabledLanguages",
                    "japaneseDisplay", "englishDisplay",
                    "ttsEngine", "edgeJapaneseVoice", "edgeEnglishVoice", "edgeRate", "englishVoiceIdentifier",
                    "floatingLanguageMode", "showInDock", "launchAtLogin", "openMainWindowAtLaunch"] {
            object.removeValue(forKey: key)
        }
        let legacy = try JSONSerialization.data(withJSONObject: object)
        let decoded = try JSONDecoder().decode(AppSettings.self, from: legacy)
        XCTAssertEqual(decoded.categories, settings.categories)
        XCTAssertEqual(decoded.englishCategories, ["Travel", "Life", "Culture", "News"])
        XCTAssertEqual(decoded.selectedLanguage, .japanese)
        XCTAssertEqual(decoded.japaneseDisplay, .recommendedJapanese)
        XCTAssertEqual(decoded.englishDisplay, .recommendedEnglish)
        XCTAssertEqual(decoded.ttsEngine, .automatic)
        XCTAssertEqual(decoded.floatingLanguageMode, .rotation)
        XCTAssertFalse(decoded.showInDock)
        XCTAssertFalse(decoded.launchAtLogin)
        XCTAssertFalse(decoded.openMainWindowAtLaunch)
    }

    func testLegacyExposureWithoutLanguageDecodes() throws {
        let legacy = Data(#"""
        {"id":"A7B3C8D1-2E4F-4A6B-8C0D-1E2F3A4B5C6D","articleID":"B7B3C8D1-2E4F-4A6B-8C0D-1E2F3A4B5C6D","shownAt":0,"clicked":false,"surface":"floating"}
        """#.utf8)
        let event = try JSONDecoder().decode(ExposureEvent.self, from: legacy)
        XCTAssertNil(event.language)
        XCTAssertEqual(event.surface, .floating)
    }

    func testArticleCoverageIsJapaneseOnly() {
        let english = Article(
            noteKey: "en-1",
            title: "A walk by the sea",
            titleReading: "",
            titleMeaning: "바닷가 산책",
            author: "Guardian",
            url: "https://www.theguardian.com/travel/2026/nov/20/a-walk-by-the-sea",
            publishedAt: Date(),
            sentences: [Sentence(index: 0, text: "A walk by the sea is good for you.", reading: "", meaning: "바닷가 산책은 몸에 좋다.")],
            category: "Travel",
            language: .english
        )
        XCTAssertTrue(english.uniqueCharacters.isEmpty)
        XCTAssertEqual(english.readingMinutes, 1)
    }
}

import XCTest
#if canImport(Translation)
import Translation
#endif
@testable import QuickHeadlineCore

final class TranslationSetupTests: XCTestCase {
    func testTranslationSourceCodesUseAppleLocaleIdentifiers() {
        XCTAssertEqual(ContentLanguage.japanese.localeIdentifier, "ja-JP")
        XCTAssertEqual(ContentLanguage.japanese.translationSourceCode, "ja-JP")
        XCTAssertEqual(ContentLanguage.english.localeIdentifier, "en-US")
        XCTAssertEqual(ContentLanguage.english.translationSourceCode, "en-US")
        XCTAssertEqual(TranslationService.targetLocaleIdentifier, "ko-KR")
    }

    #if canImport(Translation)
    func testPackStateMapsAvailabilityStatus() {
        XCTAssertEqual(TranslationPackState(.installed), .installed)
        XCTAssertEqual(TranslationPackState(.supported), .needsDownload)
        XCTAssertEqual(TranslationPackState(.unsupported), .unsupported)
    }
    #endif

    func testTranslationFailureEquality() {
        XCTAssertEqual(TranslationFailure.missingPack(.needsDownload), .missingPack(.needsDownload))
        XCTAssertNotEqual(TranslationFailure.missingPack(.needsDownload), .missingPack(.unsupported))
        XCTAssertNotEqual(TranslationFailure.session("a"), TranslationFailure.session("b"))
    }

    func testRequiredPacksFollowPerLanguageRouting() throws {
        let apple = try XCTUnwrap(TranslationProvider.defaults().first(where: { $0.type == .appleFM }))
        var ollama = try XCTUnwrap(TranslationProvider.defaults().first(where: { $0.type == .ollama }))
        ollama.enabled = true
        var settings = TranslationProviderSettings(providers: [apple, ollama], activeID: apple.id)
        let all = ContentLanguage.allCases

        // 기본 라우팅은 두 언어 모두 Apple이라 언어팩이 둘 다 필요하다.
        XCTAssertEqual(settings.appleRoutedLanguages(in: all), [.japanese, .english])

        // 영어만 원격으로 바꾸면 일본어 팩만 필요하다.
        settings.setProvider(ollama.id, for: .english)
        XCTAssertEqual(settings.appleRoutedLanguages(in: all), [.japanese])

        // 일본어까지 원격으로 바꾸면 필수 팩이 없다.
        settings.setProvider(ollama.id, for: .japanese)
        XCTAssertTrue(settings.appleRoutedLanguages(in: all).isEmpty)

        // 프로바이더가 하나도 없으면 필수 팩도 없다.
        for index in settings.providers.indices {
            settings.providers[index].enabled = false
        }
        XCTAssertTrue(settings.appleRoutedLanguages(in: all).isEmpty)
    }
}

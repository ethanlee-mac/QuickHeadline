import XCTest
@testable import QuickHeadlineCore

final class EdgeTTSTests: XCTestCase {
    func testRateMapping() {
        XCTAssertEqual(EdgeTTS.ratePercent(0.8), -20)
        XCTAssertEqual(EdgeTTS.ratePercent(1.0), 0)
        XCTAssertEqual(EdgeTTS.ratePercent(1.2), 20)
        // 5% 단위로 반올림하고 ±50%를 넘지 않는다.
        XCTAssertEqual(EdgeTTS.ratePercent(1.13), 15)
        XCTAssertEqual(EdgeTTS.ratePercent(0.2), -50)
        XCTAssertEqual(EdgeTTS.ratePercent(2.0), 50)
    }

    func testRateArgumentAlwaysCarriesSign() {
        XCTAssertEqual(EdgeTTS.rateArgument(-20), "-20%")
        XCTAssertEqual(EdgeTTS.rateArgument(0), "+0%")
        XCTAssertEqual(EdgeTTS.rateArgument(20), "+20%")
    }

    func testArgumentsUseEqualsForNegativeRate() {
        let args = EdgeTTS.arguments(
            text: "hello",
            voice: "en-US-AriaNeural",
            ratePercent: -20,
            outputPath: "/tmp/a.mp3"
        )
        XCTAssertTrue(args.contains("--rate=-20%"))
        XCTAssertFalse(args.contains("--rate"))
        XCTAssertTrue(args.contains("--no-progress"))
        XCTAssertEqual(args.first, "--voice")
        XCTAssertTrue(args.contains("/tmp/a.mp3"))
    }

    func testTimeoutErrorHasCode() {
        XCTAssertEqual(EdgeTTSError.timeout.code, "E-MACOS-AUDIO-0105")
        XCTAssertEqual(EdgeTTSError.timeout.errorDescription, "Edge TTS 응답이 없어요.")
    }

    func testCacheKeyIsStableAndScoped() {
        let a = EdgeTTS.cacheKey(text: "こんにちは", voice: "ja-JP-NanamiNeural", ratePercent: 0)
        let b = EdgeTTS.cacheKey(text: "こんにちは", voice: "ja-JP-NanamiNeural", ratePercent: 0)
        let c = EdgeTTS.cacheKey(text: "こんにちは", voice: "ja-JP-NanamiNeural", ratePercent: 20)
        let d = EdgeTTS.cacheKey(text: "こんにちは", voice: "ja-JP-KeitaNeural", ratePercent: 0)
        XCTAssertEqual(a, b)
        XCTAssertNotEqual(a, c)
        XCTAssertNotEqual(a, d)
        XCTAssertEqual(a.count, 64)
    }

    func testVoiceCatalogCoversBothLanguages() {
        XCTAssertFalse(EdgeTTS.voices(for: .japanese).isEmpty)
        XCTAssertFalse(EdgeTTS.voices(for: .english).isEmpty)
        XCTAssertTrue(EdgeTTS.voices(for: .japanese).allSatisfy { $0.language.hasPrefix("ja") })
        XCTAssertTrue(EdgeTTS.voices(for: .english).allSatisfy { $0.language.hasPrefix("en") })
        XCTAssertEqual(EdgeTTS.defaultVoice(for: .japanese), "ja-JP-NanamiNeural")
        XCTAssertEqual(EdgeTTS.defaultVoice(for: .english), "en-US-AriaNeural")
    }

    func testCommandLineToolsShimDetection() {
        // `xcode-select -p`가 실패하면 /usr/bin/python3는 설치 창을 띄우는 shim이다.
        XCTAssertTrue(EdgeTTS.isCommandLineToolsShim("/usr/bin/python3", developerDirectory: nil))
        XCTAssertTrue(EdgeTTS.isCommandLineToolsShim("/usr/bin/python3", developerDirectory: ""))
        // 활성 개발자 도구 경로가 있으면 시스템 python을 써도 된다.
        XCTAssertFalse(EdgeTTS.isCommandLineToolsShim("/usr/bin/python3", developerDirectory: "/"))
        // Homebrew 등 시스템 밖 python은 shim이 아니다.
        XCTAssertFalse(EdgeTTS.isCommandLineToolsShim("/opt/homebrew/bin/python3", developerDirectory: nil))
        XCTAssertFalse(EdgeTTS.isCommandLineToolsShim("/usr/local/bin/python3", developerDirectory: nil))
    }

    func testShebangInterpreterParsing() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let shim = dir.appendingPathComponent("shim.py")
        try "#!/usr/bin/python3\nprint(1)\n".write(to: shim, atomically: true, encoding: .utf8)
        XCTAssertEqual(EdgeTTS.shebangInterpreter(of: shim), "/usr/bin/python3")

        let withArg = dir.appendingPathComponent("arg.py")
        try "#!/usr/bin/python3 -u\nprint(1)\n".write(to: withArg, atomically: true, encoding: .utf8)
        XCTAssertEqual(EdgeTTS.shebangInterpreter(of: withArg), "/usr/bin/python3")

        let env = dir.appendingPathComponent("env.py")
        try "#!/usr/bin/env python3\nprint(1)\n".write(to: env, atomically: true, encoding: .utf8)
        XCTAssertNil(EdgeTTS.shebangInterpreter(of: env))
    }

    func testPythonPathSkipsShimInterpreterAndUsesSibling() throws {
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: dir) }

        let binary = dir.appendingPathComponent("edge-tts")
        try "#!/usr/bin/python3\nprint(1)\n".write(to: binary, atomically: true, encoding: .utf8)
        try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: binary.path)

        // CLT가 없으면 shim shebang을 쓰지 않고, 형제 python도 없으니 nil.
        XCTAssertNil(EdgeTTS.pythonPath(binary: binary, developerDirectory: nil))

        // 형제 python3가 있으면 그쪽을 쓴다.
        let sibling = dir.appendingPathComponent("python3")
        try "#!/bin/sh\n".write(to: sibling, atomically: true, encoding: .utf8)
        try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: sibling.path)
        XCTAssertEqual(
            EdgeTTS.pythonPath(binary: binary, developerDirectory: nil)?.standardizedFileURL,
            sibling.standardizedFileURL
        )

        // 활성 개발자 도구가 있으면 shim 경로를 실제 인터프리터로 인정한다.
        let resolved = try XCTUnwrap(
            EdgeTTS.pythonPath(binary: binary, developerDirectory: "/")
        )
        XCTAssertEqual(resolved.path, "/usr/bin/python3")
    }
}

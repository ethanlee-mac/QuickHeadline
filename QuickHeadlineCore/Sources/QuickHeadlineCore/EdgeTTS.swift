import Foundation
import CryptoKit
import Darwin

/// Microsoft Edge 신경망 음성(edge-tts CLI) 지원.
/// QuickTalk의 구현을 참고하되, QuickHeadline은 문장 단위 MP3를 캐시한다.
public enum EdgeTTS {
    public static let japaneseVoice = "ja-JP-NanamiNeural"
    public static let englishVoice = "en-US-AriaNeural"

    public struct Voice: Identifiable, Hashable, Sendable {
        public let id: String
        public let name: String
        public let language: String
        public let korean: String

        public init(id: String, name: String, language: String, korean: String) {
            self.id = id
            self.name = name
            self.language = language
            self.korean = korean
        }

        public var displayName: String { "\(name) · \(korean)" }
    }

    public static let voices: [Voice] = [
        Voice(id: "ja-JP-NanamiNeural", name: "Nanami", language: "ja-JP", korean: "일본어 여성"),
        Voice(id: "ja-JP-KeitaNeural", name: "Keita", language: "ja-JP", korean: "일본어 남성"),
        Voice(id: "en-US-AriaNeural", name: "Aria", language: "en-US", korean: "영어 여성"),
        Voice(id: "en-US-GuyNeural", name: "Guy", language: "en-US", korean: "영어 남성"),
        Voice(id: "en-GB-SoniaNeural", name: "Sonia", language: "en-GB", korean: "영국 영어 여성")
    ]

    public static func voices(for language: ContentLanguage) -> [Voice] {
        let prefix = language == .japanese ? "ja" : "en"
        return voices.filter { $0.language.lowercased().hasPrefix(prefix) }
    }

    public static func defaultVoice(for language: ContentLanguage) -> String {
        language == .japanese ? japaneseVoice : englishVoice
    }

    /// Finder에서 띄운 앱은 PATH가 최소라 절대 경로로 찾는다.
    public static func binaryPath() -> URL? {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let candidates = [
            "\(home)/.venvs/edge-tts/bin/edge-tts",
            "\(home)/.local/bin/edge-tts",
            "/opt/homebrew/bin/edge-tts",
            "/usr/local/bin/edge-tts",
            "/usr/bin/edge-tts"
        ]
        guard let hit = candidates.first(where: { FileManager.default.isExecutableFile(atPath: $0) }) else {
            return nil
        }
        return URL(fileURLWithPath: hit)
    }

    /// 활성 Xcode Command Line Tools 경로. `xcode-select -p`가 실패하면 nil.
    /// SwiftUI 본문에서 자주 불리므로 프로세스는 한 번만 실행한다.
    public static let developerToolsDirectory: String? = {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/xcode-select")
        process.arguments = ["-p"]
        let output = Pipe()
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
        } catch {
            return nil
        }
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { return nil }
        let path = String(data: data, encoding: .utf8)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return path.isEmpty ? nil : path
    }()

    /// `/usr/bin/python3`는 Command Line Tools가 없을 때 실행하면
    /// 개발자 도구 설치 창을 띄우는 shim이다. 이런 인터프리터는 쓰지 않는다.
    public static func isCommandLineToolsShim(
        _ path: String,
        developerDirectory: String? = EdgeTTS.developerToolsDirectory
    ) -> Bool {
        let resolved = URL(fileURLWithPath: path)
            .standardized
            .resolvingSymlinksInPath()
            .path
        guard resolved.hasPrefix("/usr/bin/python") else { return false }
        if let directory = developerDirectory, !directory.isEmpty,
           FileManager.default.fileExists(atPath: directory) {
            return false
        }
        return true
    }

    /// 스크립트 첫 줄 shebang의 절대 인터프리터 경로. `#!/usr/bin/env`면 nil.
    public static func shebangInterpreter(of url: URL) -> String? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        guard let data = try? handle.read(upToCount: 256),
              let firstLine = String(data: data, encoding: .utf8)?
                .split(separator: "\n", maxSplits: 1).first,
              firstLine.hasPrefix("#!") else {
            return nil
        }
        let command = firstLine.dropFirst(2).trimmingCharacters(in: .whitespaces)
        let parts = command.split(separator: " ").map(String.init)
        guard let first = parts.first else { return nil }
        if first == "/usr/bin/env" || URL(fileURLWithPath: first).lastPathComponent == "env" {
            return nil
        }
        return first.hasPrefix("/") ? first : nil
    }

    /// 실행하면 개발자 도구 설치 창이 뜨는 shim 인터프리터를 쓰는지.
    public static func usesShimInterpreter(_ binary: URL) -> Bool {
        if let interpreter = shebangInterpreter(of: binary) {
            return isCommandLineToolsShim(interpreter)
        }
        return false
    }

    public static var isInstalled: Bool {
        guard let binary = binaryPath() else { return false }
        // shebang이 shim을 직접 가리키면 CLI 실행 자체가 설치 창을 띄운다.
        if let interpreter = shebangInterpreter(of: binary) {
            return !isCommandLineToolsShim(interpreter)
                && FileManager.default.isExecutableFile(atPath: interpreter)
        }
        // `#!/usr/bin/env python3`처럼 PATH를 타면 shim이 아닌 인터프리터를
        // 찾을 수 있을 때만(같은 모듈이 설치된 pythonPath) 실행한다.
        return pythonPath() != nil
    }

    /// 번들에 포함한 단어 타이밍 헬퍼. 없으면 문장 단위 하이라이트만 쓴다.
    public static func helperPath() -> URL? {
        Bundle.module.url(forResource: "edge_tts_helper", withExtension: "py")
    }

    /// edge-tts CLI의 shebang에서 같은 모듈이 설치된 인터프리터를 찾는다.
    /// shebang이 `/usr/bin/env`면 PATH 해석이 필요하므로 건너뛰고 형제 경로를 본다.
    /// Command Line Tools shim(`/usr/bin/python3`)은 건너뛴다.
    public static func pythonPath() -> URL? {
        pythonPath(
            binary: binaryPath(),
            developerDirectory: developerToolsDirectory
        )
    }

    /// 테스트에서 shim 판정을 주입하기 위한 오버로드.
    public static func pythonPath(
        binary: URL?,
        developerDirectory: String?
    ) -> URL? {
        if let binary,
           let interpreter = shebangInterpreter(of: binary),
           FileManager.default.isExecutableFile(atPath: interpreter),
           !isCommandLineToolsShim(interpreter, developerDirectory: developerDirectory) {
            return URL(fileURLWithPath: interpreter)
        }
        guard let directory = binary?.deletingLastPathComponent() else { return nil }
        for name in ["python3", "python"] {
            let candidate = directory.appendingPathComponent(name)
            if FileManager.default.isExecutableFile(atPath: candidate.path),
               !isCommandLineToolsShim(candidate.path, developerDirectory: developerDirectory) {
                return candidate
            }
        }
        return nil
    }

    /// 0.8 / 1.0 / 1.2 배속 → -20% / 0% / +20%.
    public static func ratePercent(_ rate: Double) -> Int {
        let percent = (rate - 1.0) * 100
        let clamped = min(max(percent, -50), 50)
        return Int((clamped / 5).rounded()) * 5
    }

    public static func rateArgument(_ percent: Int) -> String {
        "\(percent >= 0 ? "+" : "")\(percent)%"
    }

    public static func arguments(text: String, voice: String, ratePercent: Int, outputPath: String) -> [String] {
        ["--voice", voice,
         "--text", text,
         "--rate=\(rateArgument(ratePercent))",
         "--no-progress",
         "--write-media", outputPath]
    }

    public static func cacheKey(text: String, voice: String, ratePercent: Int) -> String {
        let raw = "\(voice)|\(ratePercent)|\(text)"
        let digest = SHA256.hash(data: Data(raw.utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }
}

public enum EdgeTTSError: Error, LocalizedError, Sendable {
    case notInstalled
    case emptyText
    case processFailed(String)
    case cacheFailed(String)
    case timeout

    public var errorDescription: String? {
        switch self {
        case .notInstalled: return "edge-tts가 설치되어 있지 않아요."
        case .emptyText: return "읽을 문장이 비어 있어요."
        case .processFailed(let message): return "Edge TTS 합성에 실패했어요. \(message)"
        case .cacheFailed(let message): return "음성 캐시를 저장하지 못했어요. \(message)"
        case .timeout: return "Edge TTS 응답이 없어요."
        }
    }

    public var code: String {
        switch self {
        case .notInstalled: return "E-MACOS-AUDIO-0101"
        case .emptyText: return "E-MACOS-AUDIO-0102"
        case .processFailed: return "E-MACOS-AUDIO-0103"
        case .cacheFailed: return "E-MACOS-AUDIO-0104"
        case .timeout: return "E-MACOS-AUDIO-0105"
        }
    }
}

/// 합성 프로세스의 종료·타임아웃이 동시에 도착해도 한 번만 결과를 확정한다.
private final class ProcessOnce: @unchecked Sendable {
    private let lock = NSLock()
    private var claimed = false

    func claim() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        if claimed { return false }
        claimed = true
        return true
    }
}

public struct EdgeTTSCacheInfo: Sendable, Equatable {
    public let fileCount: Int
    public let bytes: Int64

    public init(fileCount: Int, bytes: Int64) {
        self.fileCount = fileCount
        self.bytes = bytes
    }

    public var megabytes: Double { Double(bytes) / 1_048_576 }
    public var isEmpty: Bool { fileCount == 0 }
}

/// `Application Support/QuickHeadline/tts`의 MP3 캐시를 조회·정리한다.
public enum EdgeTTSCache {
    /// 200MB를 넘으면 오래된 파일부터 지운다.
    public static let maxBytes: Int64 = 200 * 1024 * 1024

    public static func directory() -> URL? {
        guard let base = try? QNPaths.appSupport() else { return nil }
        return base.appendingPathComponent("tts", isDirectory: true)
    }

    public static func info() -> EdgeTTSCacheInfo {
        guard let dir = directory(),
              let files = try? FileManager.default.contentsOfDirectory(
                at: dir,
                includingPropertiesForKeys: [.fileSizeKey, .contentModificationDateKey],
                options: [.skipsHiddenFiles]
              ) else {
            return EdgeTTSCacheInfo(fileCount: 0, bytes: 0)
        }
        var count = 0
        var bytes: Int64 = 0
        for file in files where file.pathExtension.lowercased() == "mp3" {
            count += 1
            bytes += Int64((try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
        }
        return EdgeTTSCacheInfo(fileCount: count, bytes: bytes)
    }

    @discardableResult
    public static func clear() -> Bool {
        guard let dir = directory() else { return false }
        let fm = FileManager.default
        guard let files = try? fm.contentsOfDirectory(
            at: dir,
            includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles]
        ) else { return false }
        var ok = true
        for file in files where ["mp3", "json"].contains(file.pathExtension.lowercased()) {
            do { try fm.removeItem(at: file) } catch { ok = false }
        }
        return ok
    }

    public static func pruneIfNeeded(maxBytes: Int64 = maxBytes) {
        guard let dir = directory(),
              let files = try? FileManager.default.contentsOfDirectory(
                at: dir,
                includingPropertiesForKeys: [.fileSizeKey, .contentModificationDateKey],
                options: [.skipsHiddenFiles]
              ) else { return }
        let entries = files.compactMap { file -> (url: URL, size: Int64, date: Date)? in
            guard file.pathExtension.lowercased() == "mp3" else { return nil }
            let values = try? file.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey])
            return (file, Int64(values?.fileSize ?? 0), values?.contentModificationDate ?? .distantPast)
        }
        var total = entries.reduce(Int64(0)) { $0 + $1.size }
        guard total > maxBytes else { return }
        for entry in entries.sorted(by: { $0.date < $1.date }) {
            guard total > maxBytes else { break }
            if (try? FileManager.default.removeItem(at: entry.url)) != nil {
                total -= entry.size
                let timing = entry.url.deletingPathExtension().appendingPathExtension("json")
                try? FileManager.default.removeItem(at: timing)
            }
        }
    }
}

/// 문장 MP3를 `Application Support/QuickHeadline/tts`에 캐시한다.
/// 같은 목소리·배속·문장은 다시 합성하지 않는다.
public actor EdgeTTSClient {
    public static let shared = EdgeTTSClient()

    private let fileManager = FileManager.default
    private var inFlight: [String: Task<URL, Error>] = [:]

    public init() {}

    public func cacheDirectory() throws -> URL {
        let dir = try QNPaths.appSupport().appendingPathComponent("tts", isDirectory: true)
        try fileManager.createDirectory(
            at: dir,
            withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700]
        )
        return dir
    }

    public nonisolated func cachedURL(text: String, voice: String, ratePercent: Int) -> URL? {
        guard let dir = try? QNPaths.appSupport().appendingPathComponent("tts", isDirectory: true) else {
            return nil
        }
        let key = EdgeTTS.cacheKey(text: text, voice: voice, ratePercent: ratePercent)
        let url = dir.appendingPathComponent(key).appendingPathExtension("mp3")
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    /// 같은 캐시 키의 단어 타이밍 사이드카. 구버전 캐시에는 없을 수 있다.
    public nonisolated func cues(text: String, voice: String, ratePercent: Int) -> [SpeechCue] {
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty,
              let dir = try? QNPaths.appSupport().appendingPathComponent("tts", isDirectory: true) else {
            return []
        }
        let key = EdgeTTS.cacheKey(text: clean, voice: voice, ratePercent: ratePercent)
        let url = dir.appendingPathComponent(key).appendingPathExtension("json")
        guard let data = try? Data(contentsOf: url),
              let timing = try? JSONDecoder().decode(SpeechTiming.self, from: data) else {
            return []
        }
        return timing.cues
    }

    @discardableResult
    public func synthesize(text: String, voice: String, ratePercent: Int) async throws -> URL {
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { throw EdgeTTSError.emptyText }
        let dir = try cacheDirectory()
        let key = EdgeTTS.cacheKey(text: clean, voice: voice, ratePercent: ratePercent)
        let target = dir.appendingPathComponent(key).appendingPathExtension("mp3")
        if fileManager.fileExists(atPath: target.path) { return target }

        if let running = inFlight[key] { return try await running.value }

        let task = Task<URL, Error> {
            try await Self.run(text: clean, voice: voice, ratePercent: ratePercent, target: target)
        }
        inFlight[key] = task
        defer { inFlight[key] = nil }
        do {
            return try await task.value
        } catch {
            try? fileManager.removeItem(at: target)
            throw error
        }
    }

    public func prefetch(texts: [String], voice: String, ratePercent: Int, limit: Int = 8) async {
        guard EdgeTTS.isInstalled else { return }
        for text in texts.prefix(max(0, limit)) {
            if Task.isCancelled { return }
            _ = try? await synthesize(text: text, voice: voice, ratePercent: ratePercent)
        }
        if Task.isCancelled { return }
        EdgeTTSCache.pruneIfNeeded()
    }

    private nonisolated static func run(
        text: String,
        voice: String,
        ratePercent: Int,
        target: URL
    ) async throws -> URL {
        let directory = target.deletingLastPathComponent()
        let token = UUID().uuidString
        let temporary = directory.appendingPathComponent(token).appendingPathExtension("mp3")
        let temporaryTiming = directory.appendingPathComponent(token).appendingPathExtension("json")
        let targetTiming = target.deletingPathExtension().appendingPathExtension("json")

        let usedHelper = await synthesizeWithHelper(
            text: text,
            voice: voice,
            ratePercent: ratePercent,
            media: temporary,
            timing: temporaryTiming
        )
        if !usedHelper {
            try? FileManager.default.removeItem(at: temporaryTiming)
            if let error = await synthesizeWithCLI(
                text: text,
                voice: voice,
                ratePercent: ratePercent,
                output: temporary
            ) {
                try? FileManager.default.removeItem(at: temporary)
                throw error
            }
        }

        let size = (try? FileManager.default.attributesOfItem(atPath: temporary.path)[.size] as? Int) ?? 0
        guard size > 0 else {
            try? FileManager.default.removeItem(at: temporary)
            try? FileManager.default.removeItem(at: temporaryTiming)
            throw EdgeTTSError.processFailed("빈 파일")
        }
        do {
            if FileManager.default.fileExists(atPath: target.path) {
                try FileManager.default.removeItem(at: target)
            }
            try FileManager.default.moveItem(at: temporary, to: target)
            if FileManager.default.fileExists(atPath: temporaryTiming.path) {
                if FileManager.default.fileExists(atPath: targetTiming.path) {
                    try FileManager.default.removeItem(at: targetTiming)
                }
                try FileManager.default.moveItem(at: temporaryTiming, to: targetTiming)
            }
            return target
        } catch {
            try? FileManager.default.removeItem(at: temporary)
            try? FileManager.default.removeItem(at: temporaryTiming)
            throw EdgeTTSError.cacheFailed(error.localizedDescription)
        }
    }

    /// 번들 파이썬 헬퍼로 미디어와 단어 타이밍을 함께 만든다.
    /// 헬퍼·인터프리터가 없거나 실패하면 CLI로 넘어가 문장 단위로 읽는다.
    private nonisolated static func synthesizeWithHelper(
        text: String,
        voice: String,
        ratePercent: Int,
        media: URL,
        timing: URL
    ) async -> Bool {
        guard let helper = EdgeTTS.helperPath(), let python = EdgeTTS.pythonPath() else {
            return false
        }
        let arguments = [
            helper.path,
            "--text", text,
            "--voice", voice,
            "--rate", EdgeTTS.rateArgument(ratePercent),
            "--media", media.path,
            "--timing", timing.path
        ]
        guard case .success = await execute(python, arguments: arguments) else { return false }
        return FileManager.default.fileExists(atPath: media.path)
    }

    private nonisolated static func synthesizeWithCLI(
        text: String,
        voice: String,
        ratePercent: Int,
        output: URL
    ) async -> EdgeTTSError? {
        guard EdgeTTS.isInstalled, let binary = EdgeTTS.binaryPath() else { return .notInstalled }
        let result = await execute(
            binary,
            arguments: EdgeTTS.arguments(
                text: text,
                voice: voice,
                ratePercent: ratePercent,
                outputPath: output.path
            )
        )
        if case .failure(let error) = result { return error }
        return nil
    }

    private nonisolated static func execute(
        _ executable: URL,
        arguments: [String]
    ) async -> Result<Void, EdgeTTSError> {
        await withCheckedContinuation { (continuation: CheckedContinuation<Result<Void, EdgeTTSError>, Never>) in
            let process = Process()
            process.executableURL = executable
            process.arguments = arguments
            let errorPipe = Pipe()
            process.standardError = errorPipe
            process.standardOutput = FileHandle.nullDevice
            let once = ProcessOnce()
            let finish: (Result<Void, EdgeTTSError>) -> Void = { outcome in
                guard once.claim() else { return }
                continuation.resume(returning: outcome)
            }
            process.terminationHandler = { finished in
                let data = errorPipe.fileHandleForReading.readDataToEndOfFile()
                if finished.terminationStatus == 0 {
                    finish(.success(()))
                } else {
                    let raw = String(data: data, encoding: .utf8)?
                        .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                    let message = raw.isEmpty ? "exit \(finished.terminationStatus)" : String(raw.prefix(200))
                    finish(.failure(.processFailed(message)))
                }
            }
            do {
                try process.run()
            } catch {
                finish(.failure(.processFailed(error.localizedDescription)))
                return
            }
            // Edge 서비스가 응답하지 않으면 웹소켓이 열린 채로 영원히 기다릴 수 있다.
            // 15초 뒤 프로세스를 끝내고 실패로 확정해 다음 재생이 막히지 않게 한다.
            DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 15) {
                guard process.isRunning else { return }
                process.terminate()
                DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 1) {
                    if process.isRunning {
                        kill(process.processIdentifier, SIGKILL)
                    }
                }
                finish(.failure(.timeout))
            }
        }
    }
}

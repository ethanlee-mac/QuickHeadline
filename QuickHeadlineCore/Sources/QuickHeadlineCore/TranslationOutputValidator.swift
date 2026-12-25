import Foundation

/// 번역 결과가 실제로 대상 언어(한국어)로 번역됐는지 검사한다.
/// 모델이 일본어 원문을 그대로 다듬어 돌려준 응답을 캐시에 저장하지 않도록 막는다.
public enum TranslationOutputValidator {
    /// 번역문 개수가 원문과 같은지 확인하고, 각 번역문이 한국어인지 검사한다.
    public static func validate(
        _ values: [String],
        sources: [String],
        language: ContentLanguage
    ) throws -> [String] {
        guard values.count == sources.count else {
            throw TranslationProviderError.countMismatch
        }
        for value in values where !isAcceptable(value, language: language) {
            throw TranslationProviderError.invalidTranslationLanguage
        }
        return values
    }

    /// 비어 있지 않고, 가나가 남은 한국어 아닌 문장(일본어 리라이트)을 거른다.
    /// 한국어가 섞여 있으면 고유명사 병기(예: `아리스(ありす)`)로 보고 허용한다.
    public static func isAcceptable(_ value: String, language: ContentLanguage) -> Bool {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        if containsHangul(trimmed) { return true }
        if containsKana(trimmed) { return false }
        // 일본어 원문을 한자만 남긴 채 돌려준 경우도 번역이 아니다.
        if language == .japanese, containsHan(trimmed) { return false }
        return true
    }

    public static func containsHangul(_ text: String) -> Bool {
        text.unicodeScalars.contains { scalar in
            (0xAC00...0xD7A3).contains(scalar.value)
                || (0x1100...0x11FF).contains(scalar.value)
                || (0x3130...0x318F).contains(scalar.value)
        }
    }

    public static func containsKana(_ text: String) -> Bool {
        text.unicodeScalars.contains { scalar in
            (0x3040...0x309F).contains(scalar.value)
                || (0x30A0...0x30FF).contains(scalar.value)
                || (0x31F0...0x31FF).contains(scalar.value)
                || (0xFF66...0xFF9D).contains(scalar.value)
        }
    }

    public static func containsHan(_ text: String) -> Bool {
        text.unicodeScalars.contains { scalar in
            (0x4E00...0x9FFF).contains(scalar.value)
                || (0x3400...0x4DBF).contains(scalar.value)
        }
    }
}

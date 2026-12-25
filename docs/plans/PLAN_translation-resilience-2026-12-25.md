# PLAN — 번역 고착·재번역 잠금 패치 + 번역 파이프라인 리팩토링 (2026-12-25)

① 변경 1줄: 본문 번역 요청이 끝나지 않을 때 "다시 번역" 버튼이 영구 잠기는 문제와 일본어 원문이 번역문으로 저장되는 문제를 패치하고, 비대해진 번역 경로를 정리한다.

② 영향 3줄:
- 참조 지점: `App/AppModel.swift`(`translateTexts`, `translateArticleOnDemand`, `performArticleTranslation`, `retranslateArticle`, `startBodyTranslation`), `App/Views/ReaderView.swift`(`retranslateDisabled`/`retranslateHelp`), `QuickHeadlineCore/Sources/QuickHeadlineCore/TranslationProviderClient.swift`(요청·타임아웃·파싱), `TranslationUsage.swift`
- 규칙·수치 정본: `AGENTS.local.md` §4 note.com 공개 HTML/RSS만·1.5초 간격·캐시, `docs/DESIGN.md`, `rules/budgets.json` (macOS cold start ≤1.5s, memory ≤300MB)
- 예외 조항: 없음. 재번역은 진행 중 요청을 취소·대체하고, 번역문 언어 검증 실패는 실패로 기록(Apple 폴백은 기존 동작 유지)

③ [NEXT] 1개: `ReaderView.retranslateDisabled`에서 준비 중 조건을 제거하고, 진행 중 재번역은 취소 후 대체하도록 `AppModel` 번역 작업 수명주기를 정리.

## 작업 순서
1. 패치: (a) 다시 번역 버튼 잠금 제거·진행 중 요청 취소/대체 (b) body 요청 watchdog 타임아웃·상태 해제 보장 (c) 번역문 한국어 검증(가나 잔존 시 실패 처리)
2. 리팩토링: 번역 작업 상태(진행·취소·대기)를 한 곳에서 관리, 중복 보일러플레이트 축소, 실패/폴백 경로 정리
3. 검증: `swift build`, `swift test`, Debug 빌드, 관련 테스트 추가

## 결과 (2026-12-25)
- 패치 완료: (a) `retranslateDisabled`에서 준비 중 조건 제거 + 재번역 시 진행 중 작업 취소·대체 (b) `TranslationProviderClient` 90초 watchdog + `AppModel` 취소 시 상태/결과 저장 차단 (c) `TranslationOutputValidator`로 비한국어 응답 거부, `TranslationCache.lookup`·본문 필요 판정에서 기존 오염 캐시 무시
- 리팩토링 완료(1차): `KeyedTaskRegistry`·`TranslationOutputValidator`를 Core로 분리, 작업 수명주기 토큰 관리 일원화
- 검증: `swift test` 252개 0실패, Debug 빌드 성공


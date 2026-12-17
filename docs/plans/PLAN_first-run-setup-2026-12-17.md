# PLAN — 새 macOS 첫 실행 번역 언어팩 게이트·예외 처리·랜딩 (2026-12-17)

> 요청: 새 맥에서 설치 즉시 제대로 동작. 필요한 것(Apple Translation 일본어/영어→한국어 언어팩)을 처음 실행 때 받도록 유도하고, 준비 전에는 앱을 사용할 수 없게. 랜딩 페이지 필요. CLT `python3` 프롬프트 같은 예외 처리 부족.
> 정본: `QuickHeadlineCore/TranslationService.swift`, `App/AppModel.swift`, `App/Views/RootView.swift`, `App/Views/OnboardingView.swift`, `App/Views/SettingsScreen.swift`, `QuickHeadlineCore/EdgeTTS.swift`.
> 검증: 단위 테스트(`swift test --package-path QuickHeadlineCore`) + Parallels VM(macOS 27.2.1) 새 설치 재현.

## 0. 실측 원인 요약
- **번역 0건**: VM의 Apple Translation은 ja/en→ko 언어팩 미설치(`LanguageAvailability.status == .supported`). `TranslationService.isAvailable`은 `.installed`만 true로 처리하고, `translate`는 nil 반환 → `data.translations = 0`, 리더엔 원문만 표시. UI 안내는 설정 화면의 "번역 언어팩이 없어 뜻 준비 중" 한 줄뿐이고 다운로드 경로 없음.
- **`다시 번역` 무반응**: 버튼이 `isPreparingArticle || enabledProviders.isEmpty`일 때 비활성인데 사유를 표시하지 않음. Apple 프로바이더만 있을 때 팩 미설치 상태에서도 재번역은 조용히 nil.
- **`python3` CLT 프롬프트**: EdgeTTS `pythonPath()`가 `~/.venvs/edge-tts/bin` 등에서 `python3` 후보를 실행 파일 존재만으로 판단. `/usr/bin/python3`는 Xcode CLT 미설치 맥에서 CLT 설치 다이얼로그를 띄우는 shim. Edge TTS가 실제로 동작하지 않는 환경에서 shim을 실행하면 사용자에게 개발자 도구 설치 프롬프트가 뜸.
- **Gatekeeper**: ad-hoc 서명 + quarantine에서 macOS 27은 "우클릭 → 열기"가 없음. README·릴리스 노트 안내가 실제와 불일치.
- **랜딩 페이지 없음**: 저장소에 `site/`·GitHub Pages용 문서 없음. 요구사항·다운로드·언어팩 설치 절차를 안내할 곳이 README뿐.

## 1. 번역 언어팩 상태 모델링 (`QuickHeadlineCore`)
- [x] `TranslationPackState` 추가: `.installed` / `.needsDownload`(.supported) / `.unsupported`.
- [x] `LanguageAvailability().status(from:to:)`를 `ContentLanguage`별로 조회하는 `TranslationService.packState(for:)`/`refresh()` 공개. 캐시는 다운로드 후 무효화 가능하게.
- [x] `ContentLanguage.translationSourceCode`를 Apple API가 요구하는 로케일 ID(`ja-JP`/`en-US`)로 통일하고, 대상은 `ko-KR`로 명시. VM에서 `LanguageAvailability().status` 결과 probe로 확인.
- [x] `.installed`가 아닐 때 `translate`가 조용히 nil을 반환하지 않고 실패 사유(미설치/미지원/세션 오류)를 구분해 로그·UI에 전달.
- [x] 다운로드 후 세션 캐시·availability 캐시를 지우고 새 세션을 만들도록 `clearAvailability()` 제공.

## 2. 첫 실행 필수 준비 게이트 (앱 사용 차단)
- [x] `AppModel`에 `requiredTranslationPacks`·`translationSetupReady`·`isCheckingTranslationSetup` 게시 속성 추가.
  - 필요 팩: 현재 라우팅이 Apple Translation인 콘텐츠 언어(일본어/영어, 기본 둘 다). 원격 프로바이더로 배정된 언어는 제외하되, Apple 폴백이 필요한 경우 안내.
- [x] `RootView`: 온보딩 이후 `translationSetupReady == false`이면 리더/메인 대신 전용 `TranslationSetupGateView`만 표시. 준비 전에는 앱 기능 사용 불가(수집·번역·리더 진입 차단).
- [x] 온보딩 마지막 단계에서도 같은 게이트를 통과해야 완료 버튼 활성화.
- [x] 게이트 화면:
  - 필요한 언어별 상태(설치됨 / 다운로드 필요 / 지원 안 함) 표시.
  - "번역 언어팩 받기" 버튼 → `_Translation_SwiftUI`의 `View.translationTask(_:action:)`로 `TranslationSession`을 받아 `prepareTranslation()` 호출 → 시스템 다운로드 확인 시트 표시.
  - 완료 감지(씬 재등장·주기 재조회·`status` 재확인) 후 설치되면 자동으로 다음 단계/앱 진입.
  - 사용자가 취소하면 다시 시도 버튼과 함께 게이트 유지. `.unsupported`면 설정에서 원격 프로바이더를 쓰도록 안내.
  - "시스템 설정 > 일반 > 언어 및 지역 > 번역"에서 직접 받는 경로도 텍스트로 안내.
- [x] 설정 화면 언어 섹션: 현재 팩 상태 + "다운로드" 버튼 + 준비 안 됐을 때 게이트로 돌아가는 안내(기존 한 줄 문구 대체).

## 3. `다시 번역`·번역 실패 예외 처리
- [x] `다시 번역` 버튼이 비활성일 때 사유를 툴팁/팝오버에 표시(준비 중 / 프로바이더 없음 / 언어팩 필요).
- [x] `retranslateArticle`이 provider lookup 실패·준비 중·언어팩 미설치를 조용히 return하지 않고 `translationNotice`·로그로 알림. Apple 라우트면 팝오버에서 언어팩 다운로드로 바로 유도.
- [x] `preparingArticleIDs` 해제 경로 점검: task 취소·글 삭제·재번역 중 앱 전환에서도 잔류하지 않게(defer).
- [x] `isArticleTranslationFailed`·`retryBodyTranslation`이 팩 미설치 상태를 실패로 표시하고 재시도 버튼 대신 게이트/다운로드 안내를 연결.

## 4. Edge TTS / `python3` CLT 프롬프트 제거
- [x] `EdgeTTS` 감지: CLI(`edge-tts`)와 shebang 인터프리터가 **실제 동작**하는지 확인. `/usr/bin/python3`이 Xcode CLT shim(`xcode-select -p` 실패 등)이면 Edge TTS 미설치로 판정.
- [x] `pythonPath()`가 shim을 반환하지 않게 하고, 자동 TTS 엔진이 Apple TTS로 확실히 폴백하게.
- [x] 설정의 Edge TTS 항목에 미설치·미지원 안내(설치 명령은 선택 사항으로만 표기, 앱이 자동 실행하지 않음).
- [x] `EdgeTTSTests`에 shim 거부 테스트 추가.

## 5. 랜딩 페이지·문서
- [x] `site/index.html` 신규 랜딩(정적, 의존성 없음): 히어로·기능·스크린샷(VM 캡처 사용)·macOS 26+ Apple Silicon 요구사항·다운로드 버튼(GitHub Releases)·설치 절차.
  - 설치 절차: DMG 열기 → Applications로 복사 → 첫 실행 시 Gatekeeper "시스템 설정 > 개인정보 보호 및 보안 > 그래도 열기"(macOS 27 기준) → 앱 첫 실행 게이트에서 **Apple Translation 일본어·영어→한국어 언어팩 다운로드** → 시작.
  - 언어팩을 건너뛰면 앱을 쓸 수 없다는 점과 수동 설치 경로(시스템 설정 > 언어 및 지역 > 번역) 명시.
- [x] README·`docs/RELEASE.md`·`release-notes/v0.2.0.md`: Gatekeeper 안내를 macOS 27 실측에 맞게 수정, 언어팩 필수 요구사항과 첫 실행 게이트 설명 추가, 랜딩 링크.
- [x] 랜딩 페이지·문서: 공개(Pages push·Release 업로드·mangomarket 제출)는 **미실행 — 사용자 확인 대기**.

## 6. 검증
- [x] 단위 테스트: `TranslationPackState` 매핑, 필요 팩 계산(Apple/원격 라우팅), EdgeTTS shim 판별, 기존 235개 테스트 유지.
- [x] VM: 최신 빌드 재반입 → 언어팩 미설치 상태에서 게이트 표시·앱 사용 차단 스크린샷 → 게이트의 다운로드 버튼으로 시스템 시트 확인 → 언어팩 설치 후 실제 ja/en 번역·`다시 번역`·TTS 동작 확인.
- [x] VM에서 `python3` CLT 프롬프트 미발생 확인.
- [x] 랜딩 로컬 미리보기·링크 확인, mangomarket용 커버(1280×800)·아이콘(256×256)·스크린샷 재추출.
- [x] `.agent/SESSION.md`·bd(`qn-v9s`)에 결과 기록. GitHub Release 재업로드·mangomarket 제출·Pages 공개는 사용자 확인 후.

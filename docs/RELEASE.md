# 릴리스 준비 — macOS

> 대상: QuickHeadline `0.3.0` (Apple Silicon, macOS 26+)
> 배포 채널: **GitHub Releases 또는 직접 설치만** — 앱 스토어 배포 금지 [HARD]
> 현재 상태: **v0.3.0 게시 완료(2026-12-17)** — ad-hoc 서명 ZIP/DMG/체크섬,
> `github.com/ethanlee-mac/QuickHeadline` Releases. Developer ID 인증서가 없어
> 공증은 보류한다. `v*.*.*` 태그 CI 릴리스가 정본이며, macOS arm64 러너
> 용량 부족으로 큐에서 취소될 때는 §4의 로컬 대체 절차를 쓴다.
> 랜딩: `site/index.html` → GitHub Pages `https://ethanlee-mac.github.io/QuickHeadline/` (공개는 사용자 확인 후).
> 첫 실행 요구 사항: macOS 26+ / Apple Silicon, Apple Translation 일본어·영어→한국어 언어팩(첫 실행 게이트에서 다운로드, 준비 전 앱 잠금).

## 1. 현재 가능한 산출물

```sh
cd /Users/lee/Documents/Apps/QuickHeadline
./Scripts/build.sh Release

mkdir -p dist
ditto -c -k --keepParent \
  build/Build/Products/Release/QuickHeadline.app \
  dist/QuickHeadline-0.3.0-macos-arm64.zip
shasum -a 256 dist/QuickHeadline-0.3.0-macos-arm64.zip \
  > dist/QuickHeadline-0.3.0-macos-arm64.zip.sha256
```

`dist/`는 로컬 산출물이며 Git에 커밋하지 않는다.

확인:

```sh
/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' \
  build/Build/Products/Release/QuickHeadline.app/Contents/Info.plist
file build/Build/Products/Release/QuickHeadline.app/Contents/MacOS/QuickHeadline
codesign -dv build/Build/Products/Release/QuickHeadline.app 2>&1 | grep -E 'Identifier|Signature|TeamIdentifier'
```

기대값: `0.3.0`, `Mach-O 64-bit executable arm64`, `Signature=adhoc`,
`TeamIdentifier=not set`.

## 2. Developer ID 서명 (인증서 필요)

선행 조건:

- `Developer ID Application: … (TEAMID)` 인증서가 키체인에 있어야 한다.
- Apple Developer Program 팀 ID.
- 공증용 Apple ID + 앱 암호(또는 `notarytool` 키체인 프로필).

```sh
xcodegen generate
xcodebuild \
  -project QuickHeadline.xcodeproj \
  -scheme QuickHeadline \
  -configuration Release \
  -destination 'platform=macOS' \
  -derivedDataPath build \
  CODE_SIGN_STYLE=Manual \
  CODE_SIGN_IDENTITY='Developer ID Application: NAME (TEAMID)' \
  DEVELOPMENT_TEAM=TEAMID \
  ENABLE_HARDENED_RUNTIME=YES \
  OTHER_CODE_SIGN_FLAGS='--timestamp --options runtime' \
  build
```

`project.yml`의 기본값은 로컬 개발용 `CODE_SIGN_IDENTITY: "-"`,
`ENABLE_HARDENED_RUNTIME: NO`다. 배포 빌드에서만 위처럼 덮어쓴다.

검증:

```sh
codesign --verify --deep --strict --verbose=2 \
  build/Build/Products/Release/QuickHeadline.app
codesign -dv --verbose=4 \
  build/Build/Products/Release/QuickHeadline.app 2>&1 | grep -E 'Authority|TeamIdentifier|Runtime'
```

## 3. 공증·스테이플

```sh
xcrun notarytool store-credentials QuickHeadlineNotary \
  --apple-id 'APPLE_ID' \
  --team-id 'TEAMID' \
  --password 'APP_SPECIFIC_PASSWORD'

ditto -c -k --keepParent \
  build/Build/Products/Release/QuickHeadline.app \
  dist/QuickHeadline-0.3.0-macos-arm64.zip

xcrun notarytool submit dist/QuickHeadline-0.3.0-macos-arm64.zip \
  --keychain-profile QuickHeadlineNotary --wait

xcrun stapler staple build/Build/Products/Release/QuickHeadline.app
xcrun stapler validate build/Build/Products/Release/QuickHeadline.app
spctl -a -vvv -t install build/Build/Products/Release/QuickHeadline.app
```

공증 통과 후 ZIP을 다시 만든다(스테이플된 앱 포함).

## 4. GitHub Releases

정본은 `.github/workflows/release.yml`. `v*.*.*` 태그를 푸시하면 CI가
`project.yml`의 `MARKETING_VERSION`과 태그를 대조한 뒤 테스트 → Release 빌드
→ ad-hoc 서명 → ZIP/DMG → `gh release create`까지 수행한다.

버전 규칙(1.0 이전):

- 기능이 늘면 minor(`0.3.0`), 수정만 있으면 patch(`0.3.1`)를 올린다.
- `CURRENT_PROJECT_VERSION`은 릴리스마다 1씩 올린다.
- 릴리스는 main 머지 후 태그로만 만든다(태그 푸시는 사용자 확인 후).
- CHANGELOG의 `[Unreleased]`를 `[X.Y.Z] - 날짜`로 바꾸고 새 `[Unreleased]`를 연다.

```sh
# 1) 버전 범프: project.yml MARKETING_VERSION / CURRENT_PROJECT_VERSION
# 2) 릴리스 노트: release-notes/v0.3.0.md (없으면 자동 생성)
git tag v0.3.0
git push origin v0.3.0
```

- 릴리스 본문은 `release-notes/<tag>.md`가 있으면 그 파일, 없으면
  `--generate-notes`. 노트에는 macOS 26+ / Apple Silicon, 첫 실행
  **시스템 설정 → 개인정보 보호 및 보안 → 그래도 열기**(macOS 27 실측, 우클릭 →
  열기는 ad-hoc 앱에 나타나지 않음), 필수 Apple Translation 언어팩과 첫 실행
  게이트, Edge TTS 선택 사항, 랜딩 링크를 적는다.
- 산출물: `QuickHeadline-v0.3.0-macos.zip`, `QuickHeadline-v0.3.0-macos.dmg`.
- Developer ID가 생기면 워크플로의 ad-hoc 서명 단계를 Developer ID +
  `notarytool` + `stapler`로 교체한다(2·3절 절차).
- 앱은 `releases/latest`만 확인하고 인앱 설치하지 않는다
  (`docs/plans/PLAN_UPDATE.md`).

### 4.1 macOS 러너 용량 부족 시 (로컬 대체 절차)

GitHub 호스티드 macOS arm64 러너는 용량이 부족하면 잡을 15분가량 큐에 둔 뒤
`The job was not acquired by Runner of type hosted`로 취소한다(v0.2.0에서 발생,
재시도도 동일). 태그는 그대로 두고, 같은 커밋에서 로컬 Release 빌드로 산출물을
만들어 릴리스만 직접 게시한다.

```sh
git checkout v0.3.0
./Scripts/build.sh Release
mkdir -p dist
ditto -c -k --sequesterRsrc --keepParent \
  build/Build/Products/Release/QuickHeadline.app \
  dist/QuickHeadline-v0.3.0-macos.zip
STAGE="$(mktemp -d)"
cp -R build/Build/Products/Release/QuickHeadline.app "$STAGE/"
ln -s /Applications "$STAGE/Applications"
hdiutil create -volname "QuickHeadline 0.3.0" -srcfolder "$STAGE" \
  -ov -format UDZO dist/QuickHeadline-v0.3.0-macos.dmg
rm -rf "$STAGE"
shasum -a 256 dist/QuickHeadline-v0.3.0-macos.zip \
  dist/QuickHeadline-v0.3.0-macos.dmg > dist/QuickHeadline-v0.3.0-macos.sha256
gh release create v0.3.0 --verify-tag --title "QuickHeadline 0.3.0" \
  --notes-file release-notes/v0.3.0.md \
  dist/QuickHeadline-v0.3.0-macos.zip \
  dist/QuickHeadline-v0.3.0-macos.dmg \
  dist/QuickHeadline-v0.3.0-macos.sha256
```

이미 게시된 릴리스에 파일만 다시 올릴 때는
`gh release upload v0.3.0 <asset> --clobber`를 쓴다.

## 5. 스모크 체크리스트

자동 검증:

- [x] `cd QuickHeadlineCore && swift test` — 77개 통과
- [x] `Scripts/build.sh Debug` — BUILD SUCCEEDED
- [x] `./Scripts/build.sh Release` — BUILD SUCCEEDED
- [x] Release 번들 버전·아키텍처·번들 ID 확인
- [x] Edge 캐시 재사용: 같은 문장·목소리·배속 → 같은 MP3, 수정 시각 불변
- [x] 배속 변경 → 새 MP3
- [x] Edge 캐시 비우기 → 0개·0MB, 이후 재합성 성공
- [x] 영어 글 제목·문장 뜻·`gl|en|` glossary 생성
- [x] NPR `#storytext`/transcript 본문 추출, 기존 짧은 글 7편 24문장 재추출
- [x] 영어 pending 번역 펌프 동작(재시작 후 이어서 처리)

화면 확인(사용자 확인 필요):

- [ ] 사이드바 日本語/English 전환, 영어 3줄(영어 / 핵심 단어 뜻 / 한국어 뜻)
- [ ] 일본어 후리가나·글자 도감, 영어에서 숨김
- [ ] Edge 재생 중 속도 라벨 `1.00× · Aria` 등 언어별 목소리 표시
- [ ] `edge-tts` 비활성 시 Apple 폴백과 토스트
- [ ] 설정 → 음성 캐시 비우기, 프로바이더 테스트 영어 샘플
- [x] 자동 스크롤(사용자 확인 완료)

## 6. 롤백

- 이전 앱: `~/Applications/QuickNihongo.app` 보존(삭제하지 않음).
- 데이터: `~/Library/Application Support/QuickNihongo` 원본 보존.
- 새 데이터: `~/Library/Application Support/QuickHeadline`.
- 릴리스 태그를 되돌릴 때도 데이터 폴더는 지우지 않는다.

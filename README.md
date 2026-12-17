# QuickHeadline

A quiet Japanese and English reading companion for the macOS menu bar. Every so
often, one public story appears as a headline card in the corner of your screen.
Help is on by default: Japanese stories show furigana, Korean readings, and
meanings; English stories show key words and meanings. Each layer can be turned
off per language or collapsed in the reader. The card is read aloud once, then
slips away. Open it if you are curious; let it pass if you are not.

No notifications, badges, streaks, scores, or study plans. Reading is the point.

[Website](https://ethanlee-mac.github.io/QuickHeadline/) ·
[Download](https://github.com/ethanlee-mac/QuickHeadline/releases/latest)

> 한국어 문서는 아래에 이어집니다. [Jump to Korean](#한국어)

## Install

Requires macOS 26.0 or later on Apple Silicon.

1. Download `QuickHeadline-v0.3.0-macos.dmg` from
   [GitHub Releases](https://github.com/ethanlee-mac/QuickHeadline/releases/latest).
2. Open the DMG and copy `QuickHeadline.app` to `~/Applications` or
   `Applications`.
3. The app is ad-hoc signed and not notarized, so macOS blocks the first launch.
   Open **System Settings → Privacy & Security**, scroll down to Security, and
   click **Open Anyway** (macOS 27; the old right-click → Open shortcut is not
   offered for ad-hoc apps).
4. On first launch QuickHeadline opens a setup screen for the required **Apple
   Translation language packs** (Japanese → Korean and English → Korean). Click
   **Download** and complete the macOS download sheet. The app stays locked
   until the packs are ready. You can also install them in **System Settings →
   General → Language & Region → Translation**.
5. Start reading. If you prefer a remote or local model instead of Apple
   Translation, add it under Settings → Language → Providers; languages routed
   to another provider do not need Apple language packs.

## The loop

1. QuickHeadline stays in the menu bar and checks the enabled sources on a
   schedule (30 minutes by default). Japanese sources are public note.com feeds;
   English sources are Guardian Travel / Life and Style / Culture, BBC News /
   Entertainment & Arts, and NPR Culture.
2. When something new is available, a non-activating card appears in the corner
   of the screen. The card alternates between English and Japanese sources
   regardless of the selected tab (or picks randomly, if you prefer). The
   original title is shown with Japanese furigana and spoken once. The default
   online voice is Edge TTS (Nanami for Japanese, Aria for English) with an MP3
   cache; if `edge-tts` is unavailable, the system voice takes over.
3. Hovering pauses the hold timer. After 12 seconds (configurable) the card
   slides away. Nothing is sent to Notification Center.
4. Clicking the card opens the story in the main window. The original body
   appears immediately, with sentence readings and meanings shown by default.
   Tap **Hide help** to collapse them, or tap a single word for its reading and
   meaning. Sentences can be replayed; the reader scrolls to follow the sentence
   being spoken, and the word being read is underlined in gold.
5. The Character book shows unique-character coverage against the 5% meter for
   Japanese. English reading does not use the character book or furigana.

Cards are skipped during quiet hours, Focus (optional), full-screen apps
(optional), Low Power Mode (optional), and while the app is paused. Collected
stories are never deleted just because you have not read them.

## Features

- Two content languages, one library. Switch between 日本語 and English in the
  sidebar; each language keeps its own sources, categories, and reading state.
- Help on by default, original always visible. Japanese shows furigana, Korean
  readings, and meanings; English shows key words and meanings. Each layer can
  be turned off per language, and **Hide help** collapses them in the reader.
  The three-line card is the default.
- Japanese readings come from a kana → Hangul table: long vowels as `-`,
  geminated consonants as a final consonant, `ん` as `ㄴ`, and particles `は`/`を`
  as `와`/`오`. Furigana is rendered with Core Text ruby annotations.
- English glossaries pick up to three content words per sentence, skip stop
  words and proper nouns, and translate them in sentence context so `lying snow`
  becomes `쌓인 눈`, not `거짓말하는 눈`.
- Meanings are translated on-device with Apple's Translation framework by
  default. Settings → Language → Translation by language can assign a provider
  and model per language, so Japanese can use Apple's on-device model while
  English uses a local Ollama server or any OpenAI-compatible endpoint. Remote
  failures fall back to Apple Translation once and show a quiet notice.
- **Retranslate** in the reader re-does just the open article: pick a provider
  and, for remote model providers, a model, and the title, sentences, and
  glossary are translated again with that combination. The per-language route
  in Settings stays as it is.
- Edge TTS with a local MP3 cache, prefetching, 0.8× / 1.0× / 1.2× rates, and
  automatic Apple voice fallback. Cache size can be checked and cleared in
  Settings → Reading → Voice.
- Read-aloud that follows the text. Apple voices report the spoken range
  directly; Edge TTS returns word timings that are cached as a JSON sidecar
  next to the MP3. The word being read is underlined in gold in the sentence
  card, the reader's title, and the floating card title. The page keeps its own
  scroll position — only sentence changes move the reader.
- A character book and a quiet game shelf. The character book tracks unique
  characters against the 5% meter for Japanese. After you have read something,
  `한 판` appears in the sidebar with short games built only from characters,
  words, and sentences you have already met — kana path, hidden character, word
  chain, listening, memory, bingo, and more. No scores, streaks, or reminders.
- Local-first storage: JSON in Application Support, story bodies cached on disk,
  no account, server, analytics, or telemetry.
- Update check through GitHub Releases: the app looks at `releases/latest`
  (every launch, daily, weekly, or never), shows release notes in a sheet, and
  opens the release page in your browser. There is no in-app installer; a new
  version appears in the menu bar until you install it yourself.
- Seven settings pages: General, Language, Exposure, Categories, Reading,
  Collection, Sources.
- Seeded categories per language (Japanese: Travel, Daily life, Food, Essay,
  Manga · Creative, IT · Work; English: Travel, Life and style, Culture, News)
  plus custom RSS/story URLs.
- English and Korean UI via a String Catalog. English is the development language.

## Translation providers

Settings (⌘,) → Language → Translation by language assigns an engine to each
content language. Apple's on-device model is the default. Optional engines can
be added under Providers on the same page:

- **Ollama (local)** — run `ollama serve`, pull a model (`ollama pull qwen2.5`),
  then add a provider with `http://localhost:11434` and the model name. No API key.
- **OpenAI-compatible (remote)** — any server exposing `POST /chat/completions`
  and `GET /models` (OpenAI, OpenRouter, LM Studio, vLLM, …). Enter the base URL
  including `/v1` and an API key.
- **Google / Edge / Papago web (unofficial)** — no API key or model. Paragraphs
  are sent to each service's unofficial web endpoint, so they may stop working
  at any time. Word meanings fall back to Apple Translation.

Each language row picks its provider and, for remote providers, a model from the
server's model list (refresh with the arrow). "Test connection" verifies a
Japanese or English sample. "Retranslate" clears stored meanings and rebuilds
them with the engine chosen for each language; remote APIs may charge for the
requests. Turning a provider off moves its languages to the next available
provider. If a remote connection fails, Apple Translation is tried once.

Floating cards use their own language order: Settings → Exposure → Floating card
offers **Rotation** (English → Japanese → English, following the last card shown)
or **Random** (never the same language twice in a row). The order is independent
of the tab you are reading.

## Requirements

- macOS 26.0 or later (Apple Silicon)
- Apple Translation language packs for Japanese → Korean and English → Korean
  when using the default Apple Translation provider (downloaded on first launch)
- Xcode 27 or later with the macOS 26 SDK
- [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`)
- Optional: [`edge-tts`](https://github.com/rany2/edge-tts)
  (`pipx install edge-tts`) for the online neural voices. Without it the app
  uses the installed system voices.

## Build

```sh
./build_and_run.sh debug macos     # Debug build -> ~/Applications -> launch
./build_and_run.sh release macos   # Release build -> ~/Applications -> launch
./build_and_run.sh build macos     # Debug build only
./build_and_run.sh test macos      # Core tests (swift test)

Scripts/build.sh                   # Build into build/ without installing
Scripts/build.sh Release
```

The app is installed at `~/Applications/QuickHeadline.app`.

Release packaging, Developer ID signing, notarization, and the GitHub Releases
checklist live in [docs/RELEASE.md](docs/RELEASE.md). App Store distribution is
not used.

Or manually:

```sh
xcodegen generate
xcodebuild -project QuickHeadline.xcodeproj -scheme QuickHeadline \
  -configuration Debug -destination 'platform=macOS' \
  -derivedDataPath build build
```

Run the core package tests:

```sh
cd QuickHeadlineCore && swift test
```

Regenerate assets after changing the design:

```sh
swift Scripts/make-icons.swift   # AppIcon + menu bar template PNGs
python3 Scripts/make-strings.py  # Resources/Localizable.xcstrings (fails on missing keys)
```

The icon and strings scripts are deterministic so the asset catalog and the
String Catalog stay in sync with the source.

## Data and privacy

| What | Where |
|---|---|
| Settings | `UserDefaults` key `qh.settings.v3` |
| Translation providers | `UserDefaults` key `qh.translation.providers.v1` |
| API keys | `~/Library/Application Support/QuickHeadline/secrets.json` (0600) |
| Stories, character history, word taps | `~/Library/Application Support/QuickHeadline/data.json` |
| Cached story bodies | `~/Library/Application Support/QuickHeadline/articles/` |
| Edge TTS MP3 cache and word timings | `~/Library/Application Support/QuickHeadline/tts/` |
| Debug log (in memory) | Settings → General → Debug log, secrets masked |

On first launch the app copies the old `QuickNihongo` Application Support folder
and migrates the old `qn.*` defaults, leaving the originals in place.

### Network and permissions

- **Sources**: the app fetches the enabled public RSS/HTML sources listed above.
  It does not use accounts, tracking cookies, or third-party analytics. Story
  bodies are cached for personal offline reading only, with the original link
  and author shown.
- **Focus status** (`NSFocusStatusUsageDescription`): only read when the optional
  "Skip while Focus is on" setting is enabled.
- **Speech**: Edge TTS sends the sentence text to Microsoft's Edge TTS service
  through the local `edge-tts` CLI and caches the returned MP3 on this Mac. If
  Edge TTS is disabled or unavailable, the system voice speaks locally.
- **Translation**: defaults to the on-device Apple Translation model. The
  Japanese/English ↔ Korean language packs are required: the first-run setup
  screen downloads them and keeps the app locked until they are ready. Without
  an Apple pack, the app explains how to download it or switch providers instead
  of silently failing. If you add an Ollama or OpenAI-compatible provider, the
  text you translate is sent to that server; API keys are stored only on this
  Mac in `Application Support/QuickHeadline/secrets.json` (0600).

## Collection policy

QuickHeadline reads only public content:

- Japanese: official note.com RSS feeds (creator, magazine, hashtag) and public
  story HTML for the body.
- English: the six verified RSS feeds listed above.
- Never note.com `/api/*` or `/search`; robots.txt disallows them.

Requests go through a single queue with at least 1.5 seconds between calls, use
ETag/conditional requests, cache responses, and back off on errors. Paid and
members-only stories are kept as previews only.

## Project layout

```
App/                     SwiftUI app (design system, views, services, floating panel)
QuickHeadlineCore/       SPM package: models, parsing, kana→Hangul, storage, translation, Edge TTS
Resources/               Assets.xcassets, Localizable.xcstrings
Scripts/                 Icon, string catalog, and build scripts
docs/                    PLAN, DESIGN, TODO, CHANGELOG, mockups
project.yml              XcodeGen manifest
```

## License

MIT. See [LICENSE](LICENSE). Not distributed through any app store — GitHub
Releases or a direct install only.

---

## 한국어

macOS 메뉴바에 조용히 머무는 일본어·영어 읽기 앱입니다. 정해진 간격마다 공개
글 하나가 화면 구석에 **헤드라인 카드**로 나타납니다. 원문과 함께 일본어 글은
후리가나·한국어 발음·뜻을, 영어 글은 핵심 단어·뜻을 기본으로 보여줍니다.
언어별 설정에서 끄거나 리더의 **도움 보기**로 접을 수 있습니다. 한 번 읽어준 뒤
사라집니다. 궁금하면 열고, 아니면 흘려보내면 됩니다.

알림 센터, 배지, 스트릭, 점수, 강제 알림은 없습니다. 읽는 것 자체가 목적입니다.

[웹사이트](https://ethanlee-mac.github.io/QuickHeadline/) ·
[다운로드](https://github.com/ethanlee-mac/QuickHeadline/releases/latest)

### 설치

macOS 26.0 이상, Apple Silicon이 필요합니다.

1. [GitHub Releases](https://github.com/ethanlee-mac/QuickHeadline/releases/latest)에서
   `QuickHeadline-v0.3.0-macos.dmg`를 내려받습니다.
2. DMG를 열고 `QuickHeadline.app`을 `~/Applications` 또는 `Applications`로
   복사합니다.
3. ad-hoc 서명만 되어 있고 공증되지 않아 첫 실행이 차단됩니다. **시스템 설정 →
   개인정보 보호 및 보안** 아래 보안 섹션의 **그래도 열기**를 누릅니다(macOS 27
   기준. ad-hoc 앱에는 예전 방식인 우클릭 → 열기가 나타나지 않습니다).
4. 첫 실행에서 필요한 **Apple 번역 언어팩**(일본어 → 한국어, 영어 → 한국어)을
   준비하는 화면이 열립니다. **다운로드**를 누르고 macOS 다운로드 창을
   마칩니다. 언어팩이 준비되기 전까지 앱은 잠겨 있습니다. **시스템 설정 → 일반 →
   언어 및 지역 → 번역**에서 직접 받아도 됩니다.
5. 준비가 끝나면 바로 읽을 수 있습니다. Apple 번역 대신 로컬·원격 모델을 쓰려면
   설정 → 언어 → 프로바이더에서 추가하세요. 다른 프로바이더로 지정한 언어는 Apple
   언어팩이 필요 없습니다.

### 흐름

1. 메뉴바에 상주하며 켜 둔 소스를 주기적으로 확인합니다(기본 30분). 일본어는
   note.com 공개 피드, 영어는 Guardian Travel / Life and Style / Culture,
   BBC News / Entertainment & Arts, NPR Culture의 검증된 RSS 6개를 씁니다.
2. 새 글이 있으면 포커스를 빼앗지 않는 카드가 화면 구석에 나타납니다. 카드는
   선택한 탭과 상관없이 영어·일본어를 번갈아(또는 무작위로) 보여 줍니다. 원문
   제목이 일본어 후리가나와 함께 표시되고 한 번 읽어줍니다. 기본 온라인 음성은
   Edge TTS(일본어 Nanami, 영어 Aria)이며 MP3로 캐시합니다. `edge-tts`가 없으면
   시스템 음성으로 넘어갑니다.
3. 마우스를 올리면 유지 시간이 멈춥니다. 12초(설정 가능) 뒤 카드가 슬라이드로
   사라집니다. 알림 센터에는 아무것도 남지 않습니다.
4. 카드를 클릭하면 메인 창에서 본문을 엽니다. **원문 본문이 바로 보입니다.**
   기본으로 문장별 발음과 뜻이 함께 펼쳐지고, 상단의 **도움 접기**로 접을 수
   있습니다. 단어를 누르면 그 단어만 발음과 뜻을 확인할 수 있습니다. 문장을 다시 재생할 수 있으며, 읽어
   주는 문장으로 화면이 자동 스크롤되고 지금 읽는 단어에는 금색 밑줄이 따라옵니다.
5. 글자 도감은 일본어 전용입니다. 고유 글자 커버리지를 5% 미터로 확인합니다.
   5%는 성공이지 결승선이 아닙니다.

조용한 시간, 집중 모드(선택), 전체 화면 앱(선택), 저전력 모드(선택), 일시정지
중에는 카드를 띄우지 않습니다. 읽지 않았다고 모은 글을 삭제하지 않습니다.

### 주요 기능

- 두 콘텐츠 언어를 한 앱에서 씁니다. 사이드바에서 `日本語`와 `English`를
  전환하며, 언어별로 소스·카테고리·읽기 상태를 따로 관리합니다.
- 도움 표시는 기본이 모두 켜짐. 일본어는 후리가나·한국어 발음·뜻, 영어는
  핵심 단어·뜻을 함께 보여줍니다. 언어별 설정에서 끄거나 리더의 **도움 보기**로
  접고 펼칠 수 있습니다. 3줄 카드가 기본 표시입니다.
- 일본어 발음은 가나 → 한글 대응표로 만듭니다. 장음은 `-`, 촉음은 받침, `ん`은
  `ㄴ`, 조사 `は`/`を`는 `와`/`오`로 표기합니다. 후리가나는 Core Text 루비
  주석으로 렌더링합니다.
- 일본어 본문의 숙어·관용구를 내장 사전(약 120개)으로 찾아 보여 줍니다. 문장
  카드 아래에는 표현과 짧은 뜻을 정적 칩으로, 리더 오른쪽 `이 글의 표현` 카드에는
  읽기와 뜻을 모아 표시합니다(최대 8개). 뜻은 직접 작성했고 네트워크 호출은
  없습니다.
- 영어 단어 뜻은 불용어·고유명사를 걸러 내고 문장 맥락과 함께 번역합니다.
  `lying snow`를 `거짓말하는 눈`이 아니라 `쌓인 눈`으로 처리합니다.
- 뜻은 기본적으로 Apple Translation 프레임워크의 온디바이스 번역을 사용합니다.
  설정 → 언어 → 언어별 번역에서 언어마다 프로바이더와 모델을 따로 고를 수 있어,
  일본어는 Apple 온디바이스, 영어는 로컬 Ollama나 OpenAI 호환 엔드포인트로 나눌 수
  있습니다. 원격 프로바이더가 실패하면 Apple 번역으로 한 번 대체하고 조용한 안내를
  보여줍니다.
- 리더의 `다시 번역`은 지금 연 글만 선택한 프로바이더·모델로 새로 번역합니다.
  제목·문장·glossary를 다시 요청해 기존 캐시에 덮어쓰고, 설정의 언어별 경로는
  바꾸지 않습니다. 원격 모델형(Ollama·OpenAI 호환)만 모델 목록을 보여 줍니다.
- Edge TTS MP3 캐시, 다음 문장 미리 합성, 0.8× / 1.0× / 1.2× 배속, Apple 음성
  자동 폴백을 지원합니다. 설정 → 읽기 → 음성에서 캐시 크기를 확인하고 비울 수
  있습니다.
- 소리를 따라가는 하이라이트. Apple 음성은 발화 범위를 직접 알려 주고, Edge TTS는
  단어 타이밍을 MP3 옆 JSON 사이드카로 캐시합니다. 지금 읽는 단어에 문장 카드·리더
  제목·플로팅 카드 제목 모두 금색 밑줄이 붙습니다. 화면 스크롤은 문장이 바뀔 때만
  움직이고 단어 하이라이트가 페이지를 끌고 가지 않습니다.
- 글자 도감과 조용한 놀이 선반. 도감은 일본어 고유 글자 커버리지를 5% 미터로
  보여 줍니다. 무언가를 읽고 나면 사이드바에 `한 판`이 나타나고, 이미 만난
  글자·단어·문장만으로 가나 길·숨은 글자·단어 사슬·듣기·기억 뒤집기·빙고 같은
  짧은 놀이를 할 수 있습니다. 점수·스트릭·알림은 없습니다.
- 로컬 우선: Application Support의 JSON과 본문 캐시. 계정·서버·분석·텔레메트리
  없음.
- GitHub Releases로 새 버전을 확인합니다. 앱을 켤 때마다·하루에 한 번·일주일에
  한 번·확인하지 않음 중에서 고르고, 릴리스 노트는 시트로, 내려받기는 릴리스
  페이지로 안내합니다. 인앱 설치 프로그램은 없으며, 직접 설치할 때까지 새 버전
  표시가 메뉴 막대에 남습니다.
- 설정 7개: 일반, 언어, 노출, 카테고리, 읽기, 수집, 소스.
- 언어별 기본 카테고리(일본어: 여행, 일상, 음식, 에세이, 만화·창작, IT·일;
  영어: 여행, 라이프스타일, 문화, 뉴스)와 직접 추가한 RSS/글 주소를 지원합니다.
- 영어·한국어 UI(String Catalog). 개발 언어는 영어입니다.

### 번역 프로바이더

설정(⌘,) → 언어 → 언어별 번역에서 콘텐츠 언어마다 엔진을 배정합니다. 기본값은
Apple 온디바이스 모델입니다. 같은 페이지의 프로바이더 목록에서 더 추가할 수 있습니다.

- **Ollama(로컬)** — `ollama serve`를 실행하고 모델을 받은 뒤
  (`ollama pull qwen2.5`), `http://localhost:11434`와 모델 이름으로 프로바이더를
  추가합니다. API 키는 필요 없습니다.
- **OpenAI 호환(원격)** — `POST /chat/completions`와 `GET /models`를 제공하는
  서버(OpenAI, OpenRouter, LM Studio, vLLM 등). `/v1`을 포함한 주소와 API 키를
  넣습니다.
- **구글·엣지·파파고 웹(비공식)** — API 키와 모델이 필요 없습니다. 번역할 문단이
  각 서비스의 비공식 웹 엔드포인트로 전송되며, 서비스 사정에 따라 언제든 막힐 수
  있습니다. 단어 뜻은 Apple Translation으로 대체합니다.

언어 행에서 프로바이더를 고르고, 원격 프로바이더는 서버의 모델 목록에서 모델을
선택합니다(화살표로 새로고침). `연결 테스트`는 일본어 또는 영어 샘플로 응답을
확인합니다. `다시 번역`은 저장된 뜻을 지우고 언어별로 선택한 엔진으로 다시
만듭니다. 원격 API는 사용량이 청구될 수 있습니다. 프로바이더를 끄면 그 언어는 다음
사용 가능한 프로바이더로 넘어가고, 원격 연결이 실패하면 Apple Translation으로 한 번
더 시도합니다.

플로팅 카드는 탭과 별개로 언어 순서를 가집니다. 설정 → 노출 → 플로팅 카드에서
**로테이션**(마지막 카드의 언어를 기준으로 영어 → 일본어 → 영어) 또는
**무작위**(같은 언어가 연속되지 않게)를 고릅니다.

### 요구 사항

- macOS 26.0 이상 (Apple Silicon)
- 기본 Apple Translation을 쓸 때 일본어 → 한국어·영어 → 한국어 번역 언어팩
  (첫 실행에서 다운로드)
- macOS 26 SDK가 포함된 Xcode 27 이상
- [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`)
- 선택: [`edge-tts`](https://github.com/rany2/edge-tts)
  (`pipx install edge-tts`) — 온라인 신경망 음성. 없으면 시스템 음성을 씁니다.

### 빌드

```sh
./build_and_run.sh debug macos     # Debug 빌드 → ~/Applications 설치 → 실행
./build_and_run.sh release macos   # Release 빌드 → ~/Applications 설치 → 실행
./build_and_run.sh build macos     # Debug 빌드만
./build_and_run.sh test macos      # 코어 테스트(swift test)

Scripts/build.sh                   # build/에만 빌드 (설치 없음)
Scripts/build.sh Release
```

앱 설치 위치: `~/Applications/QuickHeadline.app`

릴리스 패키징·Developer ID 서명·공증·GitHub Releases 체크리스트는
[docs/RELEASE.md](docs/RELEASE.md)에 있습니다. 앱 스토어 배포는 사용하지
않습니다.

코어 테스트:

```sh
cd QuickHeadlineCore && swift test
```

아이콘·문자열 카탈로그 재생성:

```sh
swift Scripts/make-icons.swift
python3 Scripts/make-strings.py
```

`make-strings.py`는 `L("...")` 키를 소스에서 모아 `Localizable.xcstrings`를
만들고, 번역이 빠진 키가 있으면 실패합니다.

### 데이터와 개인정보

| 항목 | 위치 |
|---|---|
| 설정 | `UserDefaults` 키 `qh.settings.v3` |
| 번역 프로바이더 | `UserDefaults` 키 `qh.translation.providers.v1` |
| API 키 | `~/Library/Application Support/QuickHeadline/secrets.json` (0600) |
| 글·글자 기록·단어장 | `~/Library/Application Support/QuickHeadline/data.json` |
| 본문 캐시 | `~/Library/Application Support/QuickHeadline/articles/` |
| Edge TTS MP3 캐시·단어 타이밍 | `~/Library/Application Support/QuickHeadline/tts/` |
| 디버그 로그(메모리) | 설정 → 일반 → 디버그 로그, 민감 정보 마스킹 |

첫 실행에서 이전 `QuickNihongo` Application Support 폴더를 복사하고 `qn.*`
설정을 새 도메인으로 이관합니다. 원본은 그대로 남습니다.

### 네트워크와 권한

- **소스**: 켜 둔 공개 RSS/HTML 소스만 가져옵니다. 계정·추적 쿠키·제3자 분석을
  쓰지 않습니다. 본문은 개인 열람용으로만 캐시하며 원문 링크와 글쓴이를 함께
  표시합니다.
- **집중 모드 상태**: "집중 모드가 켜져 있으면 건너뛰기"를 켰을 때만 읽습니다.
- **음성**: Edge TTS는 문장 텍스트를 로컬 `edge-tts` CLI를 통해 Microsoft의
  Edge TTS 서비스로 보내고, 받은 MP3를 이 Mac에 캐시합니다. Edge TTS를 끄거나
  사용할 수 없으면 시스템 음성으로 로컬 재생합니다.
- **번역**: 기본값은 Apple Translation 온디바이스 모델입니다. 일본어/영어 ↔
  한국어 언어팩은 필수이며, 첫 실행 준비 화면에서 내려받고 준비되기 전까지 앱을
  잠급니다. 언어팩이 없을 때는 조용히 실패하지 않고 다운로드나 프로바이더 전환을
  안내합니다. Ollama나 OpenAI 호환 프로바이더를 추가하면 번역할 텍스트가 해당
  서버로 전송됩니다. API 키는 이 Mac의
  `Application Support/QuickHeadline/secrets.json`(0600)에만 저장합니다.

### 수집 정책

공개 콘텐츠만 읽습니다.

- 일본어: note.com 공식 RSS(크리에이터, 매거진, 해시태그)와 공개 기사 HTML.
- 영어: 위에 적은 검증된 RSS 6개.
- note.com `/api/*`와 `/search`는 robots.txt에서 disallow이므로 호출하지 않습니다.

요청은 단일 큐로 최소 1.5초 간격을 지키고, ETag/조건부 요청과 캐시를 사용하며,
오류 시 백오프합니다. 유료·멤버십 글은 미리보기만 저장합니다.

### 라이선스

MIT. [LICENSE](LICENSE) 참고. 어떤 앱 스토어에도 배포하지 않으며 GitHub Releases
또는 직접 설치만 사용합니다.

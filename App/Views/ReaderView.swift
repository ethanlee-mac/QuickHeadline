import SwiftUI
import AppKit
import AVFoundation
import Translation
import QuickHeadlineCore

struct ReaderView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.openSettings) private var openSettings
    @ObservedObject private var speech = AppModel.shared.speech
    let article: Article

    @State private var selectedToken: Token?
    @State private var wordMeaning: String?
    @State private var loadingMeaning = false
    /// 리더에서만 도움(발음·뜻·핵심 단어)을 켜고 끄는 임시 상태.
    /// nil이면 언어별 설정을 그대로 따르고, true/false면 설정보다 우선한다.
    @State private var helpOverride: Bool?
    /// 글마다 한 번 계산하는 숙어 탐지 결과. 문장 카드와 레일 카드가 함께 쓴다.
    @State private var articleIdioms: [Idiom] = []
    @State private var sentenceIdioms: [UUID: [IdiomMatch]] = [:]
    /// 리더에서 이 글만 다른 프로바이더·모델로 다시 번역하는 팝오버 상태.
    @State private var showingRetranslate = false
    @State private var retranslateProviderID = ""
    @State private var retranslateModel = ""
    @State private var retranslateModels: [String] = []
    @State private var loadingRetranslateModels = false
    /// 프로바이더를 빠르게 바꿀 때 늦게 도착한 모델 목록이 새 선택을 덮지 않게 한다.
    @State private var retranslateModelRequest = 0
    /// 리더 안에서 바로 Apple 번역 언어팩 다운로드를 요청하기 위한 상태.
    @State private var packConfiguration: TranslationSession.Configuration?
    @State private var packRequestLanguage: ContentLanguage?
    @State private var packDownloading = false
    @State private var packNotice: String?

    private var live: Article {
        model.article(with: article.id) ?? article
    }

    /// 원문 링크 문구에 쓸 사이트 이름. note.com 전용이던 표기를 실제 글
    /// 주소의 host로 바꾼다. 주소를 읽지 못하면 note.com으로 물러난다.
    private var sourceHost: String {
        guard let host = URL(string: live.url)?.host?.lowercased(), !host.isEmpty else {
            return "note.com"
        }
        return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
    }

    private var display: LanguageDisplay {
        model.settings.display(for: live.language)
    }

    /// 가운데 줄: 일본어는 발음, 영어는 핵심 단어 뜻.
    private var showsMiddleLine: Bool {
        if let helpOverride { return helpOverride }
        switch live.language {
        case .japanese: return display.showPronunciation
        case .english: return display.showGlossary
        }
    }

    private var showsMeaning: Bool {
        helpOverride ?? display.showMeaning
    }

    /// 상단 버튼이 지금 도움을 펼친 상태인지. 설정으로 이미 켜 둔 경우도 포함한다.
    /// 이 값이 있어야 설정이 전부 켜져 있어도 `도움 접기`로 실제 접을 수 있다.
    private var showsBodyHelp: Bool {
        showsMiddleLine || showsMeaning
    }

    private var showsFurigana: Bool {
        live.language == .japanese && display.showFurigana
    }

    /// 도움을 펼쳤거나, 사용자가 뜻/영어 glossary를 항상 켜 두었을 때 번역이 필요하다.
    private var wantsBodyHelp: Bool {
        if showsMeaning { return true }
        return live.language == .english && showsMiddleLine
    }

    private var sentences: [Sentence] {
        live.sentences.sorted { $0.index < $1.index }
    }

    private var overall: (percent: Double, collected: Int, known: Int) {
        model.overall()
    }

    /// 한 번의 body 계산에서 글 통계를 한 번만 구한다.
    /// 예전에는 `newlyMet`·글자 수·아는 글자 수가 각각 본문을 다시 훑었다.
    private struct ReaderStats {
        var percent: Double
        var characterCount: Int
        var knownCount: Int
        var newlyMet: [String]
    }

    private var readerStats: ReaderStats {
        let characters = live.uniqueCharacters
        let knownCount = characters.intersection(model.knownSet).count
        let percent = characters.isEmpty
            ? 0
            : Double(knownCount) / Double(characters.count) * 100

        var newlyMet: [String] = []
        var seen = Set<String>()
        let text = live.title + live.sentences.map(\.text).joined()
        for character in text {
            let value = String(character)
            if model.recentlyNewCharacters.contains(value), seen.insert(value).inserted {
                newlyMet.append(value)
            }
        }
        return ReaderStats(
            percent: percent,
            characterCount: characters.count,
            knownCount: knownCount,
            newlyMet: newlyMet
        )
    }

    private var isPlayingArticle: Bool {
        speech.isSpeaking && speech.currentArticleID == live.id
    }

    /// 제목을 읽는 중이면 현재 단어 범위, 아니면 nil.
    private var titleSpokenRange: NSRange? {
        guard speech.isSpeaking, speech.currentTitleArticleID == live.id else { return nil }
        return speech.currentSpokenRange
    }

    var body: some View {
        let stats = readerStats
        VStack(spacing: 0) {
            topBar(stats: stats)
            Divider().overlay(QNColor.line)
            ScrollViewReader { proxy in
                ScrollView {
                    HStack(alignment: .top, spacing: 36) {
                        VStack(alignment: .leading, spacing: 22) {
                            titleBlock
                            if wantsBodyHelp && !model.translationAvailable
                                && model.activeTranslationProvider?.type == .appleFM {
                                translationNotice
                            }
                            // 뜻을 항상 켜 둔 사용자도 진행 상황을 볼 수 있게 한다.
                            // 예전에는 도움을 펼쳤을 때만 배너가 보였다.
                            if wantsBodyHelp && model.isPreparingArticle(live.id) {
                                helpPreparing
                            }
                            if wantsBodyHelp && model.isArticleTranslationFailed(live.id)
                                && !model.isPreparingArticle(live.id) {
                                helpFailed
                            }
                            listenHeader
                            sentenceList
                            readingSummary(stats: stats)
                            sourceFooter
                        }
                        .frame(maxWidth: QN.readerWidth, alignment: .leading)

                        rightRail(stats: stats)
                            .frame(width: QN.railWidth)
                    }
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.horizontal, 34)
                    .padding(.top, 26)
                    .padding(.bottom, 40)
                }
                .onChange(of: speech.currentSentenceID) { _, sentenceID in
                    guard isPlayingArticle, let sentenceID else { return }
                    withAnimation(.easeInOut(duration: 0.35)) {
                        proxy.scrollTo(sentenceID, anchor: .center)
                    }
                }
            }
        }
        .background(QNColor.bg)
        .overlay(alignment: .bottomTrailing) {
            if let token = selectedToken {
                WordCard(
                    token: token,
                    reading: model.tokenReading(token),
                    meaning: wordMeaning,
                    loading: loadingMeaning,
                    showRuby: live.language == .japanese,
                    onSpeak: {
                        let spoken = live.language == .japanese ? model.tokenReading(token) : token.surface
                        speech.speakText(
                            spoken,
                            configuration: model.speechConfiguration(for: live.language)
                        )
                    },
                    onSave: {
                        model.saveWordTap(
                            articleID: live.id,
                            token: token,
                            reading: model.tokenReading(token),
                            meaning: wordMeaning ?? ""
                        )
                        selectedToken = nil
                        wordMeaning = nil
                    },
                    onClose: {
                        selectedToken = nil
                        wordMeaning = nil
                    }
                )
                .padding(.trailing, 32)
                .padding(.bottom, 28)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.easeOut(duration: 0.18), value: selectedToken?.id)
        .onAppear {
            model.noteReaderAppeared(live.id)
            Task { await model.refreshTranslationSetup() }
            if wantsBodyHelp { model.prepareBodyTranslation(live.id) }
        }
        .onChange(of: helpOverride) { _, override in
            if override == true { model.prepareBodyTranslation(live.id) }
        }
        .onChange(of: display) { _, newDisplay in
            // 설정이 바뀌면 리더의 임시 도움 상태는 다시 설정에 맡긴다.
            helpOverride = nil
            let needsTranslation = newDisplay.showMeaning
                || (live.language == .english && newDisplay.showGlossary)
            if needsTranslation { model.prepareBodyTranslation(live.id) }
        }
        .onChange(of: live.id) {
            model.noteReaderAppeared(live.id)
            selectedToken = nil
            wordMeaning = nil
            helpOverride = nil
            // 새 글은 설정을 따른다. 뜻/glossary를 항상 켜 둔 경우만 미리 준비.
            if display.showMeaning || (live.language == .english && display.showGlossary) {
                model.prepareBodyTranslation(live.id)
            }
        }
        .task(id: live.id) {
            loadIdioms()
        }
        .translationTask(packConfiguration) { session in
            await runPackDownload(session: session)
        }
    }

    /// 숙어는 일본어 글에서만 찾는다. 글 전체를 한 번만 훑어 문장별 결과와
    /// 레일용 중복 제거 목록을 함께 만든다.
    private func loadIdioms() {
        guard live.language == .japanese else {
            articleIdioms = []
            sentenceIdioms = [:]
            return
        }
        let dictionary = IdiomDictionary.shared
        var bySentence: [UUID: [IdiomMatch]] = [:]
        var seen = Set<String>()
        var unique: [Idiom] = []
        for sentence in live.sentences {
            let matches = dictionary.matches(in: sentence.text)
            guard !matches.isEmpty else { continue }
            bySentence[sentence.id] = matches
            for match in matches where seen.insert(match.idiom.term).inserted {
                unique.append(match.idiom)
            }
        }
        articleIdioms = unique
        sentenceIdioms = bySentence
    }

    // MARK: - Top bar

    private func topBar(stats: ReaderStats) -> some View {
        HStack(spacing: 10) {
            Button {
                model.closeReader()
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 10, weight: .semibold))
                    Text(L("새 소식"))
                        .font(QNFont.body(12.5))
                }
                .foregroundStyle(QNColor.textSoft)
                .padding(.horizontal, 9)
                .padding(.vertical, 6)
                .background(
                    RoundedRectangle(cornerRadius: QN.rSM, style: .continuous)
                        .fill(QNColor.surface2.opacity(0.8))
                )
            }
            .buttonStyle(.plain)
            .keyboardShortcut("[", modifiers: .command)

            HStack(spacing: 5) {
                Text(CategoryCatalog.label(live.category))
                Text("·")
                Text(live.author)
                Text("·")
                Text(QNFormat.shortDate(live.publishedAt))
                Text("·")
                Text(L("%d분", live.readingMinutes))
            }
            .font(QNFont.caption(11))
            .foregroundStyle(QNColor.muted)
            .lineLimit(1)

            Spacer()

            HStack(spacing: 4) {
                QNPill(text: L("이 글 %.1f%%", stats.percent), color: QNColor.accent)

                Button {
                    // 이미 펼쳐져 있으면(설정으로 켜 둔 경우 포함) 이번엔 접는다.
                    helpOverride = !showsBodyHelp
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: showsBodyHelp ? "text.bubble.fill" : "text.bubble")
                            .font(.system(size: 10, weight: .semibold))
                        Text(showsBodyHelp ? L("도움 접기") : L("도움 보기"))
                            .font(QNFont.caption(10.5).weight(.medium))
                    }
                    .foregroundStyle(showsBodyHelp ? QNColor.accent : QNColor.textSoft)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 5)
                    .background(
                        RoundedRectangle(cornerRadius: QN.rSM, style: .continuous)
                            .fill(showsBodyHelp ? QNColor.accent.opacity(0.10) : QNColor.surface2)
                    )
                }
                .buttonStyle(.plain)
                .help(L("본문 뜻과 발음 펼치기"))
                .accessibilityLabel(showsBodyHelp ? L("도움 접기") : L("도움 보기"))

                if live.language == .japanese {
                    Button {
                        model.updateSettings { settings in
                            var value = settings.japaneseDisplay
                            value.showFurigana.toggle()
                            settings.japaneseDisplay = value
                        }
                    } label: {
                        HStack(spacing: 3) {
                            Text("Aa")
                                .font(.system(size: 11, weight: .semibold))
                            Text("あ")
                                .font(.system(size: 11))
                        }
                        .foregroundStyle(display.showFurigana ? QNColor.accent : QNColor.muted)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5)
                        .background(
                            RoundedRectangle(cornerRadius: QN.rSM, style: .continuous)
                                .fill(display.showFurigana ? QNColor.accent.opacity(0.10) : QNColor.surface2)
                        )
                    }
                    .buttonStyle(.plain)
                    .help(L("후리가나 표시"))
                    .accessibilityLabel(L("후리가나 표시"))
                }

                Button {
                    if isPlayingArticle {
                        speech.stop()
                    } else {
                        model.playArticle(live)
                    }
                } label: {
                    Image(systemName: isPlayingArticle ? "pause.fill" : "play.fill")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(isPlayingArticle ? QNColor.accentInk : QNColor.text)
                        .frame(width: 28, height: 26)
                        .background(
                            RoundedRectangle(cornerRadius: QN.rSM, style: .continuous)
                                .fill(isPlayingArticle ? QNColor.accent : QNColor.surface2)
                        )
                }
                .buttonStyle(.plain)
                .help(L("이 글 듣기"))
                .accessibilityLabel(L("이 글 듣기"))
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 10)
        .background(QNColor.surface.opacity(0.7))
    }

    // MARK: - Title

    private var titleBlock: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                QNPill(text: CategoryCatalog.label(live.category))
                Text(live.author)
                    .font(QNFont.caption(11.5))
                    .foregroundStyle(QNColor.muted)
                Text("·")
                    .foregroundStyle(QNColor.faint)
                Text(QNFormat.shortDate(live.publishedAt))
                    .font(QNFont.caption(11.5))
                    .foregroundStyle(QNColor.muted)
                Spacer()
                if live.isPaid {
                    QNPill(text: L("미리보기"), color: QNColor.gold)
                }
                if live.isSample {
                    QNPill(text: L("예시"), color: QNColor.gold)
                }
            }

            ThreeLineTitle(
                japanese: live.title,
                pronunciation: live.middleLineText,
                meaning: live.titleMeaning,
                jpSize: 30,
                pronSize: 14,
                meaningSize: 14.5,
                spacing: 5,
                showFurigana: showsFurigana,
                meaningPending: live.titleMeaning.isEmpty,
                meaningPendingLabel: model.isPreparingArticle(live.id)
                    ? L("번역 중…")
                    : (model.isArticleTranslationFailed(live.id) ? L("번역 실패") : L("뜻 준비 중")),
                showPronunciation: showsMiddleLine,
                showMeaning: showsMeaning,
                spokenRange: titleSpokenRange
            )
        }
    }

    /// 본문 번역이 오래 걸릴 때 진행 중임을 분명히 보여 준다.
    /// 스피너만 두면 멈춘 것처럼 보이므로 기다리는 문장 수도 함께 적는다.
    private var helpPreparing: some View {
        let pending = model.bodyTranslationPendingCount(live.id)
        return HStack(spacing: 10) {
            ProgressView()
                .controlSize(.mini)
                .scaleEffect(0.75)
            VStack(alignment: .leading, spacing: 2) {
                Text(L("본문을 번역하고 있어요"))
                    .font(QNFont.caption(11.5).weight(.semibold))
                    .foregroundStyle(QNColor.textSoft)
                Text(pending > 0
                     ? L("문장 %d개의 뜻을 준비하고 있어요. 끝나는 대로 채워져요.", pending)
                     : L("문장 뜻을 준비하고 있어요. 끝나는 대로 채워져요."))
                    .font(QNFont.caption(10.5))
                    .foregroundStyle(QNColor.faint)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(
            RoundedRectangle(cornerRadius: QN.rMD, style: .continuous)
                .fill(QNColor.surface2.opacity(0.55))
        )
        .accessibilityElement(children: .combine)
        .accessibilityLabel(L("본문을 번역하고 있어요"))
    }

    /// 이 글의 언어 라우팅이 Apple Translation인지.
    private var liveUsesAppleTranslation: Bool {
        model.translationProvider(for: live.language)?.type == .appleFM
    }

    private var livePackState: TranslationPackState? {
        model.translationPackState(for: live.language)
    }

    /// Apple 라우트인데 언어팩이 아직 준비되지 않았는지. (확인 중 nil은 제외)
    private var liveApplePackMissing: Bool {
        guard liveUsesAppleTranslation else { return false }
        return livePackState == .needsDownload || livePackState == .unsupported
    }

    private func packStateNotice(_ state: TranslationPackState?) -> String {
        switch state {
        case .needsDownload:
            return L("Apple 번역 언어팩을 먼저 받아야 해요. 아래에서 바로 받을 수 있어요.")
        case .unsupported:
            return L("이 기기에서는 Apple 번역 언어팩을 쓸 수 없어요. 다른 번역 프로바이더를 선택해 주세요.")
        case .installed, .none:
            return L("Apple 번역 언어팩을 먼저 받아야 해요. 설정 > 번역 언어팩에서 받을 수 있어요.")
        }
    }

    /// 다운로드 진행/실패 안내. 성공하면 nil로 지운다.
    @ViewBuilder
    private var packProgressOrNotice: some View {
        if packDownloading {
            HStack(spacing: 6) {
                ProgressView().controlSize(.mini).scaleEffect(0.7)
                Text(L("언어팩을 다운로드하고 있어요"))
                    .font(QNFont.caption(10))
                    .foregroundStyle(QNColor.faint)
            }
        } else if let packNotice {
            Text(packNotice)
                .font(QNFont.caption(10))
                .foregroundStyle(QNColor.gold)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    /// 번역이 실패해 뜻이 비어 있을 때. 스피너를 계속 보여 주면 멈춘 것처럼
    /// 보이므로 실패를 분명히 밝히고 재시도 버튼을 제공한다.
    /// Apple 언어팩 미설치가 원인이면 재시도 대신 다운로드·게이트 안내를 보여 준다.
    private var helpFailed: some View {
        HStack(spacing: 10) {
            Image(systemName: "exclamationmark.triangle")
                .font(.system(size: 12))
                .foregroundStyle(QNColor.gold)
            VStack(alignment: .leading, spacing: 2) {
                Text(liveApplePackMissing
                     ? L("Apple 번역 언어팩이 필요해요")
                     : L("본문 번역에 실패했어요"))
                    .font(QNFont.caption(11.5).weight(.semibold))
                    .foregroundStyle(QNColor.textSoft)
                Text(liveApplePackMissing
                     ? (model.translationNotice ?? packStateNotice(livePackState))
                     : (model.translationNotice
                        ?? L("네트워크와 번역 서버 상태를 확인한 뒤 다시 시도해 주세요.")))
                    .font(QNFont.caption(10.5))
                    .foregroundStyle(QNColor.faint)
                if liveApplePackMissing {
                    packProgressOrNotice
                }
            }
            Spacer(minLength: 0)
            if liveApplePackMissing {
                if livePackState == .needsDownload {
                    Button(L("언어팩 받기")) {
                        startPackDownload(live.language)
                    }
                    .buttonStyle(.plain)
                    .font(QNFont.caption(11).weight(.semibold))
                    .foregroundStyle(QNColor.accent)
                    .disabled(packDownloading)
                } else {
                    Button(L("설정")) {
                        model.settingsPage = .language
                        openSettings()
                    }
                    .buttonStyle(.plain)
                    .font(QNFont.caption(11).weight(.semibold))
                    .foregroundStyle(QNColor.accent)
                }
            } else {
                Button(L("다시 시도")) {
                    model.retryBodyTranslation(live.id)
                }
                .buttonStyle(.plain)
                .font(QNFont.caption(11).weight(.semibold))
                .foregroundStyle(QNColor.accent)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(
            RoundedRectangle(cornerRadius: QN.rMD, style: .continuous)
                .fill(QNColor.gold.opacity(0.07))
        )
        .accessibilityElement(children: .combine)
        .accessibilityLabel(liveApplePackMissing
                            ? L("Apple 번역 언어팩이 필요해요. 언어팩 받기")
                            : L("본문 번역에 실패했어요. 다시 시도"))
    }

    private var translationNotice: some View {
        HStack(spacing: 8) {
            Image(systemName: "character.book.closed")
                .font(.system(size: 11))
                .foregroundStyle(QNColor.gold)
            Text(liveApplePackMissing
                 ? packStateNotice(livePackState)
                 : (model.translationNotice
                    ?? L("뜻 번역을 사용할 수 없어요. 설정에서 번역 프로바이더와 언어팩 상태를 확인해 주세요.")))
                .font(QNFont.caption(11.5))
                .foregroundStyle(QNColor.textSoft)
            Spacer()
            if livePackState == .needsDownload {
                Button(L("언어팩 받기")) {
                    startPackDownload(live.language)
                }
                .buttonStyle(.plain)
                .font(QNFont.caption(11).weight(.semibold))
                .foregroundStyle(QNColor.accent)
                .disabled(packDownloading)
            } else {
                Button(L("설정")) {
                    model.settingsPage = .language
                    openSettings()
                }
                .buttonStyle(.plain)
                .font(QNFont.caption(11).weight(.semibold))
                .foregroundStyle(QNColor.accent)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(
            RoundedRectangle(cornerRadius: QN.rMD, style: .continuous)
                .fill(QNColor.gold.opacity(0.09))
        )
    }

    // MARK: - Listen header

    private var listenHeader: some View {
        HStack(spacing: 10) {
            Button {
                if isPlayingArticle {
                    speech.stop()
                } else {
                    model.playArticle(live)
                }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: isPlayingArticle ? "pause.fill" : "play.fill")
                        .font(.system(size: 9, weight: .bold))
                    Text(isPlayingArticle ? L("멈추기") : L("이 글 듣기"))
                }
            }
            .buttonStyle(QNPrimaryButtonStyle())

            Menu {
                ForEach(rateOptions, id: \.self) { rate in
                    Button {
                        model.updateSettings {
                            if usesEdge {
                                $0.edgeRate = rate
                            } else {
                                $0.speechRate = rate
                            }
                        }
                    } label: {
                        if abs(displayRate - rate) < 0.01 {
                            Label(L("%.2f×", rate), systemImage: "checkmark")
                        } else {
                            Text(L("%.2f×", rate))
                        }
                    }
                }
            } label: {
                HStack(spacing: 4) {
                    Text(L("%.2f×", displayRate))
                    Text("·")
                    Text(voiceName)
                }
                .font(QNFont.caption(11.5))
                .foregroundStyle(QNColor.textSoft)
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .background(Capsule().fill(QNColor.surface2))
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()

            Text(L("단어를 누르면 그 단어만 · 도움 보기로 문장 전체"))
                .font(QNFont.caption(10.5))
                .foregroundStyle(QNColor.faint)

            Spacer()

            retranslateButton
        }
    }

    private var voiceName: String {
        if usesEdge {
            let id = live.language == .japanese
                ? model.settings.edgeJapaneseVoice
                : model.settings.edgeEnglishVoice
            return EdgeTTS.voices.first(where: { $0.id == id })?.name ?? L("Edge 음성")
        }
        if let id = model.settings.voiceIdentifier(for: live.language),
           let voice = AVSpeechSynthesisVoice(identifier: id) {
            return voice.name.replacingOccurrences(of: " (Enhanced)", with: "")
        }
        let needle = live.language == .japanese ? "kyoko" : "samantha"
        return AVSpeechSynthesisVoice.speechVoices().first(where: {
            $0.name.localizedCaseInsensitiveContains(needle)
        })?.name ?? L("시스템 음성")
    }

    private var usesEdge: Bool {
        model.settings.ttsEngine != .apple && EdgeTTS.isInstalled
    }

    private var displayRate: Double {
        usesEdge ? model.settings.edgeRate : model.settings.speechRate
    }

    private var rateOptions: [Double] {
        usesEdge ? [0.8, 1.0, 1.2] : [0.7, 0.85, 1.0]
    }

    // MARK: - Retranslate

    /// 이 글만 다른 번역 프로바이더·모델로 다시 번역한다. 설정의 언어별
    /// 경로는 건드리지 않고, 결과는 기존 제목·문장 캐시에 덮어쓴다.
    /// 비활성 사유(준비 중 / 프로바이더 없음 / Apple 언어팩 필요)를 툴팁에 표시한다.
    private var retranslateDisabled: Bool {
        model.isPreparingArticle(live.id)
            || model.translationProviders.enabledProviders.isEmpty
    }

    private var retranslateHelp: String {
        if model.isPreparingArticle(live.id) {
            return L("번역을 준비하고 있어요. 잠시만 기다려 주세요.")
        }
        if model.translationProviders.enabledProviders.isEmpty {
            return L("사용할 수 있는 번역 프로바이더가 없어요. 설정에서 프로바이더를 추가해 주세요.")
        }
        if liveApplePackMissing {
            return livePackState == .unsupported
                ? L("이 기기에서는 Apple 번역 언어팩을 쓸 수 없어요. 다른 번역 프로바이더를 선택해 주세요.")
                : L("Apple 번역 언어팩을 먼저 받아야 해요. 눌러서 언어팩을 받아 주세요.")
        }
        return L("다른 프로바이더·모델로 이 글을 다시 번역")
    }

    private var retranslateButton: some View {
        Button {
            openRetranslate()
        } label: {
            HStack(spacing: 4) {
                Image(systemName: "arrow.triangle.2.circlepath")
                    .font(.system(size: 9, weight: .semibold))
                Text(L("다시 번역"))
            }
            .font(QNFont.caption(11.5))
            .foregroundStyle(QNColor.textSoft)
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(Capsule().fill(QNColor.surface2))
        }
        .buttonStyle(.plain)
        .disabled(retranslateDisabled)
        .help(retranslateHelp)
        .popover(isPresented: $showingRetranslate, arrowEdge: .bottom) {
            retranslateForm
        }
    }

    /// 팝오버에서 고른 프로바이더가 Apple Translation인데 언어팩이 준비되지 않은 상태.
    private var retranslatePackMissing: Bool {
        guard retranslateProvider?.type == .appleFM else { return false }
        let state = model.translationPackState(for: live.language)
        return state == .needsDownload || state == .unsupported
    }

    private var retranslateForm: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(L("다시 번역"))
                .font(QNFont.caption(12.5).weight(.semibold))
                .foregroundStyle(QNColor.text)

            Text(L("이 글만 선택한 프로바이더·모델로 다시 번역해요. 읽기 설정은 바뀌지 않아요."))
                .font(QNFont.caption(10.5))
                .foregroundStyle(QNColor.faint)
                .fixedSize(horizontal: false, vertical: true)

            if retranslatePackMissing {
                retranslatePackPrompt
            }

            Picker(L("프로바이더"), selection: $retranslateProviderID) {
                ForEach(model.translationProviders.enabledProviders) { provider in
                    Text(provider.name).tag(provider.id)
                }
            }
            .onChange(of: retranslateProviderID) { _, _ in
                retranslateModel = ""
                loadRetranslateModels()
            }

            if retranslateSupportsModel {
                Picker(L("모델"), selection: $retranslateModel) {
                    Text(retranslateDefaultModelTitle).tag("")
                    ForEach(retranslateModelOptions, id: \.self) { name in
                        Text(name).tag(name)
                    }
                }
                if loadingRetranslateModels {
                    HStack(spacing: 6) {
                        ProgressView().controlSize(.mini).scaleEffect(0.7)
                        Text(L("모델 목록을 불러오는 중"))
                            .font(QNFont.caption(10))
                            .foregroundStyle(QNColor.faint)
                    }
                }
            }

            HStack(spacing: 8) {
                Spacer(minLength: 0)
                Button(L("취소")) {
                    showingRetranslate = false
                }
                .buttonStyle(.plain)
                .font(QNFont.caption(11.5))
                .foregroundStyle(QNColor.textSoft)

                Button(L("다시 번역")) {
                    showingRetranslate = false
                    model.retranslateArticle(
                        live.id,
                        providerID: retranslateProviderID,
                        model: retranslateModel
                    )
                }
                .buttonStyle(QNPrimaryButtonStyle())
                .disabled(retranslateProviderID.isEmpty || retranslatePackMissing)
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(16)
        .frame(width: 300)
    }

    /// `다시 번역` 팝오버에서 Apple 언어팩 다운로드를 바로 안내한다.
    private var retranslatePackPrompt: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 6) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 10))
                    .foregroundStyle(QNColor.gold)
                Text(packStateNotice(livePackState))
                    .font(QNFont.caption(10.5))
                    .foregroundStyle(QNColor.textSoft)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if livePackState == .needsDownload {
                Button(L("언어팩 받기")) {
                    startPackDownload(live.language)
                }
                .buttonStyle(QNSecondaryButtonStyle())
                .disabled(packDownloading)
            } else if livePackState == .unsupported {
                Button(L("설정에서 프로바이더 바꾸기")) {
                    showingRetranslate = false
                    model.settingsPage = .language
                    openSettings()
                }
                .buttonStyle(QNSecondaryButtonStyle())
            }
            packProgressOrNotice
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: QN.rSM, style: .continuous)
                .fill(QNColor.gold.opacity(0.08))
        )
    }

    private func startPackDownload(_ language: ContentLanguage) {
        packNotice = nil
        packRequestLanguage = language
        packDownloading = true
        var config = TranslationSession.Configuration(
            source: Locale.Language(identifier: language.translationSourceCode),
            target: Locale.Language(identifier: TranslationService.targetLocaleIdentifier)
        )
        config.invalidate()
        packConfiguration = config
    }

    @MainActor
    private func runPackDownload(session: TranslationSession) async {
        guard let language = packRequestLanguage else { return }
        do {
            try await session.prepareTranslation()
        } catch {
            // 시트가 먼저 닫히며 취소돼도 translationd가 백그라운드에서 계속 받을 수 있다.
        }
        guard !Task.isCancelled, packRequestLanguage == language else { return }
        await model.refreshTranslationSetup()
        guard !Task.isCancelled, packRequestLanguage == language else { return }
        if model.translationPackState(for: language) != .installed {
            // prepareTranslation()이 일찍 끝나거나 취소돼도 시스템 다운로드가 이어질 수 있어 잠시 지켜본다.
            let deadline = Date().addingTimeInterval(12)
            while Date() < deadline, !Task.isCancelled,
                  model.translationPackState(for: language) != .installed {
                try? await Task.sleep(nanoseconds: 1_500_000_000)
                if Task.isCancelled || packRequestLanguage != language { return }
                await model.refreshTranslationSetup()
            }
        }
        guard !Task.isCancelled, packRequestLanguage == language else { return }
        packDownloading = false
        packConfiguration = nil
        packRequestLanguage = nil
        let state = model.translationPackState(for: language)
        if state == .installed {
            packNotice = nil
            if wantsBodyHelp { model.retryBodyTranslation(live.id) }
        } else if state == .unsupported {
            packNotice = L("이 기기에서는 이 언어팩을 받을 수 없어요. 다른 번역 프로바이더를 선택해 주세요.")
        } else {
            packNotice = L("언어팩 다운로드가 아직 끝나지 않았어요. 시스템 창이 닫혔다면 다시 시도해 주세요. 다운로드가 계속 중이면 완료 후 자동으로 이어져요.")
        }
    }

    private var retranslateProvider: TranslationProvider? {
        model.translationProviders.providers.first { $0.id == retranslateProviderID }
    }

    /// 웹 번역 엔진은 모델을 고르지 않는다. 원격 모델형만 선택지를 보여 준다.
    private var retranslateSupportsModel: Bool {
        guard let type = retranslateProvider?.type else { return false }
        return type == .ollama || type == .openAICompatible
    }

    private var retranslateDefaultModelTitle: String {
        guard let provider = retranslateProvider else { return L("프로바이더 기본값") }
        return provider.model.isEmpty
            ? L("프로바이더 기본값")
            : L("기본값 · %@", provider.model)
    }

    /// 불러온 목록에 없는 현재 모델도 선택지에 남긴다.
    private var retranslateModelOptions: [String] {
        let current = retranslateModel.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !current.isEmpty, !retranslateModels.contains(current) else {
            return retranslateModels
        }
        return [current] + retranslateModels
    }

    private func openRetranslate() {
        let provider = model.translationProvider(for: live.language)
            ?? model.translationProviders.enabledProviders.first
        retranslateProviderID = provider?.id ?? ""
        // 언어별로 저장된 모델 재정의만 채운다. 없으면 ''(= 프로바이더 기본값).
        retranslateModel = model.translationProviders.route(for: live.language).model
        loadRetranslateModels()
        showingRetranslate = true
    }

    private func loadRetranslateModels() {
        guard retranslateSupportsModel, let provider = retranslateProvider else {
            retranslateModelRequest += 1
            loadingRetranslateModels = false
            retranslateModels = []
            return
        }
        retranslateModelRequest += 1
        let request = retranslateModelRequest
        loadingRetranslateModels = true
        Task {
            let result = await model.fetchModels(for: provider)
            // 그사이 다른 프로바이더를 골랐으면 이 결과는 버린다.
            guard request == retranslateModelRequest else { return }
            loadingRetranslateModels = false
            if case .success(let names) = result {
                retranslateModels = names
            }
        }
    }

    // MARK: - Sentences

    private var sentenceList: some View {
        // 문장 카드는 화면에 보이는 것만 만든다. eager VStack 은 모든 토큰의
        // 후리가나·툴팁을 한 번에 만들어 스크롤을 무겁게 했다.
        LazyVStack(spacing: 12) {
            ForEach(sentences) { sentence in
                SentenceCard(
                    articleID: live.id,
                    sentence: sentence,
                    idioms: sentenceIdioms[sentence.id] ?? [],
                    language: live.language,
                    showsFurigana: showsFurigana,
                    showsMiddleLine: showsMiddleLine,
                    showsMeaning: showsMeaning,
                    meaningPending: model.isPreparingArticle(live.id),
                    translationFailed: model.isArticleTranslationFailed(live.id),
                    newCharacters: model.recentlyNewCharacters,
                    currentSentenceID: speech.currentSentenceID,
                    isSpeaking: speech.isSpeaking,
                    spokenRange: speech.currentSentenceID == sentence.id ? speech.currentSpokenRange : nil,
                    onSelect: { select($0) },
                    onTogglePlay: {
                        if speech.currentSentenceID == sentence.id && speech.isSpeaking {
                            speech.stop()
                        } else {
                            model.playArticle(live, from: sentence)
                        }
                    }
                )
                .equatable()
                .id(sentence.id)
            }
        }
    }

    // MARK: - Summary & source

    private func readingSummary(stats: ReaderStats) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 7) {
                Image(systemName: stats.newlyMet.isEmpty ? "bookmark" : "sparkles")
                    .font(.system(size: 11))
                    .foregroundStyle(stats.newlyMet.isEmpty ? QNColor.muted : QNColor.gold)
                if stats.newlyMet.isEmpty {
                    Text(L("재생하거나 단어를 누르면 글자가 자동으로 담겨요."))
                        .font(QNFont.caption(11.5))
                        .foregroundStyle(QNColor.muted)
                } else {
                    Text(L("%@를 만났어요 · 점수는 없어요", stats.newlyMet.prefix(5).joined(separator: "·")))
                        .font(QNFont.caption(11.5).weight(.medium))
                        .foregroundStyle(QNColor.textSoft)
                }
                Spacer()
            }
            Text(L("이 글의 글자 %d개 중 %d개가 처음이었어요.", stats.characterCount, stats.newlyMet.count))
                .font(QNFont.caption(10.5))
                .foregroundStyle(QNColor.faint)
            HStack(spacing: 8) {
                Button(L("새 소식으로")) {
                    model.closeReader()
                }
                .buttonStyle(QNSecondaryButtonStyle())
                Button(L("이 글 듣기")) {
                    model.playArticle(live)
                }
                .buttonStyle(QNPrimaryButtonStyle())
            }
            .padding(.top, 3)
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: QN.rLG, style: .continuous)
                .fill(QNColor.surface)
        )
        .overlay(
            RoundedRectangle(cornerRadius: QN.rLG, style: .continuous)
                .strokeBorder(QNColor.line.opacity(0.7), lineWidth: 1)
        )
    }

    private var sourceFooter: some View {
        HStack(spacing: 8) {
            Image(systemName: "lock")
                .font(.system(size: 9))
            Text(L("본문은 개인 열람용으로만 캐시해요. 원문 링크와 글쓴이를 함께 표시합니다."))
                .font(QNFont.caption(10.5))
            Spacer()
            if let url = URL(string: live.url) {
                Link(L("%@에서 원문 보기 ↗", sourceHost), destination: url)
                    .font(QNFont.caption(10.5).weight(.medium))
                    .foregroundStyle(QNColor.accent)
            }
        }
        .foregroundStyle(QNColor.faint)
        .padding(.top, 4)
    }

    // MARK: - Right rail

    private func rightRail(stats: ReaderStats) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            QNCard(padding: 14) {
                VStack(alignment: .leading, spacing: 9) {
                    HStack {
                        Text(L("이 글에서"))
                            .font(QNFont.caption(11).weight(.semibold))
                            .foregroundStyle(QNColor.muted)
                        Spacer()
                        Text(L("아는 글자 %d / %d", stats.knownCount, stats.characterCount))
                            .font(.system(size: 10))
                            .foregroundStyle(QNColor.faint)
                    }
                    if stats.newlyMet.isEmpty {
                        Text(L("재생하거나 단어를 누르면 새로 만난 글자가 여기에 쌓여요."))
                            .font(QNFont.caption(11))
                            .foregroundStyle(QNColor.muted)
                            .fixedSize(horizontal: false, vertical: true)
                    } else {
                        FlowLayout(horizontalSpacing: 5, verticalSpacing: 5) {
                            ForEach(stats.newlyMet, id: \.self) { character in
                                VStack(spacing: 0) {
                                    Text(character)
                                        .font(.system(size: 15, weight: .medium))
                                        .foregroundStyle(QNColor.text)
                                    Text(MiniDictionary.characterReading(character))
                                        .font(.system(size: 8.5))
                                        .foregroundStyle(QNColor.muted)
                                }
                                .padding(.horizontal, 6)
                                .padding(.vertical, 3)
                                .background(
                                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                                        .fill(QNColor.gold.opacity(0.11))
                                )
                            }
                        }
                    }
                }
            }

            if !articleIdioms.isEmpty {
                idiomRailCard
            }

            QNCard(padding: 14) {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text(L("5% 미터"))
                            .font(QNFont.caption(11).weight(.semibold))
                            .foregroundStyle(QNColor.muted)
                        Spacer()
                        Text("\(overall.percent, specifier: "%.1f")%")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(QNColor.text)
                    }
                    QNMeter(value: overall.percent, height: 5)
                    Text(L("모은 글자 %d개 중 %d개를 알아요.", overall.collected, overall.known))
                        .font(QNFont.caption(10.5))
                        .foregroundStyle(QNColor.faint)
                }
            }

            QNCard(padding: 14) {
                VStack(alignment: .leading, spacing: 8) {
                    Text(L("이 글"))
                        .font(QNFont.caption(11).weight(.semibold))
                        .foregroundStyle(QNColor.muted)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    HStack(spacing: 6) {
                        QNRing(value: stats.percent, size: 40)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(L("서로 다른 글자 기준"))
                                .font(QNFont.caption(10.5))
                                .foregroundStyle(QNColor.textSoft)
                            Text(L("아는 글자 %d개", stats.knownCount))
                                .font(QNFont.caption(10))
                                .foregroundStyle(QNColor.faint)
                        }
                    }
                    if let url = URL(string: live.url) {
                        Link(destination: url) {
                            HStack(spacing: 4) {
                                Text(L("%@에서 열기", sourceHost))
                                Image(systemName: "arrow.up.right")
                                    .font(.system(size: 8))
                            }
                            .font(QNFont.caption(10.5).weight(.medium))
                            .foregroundStyle(QNColor.accent)
                        }
                    }
                    Text(live.author)
                        .font(QNFont.caption(10))
                        .foregroundStyle(QNColor.faint)
                }
            }

            if let next = model.nextArticle(after: live) {
                Button {
                    model.open(article: next)
                } label: {
                    QNCard(padding: 14) {
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text(L("다음 글"))
                                    .font(QNFont.caption(10.5).weight(.semibold))
                                    .foregroundStyle(QNColor.muted)
                                Spacer()
                                Image(systemName: "arrow.right")
                                    .font(.system(size: 9))
                                    .foregroundStyle(QNColor.faint)
                            }
                            Text(CategoryCatalog.label(next.category) + " · " + next.author)
                                .font(QNFont.caption(10))
                                .foregroundStyle(QNColor.faint)
                            Text(next.title)
                                .font(QNFont.jp(14, weight: .semibold))
                                .foregroundStyle(QNColor.text)
                                .lineLimit(2)
                            let nextMiddle = next.middleLineText
                            if !nextMiddle.isEmpty {
                                Text(nextMiddle)
                                    .font(QNFont.pron(10.5))
                                    .foregroundStyle(QNColor.jade)
                                    .lineLimit(1)
                            }
                        }
                    }
                }
                .buttonStyle(.plain)
            }
        }
    }

    /// 이 글에서 찾은 표현을 읽기·뜻과 함께 모아 보여 준다. 최대 8개.
    private var idiomRailCard: some View {
        QNCard(padding: 14) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text(L("이 글의 표현"))
                        .font(QNFont.caption(11).weight(.semibold))
                        .foregroundStyle(QNColor.muted)
                    Spacer()
                    Text(L("%d개", articleIdioms.count))
                        .font(.system(size: 10))
                        .foregroundStyle(QNColor.faint)
                }
                ForEach(articleIdioms.prefix(8)) { idiom in
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            Text(idiom.term)
                                .font(QNFont.jp(15, weight: .medium))
                                .foregroundStyle(QNColor.text)
                            if !idiom.reading.isEmpty {
                                Text(idiom.reading)
                                    .font(QNFont.pron(11))
                                    .foregroundStyle(QNColor.jade)
                            }
                        }
                        if !idiom.meaning.isEmpty {
                            Text(idiom.meaning)
                                .font(QNFont.caption(12))
                                .foregroundStyle(QNColor.textSoft)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                if articleIdioms.count > 8 {
                    Text(L("+%d개", articleIdioms.count - 8))
                        .font(QNFont.caption(10.5))
                        .foregroundStyle(QNColor.faint)
                }
            }
        }
    }

    // MARK: - Word selection

    private func select(_ token: Token) {
        selectedToken = token
        wordMeaning = live.language == .japanese ? MiniDictionary.meaning(for: token) : nil
        loadingMeaning = false
        model.recordCharacters(from: token.surface, articleID: live.id, reason: .wordTap)
        guard wordMeaning == nil else { return }
        loadingMeaning = true
        let articleID = live.id
        Task {
            let value = await model.tokenMeaning(token, articleID: articleID)
            guard selectedToken == token else { return }
            wordMeaning = value
            loadingMeaning = false
        }
    }
}

// MARK: - Sentence card

/// 문장 카드를 독립 뷰로 둔다. hover 상태가 카드 안에 머물러
/// 마우스가 문장을 지날 때마다 리더 전체를 다시 계산하지 않는다.
private struct SentenceCard: View, Equatable {
    let articleID: UUID
    let sentence: Sentence
    let idioms: [IdiomMatch]
    let language: ContentLanguage
    let showsFurigana: Bool
    let showsMiddleLine: Bool
    let showsMeaning: Bool
    let meaningPending: Bool
    let translationFailed: Bool
    let newCharacters: Set<String>
    let currentSentenceID: UUID?
    let isSpeaking: Bool
    /// 지금 읽는 단어의 `sentence.text` UTF-16 범위. 이 카드가 읽는 중일 때만 값이 있다.
    let spokenRange: NSRange?
    let onSelect: (Token) -> Void
    let onTogglePlay: () -> Void

    @State private var hovering = false

    /// 콜백은 비교하지 않는다. 글·문장이 바뀌면 아래 값이 달라져 새 콜백을 받는다.
    static func == (lhs: SentenceCard, rhs: SentenceCard) -> Bool {
        lhs.articleID == rhs.articleID
            && lhs.sentence == rhs.sentence
            && lhs.idioms == rhs.idioms
            && lhs.language == rhs.language
            && lhs.showsFurigana == rhs.showsFurigana
            && lhs.showsMiddleLine == rhs.showsMiddleLine
            && lhs.showsMeaning == rhs.showsMeaning
            && lhs.meaningPending == rhs.meaningPending
            && lhs.translationFailed == rhs.translationFailed
            && lhs.newCharacters == rhs.newCharacters
            && lhs.currentSentenceID == rhs.currentSentenceID
            && lhs.isSpeaking == rhs.isSpeaking
            && lhs.spokenRange == rhs.spokenRange
    }

    private var isCurrent: Bool { currentSentenceID == sentence.id }
    private var isPlaying: Bool { isSpeaking && isCurrent }

    /// 발화 범위와 겹치는 토큰 인덱스. 읽는 중이 아니면 빈 집합이다.
    private var spokenTokenOffsets: Set<Int> {
        guard isSpeaking, let spokenRange, spokenRange.length > 0 else { return [] }
        let ranges = SpeechCueMapper.tokenRanges(in: sentence.text, tokens: sentence.tokens)
        var offsets: Set<Int> = []
        for (offset, range) in ranges.enumerated() {
            guard range.length > 0 else { continue }
            if NSIntersectionRange(range, spokenRange).length > 0 {
                offsets.insert(offset)
            }
        }
        return offsets
    }

    var body: some View {
        let spokenTokens = spokenTokenOffsets
        VStack(alignment: .leading, spacing: 8) {
            FlowLayout(horizontalSpacing: 1, verticalSpacing: 8) {
                ForEach(Array(sentence.tokens.enumerated()), id: \.offset) { offset, token in
                    TokenChip(
                        token: token,
                        size: 20,
                        showFurigana: showsFurigana,
                        highlightNew: language == .japanese && token.surface.unicodeScalars.contains { scalar in
                            newCharacters.contains(String(Character(scalar)))
                        },
                        highlightSpoken: spokenTokens.contains(offset),
                        onTap: {
                            onSelect(token)
                        }
                    )
                }
            }

            if !idioms.isEmpty {
                FlowLayout(horizontalSpacing: 6, verticalSpacing: 6) {
                    ForEach(idioms) { match in
                        IdiomStaticChip(match: match)
                    }
                }
            }

            if showsMiddleLine {
                let middle = sentence.middleLineText(language: language)
                if !middle.isEmpty {
                    Text(middle)
                        .font(QNFont.pron(12.5))
                        .foregroundStyle(QNColor.jade)
                        .fixedSize(horizontal: false, vertical: true)
                        .textSelection(.enabled)
                }
            }

            if showsMeaning {
                Text(sentence.meaning.isEmpty
                     ? (meaningPending
                        ? L("번역 중…")
                        : (translationFailed ? L("번역 실패") : L("뜻 준비 중")))
                     : sentence.meaning)
                    .font(QNFont.meaning(13.5))
                    .foregroundStyle(sentence.meaning.isEmpty ? QNColor.faint : QNColor.textSoft)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: QN.rXL, style: .continuous)
                .fill(isCurrent ? QNColor.accent.opacity(0.055) : (hovering ? QNColor.surface2.opacity(0.55) : QNColor.surface))
        )
        .overlay(
            RoundedRectangle(cornerRadius: QN.rXL, style: .continuous)
                .strokeBorder(isCurrent ? QNColor.accent.opacity(0.24) : QNColor.line.opacity(0.65), lineWidth: 1)
        )
        .overlay(alignment: .topTrailing) {
            Button(action: onTogglePlay) {
                Image(systemName: isPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: 8.5, weight: .semibold))
                    .foregroundStyle(isCurrent ? QNColor.accentInk : QNColor.muted)
                    .frame(width: 22, height: 22)
                    .background(
                        Circle().fill(isCurrent ? QNColor.accent : QNColor.surface2)
                    )
            }
            .buttonStyle(.plain)
            .padding(10)
            .opacity(hovering || isCurrent ? 1 : 0)
            .help(L("이 문장 듣기"))
            .accessibilityLabel(L("이 문장 듣기"))
        }
        .onHover { hovering = $0 }
    }
}

/// 본문에서 찾은 표현을 알려 주는 정적 칩. 탭 동작은 없다.
private struct IdiomStaticChip: View {
    let match: IdiomMatch

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 5) {
            Text(match.idiom.term)
                .font(QNFont.jp(12.5, weight: .medium))
                .foregroundStyle(QNColor.jade)
            if !match.idiom.meaning.isEmpty {
                Text(match.idiom.meaning)
                    .font(QNFont.caption(10.5))
                    .foregroundStyle(QNColor.textSoft)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
        .background(Capsule(style: .continuous).fill(QNColor.jadeSoft))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: accessibilityText))
    }

    private var accessibilityText: String {
        let reading = match.idiom.reading.isEmpty ? "" : " (\(match.idiom.reading))"
        return "\(match.idiom.term)\(reading) — \(match.idiom.meaning)"
    }
}

// MARK: - Word card

private struct WordCard: View {
    let token: Token
    let reading: String
    let meaning: String?
    let loading: Bool
    /// 일본어 단어에만 후리가나를 붙인다. 영어 단어에 일본어 토크나이저를
    /// 적용하면 라틴 문자의 발음을 히라가나로 만들어 잘못 표시된다.
    let showRuby: Bool
    var onSpeak: () -> Void
    var onSave: () -> Void
    var onClose: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(L("단어"))
                    .font(QNFont.caption(10.5).weight(.semibold))
                    .foregroundStyle(QNColor.muted)
                Spacer()
                Button(action: onClose) {
                    Image(systemName: "xmark")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(QNColor.muted)
                        .frame(width: 20, height: 20)
                        .background(Circle().fill(QNColor.surface2))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(L("닫기"))
            }

            RubyText(text: token.surface, size: 24, weight: .semibold, showRuby: showRuby)
                .fixedSize(horizontal: false, vertical: true)

            HStack(spacing: 5) {
                if !reading.isEmpty, reading != token.surface {
                    Text(reading)
                        .font(QNFont.pron(13))
                        .foregroundStyle(QNColor.jade)
                    Text("·")
                        .foregroundStyle(QNColor.faint)
                }
                Text(meaning ?? (loading ? L("뜻 준비 중") : L("뜻을 찾지 못했어요")))
                    .font(QNFont.meaning(13))
                    .foregroundStyle(meaning == nil ? QNColor.faint : QNColor.textSoft)
                if loading {
                    ProgressView()
                        .controlSize(.mini)
                        .scaleEffect(0.6)
                }
            }
            .fixedSize(horizontal: false, vertical: true)

            HStack(spacing: 7) {
                Button(action: onSpeak) {
                    HStack(spacing: 4) {
                        Image(systemName: "speaker.wave.2.fill")
                            .font(.system(size: 9))
                        Text(L("듣기"))
                    }
                }
                .buttonStyle(QNSecondaryButtonStyle())

                Button(action: onSave) {
                    HStack(spacing: 4) {
                        Image(systemName: "bookmark")
                            .font(.system(size: 9))
                        Text(L("단어장에 담기"))
                    }
                }
                .buttonStyle(QNPrimaryButtonStyle())
            }
            .padding(.top, 2)
        }
        .padding(16)
        .frame(width: 320, alignment: .leading)
        .background(
            ZStack {
                VisualEffectView(material: .popover, blending: .withinWindow)
                QNColor.surface.opacity(0.9)
            }
        )
        .clipShape(RoundedRectangle(cornerRadius: QN.rLG, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: QN.rLG, style: .continuous)
                .strokeBorder(QNColor.line, lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.16), radius: 24, y: 10)
    }
}

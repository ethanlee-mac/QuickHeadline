import SwiftUI
import AppKit
import Translation
import QuickHeadlineCore

/// 첫 실행 번역 게이트 — 필요한 Apple Translation 언어팩이 준비되기 전에는
/// 앱을 사용할 수 없도록 안내하고, 시스템 다운로드 시트로 내려받게 한다.
struct TranslationSetupGateView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.openSettings) private var openSettings

    @State private var configuration: TranslationSession.Configuration?
    @State private var queue: [ContentLanguage] = []
    @State private var activeLanguage: ContentLanguage?
    @State private var isDownloading = false
    @State private var isManualRecheck = false
    @State private var notice: String?

    private var requiredPacks: [ContentLanguage] { model.requiredTranslationPacks }

    private var hasUnsupported: Bool {
        requiredPacks.contains { model.translationPackState(for: $0) == .unsupported }
    }

    private var canStartDownload: Bool {
        !isDownloading
            && !isManualRecheck
            && requiredPacks.contains { model.translationPackState(for: $0) == .needsDownload }
    }

    var body: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 0)
            VStack(alignment: .leading, spacing: QN.s5) {
                header
                languageList
                if isDownloading {
                    progressBox
                } else if let notice {
                    noticeBox(notice)
                }
                actions
                footerHint
            }
            .padding(28)
            .frame(maxWidth: 560, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: QN.rXL, style: .continuous)
                    .fill(QNColor.surface)
            )
            .overlay(
                RoundedRectangle(cornerRadius: QN.rXL, style: .continuous)
                    .strokeBorder(QNColor.line.opacity(0.8), lineWidth: 1)
            )
            .shadow(color: .black.opacity(0.07), radius: 26, y: 10)
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(QN.s6)
        .background(QNColor.bg.ignoresSafeArea())
        .translationTask(configuration) { session in
            await runDownload(session: session)
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            recheck()
        }
        .onChange(of: model.translationPackStates) { _, _ in
            advanceIfNeeded()
        }
        .task {
            await poll()
        }
        .animation(.easeOut(duration: 0.2), value: isDownloading)
        .animation(.easeOut(duration: 0.2), value: notice)
        .animation(.easeOut(duration: 0.2), value: activeLanguage)
        .animation(.easeOut(duration: 0.2), value: model.translationPackStates)
    }

    // MARK: - Sections

    private var header: some View {
        HStack(alignment: .top, spacing: QN.s4) {
            ZStack {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(QNColor.accentSoft)
                Image(systemName: "character.book.closed")
                    .font(.system(size: 22, weight: .medium))
                    .foregroundStyle(QNColor.accent)
            }
            .frame(width: 48, height: 48)

            VStack(alignment: .leading, spacing: 6) {
                Text(L("처음 한 번, 번역 언어팩을 준비할게요"))
                    .font(QNFont.title(20))
                    .foregroundStyle(QNColor.text)
                Text(L("읽고 싶은 언어의 글을 한국어로 번역하려면 Apple 번역 언어팩이 필요해요. 준비가 끝나면 바로 시작할게요."))
                    .font(QNFont.body(13.5))
                    .foregroundStyle(QNColor.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var languageList: some View {
        VStack(spacing: 0) {
            ForEach(requiredPacks) { language in
                HStack(spacing: 10) {
                    Text(language.shortLabel)
                        .font(QNFont.body(14).weight(.medium))
                        .foregroundStyle(QNColor.text)
                    Image(systemName: "arrow.right")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(QNColor.faint)
                    Text(L("한국어"))
                        .font(QNFont.body(14))
                        .foregroundStyle(QNColor.textSoft)
                    Spacer(minLength: 8)
                    if isDownloading && activeLanguage == language {
                        ProgressView()
                            .controlSize(.small)
                    }
                    statusPill(for: language)
                }
                .padding(.vertical, 11)

                if language != requiredPacks.last {
                    Divider()
                        .overlay(QNColor.line.opacity(0.7))
                }
            }
        }
        .padding(.horizontal, 14)
        .background(
            RoundedRectangle(cornerRadius: QN.rMD, style: .continuous)
                .fill(QNColor.surface2.opacity(0.65))
        )
    }

    @ViewBuilder
    private func statusPill(for language: ContentLanguage) -> some View {
        switch model.translationPackState(for: language) {
        case .installed:
            QNPill(text: L("준비됨"), color: QNColor.jade)
        case .needsDownload:
            QNPill(text: L("다운로드 필요"), color: QNColor.gold)
        case .unsupported:
            QNPill(text: L("지원 안 됨"), color: QNColor.danger)
        case .none:
            QNPill(text: L("확인 중"), color: QNColor.muted)
        }
    }

    private var progressBox: some View {
        HStack(alignment: .top, spacing: 10) {
            ProgressView()
                .controlSize(.small)
                .padding(.top, 1)
            VStack(alignment: .leading, spacing: 2) {
                Text(L("언어팩을 다운로드하고 있어요"))
                    .font(QNFont.caption(12).weight(.semibold))
                    .foregroundStyle(QNColor.text)
                Text(L("시스템 창이 보이면 다운로드를 허용해 주세요. 끝나면 자동으로 이어져요."))
                    .font(QNFont.caption(11))
                    .foregroundStyle(QNColor.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: QN.rMD, style: .continuous)
                .fill(QNColor.accentSoft.opacity(0.6))
        )
        .accessibilityElement(children: .combine)
    }

    private func noticeBox(_ text: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: hasUnsupported ? "info.circle" : "exclamationmark.triangle")
                .font(.system(size: 11, weight: .semibold))
                .padding(.top, 1)
            Text(text)
                .font(QNFont.caption(12))
                .fixedSize(horizontal: false, vertical: true)
        }
        .foregroundStyle(hasUnsupported ? QNColor.gold : QNColor.gold)
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: QN.rMD, style: .continuous)
                .fill(QNColor.goldSoft)
        )
    }

    private var actions: some View {
        VStack(spacing: 10) {
            if hasUnsupported {
                noticeBox(L("이 기기에서는 Apple 번역을 쓸 수 없는 언어가 있어요. 설정 > 언어에서 다른 번역 프로바이더를 선택하면 Apple 언어팩 없이 바로 시작할 수 있어요."))
                Button {
                    openLanguageSettings()
                } label: {
                    Text(L("번역 설정 열기"))
                }
                .buttonStyle(QNPrimaryButtonStyle(fullWidth: true))
            } else {
                Button {
                    startDownload()
                } label: {
                    HStack(spacing: 8) {
                        if isDownloading {
                            ProgressView()
                                .controlSize(.small)
                                .tint(QNColor.accentInk)
                        }
                        Text(isDownloading
                            ? L("언어팩 다운로드 중")
                            : L("번역 언어팩 받기"))
                    }
                }
                .buttonStyle(QNPrimaryButtonStyle(fullWidth: true))
                .disabled(!canStartDownload)

                Button {
                    recheck(showFeedback: true)
                } label: {
                    HStack(spacing: 6) {
                        if isManualRecheck {
                            ProgressView()
                                .controlSize(.mini)
                        }
                        Text(L("다시 확인"))
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(QNSecondaryButtonStyle(fullWidth: true))
                .disabled(isManualRecheck)
            }
        }
    }

    private var footerHint: some View {
        Text(L("시스템 설정 > 일반 > 언어 및 지역 > 번역에서도 받을 수 있어요. 다운로드가 끝나면 자동으로 이어집니다."))
            .font(QNFont.caption(11.5))
            .foregroundStyle(QNColor.muted)
            .fixedSize(horizontal: false, vertical: true)
    }

    // MARK: - Actions

    private func openLanguageSettings() {
        model.settingsPage = .language
        openSettings()
    }

    private func recheck(showFeedback: Bool = false) {
        guard !isManualRecheck else { return }
        if showFeedback { isManualRecheck = true }
        Task {
            await model.refreshTranslationSetup()
            if showFeedback {
                // 짧게라도 눌림 피드백이 보이도록 최소 표시 시간을 둔다.
                try? await Task.sleep(nanoseconds: 300_000_000)
                isManualRecheck = false
            }
            advanceIfNeeded()
            if showFeedback, !model.translationSetupReady, !isDownloading {
                notice = L("아직 언어팩이 준비되지 않았어요. 다운로드가 진행 중이면 완료 후 자동으로 이어져요.")
            }
        }
    }

    /// 다운로드 중에도 상태를 계속 새로 읽어, 백그라운드 다운로드가 끝나면 자동으로 통과한다.
    private func poll() async {
        while !Task.isCancelled {
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            if Task.isCancelled { break }
            guard !model.isCheckingTranslationSetup else { continue }
            await model.refreshTranslationSetup()
            advanceIfNeeded()
        }
    }

    private func startDownload() {
        let missing = requiredPacks.filter { model.translationPackState(for: $0) == .needsDownload }
        guard !missing.isEmpty else {
            recheck(showFeedback: true)
            return
        }
        notice = nil
        queue = missing
        isDownloading = true
        downloadNext()
    }

    @MainActor
    private func finishDownloading() {
        isDownloading = false
        activeLanguage = nil
        configuration = nil
    }

    /// 현재 언어의 설치가 확인되면 다음 언어로 넘어가거나 게이트 상태를 정리한다.
    @MainActor
    private func advanceIfNeeded() {
        if model.translationSetupReady {
            if isDownloading || configuration != nil {
                finishDownloading()
            }
            queue.removeAll()
            notice = nil
            return
        }
        guard isDownloading, let active = activeLanguage else { return }
        switch model.translationPackState(for: active) {
        case .installed:
            downloadNext()
        case .unsupported:
            finishDownloading()
            queue.removeAll()
            notice = L("이 기기에서는 이 언어팩을 받을 수 없어요. 설정 > 언어에서 다른 번역 프로바이더를 선택해 주세요.")
        case .needsDownload, .none:
            break
        }
    }

    @MainActor
    private func downloadNext() {
        guard !queue.isEmpty else {
            finishDownloading()
            if !model.translationSetupReady {
                notice = L("아직 언어팩이 준비되지 않았어요. 다운로드가 진행 중이면 완료 후 자동으로 이어져요.")
            }
            return
        }
        let next = queue.removeFirst()
        activeLanguage = next
        var config = TranslationSession.Configuration(
            source: Locale.Language(identifier: next.translationSourceCode),
            target: Locale.Language(identifier: TranslationService.targetLocaleIdentifier)
        )
        // 같은 언어를 다시 시도할 때도 새 작업으로 인식되도록 버전을 올린다.
        config.invalidate()
        configuration = config
    }

    @MainActor
    private func runDownload(session: TranslationSession) async {
        guard let language = activeLanguage else { return }
        do {
            try await session.prepareTranslation()
        } catch {
            // 시트가 먼저 닫히며 취소돼도 translationd가 백그라운드에서 계속 받을 수 있다.
        }
        guard !Task.isCancelled, activeLanguage == language else { return }
        await model.refreshTranslationSetup()
        guard !Task.isCancelled, activeLanguage == language else { return }
        advanceIfNeeded()
        guard activeLanguage == language, isDownloading else { return }

        // prepareTranslation()이 일찍 끝나거나 취소돼도 시스템 다운로드가 이어질 수 있어
        // 잠시 상태를 지켜본다. 그래도 미설치면 진행 표시를 멈추고 재시도를 안내한다.
        // 게이트의 주기 폴링은 계속 돌므로 다운로드가 끝나면 자동으로 통과한다.
        let deadline = Date().addingTimeInterval(12)
        while Date() < deadline, !Task.isCancelled {
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            if Task.isCancelled || activeLanguage != language { return }
            await model.refreshTranslationSetup()
            if Task.isCancelled || activeLanguage != language { return }
            advanceIfNeeded()
            if activeLanguage != language || !isDownloading { return }
        }
        guard !Task.isCancelled, activeLanguage == language else { return }
        let state = model.translationPackState(for: language)
        finishDownloading()
        queue.removeAll()
        if state == .unsupported {
            notice = L("이 기기에서는 이 언어팩을 받을 수 없어요. 설정 > 언어에서 다른 번역 프로바이더를 선택해 주세요.")
        } else {
            notice = L("언어팩 다운로드가 아직 끝나지 않았어요. 시스템 창이 닫혔다면 다시 시도해 주세요. 다운로드가 계속 중이면 완료 후 자동으로 이어져요.")
        }
    }
}

/// 앱 시작 직후 번역 준비 상태를 확인하는 동안 보여 주는 화면.
struct TranslationSetupCheckingView: View {
    var body: some View {
        VStack(spacing: 14) {
            ProgressView()
                .controlSize(.small)
            Text(L("번역 준비 상태를 확인하고 있어요"))
                .font(QNFont.body(13.5))
                .foregroundStyle(QNColor.muted)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(QNColor.bg.ignoresSafeArea())
    }
}

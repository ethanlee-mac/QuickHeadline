import SwiftUI
import AppKit
import Translation
import QuickHeadlineCore

/// 세그먼트 컨트롤을 설정 행의 오른쪽 컬럼 끝에 맞춘다.
/// Picker는 고유 폭을 유지하고, 남는 공간은 앞쪽 Spacer가 가져간다.
private struct TrailingSegmented: ViewModifier {
    let width: CGFloat

    func body(content: Content) -> some View {
        HStack(spacing: 0) {
            Spacer(minLength: 0)
            content.fixedSize()
        }
        .frame(width: width, alignment: .trailing)
    }
}

struct SettingsScreen: View {
    @EnvironmentObject private var model: AppModel
    @ObservedObject private var usage = TranslationUsageStore.shared

    @State private var confirmingReset = false
    @State private var showingUpdateSheet = false
    @State private var editingProvider: TranslationProvider?
    @State private var confirmingRetranslate = false
    @State private var retranslateLanguage: ContentLanguage?
    @State private var edgeCache = EdgeTTSCache.info()
    @State private var routeModels: [String: [String]] = [:]
    @State private var loadingRouteLanguages: Set<ContentLanguage> = []
    @State private var packConfiguration: TranslationSession.Configuration?
    @State private var packRequestLanguage: ContentLanguage?
    @State private var packDownloading = false
    @State private var packNotice: String?

    /// 오른쪽 컨트롤은 모든 설정 페이지에서 같은 폭·같은 오른쪽 끝을 쓴다.
    private let controlWidth: CGFloat = 260

    private var page: SettingsPage { model.settingsPage }

    var body: some View {
        HStack(spacing: 0) {
            pageList
                .frame(width: 196)
            Rectangle().fill(QNColor.line).frame(width: 1)
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    pageHeader
                    switch page {
                    case .general: generalPage
                    case .language: languagePage
                    case .exposure: exposurePage
                    case .categories: categoriesPage
                    case .reading: readingPage
                    case .collection: collectionPage
                    case .sources: sourcesPage
                    }
                    Spacer(minLength: 20)
                }
                .padding(.horizontal, 26)
                .padding(.top, 24)
                .padding(.bottom, 40)
                .frame(maxWidth: 760, alignment: .leading)
            }
        }
        .background(QNColor.bg)
        .frame(minWidth: 940, minHeight: 620)
        .onAppear {
            edgeCache = EdgeTTSCache.info()
            // 메뉴 막대 전용(.accessory)일 때도 설정 창이 앞으로 오도록.
            NSApp.activate(ignoringOtherApps: true)
        }
        .alert(L("온보딩을 다시 볼까요?"), isPresented: $confirmingReset) {
            Button(L("취소"), role: .cancel) {}
            Button(L("다시 보기"), role: .destructive) {
                model.updateSettings { $0.hasOnboarded = false }
            }
        } message: {
            Text(L("모은 글과 글자는 그대로 남아요. 관심사와 노출 리듬만 다시 고릅니다."))
        }
        .sheet(isPresented: $showingUpdateSheet) {
            if let update = model.availableUpdate {
                UpdateNotesSheet(
                    update: update,
                    onOpenRelease: { model.openReleasePage(update) }
                )
            }
        }
        .translationTask(packConfiguration) { session in
            await runPackDownload(session: session)
        }
    }

    // MARK: - Side list

    private var pageList: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(L("설정"))
                .font(QNFont.title(18))
                .foregroundStyle(QNColor.text)
                .padding(.horizontal, 18)
                .padding(.top, 22)
                .padding(.bottom, 14)

            VStack(spacing: 2) {
                ForEach(SettingsPage.allCases) { item in
                    Button {
                        model.settingsPage = item
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: item.symbol)
                                .font(.system(size: 11, weight: .medium))
                                .frame(width: 16)
                            Text(item.title)
                                .font(QNFont.body(12.5).weight(page == item ? .semibold : .regular))
                            Spacer()
                        }
                        .foregroundStyle(page == item ? QNColor.text : QNColor.textSoft)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 7)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(
                            RoundedRectangle(cornerRadius: QN.rSM, style: .continuous)
                                .fill(page == item ? QNColor.surface2 : Color.clear)
                        )
                        .contentShape(RoundedRectangle(cornerRadius: QN.rSM, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 10)

            Spacer()

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 5) {
                    Image(systemName: "checkmark.seal")
                        .font(.system(size: 9))
                    Text(L("알림 센터를 쓰지 않아요"))
                        .font(QNFont.caption(9.5))
                }
                .foregroundStyle(QNColor.faint)
                Text(L("본문은 이 Mac에만 저장돼요."))
                    .font(QNFont.caption(9.5))
                    .foregroundStyle(QNColor.faint)
            }
            .padding(.horizontal, 18)
            .padding(.bottom, 18)
        }
        .background(QNColor.surface.opacity(0.45))
    }

    // MARK: - Header

    private var pageHeader: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 3) {
                Text(page.title)
                    .font(QNFont.display(23))
                    .foregroundStyle(QNColor.text)
                Text(headerDetail)
                    .font(QNFont.caption(11.5))
                    .foregroundStyle(QNColor.muted)
            }
            Spacer()
            statusBadge
        }
    }

    private var headerDetail: String {
        switch page {
        case .general: return L("앱 정보와 조용한 기본값을 확인해요.")
        case .language: return L("읽을 언어와 언어별 번역 엔진을 정해요.")
        case .exposure: return L("얼마나 자주, 어떤 언어로 보여줄지 정해요.")
        case .categories: return L("이 주제의 글만 모아요.")
        case .reading: return L("표시 형식과 읽어주기를 정해요.")
        case .collection: return L("새 글 확인과 보관 방식을 정해요.")
        case .sources: return L("공개 RSS와 기사만, 하나의 큐로 천천히 확인해요.")
        }
    }

    private var statusBadge: some View {
        HStack(spacing: 5) {
            Circle()
                .fill(model.isPaused || model.isSnoozed ? QNColor.faint : QNColor.jade)
                .frame(width: 5, height: 5)
            Text(model.statusText)
                .font(QNFont.caption(10.5))
                .foregroundStyle(QNColor.muted)
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 4)
        .background(Capsule().fill(QNColor.surface2))
    }

    // MARK: - General

    private var generalPage: some View {
        VStack(alignment: .leading, spacing: 14) {
            card(title: L("상태"), detail: L("다음 소식 %@", model.nextExposureText)) {
                VStack(alignment: .leading, spacing: 7) {
                    infoRow(L("조용한 시간"), value: model.settings.quietHoursEnabled ? "\(hourLabel(model.settings.quietStartHour))–\(hourLabel(model.settings.quietEndHour))" : L("꺼짐"))
                    infoRow(L("수집"), value: model.isCollecting ? L("모으는 중") : L("다음 확인 %@", model.nextCollectionText))
                    infoRow(L("본문 캐시"), value: cacheSizeText)
                    infoRow(L("AI 호출"), value: L("오늘 %d건", usage.todayTotals.calls))
                }
            }

            updateCard

            card(title: L("앱 동작"), detail: L("Dock·로그인·시작")) {
                VStack(spacing: 6) {
                    toggleRow(
                        L("Dock에 아이콘 보이기"),
                        detail: L("끄면 메뉴 막대에만 상주해요"),
                        isOn: binding(\.showInDock)
                    )
                    toggleRow(
                        L("로그인 시 자동 시작"),
                        detail: L("Mac에 로그인하면 조용히 시작해요"),
                        isOn: loginItemBinding
                    )
                    toggleRow(
                        L("앱 시작 시 메인 창 열기"),
                        detail: L("끄면 메뉴 막대에서만 시작해요"),
                        isOn: binding(\.openMainWindowAtLaunch)
                    )
                    if let notice = model.loginItemNotice {
                        Label(notice, systemImage: "exclamationmark.triangle.fill")
                            .font(QNFont.caption(10))
                            .foregroundStyle(QNColor.gold)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.top, 4)
                    }
                }
            }

            card(title: L("조용한 기본값"), detail: L("알림·배지·점수·강제 알림 없음")) {
                VStack(alignment: .leading, spacing: 6) {
                    bullet(L("메뉴바에만 상주해요. 앱 창을 닫아도 계속돼요."))
                    bullet(L("새 글은 알림 센터가 아니라 화면 위 헤드라인 카드로만 나타나요."))
                    bullet(L("읽지 않아도 글을 삭제하지 않아요. 오래된 본문만 정리해요."))
                    bullet(L("글자는 재생하거나 단어를 누를 때만 자동으로 담겨요."))
                    bullet(L("note.com의 공개 RSS와 공개 기사만 읽어요. /api·/search는 쓰지 않아요."))
                }
            }

            card(title: L("데이터"), detail: L("이 Mac 안에서만")) {
                HStack(spacing: 8) {
                    Button(L("본문 캐시 비우기")) {
                        model.clearBodyCache()
                    }
                    .buttonStyle(QNSecondaryButtonStyle())

                    Button(L("온보딩 다시 보기")) {
                        confirmingReset = true
                    }
                    .buttonStyle(QNSecondaryButtonStyle())

                    Spacer()

                    Button(L("지금 저장")) {
                        model.saveNow()
                        model.showToast(L("저장했어요"))
                    }
                    .buttonStyle(QNSecondaryButtonStyle())
                }
                Text(L("저장 위치: ~/Library/Application Support/QuickHeadline/data.json"))
                    .font(QNFont.caption(10))
                    .foregroundStyle(QNColor.faint)
                    .padding(.top, 7)
            }

            card(title: L("정보"), detail: "MIT License") {
                VStack(alignment: .leading, spacing: 5) {
                    Text("QuickHeadline 0.1.0")
                        .font(QNFont.body(12))
                        .foregroundStyle(QNColor.textSoft)
                    Text(L("macOS 26 이상 · Apple Silicon · 외부 수집 라이브러리 없음"))
                        .font(QNFont.caption(10.5))
                        .foregroundStyle(QNColor.faint)
                    Text(L("© 2026 Borasarang. 모든 앱 스토어에 배포하지 않아요."))
                        .font(QNFont.caption(10.5))
                        .foregroundStyle(QNColor.faint)
                }
            }
        }
    }

    // MARK: - Update

    private var updateCard: some View {
        card(title: L("업데이트"), detail: L("GitHub Releases")) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    Text("QuickHeadline \(model.currentVersion)")
                        .font(QNFont.body(12))
                        .foregroundStyle(QNColor.textSoft)
                    Spacer(minLength: 8)
                    updateStatusView
                }

                labeledRow(
                    L("확인 주기"),
                    detail: L("새 버전이 있으면 메뉴 막대에 표시해요")
                ) {
                    menuControl(title: updateFrequencyLabel(model.settings.updateCheckFrequency)) {
                        ForEach(UpdateCheckFrequency.allCases) { frequency in
                            Button {
                                model.updateSettings { $0.updateCheckFrequency = frequency }
                            } label: {
                                if model.settings.updateCheckFrequency == frequency {
                                    Label(updateFrequencyLabel(frequency), systemImage: "checkmark")
                                } else {
                                    Text(updateFrequencyLabel(frequency))
                                }
                            }
                        }
                    }
                }

                HStack {
                    Button(L("지금 확인")) {
                        Task { await model.checkForUpdate() }
                    }
                    .buttonStyle(QNSecondaryButtonStyle())
                    .disabled(model.updateState == .checking)

                    Spacer()
                }
            }
        }
    }

    @ViewBuilder
    private var updateStatusView: some View {
        switch model.updateState {
        case .idle:
            Text(L("아직 확인하지 않았어요"))
                .font(QNFont.caption(10.5))
                .foregroundStyle(QNColor.faint)
        case .checking:
            HStack(spacing: 5) {
                ProgressView()
                    .controlSize(.small)
                    .scaleEffect(0.7)
                Text(L("확인 중…"))
                    .font(QNFont.caption(10.5))
                    .foregroundStyle(QNColor.muted)
            }
        case .upToDate:
            Label(L("최신 버전을 쓰고 있어요"), systemImage: "checkmark.circle.fill")
                .font(QNFont.caption(10.5))
                .foregroundStyle(QNColor.jade)
        case .updateAvailable(let update):
            Button {
                showingUpdateSheet = true
            } label: {
                Label(L("%@ 사용 가능", update.version), systemImage: "arrow.down.circle.fill")
                    .font(QNFont.caption(10.5).weight(.semibold))
                    .foregroundStyle(QNColor.gold)
            }
            .buttonStyle(.plain)
        case .unavailable(let message):
            Label(message, systemImage: "exclamationmark.triangle")
                .font(QNFont.caption(10.5))
                .foregroundStyle(QNColor.muted)
                .lineLimit(2)
        }
    }

    private func updateFrequencyLabel(_ frequency: UpdateCheckFrequency) -> String {
        switch frequency {
        case .atLaunch: return L("앱을 켤 때마다")
        case .daily: return L("하루에 한 번")
        case .weekly: return L("일주일에 한 번")
        case .never: return L("확인하지 않음")
        }
    }

    private var loginItemBinding: Binding<Bool> {
        Binding(
            get: { model.settings.launchAtLogin },
            set: { model.setLaunchAtLogin($0) }
        )
    }

    private var cacheSizeText: String {
        let manager = FileManager.default
        guard let dir = try? QNPaths.articlesDirectory(),
              let files = try? manager.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.fileSizeKey]) else {
            return "—"
        }
        var total: Int64 = 0
        for file in files {
            let size = (try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            total += Int64(size)
        }
        return ByteCountFormatter.string(fromByteCount: total, countStyle: .file)
    }

    // MARK: - Exposure

    private var exposurePage: some View {
        VStack(alignment: .leading, spacing: 14) {
            card(title: L("리듬"), detail: L("가장 중요한 설정")) {
                VStack(alignment: .leading, spacing: 14) {
                    labeledRow(L("노출 간격"), detail: L("새 글이 있을 때만, 이 간격으로 한 번씩")) {
                        Picker("", selection: binding(\.intervalMinutes)) {
                            ForEach([15, 30, 60, 120], id: \.self) { minutes in
                                Text(minutes >= 60 ? L("%d시간", minutes / 60) : L("%d분", minutes)).tag(minutes)
                            }
                        }
                        .labelsHidden()
                        .pickerStyle(.segmented)
                        .modifier(TrailingSegmented(width: controlWidth))
                    }

                    labeledRow(L("유지 시간"), detail: L("이 시간이 지나면 슬라이드로 사라져요")) {
                        Picker("", selection: binding(\.holdSeconds)) {
                            ForEach([8, 12, 20], id: \.self) { seconds in
                                Text(L("%d초", seconds)).tag(seconds)
                            }
                        }
                        .labelsHidden()
                        .pickerStyle(.segmented)
                        .modifier(TrailingSegmented(width: controlWidth))
                    }

                    TimelineView(.periodic(from: .now, by: 10)) { _ in
                        Text(L("다음 소식은 %@ 예요. 새 글이 없으면 아무것도 띄우지 않아요.", model.nextExposureText))
                            .font(QNFont.caption(10.5))
                            .foregroundStyle(QNColor.faint)
                    }

                    HStack(spacing: 8) {
                        Button(L("지금 하나 보기")) {
                            model.scheduler.showNow(manual: true)
                        }
                        .buttonStyle(QNPrimaryButtonStyle())

                        if model.isPaused || model.isSnoozed {
                            Button(L("다시 시작")) {
                                model.resume()
                            }
                            .buttonStyle(QNSecondaryButtonStyle())
                        } else {
                            Button(L("일시정지")) {
                                model.pause()
                            }
                            .buttonStyle(QNSecondaryButtonStyle())
                        }

                        Button(L("30분 동안 쉬기")) {
                            model.snooze(minutes: 30)
                        }
                        .buttonStyle(QNSecondaryButtonStyle())
                        Spacer()
                    }
                    .padding(.top, 2)
                }
            }

            card(title: L("플로팅 카드"), detail: L("선택한 탭과 상관없이 영어·일본어")) {
                VStack(alignment: .leading, spacing: 14) {
                    labeledRow(L("화면 위치"), detail: L("포커스를 빼앗지 않는 패널로 띄워요")) {
                        menuControl(title: floatingCornerLabel(model.settings.floatingCorner)) {
                            ForEach(floatingCornerValues, id: \.self) { value in
                                Button {
                                    binding(\.floatingCorner).wrappedValue = value
                                } label: {
                                    if value == model.settings.floatingCorner {
                                        Label(floatingCornerLabel(value), systemImage: "checkmark")
                                    } else {
                                        Text(floatingCornerLabel(value))
                                    }
                                }
                            }
                        }
                    }

                    labeledRow(L("언어 방식"), detail: floatingLanguageDetail) {
                        Picker("", selection: binding(\.floatingLanguageMode)) {
                            Text(L("로테이션")).tag(FloatingLanguageMode.rotation)
                            Text(L("무작위")).tag(FloatingLanguageMode.random)
                        }
                        .labelsHidden()
                        .pickerStyle(.segmented)
                        .modifier(TrailingSegmented(width: controlWidth))
                    }

                    HStack(spacing: 6) {
                        Image(systemName: "arrow.triangle.2.circlepath")
                            .font(.system(size: 10))
                            .foregroundStyle(QNColor.jade)
                        Text(L("마지막으로 띄운 글의 언어를 기준으로 다음 언어를 골라요. 카드의 '다시 읽기'로 제목을 다시 들을 수 있어요."))
                            .font(QNFont.caption(10.5))
                            .foregroundStyle(QNColor.faint)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 0)
                    }
                }
            }

            card(title: L("조용히 있을 때"), detail: L("방해하지 않는 게 기본")) {
                VStack(alignment: .leading, spacing: 6) {
                    toggleRow(L("조용한 시간"), detail: quietDetail, isOn: binding(\.quietHoursEnabled))
                    if model.settings.quietHoursEnabled {
                        HStack(spacing: 6) {
                            menuControl(
                                title: hourLabel(model.settings.quietStartHour),
                                width: (controlWidth - 20) / 2
                            ) {
                                ForEach(0..<24, id: \.self) { hour in
                                    Button {
                                        binding(\.quietStartHour).wrappedValue = hour
                                    } label: {
                                        if hour == model.settings.quietStartHour {
                                            Label(hourLabel(hour), systemImage: "checkmark")
                                        } else {
                                            Text(hourLabel(hour))
                                        }
                                    }
                                }
                            }
                            Text("–")
                                .foregroundStyle(QNColor.muted)
                            menuControl(
                                title: hourLabel(model.settings.quietEndHour),
                                width: (controlWidth - 20) / 2
                            ) {
                                ForEach(0..<24, id: \.self) { hour in
                                    Button {
                                        binding(\.quietEndHour).wrappedValue = hour
                                    } label: {
                                        if hour == model.settings.quietEndHour {
                                            Label(hourLabel(hour), systemImage: "checkmark")
                                        } else {
                                            Text(hourLabel(hour))
                                        }
                                    }
                                }
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .trailing)
                        .padding(.bottom, 4)
                    }
                    toggleRow(L("집중 모드"), detail: L("집중 모드가 켜져 있으면 건너뛰기"), isOn: focusBinding)
                    toggleRow(L("전체 화면 앱"), detail: L("전체 화면 위에는 띄우지 않기"), isOn: binding(\.skipFullscreen))
                    toggleRow(L("배터리 절약 모드"), detail: L("배터리가 부족하면 노출을 쉬어요"), isOn: binding(\.skipLowPower))
                    toggleRow(L("동작 줄이기"), detail: L("슬라이드 대신 부드러운 페이드"), isOn: binding(\.reduceMotion))
                }
            }
        }
    }

    private var floatingLanguageDetail: String {
        switch model.settings.floatingLanguageMode {
        case .rotation: return L("영어 → 일본어 → 영어 순서로")
        case .random: return L("영어·일본어 중 무작위로, 같은 언어가 연속되지 않게")
        }
    }

    private let floatingCornerValues = ["topRight", "bottomRight", "topLeft", "bottomLeft"]

    private func floatingCornerLabel(_ value: String) -> String {
        switch value {
        case "bottomRight": return L("우측 하단")
        case "topLeft": return L("좌측 상단")
        case "bottomLeft": return L("좌측 하단")
        default: return L("우측 상단")
        }
    }

    private var quietDetail: String {
        model.settings.quietHoursEnabled
            ? L("%@–%@에는 플로팅을 띄우지 않아요", hourLabel(model.settings.quietStartHour), hourLabel(model.settings.quietEndHour))
            : L("이 시간에는 플로팅을 띄우지 않아요")
    }

    private var focusBinding: Binding<Bool> {
        Binding(
            get: { model.settings.focusAware },
            set: { model.setFocusAware($0) }
        )
    }

    // MARK: - Language

    private var languagePage: some View {
        VStack(alignment: .leading, spacing: 14) {
            card(title: L("콘텐츠 언어"), detail: L("%d개 사용", model.availableLanguages.count)) {
                VStack(spacing: 6) {
                    ForEach(ContentLanguage.allCases, id: \.self) { language in
                        languageRow(language)
                    }
                }
                Text(L("두 언어를 함께 켜면 각자의 소스에서 따로 모아요. 사이드바에서 읽을 언어를 바꿀 수 있어요."))
                    .font(QNFont.caption(10.5))
                    .foregroundStyle(QNColor.faint)
                    .padding(.top, 9)
            }

            card(title: L("언어별 번역"), detail: translationSubtitle) {
                VStack(alignment: .leading, spacing: 12) {
                    Text(L("언어마다 다른 프로바이더와 모델을 쓸 수 있어요. 예를 들어 일본어는 Apple Translation, 영어는 원격 모델로 나눌 수 있어요."))
                        .font(QNFont.caption(10.5))
                        .foregroundStyle(QNColor.muted)
                        .fixedSize(horizontal: false, vertical: true)

                    VStack(spacing: 12) {
                        ForEach(model.availableLanguages, id: \.self) { language in
                            if language != model.availableLanguages.first {
                                Divider().overlay(QNColor.line)
                            }
                            languageRouteSection(language)
                        }
                    }

                    if let notice = model.translationNotice {
                        Label(notice, systemImage: "exclamationmark.triangle.fill")
                            .font(QNFont.caption(10))
                            .foregroundStyle(QNColor.gold)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    translationPackSection
                }
            }

            card(title: L("프로바이더"), detail: L("연결과 모델 설정")) {
                VStack(alignment: .leading, spacing: 10) {
                    VStack(spacing: 6) {
                        ForEach(model.translationProviders.providers) { provider in
                            providerRow(provider)
                        }
                    }

                    HStack(spacing: 8) {
                        Menu {
                            Button {
                                editingProvider = TranslationProvider.newProvider(
                                    type: .ollama,
                                    existing: model.translationProviders.providers
                                )
                            } label: {
                                Label(L("Ollama (로컬)"), systemImage: "desktopcomputer")
                            }
                            Button {
                                editingProvider = TranslationProvider.newProvider(
                                    type: .openAICompatible,
                                    existing: model.translationProviders.providers
                                )
                            } label: {
                                Label(L("OpenAI 호환 (원격)"), systemImage: "network")
                            }
                            Divider()
                            Button {
                                editingProvider = TranslationProvider.newProvider(
                                    type: .googleWeb,
                                    existing: model.translationProviders.providers
                                )
                            } label: {
                                Label(L("구글 웹 번역 (비공식)"), systemImage: "globe")
                            }
                            Button {
                                editingProvider = TranslationProvider.newProvider(
                                    type: .edgeWeb,
                                    existing: model.translationProviders.providers
                                )
                            } label: {
                                Label(L("엣지 웹 번역 (비공식)"), systemImage: "globe")
                            }
                            Button {
                                editingProvider = TranslationProvider.newProvider(
                                    type: .papagoWeb,
                                    existing: model.translationProviders.providers
                                )
                            } label: {
                                Label(L("파파고 (비공식)"), systemImage: "globe")
                            }
                        } label: {
                            Label(L("프로바이더 추가"), systemImage: "plus")
                                .font(QNFont.caption(11.5).weight(.medium))
                        }
                        .menuStyle(.borderlessButton)
                        .fixedSize()

                        Spacer()

                        if model.isTranslating {
                            HStack(spacing: 5) {
                                ProgressView().controlSize(.small)
                                Text(L("번역 중"))
                                    .font(QNFont.caption(10.5))
                                    .foregroundStyle(QNColor.faint)
                            }
                        }

                        Button(L("지금 번역해 보기")) {
                            Task { await model.translatePending(limit: 2) }
                        }
                        .buttonStyle(QNSecondaryButtonStyle())

                        Menu {
                            Button(L("일본어 다시 번역")) {
                                retranslateLanguage = .japanese
                                confirmingRetranslate = true
                            }
                            Button(L("영어 다시 번역")) {
                                retranslateLanguage = .english
                                confirmingRetranslate = true
                            }
                            Divider()
                            Button(L("전체 다시 번역"), role: .destructive) {
                                retranslateLanguage = nil
                                confirmingRetranslate = true
                            }
                        } label: {
                            Label(L("다시 번역"), systemImage: "arrow.triangle.2.circlepath")
                                .font(QNFont.caption(11.5).weight(.medium))
                        }
                        .menuStyle(.borderlessButton)
                        .fixedSize()
                        .disabled(model.isTranslating)
                    }

                    Text(L("프로바이더를 끄면 그 언어는 다음 사용 가능한 프로바이더로 넘어가요. 원격 연결이 실패하면 Apple Translation으로 한 번 더 시도해요."))
                        .font(QNFont.caption(10))
                        .foregroundStyle(QNColor.faint)
                        .fixedSize(horizontal: false, vertical: true)

                    if model.translationProviders.providers.contains(where: { $0.type.isWebEngine }) {
                        Text(L("구글·엣지·파파고 웹 번역은 API 키 없이 비공식 엔드포인트로 문단을 보내요. 서비스 사정에 따라 언제든 막힐 수 있어요."))
                            .font(QNFont.caption(10))
                            .foregroundStyle(QNColor.gold)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }

            aiUsageCard
        }
        .onAppear {
            for language in model.availableLanguages {
                loadRouteModels(language)
            }
            Task { await model.refreshTranslationSetup() }
        }
        .sheet(item: $editingProvider) { provider in
            ProviderEditorSheet(
                provider: provider,
                isNew: !model.translationProviders.providers.contains(where: { $0.id == provider.id })
            )
            .environmentObject(model)
        }
        .confirmationDialog(retranslateTitle, isPresented: $confirmingRetranslate) {
            Button(L("다시 번역"), role: .destructive) {
                Task { await model.retranslateAll(language: retranslateLanguage) }
            }
            Button(L("취소"), role: .cancel) {}
        } message: {
            Text(L("저장된 뜻을 지우고 언어별로 선택한 엔진으로 다시 만듭니다. 원격 API는 사용량이 청구될 수 있어요."))
        }
    }

    // MARK: - Translation packs

    private var translationPackSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Text(L("Apple 번역 언어팩"))
                    .font(QNFont.caption(11).weight(.semibold))
                    .foregroundStyle(QNColor.text)
                Spacer()
                if packDownloading {
                    ProgressView().controlSize(.small)
                }
            }

            ForEach(model.availableLanguages, id: \.self) { language in
                HStack(spacing: 8) {
                    Text("\(language.shortLabel) → \(L("한국어"))")
                        .font(QNFont.caption(11.5))
                        .foregroundStyle(QNColor.textSoft)
                    packStatePill(for: language)
                    Spacer()
                    if model.translationProvider(for: language)?.type == .appleFM,
                       model.translationPackState(for: language) == .needsDownload {
                        Button(L("다운로드")) {
                            startPackDownload(language)
                        }
                        .buttonStyle(QNSecondaryButtonStyle())
                        .disabled(packDownloading)
                    }
                }
            }

            Text(L("Apple 번역 언어팩이 준비되지 않은 언어가 있으면 첫 실행 준비 화면으로 돌아가 다운로드를 안내해요. 시스템 설정 > 일반 > 언어 및 지역 > 번역에서도 받을 수 있어요."))
                .font(QNFont.caption(10))
                .foregroundStyle(QNColor.faint)
                .fixedSize(horizontal: false, vertical: true)

            if let packNotice {
                Label(packNotice, systemImage: "exclamationmark.triangle.fill")
                    .font(QNFont.caption(10))
                    .foregroundStyle(QNColor.gold)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: QN.rMD, style: .continuous)
                .fill(QNColor.surface2.opacity(0.65))
        )
    }

    @ViewBuilder
    private func packStatePill(for language: ContentLanguage) -> some View {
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
        } else if state == .unsupported {
            packNotice = L("이 기기에서는 이 언어팩을 받을 수 없어요. 다른 번역 프로바이더를 선택해 주세요.")
        } else {
            packNotice = L("언어팩 다운로드가 아직 끝나지 않았어요. 시스템 창이 닫혔다면 다시 시도해 주세요. 다운로드가 계속 중이면 완료 후 자동으로 이어져요.")
        }
    }

    // MARK: - Language routes

    private var aiUsageCard: some View {
        card(title: L("AI 호출"), detail: L("오늘 %d건 · %d개", usage.todayTotals.calls, usage.todayTotals.items)) {
            VStack(alignment: .leading, spacing: 9) {
                if usage.snapshot.byKind.isEmpty {
                    Text(L("아직 호출 기록이 없어요."))
                        .font(QNFont.caption(10.5))
                        .foregroundStyle(QNColor.faint)
                } else {
                    ForEach(usage.todayRows) { row in
                        HStack(spacing: 8) {
                            Text(usage.kindTitle(row.id))
                                .font(QNFont.caption(11))
                                .foregroundStyle(QNColor.textSoft)
                            Spacer()
                            Text(L("%d건 · %d개", row.calls, row.items))
                                .font(QNFont.caption(10.5).monospacedDigit())
                                .foregroundStyle(QNColor.faint)
                        }
                    }

                    Divider().overlay(QNColor.line)
                    HStack(spacing: 8) {
                        Text(L("누적"))
                            .font(QNFont.caption(11).weight(.semibold))
                            .foregroundStyle(QNColor.muted)
                        Spacer()
                        Text(L("%d건 · %d개", usage.totalTotals.calls, usage.totalTotals.items))
                            .font(QNFont.caption(10.5).monospacedDigit())
                            .foregroundStyle(QNColor.textSoft)
                    }

                    if !usage.failureRows.isEmpty {
                        Divider().overlay(QNColor.line)
                        HStack(spacing: 8) {
                            Text(L("실패·폴백"))
                                .font(QNFont.caption(10).weight(.semibold))
                                .foregroundStyle(QNColor.muted)
                            Spacer()
                            Text(L("오늘 %d건", usage.todayFailureTotals.calls))
                                .font(QNFont.caption(10.5).monospacedDigit())
                                .foregroundStyle(QNColor.faint)
                        }
                        ForEach(usage.failureRows.prefix(3), id: \.id) { row in
                            HStack(spacing: 8) {
                                Text(row.id)
                                    .font(QNFont.caption(10.5))
                                    .foregroundStyle(QNColor.textSoft)
                                Spacer()
                                Text(L("%d건", row.calls))
                                    .font(QNFont.caption(10.5).monospacedDigit())
                                    .foregroundStyle(QNColor.faint)
                            }
                        }
                    }

                    if !usage.dayRows.isEmpty {
                        Divider().overlay(QNColor.line)
                        Text(L("최근 7일"))
                            .font(QNFont.caption(10).weight(.semibold))
                            .foregroundStyle(QNColor.muted)
                        ForEach(usage.dayRows.prefix(3), id: \.day) { row in
                            HStack(spacing: 8) {
                                Text(row.day)
                                    .font(.system(size: 10).monospacedDigit())
                                    .foregroundStyle(QNColor.faint)
                                Spacer()
                                Text(L("%d건 · %d개", row.calls, row.items))
                                    .font(QNFont.caption(10.5).monospacedDigit())
                                    .foregroundStyle(QNColor.textSoft)
                            }
                        }
                    }

                    if !usage.hourRows.isEmpty {
                        Divider().overlay(QNColor.line)
                        Text(L("시간별"))
                            .font(QNFont.caption(10).weight(.semibold))
                            .foregroundStyle(QNColor.muted)
                        ForEach(usage.hourRows.prefix(6), id: \.hour) { row in
                            HStack(spacing: 8) {
                                Text(row.hour)
                                    .font(.system(size: 10).monospacedDigit())
                                    .foregroundStyle(QNColor.faint)
                                Spacer()
                                Text(L("%d건 · %d개", row.calls, row.items))
                                    .font(QNFont.caption(10.5).monospacedDigit())
                                    .foregroundStyle(QNColor.textSoft)
                            }
                        }
                    }
                }

                HStack(spacing: 8) {
                    Button(L("리포트 복사")) {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(usage.report(), forType: .string)
                        model.showToast(L("AI 호출 리포트를 복사했어요"))
                    }
                    .buttonStyle(QNSecondaryButtonStyle())
                    .disabled(usage.snapshot.byKind.isEmpty)
                    Spacer()
                    Text(L("제목·본문·단어 뜻·테스트"))
                        .font(QNFont.caption(9.5))
                        .foregroundStyle(QNColor.faint)
                }
                .padding(.top, 2)
            }
        }
    }

    private func languageRouteSection(_ language: ContentLanguage) -> some View {
        let route = model.translationProviders.route(for: language)
        let provider = model.translationProvider(for: language)
        let models = routeModels[language.rawValue] ?? []
        let isRemote = provider?.type != .appleFM
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 9) {
                Text(language == .japanese ? "あ" : "A")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(QNColor.accentInk)
                    .frame(width: 24, height: 24)
                    .background(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(QNColor.accent)
                    )
                VStack(alignment: .leading, spacing: 1) {
                    Text(language == .japanese ? L("일본어") : L("영어"))
                        .font(QNFont.body(12.5).weight(.medium))
                        .foregroundStyle(QNColor.text)
                    Text(provider.map(routeProviderSubtitle) ?? L("사용할 프로바이더가 없어요"))
                        .font(QNFont.caption(10))
                        .foregroundStyle(QNColor.faint)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                Spacer(minLength: 8)
                if isRemote {
                    Button {
                        loadRouteModels(language)
                    } label: {
                        if loadingRouteLanguages.contains(language) {
                            ProgressView().controlSize(.small)
                        } else {
                            Image(systemName: "arrow.clockwise")
                                .font(.system(size: 10, weight: .medium))
                                .foregroundStyle(QNColor.muted)
                                .frame(width: 22, height: 22)
                                .contentShape(Rectangle())
                        }
                    }
                    .buttonStyle(.plain)
                    .help(L("모델 목록 새로고침"))
                }
            }

            labeledRow(L("엔진")) {
                menuControl(title: provider?.name ?? L("사용할 프로바이더가 없어요")) {
                    ForEach(model.translationProviders.enabledProviders) { item in
                        Button {
                            model.setTranslationProvider(item.id, for: language)
                            loadRouteModels(language)
                        } label: {
                            if item.id == provider?.id {
                                Label(item.name, systemImage: "checkmark")
                            } else {
                                Text(item.name)
                            }
                        }
                    }
                }
                .disabled(model.translationProviders.enabledProviders.isEmpty)
            }

            if isRemote, let provider {
                labeledRow(L("모델")) {
                    menuControl(title: modelFieldTitle(route: route, provider: provider)) {
                        Button {
                            model.setTranslationModel("", for: language)
                        } label: {
                            if route.model.isEmpty {
                                Label(defaultModelTitle(provider), systemImage: "checkmark")
                            } else {
                                Text(defaultModelTitle(provider))
                            }
                        }
                        ForEach(modelOptions(models, current: route.model), id: \.self) { name in
                            Button {
                                model.setTranslationModel(name, for: language)
                            } label: {
                                if !route.model.isEmpty && name == route.model {
                                    Label(name, systemImage: "checkmark")
                                } else {
                                    Text(name)
                                }
                            }
                        }
                    }
                }

                HStack(spacing: 5) {
                    Image(systemName: appleFallbackAvailable ? "checkmark.circle" : "exclamationmark.triangle")
                        .font(.system(size: 9))
                        .foregroundStyle(appleFallbackAvailable ? QNColor.jade : QNColor.gold)
                    Text(appleFallbackAvailable
                         ? L("연결에 실패하면 Apple Translation으로 대신 번역해요.")
                         : L("Apple Translation이 꺼져 있어 폴백 없이 멈출 수 있어요."))
                        .font(QNFont.caption(10))
                        .foregroundStyle(QNColor.faint)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                }
            }
        }
    }

    private func routeProviderSubtitle(_ provider: TranslationProvider) -> String {
        switch provider.type {
        case .appleFM:
            return L("온디바이스 · 무료 · 오프라인")
        case .ollama, .openAICompatible:
            return "\(provider.type.displayTitle) · \(provider.baseURL)"
        case .googleWeb, .edgeWeb, .papagoWeb:
            return L("비공식 웹 · 외부 전송")
        }
    }

    private func defaultModelTitle(_ provider: TranslationProvider) -> String {
        provider.model.isEmpty ? L("프로바이더 기본값") : L("기본값 · %@", provider.model)
    }

    private func modelFieldTitle(
        route: TranslationProviderSettings.Route,
        provider: TranslationProvider
    ) -> String {
        let override = route.model.trimmingCharacters(in: .whitespacesAndNewlines)
        return override.isEmpty ? defaultModelTitle(provider) : override
    }

    private var appleFallbackAvailable: Bool {
        model.translationProviders.providers.contains {
            $0.id == TranslationProvider.appleID && $0.enabled
        }
    }

    /// 불러온 목록에 없는 직접 입력 모델도 선택지에 남겨 둔다.
    private func modelOptions(_ models: [String], current: String) -> [String] {
        let trimmed = current.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !models.contains(trimmed) else { return models }
        return [trimmed] + models
    }

    private func loadRouteModels(_ language: ContentLanguage) {
        guard let provider = model.translationProvider(for: language),
              provider.type != .appleFM else {
            routeModels[language.rawValue] = []
            return
        }
        guard !loadingRouteLanguages.contains(language) else { return }
        loadingRouteLanguages.insert(language)
        Task {
            let result = await model.fetchModels(for: provider)
            loadingRouteLanguages.remove(language)
            if case .success(let names) = result {
                routeModels[language.rawValue] = names
            }
        }
    }

    private var translationSubtitle: String {
        let parts = model.availableLanguages.compactMap { language -> String? in
            guard let provider = model.translationProvider(for: language) else { return nil }
            let title = provider.type == .appleFM ? provider.type.displayTitle : provider.name
            return "\(language == .japanese ? "日" : "EN") \(title)"
        }
        return parts.isEmpty ? L("사용할 프로바이더가 없어요") : parts.joined(separator: " · ")
    }

    private func languageRow(_ language: ContentLanguage) -> some View {
        let enabled = model.settings.enabledLanguages.contains(language)
        let selected = model.settings.selectedLanguage == language
        return HStack(spacing: 10) {
            Text(language == .japanese ? "あ" : "A")
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(selected ? QNColor.accentInk : QNColor.muted)
                .frame(width: 24, height: 24)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(selected ? QNColor.accent : QNColor.surface2)
                )
            VStack(alignment: .leading, spacing: 1) {
                Text(language == .japanese ? L("일본어") : L("영어"))
                    .font(QNFont.body(12.5).weight(.medium))
                    .foregroundStyle(QNColor.text)
                Text(language == .japanese ? L("note.com · 발음과 뜻") : L("Guardian · BBC · NPR · 핵심 단어와 뜻"))
                    .font(QNFont.caption(10))
                    .foregroundStyle(QNColor.faint)
            }
            Spacer()
            if enabled, !selected {
                Button(L("이 언어로 보기")) {
                    model.setSelectedLanguage(language)
                }
                .buttonStyle(QNSecondaryButtonStyle())
            } else if selected {
                QNPill(text: L("지금 보는 중"), color: QNColor.accent)
            }
            Toggle("", isOn: Binding(
                get: { enabled },
                set: { model.setLanguageEnabled(language, enabled: $0) }
            ))
            .labelsHidden()
            .toggleStyle(.switch)
            .controlSize(.mini)
            .disabled(enabled && model.availableLanguages.count <= 1)
            .padding(.trailing, 6)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(
            RoundedRectangle(cornerRadius: QN.rMD, style: .continuous)
                .fill(QNColor.surface2.opacity(0.45))
        )
    }

    // MARK: - Categories

    private var categoriesPage: some View {
        let language = model.settings.selectedLanguage
        let selected = model.settings.categories(for: language)
        return VStack(alignment: .leading, spacing: 14) {
            card(title: L("관심사"), detail: L("%d개 선택", selected.count)) {
                if model.availableLanguages.count > 1 {
                    HStack(spacing: 6) {
                        ForEach(model.availableLanguages, id: \.self) { item in
                            let isOn = item == language
                            Button {
                                model.setSelectedLanguage(item)
                            } label: {
                                Text(item == .japanese ? "日本語" : "English")
                                    .font(QNFont.caption(11.5).weight(isOn ? .semibold : .regular))
                                    .foregroundStyle(isOn ? QNColor.text : QNColor.muted)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 5)
                                    .background(
                                        RoundedRectangle(cornerRadius: QN.rSM, style: .continuous)
                                            .fill(isOn ? QNColor.surface3 : QNColor.surface2.opacity(0.5))
                                    )
                            }
                            .buttonStyle(.plain)
                        }
                        Spacer()
                    }
                    .padding(.bottom, 8)
                }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 150, maximum: 210), spacing: 8)], spacing: 8) {
                    ForEach(CategoryCatalog.items(for: language)) { item in
                        categoryToggle(item, language: language)
                    }
                }
                Text(L("카테고리를 바꾸면 그 주제의 새 글만 확인해요. 이미 모은 글은 그대로 남아요."))
                    .font(QNFont.caption(10.5))
                    .foregroundStyle(QNColor.faint)
                    .padding(.top, 9)
            }

            card(title: L("직접 추가"), detail: L("크리에이터 · 매거진 · 해시태그 · 개별 글")) {
                HStack(spacing: 8) {
                    Button {
                        model.showingAddSource = true
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "plus")
                                .font(.system(size: 9, weight: .semibold))
                            Text(L("소스 추가"))
                        }
                    }
                    .buttonStyle(QNSecondaryButtonStyle())
                    Spacer()
                    Text(L("소스 탭에서 관리할 수 있어요."))
                        .font(QNFont.caption(10.5))
                        .foregroundStyle(QNColor.faint)
                }
            }
        }
    }

    private func categoryToggle(_ item: CategoryCatalog.Item, language: ContentLanguage) -> some View {
        let isOn = model.settings.categories(for: language).contains(item.japanese)
        return Button {
            model.toggleCategory(item.japanese, language: language)
        } label: {
            HStack(spacing: 9) {
                Text(item.symbol)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(isOn ? QNColor.accentInk : QNColor.muted)
                    .frame(width: 24, height: 24)
                    .background(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(isOn ? QNColor.accent : QNColor.surface2)
                    )
                VStack(alignment: .leading, spacing: 0) {
                    Text(language == .japanese ? item.japanese : item.english)
                        .font(QNFont.jp(12.5, weight: .medium))
                        .foregroundStyle(QNColor.text)
                    Text(L(item.korean))
                        .font(QNFont.caption(9.5))
                        .foregroundStyle(QNColor.muted)
                }
                Spacer(minLength: 0)
                Image(systemName: isOn ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 12))
                    .foregroundStyle(isOn ? QNColor.accent : QNColor.faint)
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 7)
            .background(
                RoundedRectangle(cornerRadius: QN.rMD, style: .continuous)
                    .fill(isOn ? QNColor.accent.opacity(0.06) : QNColor.surface2.opacity(0.5))
            )
            .overlay(
                RoundedRectangle(cornerRadius: QN.rMD, style: .continuous)
                    .strokeBorder(isOn ? QNColor.accent.opacity(0.35) : QNColor.line, lineWidth: 1)
            )
            .contentShape(RoundedRectangle(cornerRadius: QN.rMD, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityValue(isOn ? L("선택됨") : L("선택 안 됨"))
    }

    // MARK: - Reading

    private var readingPage: some View {
        VStack(alignment: .leading, spacing: 14) {
            card(title: L("도움 모드 · 일본어"), detail: L("기본은 모두 켜짐")) {
                VStack(alignment: .leading, spacing: 6) {
                    toggleRow(L("후리가나"), detail: L("한자 위에 히라가나 읽기를 작게"), isOn: binding(\.japaneseDisplay.showFurigana))
                    toggleRow(L("한국어 발음"), detail: L("쿄-토데, 히토리타비처럼 한글로 읽는 법"), isOn: binding(\.japaneseDisplay.showPronunciation))
                    toggleRow(L("뜻"), detail: L("자연스러운 한국어로 한 줄"), isOn: binding(\.japaneseDisplay.showMeaning))
                }
                displayPreview(
                    language: .japanese,
                    title: "京都で、ひとり旅",
                    pronunciation: "쿄-토데, 히토리타비",
                    meaning: "교토에서, 혼자 여행"
                )
                Text(L("켜면 헤드라인 아래에 펼쳐져요. 기본은 모두 켜짐이라 원문과 함께 발음·뜻이 보여요."))
                    .font(QNFont.caption(10))
                    .foregroundStyle(QNColor.faint)
                    .padding(.top, 5)

                Text(L("발음은 기계 번역이 아니라 가나 → 한글 대응표로 만들어요. 장음은 -, 촉음은 받침으로 표기합니다."))
                    .font(QNFont.caption(10))
                    .foregroundStyle(QNColor.faint)
                    .padding(.top, 2)
            }

            card(title: L("도움 모드 · 영어"), detail: L("기본은 모두 켜짐")) {
                VStack(alignment: .leading, spacing: 6) {
                    toggleRow(L("핵심 단어"), detail: L("문장당 최대 3개 단어의 뜻을 함께 보여줘요"), isOn: binding(\.englishDisplay.showGlossary))
                    toggleRow(L("뜻"), detail: L("자연스러운 한국어로 한 줄"), isOn: binding(\.englishDisplay.showMeaning))
                }
                displayPreview(
                    language: .english,
                    title: "A quiet walk through Kyoto",
                    pronunciation: "quiet 조용한 · walk 산책",
                    meaning: "교토를 조용히 걷는 길"
                )
                Text(L("기본은 핵심 단어와 뜻이 함께 보여요. 필요 없으면 위에서 끌 수 있어요."))
                    .font(QNFont.caption(10))
                    .foregroundStyle(QNColor.faint)
                    .padding(.top, 5)
            }

            card(title: L("읽어주기"), detail: L("나타날 때 자동으로 1회")) {
                VStack(alignment: .leading, spacing: 10) {
                    toggleRow(L("자동 읽기"), detail: L("조용한 시간·집중 모드에서는 자동으로 꺼요"), isOn: binding(\.autoSpeak))

                    labeledRow(L("엔진"), detail: engineDetail) {
                        Picker("", selection: binding(\.ttsEngine)) {
                            Text(L("자동")).tag(TTSEngine.automatic)
                            Text("Edge").tag(TTSEngine.edge)
                            Text("Apple").tag(TTSEngine.apple)
                        }
                        .labelsHidden()
                        .pickerStyle(.segmented)
                        .modifier(TrailingSegmented(width: controlWidth))
                    }

                    if model.settings.ttsEngine != .apple {
                        edgeStatusRow
                        labeledRow(L("일본어 목소리"), detail: L("Edge 온라인 음성")) {
                            menuControl(title: edgeVoiceTitle(.japanese)) {
                                ForEach(EdgeTTS.voices(for: .japanese)) { voice in
                                    Button {
                                        binding(\.edgeJapaneseVoice).wrappedValue = voice.id
                                    } label: {
                                        if voice.id == model.settings.edgeJapaneseVoice {
                                            Label(voice.displayName, systemImage: "checkmark")
                                        } else {
                                            Text(voice.displayName)
                                        }
                                    }
                                }
                            }
                        }
                        labeledRow(L("영어 목소리"), detail: L("Edge 온라인 음성")) {
                            menuControl(title: edgeVoiceTitle(.english)) {
                                ForEach(EdgeTTS.voices(for: .english)) { voice in
                                    Button {
                                        binding(\.edgeEnglishVoice).wrappedValue = voice.id
                                    } label: {
                                        if voice.id == model.settings.edgeEnglishVoice {
                                            Label(voice.displayName, systemImage: "checkmark")
                                        } else {
                                            Text(voice.displayName)
                                        }
                                    }
                                }
                            }
                        }
                        labeledRow(L("Edge 속도"), detail: L("MP3로 캐시해 다시 쓰지 않아요")) {
                            Picker("", selection: binding(\.edgeRate)) {
                                Text("0.8×").tag(0.8)
                                Text("1.0×").tag(1.0)
                                Text("1.2×").tag(1.2)
                            }
                            .labelsHidden()
                            .pickerStyle(.segmented)
                            .modifier(TrailingSegmented(width: controlWidth))
                        }
                    }

                    if model.settings.ttsEngine != .edge {
                        labeledRow(L("Apple 목소리"), detail: appleVoiceSubtitle) {
                            menuControl(title: appleVoiceTitle) {
                                ForEach(model.speech.availableVoices(for: model.settings.selectedLanguage)) { voice in
                                    Button {
                                        appleVoiceBinding.wrappedValue = voice.id
                                    } label: {
                                        if voice.id == appleVoiceBinding.wrappedValue {
                                            Label(voice.name, systemImage: "checkmark")
                                        } else {
                                            Text(voice.name)
                                        }
                                    }
                                }
                            }
                        }

                        labeledRow(L("Apple 속도"), detail: L("처음에는 조금 느리게")) {
                            Picker("", selection: binding(\.speechRate)) {
                                Text("0.7×").tag(0.7)
                                Text("0.85×").tag(0.85)
                                Text("1.0×").tag(1.0)
                            }
                            .labelsHidden()
                            .pickerStyle(.segmented)
                            .modifier(TrailingSegmented(width: controlWidth))
                        }
                    }

                    HStack(spacing: 8) {
                        Button {
                            model.speech.speakText(
                                "京都の朝は、少し静かでした。",
                                configuration: model.speechConfiguration(for: .japanese)
                            )
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "speaker.wave.2.fill")
                                    .font(.system(size: 9))
                                Text(L("일본어 미리 듣기"))
                            }
                        }
                        .buttonStyle(QNSecondaryButtonStyle())

                        Button {
                            model.speech.speakText(
                                "The coastal walk is quiet in autumn.",
                                configuration: model.speechConfiguration(for: .english)
                            )
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "speaker.wave.2.fill")
                                    .font(.system(size: 9))
                                Text(L("영어 미리 듣기"))
                            }
                        }
                        .buttonStyle(QNSecondaryButtonStyle())

                        if !model.translationAvailable {
                            Text(L("번역 언어팩이 없어 뜻 준비 중으로 표시돼요."))
                                .font(QNFont.caption(10))
                                .foregroundStyle(QNColor.gold)
                        }
                        Spacer()
                    }

                    if model.settings.ttsEngine != .apple {
                        Divider().overlay(QNColor.line)
                        HStack(spacing: 7) {
                            Image(systemName: "internaldrive")
                                .font(.system(size: 10))
                                .foregroundStyle(QNColor.muted)
                            Text(L("음성 캐시"))
                                .font(QNFont.caption(11))
                                .foregroundStyle(QNColor.textSoft)
                            Text(L("%d개 · %.1fMB", edgeCache.fileCount, edgeCache.megabytes))
                                .font(QNFont.caption(10.5))
                                .foregroundStyle(QNColor.faint)
                            Spacer()
                            Button(L("캐시 비우기")) {
                                let ok = EdgeTTSCache.clear()
                                edgeCache = EdgeTTSCache.info()
                                model.showToast(
                                    ok ? L("음성 캐시를 비웠어요") : L("캐시를 비우지 못했어요"),
                                    detail: L("다음 재생 때 다시 합성해요.")
                                )
                            }
                            .buttonStyle(QNSecondaryButtonStyle())
                            .disabled(edgeCache.isEmpty)
                        }
                        Text(L("Edge TTS는 문장을 Microsoft 서버로 보내 합성하고, 한 번 받은 음성은 이 Mac에 캐시해요."))
                            .font(QNFont.caption(10))
                            .foregroundStyle(QNColor.faint)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
    }

    private var retranslateTitle: String {
        guard let language = retranslateLanguage else { return L("전체 다시 번역할까요?") }
        return language == .japanese ? L("일본어를 다시 번역할까요?") : L("영어를 다시 번역할까요?")
    }

    private func providerRow(_ provider: TranslationProvider) -> some View {
        HStack(spacing: 9) {
            Image(systemName: provider.type.symbolName)
                .font(.system(size: 11))
                .foregroundStyle(QNColor.muted)
                .frame(width: 16)
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 5) {
                    Text(provider.name)
                        .font(QNFont.body(12.5).weight(.medium))
                        .foregroundStyle(QNColor.text)
                    if !provider.enabled {
                        Text(L("꺼짐"))
                            .font(QNFont.caption(9))
                            .foregroundStyle(QNColor.faint)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(Capsule().fill(QNColor.surface3))
                    }
                }
                Text(providerSubtitle(provider))
                    .font(QNFont.caption(10.5))
                    .foregroundStyle(QNColor.faint)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            Spacer(minLength: 0)

            if provider.type != .appleFM {
                Toggle("", isOn: Binding(
                    get: { provider.enabled },
                    set: { enabled in
                        var updated = provider
                        updated.enabled = enabled
                        model.updateProvider(updated)
                    }
                ))
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.mini)

                Button {
                    editingProvider = provider
                } label: {
                    Image(systemName: "slider.horizontal.3")
                        .font(.system(size: 11))
                        .foregroundStyle(QNColor.muted)
                        .frame(width: 26, height: 26)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(L("프로바이더 편집"))
                .padding(.trailing, 6)
            } else {
                Text(L("온디바이스"))
                    .font(QNFont.caption(9.5))
                    .foregroundStyle(QNColor.jade)
                    .padding(.trailing, 6)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(
            RoundedRectangle(cornerRadius: QN.rMD, style: .continuous)
                .fill(QNColor.surface2.opacity(0.45))
        )
    }

    private func providerSubtitle(_ provider: TranslationProvider) -> String {
        switch provider.type {
        case .appleFM:
            return L("온디바이스 · 무료 · 오프라인")
        case .ollama:
            let model = provider.model.isEmpty ? L("모델 미지정") : provider.model
            return "\(provider.baseURL) · \(model)"
        case .openAICompatible:
            let model = provider.model.isEmpty ? L("모델 미지정") : provider.model
            return "\(provider.baseURL) · \(model)"
        case .googleWeb, .edgeWeb, .papagoWeb:
            return L("비공식 웹 · API 키 불필요 · 외부 전송")
        }
    }

    private var engineDetail: String {
        switch model.settings.ttsEngine {
        case .automatic:
            return EdgeTTS.isInstalled ? L("Edge가 있으면 Edge, 없으면 Apple") : L("edge-tts가 없어 Apple 음성")
        case .edge:
            return EdgeTTS.isInstalled ? L("온라인 신경망 음성") : L("edge-tts를 쓸 수 없어 Apple 음성으로 재생해요")
        case .apple:
            return L("오프라인 시스템 음성")
        }
    }

    @ViewBuilder
    private var edgeStatusRow: some View {
        HStack(spacing: 6) {
            Image(systemName: EdgeTTS.isInstalled ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                .font(.system(size: 10))
                .foregroundStyle(EdgeTTS.isInstalled ? QNColor.jade : QNColor.gold)
            if EdgeTTS.isInstalled, let binary = EdgeTTS.binaryPath() {
                Text(L("edge-tts 준비됨 · %@", binary.path))
                    .font(QNFont.caption(10))
                    .foregroundStyle(QNColor.faint)
                    .lineLimit(1)
            } else {
                Text(L("edge-tts가 없거나 실행할 Python이 준비되지 않아 Apple 음성으로 넘어가요. 설치는 선택 사항이며 앱이 자동으로 실행하지 않아요. (예: `pipx install edge-tts`)"))
                    .font(QNFont.caption(10))
                    .foregroundStyle(QNColor.gold)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
        }
        .padding(.horizontal, 2)
    }

    private var appleVoiceSubtitle: String {
        let language = model.settings.selectedLanguage
        if model.settings.voiceIdentifier(for: language) == nil {
            return language == .japanese ? L("시스템의 일본어 음성 · 기본") : L("시스템의 영어 음성 · 기본")
        }
        return language == .japanese ? L("시스템의 일본어 음성") : L("시스템의 영어 음성")
    }

    private func edgeVoiceTitle(_ language: ContentLanguage) -> String {
        let id = language == .japanese ? model.settings.edgeJapaneseVoice : model.settings.edgeEnglishVoice
        return EdgeTTS.voices.first(where: { $0.id == id })?.displayName ?? L("Edge 음성")
    }

    private var appleVoiceTitle: String {
        let id = appleVoiceBinding.wrappedValue
        return model.speech.availableVoices(for: model.settings.selectedLanguage)
            .first(where: { $0.id == id })?.name ?? L("시스템 음성")
    }

    private var appleVoiceBinding: Binding<String> {
        let language = model.settings.selectedLanguage
        return Binding(
            get: {
                model.settings.voiceIdentifier(for: language)
                    ?? model.speech.availableVoices(for: language).first?.id
                    ?? ""
            },
            set: { value in
                model.updateSettings { $0.setVoiceIdentifier(value.isEmpty ? nil : value, for: language) }
            }
        )
    }

    // MARK: - Collection

    private var collectionPage: some View {
        VStack(alignment: .leading, spacing: 14) {
            card(title: L("새 글 확인"), detail: L("제목과 본문을 저장해 오프라인에서도 읽어요")) {
                VStack(alignment: .leading, spacing: 10) {
                    labeledRow(L("확인 간격"), detail: L("한 번에 하나의 큐로, 1.5초 간격")) {
                        Picker("", selection: binding(\.collectIntervalMinutes)) {
                            Text(L("30분마다")).tag(30)
                            Text(L("1시간마다")).tag(60)
                            Text(L("6시간마다")).tag(360)
                        }
                        .labelsHidden()
                        .pickerStyle(.segmented)
                        .modifier(TrailingSegmented(width: controlWidth))
                    }

                    HStack(spacing: 8) {
                        Button(model.isCollecting ? L("모으는 중…") : L("지금 확인")) {
                            model.refreshNow()
                        }
                        .buttonStyle(QNPrimaryButtonStyle())
                        .disabled(model.isCollecting)

                        Text(L("마지막 수집 %@", model.lastCollectedAt.map { QNFormat.age($0) } ?? L("없음")))
                            .font(QNFont.caption(10.5))
                            .foregroundStyle(QNColor.faint)
                        Spacer()
                    }
                }
            }

            card(title: L("보관"), detail: L("읽지 않아도 글을 삭제하지 않아요")) {
                VStack(alignment: .leading, spacing: 8) {
                    infoRow(L("모은 글"), value: L("%d편", model.data.articles.count))
                    infoRow(L("본문 캐시"), value: cacheSizeText)
                    infoRow(L("번역 캐시"), value: L("%d개", model.data.translations.count))
                    Text(L("오래된 본문 캐시만 정리하고, 모은 글과 글자 기록은 그대로 둬요."))
                        .font(QNFont.caption(10.5))
                        .foregroundStyle(QNColor.faint)
                    Button(L("본문 캐시만 비우기")) {
                        model.clearBodyCache()
                    }
                    .buttonStyle(QNSecondaryButtonStyle())
                    .padding(.top, 2)
                }
            }

            card(title: L("수집 정책"), detail: L("note.com 공개 콘텐츠")) {
                VStack(alignment: .leading, spacing: 5) {
                    bullet(L("공식 RSS(크리에이터·매거진·해시태그)와 공개 기사 HTML만 사용해요."))
                    bullet(L("/api/*와 /search는 robots.txt에서 disallow라 호출하지 않아요."))
                    bullet(L("요청은 단일 큐, 최소 1.5초 간격, 캐시·백오프를 지켜요."))
                    bullet(L("유료·멤버십 글은 미리보기만 저장해요."))
                    bullet(L("본문은 개인 열람용으로만 캐시하고, 원문 링크와 작성자를 표시해요."))
                }
            }
        }
    }

    // MARK: - Sources

    private var sourcesPage: some View {
        VStack(alignment: .leading, spacing: 14) {
            card(title: L("소스"), detail: L("%d개", model.data.sources.count)) {
                HStack {
                    Text(L("끄면 새 글을 확인하지 않아요. 모은 글은 그대로 남아요."))
                        .font(QNFont.caption(10.5))
                        .foregroundStyle(QNColor.faint)
                    Spacer()
                    Button {
                        model.showingAddSource = true
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "plus")
                                .font(.system(size: 9, weight: .semibold))
                            Text(L("소스 추가"))
                        }
                    }
                    .buttonStyle(QNSecondaryButtonStyle())
                }
                .padding(.bottom, 4)

                VStack(spacing: 6) {
                    ForEach(ContentLanguage.allCases, id: \.self) { language in
                        let group = model.data.sources.filter { $0.language == language }
                        if !group.isEmpty {
                            HStack {
                                Text(language == .japanese ? "日本語" : "English")
                                    .font(QNFont.caption(10).weight(.semibold))
                                    .foregroundStyle(QNColor.faint)
                                    .textCase(.uppercase)
                                    .tracking(0.5)
                                Spacer()
                            }
                            .padding(.top, 6)
                            ForEach(group) { source in
                                sourceRow(source)
                            }
                        }
                    }
                }
            }
        }
    }

    private func sourceRow(_ source: Source) -> some View {
        HStack(spacing: 10) {
            Image(systemName: source.kind == .article ? "doc.text" : "dot.radiowaves.left.and.right")
                .font(.system(size: 10))
                .foregroundStyle(source.isEnabled ? QNColor.jade : QNColor.faint)
                .frame(width: 20, height: 20)
                .background(
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .fill(QNColor.surface2)
                )
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 5) {
                    Text(source.title)
                        .font(QNFont.body(12).weight(.medium))
                        .foregroundStyle(QNColor.text)
                        .lineLimit(1)
                    QNPill(text: CategoryCatalog.label(source.category, language: source.language), color: QNColor.muted)
                }
                Text(model.sourceSubtitle(source))
                    .font(QNFont.caption(9.5))
                    .foregroundStyle(QNColor.faint)
                    .lineLimit(1)
            }
            Spacer()
            if let last = source.lastFetchedAt {
                Text(QNFormat.age(last))
                    .font(QNFont.caption(9.5))
                    .foregroundStyle(QNColor.faint)
            }
            Toggle("", isOn: Binding(
                get: { source.isEnabled },
                set: { _ in model.toggleSource(source) }
            ))
            .labelsHidden()
            .toggleStyle(.switch)
            .controlSize(.mini)

            Button {
                model.removeSource(source)
            } label: {
                Image(systemName: "trash")
                    .font(.system(size: 9))
                    .foregroundStyle(QNColor.muted)
                    .frame(width: 20, height: 20)
            }
            .buttonStyle(.plain)
            .help(L("소스 삭제"))
            .accessibilityLabel(L("소스 삭제"))
            .padding(.trailing, 6)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(
            RoundedRectangle(cornerRadius: QN.rMD, style: .continuous)
                .fill(QNColor.surface2.opacity(0.45))
        )
        .overlay(
            RoundedRectangle(cornerRadius: QN.rMD, style: .continuous)
                .strokeBorder(QNColor.line.opacity(0.7), lineWidth: 1)
        )
    }

    // MARK: - Components

    private func displayPreview(
        language: ContentLanguage,
        title: String,
        pronunciation: String,
        meaning: String
    ) -> some View {
        let display = model.settings.display(for: language)
        let showsMiddleLine = language == .japanese
            ? display.showPronunciation
            : display.showGlossary
        return ThreeLineTitle(
            japanese: title,
            pronunciation: pronunciation,
            meaning: meaning,
            jpSize: 18,
            pronSize: 11.5,
            meaningSize: 11.5,
            spacing: 3,
            showFurigana: language == .japanese && display.showFurigana,
            meaningPending: false,
            showPronunciation: showsMiddleLine,
            showMeaning: display.showMeaning
        )
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: QN.rMD, style: .continuous)
                .fill(QNColor.surface2.opacity(0.5))
        )
    }

    private func card<Content: View>(
        title: String,
        detail: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline, spacing: 7) {
                Text(title)
                    .font(QNFont.body(13).weight(.semibold))
                    .foregroundStyle(QNColor.text)
                Text(detail)
                    .font(QNFont.caption(10.5))
                    .foregroundStyle(QNColor.faint)
                Spacer()
            }
            content()
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: QN.rLG, style: .continuous)
                .fill(QNColor.surface)
        )
        .overlay(
            RoundedRectangle(cornerRadius: QN.rLG, style: .continuous)
                .strokeBorder(QNColor.line, lineWidth: 1)
        )
    }

    private func labeledRow<Content: View>(
        _ title: String,
        detail: String? = nil,
        @ViewBuilder content: () -> Content
    ) -> some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(QNFont.body(12).weight(.medium))
                    .foregroundStyle(QNColor.text)
                if let detail, !detail.isEmpty {
                    Text(detail)
                        .font(QNFont.caption(10))
                        .foregroundStyle(QNColor.faint)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 8)
            content()
                .frame(width: controlWidth, alignment: .trailing)
        }
    }

    private func toggleRow(_ title: String, detail: String, isOn: Binding<Bool>) -> some View {
        HStack(alignment: .center, spacing: 10) {
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(QNFont.body(12).weight(.medium))
                    .foregroundStyle(QNColor.text)
                Text(detail)
                    .font(QNFont.caption(10))
                    .foregroundStyle(QNColor.faint)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            Toggle("", isOn: isOn)
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.small)
                .frame(width: controlWidth, alignment: .trailing)
                .accessibilityLabel(title)
        }
        .padding(.vertical, 4)
    }

    /// 설정 행 오른쪽 컬럼에 꼭 맞는 메뉴 필드. 기본 메뉴 피커는 내용 폭만큼만
    /// 그려져 행마다 오른쪽 끝이 달라지므로, 라벨을 직접 그려 폭을 고정한다.
    private func menuControl<Items: View>(
        title: String,
        width: CGFloat? = nil,
        @ViewBuilder items: () -> Items
    ) -> some View {
        Menu {
            items()
        } label: {
            HStack(spacing: 6) {
                Text(title)
                    .font(QNFont.body(11.5))
                    .foregroundStyle(QNColor.text)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer(minLength: 4)
                Image(systemName: "chevron.up.chevron.down")
                    .font(.system(size: 8, weight: .semibold))
                    .foregroundStyle(QNColor.muted)
            }
            .padding(.horizontal, 8)
            .frame(width: width ?? controlWidth, height: 24, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: QN.rSM, style: .continuous)
                    .fill(QNColor.surface2)
            )
            .overlay(
                RoundedRectangle(cornerRadius: QN.rSM, style: .continuous)
                    .strokeBorder(QNColor.line.opacity(0.8), lineWidth: 1)
            )
            .contentShape(Rectangle())
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .accessibilityLabel(title)
    }

    private func infoRow(_ title: String, value: String) -> some View {
        HStack(spacing: 8) {
            Text(title)
                .font(QNFont.caption(11))
                .foregroundStyle(QNColor.muted)
            Spacer()
            Text(value)
                .font(QNFont.caption(11))
                .foregroundStyle(QNColor.textSoft)
                .lineLimit(1)
                .frame(width: controlWidth, alignment: .trailing)
        }
    }

    private func bullet(_ text: String) -> some View {
        HStack(alignment: .top, spacing: 6) {
            Circle()
                .fill(QNColor.faint)
                .frame(width: 3, height: 3)
                .padding(.top, 5)
            Text(text)
                .font(QNFont.caption(10.5))
                .foregroundStyle(QNColor.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func hourLabel(_ hour: Int) -> String {
        String(format: "%02d:00", hour)
    }

    private func binding<T>(_ keyPath: WritableKeyPath<AppSettings, T>) -> Binding<T> {
        Binding(
            get: { model.settings[keyPath: keyPath] },
            set: { value in model.updateSettings { $0[keyPath: keyPath] = value } }
        )
    }
}

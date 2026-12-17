import SwiftUI
import QuickHeadlineCore

struct OnboardingView: View {
    @EnvironmentObject private var model: AppModel

    @State private var step = 0
    @State private var editingLanguage: ContentLanguage = .japanese
    @State private var enabledLanguages: Set<ContentLanguage> = [.japanese, .english]
    @State private var selections: [ContentLanguage: Set<String>] = [
        .japanese: Set(AppSettings.default.categories),
        .english: Set(AppSettings.default.englishCategories)
    ]
    @State private var customURLs: [String] = []
    @State private var draftURL = ""
    @State private var urlError: String?
    @State private var intervalMinutes = 30
    @State private var holdSeconds = 12
    @State private var autoSpeak = true
    @State private var quietHours = true
    @State private var showTranslationGate = false

    private var selected: Set<String> {
        selections[editingLanguage] ?? []
    }

    private func orderedSelection(for language: ContentLanguage) -> [String] {
        let values = selections[language] ?? []
        return CategoryCatalog.items(for: language).map(\.japanese).filter { values.contains($0) }
    }

    var body: some View {
        HStack(spacing: 0) {
            previewPane
                .frame(width: 430)
            Rectangle()
                .fill(QNColor.line)
                .frame(width: 1)
            formPane
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(QNColor.bg)
        .overlay {
            if showTranslationGate {
                TranslationSetupGateView()
                    .environmentObject(model)
                    .transition(.opacity)
                    .zIndex(10)
            }
        }
        .animation(.easeOut(duration: 0.2), value: showTranslationGate)
        .onChange(of: model.translationSetupReady) { _, ready in
            guard ready, showTranslationGate else { return }
            showTranslationGate = false
            finish()
        }
    }

    // MARK: - Preview pane

    private var previewPane: some View {
        VStack(alignment: .leading, spacing: 0) {
            brand
                .padding(.horizontal, 34)
                .padding(.top, 34)

            Spacer(minLength: 24)

            VStack(alignment: .leading, spacing: 9) {
                Text(L("앱을 열지 않아도, 일본어와 영어가 조금씩."))
                    .font(.system(size: 24, weight: .semibold))
                    .foregroundStyle(QNColor.text)
                    .fixedSize(horizontal: false, vertical: true)
                Text(L("30분마다 새 글 하나가 헤드라인으로 조용히 나타나요. 궁금하면 열고, 아니면 흘려보내세요."))
                    .font(QNFont.body(13))
                    .foregroundStyle(QNColor.muted)
                    .fixedSize(horizontal: false, vertical: true)
                    .lineSpacing(3)
            }
            .padding(.horizontal, 34)

            Spacer(minLength: 20)

            FloatingPreview()
                .padding(.horizontal, 34)

            Spacer(minLength: 24)

            HStack(spacing: 7) {
                Image(systemName: "menubar.rectangle")
                    .font(.system(size: 10))
                Text(L("메뉴바에 상주해요. 앱을 닫아도 조용히 계속돼요."))
                    .font(QNFont.caption(10.5))
            }
            .foregroundStyle(QNColor.faint)
            .padding(.horizontal, 34)
            .padding(.bottom, 30)
        }
        .frame(maxHeight: .infinity, alignment: .topLeading)
        .background(
            LinearGradient(
                colors: [QNColor.accent.opacity(0.05), QNColor.jade.opacity(0.04), QNColor.bg],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        )
    }

    private var brand: some View {
        HStack(spacing: 10) {
            ZStack {
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(QNColor.accent)
                Text("あ")
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(.white)
            }
            .frame(width: 36, height: 36)
            VStack(alignment: .leading, spacing: 1) {
                Text("QuickHeadline")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(QNColor.text)
                Text(L("조용한 노출 · 헤드라인 읽기"))
                    .font(QNFont.caption(10.5))
                    .foregroundStyle(QNColor.muted)
            }
            Spacer()
        }
    }

    // MARK: - Form pane

    private var formPane: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                stepChip(index: 0, title: L("관심사"), current: step == 0)
                Rectangle()
                    .fill(QNColor.line)
                    .frame(width: 28, height: 1)
                stepChip(index: 1, title: L("노출 설정"), current: step == 1)
                Spacer()
            }
            .padding(.horizontal, 38)
            .padding(.top, 34)

            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    if step == 0 {
                        interestsStep
                    } else {
                        rhythmStep
                    }
                }
                .padding(.horizontal, 38)
                .padding(.top, 26)
                .padding(.bottom, 24)
            }

            footer
                .padding(.horizontal, 38)
                .padding(.vertical, 16)
                .background(QNColor.surface.opacity(0.5))
                .overlay(alignment: .top) {
                    Rectangle().fill(QNColor.line).frame(height: 1)
                }
        }
    }

    private func stepChip(index: Int, title: String, current: Bool) -> some View {
        HStack(spacing: 7) {
            Text(String(format: "%02d", index + 1))
                .font(.system(size: 10.5, weight: .semibold).monospacedDigit())
                .foregroundStyle(current ? QNColor.accentInk : QNColor.muted)
                .frame(width: 22, height: 22)
                .background(Circle().fill(current ? QNColor.accent : QNColor.surface2))
            Text(title)
                .font(QNFont.caption(11.5).weight(current ? .semibold : .regular))
                .foregroundStyle(current ? QNColor.text : QNColor.muted)
        }
    }

    // MARK: - Step 1

    private var interestsStep: some View {
        VStack(alignment: .leading, spacing: 20) {
            VStack(alignment: .leading, spacing: 6) {
                Text(L("무엇을 읽고 싶나요?"))
                    .font(QNFont.display(25))
                    .foregroundStyle(QNColor.text)
                Text(L("2~3개를 골라 주세요. 일본어는 note.com에서, 영어는 검증된 RSS에서 모아 둬요. 언제든 바꿀 수 있어요."))
                    .font(QNFont.body(12.5))
                    .foregroundStyle(QNColor.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }

            languageToggleRow

            LazyVGrid(columns: [GridItem(.adaptive(minimum: 130, maximum: 170), spacing: 8)], spacing: 8) {
                ForEach(CategoryCatalog.items(for: editingLanguage)) { item in
                    categoryCard(item)
                }
            }

            HStack(spacing: 6) {
                Text(L("%d개 선택", selected.count))
                    .font(QNFont.caption(11).weight(.medium))
                    .foregroundStyle(QNColor.textSoft)
                Text("·")
                    .foregroundStyle(QNColor.faint)
                Text(L("2~3개 추천"))
                    .font(QNFont.caption(11))
                    .foregroundStyle(QNColor.faint)
            }

            customSourceBlock

            HStack(spacing: 6) {
                Image(systemName: "lock")
                    .font(.system(size: 9))
                Text(L("공개 RSS와 공개 글만 읽어요. 계정·추적 없음. 본문은 이 Mac에만 저장돼요."))
                    .font(QNFont.caption(10.5))
            }
            .foregroundStyle(QNColor.faint)
        }
    }

    private var languageToggleRow: some View {
        HStack(spacing: 6) {
            ForEach(ContentLanguage.allCases, id: \.self) { language in
                let isEnabled = enabledLanguages.contains(language)
                let isEditing = editingLanguage == language
                Button {
                    selectLanguage(language)
                } label: {
                    HStack(spacing: 5) {
                        Text(language == .japanese ? "日本語" : "English")
                            .font(QNFont.caption(12).weight(isEditing ? .semibold : .regular))
                        Image(systemName: isEnabled ? "checkmark.circle.fill" : "circle")
                            .font(.system(size: 9))
                            .opacity(isEnabled ? 1 : 0.5)
                    }
                    .foregroundStyle(isEditing ? QNColor.accentInk : QNColor.textSoft)
                    .padding(.horizontal, 11)
                    .padding(.vertical, 6)
                    .background(
                        Capsule(style: .continuous)
                            .fill(isEditing ? QNColor.accent : QNColor.surface2)
                    )
                }
                .buttonStyle(.plain)
                .accessibilityLabel(language == .japanese ? L("일본어") : L("영어"))
                .accessibilityValue(isEnabled ? L("사용함") : L("사용 안 함"))
            }
            Spacer()
            Toggle(L("이 언어 사용"), isOn: Binding(
                get: { enabledLanguages.contains(editingLanguage) },
                set: { setEditingLanguageEnabled($0) }
            ))
            .toggleStyle(.switch)
            .controlSize(.mini)
            .font(QNFont.caption(10.5))
            .disabled(enabledLanguages.count <= 1 && enabledLanguages.contains(editingLanguage))
        }
    }

    private func selectLanguage(_ language: ContentLanguage) {
        editingLanguage = language
        enabledLanguages.insert(language)
    }

    private func setEditingLanguageEnabled(_ enabled: Bool) {
        if enabled {
            enabledLanguages.insert(editingLanguage)
        } else if enabledLanguages.count > 1 {
            enabledLanguages.remove(editingLanguage)
        }
    }

    private func categoryCard(_ item: CategoryCatalog.Item) -> some View {
        let isOn = selected.contains(item.japanese)
        return Button {
            var values = selections[editingLanguage] ?? []
            if isOn {
                guard values.count > 1 else { return }
                values.remove(item.japanese)
            } else {
                values.insert(item.japanese)
            }
            selections[editingLanguage] = values
        } label: {
            HStack(spacing: 9) {
                Text(item.symbol)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(isOn ? QNColor.accentInk : QNColor.muted)
                    .frame(width: 26, height: 26)
                    .background(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .fill(isOn ? QNColor.accent : QNColor.surface2)
                    )
                VStack(alignment: .leading, spacing: 0) {
                    Text(editingLanguage == .japanese ? item.japanese : item.english)
                        .font(QNFont.jp(13, weight: .medium))
                        .foregroundStyle(QNColor.text)
                    Text(L(item.korean))
                        .font(QNFont.caption(10))
                        .foregroundStyle(QNColor.muted)
                }
                Spacer(minLength: 0)
                if isOn {
                    Image(systemName: "checkmark")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(QNColor.accent)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(
                RoundedRectangle(cornerRadius: QN.rMD, style: .continuous)
                    .fill(isOn ? QNColor.accent.opacity(0.07) : QNColor.surface)
            )
            .overlay(
                RoundedRectangle(cornerRadius: QN.rMD, style: .continuous)
                    .strokeBorder(isOn ? QNColor.accent.opacity(0.45) : QNColor.line, lineWidth: 1)
            )
            .contentShape(RoundedRectangle(cornerRadius: QN.rMD, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(editingLanguage == .japanese ? item.japanese : item.english) \(L(item.korean))")
        .accessibilityValue(isOn ? L("선택됨") : L("선택 안 됨"))
    }

    private var customSourceBlock: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(L("직접 추가"))
                .font(QNFont.caption(11).weight(.semibold))
                .foregroundStyle(QNColor.textSoft)
            Text(L("note.com 주소나 영어권 RSS·기사 주소를 넣을 수 있어요."))
                .font(QNFont.caption(10.5))
                .foregroundStyle(QNColor.faint)

            HStack(spacing: 7) {
                HStack(spacing: 6) {
                    Image(systemName: "link")
                        .font(.system(size: 10))
                        .foregroundStyle(QNColor.faint)
                    TextField(L("note.com/hikari_tabi"), text: $draftURL)
                        .textFieldStyle(.plain)
                        .font(QNFont.caption(12))
                        .onSubmit(addCustomURL)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .background(
                    RoundedRectangle(cornerRadius: QN.rSM, style: .continuous)
                        .fill(QNColor.surface)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: QN.rSM, style: .continuous)
                        .strokeBorder(QNColor.line, lineWidth: 1)
                )

                Button(L("추가"), action: addCustomURL)
                    .buttonStyle(QNSecondaryButtonStyle())
                    .disabled(draftURL.trimmingCharacters(in: .whitespaces).isEmpty)
            }

            if let urlError {
                Text(urlError)
                    .font(QNFont.caption(10.5))
                    .foregroundStyle(QNColor.danger)
            }

            ForEach(customURLs, id: \.self) { url in
                HStack(spacing: 7) {
                    Image(systemName: "dot.radiowaves.left.and.right")
                        .font(.system(size: 9))
                        .foregroundStyle(QNColor.jade)
                    Text(url.replacingOccurrences(of: "https://", with: ""))
                        .font(QNFont.caption(10.5))
                        .foregroundStyle(QNColor.textSoft)
                        .lineLimit(1)
                    QNPill(text: L("준비됨"), color: QNColor.jade)
                    Spacer()
                    Button {
                        customURLs.removeAll { $0 == url }
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 8, weight: .semibold))
                            .foregroundStyle(QNColor.muted)
                            .frame(width: 18, height: 18)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(L("삭제"))
                }
                .padding(.horizontal, 2)
            }
        }
    }

    private func addCustomURL() {
        let raw = draftURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else { return }
        guard let parsed = SourceURLParser.parse(raw) else {
            urlError = L("주소를 확인해 주세요.")
            return
        }
        let canonical = parsed.canonicalURL.absoluteString
        guard !customURLs.contains(canonical) else {
            urlError = L("이미 추가한 소스예요.")
            return
        }
        customURLs.append(canonical)
        draftURL = ""
        urlError = nil
    }

    // MARK: - Step 2

    private var rhythmStep: some View {
        VStack(alignment: .leading, spacing: 22) {
            VStack(alignment: .leading, spacing: 6) {
                Text(L("얼마나 자주 보여드릴까요?"))
                    .font(QNFont.display(25))
                    .foregroundStyle(QNColor.text)
                Text(L("앱을 보고 있지 않아도 괜찮아요. 제목 하나가 헤드라인으로 잠깐 나타나고, 한 번 읽어준 뒤 사라져요."))
                    .font(QNFont.body(12.5))
                    .foregroundStyle(QNColor.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }

            settingBlock(
                title: L("노출 간격"),
                detail: L("새 글 사이")
            ) {
                HStack(spacing: 6) {
                    ForEach([15, 30, 60, 120], id: \.self) { minutes in
                        choicePill(
                            label: minutes >= 60 ? L("%d시간", minutes / 60) : L("%d분", minutes),
                            selected: intervalMinutes == minutes
                        ) {
                            intervalMinutes = minutes
                        }
                    }
                }
            }

            settingBlock(
                title: L("유지 시간"),
                detail: L("뒤 사라져요")
            ) {
                HStack(spacing: 6) {
                    ForEach([8, 12, 20], id: \.self) { seconds in
                        choicePill(label: L("%d초", seconds), selected: holdSeconds == seconds) {
                            holdSeconds = seconds
                        }
                    }
                    Text(L("마우스를 올리면 멈춰요"))
                        .font(QNFont.caption(10.5))
                        .foregroundStyle(QNColor.faint)
                        .padding(.leading, 4)
                }
            }

            VStack(alignment: .leading, spacing: 6) {
                Toggle(isOn: $autoSpeak) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(L("나타날 때 한 번 읽어주기"))
                            .font(QNFont.body(12.5))
                            .foregroundStyle(QNColor.text)
                        Text(L("Kyoko · 0.7배속 · 설정에서 끌 수 있어요"))
                            .font(QNFont.caption(10.5))
                            .foregroundStyle(QNColor.faint)
                    }
                }
                .toggleStyle(.switch)
                .controlSize(.small)

                Toggle(isOn: $quietHours) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(L("조용한 시간"))
                            .font(QNFont.body(12.5))
                            .foregroundStyle(QNColor.text)
                        Text(L("22:00–08:00에는 띄우지 않아요"))
                            .font(QNFont.caption(10.5))
                            .foregroundStyle(QNColor.faint)
                    }
                }
                .toggleStyle(.switch)
                .controlSize(.small)
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: QN.rLG, style: .continuous)
                    .fill(QNColor.surface)
            )
            .overlay(
                RoundedRectangle(cornerRadius: QN.rLG, style: .continuous)
                    .strokeBorder(QNColor.line, lineWidth: 1)
            )

            HStack(spacing: 8) {
                Image(systemName: "sparkles")
                    .font(.system(size: 11))
                    .foregroundStyle(QNColor.gold)
                Text(L("점수도, 스트릭도, 알림도 없어요. 읽은 글자는 재생하거나 단어를 누를 때만 조용히 담겨요."))
                    .font(QNFont.caption(11))
                    .foregroundStyle(QNColor.textSoft)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(12)
            .background(
                RoundedRectangle(cornerRadius: QN.rMD, style: .continuous)
                    .fill(QNColor.gold.opacity(0.08))
            )

            if !model.translationSetupReady {
                HStack(spacing: 8) {
                    Image(systemName: "character.book.closed")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(QNColor.accent)
                    Text(L("시작하기 전에 필요한 Apple 번역 언어팩을 먼저 준비할게요."))
                        .font(QNFont.caption(11))
                        .foregroundStyle(QNColor.textSoft)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private func settingBlock<Content: View>(
        title: String,
        detail: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(title)
                    .font(QNFont.body(12.5).weight(.medium))
                    .foregroundStyle(QNColor.text)
                Text("· \(detail)")
                    .font(QNFont.caption(10.5))
                    .foregroundStyle(QNColor.faint)
                Spacer()
            }
            content()
        }
    }

    private func choicePill(label: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(label)
                .font(QNFont.caption(12).weight(selected ? .semibold : .regular))
                .foregroundStyle(selected ? QNColor.accentInk : QNColor.textSoft)
                .padding(.horizontal, 13)
                .padding(.vertical, 6)
                .background(
                    Capsule(style: .continuous)
                        .fill(selected ? QNColor.accent : QNColor.surface2)
                )
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    // MARK: - Footer

    private var footer: some View {
        HStack(spacing: 10) {
            if step == 0 {
                Button(L("기본값으로 계속")) {
                    requestFinish()
                }
                .buttonStyle(.plain)
                .font(QNFont.caption(11.5))
                .foregroundStyle(QNColor.muted)
            } else {
                Button {
                    withAnimation(.easeOut(duration: 0.18)) { step = 0 }
                } label: {
                    HStack(spacing: 3) {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 9, weight: .semibold))
                        Text(L("이전"))
                    }
                }
                .buttonStyle(QNSecondaryButtonStyle())
            }

            Spacer()

            Text(
                step == 0
                    ? L("조용하게 시작해요. 메뉴바에서 언제든 멈출 수 있어요.")
                    : L("%d분마다 · %d초 동안 · 자동 1회", intervalMinutes, holdSeconds)
            )
                .font(QNFont.caption(10.5))
                .foregroundStyle(QNColor.faint)
                .lineLimit(1)

            Button {
                if step == 0 {
                    withAnimation(.easeOut(duration: 0.18)) { step = 1 }
                } else {
                    requestFinish()
                }
            } label: {
                HStack(spacing: 5) {
                    Text(step == 0 ? L("다음 · 노출 리듬") : L("시작하기"))
                    Image(systemName: step == 0 ? "arrow.right" : "checkmark")
                        .font(.system(size: 9, weight: .bold))
                }
            }
            .buttonStyle(QNPrimaryButtonStyle())
            .disabled(selected.isEmpty)
        }
    }

    private func requestFinish() {
        if model.translationSetupReady {
            finish()
        } else {
            withAnimation(.easeOut(duration: 0.2)) { showTranslationGate = true }
        }
    }

    private func finish() {
        model.completeOnboarding(
            categories: orderedSelection(for: .japanese).isEmpty ? ["旅行"] : orderedSelection(for: .japanese),
            englishCategories: orderedSelection(for: .english).isEmpty ? ["Travel", "Life", "Culture"] : orderedSelection(for: .english),
            enabledLanguages: ContentLanguage.allCases.filter { enabledLanguages.contains($0) },
            customURLs: customURLs,
            intervalMinutes: intervalMinutes,
            holdSeconds: holdSeconds,
            autoSpeak: autoSpeak,
            quietHours: quietHours
        )
    }
}

// MARK: - Floating card preview

private struct FloatingPreview: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                Circle()
                    .fill(QNColor.accent)
                    .frame(width: 6, height: 6)
                Text(L("새 글"))
                    .font(QNFont.caption(10.5).weight(.semibold))
                    .foregroundStyle(QNColor.accent)
                Text("·")
                    .foregroundStyle(QNColor.faint)
                Text(L("여행"))
                    .font(QNFont.caption(10.5))
                    .foregroundStyle(QNColor.muted)
                Spacer()
                Text(L("방금"))
                    .font(QNFont.caption(10))
                    .foregroundStyle(QNColor.faint)
                Image(systemName: "xmark")
                    .font(.system(size: 8, weight: .semibold))
                    .foregroundStyle(QNColor.faint)
                    .padding(.leading, 2)
            }
            .padding(.bottom, 10)

            RubyText(text: "京都で、ひとり旅", size: 22, weight: .semibold, showRuby: true, maxLines: 2)
                .fixedSize(horizontal: false, vertical: true)
            Text("쿄-토데, 히토리타비")
                .font(QNFont.pron(12))
                .foregroundStyle(QNColor.jade)
                .padding(.top, 3)
            Text("교토에서, 혼자 여행")
                .font(QNFont.meaning(12))
                .foregroundStyle(QNColor.textSoft)
                .padding(.top, 2)

            HStack(spacing: 6) {
                Text("はるか")
                Text("·")
                Text(L("4분"))
                Spacer()
                QNPill(text: L("열기"), color: QNColor.accent, filled: true)
            }
            .font(QNFont.caption(10.5))
            .foregroundStyle(QNColor.muted)
            .padding(.top, 14)

            HStack(spacing: 5) {
                Image(systemName: "waveform")
                    .font(.system(size: 9))
                Text(L("자동 읽기 · 0.7× · 12초"))
                Spacer()
                Text(L("12초 남음"))
                    .monospacedDigit()
            }
            .font(QNFont.caption(10))
            .foregroundStyle(QNColor.faint)
            .padding(.top, 8)
        }
        .padding(16)
        .background(
            ZStack {
                VisualEffectView(material: .popover, blending: .withinWindow)
                QNColor.surface.opacity(0.88)
            }
        )
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(QNColor.line, lineWidth: 1)
        )
        .overlay(alignment: .bottom) {
            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    QNColor.surface3
                    QNColor.accent
                        .frame(width: proxy.size.width * 0.68)
                }
            }
            .frame(height: 3)
        }
        .shadow(color: .black.opacity(0.12), radius: 22, y: 12)
        .rotationEffect(.degrees(-1.2))
        .frame(maxWidth: 340)
    }
}

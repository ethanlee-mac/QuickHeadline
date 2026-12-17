import SwiftUI
import QuickHeadlineCore

struct RootView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        ZStack {
            QNColor.bg.ignoresSafeArea()

            if !model.settings.hasOnboarded {
                OnboardingView()
                    .transition(.opacity)
            } else if !model.didCheckTranslationSetup {
                TranslationSetupCheckingView()
                    .transition(.opacity)
            } else if !model.translationSetupReady {
                TranslationSetupGateView()
                    .transition(.opacity)
            } else if let article = model.readingArticle {
                ReaderView(article: article)
                    .transition(.opacity)
            } else {
                MainShellView()
                    .transition(.opacity)
            }
        }
        .overlay(alignment: .bottom) {
            if let toast = model.toast {
                ToastView(toast: toast)
                    .padding(.bottom, 26)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                    .zIndex(20)
            }
        }
        .animation(.easeOut(duration: 0.22), value: model.toast?.id)
        .animation(.easeOut(duration: 0.2), value: model.settings.hasOnboarded)
        .animation(.easeOut(duration: 0.2), value: model.didCheckTranslationSetup)
        .animation(.easeOut(duration: 0.2), value: model.translationSetupReady)
        .animation(.easeOut(duration: 0.2), value: model.readingArticleID)
        .onAppear {
            model.openWindowAction = openWindow
        }
        .sheet(isPresented: $model.showingDebugPanel) {
            DebugPanelView()
        }
        .sheet(isPresented: $model.showingAddSource) {
            AddSourceSheet()
                .environmentObject(model)
        }
    }
}

private struct ToastView: View {
    let toast: QNToast

    var body: some View {
        HStack(spacing: 10) {
            Circle()
                .fill(QNColor.accent)
                .frame(width: 7, height: 7)
            VStack(alignment: .leading, spacing: 1) {
                Text(toast.title)
                    .font(QNFont.body(12.5).weight(.semibold))
                    .foregroundStyle(QNColor.text)
                    .lineLimit(2)
                if let detail = toast.detail {
                    Text(detail)
                        .font(QNFont.caption(11))
                        .foregroundStyle(QNColor.muted)
                        .lineLimit(1)
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(
            ZStack {
                VisualEffectView(material: .hudWindow, blending: .withinWindow)
                QNColor.surface.opacity(0.82)
            }
        )
        .clipShape(Capsule(style: .continuous))
        .overlay(Capsule(style: .continuous).strokeBorder(QNColor.line, lineWidth: 1))
        .shadow(color: .black.opacity(0.16), radius: 18, y: 8)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Main shell

struct MainShellView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        HStack(spacing: 0) {
            SidebarView()
                .frame(width: QN.sidebarWidth)
            Rectangle()
                .fill(QNColor.line)
                .frame(width: 1)
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(QNColor.bg)
    }

    @ViewBuilder
    private var content: some View {
        switch model.section {
        case .feed, .allArticles:
            FeedView()
        case .games:
            GamesView()
        case .collection:
            CollectionView()
        }
    }
}

struct SidebarView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            brand
                .padding(.horizontal, 18)
                .padding(.top, 18)
                .padding(.bottom, 14)

            languageSwitch
                .padding(.horizontal, 14)
                .padding(.bottom, 14)

            VStack(spacing: 3) {
                navRow(
                    .feed,
                    title: L("새 소식"),
                    symbol: "sparkles",
                    count: model.unreadCount,
                    emphasize: model.unreadCount > 0
                )
                navRow(
                    .allArticles,
                    title: L("전체 글"),
                    symbol: "text.book.closed",
                    count: model.articles.count,
                    emphasize: false
                )
                if model.canSeeGames {
                    navRow(
                        .games,
                        title: L("한 판"),
                        symbol: "puzzlepiece",
                        count: 0,
                        emphasize: false
                    )
                }
                if model.settings.selectedLanguage.usesCharacterCoverage {
                    navRow(
                        .collection,
                        title: L("글자 도감"),
                        symbol: "character.book.closed",
                        count: model.knownCharacterCount,
                        emphasize: false
                    )
                }
            }
            .padding(.horizontal, 10)

            Divider()
                .overlay(QNColor.line)
                .padding(.horizontal, 18)
                .padding(.vertical, 14)

            HStack {
                Text(L("카테고리"))
                    .font(QNFont.caption(11).weight(.semibold))
                    .foregroundStyle(QNColor.muted)
                    .textCase(.uppercase)
                    .tracking(0.6)
                Spacer()
                Button {
                    model.settingsPage = .categories
                    openSettings()
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(QNColor.muted)
                        .frame(width: 20, height: 20)
                }
                .buttonStyle(.plain)
                .help(L("카테고리 설정"))
                .accessibilityLabel(L("카테고리 설정"))
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 6)

            ScrollView {
                VStack(spacing: 2) {
                    ForEach(model.sourceCategories, id: \.self) { category in
                        categoryRow(category)
                    }
                    if model.sourceCategories.isEmpty {
                        Text(L("카테고리를 골라 주세요"))
                            .font(QNFont.caption(11))
                            .foregroundStyle(QNColor.faint)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                    }
                }
                .padding(.horizontal, 10)
            }

            Spacer(minLength: 12)

            Divider()
                .overlay(QNColor.line)
                .padding(.horizontal, 18)

            VStack(spacing: 4) {
                Button {
                    model.settingsPage = .general
                    openSettings()
                } label: {
                    HStack(spacing: 9) {
                        Image(systemName: "slider.horizontal.3")
                            .font(.system(size: 12))
                        Text(L("설정"))
                            .font(QNFont.body(13))
                        Spacer()
                    }
                    .foregroundStyle(QNColor.textSoft)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(RoundedRectangle(cornerRadius: QN.rMD, style: .continuous))
                }
                .buttonStyle(.plain)
                .padding(.horizontal, 10)

                TimelineView(.periodic(from: .now, by: 30)) { _ in
                    HStack(spacing: 7) {
                        Image(systemName: model.isCollecting ? "arrow.triangle.2.circlepath" : "clock")
                            .font(.system(size: 10))
                            .foregroundStyle(model.isCollecting ? QNColor.jade : QNColor.faint)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(model.isCollecting ? L("새 글을 모으는 중") : L("%d분마다 확인해요", model.settings.collectIntervalMinutes))
                                .font(QNFont.caption(10.5))
                                .foregroundStyle(QNColor.muted)
                            Text(model.isCollecting ? L("잠시만 기다려 주세요") : L("다음 확인 %@", model.nextCollectionText))
                                .font(QNFont.caption(10))
                                .foregroundStyle(QNColor.faint)
                        }
                        Spacer()
                    }
                    .padding(.horizontal, 20)
                    .padding(.vertical, 10)
                }
            }
            .padding(.bottom, 6)
        }
        .background(QNColor.surface.opacity(0.55))
    }

    private var brand: some View {
        HStack(spacing: 10) {
            ZStack {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(QNColor.accent)
                Text(model.settings.selectedLanguage == .japanese ? "あ" : "A")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(.white)
            }
            .frame(width: 32, height: 32)
            VStack(alignment: .leading, spacing: 0) {
                Text("QuickHeadline")
                    .font(.system(size: 14.5, weight: .semibold))
                    .foregroundStyle(QNColor.text)
                Text(L("조용한 읽기"))
                    .font(QNFont.caption(10.5))
                    .foregroundStyle(QNColor.muted)
            }
            Spacer()
        }
    }

    @ViewBuilder
    private var languageSwitch: some View {
        let languages = model.availableLanguages
        if languages.count > 1 {
            HStack(spacing: 2) {
                ForEach(languages, id: \.self) { language in
                    let selected = model.settings.selectedLanguage == language
                    Button {
                        model.setSelectedLanguage(language)
                    } label: {
                        Text(language == .japanese ? "日本語" : "English")
                            .font(QNFont.caption(11.5).weight(selected ? .semibold : .regular))
                            .foregroundStyle(selected ? QNColor.text : QNColor.muted)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 6)
                            .background(
                                RoundedRectangle(cornerRadius: QN.rSM, style: .continuous)
                                    .fill(selected ? QNColor.surface : Color.clear)
                            )
                            .contentShape(RoundedRectangle(cornerRadius: QN.rSM, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(language == .japanese ? L("일본어") : L("영어"))
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
            .padding(2)
            .background(
                RoundedRectangle(cornerRadius: QN.rSM + 2, style: .continuous)
                    .fill(QNColor.surface2)
            )
        }
    }

    private func navRow(_ section: SidebarSection, title: String, symbol: String, count: Int, emphasize: Bool) -> some View {
        Button {
            model.section = section
            model.showingUnreadOnly = section == .feed
            if section != .allArticles { model.selectedCategory = nil }
        } label: {
            HStack(spacing: 9) {
                Image(systemName: symbol)
                    .font(.system(size: 12, weight: .medium))
                    .frame(width: 16)
                Text(title)
                    .font(QNFont.body(13).weight(model.section == section ? .semibold : .regular))
                Spacer()
                if count > 0 {
                    Text("\(count)")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(emphasize ? QNColor.accentInk : QNColor.muted)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(
                            Capsule().fill(emphasize ? QNColor.accent : QNColor.surface3)
                        )
                }
            }
            .foregroundStyle(model.section == section ? QNColor.text : QNColor.textSoft)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(
                RoundedRectangle(cornerRadius: QN.rMD, style: .continuous)
                    .fill(model.section == section ? QNColor.surface2 : Color.clear)
            )
            .contentShape(RoundedRectangle(cornerRadius: QN.rMD, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private func categoryRow(_ category: String) -> some View {
        let selected = model.selectedCategory == category && (model.section == .feed || model.section == .allArticles)
        return Button {
            model.selectedCategory = category
            model.section = .allArticles
            model.showingUnreadOnly = false
        } label: {
            HStack(spacing: 9) {
                Text(CategoryCatalog.symbol(category, language: model.settings.selectedLanguage))
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(selected ? QNColor.accent : QNColor.muted)
                    .frame(width: 20, height: 20)
                    .background(
                        RoundedRectangle(cornerRadius: 5, style: .continuous)
                            .fill(selected ? QNColor.accent.opacity(0.12) : QNColor.surface2)
                    )
                Text(CategoryCatalog.label(category, language: model.settings.selectedLanguage))
                    .font(QNFont.body(12.5))
                    .foregroundStyle(selected ? QNColor.text : QNColor.textSoft)
                Spacer()
                Text("\(model.categoryCount(category))")
                    .font(.system(size: 10.5))
                    .foregroundStyle(QNColor.faint)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(
                RoundedRectangle(cornerRadius: QN.rSM, style: .continuous)
                    .fill(selected ? QNColor.accent.opacity(0.08) : Color.clear)
            )
            .contentShape(RoundedRectangle(cornerRadius: QN.rSM, style: .continuous))
        }
        .buttonStyle(.plain)
    }
}

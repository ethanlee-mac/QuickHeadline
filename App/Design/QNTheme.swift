import SwiftUI
import AppKit
import QuickHeadlineCore

// MARK: - Localization

/// All UI copy goes through this helper so the String Catalog can be audited.
func L(_ key: String) -> String {
    NSLocalizedString(key, comment: "")
}

func L(_ key: String, _ arguments: CVarArg...) -> String {
    String(format: NSLocalizedString(key, comment: ""), arguments: arguments)
}

// MARK: - Colors

enum QNColor {
    static let bg = dynamic(0xF7F5F2, 0x0F1420)
    static let surface = dynamic(0xFFFFFF, 0x18202F)
    static let surface2 = dynamic(0xF0EDE8, 0x202A3C)
    static let surface3 = dynamic(0xE8E4DC, 0x2A3548)
    static let text = dynamic(0x1B2230, 0xF2F3F7)
    static let textSoft = dynamic(0x3C4658, 0xD6DAE3)
    static let muted = dynamic(0x6B7280, 0x9AA3B5)
    static let faint = dynamic(0x9AA1AE, 0x6E788C)
    static let line = dynamic(0xE5E0D8, 0x2A3548)
    static let lineStrong = dynamic(0xD5CEC4, 0x3A465C)
    static let accent = dynamic(0xF2453D, 0xFF5A52)
    static let accentInk = dynamic(0xFFFFFF, 0x1B0A09)
    static let jade = dynamic(0x2FA48A, 0x45C3A6)
    static let gold = dynamic(0xD99A00, 0xF5B84B)
    static let danger = dynamic(0xD93A32, 0xFF6B63)

    static let accentSoft = Color.accentColor.opacity(0.10)
    static let jadeSoft = jade.opacity(0.12)
    static let goldSoft = gold.opacity(0.14)

    static func dynamic(_ light: UInt32, _ dark: UInt32) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            return NSColor(hex: isDark ? dark : light)
        })
    }
}

private extension NSColor {
    convenience init(hex: UInt32) {
        let r = CGFloat((hex >> 16) & 0xFF) / 255
        let g = CGFloat((hex >> 8) & 0xFF) / 255
        let b = CGFloat(hex & 0xFF) / 255
        self.init(srgbRed: r, green: g, blue: b, alpha: 1)
    }
}

// MARK: - Type scale

enum QNFont {
    static func display(_ size: CGFloat = 28) -> Font { .system(size: size, weight: .semibold) }
    static func title(_ size: CGFloat = 20) -> Font { .system(size: size, weight: .semibold) }
    static func body(_ size: CGFloat = 15) -> Font { .system(size: size, weight: .regular) }
    static func caption(_ size: CGFloat = 12) -> Font { .system(size: size, weight: .regular) }
    static func jp(_ size: CGFloat, weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight)
    }
    static func pron(_ size: CGFloat = 13) -> Font { .system(size: size, weight: .semibold) }
    static func meaning(_ size: CGFloat = 13.5) -> Font { .system(size: size, weight: .regular) }
}

// MARK: - Spacing & shape

enum QN {
    static let s1: CGFloat = 4
    static let s2: CGFloat = 8
    static let s3: CGFloat = 12
    static let s4: CGFloat = 16
    static let s5: CGFloat = 24
    static let s6: CGFloat = 32
    static let s7: CGFloat = 40
    static let s8: CGFloat = 48

    static let rSM: CGFloat = 6
    static let rMD: CGFloat = 10
    static let rLG: CGFloat = 16
    static let rXL: CGFloat = 22

    static let sidebarWidth: CGFloat = 240
    static let readerWidth: CGFloat = 700
    static let railWidth: CGFloat = 280
}

// MARK: - Reusable surfaces

struct QNCard<Content: View>: View {
    var padding: CGFloat = QN.s4
    var radius: CGFloat = QN.rLG
    @ViewBuilder var content: Content

    var body: some View {
        content
            .padding(padding)
            .background(
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .fill(QNColor.surface)
            )
            .overlay(
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .strokeBorder(QNColor.line.opacity(0.7), lineWidth: 1)
            )
    }
}

struct QNPill: View {
    var text: String
    var color: Color = QNColor.jade
    var filled: Bool = false

    var body: some View {
        Text(text)
            .font(QNFont.caption(11).weight(.medium))
            .foregroundStyle(filled ? QNColor.accentInk : color)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(
                Capsule(style: .continuous)
                    .fill(filled ? color : color.opacity(0.12))
            )
    }
}

struct QNIconButton: View {
    var systemName: String
    var help: String
    var action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(QNColor.muted)
                .frame(width: 30, height: 30)
                .background(
                    RoundedRectangle(cornerRadius: QN.rSM, style: .continuous)
                        .fill(hovering ? QNColor.surface2 : Color.clear)
                )
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(help)
        .accessibilityLabel(help)
    }
}

struct QNPrimaryButtonStyle: ButtonStyle {
    var fullWidth: Bool = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(QNFont.body(14).weight(.semibold))
            .foregroundStyle(QNColor.accentInk)
            .padding(.horizontal, 16)
            .padding(.vertical, 9)
            .frame(maxWidth: fullWidth ? .infinity : nil)
            .background(
                RoundedRectangle(cornerRadius: QN.rMD, style: .continuous)
                    .fill(QNColor.accent.opacity(configuration.isPressed ? 0.82 : 1))
            )
            .contentShape(Rectangle())
    }
}

struct QNSecondaryButtonStyle: ButtonStyle {
    var fullWidth: Bool = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(QNFont.body(14).weight(.medium))
            .foregroundStyle(QNColor.text)
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .frame(maxWidth: fullWidth ? .infinity : nil)
            .background(
                RoundedRectangle(cornerRadius: QN.rMD, style: .continuous)
                    .fill(configuration.isPressed ? QNColor.surface3 : QNColor.surface2)
            )
            .overlay(
                RoundedRectangle(cornerRadius: QN.rMD, style: .continuous)
                    .strokeBorder(QNColor.line, lineWidth: 1)
            )
            .contentShape(Rectangle())
    }
}

// MARK: - Progress

struct QNMeter: View {
    var value: Double
    var height: CGFloat = 6
    var tint: Color = QNColor.accent

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(QNColor.surface3)
                Capsule()
                    .fill(
                        LinearGradient(
                            colors: [tint, tint.opacity(0.72)],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )
                    .frame(width: max(0, min(1, value / 100)) * proxy.size.width)
            }
        }
        .frame(height: height)
        .accessibilityValue("\(Int(value.rounded()))%")
    }
}

struct QNRing: View {
    var value: Double
    var size: CGFloat = 38
    var lineWidth: CGFloat = 3.5

    var body: some View {
        ZStack {
            Circle().stroke(QNColor.surface3, lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: max(0.01, min(1, value / 100)))
                .stroke(QNColor.accent, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
            Text("\(value, specifier: "%.1f")%")
                .font(.system(size: 9.5, weight: .semibold))
                .foregroundStyle(QNColor.textSoft)
                .minimumScaleFactor(0.7)
                .lineLimit(1)
                .padding(2)
        }
        .frame(width: size, height: size)
        .accessibilityLabel(L("이 글 읽기 비율"))
        .accessibilityValue("\(value, specifier: "%.1f")%")
    }
}

// MARK: - Hover

struct HoverHighlight: ViewModifier {
    @State private var hovering = false
    var color: Color = QNColor.surface2

    func body(content: Content) -> some View {
        content
            .background(
                RoundedRectangle(cornerRadius: QN.rLG, style: .continuous)
                    .fill(hovering ? color : Color.clear)
            )
            .onHover { hovering = $0 }
    }
}

// MARK: - Material

struct VisualEffectView: NSViewRepresentable {
    var material: NSVisualEffectView.Material = .popover
    var blending: NSVisualEffectView.BlendingMode = .behindWindow

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = material
        view.blendingMode = blending
        view.state = .active
        view.isEmphasized = false
        return view
    }

    func updateNSView(_ view: NSVisualEffectView, context: Context) {
        view.material = material
        view.blendingMode = blending
    }
}

// MARK: - Date helpers

enum QNFormat {
    static let relative: RelativeDateTimeFormatter = {
        let f = RelativeDateTimeFormatter()
        f.unitsStyle = .full
        return f
    }()

    static func age(_ date: Date, now: Date = Date()) -> String {
        let delta = now.timeIntervalSince(date)
        if delta < 60 { return L("방금") }
        if delta < 3600 { return L("%d분 전", Int(delta / 60)) }
        if delta < 86_400 { return L("%d시간 전", Int(delta / 3600)) }
        if delta < 172_800 { return L("어제") }
        return date.formatted(.dateTime.month(.abbreviated).day())
    }

    static func shortDate(_ date: Date) -> String {
        date.formatted(.dateTime.year().month(.twoDigits).day(.twoDigits))
    }

    static func minutes(_ seconds: TimeInterval) -> String {
        let minutes = max(0, Int(seconds.rounded(.up) / 60))
        if minutes <= 0 { return L("곧") }
        return L("%d분 후", minutes)
    }
}

// MARK: - Category copy

enum CategoryCatalog {
    struct Item: Identifiable, Hashable {
        var id: String { japanese }
        var japanese: String
        var symbol: String
        var korean: String
        var english: String
    }

    static let all: [Item] = [
        Item(japanese: "旅行", symbol: "旅", korean: "여행", english: "Travel"),
        Item(japanese: "暮らし", symbol: "暮", korean: "일상", english: "Daily life"),
        Item(japanese: "食べ物", symbol: "食", korean: "음식", english: "Food"),
        Item(japanese: "エッセイ", symbol: "文", korean: "에세이", english: "Essay"),
        Item(japanese: "マンガ", symbol: "漫", korean: "만화·창작", english: "Manga"),
        Item(japanese: "IT・仕事", symbol: "仕", korean: "IT·일", english: "IT · Work")
    ]

    static let englishAll: [Item] = [
        Item(japanese: "Travel", symbol: "T", korean: "여행", english: "Travel"),
        Item(japanese: "Life", symbol: "L", korean: "일상", english: "Life"),
        Item(japanese: "Culture", symbol: "C", korean: "문화", english: "Culture"),
        Item(japanese: "News", symbol: "N", korean: "뉴스", english: "News")
    ]

    static func items(for language: ContentLanguage) -> [Item] {
        language == .japanese ? all : englishAll
    }

    static func item(_ category: String, language: ContentLanguage = .japanese) -> Item? {
        items(for: language).first(where: { $0.japanese == category })
    }

    static func label(_ japanese: String, language: ContentLanguage = .japanese) -> String {
        guard let item = item(japanese, language: language) else { return japanese }
        // The category is content; show the localized label around it.
        return L(item.korean)
    }

    static func symbol(_ japanese: String, language: ContentLanguage = .japanese) -> String {
        item(japanese, language: language)?.symbol ?? String(japanese.prefix(1))
    }

    static func korean(_ japanese: String, language: ContentLanguage = .japanese) -> String {
        item(japanese, language: language)?.korean ?? japanese
    }

    static func englishName(_ category: String, language: ContentLanguage = .japanese) -> String {
        item(category, language: language)?.english ?? category
    }
}


// MARK: - Live countdown

/// The scheduler updates its next fire time outside the app model, so a small
/// TimelineView re-reads the countdown without invalidating whole screens.
struct QNNextExposureText: View {
    @EnvironmentObject private var model: AppModel
    var font: Font = QNFont.body(13)
    var color: Color = QNColor.text

    var body: some View {
        TimelineView(.periodic(from: .now, by: 10)) { _ in
            Text(model.nextExposureText)
                .font(font)
                .foregroundStyle(color)
                .monospacedDigit()
        }
    }
}

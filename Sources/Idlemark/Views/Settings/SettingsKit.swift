import AppKit
import SwiftUI

// The building blocks every Settings page shares, so all pages look and behave the same:
// a header with the page's icon, cards of rows, and pill choices.

/// A Settings page: icon, title and one line about the page, then its cards.
@MainActor
struct SettingsPageView<Accessory: View, Content: View>: View {
    let page: SettingsPage
    let subtitle: String
    var scrolls = true
    @ViewBuilder var accessory: Accessory
    @ViewBuilder var content: Content

    var body: some View {
        let stack = VStack(alignment: .leading, spacing: 22) {
            HStack(spacing: 14) {
                SettingsIcon(symbol: page.symbol, tint: page.tint, size: 40)
                VStack(alignment: .leading, spacing: 2) {
                    Text(page.title).font(.title2.weight(.semibold))
                    Text(subtitle).foregroundStyle(.secondary)
                }
                Spacer(minLength: 12)
                accessory
            }
            content
        }
        .padding(28)
        .frame(maxWidth: .infinity, alignment: .topLeading)

        if scrolls {
            ScrollView { stack }
        } else {
            stack.frame(maxHeight: .infinity, alignment: .top)
        }
    }
}

extension SettingsPageView where Accessory == EmptyView {
    init(page: SettingsPage, subtitle: String, scrolls: Bool = true, @ViewBuilder content: () -> Content) {
        self.page = page
        self.subtitle = subtitle
        self.scrolls = scrolls
        self.accessory = EmptyView()
        self.content = content()
    }
}

/// A titled group of rows on a raised panel, with an optional note underneath.
struct SettingsCard<Content: View>: View {
    var title: String?
    var footer: String?
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let title { SectionTitle(title) }
            VStack(spacing: 0) { content }
                .settingsPanel()
            if let footer {
                Text(footer)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 4)
            }
        }
    }
}

/// One setting: a small icon tile, a name with an optional explanation, and its control on the right.
struct SettingsRow<Control: View>: View {
    var symbol: String?
    var tint = Color(white: 0.45)
    let title: String
    var detail: String?
    @ViewBuilder var control: Control

    var body: some View {
        HStack(spacing: 12) {
            if let symbol { SettingsIcon(symbol: symbol, tint: tint, size: 26) }
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                if let detail {
                    Text(detail)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 12)
            control
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .frame(minHeight: 46)
    }
}

extension SettingsRow where Control == EmptyView {
    init(symbol: String? = nil, tint: Color = Color(white: 0.45), title: String, detail: String? = nil) {
        self.symbol = symbol
        self.tint = tint
        self.title = title
        self.detail = detail
        self.control = EmptyView()
    }
}

/// The line between two rows, starting after the icon column.
struct RowDivider: View {
    var body: some View { Divider().padding(.leading, 52) }
}

/// Small capitals above a card or a group of choices.
struct SectionTitle: View {
    let title: String
    var detail: String?

    init(_ title: String, detail: String? = nil) {
        self.title = title
        self.detail = detail
    }

    var body: some View {
        HStack {
            Text(title.uppercased()).font(.caption2.weight(.semibold)).tracking(0.6).foregroundStyle(.secondary)
            Spacer()
            if let detail { Text(detail).font(.caption2).foregroundStyle(.tertiary) }
        }
        .padding(.horizontal, 4)
        .accessibilityAddTraits(.isHeader)
    }
}

extension View {
    /// The raised panel Settings uses for cards.
    func settingsPanel() -> some View {
        background(Color(nsColor: .controlBackgroundColor).opacity(0.6),
                   in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Palette.track))
    }

    /// The size of switches in Settings rows.
    func settingsSwitch() -> some View {
        toggleStyle(.switch).controlSize(.small).labelsHidden()
    }

    /// A pop-up menu that's only as wide as its longest choice.
    func settingsMenu() -> some View {
        labelsHidden().fixedSize()
    }
}

/// A row of pill buttons, one of which is chosen.
@MainActor
struct ChoiceChips<Value: Hashable>: View {
    @Binding var selection: Value
    let options: [(Value, String)]
    var symbols: [Value: String] = [:]

    var body: some View {
        HStack(spacing: 6) {
            ForEach(options, id: \.0) { value, title in
                let isSelected = value == selection
                Button {
                    withAnimation(Motion.snappy) { selection = value }
                } label: {
                    HStack(spacing: 5) {
                        if let symbol = symbols[value] { Image(systemName: symbol) }
                        Text(title)
                    }
                    .font(.callout.weight(isSelected ? .semibold : .regular))
                    .lineLimit(1)
                    .fixedSize()
                    .padding(.horizontal, 12)
                    .padding(.vertical, 5)
                    .foregroundStyle(isSelected ? Color.accentColor : Color.primary)
                    .background(Capsule().fill(isSelected ? Color.accentColor.opacity(0.16) : Palette.card))
                    .overlay(Capsule().strokeBorder(isSelected ? Color.accentColor.opacity(0.7) : Palette.track))
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(title)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
    }
}

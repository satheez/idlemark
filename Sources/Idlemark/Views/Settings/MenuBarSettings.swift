import IdlemarkCore
import SwiftUI

/// What shows in the menu bar, how each figure looks, and in what order.
@MainActor
struct MenuBarSettings: View {
    @AppStorage(PrefKey.showMenuBar) private var showMenuBar = true
    @State private var selected: StatKind = .memory
    private var stats: MenuBarStats { .shared }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Menu Bar").font(.title2.weight(.semibold))
                    Text("Choose what shows, in what order, and how each figure looks.")
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Toggle("Show in menu bar", isOn: $showMenuBar)
                    .toggleStyle(.switch)
                    .onChange(of: showMenuBar) { MenuBarController.shared.showMenuBarChanged() }
            }

            MenuBarPreview().opacity(showMenuBar ? 1 : 0.45)

            HStack(alignment: .top, spacing: 16) {
                statList.frame(width: 280)
                editor
            }
            .frame(maxHeight: .infinity)
            .disabled(!showMenuBar)
            .opacity(showMenuBar ? 1 : 0.55)
        }
        .padding(24)
        .onAppear { stats.isPreviewing = true }
        .onDisappear { stats.isPreviewing = false }
    }

    // MARK: - The list

    private var statList: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionTitle("Figures", detail: "Drag to reorder")
            List {
                ForEach(stats.layout.stats) { stat in
                    StatRow(stat: stat, isOn: binding(stat.kind).isEnabled, isSelected: stat.kind == selected)
                        .contentShape(Rectangle())
                        .onTapGesture { withAnimation(Motion.snappy) { selected = stat.kind } }
                        .listRowSeparator(.hidden)
                        .listRowInsets(EdgeInsets(top: 2, leading: 6, bottom: 2, trailing: 6))
                        .listRowBackground(Color.clear)
                }
                .onMove { source, destination in stats.layout.move(from: source, to: destination) }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .padding(.vertical, 6)
            .panel()

            layoutOptions
        }
    }

    /// Settings for all figures together.
    private var layoutOptions: some View {
        @Bindable var model = MenuBarStats.shared
        return VStack(spacing: 0) {
            OptionRow("Show as") {
                ChoiceChips(selection: $model.layout.grouping, options: [
                    (.separate, "Separate"), (.combined, "One item"),
                ])
            }
            Divider().padding(.leading, 12)
            OptionRow("Text size") {
                ChoiceChips(selection: $model.layout.textSize, options: [(.regular, "Regular"), (.small, "Small")])
            }
            Divider().padding(.leading, 12)
            OptionRow("Update") {
                Picker("Update every", selection: $model.layout.seconds) {
                    ForEach(MenuBarLayout.intervals, id: \.self) { seconds in
                        Text(seconds == 1 ? "Every second" : "Every \(seconds) seconds").tag(seconds)
                    }
                }
                .labelsHidden()
                .fixedSize()
            }
            Divider().padding(.leading, 12)
            OptionRow("Click") {
                Picker("When clicked", selection: $model.layout.click) {
                    Text("Show panel").tag(MenuBarLayout.ClickAction.panel)
                    Text("Free Up Memory").tag(MenuBarLayout.ClickAction.freeUp)
                    Text("Open Idlemark").tag(MenuBarLayout.ClickAction.openWindow)
                }
                .labelsHidden()
                .fixedSize()
            }
        }
        .panel()
    }

    // MARK: - The selected figure

    private var editor: some View {
        let kind = selected
        let config = binding(kind)
        return ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                HStack(spacing: 12) {
                    SettingsIcon(symbol: kind.symbol, tint: kind.tint, size: 36)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(kind.title).font(.title3.weight(.semibold))
                        Text(kind.blurb).font(.callout).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Toggle("Show \(kind.title)", isOn: config.isEnabled).toggleStyle(.switch).labelsHidden()
                }

                VStack(alignment: .leading, spacing: 8) {
                    SectionTitle("Style")
                    HStack(spacing: 10) {
                        ForEach(kind.styles) { style in
                            StyleCard(stat: config.wrappedValue, style: style) {
                                withAnimation(Motion.snappy) { config.wrappedValue.style = style }
                            }
                        }
                    }
                }

                if kind.values.count > 1 {
                    VStack(alignment: .leading, spacing: 8) {
                        SectionTitle("Value")
                        ChoiceChips(selection: config.value, options: kind.values.map { ($0, $0.title) })
                    }
                }

                VStack(alignment: .leading, spacing: 8) {
                    SectionTitle("Label")
                    ChoiceChips(selection: config.label, options: [
                        (.icon, "Icon"), (.text, kind.shortLabel), (.none, "None"),
                    ], symbols: [.icon: kind.symbol])
                }

                VStack(alignment: .leading, spacing: 8) {
                    SectionTitle("Color")
                    HStack(spacing: 8) {
                        ForEach(StatColor.allCases) { color in
                            ColorChip(color: color, isSelected: config.wrappedValue.color == color) {
                                withAnimation(Motion.snappy) { config.wrappedValue.color = color }
                            }
                        }
                    }
                }

                Label(note(for: kind), systemImage: "info.circle")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .panel()
        .id(kind)
        .transition(.opacity)
    }

    private func note(for kind: StatKind) -> String {
        switch kind {
        case .memory: "By level follows macOS's memory pressure: green, orange, red."
        case .gpu: "Shows – on Macs that don't report graphics use."
        case .network: "Wi-Fi, Ethernet and cellular. VPN traffic is counted once."
        case .battery: "Shows – on Macs without a battery."
        default: "Figures are read only while shown, so a hidden one costs nothing."
        }
    }

    private func binding(_ kind: StatKind) -> Binding<StatConfig> {
        Binding(
            get: { stats.layout.config(for: kind) },
            set: { new in stats.layout.update(kind) { $0 = new } }
        )
    }
}

extension StatKind {
    /// One line under the figure's name in Settings.
    var blurb: String {
        switch self {
        case .memory: "How much memory is in use"
        case .cpu: "Share of all processor cores in use"
        case .gpu: "How busy the graphics processor is"
        case .network: "Upload and download speed"
        case .diskActivity: "How fast the disk is read and written"
        case .storage: "Space on the startup disk"
        case .swap: "Memory moved out to the disk"
        case .battery: "Charge left"
        }
    }
}

// MARK: - Preview

/// A slice of a real menu bar over a wallpaper, showing exactly what will appear.
@MainActor
private struct MenuBarPreview: View {
    @Environment(\.colorScheme) private var scheme
    private var stats: MenuBarStats { .shared }

    var body: some View {
        let layout = stats.layout
        ZStack(alignment: .top) {
            LinearGradient(
                colors: scheme == .dark
                    ? [Color(red: 0.13, green: 0.16, blue: 0.32), Color(red: 0.32, green: 0.17, blue: 0.38)]
                    : [Color(red: 0.55, green: 0.70, blue: 0.95), Color(red: 0.85, green: 0.70, blue: 0.90)],
                startPoint: .topLeading, endPoint: .bottomTrailing)
            HStack(spacing: layout.grouping == .combined ? 10 : 14) {
                Spacer(minLength: 0)
                if layout.enabled.isEmpty {
                    Image(systemName: "memorychip").font(.system(size: 13))
                } else if layout.grouping == .combined {
                    StatStrip(stats: layout.enabled, textSize: layout.textSize)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 5))
                } else {
                    ForEach(layout.enabled) { StatItemView(stat: $0, textSize: layout.textSize) }
                }
                Image(systemName: "wifi").font(.system(size: 13))
                Text(Date.now, format: .dateTime.weekday(.abbreviated).hour().minute())
                    .font(.system(size: 13))
            }
            .padding(.horizontal, 14)
            .frame(height: 30)
            .background(.ultraThinMaterial)
        }
        .frame(height: 54)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Palette.track))
        .animation(Motion.snappy, value: layout)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Menu bar preview")
    }
}

// MARK: - Pieces

private struct SectionTitle: View {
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
    }
}

private struct OptionRow<Content: View>: View {
    let title: String
    @ViewBuilder var content: Content

    init(_ title: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        HStack {
            Text(title)
            Spacer(minLength: 8)
            content
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }
}

extension View {
    /// The raised panel used on this page.
    fileprivate func panel() -> some View {
        background(Color(nsColor: .controlBackgroundColor).opacity(0.6),
                   in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Palette.track))
    }
}

/// A row of pill buttons, one of which is chosen.
@MainActor
private struct ChoiceChips<Value: Hashable>: View {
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
                    .background(
                        Capsule().fill(isSelected ? Color.accentColor.opacity(0.16) : Palette.card))
                    .overlay(
                        Capsule().strokeBorder(isSelected ? Color.accentColor.opacity(0.7) : Palette.track))
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(title)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
    }
}

@MainActor
private struct ColorChip: View {
    let color: StatColor
    let isSelected: Bool
    let choose: () -> Void

    var body: some View {
        Button(action: choose) {
            HStack(spacing: 7) {
                swatch
                Text(color.title).font(.callout.weight(isSelected ? .semibold : .regular))
            }
            .fixedSize()
            .padding(.horizontal, 12)
            .padding(.vertical, 5)
            .foregroundStyle(isSelected ? Color.accentColor : Color.primary)
            .background(Capsule().fill(isSelected ? Color.accentColor.opacity(0.16) : Palette.card))
            .overlay(Capsule().strokeBorder(isSelected ? Color.accentColor.opacity(0.7) : Palette.track))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(color.title)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    @ViewBuilder
    private var swatch: some View {
        switch color {
        case .byLevel:
            HStack(spacing: -3) {
                Circle().fill(Color.green).frame(width: 10, height: 10)
                Circle().fill(Color.orange).frame(width: 10, height: 10)
                Circle().fill(Color.red).frame(width: 10, height: 10)
            }
        case .accent:
            Circle().fill(Palette.apps).frame(width: 10, height: 10)
        case .plain:
            Circle().fill(Color.primary).frame(width: 10, height: 10)
        }
    }
}

@MainActor
private struct StatRow: View {
    let stat: StatConfig
    @Binding var isOn: Bool
    let isSelected: Bool

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "line.3.horizontal")
                .font(.caption)
                .foregroundStyle(.tertiary)
                .accessibilityHidden(true)
            SettingsIcon(symbol: stat.kind.symbol, tint: stat.kind.tint, size: 26)
            VStack(alignment: .leading, spacing: 1) {
                Text(stat.kind.title).fontWeight(isSelected ? .semibold : .regular)
                Text(summary).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 4)
            Toggle("Show \(stat.kind.title)", isOn: $isOn)
                .toggleStyle(.switch)
                .controlSize(.mini)
                .labelsHidden()
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(isSelected ? Color.accentColor.opacity(0.14) : Color.clear)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .strokeBorder(isSelected ? Color.accentColor.opacity(0.45) : Color.clear)
        )
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var summary: String {
        guard stat.isEnabled else { return "Off" }
        var parts = [stat.style.title]
        if stat.kind.values.count > 1 { parts.append(stat.value.title) }
        return parts.joined(separator: " · ")
    }
}

/// One way to draw the figure, previewed on a strip of menu bar.
@MainActor
private struct StyleCard: View {
    let stat: StatConfig
    let style: StatStyle
    let choose: () -> Void

    private var isSelected: Bool { stat.style == style }

    var body: some View {
        Button(action: choose) {
            VStack(spacing: 8) {
                StatItemView(stat: sample)
                    .frame(width: 80, height: 26)
                    .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                Text(style.title).font(.caption.weight(isSelected ? .semibold : .regular))
                    .foregroundStyle(isSelected ? Color.accentColor : Color.secondary)
            }
            .frame(width: 96, height: 74)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(isSelected ? Color.accentColor.opacity(0.12) : Palette.card))
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(isSelected ? Color.accentColor : Palette.track, lineWidth: isSelected ? 2 : 1))
            .overlay(alignment: .topTrailing) {
                if isSelected {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(.white, Color.accentColor)
                        .padding(5)
                        .transition(.scale.combined(with: .opacity))
                }
            }
            .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(style.title)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var sample: StatConfig {
        var copy = stat
        copy.style = style
        copy.label = .none
        return copy
    }
}

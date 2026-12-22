import IdlemarkCore
import SwiftUI

/// What shows in the menu bar, how each figure looks, and in what order.
@MainActor
struct MenuBarSettings: View {
    @AppStorage(PrefKey.showMenuBar) private var showMenuBar = true
    @State private var selected: StatKind? = .memory
    private var stats: MenuBarStats { .shared }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Toggle("Show Idlemark in the menu bar", isOn: $showMenuBar)
                .toggleStyle(.switch)
                .onChange(of: showMenuBar) { MenuBarController.shared.showMenuBarChanged() }

            preview
            options
            HStack(alignment: .top, spacing: 14) {
                statList.frame(width: 272)
                editor
            }
            .frame(maxHeight: .infinity)
            .disabled(!showMenuBar)
        }
        .padding(20)
        .onAppear { stats.isPreviewing = true }
        .onDisappear { stats.isPreviewing = false }
    }

    // MARK: - Preview

    private var preview: some View {
        let layout = stats.layout
        return HStack(spacing: 12) {
            Text("Preview").font(.caption).foregroundStyle(.secondary)
            Spacer(minLength: 0)
            if layout.enabled.isEmpty {
                Image(systemName: "memorychip").font(.system(size: 13, weight: .medium))
            } else {
                HStack(spacing: layout.grouping == .combined ? 10 : 16) {
                    ForEach(layout.enabled) { StatItemView(stat: $0, textSize: layout.textSize) }
                }
            }
            Text(Date.now, format: .dateTime.weekday(.abbreviated).hour().minute())
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(.bar, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Palette.track))
        .opacity(showMenuBar ? 1 : 0.4)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Menu bar preview")
    }

    // MARK: - Options for all figures

    private var options: some View {
        @Bindable var model = MenuBarStats.shared
        return Grid(alignment: .leading, horizontalSpacing: 28, verticalSpacing: 10) {
            GridRow {
                Picker("Show as", selection: $model.layout.grouping) {
                    Text("Separate items").tag(MenuBarLayout.Grouping.separate)
                    Text("One item").tag(MenuBarLayout.Grouping.combined)
                }
                .fixedSize()
                Picker("Text size", selection: $model.layout.textSize) {
                    Text("Regular").tag(MenuBarLayout.TextSize.regular)
                    Text("Small").tag(MenuBarLayout.TextSize.small)
                }
                .fixedSize()
            }
            GridRow {
                Picker("Update every", selection: $model.layout.seconds) {
                    ForEach(MenuBarLayout.intervals, id: \.self) { seconds in
                        Text(seconds == 1 ? "1 second" : "\(seconds) seconds").tag(seconds)
                    }
                }
                .fixedSize()
                Picker("When clicked", selection: $model.layout.click) {
                    ForEach(MenuBarLayout.ClickAction.allCases) { Text($0.title).tag($0) }
                }
                .fixedSize()
            }
        }
        .disabled(!showMenuBar)
    }

    // MARK: - The list

    private var statList: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Drag to reorder").font(.caption).foregroundStyle(.secondary).padding(.leading, 4)
            List(selection: $selected) {
                ForEach(stats.layout.stats) { stat in
                    StatRow(stat: stat, isOn: binding(stat.kind).isEnabled).tag(stat.kind)
                }
                .onMove { source, destination in stats.layout.move(from: source, to: destination) }
            }
            .listStyle(.inset)
            .alternatingRowBackgrounds(.disabled)
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Palette.track))
        }
    }

    // MARK: - The selected figure

    @ViewBuilder
    private var editor: some View {
        if let kind = selected {
            let config = binding(kind)
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 10) {
                    SettingsIcon(symbol: kind.symbol, tint: kind.tint, size: 26)
                    Text(kind.title).font(.title3.weight(.semibold))
                    Spacer()
                    Toggle("Show \(kind.title)", isOn: config.isEnabled).toggleStyle(.switch).labelsHidden()
                }

                VStack(alignment: .leading, spacing: 8) {
                    Text("Style").font(.caption).foregroundStyle(.secondary)
                    HStack(spacing: 8) {
                        ForEach(kind.styles) { style in
                            StyleTile(stat: config.wrappedValue, style: style) {
                                config.wrappedValue.style = style
                            }
                        }
                    }
                }

                Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 12) {
                    if kind.values.count > 1 {
                        GridRow {
                            Text("Show")
                            Picker("Show", selection: config.value) {
                                ForEach(kind.values) { Text($0.title).tag($0) }
                            }
                            .pickerStyle(.segmented)
                            .labelsHidden()
                        }
                    }
                    GridRow {
                        Text("Label")
                        Picker("Label", selection: config.label) {
                            Image(systemName: kind.symbol).tag(StatLabel.icon).accessibilityLabel("Icon")
                            Text(kind.shortLabel).tag(StatLabel.text)
                            Text("None").tag(StatLabel.none)
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                    }
                    GridRow {
                        Text("Color")
                        Picker("Color", selection: config.color) {
                            ForEach(StatColor.allCases) { Text($0.title).tag($0) }
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                    }
                }

                Spacer(minLength: 0)
                Text(note(for: kind)).font(.caption).foregroundStyle(.secondary)
            }
            .padding(16)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .card(padding: 0)
        } else {
            Text("Choose a figure on the left.")
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .card(padding: 0)
        }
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

@MainActor
private struct StatRow: View {
    let stat: StatConfig
    @Binding var isOn: Bool

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "line.3.horizontal")
                .font(.caption)
                .foregroundStyle(.tertiary)
                .accessibilityHidden(true)
            SettingsIcon(symbol: stat.kind.symbol, tint: stat.kind.tint, size: 26)
            VStack(alignment: .leading, spacing: 1) {
                Text(stat.kind.title)
                Text(summary).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 4)
            Toggle("Show \(stat.kind.title)", isOn: $isOn)
                .toggleStyle(.switch)
                .controlSize(.small)
                .labelsHidden()
        }
        .padding(.vertical, 3)
    }

    private var summary: String {
        var parts = [stat.style.title]
        if stat.kind.values.count > 1 { parts.append(stat.value.title) }
        return parts.joined(separator: " · ")
    }
}

/// One way to draw the figure, showing exactly how it would look.
@MainActor
private struct StyleTile: View {
    let stat: StatConfig
    let style: StatStyle
    let choose: () -> Void

    private var isSelected: Bool { stat.style == style }

    var body: some View {
        Button(action: choose) {
            VStack(spacing: 8) {
                StatItemView(stat: sample)
                    .frame(height: 22)
                Text(style.title).font(.caption).foregroundStyle(isSelected ? .primary : .secondary)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10)
            .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .strokeBorder(isSelected ? Color.accentColor : Palette.track, lineWidth: isSelected ? 2 : 1)
            )
            .contentShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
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

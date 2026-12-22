import IdlemarkCore
import SwiftUI

/// One list, one button. Shows what each line gives back, then what happened to it.
@MainActor
struct FreeUpView: View {
    private var model: FreeUpModel { .shared }
    private var monitor: Monitor { .shared }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            ScrollView {
                LazyVStack(spacing: 4) {
                    if model.phase == .choosing {
                        section("Not being used", model.items.filter(\.isSuggested))
                        section("Your choice", model.items.filter { !$0.isSuggested })
                    } else {
                        ForEach(model.items) { row($0) }
                    }
                }
                .padding(12)
            }
            Divider()
            footer
        }
        .frame(width: 560, height: 600)
        .onAppear { model.prepare() }
        .interactiveDismissDisabled(model.phase == .working)
    }

    // MARK: - Header

    private var header: some View {
        VStack(spacing: 6) {
            Image(systemName: model.phase == .finished ? "checkmark.circle.fill" : "bolt.circle.fill")
                .font(.system(size: 40))
                .foregroundStyle(model.phase == .finished ? Color.green : Palette.apps)
                .contentTransition(.symbolEffect(.replace))
                .symbolEffect(.pulse, isActive: model.phase == .working)
                .accessibilityHidden(true)
            if model.phase == .choosing && model.expectedGain == 0 {
                // Nothing ticked yet: ask, rather than show a discouraging "0 KB".
                Text("Choose what to free")
                    .font(.system(size: 28, weight: .bold, design: .rounded))
                    .transition(.opacity)
            } else {
                RollingText(Format.bytes(model.phase == .choosing ? model.expectedGain : model.freed))
                    .font(.system(size: 38, weight: .bold, design: .rounded))
            }
            Text(subtitle)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .contentTransition(.opacity)
            if model.phase != .choosing { swapChange.transition(.opacity) }
        }
        .frame(maxWidth: .infinity)
        .padding(20)
    }

    private var subtitle: String {
        switch model.phase {
        case .choosing:
            model.expectedGain == 0
                ? "Nothing unused is holding much memory right now. Tick anything you can do without; each line shows what it gives back."
                : "can be freed by closing what's ticked below"
        case .working: "freed so far"
        case .finished: model.freed == 0 ? "Nothing was freed this time" : "freed"
        }
    }

    /// Measured, not estimated. Swap falls as macOS lets go of memory that belonged to closed apps.
    private var swapChange: some View {
        HStack(spacing: 6) {
            Text("Swapped to disk")
            Text(Format.bytes(model.swapBefore)).monospacedDigit()
            Image(systemName: "arrow.right").imageScale(.small)
            RollingText(Format.bytes(monitor.memory.swapUsed)).foregroundStyle(.primary)
        }
        .font(.callout)
        .foregroundStyle(.secondary)
        .padding(.top, 4)
    }

    // MARK: - List

    @ViewBuilder
    private func section(_ title: String, _ items: [FreeUpItem]) -> some View {
        if !items.isEmpty {
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 10)
                .padding(.top, 6)
            ForEach(items) { row($0) }
        }
    }

    private func row(_ item: FreeUpItem) -> some View {
        HStack(spacing: 10) {
            if model.phase == .choosing {
                Toggle("Select \(item.title)", isOn: Binding(
                    get: { model.isChecked(item) },
                    set: { _ in withAnimation(Motion.snappy) { model.toggle(item) } }
                ))
                .toggleStyle(.checkbox)
                .labelsHidden()
            }
            RowIcon(path: item.group?.bundlePath, fallback: symbol(item.kind), size: 30)
            VStack(alignment: .leading, spacing: 1) {
                Text(item.title).fontWeight(.medium).lineLimit(1)
                Text(detail(item)).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                    .contentTransition(.opacity)
            }
            Spacer(minLength: 12)
            trailing(item)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(
            model.phase == .choosing && model.isChecked(item) ? Palette.apps.opacity(0.10) : Palette.card,
            in: RoundedRectangle(cornerRadius: 9, style: .continuous)
        )
        .contentShape(Rectangle())
        .onTapGesture { withAnimation(Motion.snappy) { model.toggle(item) } }
    }

    private func detail(_ item: FreeUpItem) -> String {
        if case .kept(let reason) = model.progress[item.id] { return reason }
        return item.detail
    }

    @ViewBuilder
    private func trailing(_ item: FreeUpItem) -> some View {
        switch model.progress[item.id] {
        case nil, .waiting:
            if item.gain > 0 { Text(Format.bytes(item.gain)).fontWeight(.medium).monospacedDigit() }
        case .running:
            ProgressView().controlSize(.small)
        case .done(let result):
            HStack(spacing: 6) {
                Text(result).foregroundStyle(.secondary)
                Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
            }
            .transition(.scale.combined(with: .opacity))
        case .kept:
            Image(systemName: "exclamationmark.circle.fill").foregroundStyle(.orange)
                .accessibilityLabel("Not done")
                .transition(.scale.combined(with: .opacity))
        }
    }

    private func symbol(_ kind: FreeUpItem.Kind) -> String {
        switch kind {
        case .leftover: "square.stack.3d.up.slash"
        case .app: "app"
        case .background: "terminal"
        case .restart: "arrow.clockwise"
        case .release: "wind"
        }
    }

    // MARK: - Footer

    private var footer: some View {
        HStack {
            if model.phase == .choosing {
                Text("Apps with unsaved changes can ask you to save first.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            switch model.phase {
            case .choosing:
                Button("Cancel") { monitor.showsFreeUp = false }.keyboardShortcut(.cancelAction)
                Button { model.run() } label: {
                    RollingText(model.expectedGain == 0 ? "Free Up" : "Free Up \(Format.bytes(model.expectedGain))")
                }
                .buttonStyle(.borderedProminent)
                .disabled(model.chosen.isEmpty)
            case .working:
                ProgressView().controlSize(.small)
                Text("Working…").foregroundStyle(.secondary)
            case .finished:
                Button("Done") { monitor.showsFreeUp = false }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
            }
        }
        .controlSize(.large)
        .padding(16)
    }
}

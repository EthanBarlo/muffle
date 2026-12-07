import SwiftUI
import HeadphonesCore

struct PanelView: View {
    @ObservedObject var headphones: HeadphonesModel
    @ObservedObject var mic: MicGuard
    @StateObject private var loginItem = LoginItem()

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            header

            if headphones.connected, let state = headphones.state {
                modeTiles(selected: state.mode)
                if state.mode == .ambient {
                    ambientCard
                        .transition(.opacity.combined(with: .move(edge: .top)))
                }
            } else {
                Card {
                    Text("Connect your headphones to change noise cancelling.")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
            }

            micCard
            footer
        }
        .padding(12)
        .frame(width: 300)
        .animation(.snappy(duration: 0.2), value: headphones.state?.mode)
        .onAppear {
            headphones.refresh()
            mic.refresh()
            loginItem.refresh()
        }
    }

    private var header: some View {
        HStack(spacing: 8) {
            Image(systemName: "headphones")
                .font(.system(size: 15))
            Text(headphones.name)
                .font(.system(size: 13, weight: .semibold))
            Spacer()
            if headphones.connected, let battery = headphones.battery {
                BatteryBadge(battery: battery)
            } else {
                Circle()
                    .fill(headphones.connected ? Color.green : Color.secondary.opacity(0.5))
                    .frame(width: 7, height: 7)
                Text(headphones.connected ? "Connected" : "Not connected")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 4)
        .padding(.top, 2)
    }

    private func modeTiles(selected: NoiseMode) -> some View {
        HStack(spacing: 6) {
            ForEach(NoiseMode.allCases, id: \.self) { mode in
                ModeTile(mode: mode, selected: mode == selected) {
                    headphones.setMode(mode)
                }
            }
        }
    }

    private var ambientCard: some View {
        Card {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("Ambient level").font(.system(size: 12, weight: .medium))
                    Spacer()
                    Text("\(Int(headphones.ambientLevel.rounded()))")
                        .font(.system(size: 12, weight: .medium).monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                LevelSlider(
                    value: headphones.ambientLevel,
                    range: Double(NoiseState.levelRange.lowerBound)...Double(NoiseState.levelRange.upperBound),
                    onChange: { headphones.setAmbientLevel($0, final: false) },
                    onCommit: { headphones.setAmbientLevel($0, final: true) }
                )
                .frame(height: 18)
            }
        }
    }

    private var micCard: some View {
        Card {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .center) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Avoid headphone mic").font(.system(size: 12, weight: .medium))
                        Text(mic.enabled ? "Keeps audio quality high on calls" : "Input: \(mic.currentInput)")
                            .font(.system(size: 10.5))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 12)
                    Toggle("", isOn: $mic.enabled)
                        .toggleStyle(.switch)
                        .controlSize(.small)
                        .labelsHidden()
                        .disabled(!mic.hasAlternative)
                }

                if mic.enabled && mic.hasAlternative {
                    HStack {
                        Text("Use").font(.system(size: 12))
                        Spacer(minLength: 12)
                        Picker("Microphone", selection: Binding(
                            get: { mic.selectedUID },
                            set: { mic.choose($0) }
                        )) {
                            // One Section per group: the menu draws the separators. A Divider
                            // inside an item's ForEach row made the menu use it as that item's label.
                            ForEach(mic.groupedChoices, id: \.self) { group in
                                Section {
                                    ForEach(group) { choice in
                                        Text(choice.connected ? choice.name : "\(choice.name) (not connected)")
                                            .tag(choice.uid)
                                    }
                                }
                            }
                        }
                        .labelsHidden()
                        .pickerStyle(.menu)
                        .controlSize(.small)
                        .fixedSize()
                    }
                    .transition(.opacity)
                }
            }
        }
        .animation(.snappy(duration: 0.2), value: mic.enabled)
        .help("Stops calls from using the headphones' microphone, which drops their audio to "
              + "call quality. Zoom, Teams and Discord pick their mic in their own settings, "
              + "so set it there too.")
    }

    private var footer: some View {
        HStack(spacing: 10) {
            Toggle("Open at login", isOn: Binding(
                get: { loginItem.enabled },
                set: { loginItem.set($0) }
            ))
            .toggleStyle(.checkbox)
            .controlSize(.small)
            .font(.system(size: 11))
            Spacer()
            Text("Muffle \(Self.version)")
                .font(.system(size: 11))
                .foregroundStyle(.tertiary)
            Button("Quit") { NSApplication.shared.terminate(nil) }
                .buttonStyle(.plain)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 4)
    }

    private static let version =
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev"
}

// MARK: - pieces

private struct BatteryBadge: View {
    let battery: BatteryState

    var body: some View {
        HStack(spacing: 5) {
            Text("\(battery.level)%")
                .font(.system(size: 11, weight: .medium).monospacedDigit())
                .foregroundStyle(.secondary)
            Image(systemName: symbol)
                .font(.system(size: 15))
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(low ? Color.red : Color.secondary)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Battery \(battery.level) percent\(battery.charging ? ", charging" : "")")
    }

    private var low: Bool { battery.level <= 20 && !battery.charging }

    private var symbol: String {
        if battery.charging { return "battery.100percent.bolt" }
        switch battery.level {
        case ..<13: return "battery.0percent"
        case ..<38: return "battery.25percent"
        case ..<63: return "battery.50percent"
        case ..<88: return "battery.75percent"
        default: return "battery.100percent"
        }
    }
}

private struct Card<Content: View>: View {
    @Environment(\.colorScheme) private var scheme
    @ViewBuilder var content: Content

    var body: some View {
        content
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 13, style: .continuous)
                .fill(scheme == .dark ? Color.white.opacity(0.08) : Color.black.opacity(0.05)))
    }
}

private struct ModeTile: View {
    @Environment(\.colorScheme) private var scheme
    let mode: NoiseMode
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 5) {
                Image(systemName: mode.symbol)
                    .font(.system(size: 17))
                    .symbolRenderingMode(.hierarchical)
                    .frame(height: 20)
                Text(mode.title)
                    .font(.system(size: 10.5, weight: .medium))
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .frame(height: 28)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
            .foregroundStyle(selected ? Color.white : Color.primary)
            .background(RoundedRectangle(cornerRadius: 11, style: .continuous)
                .fill(selected ? Color.accentColor
                      : (scheme == .dark ? Color.white.opacity(0.08) : Color.black.opacity(0.05))))
            .contentShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(mode.title.replacingOccurrences(of: "\n", with: " "))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// Hand-drawn so the fill keeps its accent colour when the app isn't frontmost (the system
/// slider greys out), and so it can report drag-in-progress vs release separately.
private struct LevelSlider: View {
    @Environment(\.colorScheme) private var scheme
    let value: Double
    let range: ClosedRange<Double>
    let onChange: (Double) -> Void
    let onCommit: (Double) -> Void

    private let track: CGFloat = 6
    private let knob: CGFloat = 16

    var body: some View {
        GeometryReader { geo in
            let span = range.upperBound - range.lowerBound
            let travel = max(geo.size.width - knob, 1)
            let x = knob / 2 + travel * (value - range.lowerBound) / span

            ZStack(alignment: .leading) {
                Capsule()
                    .fill(scheme == .dark ? Color.white.opacity(0.12) : Color.black.opacity(0.1))
                    .frame(height: track)
                Capsule()
                    .fill(Color.accentColor)
                    .frame(width: max(x, track), height: track)
                Circle()
                    .fill(.white)
                    .frame(width: knob, height: knob)
                    .shadow(color: .black.opacity(0.25), radius: 1.5, y: 0.5)
                    .offset(x: x - knob / 2)
            }
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { drag in onChange(level(at: drag.location.x, travel: travel)) }
                    .onEnded { drag in onCommit(level(at: drag.location.x, travel: travel)) }
            )
        }
        .accessibilityElement()
        .accessibilityLabel("Ambient level")
        .accessibilityValue("\(Int(value))")
        .accessibilityAdjustableAction { direction in
            let step: Double = direction == .increment ? 1 : -1
            onCommit(min(max(value + step, range.lowerBound), range.upperBound))
        }
    }

    private func level(at x: CGFloat, travel: CGFloat) -> Double {
        let raw = range.lowerBound + Double((x - knob / 2) / travel) * (range.upperBound - range.lowerBound)
        return min(max(raw, range.lowerBound), range.upperBound).rounded()
    }
}

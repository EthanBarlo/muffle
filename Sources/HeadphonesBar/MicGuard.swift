import Foundation
import HeadphonesCore

/// "Avoid headphone mic": keeps the system's default input on a microphone the user picked,
/// so calls don't pull the headphones into low-quality headset mode.
///
/// Rules while enabled:
/// - a Bluetooth mic becoming the default is switched to the chosen mic
/// - the chosen mic being plugged in makes it the default
/// - if the chosen mic isn't connected, the built-in mic stands in
/// Picking a non-Bluetooth mic in System Settings is otherwise left alone.
@MainActor
final class MicGuard: ObservableObject {
    struct Choice: Hashable, Identifiable {
        let uid: String
        let name: String
        let connected: Bool
        /// 0 built-in, 1 other real mics, 2 virtual devices. The picker separates groups.
        let group: Int
        var id: String { uid }
    }

    @Published var enabled: Bool {
        didSet {
            UserDefaults.standard.set(enabled, forKey: Keys.enabled)
            if enabled { switchToTarget() }
            refresh()
        }
    }
    /// UID of the chosen mic. nil = the built-in microphone.
    @Published private(set) var preferredUID: String?
    @Published private(set) var choices: [Choice] = []
    @Published private(set) var currentInput = "—"

    /// `choices` split by group, for the picker's sections.
    var groupedChoices: [[Choice]] {
        Dictionary(grouping: choices, by: \.group).sorted { $0.key < $1.key }.map(\.value)
    }

    var hasAlternative: Bool { !choices.filter(\.connected).isEmpty }

    private enum Keys {
        static let enabled = "useMacMicrophone"
        static let uid = "preferredInputUID"
        static let name = "preferredInputName"
    }
    private let audio = AudioDevices()
    private var preferredWasConnected = false

    init() {
        enabled = UserDefaults.standard.object(forKey: Keys.enabled) as? Bool ?? true
        preferredUID = UserDefaults.standard.string(forKey: Keys.uid)
        audio.observeChanges { [weak self] change in
            MainActor.assumeIsolated { self?.handle(change) }
        }
        preferredWasConnected = preferredDevice() != nil
        if enabled, audio.defaultInput()?.isBluetooth == true { switchToTarget() }
        refresh()
    }

    func choose(_ uid: String) {
        let device = audio.inputDevices().first { $0.uid == uid }
        preferredUID = device?.isBuiltIn == true ? nil : uid
        UserDefaults.standard.set(preferredUID, forKey: Keys.uid)
        UserDefaults.standard.set(device?.name, forKey: Keys.name)
        preferredWasConnected = device != nil
        if enabled { switchToTarget() }
        refresh()
    }

    /// Re-reads devices; also catches anything missed while the panel was closed.
    func refresh() {
        if enabled, audio.defaultInput()?.isBluetooth == true { switchToTarget() }
        let devices = audio.inputDevices().filter { !$0.isBluetooth }
        func group(_ d: AudioDevice) -> Int { d.isBuiltIn ? 0 : (d.isVirtual ? 2 : 1) }
        var list = devices
            .map { Choice(uid: $0.uid, name: $0.name, connected: true, group: group($0)) }
            .sorted {
                $0.group != $1.group ? $0.group < $1.group
                    : $0.name.localizedStandardCompare($1.name) == .orderedAscending
            }
        // Keep an unplugged choice visible so the picker doesn't silently change.
        if let uid = preferredUID, !list.contains(where: { $0.uid == uid }) {
            let name = UserDefaults.standard.string(forKey: Keys.name) ?? "External microphone"
            list.append(Choice(uid: uid, name: name, connected: false, group: 1))
            list.sort { $0.group < $1.group }
        }
        choices = list
        currentInput = audio.defaultInput()?.name ?? "None"
    }

    /// The UID the picker should show as selected.
    var selectedUID: String {
        preferredUID ?? audio.builtInMicrophone()?.uid ?? choices.first?.uid ?? ""
    }

    private func handle(_ change: AudioDevices.Change) {
        if enabled {
            switch change {
            case .defaultInput:
                if audio.defaultInput()?.isBluetooth == true { switchToTarget() }
            case .devices:
                let connected = preferredDevice() != nil
                if connected && !preferredWasConnected {
                    switchToTarget()        // chosen mic just got plugged in
                } else if audio.defaultInput()?.isBluetooth == true {
                    switchToTarget()
                }
            }
        }
        preferredWasConnected = preferredDevice() != nil
        refresh()
    }

    private func preferredDevice() -> AudioDevice? {
        guard let uid = preferredUID else { return nil }
        return audio.inputDevices().first { $0.uid == uid }
    }

    private func switchToTarget() {
        let target = preferredDevice()
            ?? audio.builtInMicrophone()
            ?? audio.inputDevices().first { !$0.isBluetooth }
        if let target, audio.defaultInput()?.id != target.id {
            audio.setDefaultInput(target)
        }
    }
}

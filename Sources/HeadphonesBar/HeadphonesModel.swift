import Foundation
import IOBluetooth
import HeadphonesCore

/// The headphones as the panel sees them. Keeps one control channel open while the headset
/// is connected, so changes made with the headphones' own button show up here too.
@MainActor
final class HeadphonesModel: ObservableObject {
    @Published private(set) var name = "WH-1000XM6"
    @Published private(set) var connected = false
    @Published private(set) var state: NoiseState?
    /// The slider's value. Kept separate from `state` so a drag isn't fought by replies.
    @Published var ambientLevel: Double = 10

    private var link: SonyLink?
    private let watcher = BluetoothWatcher()
    private var dragging = false

    // Latest-wins sending: a slider produces changes faster than the headset answers, so only
    // the newest unsent state is kept and the rest are skipped.
    private var queued: (state: NoiseState, final: Bool)?
    private var sending = false

    init() {
        watcher.onChange = { [weak self] in self?.reconnectSoon() }
        watcher.start()
        reconnectSoon(after: .zero)
    }

    // MARK: connection

    func refresh() {
        guard let link = currentLink() else { return }
        Task {
            if let reply = await link.request(NoiseControl.getPayload(), expect: NoiseControl.replyOpcode),
               let s = NoiseControl.parse(reply.payload) {
                apply(s)
            }
            connected = link.state == .online
        }
    }

    private func currentLink() -> SonyLink? {
        guard let device = HeadsetFinder.find(), device.isConnected() else {
            link?.disconnect()
            link = nil
            connected = false
            return nil
        }
        name = device.name ?? name
        if let link, link.device.addressString == device.addressString { return link }

        let fresh = SonyLink(device: device)
        fresh.onStateChange = { [weak self] s in self?.connected = (s == .online) }
        fresh.onNotify = { [weak self] frame in
            if let s = NoiseControl.parse(frame.payload) { self?.apply(s) }
        }
        link = fresh
        return fresh
    }

    /// The control service isn't reachable the instant audio connects, so wait a moment.
    private func reconnectSoon(after delay: Duration = .seconds(2)) {
        Task {
            try? await Task.sleep(for: delay)
            refresh()
        }
    }

    private func apply(_ s: NoiseState) {
        state = s
        if !dragging { ambientLevel = Double(s.ambientLevel) }
    }

    // MARK: changes

    func setMode(_ mode: NoiseMode) {
        guard var s = state else { return }
        s.mode = mode
        s.ambientLevel = Int(ambientLevel.rounded())
        state = s
        send(s, final: true)
    }

    /// Called continuously while the slider moves, then once with `final` on release.
    func setAmbientLevel(_ level: Double, final: Bool) {
        dragging = !final
        ambientLevel = level
        guard var s = state else { return }
        s.ambientLevel = Int(level.rounded())
        s.mode = .ambient
        guard final || s != state else { return }
        state = s
        send(s, final: final)
    }

    private func send(_ s: NoiseState, final: Bool) {
        queued = (s, final)
        guard !sending, let link = currentLink() else { return }
        sending = true
        Task {
            while let next = queued {
                queued = nil
                let payload = NoiseControl.setPayload(next.state, final: next.final)
                // Mid-drag updates are only ACKed; the release gets a full 0x69 confirmation.
                let reply = await link.request(payload, expect: next.final ? NoiseControl.notifyOpcode : nil)
                if next.final, let reply, let confirmed = NoiseControl.parse(reply.payload), queued == nil {
                    apply(confirmed)
                }
            }
            sending = false
        }
    }
}

/// Bluetooth connect/disconnect notifications for any device, as a plain callback.
@MainActor
final class BluetoothWatcher: NSObject {
    var onChange: (() -> Void)?
    private var connectNote: IOBluetoothUserNotification?
    private var disconnectNotes: [IOBluetoothUserNotification] = []

    func start() {
        connectNote = IOBluetoothDevice.register(forConnectNotifications: self,
                                                 selector: #selector(connected(_:device:)))
    }

    @objc private func connected(_ note: IOBluetoothUserNotification, device: IOBluetoothDevice) {
        if let n = device.register(forDisconnectNotification: self,
                                   selector: #selector(disconnected(_:device:))) {
            disconnectNotes.append(n)
        }
        onChange?()
    }

    @objc private func disconnected(_ note: IOBluetoothUserNotification, device: IOBluetoothDevice) {
        note.unregister()
        disconnectNotes.removeAll { $0 === note }
        onChange?()
    }
}

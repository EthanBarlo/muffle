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
    @Published private(set) var battery: BatteryState?
    /// The slider's value. Kept separate from `state` so a drag isn't fought by replies.
    @Published var ambientLevel: Double = 10

    private var link: SonyLink?
    private let watcher = BluetoothWatcher()
    private var dragging = false
    private var batteryType: UInt8?
    private var batteryPoll: Timer?

    // Latest-wins sending: a slider produces changes faster than the headset answers, so only
    // the newest unsent state is kept and the rest are skipped.
    private var queued: (state: NoiseState, final: Bool)?
    private var sending = false

    init() {
        watcher.onChange = { [weak self] in self?.reconnectSoon() }
        watcher.start()
        reconnectSoon(after: .zero)
        // The headset also announces battery changes (0x25), but a slow poll covers any
        // that are missed.
        batteryPoll = Timer.scheduledTimer(withTimeInterval: 300, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.connected else { return }
                self.refresh()
            }
        }
    }

    // MARK: connection

    func refresh() {
        guard let link = currentLink() else { return }
        Task {
            if let reply = await link.request(NoiseControl.getPayload(), expect: NoiseControl.replyOpcode),
               let s = NoiseControl.parse(reply.payload) {
                apply(s)
            }
            await readBattery(link)
            connected = link.state == .online
        }
    }

    private func currentLink() -> SonyLink? {
        guard let device = HeadsetFinder.find(), device.isConnected() else {
            link?.disconnect()
            link = nil
            connected = false
            battery = nil
            return nil
        }
        name = device.name ?? name
        if let link, link.device.addressString == device.addressString { return link }

        let fresh = SonyLink(device: device)
        fresh.onStateChange = { [weak self] s in
            self?.connected = (s == .online)
            if s == .offline { self?.battery = nil }
        }
        fresh.onNotify = { [weak self] frame in
            if let s = NoiseControl.parse(frame.payload) { self?.apply(s) }
            if let b = Battery.parse(frame.payload) { self?.battery = b }
        }
        batteryType = nil
        link = fresh
        return fresh
    }

    /// Uses whichever battery inquiry type the headset answered last time (XM6: 0x00).
    private func readBattery(_ link: SonyLink) async {
        for type in batteryType.map({ [$0] }) ?? Battery.types {
            if let reply = await link.request(Battery.getPayload(type: type), expect: Battery.replyOpcode),
               let b = Battery.parse(reply.payload) {
                batteryType = type
                battery = b
                return
            }
        }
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

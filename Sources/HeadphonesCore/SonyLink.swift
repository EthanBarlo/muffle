// One RFCOMM channel to a Sony headset: framing, ACKs, sequence numbers and a
// one-request-at-a-time queue.
//
// The headset is strictly request/response. The sequence bit flips per exchange, so
// overlapping requests get dropped; everything goes through `request`, one at a time.
import Foundation
import IOBluetooth

@MainActor
public final class SonyLink: NSObject {
    public enum State: Equatable, Sendable { case offline, online }

    /// Sony's MDR v2 control service.
    static let serviceUUID: [UInt8] = [
        0x95, 0x6C, 0x7B, 0x26, 0xD4, 0x9A, 0x4B, 0xA8,
        0xB0, 0x3F, 0xB1, 0x7D, 0x39, 0x3C, 0xB6, 0xE2,
    ]
    /// The XM6 advertises the service on channel 9; used if the SDP lookup fails.
    static let fallbackChannel: BluetoothRFCOMMChannelID = 9

    /// Opcodes this app is allowed to send. Sony's protocol also has reboot, power-off,
    /// factory-reset and firmware-update commands; refusing everything else here means a bug
    /// elsewhere can never send one of those.
    static let allowedOpcodes: Set<UInt8> = [
        NoiseControl.getOpcode, NoiseControl.setOpcode,
        Battery.getOpcode,   // read only; 0x24 in the same family powers off and stays refused
    ]

    public private(set) var state: State = .offline {
        didSet { if state != oldValue { onStateChange?(state) } }
    }
    public var onStateChange: ((State) -> Void)?
    /// Unsolicited frames, e.g. the headset reporting a change made with its own buttons.
    public var onNotify: ((SonyFrame) -> Void)?
    /// Prints every frame in and out. Used by the CLI's --verbose flag.
    public var trace = false

    public let device: IOBluetoothDevice
    private var channel: IOBluetoothRFCOMMChannel?
    private var rx: [UInt8] = []
    private var txSeq: UInt8 = 0

    private struct Pending {
        /// nil = the headset's ACK is the whole answer (e.g. mid-drag slider updates).
        let expect: UInt8?
        let continuation: CheckedContinuation<SonyFrame?, Never>
    }
    private var pending: Pending?
    private var timeoutTask: Task<Void, Never>?
    private var busy = false
    private var waiters: [CheckedContinuation<Void, Never>] = []

    public init(device: IOBluetoothDevice) {
        self.device = device
        super.init()
    }

    // MARK: connection

    @discardableResult
    public func connect() -> Bool {
        if state == .online, channel?.isOpen() == true { return true }
        guard device.isConnected() else { state = .offline; return false }

        var opened: IOBluetoothRFCOMMChannel?
        let rc = device.openRFCOMMChannelSync(&opened, withChannelID: channelID(), delegate: self)
        guard rc == kIOReturnSuccess, let opened else {
            log("open RFCOMM failed: \(String(format: "0x%08x", rc))")
            state = .offline
            return false
        }
        channel = opened
        rx.removeAll()
        txSeq = 0
        state = .online
        return true
    }

    public func disconnect() {
        channel?.close()
        channel = nil
        state = .offline
    }

    private func channelID() -> BluetoothRFCOMMChannelID {
        let uuid = IOBluetoothSDPUUID(bytes: Self.serviceUUID, length: Self.serviceUUID.count)
        var id: BluetoothRFCOMMChannelID = 0
        if let record = device.getServiceRecord(for: uuid),
           record.getRFCOMMChannelID(&id) == kIOReturnSuccess, id != 0 {
            log("SDP: Sony control service on channel \(id)")
            return id
        }
        log("SDP lookup failed, using channel \(Self.fallbackChannel)")
        return Self.fallbackChannel
    }

    // MARK: requests

    /// Sends `payload` and waits for a reply whose opcode is `expect`, or just the ACK when
    /// `expect` is nil (the ACK comes back as an empty frame).
    /// Returns nil on timeout, refusal, or if the headset isn't reachable.
    public func request(_ payload: [UInt8], expect: UInt8?,
                        timeout: Duration = .seconds(2)) async -> SonyFrame? {
        guard let op = payload.first, Self.allowedOpcodes.contains(op) else {
            log("refused to send opcode \(payload.first.map { String(format: "0x%02x", $0) } ?? "none")")
            return nil
        }

        await acquire()
        defer { release() }
        guard connect() else { return nil }

        return await withCheckedContinuation { continuation in
            pending = Pending(expect: expect, continuation: continuation)
            write(SonyFrame(dataType: FrameCodec.command, seq: txSeq, payload: payload))
            timeoutTask = Task { [weak self] in
                try? await Task.sleep(for: timeout)
                guard !Task.isCancelled else { return }
                self?.log("timeout waiting for \(expect.map { String(format: "0x%02x", $0) } ?? "ack")")
                self?.resolve(nil)
            }
        }
    }

    private func acquire() async {
        if !busy { busy = true; return }
        await withCheckedContinuation { waiters.append($0) }
    }

    private func release() {
        if waiters.isEmpty { busy = false } else { waiters.removeFirst().resume() }
    }

    private func resolve(_ frame: SonyFrame?) {
        timeoutTask?.cancel()
        timeoutTask = nil
        guard let p = pending else { return }
        pending = nil
        p.continuation.resume(returning: frame)
    }

    private func write(_ frame: SonyFrame) {
        guard let channel else { return }
        if trace { log("→ \(describe(frame))") }
        var bytes = FrameCodec.encode(frame)
        let rc = bytes.withUnsafeMutableBytes {
            channel.writeSync($0.baseAddress, length: UInt16($0.count))
        }
        if rc != kIOReturnSuccess { log("write failed: \(String(format: "0x%08x", rc))") }
    }

    // MARK: receiving

    fileprivate func received(_ bytes: [UInt8]) {
        rx += bytes
        for frame in FrameCodec.decode(&rx) {
            if trace { log("← \(describe(frame))") }
            if frame.dataType == FrameCodec.ack {
                // The next request rides the sequence number the headset just acked with.
                txSeq = frame.seq
                if let p = pending, p.expect == nil { resolve(frame) }
                continue
            }
            // Ack everything else, or the headset retransmits it.
            write(SonyFrame(dataType: FrameCodec.ack, seq: 1 &- frame.seq, payload: []))

            if let expect = pending?.expect, frame.opcode == expect {
                resolve(frame)
            } else {
                onNotify?(frame)
            }
        }
    }

    fileprivate func closed() {
        channel = nil
        state = .offline
        resolve(nil)
    }

    private func describe(_ f: SonyFrame) -> String {
        let hex = f.payload.map { String(format: "%02x", $0) }.joined(separator: " ")
        return String(format: "type=0x%02x seq=%d ", f.dataType, f.seq) + "[\(hex)]"
    }

    private func log(_ message: String) {
        if trace { FileHandle.standardError.write(Data("[link] \(message)\n".utf8)) }
    }
}

extension SonyLink: IOBluetoothRFCOMMChannelDelegate {
    nonisolated public func rfcommChannelData(_ rfcommChannel: IOBluetoothRFCOMMChannel!,
                                              data dataPointer: UnsafeMutableRawPointer!,
                                              length dataLength: Int) {
        let bytes = Array(UnsafeRawBufferPointer(start: dataPointer, count: dataLength))
        MainActor.assumeIsolated { self.received(bytes) }
    }

    nonisolated public func rfcommChannelClosed(_ rfcommChannel: IOBluetoothRFCOMMChannel!) {
        MainActor.assumeIsolated { self.closed() }
    }
}

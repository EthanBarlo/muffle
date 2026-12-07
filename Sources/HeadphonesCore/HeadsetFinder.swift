import IOBluetooth

public enum HeadsetFinder {
    /// Sony's Bluetooth vendor ID is 0x054C, but IOBluetooth doesn't expose it cheaply,
    /// so match on the model name instead.
    static let namePattern = #"^WH-1000XM\d"#

    /// The paired Sony headset, preferring one that's currently connected.
    @MainActor
    public static func find() -> IOBluetoothDevice? {
        let paired = (IOBluetoothDevice.pairedDevices() as? [IOBluetoothDevice]) ?? []
        let sony = paired.filter {
            ($0.name ?? "").range(of: namePattern, options: .regularExpression) != nil
        }
        return sony.first { $0.isConnected() } ?? sony.first
    }
}

// Battery level, from SonyHeadphonesClient's ProtocolV2T1.hpp (PowerRetStatusBattery):
//
//   [0] opcode     0x22 get / 0x23 reply / 0x25 notify
//   [1] type       0x00 battery, or 0x08 battery-with-threshold on some models
//   [2] level      0...100
//   [3] charging   0x00 not charging, 0x01 charging, 0x02 unknown, 0x03 charged
//   [4] threshold  (type 0x08 only, unused here)
//
// 0x24 (POWER_SET_STATUS) shares this command family and can power the headset off, so
// only the get opcode is on SonyLink's allow list.

public struct BatteryState: Equatable, Sendable {
    public var level: Int
    public var charging: Bool
}

public enum Battery {
    public static let getOpcode: UInt8 = 0x22
    public static let replyOpcode: UInt8 = 0x23
    public static let notifyOpcode: UInt8 = 0x25
    /// Tried in order; the first one the headset answers is used.
    public static let types: [UInt8] = [0x00, 0x08]

    public static func getPayload(type: UInt8) -> [UInt8] { [getOpcode, type] }

    public static func parse(_ p: [UInt8]) -> BatteryState? {
        guard p.count >= 4,
              p[0] == replyOpcode || p[0] == notifyOpcode,
              types.contains(p[1]),
              p[2] <= 100 else { return nil }
        return BatteryState(level: Int(p[2]), charging: p[3] == 0x01)
    }
}

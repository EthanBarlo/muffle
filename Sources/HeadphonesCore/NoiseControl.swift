// Noise cancelling / ambient sound payloads for the WH-1000XM6.
//
// The XM6 uses NC/ASM inquiry type 0x19 ("dual NC mode switch + seamless ASM + noise
// adaptive"). Layout, from SonyHeadphonesClient's ProtocolV2T1.hpp
// (NcAsmSetParamModeNcDualModeSwitchAsmSeamlessNa):
//
//   [0] opcode            0x66 get / 0x67 reply / 0x68 set / 0x69 notify
//   [1] inquiry type      0x19
//   [2] value status      0x00 = still changing (slider dragging), 0x01 = final
//   [3] total effect      0x00 = off, 0x01 = on
//   [4] mode              0x00 = noise cancelling, 0x01 = ambient
//   [5] ambient mode      0x00 = normal, 0x01 = focus on voice
//   [6] ambient level     1...20
//   [7] noise adaptive    on/off
//   [8] adaptive sensitivity
//
// Bytes 5, 7 and 8 aren't controlled by this app; they're read from the headphones and
// sent back unchanged so the settings made in Sony's app survive.

public enum NoiseMode: String, CaseIterable, Sendable {
    case noiseCancelling, ambient, off
}

public struct NoiseState: Equatable, Sendable {
    public var mode: NoiseMode
    /// 1...20. Only audible in ambient mode, but the headphones remember it either way.
    public var ambientLevel: Int
    public var focusOnVoice: UInt8
    public var adaptive: UInt8
    public var adaptiveSensitivity: UInt8

    public static let levelRange = 1...20

    public init(mode: NoiseMode, ambientLevel: Int,
                focusOnVoice: UInt8 = 0, adaptive: UInt8 = 0, adaptiveSensitivity: UInt8 = 0) {
        self.mode = mode
        self.ambientLevel = ambientLevel
        self.focusOnVoice = focusOnVoice
        self.adaptive = adaptive
        self.adaptiveSensitivity = adaptiveSensitivity
    }
}

public enum NoiseControl {
    public static let inquiryType: UInt8 = 0x19
    public static let getOpcode: UInt8 = 0x66
    public static let replyOpcode: UInt8 = 0x67
    public static let setOpcode: UInt8 = 0x68
    public static let notifyOpcode: UInt8 = 0x69

    public static func getPayload() -> [UInt8] { [getOpcode, inquiryType] }

    public static func setPayload(_ s: NoiseState, final: Bool = true) -> [UInt8] {
        let level = UInt8(min(max(s.ambientLevel, NoiseState.levelRange.lowerBound),
                              NoiseState.levelRange.upperBound))
        return [
            setOpcode, inquiryType,
            final ? 0x01 : 0x00,
            s.mode == .off ? 0x00 : 0x01,
            s.mode == .ambient ? 0x01 : 0x00,
            s.focusOnVoice,
            level,
            s.adaptive,
            s.adaptiveSensitivity,
        ]
    }

    /// Parses a 0x67 reply or 0x69 notification. Returns nil for anything else.
    public static func parse(_ p: [UInt8]) -> NoiseState? {
        guard p.count >= 7,
              p[0] == replyOpcode || p[0] == notifyOpcode,
              p[1] == inquiryType else { return nil }
        let mode: NoiseMode = p[3] == 0 ? .off : (p[4] == 1 ? .ambient : .noiseCancelling)
        return NoiseState(
            mode: mode,
            ambientLevel: Int(p[6]),
            focusOnVoice: p[5],
            adaptive: p.count > 7 ? p[7] : 0,
            adaptiveSensitivity: p.count > 8 ? p[8] : 0
        )
    }
}

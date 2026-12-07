// Sony "MDR" v2 wire format. Pure functions, no Bluetooth, so it can be unit tested.
//
// Frame: 0x3E | dataType | seq | length (4 bytes, big endian) | payload | checksum | 0x3C
//   checksum = sum(dataType ... payload) & 0xFF
//   0x3C / 0x3D / 0x3E inside the frame are escaped as 0x3D followed by (byte & ~0x10).
//
// Adapted from Hush (MIT, github.com/ismoilovdevml/hush) and
// SonyHeadphonesClient (MIT, github.com/mos9527/SonyHeadphonesClient).

public struct SonyFrame: Equatable, Sendable {
    public let dataType: UInt8
    public let seq: UInt8
    public let payload: [UInt8]

    public init(dataType: UInt8, seq: UInt8, payload: [UInt8]) {
        self.dataType = dataType
        self.seq = seq
        self.payload = payload
    }

    public var opcode: UInt8? { payload.first }
}

public enum FrameCodec {
    public static let start: UInt8 = 0x3E
    public static let end: UInt8 = 0x3C
    public static let escape: UInt8 = 0x3D
    static let escapeBit: UInt8 = 0x10

    /// Data types seen on the wire.
    public static let ack: UInt8 = 0x01
    public static let command: UInt8 = 0x0C

    public static func encode(_ frame: SonyFrame) -> [UInt8] {
        let n = UInt32(frame.payload.count)
        var body: [UInt8] = [
            frame.dataType, frame.seq,
            UInt8(truncatingIfNeeded: n >> 24), UInt8(truncatingIfNeeded: n >> 16),
            UInt8(truncatingIfNeeded: n >> 8), UInt8(truncatingIfNeeded: n),
        ]
        body += frame.payload
        body.append(checksum(body))

        var out: [UInt8] = [start]
        for b in body {
            if b == start || b == end || b == escape {
                out += [escape, b & ~escapeBit]
            } else {
                out.append(b)
            }
        }
        out.append(end)
        return out
    }

    static func checksum(_ bytes: [UInt8]) -> UInt8 {
        bytes.reduce(0) { $0 &+ $1 }
    }

    /// Removes every complete frame from `buffer` and returns the valid ones.
    /// A trailing partial frame is left in the buffer for the next read.
    public static func decode(_ buffer: inout [UInt8]) -> [SonyFrame] {
        var frames: [SonyFrame] = []

        while let startIndex = buffer.firstIndex(of: start) {
            guard let endIndex = buffer[startIndex...].firstIndex(of: end) else {
                buffer.removeSubrange(0..<startIndex)
                return frames
            }

            var body: [UInt8] = []
            var i = startIndex + 1
            while i < endIndex {
                if buffer[i] == escape, i + 1 < endIndex {
                    body.append(buffer[i + 1] | escapeBit)
                    i += 2
                } else {
                    body.append(buffer[i])
                    i += 1
                }
            }
            buffer.removeSubrange(0...endIndex)

            guard body.count >= 7,
                  checksum(Array(body.dropLast())) == body.last else { continue }
            let length = Int(body[2]) << 24 | Int(body[3]) << 16 | Int(body[4]) << 8 | Int(body[5])
            guard length == body.count - 7 else { continue }

            frames.append(SonyFrame(dataType: body[0], seq: body[1],
                                    payload: Array(body[6..<(6 + length)])))
        }
        buffer.removeAll()
        return frames
    }
}

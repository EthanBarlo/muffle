import XCTest
@testable import HeadphonesCore

final class CodecTests: XCTestCase {
    func testRoundTrip() {
        let frame = SonyFrame(dataType: 0x0C, seq: 1, payload: NoiseControl.getPayload())
        var buffer = FrameCodec.encode(frame)
        XCTAssertEqual(FrameCodec.decode(&buffer), [frame])
        XCTAssertTrue(buffer.isEmpty)
    }

    func testEscapesMarkerBytes() {
        // 0x3C/0x3D/0x3E in the payload must never appear raw between the markers.
        let frame = SonyFrame(dataType: 0x0C, seq: 0, payload: [0x68, 0x3C, 0x3D, 0x3E])
        let wire = FrameCodec.encode(frame)
        let inner = wire.dropFirst().dropLast()
        XCTAssertFalse(inner.contains(0x3C))
        XCTAssertFalse(inner.contains(0x3E))
        var buffer = wire
        XCTAssertEqual(FrameCodec.decode(&buffer), [frame])
    }

    func testKeepsPartialFrame() {
        let frame = SonyFrame(dataType: 0x0C, seq: 0, payload: [0x67, 0x19])
        let wire = FrameCodec.encode(frame)
        var buffer = Array(wire.prefix(4))
        XCTAssertEqual(FrameCodec.decode(&buffer), [])
        buffer += wire.dropFirst(4)
        XCTAssertEqual(FrameCodec.decode(&buffer), [frame])
    }

    func testDropsBadChecksum() {
        var wire = FrameCodec.encode(SonyFrame(dataType: 0x0C, seq: 0, payload: [0x67, 0x19]))
        wire[wire.count - 2] &+= 1
        XCTAssertEqual(FrameCodec.decode(&wire), [])
    }

    func testAckEncoding() {
        // Known-good ACK bytes for seq 1, as seen from the headset.
        XCTAssertEqual(FrameCodec.encode(SonyFrame(dataType: 0x01, seq: 1, payload: [])),
                       [0x3E, 0x01, 0x01, 0x00, 0x00, 0x00, 0x00, 0x02, 0x3C])
    }

    func testNoiseStateRoundTrip() {
        let state = NoiseState(mode: .ambient, ambientLevel: 14, focusOnVoice: 1, adaptive: 1, adaptiveSensitivity: 2)
        var reply = NoiseControl.setPayload(state)
        reply[0] = NoiseControl.notifyOpcode
        XCTAssertEqual(NoiseControl.parse(reply), state)
    }

    func testOffKeepsModeByteAndClampsLevel() {
        let p = NoiseControl.setPayload(NoiseState(mode: .off, ambientLevel: 99))
        XCTAssertEqual(p, [0x68, 0x19, 0x01, 0x00, 0x00, 0x00, 20, 0x00, 0x00])
    }

    func testBatteryParsing() {
        // Captured from a WH-1000XM6: 15%, not charging.
        XCTAssertEqual(Battery.parse([0x23, 0x00, 0x0F, 0x00]), BatteryState(level: 15, charging: false))
        XCTAssertEqual(Battery.parse([0x25, 0x08, 0x64, 0x01, 0x0A]), BatteryState(level: 100, charging: true))
        XCTAssertNil(Battery.parse([0x23, 0x00, 0xC8, 0x00]))   // out of range
        XCTAssertNil(Battery.parse([0x24, 0x00, 0x0F, 0x00]))   // POWER_SET family, never parsed
    }
}

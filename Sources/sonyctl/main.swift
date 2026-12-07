// sonyctl — test the protocol from the terminal.
//
//   sonyctl status
//   sonyctl nc
//   sonyctl ambient [1-20]
//   sonyctl off
//   sonyctl battery
//   sonyctl mic                      show the default input device
//   sonyctl mic builtin              switch default input to the Mac's built-in mic
//   add -v to print every frame
import Foundation
import HeadphonesCore

var args = Array(CommandLine.arguments.dropFirst())
let verbose = args.contains("-v")
args.removeAll { $0 == "-v" || $0 == "--preview" }

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data("sonyctl: \(message)\n".utf8))
    exit(1)
}

func show(_ s: NoiseState) {
    let mode = switch s.mode {
    case .noiseCancelling: "noise cancelling"
    case .ambient: "ambient"
    case .off: "off"
    }
    print("mode: \(mode)\nambient level: \(s.ambientLevel)")
    if verbose {
        print("focus on voice: \(s.focusOnVoice), adaptive: \(s.adaptive), sensitivity: \(s.adaptiveSensitivity)")
    }
}

@MainActor
func run() async {
    let command = args.first ?? "status"

    if command == "mic" {
        let audio = AudioDevices()
        if args.dropFirst().first == "builtin" {
            guard let builtin = audio.builtInMicrophone() else { fail("no built-in microphone found") }
            guard audio.setDefaultInput(builtin) else { fail("couldn't change the default input") }
        }
        let current = audio.defaultInput().map { "\($0.name) (\($0.isBluetooth ? "Bluetooth" : "not Bluetooth"))" } ?? "none"
        print("default input: \(current)")
        print("built-in mic:  \(audio.builtInMicrophone()?.name ?? "none")")
        print("inputs:")
        for d in audio.inputDevices() {
            print("  \(d.name)\(d.isBluetooth ? " (Bluetooth)" : d.isVirtual ? " (virtual)" : "")")
        }
        return
    }

    guard let device = HeadsetFinder.find() else { fail("no paired WH-1000XM headphones found") }
    guard device.isConnected() else { fail("\(device.name ?? "headphones") is paired but not connected") }
    if verbose { print("device: \(device.name ?? "?") \(device.addressString ?? "?")") }

    let link = SonyLink(device: device)
    link.trace = verbose
    defer { link.disconnect() }

    if command == "battery" {
        for type in Battery.types {
            if let reply = await link.request(Battery.getPayload(type: type), expect: Battery.replyOpcode),
               let b = Battery.parse(reply.payload) {
                print("battery: \(b.level)%\(b.charging ? " (charging)" : "")")
                if verbose { print(String(format: "type: 0x%02x", type)) }
                return
            }
        }
        fail("headphones didn't answer the battery query")
    }

    guard let reply = await link.request(NoiseControl.getPayload(), expect: NoiseControl.replyOpcode),
          var state = NoiseControl.parse(reply.payload) else {
        fail("headphones didn't answer the noise-control query")
    }

    switch command {
    case "status":
        show(state)
        return
    case "nc":
        state.mode = .noiseCancelling
    case "off":
        state.mode = .off
    case "ambient":
        state.mode = .ambient
        if let raw = args.dropFirst().first {
            guard let level = Int(raw), NoiseState.levelRange.contains(level) else {
                fail("ambient level must be 1-20")
            }
            state.ambientLevel = level
        }
    default:
        fail("unknown command \(command)")
    }

    // --preview sends the "still changing" status a slider uses mid-drag.
    // The headset only ACKs those, without a 0x69 confirmation.
    let final = !CommandLine.arguments.contains("--preview")
    if !final {
        guard await link.request(NoiseControl.setPayload(state, final: false), expect: nil) != nil else {
            fail("headphones didn't acknowledge the change")
        }
        show(state)
        return
    }
    guard let ack = await link.request(NoiseControl.setPayload(state, final: final),
                                       expect: NoiseControl.notifyOpcode),
          let confirmed = NoiseControl.parse(ack.payload) else {
        fail("sent, but the headphones didn't confirm the change")
    }
    show(confirmed)
}

await run()

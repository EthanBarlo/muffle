import AppKit
import SwiftUI
import HeadphonesCore

@main
struct HeadphonesBarApp: App {
    @StateObject private var headphones = HeadphonesModel()
    @StateObject private var mic = MicGuard()

    init() {
        // Menu bar only. The bundled Info.plist sets LSUIElement too; this covers `swift run`.
        NSApplication.shared.setActivationPolicy(.accessory)
    }

    var body: some Scene {
        MenuBarExtra {
            PanelView(headphones: headphones, mic: mic)
        } label: {
            Image(systemName: menuBarSymbol)
        }
        .menuBarExtraStyle(.window)
    }

    private var menuBarSymbol: String {
        guard headphones.connected, let mode = headphones.state?.mode else { return "headphones" }
        return mode.symbol
    }
}

extension NoiseMode {
    var title: String {
        switch self {
        case .noiseCancelling: "Noise\nCancelling"
        case .ambient: "Ambient\nSound"
        case .off: "Off"
        }
    }

    var symbol: String {
        switch self {
        case .noiseCancelling: "waveform.slash"
        case .ambient: "ear.and.waveform"
        case .off: "headphones"
        }
    }
}

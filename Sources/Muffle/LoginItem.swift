import ServiceManagement

/// "Open at login" via the system's login items (System Settings → General → Login Items).
@MainActor
final class LoginItem: ObservableObject {
    @Published private(set) var enabled = false

    init() { refresh() }

    func refresh() {
        enabled = SMAppService.mainApp.status == .enabled
    }

    func set(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            NSLog("Muffle: login item change failed: \(error.localizedDescription)")
        }
        refresh()
    }
}

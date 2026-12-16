import Foundation
import ServiceManagement

enum LaunchAtLogin {
    struct Service {
        var status: () -> SMAppService.Status
        var register: () throws -> Void
        var unregister: () throws -> Void

        static let system = Service(
            status: { SMAppService.mainApp.status },
            register: { try SMAppService.mainApp.register() },
            unregister: { try SMAppService.mainApp.unregister() }
        )

        func setEnabled(_ enabled: Bool) throws -> SMAppService.Status {
            let before = status()
            // Pending approval is already a registered login item. Do not
            // re-register it, but let users remove it by turning the switch off.
            let isRegistered = before == .enabled || before == .requiresApproval
            guard enabled != isRegistered else { return before }
            if enabled { try register() } else { try unregister() }
            return status()
        }
    }
}

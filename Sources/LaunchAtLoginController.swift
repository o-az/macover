import Foundation
import ServiceManagement

@MainActor
final class LaunchAtLoginController: ObservableObject {
    @Published private(set) var status = SMAppService.mainApp.status

    var isEnabled: Bool {
        status == .enabled
    }

    func setEnabled(_ enabled: Bool) throws -> SMAppService.Status {
        switch (enabled, status) {
        case (true, .enabled), (false, .notRegistered):
            return status
        case (true, _):
            try SMAppService.mainApp.register()
        case (false, _):
            try SMAppService.mainApp.unregister()
        }

        status = SMAppService.mainApp.status
        return status
    }
}

import Foundation
import ScreenCaptureKit

struct AvailableContent {
    struct AppGroup {
        let app: SCRunningApplication
        let windows: [SCWindow]
    }

    let displays: [SCDisplay]
    let windowsByApp: [AppGroup]
}

enum SharedContent {
    static func fetch() async throws -> AvailableContent {
        let raw = try await SCShareableContent.current
        let ownBundle = Bundle.main.bundleIdentifier

        let visible = raw.windows.filter { w in
            guard w.isOnScreen else { return false }
            guard let title = w.title, !title.isEmpty else { return false }
            if let bid = w.owningApplication?.bundleIdentifier, bid == ownBundle {
                return false
            }
            return true
        }

        var byApp: [String: AvailableContent.AppGroup] = [:]
        for w in visible {
            guard let app = w.owningApplication else { continue }
            let existing = byApp[app.bundleIdentifier]
            let windows  = (existing?.windows ?? []) + [w]
            byApp[app.bundleIdentifier] = .init(app: app, windows: windows)
        }

        let groups = byApp.values
            .map { AvailableContent.AppGroup(app: $0.app,
                                             windows: $0.windows.sorted { $0.windowID < $1.windowID }) }
            .sorted { $0.app.applicationName.localizedCaseInsensitiveCompare($1.app.applicationName) == .orderedAscending }

        let displays = raw.displays.sorted { $0.displayID < $1.displayID }

        return AvailableContent(displays: displays, windowsByApp: groups)
    }
}

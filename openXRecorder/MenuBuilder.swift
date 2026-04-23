import AppKit
import ScreenCaptureKit

enum AppState {
    case needsScreenRecording
    case idle
    case recording(startedAt: Date, url: URL)
}

enum MenuCommand {
    case start(CaptureTarget)
    case stop
    case cancel
    case openSettings(PermissionKind)
    case openRecordingsFolder
    case changeOutputFolder
    case resetOutputFolder
    case refreshSources
    case toggleNoiseReduction
}

@MainActor
enum MenuBuilder {
    /// Populates an existing menu in place. Must be used instead of replacing
    /// `statusItem.menu`, because AppKit reads `statusItem.menu` once before
    /// `menuNeedsUpdate` fires — reassigning it there shows stale content.
    static func populate(
        _ menu: NSMenu,
        state: AppState,
        content: AvailableContent?,
        target: AnyObject,
        action: Selector
    ) {
        menu.removeAllItems()
        menu.autoenablesItems = false

        switch state {
        case .needsScreenRecording:
            menu.addItem(header("Screen Recording required"))
            menu.addItem(.separator())
            menu.addItem(command("Open System Settings…", .openSettings(.screenRecording), target: target, action: action))
            menu.addItem(.separator())
            menu.addItem(quitItem())

        case .idle:
            if let content {
                // Quick actions — one click to record the most common targets.
                var addedQuick = false
                if let main = content.mainDisplay {
                    menu.addItem(command(
                        "Record Main Display (\(main.width)×\(main.height))",
                        .start(.display(main)),
                        target: target, action: action
                    ))
                    addedQuick = true
                }
                if let front = content.frontmostWindow {
                    let appName = front.owningApplication?.applicationName ?? "Window"
                    menu.addItem(command(
                        "Record Frontmost Window — \(appName)",
                        .start(.window(front)),
                        target: target, action: action
                    ))
                    addedQuick = true
                }
                if addedQuick {
                    menu.addItem(.separator())
                }

                if !content.displays.isEmpty {
                    let displays = NSMenuItem(title: "Displays", action: nil, keyEquivalent: "")
                    displays.submenu = buildDisplaysSubmenu(content.displays, target: target, action: action)
                    menu.addItem(displays)
                }
                if !content.windowsByApp.isEmpty {
                    let windows = NSMenuItem(title: "Windows", action: nil, keyEquivalent: "")
                    windows.submenu = buildWindowsSubmenu(content.windowsByApp, target: target, action: action)
                    menu.addItem(windows)
                }
                if content.displays.isEmpty && content.windowsByApp.isEmpty {
                    menu.addItem(header("No displays or windows available"))
                }

                menu.addItem(command("Refresh Sources", .refreshSources, target: target, action: action))
            } else {
                menu.addItem(header("Loading…"))
            }
            menu.addItem(.separator())
            menu.addItem(command("Open Output Folder", .openRecordingsFolder, target: target, action: action))
            menu.addItem(settingsItem(target: target, action: action))
            menu.addItem(.separator())
            menu.addItem(quitItem())

        case .recording(let startedAt, _):
            let elapsed = elapsedString(since: startedAt)
            menu.addItem(header("● Recording \(elapsed)"))
            menu.addItem(.separator())
            menu.addItem(command("Stop Recording", .stop, target: target, action: action))
            menu.addItem(command("Cancel (discard)", .cancel, target: target, action: action))
            menu.addItem(.separator())
            menu.addItem(command("Open Output Folder", .openRecordingsFolder, target: target, action: action))
            menu.addItem(.separator())
            menu.addItem(quitItem())
        }
    }

    private static func buildDisplaysSubmenu(_ displays: [SCDisplay],
                                             target: AnyObject,
                                             action: Selector) -> NSMenu {
        let sub = NSMenu(title: "Displays")
        for d in displays {
            let title = CaptureTarget.display(d).displayName
            sub.addItem(command(title, .start(.display(d)), target: target, action: action))
        }
        return sub
    }

    private static func buildWindowsSubmenu(_ groups: [AvailableContent.AppGroup],
                                            target: AnyObject,
                                            action: Selector) -> NSMenu {
        let sub = NSMenu(title: "Windows")
        for group in groups {
            let appItem = NSMenuItem(title: group.app.applicationName, action: nil, keyEquivalent: "")
            let perApp = NSMenu(title: group.app.applicationName)
            for w in group.windows {
                let title = w.title ?? "Untitled"
                perApp.addItem(command(title, .start(.window(w)), target: target, action: action))
            }
            appItem.submenu = perApp
            sub.addItem(appItem)
        }
        return sub
    }

    private static func command(_ title: String,
                                _ cmd: MenuCommand,
                                target: AnyObject,
                                action: Selector) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = target
        item.representedObject = cmd
        return item
    }

    private static func header(_ text: String) -> NSMenuItem {
        let item = NSMenuItem(title: text, action: nil, keyEquivalent: "")
        item.isEnabled = false
        return item
    }

    private static func quitItem() -> NSMenuItem {
        NSMenuItem(title: "Quit openXRecorder",
                   action: #selector(NSApplication.terminate(_:)),
                   keyEquivalent: "q")
    }

    private static func settingsItem(target: AnyObject, action: Selector) -> NSMenuItem {
        let store = SettingsStore.shared
        let root = NSMenuItem(title: "Settings", action: nil, keyEquivalent: "")
        let sub = NSMenu(title: "Settings")

        let current = NSMenuItem(title: "Output: \(store.outputFolderDisplayName)",
                                 action: nil, keyEquivalent: "")
        current.isEnabled = false
        sub.addItem(current)

        sub.addItem(.separator())
        sub.addItem(command("Change Output Folder…", .changeOutputFolder, target: target, action: action))
        if store.isOutputFolderCustom {
            sub.addItem(command("Reset to ~/Movies/openXRecorder", .resetOutputFolder, target: target, action: action))
        }

        sub.addItem(.separator())
        let nr = command("Noise Gate (silence background when quiet)", .toggleNoiseReduction, target: target, action: action)
        nr.state = store.noiseReductionEnabled ? .on : .off
        sub.addItem(nr)

        root.submenu = sub
        return root
    }

    private static func elapsedString(since startedAt: Date) -> String {
        let seconds = max(0, Int(Date().timeIntervalSince(startedAt)))
        let m = seconds / 60
        let s = seconds % 60
        return String(format: "%02d:%02d", m, s)
    }
}

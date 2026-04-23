import AppKit

@MainActor
final class StatusBarController: NSObject {
    private let statusItem: NSStatusItem
    private let engine = RecordingEngine()
    private let permissions = PermissionsManager.shared

    private var state: AppState = .needsScreenRecording
    private var content: AvailableContent?

    private let menu = NSMenu()

    override init() {
        self.statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        super.init()

        updateStatusButton()
        menu.delegate = self

        // Don't attach statusItem.menu — we intercept clicks via button.action so
        // that a left click during recording stops the recording directly (no menu).
        if let button = statusItem.button {
            button.target = self
            button.action = #selector(statusButtonClicked(_:))
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }

        engine.onError = { [weak self] error in
            self?.handleEngineError(error)
        }

        refreshPermissionsState()

        Task { @MainActor in
            if case .idle = self.state {
                if let fetched = try? await SharedContent.fetch() {
                    self.content = fetched
                }
            }
        }
    }

    @objc private func statusButtonClicked(_ sender: NSStatusBarButton) {
        let event = NSApp.currentEvent
        let isSecondaryClick =
            event?.type == .rightMouseUp ||
            (event?.modifierFlags.contains(.control) ?? false)

        if case .recording = state, !isSecondaryClick {
            stopRecording()
            return
        }

        showMenu(from: sender)
    }

    private func showMenu(from button: NSStatusBarButton) {
        // Temporarily attach the menu so the button's built-in popup path is used;
        // `performClick` blocks until the menu is dismissed, after which we detach
        // so the next plain click will re-enter our action handler.
        statusItem.menu = menu
        button.performClick(nil)
        statusItem.menu = nil
    }

    // MARK: - State

    private func refreshPermissionsState() {
        if case .recording = state { return }
        let snap = permissions.snapshot()
        state = snap.screenRecording ? .idle : .needsScreenRecording
    }

    private func updateStatusButton() {
        guard let button = statusItem.button else { return }
        switch state {
        case .recording:
            let cfg = NSImage.SymbolConfiguration(paletteColors: [.systemRed])
            let image = NSImage(systemSymbolName: "record.circle.fill",
                                accessibilityDescription: "Recording")?
                .withSymbolConfiguration(cfg)
            button.image = image
        default:
            let image = NSImage(systemSymbolName: "record.circle",
                                accessibilityDescription: "openXRecorder")
            button.image = image
        }
    }

    private func rebuildMenu() {
        MenuBuilder.populate(
            menu,
            state: state,
            content: content,
            target: self,
            action: #selector(menuAction(_:))
        )
    }

    // MARK: - Actions

    @objc private func menuAction(_ sender: NSMenuItem) {
        guard let cmd = sender.representedObject as? MenuCommand else { return }
        switch cmd {
        case .start(let target):          startRecording(target: target)
        case .stop:                       stopRecording()
        case .cancel:                     cancelRecording()
        case .openSettings(let kind):     permissions.openSystemSettings(for: kind)
        case .openRecordingsFolder:       openRecordingsFolder()
        case .changeOutputFolder:         chooseOutputFolder()
        case .resetOutputFolder:          SettingsStore.shared.resetOutputFolder()
        case .refreshSources:             refreshSources()
        case .toggleNoiseReduction:       SettingsStore.shared.setNoiseReduction(!SettingsStore.shared.noiseReductionEnabled)
        }
    }

    private func refreshSources() {
        content = nil
        Task { @MainActor in
            if let fetched = try? await SharedContent.fetch() {
                self.content = fetched
            }
        }
    }

    private func chooseOutputFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.canCreateDirectories = true
        panel.prompt = "Choose"
        panel.message = "Choose a folder for recordings."
        panel.directoryURL = SettingsStore.shared.outputFolderURL
        NSApp.activate(ignoringOtherApps: true)
        if panel.runModal() == .OK, let url = panel.url {
            SettingsStore.shared.setOutputFolder(url)
        }
    }

    private func startRecording(target: CaptureTarget) {
        Task { @MainActor in
            let micOK = await self.permissions.requestMicrophone()
            if !micOK {
                self.presentAlert(
                    title: "Microphone permission required",
                    message: "Grant microphone access in System Settings to record a voice-over track, then try again."
                )
                return
            }
            do {
                let url = try await self.engine.start(target: target)
                self.state = .recording(startedAt: Date(), url: url)
                self.updateStatusButton()
            } catch {
                self.refreshPermissionsState()
                self.updateStatusButton()
                self.presentAlert(
                    title: "Failed to start recording",
                    message: error.localizedDescription
                )
            }
        }
    }

    private func stopRecording() {
        guard case .recording = state else { return }
        Task { @MainActor in
            do {
                let url = try await self.engine.stop()
                self.state = .idle
                self.updateStatusButton()
                NSWorkspace.shared.activateFileViewerSelecting([url])
            } catch {
                self.state = .idle
                self.updateStatusButton()
                self.presentAlert(
                    title: "Recording failed to save",
                    message: error.localizedDescription
                )
            }
        }
    }

    private func cancelRecording() {
        guard case .recording = state else { return }
        Task { @MainActor in
            await self.engine.cancel()
            self.state = .idle
            self.updateStatusButton()
        }
    }

    private func handleEngineError(_ error: Error) {
        // Called from RecordingEngine.onError on MainActor.
        // Most likely cause: captured window closed.
        guard case .recording = state else { return }
        Task { @MainActor in
            do {
                let url = try await self.engine.stop()
                self.state = .idle
                self.updateStatusButton()
                NSWorkspace.shared.activateFileViewerSelecting([url])
                self.presentAlert(
                    title: "Recording stopped",
                    message: "The capture source ended unexpectedly. The partial recording has been saved.\n\n\(error.localizedDescription)"
                )
            } catch {
                self.state = .idle
                self.updateStatusButton()
                self.presentAlert(
                    title: "Recording interrupted",
                    message: error.localizedDescription
                )
            }
        }
    }

    private func openRecordingsFolder() {
        let folder = SettingsStore.shared.outputFolderURL
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        NSWorkspace.shared.open(folder)
    }

    private func presentAlert(title: String, message: String) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        alert.alertStyle = .warning
        alert.addButton(withTitle: "OK")
        alert.runModal()
    }
}

// MARK: - NSMenuDelegate

extension StatusBarController: NSMenuDelegate {
    func menuNeedsUpdate(_ menu: NSMenu) {
        refreshPermissionsState()
        rebuildMenu()

        // Kick off a fresh fetch in the background so subsequent opens are up-to-date.
        if case .idle = state {
            Task { @MainActor in
                if let fetched = try? await SharedContent.fetch() {
                    self.content = fetched
                }
            }
        }
    }
}

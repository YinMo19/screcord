import SwiftUI

@main
struct ScrecordApp {
    @MainActor static func main() {
        let app = NSApplication.shared
        let recorder = Recorder()
        app.delegate = recorder
        withExtendedLifetime(recorder) { app.run() }
    }
}

@Observable
@MainActor
final class Recorder: NSObject, NSApplicationDelegate {
    enum Phase { case idle, choosing, settings, starting, recording, saving }

    let preferences = Preferences()
    private(set) var phase = Phase.idle
    private(set) var selection: Selection?
    private(set) var sharedShortcut = false
    var listening = false
    var shortcutError: String?

    @ObservationIgnored private lazy var hotKey = GlobalShortcut { [weak self] in self?.toggle() }
    @ObservationIgnored private var toolbar: FloatingPanel?
    @ObservationIgnored private var overlays: [FloatingPanel] = []
    @ObservationIgnored private var statusItem: NSStatusItem?
    @ObservationIgnored private var capture: Capture?
    @ObservationIgnored private var quitting = false
    @ObservationIgnored private var pendingInterruption: Error?
    @ObservationIgnored private var keyMonitor: Any?

    func applicationDidFinishLaunching(_ notification: Notification) {
        guard NSClassFromString("XCTestCase") == nil else { return }
        updateMenuBar()
        let registered = hotKey.register(preferences.shortcut)
        sharedShortcut = hotKey.isShared
        if !registered {
            showSettings()
            shortcutError = String(localized: "Shortcut unavailable. Choose a different combination.")
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if phase == .idle { choose() }
        toolbar?.orderFrontRegardless()
        return false
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        switch phase {
        case .recording, .saving:
            quitting = true
            stop()
            return .terminateLater
        case .starting: return .terminateCancel
        default: return .terminateNow
        }
    }

    func updateMenuBar() {
        if let item = statusItem { NSStatusBar.system.removeStatusItem(item) }
        statusItem = nil
        guard preferences.showInMenuBar else { return }
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = NSImage(systemSymbolName: "record.circle", accessibilityDescription: "Screcord")
        let menu = NSMenu()
        let action = phase == .recording ? String(localized: "Stop Recording") : String(localized: "Show Recorder")
        menu.addItem(withTitle: action, action: #selector(menuAction), keyEquivalent: "").target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: String(localized: "Quit Screcord"), action: #selector(NSApplication.terminate(_:)),
                     keyEquivalent: "q")
        item.menu = menu
        statusItem = item
    }

    @objc private func menuAction() {
        if phase == .recording { stop() }
        else if phase == .idle { choose() }
        else { toolbar?.orderFrontRegardless() }
    }

    @objc private func displaysChanged() {
        if phase == .choosing { choose() }
    }

    private func handle(_ event: NSEvent) -> Bool {
        guard phase == .settings else { return false }
        if event.keyCode == 53 {
            dismiss()
        } else if listening {
            if let shortcut = Shortcut.from(event) { bind(shortcut) }
            else { shortcutError = String(localized: "Use Control, Option or Command with a letter or number.") }
        } else if event.modifierFlags.contains(.command) && event.charactersIgnoringModifiers == "q" {
            NSApp.terminate(nil)
        } else { return false }
        return true
    }

    func bind(_ shortcut: Shortcut) {
        if hotKey.register(shortcut) {
            sharedShortcut = hotKey.isShared
            preferences.shortcut = shortcut
            listening = false
            shortcutError = nil
        } else {
            shortcutError = String(localized: "Shortcut unavailable. Choose a different combination.")
        }
    }

    private func toggle() {
        switch phase {
        case .idle:
            if preferences.instantStart, let screen = NSScreen.underPointer {
                selection = Selection(screen: screen, target: .display)
                phase = .choosing
                start()
            } else { choose() }
        case .choosing: handlePickerKey(.confirm)
        case .recording: stop()
        case .settings: listening = false
        case .starting, .saving: break
        }
    }

    private func handlePickerKey(_ key: GlobalShortcut.PickerKey) {
        guard phase == .choosing else { return }
        switch key {
        case .cancel: dismiss()
        case .fullScreen:
            if let screen = NSScreen.underPointer { select(Selection(screen: screen, target: .display)) }
        case .confirm:
            if selection != nil { start() }
            else {
                for panel in overlays {
                    (panel.contentView as? SelectionOverlay)?.confirmUnderPointer()
                }
            }
        }
    }

    private func hidePanels() {
        hotKey.endPicking()
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        keyMonitor = nil
        NotificationCenter.default.removeObserver(self, name: NSApplication.didChangeScreenParametersNotification, object: nil)
        overlays.forEach { $0.orderOut(nil) }
        overlays.removeAll()
        NSCursor.arrow.set()
        toolbar?.orderOut(nil)
        toolbar = nil
    }

    func dismiss() {
        hidePanels()
        selection = nil
        listening = false
        phase = .idle
    }

    private func monitorKeys() {
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            self?.handle(event) == true ? nil : event
        }
    }

    func choose() {
        selection = nil
        returnToSelection()
    }

    func returnToSelection() {
        hidePanels()
        phase = .choosing
        listening = false
        hotKey.beginPicking { [weak self] key in self?.handlePickerKey(key) }
        NotificationCenter.default.addObserver(self, selector: #selector(displaysChanged),
                                              name: NSApplication.didChangeScreenParametersNotification, object: nil)
        let windows = WindowChoice.visible()
        let active = selection?.screen ?? NSScreen.underPointer
        for screen in NSScreen.screens {
            let view = SelectionOverlay(screen: screen, windows: windows)
            view.onSelect = { [weak self] in self?.select($0) }
            let panel = FloatingPanel(overlay: view)
            overlays.append(panel)
            panel.orderFrontRegardless()
            if screen == active {
                view.preview(at: view.convert(panel.mouseLocationOutsideOfEventStream, from: nil))
            }
        }
        if let selection { select(selection) }
    }

    func select(_ choice: Selection?) {
        guard phase == .choosing else { return }
        toolbar?.orderOut(nil)
        toolbar = nil
        selection = choice
        for panel in overlays {
            (panel.contentView as? SelectionOverlay)?.show(choice)
        }
        guard let choice else { return }
        let bar = FloatingPanel(on: choice.screen) { ContentView(recorder: self, selection: choice) }
        bar.anchor(to: choice)
        bar.orderFrontRegardless()
        toolbar = bar
    }

    func showSettings() {
        guard let screen = selection?.screen ?? NSScreen.underPointer else { return }
        hidePanels()
        phase = .settings
        monitorKeys()
        toolbar = FloatingPanel(on: screen, acceptsKeyboard: true) { SettingsView(recorder: self) }
        toolbar?.makeKeyAndOrderFront(nil)
    }

    func start() {
        guard phase == .choosing, let selection else { return }
        phase = .starting
        hidePanels()
        pendingInterruption = nil
        toolbar = FloatingPanel(on: selection.screen) { ProgressPanel(title: "Preparing…") }
        toolbar?.orderFrontRegardless()
        Task { [self] in
            do {
                let session = try await Capture.prepare(selection, preferences: preferences) { [weak self] error in
                    Task { @MainActor [weak self] in
                        if self?.phase == .starting { self?.pendingInterruption = error }
                        else { self?.stop(interruption: error) }
                    }
                }
                capture = session
                try await session.start()
                phase = .recording
                hidePanels()
                updateMenuBar()
                toolbar = FloatingPanel(on: selection.screen) { RecordingView(started: .now, stop: self.stop) }
                toolbar?.orderFrontRegardless()
                if let pendingInterruption { stop(interruption: pendingInterruption) }
            } catch {
                capture = nil
                dismiss()
                present(error)
            }
        }
    }

    func stop() { stop(interruption: nil) }

    private func stop(interruption: Error?) {
        guard phase == .recording, let capture else { return }
        phase = .saving
        updateMenuBar()
        hidePanels()
        if let screen = NSScreen.underPointer {
            toolbar = FloatingPanel(on: screen) { ProgressPanel(title: "Saving MP4…") }
            toolbar?.orderFrontRegardless()
        }
        Task {
            defer {
                self.capture = nil
                if quitting { NSApp.reply(toApplicationShouldTerminate: true) }
            }
            do {
                let file = try await capture.stop()
                let copied = NSPasteboard.general.copyRecording(file)
                dismiss()
                if !quitting { showResult(file, copied: copied, interrupted: interruption != nil) }
            } catch {
                dismiss()
                let recovery = capture.recoveryURL
                if FileManager.default.fileExists(atPath: recovery.path) {
                    let note = String(localized: "The original MKV was kept at")
                    present(RecordingError(error.localizedDescription + "\n\n" + note + " " + recovery.path))
                } else { present(interruption ?? error) }
            }
        }
    }

    private func showResult(_ file: URL, copied: Bool, interrupted: Bool) {
        guard let screen = NSScreen.underPointer else { return }
        let result = FloatingPanel(on: screen) { ResultView(file: file, copied: copied, interrupted: interrupted) }
        result.orderFrontRegardless()
        toolbar = result
        Task { [weak result] in
            try? await Task.sleep(for: .seconds(4))
            if toolbar === result { toolbar?.orderOut(nil); toolbar = nil }
        }
    }

    private func present(_ error: Error) {
        NSApp.activate()
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = String(localized: "Recording unavailable")
        alert.informativeText = error.localizedDescription
        if let permission = error as? PermissionError {
            alert.addButton(withTitle: String(localized: "Open System Settings"))
            alert.addButton(withTitle: String(localized: "Cancel"))
            if alert.runModal() == .alertFirstButtonReturn { NSWorkspace.shared.open(permission.url) }
        } else {
            alert.runModal()
        }
    }
}

extension NSPasteboard {
    func copyRecording(_ file: URL) -> Bool {
        clearContents()
        return writeObjects([file as NSURL])
    }
}

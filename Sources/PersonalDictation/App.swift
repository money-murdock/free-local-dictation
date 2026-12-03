import AppKit
import AVFoundation
import ApplicationServices
import DictationCore

@MainActor final class AppController: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private let services = LocalServices()
    private let recorder = Recorder()
    private let monitor = FnMonitor()
    private var statusItem: NSStatusItem!
    private var statusMenu: NSMenuItem!
    private var window: NSWindow!
    private var indicator: NSPanel!
    private let statusLabel = NSTextField(wrappingLabelWithString: "Getting ready…")
    private let permissionsLabel = NSTextField(wrappingLabelWithString: "")
    private let indicatorLabel = NSTextField(labelWithString: "")
    private let transcriptView = NSTextView()
    private var phase = "idle"
    private var session = 0
    private var target: InsertionTarget?
    private var processing: Task<Void, Never>?
    private var safetyTimer: Timer?
    private var permissionTimer: Timer?
    private var destinationClickMonitor: Any?
    private var hideIndicator: DispatchWorkItem?
    private var lastText = ""

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        buildMenu()
        buildWindow()
        buildIndicator()
        monitor.onAction = { [weak self] action in self?.gesture(action) }
        monitor.onEscape = { [weak self] in self?.cancel() }
        monitor.onLostAccess = { [weak self] in self?.cancel(message: "Keyboard monitoring paused. Release Fn and try again.") }
        monitor.onKeyboardInput = { InsertionTarget.noteFocusChange() }
        refreshPermissions()
        permissionTimer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refreshPermissions() }
        }
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(willSleep), name: NSWorkspace.willSleepNotification, object: nil)
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(didWake), name: NSWorkspace.didWakeNotification, object: nil)
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(targetActivated(_:)), name: NSWorkspace.didActivateApplicationNotification, object: nil)
        destinationClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]) { _ in
            MainActor.assumeIsolated { InsertionTarget.noteFocusChange() }
        }
        if !CommandLine.arguments.contains("--background") { showWindow() }
    }
    func applicationWillTerminate(_ notification: Notification) {
        session += 1
        processing?.cancel()
        recorder.cancel()
        monitor.stop()
        if let destinationClickMonitor { NSEvent.removeMonitor(destinationClickMonitor) }
    }
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        let pending = processing
        cancel()
        recorder.cancel()
        guard let pending else { return .terminateNow }
        Task {
            await pending.value
            sender.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }
    @objc private func willSleep() {
        cancel(message: "Paused for sleep. Hold Fn when you're ready.")
        monitor.stop()
    }
    @objc private func didWake() {
        // A key release may occur while asleep, leaving the old gesture state stale.
        InsertionTarget.noteFocusChange()
        monitor.stop()
        refreshPermissions()
    }
    @objc private func targetActivated(_ notification: Notification) {
        guard let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
        // Prepare when switching apps so Chromium can build its tree before Fn is pressed.
        InsertionTarget.prepareAccessibility(for: app)
    }

    private func buildMenu() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.button?.image = NSImage(systemSymbolName: "waveform", accessibilityDescription: "Personal Dictation")
        let menu = NSMenu()
        statusMenu = NSMenuItem(title: "Personal Dictation", action: nil, keyEquivalent: "")
        menu.addItem(statusMenu)
        menu.addItem(.separator())
        addMenu(menu, "Open Personal Dictation…", #selector(showWindow), ",")
        addMenu(menu, "Copy Last Text", #selector(copyText))
        addMenu(menu, "Copy Insertion Details", #selector(copyInsertionDetails))
        addMenu(menu, "Cancel Dictation", #selector(cancelFromMenu), ".")
        menu.addItem(.separator())
        addMenu(menu, "Quit Personal Dictation", #selector(quit), "q")
        statusItem.menu = menu
    }
    private func addMenu(_ menu: NSMenu, _ title: String, _ action: Selector, _ key: String = "") {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.target = self
        menu.addItem(item)
    }
    private func button(_ title: String, _ action: Selector) -> NSButton {
        let button = NSButton(title: title, target: self, action: action)
        button.bezelStyle = .rounded
        return button
    }
    private func buildWindow() {
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 620, height: 610), styleMask: [.titled, .closable, .miniaturizable], backing: .buffered, defer: false)
        window.title = "Personal Dictation"
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.center()
        let title = NSTextField(labelWithString: "Speak naturally. Keep your voice.")
        title.font = .systemFont(ofSize: 25, weight: .semibold)
        let subtitle = NSTextField(wrappingLabelWithString: "Hold Fn to speak. Release to get clear, punctuated text in the app you're using. Everything stays on this Mac.")
        subtitle.font = .systemFont(ofSize: 14)
        subtitle.textColor = .secondaryLabelColor
        statusLabel.font = .systemFont(ofSize: 14, weight: .medium)
        permissionsLabel.font = .systemFont(ofSize: 12)
        permissionsLabel.textColor = .secondaryLabelColor
        let permissions = NSStackView(views: [button("Enable Microphone", #selector(requestMicrophone)), button("Enable Accessibility", #selector(requestAccessibility))])
        permissions.spacing = 10
        let keyboard = NSTextField(wrappingLabelWithString: "In Keyboard settings, set “Press 🌐 key to” to “Do Nothing”. Fn shortcuts still work; they cancel a dictation. Press Esc to cancel at any time.")
        keyboard.font = .systemFont(ofSize: 12)
        keyboard.textColor = .secondaryLabelColor
        let divider = NSBox(); divider.boxType = .separator
        let recoveryTitle = NSTextField(labelWithString: "Last dictation")
        recoveryTitle.font = .systemFont(ofSize: 14, weight: .semibold)
        let recoveryHint = NSTextField(wrappingLabelWithString: "Kept in memory until you quit. If the destination changes, your text stays here so you can copy it yourself.")
        recoveryHint.font = .systemFont(ofSize: 12)
        recoveryHint.textColor = .secondaryLabelColor
        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.borderType = .bezelBorder
        transcriptView.isEditable = false
        transcriptView.isSelectable = true
        transcriptView.isRichText = false
        transcriptView.font = .systemFont(ofSize: 14)
        transcriptView.textContainerInset = NSSize(width: 10, height: 10)
        transcriptView.autoresizingMask = [.width]
        transcriptView.textContainer?.widthTracksTextView = true
        scroll.documentView = transcriptView
        let actions = NSStackView(views: [button("Copy Text", #selector(copyText)), button("Clear", #selector(clearText)), button("Cancel", #selector(cancelFromMenu))])
        actions.spacing = 10
        let advanced = NSStackView(views: [button("Keyboard Settings…", #selector(keyboardSettings)), button("Check Local Models", #selector(checkModels))])
        advanced.spacing = 10
        let stack = NSStackView(views: [title, subtitle, statusLabel, permissionsLabel, permissions, keyboard, advanced, divider, recoveryTitle, recoveryHint, scroll, actions])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 14
        stack.translatesAutoresizingMaskIntoConstraints = false
        window.contentView!.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: window.contentView!.leadingAnchor, constant: 28),
            stack.trailingAnchor.constraint(equalTo: window.contentView!.trailingAnchor, constant: -28),
            stack.topAnchor.constraint(equalTo: window.contentView!.topAnchor, constant: 26),
            stack.bottomAnchor.constraint(lessThanOrEqualTo: window.contentView!.bottomAnchor, constant: -24),
            scroll.widthAnchor.constraint(equalTo: stack.widthAnchor),
            scroll.heightAnchor.constraint(equalToConstant: 130),
            divider.widthAnchor.constraint(equalTo: stack.widthAnchor)
        ])
        for view in [subtitle, statusLabel, permissionsLabel, keyboard, recoveryHint] {
            view.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        }
    }
    private func buildIndicator() {
        indicator = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 300, height: 50), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        indicator.level = .floating
        indicator.isOpaque = false
        indicator.backgroundColor = .clear
        indicator.hasShadow = true
        indicator.ignoresMouseEvents = true
        indicator.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        let background = NSVisualEffectView()
        background.material = .hudWindow
        background.state = .active
        background.wantsLayer = true
        background.layer?.cornerRadius = 16
        indicatorLabel.font = .systemFont(ofSize: 14, weight: .medium)
        indicatorLabel.alignment = .center
        indicatorLabel.frame = NSRect(x: 12, y: 15, width: 276, height: 22)
        background.addSubview(indicatorLabel)
        indicator.contentView = background
    }
    private func display(_ message: String, overlay: Bool = false, briefly: Bool = false) {
        statusLabel.stringValue = message
        statusMenu.title = message
        statusItem.button?.image = NSImage(systemSymbolName: phase == "recording" ? "mic.fill" : "waveform", accessibilityDescription: message)
        if overlay {
            hideIndicator?.cancel()
            indicatorLabel.stringValue = message
            if let screen = NSScreen.main {
                indicator.setFrameOrigin(NSPoint(x: screen.visibleFrame.midX - 150, y: screen.visibleFrame.minY + 70))
            }
            indicator.orderFrontRegardless()
            if briefly {
                let work = DispatchWorkItem { [weak self] in self?.indicator.orderOut(nil) }
                hideIndicator = work
                DispatchQueue.main.asyncAfter(deadline: .now() + 2.5, execute: work)
            }
        }
    }
    private func refreshPermissions() {
        let mic = AVCaptureDevice.authorizationStatus(for: .audio) == .authorized
        let access = AXIsProcessTrusted()
        if !mic && phase != "idle" { cancel(message: "Microphone permission was removed — dictation canceled.") }
        permissionsLabel.stringValue = "Microphone: \(mic ? "enabled" : "needed")   •   Accessibility: \(access ? "enabled" : "needed")   •   Cleanup: \(services.cleanupModel)"
        if !access && monitor.running {
            cancel(message: "Accessibility permission is needed.")
            monitor.stop()
        }
        if access && !monitor.running {
            if phase != "idle" { cancel(message: "Keyboard monitoring recovered. Release Fn and try again.") }
            if !monitor.start() { display("Couldn't monitor Fn. Quit and reopen after enabling Accessibility."); return }
        }
        guard phase == "idle" else { return }
        do {
            try services.validate()
            if mic && access && monitor.running {
                if statusLabel.stringValue == "Getting ready…" || statusLabel.stringValue.contains("permission") {
                    display("Ready — hold Fn to dictate")
                }
            } else { display("Enable microphone and Accessibility permissions to begin.") }
        } catch { display(error.localizedDescription) }
    }
    @objc private func requestMicrophone() {
        if AVCaptureDevice.authorizationStatus(for: .audio) == .notDetermined {
            AVCaptureDevice.requestAccess(for: .audio) { [weak self] _ in
                Task { @MainActor in self?.refreshPermissions() }
            }
        } else {
            NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone")!)
        }
    }
    @objc private func requestAccessibility() {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
    }
    @objc private func keyboardSettings() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.Keyboard-Settings.extension")!)
    }
    @objc private func checkModels() {
        display("Checking local Ollama…")
        Task { [weak self] in
            guard let self else { return }
            do {
                var request = URLRequest(url: URL(string: "http://127.0.0.1:11434/api/tags")!)
                request.timeoutInterval = 5
                let (data, _) = try await URLSession.shared.data(for: request)
                let object = try JSONSerialization.jsonObject(with: data) as? [String: Any]
                let models = object?["models"] as? [[String: Any]] ?? []
                let found = models.contains { $0["name"] as? String == self.services.cleanupModel }
                self.display(found ? "Ready — \(self.services.cleanupModel) is available locally" : "Model missing: \(self.services.cleanupModel)")
            } catch { self.display("Open Ollama to enable local text cleanup.") }
        }
    }
    private func gesture(_ action: GestureAction) {
        switch action {
        case .start: begin()
        case .stop: finishRecording()
        case .cancel: if phase == "recording" { cancel(message: "Fn shortcut — dictation canceled") }
        case .none: break
        }
    }
    private func begin() {
        guard phase == "idle" else { return }
        guard AVCaptureDevice.authorizationStatus(for: .audio) == .authorized, AXIsProcessTrusted() else {
            display("Enable permissions in Personal Dictation.", overlay: true, briefly: true)
            return
        }
        do {
            try services.validate()
            InsertionDiagnostics.begin(bundle: NSWorkspace.shared.frontmostApplication?.bundleIdentifier)
            target = InsertionTarget.capture(recordDiagnostics: true)
            try recorder.start()
            session += 1
            phase = "recording"
            display("● Listening — release Fn to finish", overlay: true)
            let start = Date()
            safetyTimer?.invalidate()
            safetyTimer = Timer.scheduledTimer(withTimeInterval: 0.15, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    if !self.recorder.isRecording {
                        self.cancel(message: "Microphone disconnected or stopped. Check your input device and try again.")
                    } else if Date().timeIntervalSince(start) > 180 {
                        self.cancel(message: "Three-minute limit reached. Try shorter dictations.")
                    } else if !CGEventSource.flagsState(.hidSystemState).contains(.maskSecondaryFn) {
                        self.finishRecording()
                    }
                }
            }
        } catch { display(error.localizedDescription, overlay: true, briefly: true) }
    }
    private func finishRecording() {
        guard phase == "recording" else { return }
        safetyTimer?.invalidate()
        safetyTimer = nil
        guard let recording = recorder.stop() else { cancel(); return }
        guard TextPolicy.acceptAudio(duration: recording.duration, peakDB: recording.peakDB) else {
            try? FileManager.default.removeItem(at: recording.url.deletingLastPathComponent())
            phase = "idle"
            display("No speech captured — try holding Fn longer", overlay: true, briefly: true)
            return
        }
        phase = "processing"
        let token = session
        let destination = target
        display("Transcribing on your Mac…", overlay: true)
        processing = Task { [weak self] in
            guard let self else { return }
            defer { try? FileManager.default.removeItem(at: recording.url.deletingLastPathComponent()) }
            do {
                let raw = try await self.services.transcribe(recording.url)
                try Task.checkCancellation()
                guard self.session == token else { return }
                guard !raw.isEmpty else {
                    self.phase = "idle"
                    self.display("No speech detected", overlay: true, briefly: true)
                    return
                }
                self.setText(raw)
                self.display("Cleaning up your words…", overlay: true)
                let clean: String
                do { clean = try await self.services.clean(raw) }
                catch {
                    try Task.checkCancellation()
                    guard self.session == token else { return }
                    self.phase = "idle"
                    self.display("Cleanup unavailable — original text saved", overlay: true, briefly: true)
                    return
                }
                try Task.checkCancellation()
                guard self.session == token else { return }
                self.setText(clean)
                self.phase = "idle"
                let insertion = destination.map { Inserter.paste(clean, target: $0, session: token, activeSession: self.session) } ?? .unsupported
                InsertionDiagnostics.finish(insertion)
                if insertion == .pasteSent, let destination {
                    self.display("Paste sent to \(destination.name)", overlay: true, briefly: true)
                } else {
                    let reason = insertion == .destinationChanged ? "Text field changed" : "Couldn't type into this field"
                    self.display("\(reason) — use Copy Last Text", overlay: true, briefly: true)
                }
            } catch is CancellationError { /* The cancel action owns visible state. */ }
            catch {
                guard self.session == token else { return }
                self.phase = "idle"
                self.display(error.localizedDescription, overlay: true, briefly: true)
            }
        }
    }
    private func setText(_ text: String) {
        lastText = text
        transcriptView.string = text
    }
    private func cancel(message: String = "Canceled — hold Fn to start again") {
        guard phase != "idle" else { return }
        session += 1
        processing?.cancel()
        processing = nil
        recorder.cancel()
        safetyTimer?.invalidate()
        safetyTimer = nil
        phase = "idle"
        display(message, overlay: true, briefly: true)
    }
    @objc private func cancelFromMenu() { cancel() }
    @objc private func showWindow() {
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }
    @objc private func copyText() {
        guard !lastText.isEmpty else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(lastText, forType: .string)
        display("Copied — paste your text wherever you need it")
    }
    @objc private func clearText() { setText("") }
    @objc private func copyInsertionDetails() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(InsertionDiagnostics.text(), forType: .string)
        display("Copied insertion details — no dictated text included")
    }
    @objc private func quit() { NSApp.terminate(nil) }
}

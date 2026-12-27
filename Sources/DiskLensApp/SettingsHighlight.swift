import AppKit

/// A temporary, click-through guide above System Settings. It never activates a control.
@MainActor
final class SettingsHighlight {
    static let settingsID = "com.apple.systempreferences"
    private var display: Task<Void, Never>?

    func hide() {
        display?.cancel()
        display = nil
    }

    func show() {
        hide()
        display = Task {
            let input = Self.interactionCount()
            // Wait for Settings to activate and finish scrolling before drawing anything.
            for _ in 0..<30 {
                guard !Task.isCancelled, Self.interactionCount() == input else { return }
                if let window = Self.settingsWindow() {
                    try? await Task.sleep(for: .milliseconds(650))
                    guard !Task.isCancelled, Self.interactionCount() == input,
                        Self.settingsWindow() == window, let top = NSScreen.screens.first?.frame.maxY
                    else { return }
                    let panel = Self.makePanel(for: window, screenTop: top)
                    panel.orderFrontRegardless()
                    defer { panel.orderOut(nil) }
                    // Programmatic navigation may not produce input events. Keep the hint short-lived.
                    let deadline = ContinuousClock.now + .seconds(4)
                    while ContinuousClock.now < deadline {
                        try? await Task.sleep(for: .milliseconds(100))
                        guard !Task.isCancelled, Self.interactionCount() == input,
                            Self.settingsWindow() == window
                        else { return }
                    }
                    return
                }
                try? await Task.sleep(for: .milliseconds(100))
            }
        }
    }

    // Counts only, so the guide can disappear on a click, scroll or keyboard navigation.
    private static func interactionCount() -> UInt32 {
        let events: [CGEventType] = [.leftMouseDown, .rightMouseDown, .scrollWheel, .keyDown]
        return events.reduce(0) { $0 &+ CGEventSource.counterForEventType(.combinedSessionState, eventType: $1) }
    }

    private static func settingsWindow() -> CGRect? {
        guard let front = NSWorkspace.shared.frontmostApplication, front.bundleIdentifier == settingsID,
            let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
                as? [[String: Any]]
        else { return nil }
        return mainFrame(in: windows, owner: front.processIdentifier)
    }

    nonisolated static func mainFrame(in windows: [[String: Any]], owner: pid_t) -> CGRect? {
        for window in windows {
            guard window[kCGWindowOwnerPID as String] as? pid_t == owner,
                window[kCGWindowLayer as String] as? Int == 0,
                let bounds = window[kCGWindowBounds as String] as? NSDictionary,
                let frame = CGRect(dictionaryRepresentation: bounds)
            else { continue }
            // System Settings can have a small, separate title-bar window in front of the main one.
            if frame.height < 40 { continue }
            return frame.width >= 560 && frame.height >= 420 ? frame : nil
        }
        return nil
    }

    // After the link scrolls to the end, this Korean layout has a 43 pt row with 774 pt below it.
    // Other layouts get a labelled hint, never a guessed position over a different privacy switch.
    nonisolated static func rowFrame(
        in window: CGRect, version: OperatingSystemVersion, language: String
    ) -> CGRect? {
        guard (version.majorVersion, version.minorVersion, version.patchVersion) == (27, 3, 1),
            language == "ko", window.size == CGSize(width: 740, height: 1050)
        else { return nil }
        return CGRect(x: window.minX + 252, y: window.maxY - 774 - 43, width: 468, height: 43)
    }

    private static func makePanel(for window: CGRect, screenTop: CGFloat) -> NSPanel {
        let language = Locale(identifier: Locale.preferredLanguages.first ?? "").language.languageCode?.identifier
        let row = rowFrame(in: window, version: ProcessInfo.processInfo.operatingSystemVersion, language: language ?? "")
        // Keep the fallback in the title bar so it cannot obscure a privacy control.
        var frame = row ?? CGRect(x: window.maxX - 352, y: window.minY + 4, width: 340, height: 44)
        frame.origin.y = screenTop - frame.maxY
        let panel = NSPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.title = "DiskLens 권한 안내"
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.hasShadow = false
        panel.level = .floating
        panel.collectionBehavior = [.transient, .ignoresCycle, .fullScreenAuxiliary]

        let view = NSView(frame: CGRect(origin: .zero, size: frame.size))
        view.wantsLayer = true
        view.layer?.borderColor = NSColor.systemRed.cgColor
        view.layer?.borderWidth = 3
        view.layer?.cornerRadius = 10
        if row == nil {
            view.layer?.backgroundColor = NSColor.windowBackgroundColor.cgColor
            let label = NSTextField(labelWithString: "DiskLens  ·  ‘전체 디스크 접근 권한’을 선택하세요")
            label.font = .systemFont(ofSize: 13, weight: .medium)
            label.sizeToFit()
            label.setFrameOrigin(
                NSPoint(x: view.bounds.midX - label.frame.width / 2, y: view.bounds.midY - label.frame.height / 2))
            view.addSubview(label)
        }
        panel.contentView = view
        return panel
    }
}

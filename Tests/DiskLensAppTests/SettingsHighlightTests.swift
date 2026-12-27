import AppKit
import Testing

@testable import DiskLensApp

struct SettingsHighlightTests {
    private let settings = CGRect(x: 117, y: 96, width: 740, height: 1050)
    private let version = OperatingSystemVersion(majorVersion: 27, minorVersion: 3, patchVersion: 1)

    @Test("Settings can list a separate title bar above its main window")
    func titleBar() {
        func window(_ frame: CGRect, pid: pid_t = 42) -> [String: Any] {
            [
                kCGWindowOwnerPID as String: pid,
                kCGWindowLayer as String: 0,
                kCGWindowBounds as String: frame.dictionaryRepresentation,
            ]
        }
        let windows = [
            window(settings.offsetBy(dx: 100, dy: 0), pid: 1),
            window(CGRect(x: 133, y: 112, width: 66, height: 20)),
            window(settings),
        ]
        #expect(SettingsHighlight.mainFrame(in: windows, owner: 42) == settings)
        let dialog = window(CGRect(x: 200, y: 200, width: 400, height: 225))
        #expect(SettingsHighlight.mainFrame(in: [dialog] + windows, owner: 42) == nil)
    }

    @Test("The highlight follows the verified window and avoids unknown privacy layouts")
    func rowPlacement() {
        let row = SettingsHighlight.rowFrame(in: settings, version: version, language: "ko")
        #expect(row == CGRect(x: 369, y: 329, width: 468, height: 43))
        let otherScreen = settings.offsetBy(dx: -1600, dy: -150)
        #expect(
            SettingsHighlight.rowFrame(in: otherScreen, version: version, language: "ko") == row?.offsetBy(dx: -1600, dy: -150))
        #expect(SettingsHighlight.rowFrame(in: settings, version: version, language: "en") == nil)
        #expect(SettingsHighlight.rowFrame(in: settings.insetBy(dx: 0, dy: 150), version: version, language: "ko") == nil)
        let changed = OperatingSystemVersion(majorVersion: 28, minorVersion: 0, patchVersion: 0)
        #expect(SettingsHighlight.rowFrame(in: settings, version: changed, language: "ko") == nil)
    }
}

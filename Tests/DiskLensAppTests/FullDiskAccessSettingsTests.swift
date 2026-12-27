import Foundation
import Testing

@testable import DiskLensApp

struct FullDiskAccessSettingsTests {
    private let app = URL(fileURLWithPath: "/Applications/DiskLens.app")
    private let modern = OperatingSystemVersion(majorVersion: 27, minorVersion: 3, patchVersion: 0)

    @Test("Only an app missing access opens settings automatically, once per user")
    func firstLaunch() throws {
        let suite = "DiskLensTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let settings = FullDiskAccessSettings(bundleURL: app, defaults: defaults, systemVersion: modern)
        let executable = URL(fileURLWithPath: "/tmp/.build/debug/DiskLensApp")
        let debug = FullDiskAccessSettings(bundleURL: executable, defaults: defaults, systemVersion: modern)

        #expect(!debug.shouldOpenAutomatically(for: .denied))
        #expect(!settings.shouldOpenAutomatically(for: .granted))
        #expect(settings.shouldOpenAutomatically(for: .unknown))
        #expect(settings.shouldOpenAutomatically(for: .denied))
        #expect(settings.requiresManualSelection)
        var attempted: [String] = []
        let failed = settings.open { url in
            #expect(settings.shouldHighlight(url) == attempted.isEmpty)
            attempted.append(url.absoluteString)
            return false
        }
        #expect(!failed)
        #expect(
            attempted == [
                "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Privacy_AllFiles",
                "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension",
                "x-apple.systempreferences:com.apple.preference.security",
            ])
        #expect(settings.shouldOpenAutomatically(for: .denied))

        let opened = settings.open { _ in true }
        #expect(opened)
        let nextLaunch = FullDiskAccessSettings(bundleURL: app, defaults: defaults, systemVersion: modern)
        #expect(!nextLaunch.shouldOpenAutomatically(for: .denied))
        #expect(!nextLaunch.shouldOpenAutomatically(for: .unknown))
    }

    @Test("Earlier macOS releases try the Full Disk Access pane before falling back")
    func legacySettings() {
        let version = OperatingSystemVersion(majorVersion: 27, minorVersion: 2, patchVersion: 1)
        let settings = FullDiskAccessSettings(bundleURL: app, systemVersion: version)
        #expect(!settings.requiresManualSelection)
        var attempts: [String] = []
        settings.open { url in
            #expect(!settings.shouldHighlight(url))
            attempts.append(url.absoluteString)
            return false
        }
        #expect(
            attempts == [
                "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles",
                "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Privacy_AllFiles",
                "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension",
            ])
    }
}

import DiskLensCore
import Foundation

struct FullDiskAccessSettings {
    private static let openedKey = "didOpenFullDiskAccessSettings"
    private let defaults: UserDefaults
    private let isAppBundle: Bool
    let requiresManualSelection: Bool

    init(
        bundleURL: URL = Bundle.main.bundleURL,
        defaults: UserDefaults = .standard,
        systemVersion: OperatingSystemVersion = ProcessInfo.processInfo.operatingSystemVersion
    ) {
        self.defaults = defaults
        isAppBundle = bundleURL.pathExtension.lowercased() == "app"
        // macOS 27.3 removed direct navigation into the Full Disk Access pane.
        requiresManualSelection = (systemVersion.majorVersion, systemVersion.minorVersion) >= (27, 3)
    }

    func shouldOpenAutomatically(for status: FullDiskAccessStatus) -> Bool {
        isAppBundle && status != .granted && !defaults.bool(forKey: Self.openedKey)
    }

    @discardableResult
    func open(using openURL: (URL) -> Bool) -> Bool {
        let privacy = "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension"
        let security = "x-apple.systempreferences:com.apple.preference.security"
        // On 27.3.1 this hint scrolls the privacy list to the relevant section. The user still selects the row.
        let accessSection = "\(privacy)?Privacy_AllFiles"
        let links =
            requiresManualSelection
            ? [accessSection, privacy, security]
            : ["\(security)?Privacy_AllFiles", accessSection, privacy]

        for link in links {
            if let url = URL(string: link), openURL(url) {
                if isAppBundle {
                    defaults.set(true, forKey: Self.openedKey)
                }
                return true
            }
        }
        return false
    }
}

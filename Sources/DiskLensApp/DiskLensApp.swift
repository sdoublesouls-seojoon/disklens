import AppKit
import SwiftUI

@main
struct DiskLensApp: App {
    init() {
        NSApplication.shared.setActivationPolicy(.regular)
        if let iconURL = Bundle.main.url(forResource: "AppIcon", withExtension: "png"),
           let icon = NSImage(contentsOf: iconURL) {
            NSApplication.shared.applicationIconImage = icon
        }
        NSApplication.shared.activate()
    }

    var body: some Scene {
        Window("DiskLens", id: "main") {
            ContentView()
        }
        .windowStyle(.titleBar)
        .defaultSize(width: 1080, height: 760)
    }
}

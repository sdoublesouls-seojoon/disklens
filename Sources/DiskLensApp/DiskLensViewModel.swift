import AppKit
import Foundation
import DiskLensCore

@MainActor
final class DiskLensViewModel: ObservableObject {
    @Published var snapshot: ScanSnapshot?
    @Published var isScanning = false
    @Published var isCleaningBrew = false
    @Published var isTrashing = false
    @Published var selectedGroupId: String?
    @Published var searchText = ""
    @Published var safetyFilter: SafetyLevel?
    @Published var toastMessage: String?
    @Published var toastIsError = false
    @Published var showBrewConfirm = false
    @Published var pendingTrashEntry: DiskEntry?
    @Published var referencesByGroupId: [String: ReferenceCheckResult] = [:]
    @Published var checkingRefsGroupId: String?
    @Published var fullDiskAccess: FullDiskAccessStatus = .unknown
    @Published var showPermissionOnboarding = false
    @Published var onboardingCheckNotice: String?
    @Published var didOpenSettingsFromOnboarding = false
    @Published var didDragAppFromOnboarding = false

    let accessSettings = FullDiskAccessSettings()
    private let settingsHighlight = SettingsHighlight()
    private var didCheckForInitialSetup = false
    private weak var guideWindow: NSWindow?
    private var originalFrame: NSRect?
    private var scanGeneration: UInt64 = 0
    private var permissionPollTask: Task<Void, Never>?

    var isBusy: Bool {
        isScanning || isCleaningBrew || isTrashing
    }

    var isRunningFromAppBundle: Bool {
        draggableAppBundleURL.pathExtension.lowercased() == "app"
    }

    var draggableAppBundleURL: URL {
        let bundleURL = Bundle.main.bundleURL
        if bundleURL.pathExtension.lowercased() == "app" {
            return bundleURL
        }
        // Fallback when launched via `swift run`: point to local built .app bundle if available
        if let execPath = Bundle.main.executableURL?.standardizedFileURL.path,
           let buildRange = execPath.range(of: "/.build/") {
            let root = String(execPath[..<buildRange.lowerBound])
            let builtApp = URL(fileURLWithPath: "\(root)/.build/app.noindex/DiskLens.app")
            if FileManager.default.fileExists(atPath: builtApp.path) {
                return builtApp
            }
        }
        let installedApp = URL(fileURLWithPath: "/Applications/DiskLens.app")
        if FileManager.default.fileExists(atPath: installedApp.path) {
            return installedApp
        }
        return Bundle.main.executableURL ?? bundleURL
    }

    var currentAppLocationURL: URL {
        draggableAppBundleURL
    }

    init() {
        let status = DiskScanner.checkFullDiskAccess()
        self.fullDiskAccess = status
        if status == .granted {
            refresh()
        } else {
            presentPermissionGuide()
        }
    }

    var filteredGroups: [MatchedGroup] {
        guard let groups = snapshot?.groups else { return [] }
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return groups.filter { g in
            if let filter = safetyFilter, g.safety != filter { return false }
            if q.isEmpty { return true }
            if g.name.lowercased().contains(q) { return true }
            return g.entries.contains { $0.name.lowercased().contains(q) || $0.path.lowercased().contains(q) }
        }
    }

    var selectedGroup: MatchedGroup? {
        guard let id = selectedGroupId else { return nil }
        return snapshot?.groups.first { $0.id == id }
    }

    func syncSelection() {
        if let id = selectedGroupId, !filteredGroups.contains(where: { $0.id == id }) {
            selectedGroupId = filteredGroups.first?.id
        } else if selectedGroupId == nil {
            selectedGroupId = filteredGroups.first?.id
        }
    }

    func refresh() {
        guard !isBusy else { return }
        isScanning = true
        scanGeneration &+= 1
        let generation = scanGeneration
        Task.detached(priority: .userInitiated) {
            let snap = DiskScanner.scan()
            await MainActor.run {
                guard self.scanGeneration == generation else { return }
                self.snapshot = snap
                self.fullDiskAccess = snap.fullDiskAccess
                self.referencesByGroupId.removeAll()
                self.isScanning = false
                self.syncSelection()
            }
        }
    }

    func runBrewCleanup() {
        guard !isCleaningBrew && !isTrashing else { return }
        isCleaningBrew = true
        isScanning = false
        scanGeneration &+= 1
        let generation = scanGeneration
        Task.detached(priority: .userInitiated) {
            do {
                _ = try DiskScanner.runBrewClean()
                let snap = DiskScanner.scan()
                await MainActor.run {
                    guard self.scanGeneration == generation else {
                        self.isCleaningBrew = false
                        return
                    }
                    self.snapshot = snap
                    self.referencesByGroupId.removeAll()
                    self.isCleaningBrew = false
                    self.syncSelection()
                    if let brewWarning = snap.brewWarning {
                        self.showToast("Brew 정리 완료 (재검사 경고: \(brewWarning))", isError: true)
                    } else {
                        self.showToast("Brew 정리 완료", isError: false)
                    }
                }
            } catch {
                await MainActor.run {
                    self.isCleaningBrew = false
                    self.showToast(error.localizedDescription, isError: true)
                }
            }
        }
    }

    func revealInFinder(path: String) {
        let url = URL(fileURLWithPath: path)
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    func openInitialSettingsIfNeeded() {
        guard !didCheckForInitialSetup, NSApp.isActive else { return }
        didCheckForInitialSetup = true
        if showPermissionOnboarding && accessSettings.shouldOpenAutomatically(for: fullDiskAccess) {
            openFullDiskAccessSettings()
        }
    }

    func openFullDiskAccessSettings() {
        let wasSettingsRunning = NSRunningApplication.runningApplications(withBundleIdentifier: SettingsHighlight.settingsID)
            .contains { !$0.isTerminated }
        settingsHighlight.hide()
        didOpenSettingsFromOnboarding = accessSettings.open { url in
            guard NSWorkspace.shared.open(url) else { return false }
            if accessSettings.requiresManualSelection && url.query == "Privacy_AllFiles" {
                settingsHighlight.show()
            }
            return true
        }
        guard didOpenSettingsFromOnboarding else {
            onboardingCheckNotice = "시스템 설정을 열 수 없습니다. ‘개인정보 보호 및 보안’에서 ‘전체 디스크 접근 권한’을 선택해 주세요."
            return
        }
        onboardingCheckNotice = nil
        arrangeWindowForSettings()
        // Older versions can drop the sub-pane anchor when System Settings starts.
        if !accessSettings.requiresManualSelection && !wasSettingsRunning {
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .milliseconds(550))
                guard let self, self.showPermissionOnboarding, !NSApp.isActive else { return }
                self.accessSettings.open(using: NSWorkspace.shared.open)
            }
        }
    }

    private func arrangeWindowForSettings() {
        guard guideWindow == nil, let window = NSApp.mainWindow,
              !window.styleMask.contains(.fullScreen), let visible = window.screen?.visibleFrame,
              visible.width >= 1500 else { return }
        // Keep the guide to one side without covering the system's permission controls.
        guideWindow = window
        originalFrame = window.frame
        var frame = window.frame
        frame.size.width = 680
        frame.origin.x = visible.maxX - frame.width - 16
        window.setFrame(frame, display: true, animate: true)
    }

    private func restoreGuideWindow() {
        if let guideWindow, let originalFrame, !guideWindow.styleMask.contains(.fullScreen) {
            guideWindow.setFrame(originalFrame, display: true)
        }
        guideWindow = nil
        originalFrame = nil
    }

    private func startPermissionPolling() {
        permissionPollTask?.cancel()
        permissionPollTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard let self, self.showPermissionOnboarding else { break }
                let status = DiskScanner.checkFullDiskAccess()
                if status == .granted {
                    self.fullDiskAccess = .granted
                    self.onboardingCheckNotice = nil
                    self.finishOnboardingAndScan()
                    break
                }
            }
        }
    }

    private func stopPermissionPolling() {
        settingsHighlight.hide()
        permissionPollTask?.cancel()
        permissionPollTask = nil
    }

    private func finishOnboardingAndScan() {
        stopPermissionPolling()
        restoreGuideWindow()
        showPermissionOnboarding = false
        refresh()
    }

    func revealCurrentAppInFinder() {
        NSWorkspace.shared.activateFileViewerSelecting([currentAppLocationURL])
    }

    func copyAppPath() {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        if pasteboard.setString(currentAppLocationURL.path, forType: .string) {
            showToast("앱 경로를 복사했습니다. 앱 선택 창에서 ⇧⌘G를 눌러 붙여넣으세요.", isError: false)
        } else {
            showToast("앱 경로를 복사할 수 없습니다.", isError: true)
        }
    }

    func verifyPermissionAndStartScan() {
        let status = DiskScanner.checkFullDiskAccess()
        fullDiskAccess = status
        if status == .granted {
            onboardingCheckNotice = nil
            finishOnboardingAndScan()
        } else {
            onboardingCheckNotice = isRunningFromAppBundle
                ? "전체 디스크 접근 권한을 확인하지 못했습니다. 이미 허용했다면 ‘지금 다시 시작’을 눌러 주세요."
                : "아직 권한이 감지되지 않았습니다. 터미널 앱(또는 빌드한 DiskLens.app)에 권한을 허용한 뒤 다시 실행해 주세요."
        }
    }

    func handleAppDidBecomeActive() {
        let status = DiskScanner.checkFullDiskAccess()
        let wasRestricted = fullDiskAccess != .granted
        fullDiskAccess = status
        if status == .granted {
            onboardingCheckNotice = nil
            if showPermissionOnboarding || (wasRestricted && !isBusy) {
                finishOnboardingAndScan()
            }
        }
        openInitialSettingsIfNeeded()
    }

    func skipPermissionOnboarding() {
        onboardingCheckNotice = nil
        stopPermissionPolling()
        restoreGuideWindow()
        showPermissionOnboarding = false
        if snapshot == nil && !isBusy {
            refresh()
        }
    }

    func presentPermissionGuide() {
        onboardingCheckNotice = nil
        showPermissionOnboarding = true
        startPermissionPolling()
    }

    func relaunchApp() {
        stopPermissionPolling()
        restoreGuideWindow()
        guard isRunningFromAppBundle else { return }
        let appPath = draggableAppBundleURL.path
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/bin/sh")
        proc.arguments = ["-c", "sleep 0.4; /usr/bin/open \"$1\"", "--", appPath]
        try? proc.run()
        NSApplication.shared.terminate(nil)
    }

    func trash(entry: DiskEntry) {
        guard !isCleaningBrew && !isTrashing else { return }
        isTrashing = true
        isScanning = false
        scanGeneration &+= 1
        let generation = scanGeneration
        let entryPath = entry.path
        let entryName = entry.name
        Task.detached(priority: .userInitiated) {
            do {
                _ = try DiskScanner.moveToTrash(path: entryPath)
                let snap = DiskScanner.scan()
                await MainActor.run {
                    guard self.scanGeneration == generation else {
                        self.isTrashing = false
                        return
                    }
                    self.snapshot = snap
                    self.referencesByGroupId.removeAll()
                    self.isTrashing = false
                    self.syncSelection()
                    self.showToast("휴지통 이동: \(entryName)", isError: false)
                }
            } catch {
                await MainActor.run {
                    self.isTrashing = false
                    self.showToast(error.localizedDescription, isError: true)
                }
            }
        }
    }

    func checkReferences(for group: MatchedGroup, force: Bool = false) {
        guard !group.isBrewGroup && !group.id.hasPrefix("system:") && group.id != "tool:homebrew-installed" else { return }
        if !force && referencesByGroupId[group.id] != nil { return }
        if checkingRefsGroupId == group.id { return }
        checkingRefsGroupId = group.id
        let generation = scanGeneration
        Task.detached(priority: .userInitiated) {
            let result = DiskScanner.checkReferences(for: group)
            await MainActor.run {
                guard self.scanGeneration == generation else {
                    if self.checkingRefsGroupId == group.id {
                        self.checkingRefsGroupId = nil
                    }
                    return
                }
                self.referencesByGroupId[group.id] = result
                if self.checkingRefsGroupId == group.id {
                    self.checkingRefsGroupId = nil
                }
            }
        }
    }

    func icon(for appPath: String?) -> NSImage {
        if let appPath, FileManager.default.fileExists(atPath: appPath) {
            return NSWorkspace.shared.icon(forFile: appPath)
        }
        return NSWorkspace.shared.icon(for: .folder)
    }

    func showToast(_ message: String, isError: Bool) {
        toastMessage = message
        toastIsError = isError
        Task {
            try? await Task.sleep(for: .seconds(3))
            if self.toastMessage == message {
                self.toastMessage = nil
            }
        }
    }
}

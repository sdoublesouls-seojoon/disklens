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

    private var scanGeneration: UInt64 = 0

    var isBusy: Bool {
        isScanning || isCleaningBrew || isTrashing
    }

    init() {
        refresh()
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
        guard !group.isBrewGroup else { return }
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

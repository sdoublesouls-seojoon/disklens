import Foundation

public enum FullDiskAccessStatus: String, Codable, Sendable, Equatable {
    case granted
    case denied
    case unknown
}

public enum SafetyLevel: String, Codable, Sendable, CaseIterable, Identifiable {
    case safe
    case review
    case keep

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .safe: "안전"
        case .review: "확인"
        case .keep: "유지"
        }
    }
}

public enum ImpactLevel: String, Codable, Sendable {
    case low
    case medium
    case high

    public var label: String {
        switch self {
        case .low: "영향 낮음"
        case .medium: "영향 보통"
        case .high: "영향 높음"
        }
    }
}

public struct ImpactDetail: Codable, Sendable, Hashable {
    public let level: ImpactLevel
    public let whatIsIt: String
    public let ifDeleted: String
    public let usageHint: String?

    public init(level: ImpactLevel, whatIsIt: String, ifDeleted: String, usageHint: String? = nil) {
        self.level = level
        self.whatIsIt = whatIsIt
        self.ifDeleted = ifDeleted
        self.usageHint = usageHint
    }
}

public struct UsageReference: Codable, Sendable, Identifiable, Hashable {
    public let id: String
    public let source: String
    public let category: String
    public let detail: String
    public let path: String

    public init(source: String, category: String, detail: String, path: String) {
        self.id = "\(category):\(path)"
        self.source = source
        self.category = category
        self.detail = detail
        self.path = path
    }
}

public struct ReferenceCheckResult: Codable, Sendable, Hashable {
    public let references: [UsageReference]
    public let missingTools: [String]

    public init(references: [UsageReference], missingTools: [String] = []) {
        self.references = references
        self.missingTools = missingTools
    }
}

public enum EntryKind: String, Codable, Sendable {
    case app
    case cache
    case data
    case hidden
    case brew
    case system
}

public struct DiskEntry: Codable, Sendable, Identifiable, Hashable {
    public let id: String
    public let name: String
    public let path: String
    public let bytes: Int64
    public let kind: EntryKind
    public let safety: SafetyLevel
    public let lastModified: Date?
    public let matchedAppName: String?
    public let matchTag: String?
    public let isPartial: Bool

    public init(
        id: String? = nil,
        name: String,
        path: String,
        bytes: Int64,
        kind: EntryKind,
        safety: SafetyLevel,
        lastModified: Date? = nil,
        matchedAppName: String? = nil,
        matchTag: String? = nil,
        isPartial: Bool = false
    ) {
        self.id = id ?? path
        self.name = name
        self.path = path
        self.bytes = max(0, bytes)
        self.kind = kind
        self.safety = safety
        self.lastModified = lastModified
        self.matchedAppName = matchedAppName
        self.matchTag = matchTag
        self.isPartial = isPartial
    }
}

public struct AppInfo: Codable, Sendable, Identifiable, Hashable {
    public let id: String
    public let name: String
    public let path: String
    public let bundleId: String?
    public let bytes: Int64
    public let lastUsedDate: Date?
    public let useCount: Int?

    public init(
        name: String,
        path: String,
        bundleId: String?,
        bytes: Int64,
        lastUsedDate: Date? = nil,
        useCount: Int? = nil
    ) {
        self.id = bundleId ?? path
        self.name = name
        self.path = path
        self.bundleId = bundleId
        self.bytes = max(0, bytes)
        self.lastUsedDate = lastUsedDate
        self.useCount = useCount
    }
}

public struct BrewItem: Codable, Sendable, Identifiable, Hashable {
    public let id: String
    public let name: String
    public let path: String
    public let bytes: Int64

    public init(name: String, path: String, bytes: Int64) {
        self.id = path
        self.name = name
        self.path = path
        self.bytes = max(0, bytes)
    }
}

public struct BrewCleanSummary: Codable, Sendable, Equatable {
    public let changed: Bool
    public let fixture: Bool?
    public let removedCount: Int
    public let reclaimedBytes: Int64
    public let warning: String?

    public init(
        changed: Bool,
        fixture: Bool? = nil,
        removedCount: Int,
        reclaimedBytes: Int64,
        warning: String? = nil
    ) {
        self.changed = changed
        self.fixture = fixture
        self.removedCount = removedCount
        self.reclaimedBytes = reclaimedBytes
        self.warning = warning
    }
}

public struct MatchedGroup: Codable, Sendable, Identifiable, Hashable {
    public let id: String
    public let name: String
    public let safety: SafetyLevel
    public let appPath: String?
    public let bundleId: String?
    public let lastUsedDate: Date?
    public let useCount: Int?
    public let totalBytes: Int64
    public let entries: [DiskEntry]
    public let isBrewGroup: Bool

    public init(
        id: String,
        name: String,
        safety: SafetyLevel,
        appPath: String? = nil,
        bundleId: String? = nil,
        lastUsedDate: Date? = nil,
        useCount: Int? = nil,
        entries: [DiskEntry],
        isBrewGroup: Bool = false
    ) {
        self.id = id
        self.name = name
        self.safety = safety
        self.appPath = appPath
        self.bundleId = bundleId
        self.lastUsedDate = lastUsedDate
        self.useCount = useCount
        self.entries = entries.sorted { $0.bytes > $1.bytes }
        self.totalBytes = entries.reduce(0) { $0 + $1.bytes }
        self.isBrewGroup = isBrewGroup
    }
}

public struct ScanSnapshot: Codable, Sendable {
    public let scannedAt: Date
    public let volumeTotalBytes: Int64
    public let volumeFreeBytes: Int64
    public let brewItems: [BrewItem]
    public let apps: [AppInfo]
    public let groups: [MatchedGroup]
    public let unmappedEntries: [DiskEntry]
    public let permissionWarning: Bool
    public let fullDiskAccess: FullDiskAccessStatus
    public let brewWarning: String?

    public var systemDataTotalBytes: Int64 {
        groups.reduce(0) { $0 + $1.totalBytes }
    }

    public var homeHiddenBytes: Int64 {
        groups
            .flatMap(\.entries)
            .filter { Self.isHomeDotEntry($0) }
            .reduce(0) { $0 + $1.bytes }
    }

    public var macosSystemDataBytes: Int64 {
        max(0, systemDataTotalBytes - homeHiddenBytes)
    }

    private static func isHomeDotEntry(_ entry: DiskEntry) -> Bool {
        if entry.kind == .hidden { return true }
        let lower = entry.path.lowercased()
        if lower.contains("/library/")
            || lower.hasPrefix("/library/")
            || lower.hasPrefix("/private/")
            || lower.hasPrefix("/system/")
            || lower.hasPrefix("/opt/")
            || lower.hasPrefix("/usr/")
            || lower.hasPrefix("/cores")
            || lower.hasPrefix("/users/shared/")
            || entry.kind == .brew
            || entry.kind == .system {
            return false
        }
        return lower.contains("/.")
    }

    public var safeReclaimableBytes: Int64 {
        groups
            .filter { $0.safety == .safe }
            .reduce(0) { $0 + $1.totalBytes }
    }

    public var reviewBytes: Int64 {
        groups
            .filter { $0.safety == .review }
            .reduce(0) { $0 + $1.totalBytes }
    }

    public var brewTotalBytes: Int64 {
        brewItems.reduce(0) { $0 + $1.bytes }
    }

    public init(
        scannedAt: Date = Date(),
        volumeTotalBytes: Int64,
        volumeFreeBytes: Int64,
        brewItems: [BrewItem],
        apps: [AppInfo],
        groups: [MatchedGroup],
        unmappedEntries: [DiskEntry] = [],
        permissionWarning: Bool = false,
        fullDiskAccess: FullDiskAccessStatus = .unknown,
        brewWarning: String? = nil
    ) {
        self.scannedAt = scannedAt
        self.volumeTotalBytes = volumeTotalBytes
        self.volumeFreeBytes = volumeFreeBytes
        self.brewItems = brewItems
        self.apps = apps
        self.groups = groups.sorted { $0.totalBytes > $1.totalBytes }
        self.unmappedEntries = unmappedEntries
        self.permissionWarning = permissionWarning
        self.fullDiskAccess = fullDiskAccess
        self.brewWarning = brewWarning
    }
}

public enum ByteFormatter {
    public static func string(from bytes: Int64) -> String {
        let kb = 1000.0
        let mb = kb * 1000.0
        let gb = mb * 1000.0
        let tb = gb * 1000.0
        let d = Double(max(0, bytes))
        if d >= tb { return String(format: "%.2f TB", d / tb) }
        if d >= gb { return String(format: "%.2f GB", d / gb) }
        if d >= mb { return String(format: "%.1f MB", d / mb) }
        if d >= kb { return String(format: "%.0f KB", d / kb) }
        return "\(max(0, bytes)) B"
    }

    public static func relativeDate(_ date: Date?) -> String {
        guard let date else { return "기록 없음" }
        let cal = Calendar.current
        if cal.isDateInToday(date) { return "오늘" }
        if cal.isDateInYesterday(date) { return "어제" }
        let days = max(0, cal.dateComponents([.day], from: date, to: Date()).day ?? 0)
        if days < 30 { return "\(days)일 전" }
        if days < 365 { return "\(days / 30)개월 전" }
        return "\(days / 365)년 전"
    }
}

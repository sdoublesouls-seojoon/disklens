import Foundation

public enum DiskLensError: Error, LocalizedError, Sendable {
    case protectedPath(String)
    case notFound(String)
    case commandFailed(String)
    case invalidArgument(String)

    public var code: String {
        switch self {
        case .protectedPath: "protected_path"
        case .notFound: "not_found"
        case .commandFailed: "command_failed"
        case .invalidArgument: "invalid_argument"
        }
    }

    public var errorDescription: String? {
        switch self {
        case .protectedPath(let p): "보호 경로는 이동할 수 없습니다: \(p)"
        case .notFound(let p): "경로를 찾을 수 없습니다: \(p)"
        case .commandFailed(let m): m
        case .invalidArgument(let m): m
        }
    }
}

public struct SystemScanRoots: Sendable {
    public let systemLibrary: String
    public let systemVar: String
    public let sharedUsers: String
    public let systemAssetsPaths: [String]
    public let packagePrefixes: [String]

    public static let macOSDefault = SystemScanRoots(
        systemLibrary: "/Library",
        systemVar: "/private/var",
        sharedUsers: "/Users/Shared",
        systemAssetsPaths: [
            "/System/Library/AssetsV2",
            "/System/Library/PreinstalledAssetsV2",
            "/System/Library/Assets",
            "/System/Library/Caches",
            "/System/Library/Speech",
            "/cores",
        ],
        packagePrefixes: [
            "/opt",
            "/usr/local",
        ]
    )

    public init(
        systemLibrary: String = "/Library",
        systemVar: String = "/private/var",
        sharedUsers: String = "/Users/Shared",
        systemAssetsPaths: [String] = [],
        packagePrefixes: [String] = []
    ) {
        self.systemLibrary = systemLibrary
        self.systemVar = systemVar
        self.sharedUsers = sharedUsers
        self.systemAssetsPaths = systemAssetsPaths
        self.packagePrefixes = packagePrefixes
    }
}

public enum DiskScanner {
    public static let minimumEntryBytes: Int64 = 10_000_000 // 10 MB (SI, Finder 기준 통일)

    private static let executableSearchDirs = [
        "/opt/homebrew/bin",
        "/usr/local/bin",
        "/usr/bin",
        "/bin",
    ]

    private static let writeOperationLock = NSLock()

    private static func withExclusiveWriteLock<T>(_ body: () throws -> T) throws -> T {
        guard writeOperationLock.try() else {
            throw DiskLensError.commandFailed("다른 정리 작업이 이미 진행 중입니다. 잠시 후 다시 시도하세요.")
        }
        defer { writeOperationLock.unlock() }
        return try body()
    }

    private static let brewEnvironment: [String: String] = [
        "HOMEBREW_NO_AUTOREMOVE": "1",
        "HOMEBREW_NO_AUTO_UPDATE": "1",
        "HOMEBREW_NO_ENV_HINTS": "1",
    ]

    private static let commonWorkspaceDirNames = [
        "Developer",
        "Projects",
        "Code",
        "workspace",
        "repos",
    ]

    private static func existingWorkspaceRoots(homeDirectory: String) -> [String] {
        let fm = FileManager.default
        return commonWorkspaceDirNames
            .map { "\(homeDirectory)/\($0)" }
            .filter { fm.fileExists(atPath: $0) }
    }

    public static func resolveExecutable(_ name: String) -> String? {
        let fm = FileManager.default
        if name.hasPrefix("/") {
            return fm.isExecutableFile(atPath: name) ? name : nil
        }
        var searchDirs = executableSearchDirs
        if let envPath = ProcessInfo.processInfo.environment["PATH"] {
            for dir in envPath.split(separator: ":").map(String.init) where !searchDirs.contains(dir) {
                searchDirs.append(dir)
            }
        }
        for dir in searchDirs {
            let candidate = (dir as NSString).appendingPathComponent(name)
            if fm.isExecutableFile(atPath: candidate) {
                return candidate
            }
        }
        return nil
    }

    public static func checkFullDiskAccess(
        homeDirectory: String = NSHomeDirectory(),
        probePaths: [String]? = nil
    ) -> FullDiskAccessStatus {
        let normalizedHome = (homeDirectory as NSString).standardizingPath
        let realHome = (NSHomeDirectory() as NSString).standardizingPath

        let candidates: [String]
        if let probePaths {
            candidates = probePaths
        } else {
            var defaults = [
                "\(normalizedHome)/Library/Safari",
                "\(normalizedHome)/Library/Mail",
                "\(normalizedHome)/Library/Messages",
                "\(normalizedHome)/Library/Cookies",
            ]
            if normalizedHome == realHome {
                defaults.append("/Library/Application Support/com.apple.TCC")
            }
            candidates = defaults
        }

        var sawReadableProbe = false
        for path in candidates {
            // FileManager can report a missing path when an ancestor denies access.
            if let directory = opendir(path) {
                closedir(directory)
                sawReadableProbe = true
            } else if errno == EACCES || errno == EPERM {
                return .denied
            }
        }
        return sawReadableProbe ? .granted : .unknown
    }

    private struct ScanTask: Sendable {
        let url: URL
        let name: String
        let kind: EntryKind
        let fallbackTag: String?
        let checkAppsSubfolder: Bool
        let isUserOwned: Bool
        let subtractPrefixBrewBytes: Bool
    }

    public static func scan(
        homeDirectory: String = NSHomeDirectory(),
        includeApplications: Bool = true,
        includeBrew: Bool = true,
        includeSystemRoots: Bool? = nil,
        systemRoots: SystemScanRoots = .macOSDefault,
        brewExecutablePath: String? = nil
    ) -> ScanSnapshot {
        let fm = FileManager.default
        let normalizedHome = (homeDirectory as NSString).standardizingPath
        let realHome = (NSHomeDirectory() as NSString).standardizingPath
        let shouldScanSystem = includeSystemRoots ?? (normalizedHome == realHome)

        let volumeInfo = volumeCapacity(for: "/")

        // Run brew dry-run concurrently with app & directory discovery so subprocess latency overlaps
        let brewGroup = DispatchGroup()
        let brewBox = LockedValue<(items: [BrewItem], warning: String?)>(([], nil))
        if includeBrew {
            brewGroup.enter()
            DispatchQueue.global(qos: .userInitiated).async {
                defer { brewGroup.leave() }
                do {
                    let items = try brewPreviewThrowing(brewPath: brewExecutablePath)
                    brewBox.set((items, nil))
                } catch {
                    brewBox.set(([], error.localizedDescription))
                }
            }
        }

        let apps = includeApplications ? scanApps(homeDirectory: normalizedHome) : []

        var permissionWarning = false
        var scanTasks: [ScanTask] = []

        func listDirectory(_ url: URL, skipHidden: Bool, isUserOwned: Bool) -> [URL]? {
            guard fm.fileExists(atPath: url.path) else { return nil }
            let opts: FileManager.DirectoryEnumerationOptions = skipHidden ? [.skipsHiddenFiles] : []
            do {
                return try fm.contentsOfDirectory(
                    at: url,
                    includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey],
                    options: opts
                )
            } catch {
                if isUserOwned && isPermissionError(error) {
                    permissionWarning = true
                }
                return nil
            }
        }

        func isSymlink(_ url: URL) -> Bool {
            (try? url.resourceValues(forKeys: [.isSymbolicLinkKey]))?.isSymbolicLink == true
        }

        // 1. ~/Library/* — Full dynamic scan of User Library
        let userLibraryURL = URL(fileURLWithPath: "\(normalizedHome)/Library")
        if let libChildren = listDirectory(userLibraryURL, skipHidden: true, isUserOwned: true) {
            for libItem in libChildren where !isSymlink(libItem) {
                let dirName = libItem.lastPathComponent
                let lowerDir = dirName.lowercased()

                switch lowerDir {
                case "caches":
                    if let items = listDirectory(libItem, skipHidden: true, isUserOwned: true) {
                        for url in items where !isSymlink(url) {
                            // Homebrew는 brewItems로 별도 집계하므로 중복 제외
                            if url.lastPathComponent == "Homebrew" { continue }
                            scanTasks.append(ScanTask(
                                url: url,
                                name: url.lastPathComponent,
                                kind: .cache,
                                fallbackTag: "캐시",
                                checkAppsSubfolder: false,
                                isUserOwned: true,
                                subtractPrefixBrewBytes: false
                            ))
                        }
                    }

                case "application support":
                    if let items = listDirectory(libItem, skipHidden: true, isUserOwned: true) {
                        for url in items where !isSymlink(url) {
                            scanTasks.append(ScanTask(
                                url: url,
                                name: url.lastPathComponent,
                                kind: .data,
                                fallbackTag: "앱 데이터",
                                checkAppsSubfolder: false,
                                isUserOwned: true,
                                subtractPrefixBrewBytes: false
                            ))
                        }
                    }

                case "containers":
                    if let items = listDirectory(libItem, skipHidden: true, isUserOwned: true) {
                        for url in items where !isSymlink(url) {
                            scanTasks.append(ScanTask(
                                url: url,
                                name: url.lastPathComponent,
                                kind: .data,
                                fallbackTag: "앱 컨테이너",
                                checkAppsSubfolder: false,
                                isUserOwned: true,
                                subtractPrefixBrewBytes: false
                            ))
                        }
                    }

                case "group containers":
                    if let items = listDirectory(libItem, skipHidden: true, isUserOwned: true) {
                        for url in items where !isSymlink(url) {
                            scanTasks.append(ScanTask(
                                url: url,
                                name: url.lastPathComponent,
                                kind: .data,
                                fallbackTag: "그룹 컨테이너",
                                checkAppsSubfolder: false,
                                isUserOwned: true,
                                subtractPrefixBrewBytes: false
                            ))
                        }
                    }

                case "developer":
                    if let devItems = listDirectory(libItem, skipHidden: true, isUserOwned: true) {
                        for devChild in devItems where !isSymlink(devChild) {
                            let devLower = devChild.lastPathComponent.lowercased()
                            if devLower == "xcode", let xcodeItems = listDirectory(devChild, skipHidden: true, isUserOwned: true) {
                                for xChild in xcodeItems where !isSymlink(xChild) {
                                    let xName = xChild.lastPathComponent
                                    let xLower = xName.lowercased()
                                    if xLower == "deriveddata" {
                                        scanTasks.append(ScanTask(url: xChild, name: "Xcode DerivedData", kind: .cache, fallbackTag: "빌드 캐시", checkAppsSubfolder: false, isUserOwned: true, subtractPrefixBrewBytes: false))
                                    } else if xLower == "documentationcache" {
                                        scanTasks.append(ScanTask(url: xChild, name: "Xcode 문서 캐시", kind: .cache, fallbackTag: "문서 캐시", checkAppsSubfolder: false, isUserOwned: true, subtractPrefixBrewBytes: false))
                                    } else if xLower == "archives" {
                                        scanTasks.append(ScanTask(url: xChild, name: "Xcode Archives", kind: .data, fallbackTag: "배포 아카이브", checkAppsSubfolder: false, isUserOwned: true, subtractPrefixBrewBytes: false))
                                    } else if xLower == "userdata" {
                                        scanTasks.append(ScanTask(url: xChild, name: "Xcode 사용자 설정", kind: .data, fallbackTag: "Xcode 설정", checkAppsSubfolder: false, isUserOwned: true, subtractPrefixBrewBytes: false))
                                    } else if xLower.contains("devicesupport") {
                                        scanTasks.append(ScanTask(url: xChild, name: "Xcode \(xName)", kind: .data, fallbackTag: "기기 디버그 심볼", checkAppsSubfolder: false, isUserOwned: true, subtractPrefixBrewBytes: false))
                                    } else {
                                        scanTasks.append(ScanTask(url: xChild, name: "Xcode \(xName)", kind: .data, fallbackTag: "Xcode 데이터", checkAppsSubfolder: false, isUserOwned: true, subtractPrefixBrewBytes: false))
                                    }
                                }
                            } else if devLower == "coresimulator", let simItems = listDirectory(devChild, skipHidden: true, isUserOwned: true) {
                                for sChild in simItems where !isSymlink(sChild) {
                                    let sName = sChild.lastPathComponent
                                    let sLower = sName.lowercased()
                                    if sLower == "caches" {
                                        scanTasks.append(ScanTask(url: sChild, name: "CoreSimulator 캐시", kind: .cache, fallbackTag: "시뮬레이터 캐시", checkAppsSubfolder: false, isUserOwned: true, subtractPrefixBrewBytes: false))
                                    } else if sLower == "devices" {
                                        scanTasks.append(ScanTask(url: sChild, name: "iOS·watchOS 시뮬레이터 기기", kind: .data, fallbackTag: "시뮬레이터 기기", checkAppsSubfolder: false, isUserOwned: true, subtractPrefixBrewBytes: false))
                                    } else {
                                        scanTasks.append(ScanTask(url: sChild, name: "CoreSimulator \(sName)", kind: .data, fallbackTag: "시뮬레이터", checkAppsSubfolder: false, isUserOwned: true, subtractPrefixBrewBytes: false))
                                    }
                                }
                            } else {
                                scanTasks.append(ScanTask(
                                    url: devChild,
                                    name: devChild.lastPathComponent,
                                    kind: .data,
                                    fallbackTag: "개발 도구",
                                    checkAppsSubfolder: false,
                                    isUserOwned: true,
                                    subtractPrefixBrewBytes: false
                                ))
                            }
                        }
                    }

                case "logs":
                    if let items = listDirectory(libItem, skipHidden: true, isUserOwned: true) {
                        for url in items where !isSymlink(url) {
                            scanTasks.append(ScanTask(
                                url: url,
                                name: url.lastPathComponent,
                                kind: .cache,
                                fallbackTag: "로그",
                                checkAppsSubfolder: false,
                                isUserOwned: true,
                                subtractPrefixBrewBytes: false
                            ))
                        }
                    }

                case "saved application state":
                    if let items = listDirectory(libItem, skipHidden: true, isUserOwned: true) {
                        for url in items where !isSymlink(url) {
                            scanTasks.append(ScanTask(
                                url: url,
                                name: url.lastPathComponent,
                                kind: .cache,
                                fallbackTag: "창 복원 상태",
                                checkAppsSubfolder: false,
                                isUserOwned: true,
                                subtractPrefixBrewBytes: false
                            ))
                        }
                    }

                case "httpstorages", "webkit":
                    if let items = listDirectory(libItem, skipHidden: true, isUserOwned: true) {
                        let tag = lowerDir == "webkit" ? "웹 데이터" : "HTTP 저장소"
                        for url in items where !isSymlink(url) {
                            scanTasks.append(ScanTask(
                                url: url,
                                name: url.lastPathComponent,
                                kind: .data,
                                fallbackTag: tag,
                                checkAppsSubfolder: false,
                                isUserOwned: true,
                                subtractPrefixBrewBytes: false
                            ))
                        }
                    }

                case "cloudstorage":
                    if let items = listDirectory(libItem, skipHidden: true, isUserOwned: true) {
                        for url in items where !isSymlink(url) {
                            scanTasks.append(ScanTask(
                                url: url,
                                name: url.lastPathComponent,
                                kind: .data,
                                fallbackTag: "클라우드 동기화",
                                checkAppsSubfolder: false,
                                isUserOwned: true,
                                subtractPrefixBrewBytes: false
                            ))
                        }
                    }

                case "android":
                    scanTasks.append(ScanTask(
                        url: libItem,
                        name: "Android SDK",
                        kind: .data,
                        fallbackTag: nil,
                        checkAppsSubfolder: false,
                        isUserOwned: true,
                        subtractPrefixBrewBytes: false
                    ))

                default:
                    scanTasks.append(ScanTask(
                        url: libItem,
                        name: dirName,
                        kind: .data,
                        fallbackTag: "라이브러리",
                        checkAppsSubfolder: false,
                        isUserOwned: true,
                        subtractPrefixBrewBytes: false
                    ))
                }
            }
        }

        // 2. ~/.* — Full dynamic scan of Home hidden folders & files
        let homeURL = URL(fileURLWithPath: normalizedHome)
        let ignoredHomeDotItems: Set<String> = [".trash", ".ds_store", ".cfusertextencoding", ".localized"]
        if let homeChildren = listDirectory(homeURL, skipHidden: false, isUserOwned: true) {
            for homeItem in homeChildren {
                let itemName = homeItem.lastPathComponent
                guard itemName.hasPrefix(".") else { continue }
                let lowerItem = itemName.lowercased()
                if ignoredHomeDotItems.contains(lowerItem) { continue }
                if isSymlink(homeItem) { continue }

                if lowerItem == ".android" {
                    if let subs = listDirectory(homeItem, skipHidden: false, isUserOwned: true) {
                        for sub in subs where !isSymlink(sub) {
                            let subName = sub.lastPathComponent
                            let subLower = subName.lowercased()
                            if subLower == ".ds_store" { continue }
                            if DiskMatcher.isProtected(path: sub.path, homeDirectory: normalizedHome) { continue }
                            if subLower == "avd" {
                                scanTasks.append(ScanTask(url: sub, name: "Android 가상 기기(AVD)", kind: .data, fallbackTag: "AVD 이미지", checkAppsSubfolder: false, isUserOwned: true, subtractPrefixBrewBytes: false))
                            } else if subLower == "cache" {
                                scanTasks.append(ScanTask(url: sub, name: "Android 빌드·도구 캐시", kind: .cache, fallbackTag: "도구 캐시", checkAppsSubfolder: false, isUserOwned: true, subtractPrefixBrewBytes: false))
                            } else if subLower == "build-cache" {
                                scanTasks.append(ScanTask(url: sub, name: "Android build-cache", kind: .cache, fallbackTag: "도구 캐시", checkAppsSubfolder: false, isUserOwned: true, subtractPrefixBrewBytes: false))
                            } else {
                                scanTasks.append(ScanTask(url: sub, name: ".android/\(subName)", kind: .data, fallbackTag: "Android 데이터", checkAppsSubfolder: false, isUserOwned: true, subtractPrefixBrewBytes: false))
                            }
                        }
                    }
                } else if lowerItem == ".gradle" {
                    if let subs = listDirectory(homeItem, skipHidden: false, isUserOwned: true) {
                        for sub in subs where !isSymlink(sub) {
                            let subName = sub.lastPathComponent
                            let subLower = subName.lowercased()
                            if subLower == ".ds_store" { continue }
                            if DiskMatcher.isProtected(path: sub.path, homeDirectory: normalizedHome) { continue }
                            if subLower == "caches" {
                                scanTasks.append(ScanTask(url: sub, name: "Gradle 캐시", kind: .cache, fallbackTag: "빌드 캐시", checkAppsSubfolder: false, isUserOwned: true, subtractPrefixBrewBytes: false))
                            } else if subLower == "wrapper" {
                                let dists = sub.appendingPathComponent("dists")
                                if fm.fileExists(atPath: dists.path) {
                                    scanTasks.append(ScanTask(url: dists, name: "Gradle Wrapper 배포판", kind: .cache, fallbackTag: "빌드 캐시", checkAppsSubfolder: false, isUserOwned: true, subtractPrefixBrewBytes: false))
                                } else {
                                    scanTasks.append(ScanTask(url: sub, name: "Gradle Wrapper", kind: .cache, fallbackTag: "빌드 캐시", checkAppsSubfolder: false, isUserOwned: true, subtractPrefixBrewBytes: false))
                                }
                            } else if subLower == "daemon" {
                                scanTasks.append(ScanTask(url: sub, name: "Gradle 데몬", kind: .data, fallbackTag: "데몬 상태·로그", checkAppsSubfolder: false, isUserOwned: true, subtractPrefixBrewBytes: false))
                            } else if subLower == "jdks" {
                                scanTasks.append(ScanTask(url: sub, name: "Gradle JDK 툴체인", kind: .data, fallbackTag: "JDK 런타임", checkAppsSubfolder: false, isUserOwned: true, subtractPrefixBrewBytes: false))
                            } else {
                                scanTasks.append(ScanTask(url: sub, name: ".gradle/\(subName)", kind: .data, fallbackTag: "Gradle 데이터", checkAppsSubfolder: false, isUserOwned: true, subtractPrefixBrewBytes: false))
                            }
                        }
                    }
                } else {
                    scanTasks.append(ScanTask(
                        url: homeItem,
                        name: itemName,
                        kind: .hidden,
                        fallbackTag: "숨김 폴더",
                        checkAppsSubfolder: true,
                        isUserOwned: true,
                        subtractPrefixBrewBytes: false
                    ))
                }
            }
        }

        // 3. System-wide Data volume roots (/Library, /private/var, /Users/Shared, /System/Library/AssetsV2, /opt, /usr/local)
        if shouldScanSystem {
            let sysLibURL = URL(fileURLWithPath: systemRoots.systemLibrary)
            if let sysLibItems = listDirectory(sysLibURL, skipHidden: true, isUserOwned: false) {
                for item in sysLibItems where !isSymlink(item) {
                    scanTasks.append(ScanTask(
                        url: item,
                        name: "/Library/\(item.lastPathComponent)",
                        kind: .system,
                        fallbackTag: "공용 라이브러리",
                        checkAppsSubfolder: false,
                        isUserOwned: false,
                        subtractPrefixBrewBytes: false
                    ))
                }
            }

            let sysVarURL = URL(fileURLWithPath: systemRoots.systemVar)
            if let sysVarItems = listDirectory(sysVarURL, skipHidden: true, isUserOwned: false) {
                for item in sysVarItems where !isSymlink(item) {
                    scanTasks.append(ScanTask(
                        url: item,
                        name: "/private/var/\(item.lastPathComponent)",
                        kind: .system,
                        fallbackTag: "시스템 런타임·캐시",
                        checkAppsSubfolder: false,
                        isUserOwned: false,
                        subtractPrefixBrewBytes: false
                    ))
                }
            }

            let sharedURL = URL(fileURLWithPath: systemRoots.sharedUsers)
            if let sharedItems = listDirectory(sharedURL, skipHidden: true, isUserOwned: false) {
                for item in sharedItems where !isSymlink(item) {
                    let isProt = DiskMatcher.isKeepProtectedContent(path: item.path, homeDirectory: normalizedHome)
                    scanTasks.append(ScanTask(
                        url: item,
                        name: "/Users/Shared/\(item.lastPathComponent)",
                        kind: isProt ? .system : .data,
                        fallbackTag: "공용 사용자 데이터",
                        checkAppsSubfolder: false,
                        isUserOwned: false,
                        subtractPrefixBrewBytes: false
                    ))
                }
            }

            for assetPath in systemRoots.systemAssetsPaths {
                let assetURL = URL(fileURLWithPath: assetPath)
                guard fm.fileExists(atPath: assetURL.path), !isSymlink(assetURL) else { continue }
                scanTasks.append(ScanTask(
                    url: assetURL,
                    name: assetPath,
                    kind: .system,
                    fallbackTag: "macOS 시스템 자산",
                    checkAppsSubfolder: false,
                    isUserOwned: false,
                    subtractPrefixBrewBytes: false
                ))
            }

            for pkgPrefix in systemRoots.packagePrefixes {
                let prefixURL = URL(fileURLWithPath: pkgPrefix)
                if let pkgItems = listDirectory(prefixURL, skipHidden: true, isUserOwned: false) {
                    for item in pkgItems where !isSymlink(item) {
                        scanTasks.append(ScanTask(
                            url: item,
                            name: item.path,
                            kind: .system,
                            fallbackTag: "패키지·개발 도구",
                            checkAppsSubfolder: false,
                            isUserOwned: false,
                            subtractPrefixBrewBytes: true
                        ))
                    }
                }
            }
        }

        // 병렬로 디렉토리 용량 계산 수행
        struct RawTaskSize: Sendable {
            let task: ScanTask
            let bytes: Int64
            let hadPermissionError: Bool
        }

        let rawOutcomes = parallelMap(scanTasks) { task -> RawTaskSize in
            let sizeInfo = directorySize(at: task.url)
            return RawTaskSize(task: task, bytes: sizeInfo.bytes, hadPermissionError: sizeInfo.hadPermissionError)
        }

        brewGroup.wait()
        let (brewItems, brewWarning) = brewBox.get()

        if rawOutcomes.contains(where: { $0.task.isUserOwned && $0.hadPermissionError }) {
            permissionWarning = true
        }

        var entries: [DiskEntry] = []
        for outcome in rawOutcomes {
            let task = outcome.task
            var effectiveBytes = outcome.bytes
            if task.subtractPrefixBrewBytes && !brewItems.isEmpty {
                let prefix = (task.url.path as NSString).standardizingPath + "/"
                let duplicateBrewBytes = brewItems
                    .filter { (($0.path as NSString).standardizingPath).hasPrefix(prefix) }
                    .reduce(Int64(0)) { $0 + $1.bytes }
                effectiveBytes = max(0, effectiveBytes - duplicateBrewBytes)
            }
            guard effectiveBytes >= minimumEntryBytes else { continue }

            var appsSub: [String] = []
            if task.checkAppsSubfolder {
                let appsDir = task.url.appendingPathComponent("apps")
                if let list = try? FileManager.default.contentsOfDirectory(atPath: appsDir.path) {
                    appsSub = list
                }
            }

            let match = task.kind == .system
                ? nil
                : DiskMatcher.matchApp(
                    forFolderName: task.url.lastPathComponent,
                    folderPath: task.url.path,
                    apps: apps,
                    appsSubfolderNames: appsSub
                )
            let safety = DiskMatcher.classifySafety(
                name: task.url.lastPathComponent,
                kind: task.kind,
                matchedApp: match?.app,
                isPartial: outcome.hadPermissionError,
                path: task.url.path,
                homeDirectory: normalizedHome
            )
            let entry = DiskEntry(
                name: task.name,
                path: task.url.path,
                bytes: effectiveBytes,
                kind: task.kind,
                safety: safety,
                lastModified: modifiedDate(for: task.url),
                matchedAppName: match?.app.name,
                matchTag: match?.tag ?? task.fallbackTag,
                isPartial: outcome.hadPermissionError
            )
            entries.append(entry)
        }

        let groups = DiskMatcher.buildGroups(entries: entries, brewItems: brewItems, apps: apps)
        let unmapped = entries.filter { $0.matchedAppName == nil }

        let fdaStatus = checkFullDiskAccess(homeDirectory: normalizedHome)
        if fdaStatus == .denied {
            permissionWarning = true
        }

        return ScanSnapshot(
            volumeTotalBytes: volumeInfo.total,
            volumeFreeBytes: volumeInfo.free,
            brewItems: brewItems,
            apps: apps,
            groups: groups,
            unmappedEntries: unmapped,
            permissionWarning: permissionWarning,
            fullDiskAccess: fdaStatus,
            brewWarning: brewWarning
        )
    }

    public static func scanApps(homeDirectory: String = NSHomeDirectory()) -> [AppInfo] {
        let fm = FileManager.default
        let roots = ["/Applications", "\(homeDirectory)/Applications"]
        var appURLs: [URL] = []

        for root in roots {
            let rootURL = URL(fileURLWithPath: root)
            guard let items = try? fm.contentsOfDirectory(at: rootURL, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]) else {
                continue
            }
            for url in items where url.pathExtension == "app" {
                appURLs.append(url)
            }
        }

        let results = parallelMap(appURLs) { url -> AppInfo in
            let name = url.deletingPathExtension().lastPathComponent
            let bundleId = Bundle(url: url)?.bundleIdentifier
            let bytes = directorySize(at: url).bytes
            let meta = readSpotlightMeta(for: url.path)
            return AppInfo(
                name: name,
                path: url.path,
                bundleId: bundleId,
                bytes: bytes,
                lastUsedDate: meta.lastUsed,
                useCount: meta.useCount
            )
        }
        return results.sorted { $0.bytes > $1.bytes }
    }

    public static func brewPreview() -> [BrewItem] {
        (try? brewPreviewThrowing()) ?? []
    }

    public static func brewPreviewThrowing(brewPath overridePath: String? = nil) throws -> [BrewItem] {
        let resolved = overridePath != nil ? resolveExecutable(overridePath!) : resolveExecutable("brew")
        guard let brewPath = resolved else { return [] }
        let output = runProcess(
            executable: brewPath,
            arguments: ["cleanup", "--prune=all", "-n"],
            environment: brewEnvironment
        )
        if output.exitCode != 0 {
            let detail = output.stderr.trimmingCharacters(in: .whitespacesAndNewlines)
            let message = detail.isEmpty
                ? "brew cleanup 미리보기 실패 (코드 \(output.exitCode))"
                : detail
            throw DiskLensError.commandFailed(message)
        }
        return parseBrewCleanupOutput(output.stdout)
    }

    public static func parseBrewCleanupOutput(_ text: String) -> [BrewItem] {
        parseBrewLines(text, dryRun: true)
    }

    private static func parseBrewLines(_ text: String, dryRun: Bool) -> [BrewItem] {
        var items: [BrewItem] = []
        let removeVerb = dryRun ? "Would remove" : "Removing"
        let pruneVerb = dryRun ? "Would prune" : "Pruning"

        let sizedPattern = #"^\#(removeVerb):\s+(.+)\s+\((?:[\d,]+\s+files?,\s*)?([\d,]+(?:\.\d+)?)\s*(B|KB|MB|GB|TB)\)$"#
        let emptyParensPattern = #"^\#(removeVerb):\s+(.+?)\s+\(\s*\)$"#
        let qualifiedRemovePattern = #"^\#(removeVerb)\s+\([^)]+\):\s+(.+)$"#
        let pruneFilesFromPattern = #"^\#(pruneVerb)\s+[\d,]+\s+files?\s+from:\s+(.+)$"#
        let barePrunePattern = #"^\#(pruneVerb):\s+(.+)$"#
        let bareRemovePattern = #"^\#(removeVerb):\s+(.+)$"#

        let sizedRegex = try? NSRegularExpression(pattern: sizedPattern)
        let emptyParensRegex = try? NSRegularExpression(pattern: emptyParensPattern)
        let qualifiedRemoveRegex = try? NSRegularExpression(pattern: qualifiedRemovePattern)
        let pruneFilesFromRegex = try? NSRegularExpression(pattern: pruneFilesFromPattern)
        let barePruneRegex = try? NSRegularExpression(pattern: barePrunePattern)
        let bareRemoveRegex = try? NSRegularExpression(pattern: bareRemovePattern)

        func stripEmptyTrailingParens(_ rawPath: String) -> String {
            var path = rawPath.trimmingCharacters(in: .whitespaces)
            if path.hasSuffix(" ()") {
                path = String(path.dropLast(3)).trimmingCharacters(in: .whitespaces)
            } else if path.hasSuffix("()") {
                path = String(path.dropLast(2)).trimmingCharacters(in: .whitespaces)
            }
            return path
        }

        for line in text.split(separator: "\n") {
            let s = String(line).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !s.isEmpty else { continue }
            let range = NSRange(s.startIndex..<s.endIndex, in: s)

            if let match = sizedRegex?.firstMatch(in: s, range: range),
               let pathRange = Range(match.range(at: 1), in: s),
               let valRange = Range(match.range(at: 2), in: s),
               let unitRange = Range(match.range(at: 3), in: s) {
                let normalizedVal = String(s[valRange]).replacingOccurrences(of: ",", with: "")
                guard let val = Double(normalizedVal) else { continue }
                let path = String(s[pathRange]).trimmingCharacters(in: .whitespaces)
                let unit = String(s[unitRange])
                let multiplier: Double
                switch unit {
                case "TB": multiplier = 1_000_000_000_000
                case "GB": multiplier = 1_000_000_000
                case "MB": multiplier = 1_000_000
                case "KB": multiplier = 1_000
                default: multiplier = 1
                }
                let bytes = Int64(val * multiplier)
                let name = URL(fileURLWithPath: path).lastPathComponent
                items.append(BrewItem(name: name, path: path, bytes: bytes))
                continue
            }

            if let match = emptyParensRegex?.firstMatch(in: s, range: range),
               let pathRange = Range(match.range(at: 1), in: s) {
                let path = String(s[pathRange]).trimmingCharacters(in: .whitespaces)
                guard path.hasPrefix("/") else { continue }
                let name = URL(fileURLWithPath: path).lastPathComponent
                items.append(BrewItem(name: name, path: path, bytes: 0))
                continue
            }

            if let match = qualifiedRemoveRegex?.firstMatch(in: s, range: range),
               let pathRange = Range(match.range(at: 1), in: s) {
                let path = stripEmptyTrailingParens(String(s[pathRange]))
                guard path.hasPrefix("/") else { continue }
                let name = URL(fileURLWithPath: path).lastPathComponent
                items.append(BrewItem(name: name, path: path, bytes: 0))
                continue
            }

            if let match = pruneFilesFromRegex?.firstMatch(in: s, range: range),
               let pathRange = Range(match.range(at: 1), in: s) {
                let path = stripEmptyTrailingParens(String(s[pathRange]))
                guard path.hasPrefix("/") else { continue }
                let name = URL(fileURLWithPath: path).lastPathComponent
                items.append(BrewItem(name: name, path: path, bytes: 0))
                continue
            }

            if let match = barePruneRegex?.firstMatch(in: s, range: range),
               let pathRange = Range(match.range(at: 1), in: s) {
                let path = stripEmptyTrailingParens(String(s[pathRange]))
                guard path.hasPrefix("/") else { continue }
                let name = URL(fileURLWithPath: path).lastPathComponent
                items.append(BrewItem(name: name, path: path, bytes: 0))
                continue
            }

            if let match = bareRemoveRegex?.firstMatch(in: s, range: range),
               let pathRange = Range(match.range(at: 1), in: s) {
                let path = stripEmptyTrailingParens(String(s[pathRange]))
                guard path.hasPrefix("/") else { continue }
                let name = URL(fileURLWithPath: path).lastPathComponent
                items.append(BrewItem(name: name, path: path, bytes: 0))
            }
        }
        return items.sorted { $0.bytes == $1.bytes ? $0.path < $1.path : $0.bytes > $1.bytes }
    }

    public static func performBrewClean(
        preview: () throws -> [BrewItem] = { try brewPreviewThrowing() },
        clean: () throws -> String = { try runBrewClean() }
    ) throws -> BrewCleanSummary {
        let before = try? preview()
        let cleanStdout = try clean()
        let applied = parseBrewLines(cleanStdout, dryRun: false)
        let appliedBytes = applied.reduce(Int64(0)) { $0 + $1.bytes }

        do {
            let after = try preview()
            let removedCount: Int
            let reclaimedBytes: Int64
            if let before {
                let beforeBytes = before.reduce(Int64(0)) { $0 + $1.bytes }
                let afterBytes = after.reduce(Int64(0)) { $0 + $1.bytes }
                removedCount = max(applied.count, max(0, before.count - after.count))
                reclaimedBytes = max(appliedBytes, max(0, beforeBytes - afterBytes))
            } else {
                removedCount = applied.count
                reclaimedBytes = appliedBytes
            }
            let changed = removedCount > 0 || reclaimedBytes > 0 || !cleanStdout.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            return BrewCleanSummary(
                changed: changed,
                fixture: nil,
                removedCount: removedCount,
                reclaimedBytes: reclaimedBytes,
                warning: nil
            )
        } catch {
            let beforeBytes = before?.reduce(Int64(0)) { $0 + $1.bytes } ?? 0
            let removedCount = applied.isEmpty ? (before?.count ?? 0) : applied.count
            let reclaimedBytes = appliedBytes > 0 ? appliedBytes : beforeBytes
            let changed = removedCount > 0 || reclaimedBytes > 0 || !cleanStdout.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            return BrewCleanSummary(
                changed: changed,
                fixture: nil,
                removedCount: removedCount,
                reclaimedBytes: reclaimedBytes,
                warning: "정리는 완료되었으나 사후 재검사에 실패했습니다: \(error.localizedDescription)"
            )
        }
    }

    public static func runBrewClean() throws -> String {
        try withExclusiveWriteLock {
            guard let brewPath = resolveExecutable("brew") else {
                throw DiskLensError.commandFailed("Homebrew(brew)를 찾을 수 없습니다.")
            }
            let res = runProcess(
                executable: brewPath,
                arguments: ["cleanup", "--prune=all"],
                environment: brewEnvironment
            )
            if res.exitCode != 0 {
                throw DiskLensError.commandFailed(res.stderr.isEmpty ? "brew cleanup 실패 (코드 \(res.exitCode))" : res.stderr)
            }
            return res.stdout
        }
    }

    public static func findReferences(for group: MatchedGroup, homeDirectory: String = NSHomeDirectory()) -> [UsageReference] {
        checkReferences(for: group, homeDirectory: homeDirectory).references
    }

    public static func checkReferences(for group: MatchedGroup, homeDirectory: String = NSHomeDirectory()) -> ReferenceCheckResult {
        var refs: [UsageReference] = []
        var missingTools: [String] = []
        let fm = FileManager.default
        let lowerName = group.name.lowercased()
        let isAndroid = lowerName.contains("android") || group.entries.contains {
            $0.path.lowercased().contains("/android") || $0.path.lowercased().contains(".android")
        }

        // 1. Android AVD config.ini & system-images mapping
        if isAndroid {
            let avdRoot = URL(fileURLWithPath: "\(homeDirectory)/.android/avd")
            if let items = try? fm.contentsOfDirectory(at: avdRoot, includingPropertiesForKeys: nil) {
                for url in items where url.pathExtension == "avd" {
                    let configURL = url.appendingPathComponent("config.ini")
                    guard let text = try? String(contentsOf: configURL, encoding: .utf8) else { continue }
                    let avdName = url.deletingPathExtension().lastPathComponent
                    var sysImg: String?
                    var device: String?
                    for line in text.split(separator: "\n") {
                        let s = String(line)
                        if s.hasPrefix("image.sysdir.1=") {
                            sysImg = s.replacingOccurrences(of: "image.sysdir.1=", with: "")
                        } else if s.hasPrefix("hw.device.name=") {
                            device = s.replacingOccurrences(of: "hw.device.name=", with: "")
                        }
                    }
                    let detail = [device, sysImg].compactMap { $0 }.joined(separator: " · ")
                    refs.append(UsageReference(
                        source: avdName,
                        category: "가상 기기",
                        detail: detail.isEmpty ? "AVD 설정" : detail,
                        path: url.path
                    ))
                }
            }

            // Find actual Android projects (gradlew) under common workspace folders
            let workspaceRoots = existingWorkspaceRoots(homeDirectory: homeDirectory)
            if !workspaceRoots.isEmpty {
                if let fdPath = resolveExecutable("fd") {
                    let res = runProcess(
                        executable: fdPath,
                        arguments: ["-H", "-t", "f", "^gradlew$"] + workspaceRoots
                    )
                    if res.exitCode == 0 {
                        for line in res.stdout.split(separator: "\n").prefix(6) {
                            let gradlewPath = String(line)
                            let projectDir = URL(fileURLWithPath: gradlewPath).deletingLastPathComponent().path
                            let short = projectDir.replacingOccurrences(of: homeDirectory, with: "~")
                            let project = projectLabel(for: projectDir, homeDirectory: homeDirectory)
                            refs.append(UsageReference(
                                source: project,
                                category: "Android 프로젝트",
                                detail: short,
                                path: projectDir
                            ))
                        }
                    }
                } else {
                    missingTools.append("fd")
                }
            }
        }

        // 2. Entry apps/ subfolder mapping (e.g., ~/.lmstudio/apps/<subapp>)
        for entry in group.entries where entry.kind == .hidden || entry.path.lowercased().contains(".lmstudio") {
            let appsURL = URL(fileURLWithPath: entry.path).appendingPathComponent("apps")
            if let list = try? fm.contentsOfDirectory(atPath: appsURL.path) {
                for name in list where !name.hasPrefix(".") {
                    let appEntryPath = appsURL.appendingPathComponent(name).path
                    let short = appEntryPath.replacingOccurrences(of: homeDirectory, with: "~")
                    refs.append(UsageReference(
                        source: name,
                        category: "연결 앱",
                        detail: "앱 전용 데이터 (\(short))",
                        path: appEntryPath
                    ))
                }
            }
        }

        // 3. LaunchAgents plist references
        var tokens: [String] = []
        if let bundleId = group.bundleId, bundleId.count >= 4 { tokens.append(bundleId.lowercased()) }
        if lowerName.count >= 4 && !lowerName.hasPrefix(".") { tokens.append(lowerName) }

        if !tokens.isEmpty {
            let agentRoots = ["\(homeDirectory)/Library/LaunchAgents", "/Library/LaunchAgents"]
            for root in agentRoots {
                let rootURL = URL(fileURLWithPath: root)
                guard let files = try? fm.contentsOfDirectory(at: rootURL, includingPropertiesForKeys: nil) else { continue }
                for file in files where file.pathExtension == "plist" {
                    let fname = file.lastPathComponent.lowercased()
                    if tokens.contains(where: { fname.contains($0) }) {
                        refs.append(UsageReference(
                            source: file.deletingPathExtension().lastPathComponent,
                            category: "자동 실행",
                            detail: "로그인/백그라운드 에이전트",
                            path: file.path
                        ))
                    }
                }
            }
        }

        // 4. Lightweight reference search in common workspace directories (rg if available)
        let searchTokens = buildSearchTokens(for: group)
        if !searchTokens.isEmpty {
            let searchRoots = existingWorkspaceRoots(homeDirectory: homeDirectory)
            if !searchRoots.isEmpty {
                if let rgPath = resolveExecutable("rg") {
                    let pattern = searchTokens.joined(separator: "|")
                    var args = ["-l", "-m", "1", pattern]
                    args.append(contentsOf: searchRoots)
                    let res = runProcess(executable: rgPath, arguments: args)
                    if res.exitCode == 0 {
                        let selfRoot = currentCheckoutRoot()
                        let matchedFiles = res.stdout
                            .split(separator: "\n")
                            .map(String.init)
                            .filter { path in
                                guard let selfRoot else { return true }
                                return !path.hasPrefix(selfRoot + "/")
                            }
                            .prefix(6)
                        for path in matchedFiles {
                            let short = path.replacingOccurrences(of: homeDirectory, with: "~")
                            let project = projectLabel(for: path, homeDirectory: homeDirectory)
                            refs.append(UsageReference(
                                source: project,
                                category: "프로젝트",
                                detail: short,
                                path: path
                            ))
                        }
                    }
                } else {
                    missingTools.append("rg")
                }
            }
        }

        var seen = Set<String>()
        let uniqueRefs = refs.filter { seen.insert($0.id).inserted }
        var seenTools = Set<String>()
        let uniqueTools = missingTools.filter { seenTools.insert($0).inserted }
        return ReferenceCheckResult(references: uniqueRefs, missingTools: uniqueTools)
    }

    private static func buildSearchTokens(for group: MatchedGroup) -> [String] {
        var set: [String] = []
        let lower = group.name.lowercased()
        let paths = group.entries.map { $0.path.lowercased() }
        if lower.contains("android") || paths.contains(where: { $0.contains("/android") || $0.contains(".android") }) {
            set.append("sdk\\.dir")
            set.append("ANDROID_HOME")
            set.append("ANDROID_SDK_ROOT")
        } else if lower.contains("lmstudio") || lower.contains("lm studio") || paths.contains(where: { $0.contains(".lmstudio") }) {
            set.append("\\.lmstudio")
        } else if lower.contains("ollama") || paths.contains(where: { $0.contains(".ollama") }) {
            set.append("\\.ollama")
        } else if lower.contains("docker") || paths.contains(where: { $0.contains(".docker") }) {
            set.append("DOCKER_CONFIG")
            set.append(#"\.docker(/|"|'|\s|$)"#)
        } else if lower == ".gradle" || lower.contains("gradle") || paths.contains(where: { $0.contains("/.gradle") }) {
            set.append("gradlew")
        }
        return set
    }

    private static func currentCheckoutRoot(for executablePath: String = CommandLine.arguments.first ?? "") -> String? {
        let standardized = (executablePath as NSString).standardizingPath
        guard let range = standardized.range(of: "/.build/") else { return nil }
        return String(standardized[..<range.lowerBound])
    }

    private static func projectLabel(for path: String, homeDirectory: String) -> String {
        for rootName in commonWorkspaceDirNames {
            let prefix = "\(homeDirectory)/\(rootName)/"
            if path.hasPrefix(prefix) {
                let rest = path.dropFirst(prefix.count)
                return String(rest.split(separator: "/").first ?? Substring(rootName))
            }
        }
        return URL(fileURLWithPath: path).lastPathComponent
    }

    public static func moveToTrash(path: String, homeDirectory: String = NSHomeDirectory()) throws -> String {
        try withExclusiveWriteLock {
            guard path.hasPrefix("/") else {
                throw DiskLensError.invalidArgument("절대 경로만 지원합니다.")
            }
            let standardized = (path as NSString).standardizingPath
            let resolved = URL(fileURLWithPath: standardized).resolvingSymlinksInPath().path
            if DiskMatcher.isProtected(path: standardized, homeDirectory: homeDirectory) ||
               DiskMatcher.isProtected(path: resolved, homeDirectory: homeDirectory) {
                throw DiskLensError.protectedPath(standardized)
            }
            let fm = FileManager.default
            guard fm.fileExists(atPath: standardized) else {
                throw DiskLensError.notFound(standardized)
            }
            var trashedURL: NSURL?
            try fm.trashItem(at: URL(fileURLWithPath: standardized), resultingItemURL: &trashedURL)
            return trashedURL?.path ?? ""
        }
    }

    // MARK: - Helpers

    private static func volumeCapacity(for path: String) -> (total: Int64, free: Int64) {
        let url = URL(fileURLWithPath: path)
        let values = try? url.resourceValues(forKeys: [.volumeTotalCapacityKey, .volumeAvailableCapacityForImportantUsageKey])
        let total = Int64(values?.volumeTotalCapacity ?? 0)
        let free = Int64(values?.volumeAvailableCapacityForImportantUsage ?? 0)
        return (total, free)
    }

    private static func modifiedDate(for url: URL) -> Date? {
        try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
    }

    private static func isPermissionError(_ error: Error) -> Bool {
        let ns = error as NSError
        if ns.domain == NSCocoaErrorDomain && ns.code == NSFileReadNoPermissionError {
            return true
        }
        if ns.domain == NSPOSIXErrorDomain && (ns.code == Int(EACCES) || ns.code == Int(EPERM)) {
            return true
        }
        if let underlying = ns.userInfo[NSUnderlyingErrorKey] as? Error {
            return isPermissionError(underlying)
        }
        return false
    }

    public static func directorySize(at url: URL) -> (bytes: Int64, hadPermissionError: Bool) {
        let fm = FileManager.default
        let keys: Set<URLResourceKey> = [
            .isDirectoryKey,
            .isRegularFileKey,
            .isSymbolicLinkKey,
            .volumeIdentifierKey,
            .totalFileAllocatedSizeKey,
            .fileAllocatedSizeKey,
            .fileSizeKey,
        ]
        let rootVals = try? url.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey, .volumeIdentifierKey, .totalFileAllocatedSizeKey, .fileSizeKey])
        if let rootVals, rootVals.isDirectory != true || rootVals.isSymbolicLink == true {
            return (Int64(rootVals.totalFileAllocatedSize ?? rootVals.fileSize ?? 0), false)
        }
        let rootVolume = rootVals?.volumeIdentifier
        do {
            _ = try fm.contentsOfDirectory(atPath: url.path)
        } catch {
            if isPermissionError(error) {
                return (0, true)
            }
        }
        let permissionFlag = LockedFlag()
        guard let enumerator = fm.enumerator(
            at: url,
            includingPropertiesForKeys: Array(keys),
            options: [],
            errorHandler: { _, error in
                if isPermissionError(error) {
                    permissionFlag.mark()
                }
                return true
            }
        ) else {
            return (0, permissionFlag.value)
        }
        var total: Int64 = 0
        for case let fileURL as URL in enumerator {
            do {
                let vals = try fileURL.resourceValues(forKeys: keys)
                if vals.isSymbolicLink == true { continue }
                if let rootVolume,
                   let fileVol = vals.volumeIdentifier,
                   !fileVol.isEqual(rootVolume) {
                    if vals.isDirectory == true {
                        enumerator.skipDescendants()
                    }
                    continue
                }
                guard vals.isRegularFile == true else { continue }
                let size = vals.totalFileAllocatedSize ?? vals.fileAllocatedSize ?? vals.fileSize ?? 0
                total += Int64(size)
            } catch {
                if isPermissionError(error) {
                    permissionFlag.mark()
                }
            }
        }
        return (total, permissionFlag.value)
    }

    private static func parallelMap<T: Sendable, R: Sendable>(_ items: [T], transform: @Sendable (T) -> R) -> [R] {
        guard !items.isEmpty else { return [] }
        let results = LockedArray<R?>(count: items.count, repeating: nil)
        DispatchQueue.concurrentPerform(iterations: items.count) { index in
            let value = transform(items[index])
            results.set(value, at: index)
        }
        return results.compactValues()
    }

    private static func readSpotlightMeta(for path: String) -> (lastUsed: Date?, useCount: Int?) {
        let res = runProcess(
            executable: "/usr/bin/mdls",
            arguments: ["-raw", "-name", "kMDItemLastUsedDate", "-name", "kMDItemUseCount", path]
        )
        guard res.exitCode == 0 else { return (nil, nil) }
        let parts = res.stdout.split(separator: "\0").map(String.init)
        guard parts.count >= 2 else { return (nil, nil) }
        var lastUsed: Date?
        if parts[0] != "(null)" {
            let f = DateFormatter()
            f.locale = Locale(identifier: "en_US_POSIX")
            f.dateFormat = "yyyy-MM-dd HH:mm:ss Z"
            lastUsed = f.date(from: parts[0].trimmingCharacters(in: .whitespacesAndNewlines))
        }
        let count = Int(parts[1].trimmingCharacters(in: .whitespacesAndNewlines))
        return (lastUsed, count)
    }

    public static func runProcess(
        executable: String,
        arguments: [String],
        environment: [String: String]? = nil
    ) -> (exitCode: Int32, stdout: String, stderr: String) {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: executable)
        proc.arguments = arguments
        if let environment {
            var merged = ProcessInfo.processInfo.environment
            for (key, value) in environment {
                merged[key] = value
            }
            proc.environment = merged
        }

        let outPipe = Pipe()
        let errPipe = Pipe()
        proc.standardOutput = outPipe
        proc.standardError = errPipe

        do {
            try proc.run()
        } catch {
            return (-1, "", error.localizedDescription)
        }

        let group = DispatchGroup()
        let outBox = LockedData()
        let errBox = LockedData()

        group.enter()
        DispatchQueue.global(qos: .userInitiated).async {
            outBox.set(outPipe.fileHandleForReading.readDataToEndOfFile())
            group.leave()
        }

        group.enter()
        DispatchQueue.global(qos: .userInitiated).async {
            errBox.set(errPipe.fileHandleForReading.readDataToEndOfFile())
            group.leave()
        }

        proc.waitUntilExit()
        group.wait()

        return (
            proc.terminationStatus,
            String(data: outBox.get(), encoding: .utf8) ?? "",
            String(data: errBox.get(), encoding: .utf8) ?? ""
        )
    }
}

private final class LockedFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var flag = false
    func mark() {
        lock.lock()
        flag = true
        lock.unlock()
    }
    var value: Bool {
        lock.lock()
        defer { lock.unlock() }
        return flag
    }
}

private final class LockedValue<Value>: @unchecked Sendable {
    private let lock = NSLock()
    private var storage: Value
    init(_ initial: Value) {
        self.storage = initial
    }
    func set(_ newValue: Value) {
        lock.lock()
        storage = newValue
        lock.unlock()
    }
    func get() -> Value {
        lock.lock()
        defer { lock.unlock() }
        return storage
    }
}

private final class LockedData: @unchecked Sendable {
    private let lock = NSLock()
    private var data = Data()
    func set(_ newData: Data) {
        lock.lock()
        data = newData
        lock.unlock()
    }
    func get() -> Data {
        lock.lock()
        defer { lock.unlock() }
        return data
    }
}

private final class LockedArray<Element>: @unchecked Sendable {
    private let lock = NSLock()
    private var storage: [Element]
    init(count: Int, repeating: Element) {
        self.storage = Array(repeating: repeating, count: count)
    }
    func set(_ value: Element, at index: Int) {
        lock.lock()
        storage[index] = value
        lock.unlock()
    }
    func compactValues<T>() -> [T] where Element == T? {
        lock.lock()
        defer { lock.unlock() }
        return storage.compactMap { $0 }
    }
}

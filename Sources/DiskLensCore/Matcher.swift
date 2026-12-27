import Foundation

public enum DiskMatcher {
    private static let knownAliases: [String: [String]] = [
        "google chrome": ["com.google.chrome", "google chrome"],
        "chrome": ["com.google.chrome", "google chrome"],
        "google drive": ["com.google.drivefs", "google drive"],
        "googledrive": ["com.google.drivefs", "google drive"],
        "drivefs": ["com.google.drivefs", "google drive"],
        "onedrive": ["com.microsoft.onedrive", "onedrive"],
        "code": ["com.microsoft.vscode", "visual studio code"],
        "vscode": ["com.microsoft.vscode", "visual studio code"],
        ".vscode": ["com.microsoft.vscode", "visual studio code"],
        ".cursor": ["com.todesktop.230313mzl4w4u92", "cursor"],
        "android": ["com.google.android.studio", "android studio"],
        ".android": ["com.google.android.studio", "android studio"],
        "claude": ["com.anthropic.claudefordesktop", "claude"],
        ".lmstudio": ["ai.elementlabs.lmstudio", "lm studio"],
        "lm studio": ["ai.elementlabs.lmstudio", "lm studio"],
        ".docker": ["com.docker.docker", "docker", "docker desktop"],
        "docker": ["com.docker.docker", "docker", "docker desktop"],
        "com.docker": ["com.docker.docker", "docker", "docker desktop"],
        ".orbstack": ["dev.kdrag0n.macvirt", "orbstack"],
        "orbstack": ["dev.kdrag0n.macvirt", "orbstack"],
        ".ollama": ["com.electron.ollama", "ollama"],
        "ollama": ["com.electron.ollama", "ollama"],
    ]

    private static let reverseDomainPrefixes: Set<String> = [
        "com", "org", "io", "net", "app", "ai", "dev", "me", "co", "jp", "kr", "uk", "de", "fr", "edu", "gov",
    ]

    private static let genericBundleTails: Set<String> = [
        "app", "client", "desktop", "helper", "mac", "macos", "osx", "main", "agent", "daemon", "updater", "launcher",
    ]

    private static func isReverseDomainIdentifier(_ lowerName: String) -> Bool {
        let parts = lowerName.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count >= 3,
              let first = parts.first,
              reverseDomainPrefixes.contains(String(first)),
              parts.allSatisfy({ !$0.isEmpty && !$0.contains(" ") }) else {
            return false
        }
        return true
    }

    private static func containsWholePhrase(_ haystack: String, phrase: String) -> Bool {
        guard !phrase.isEmpty else { return false }
        var searchStart = haystack.startIndex
        while let range = haystack.range(of: phrase, range: searchStart..<haystack.endIndex) {
            let beforeOK: Bool
            if range.lowerBound == haystack.startIndex {
                beforeOK = true
            } else {
                let prev = haystack[haystack.index(before: range.lowerBound)]
                beforeOK = !prev.isLetter && !prev.isNumber
            }
            let afterOK: Bool
            if range.upperBound == haystack.endIndex {
                afterOK = true
            } else {
                let next = haystack[range.upperBound]
                afterOK = !next.isLetter && !next.isNumber
            }
            if beforeOK && afterOK { return true }
            searchStart = range.upperBound
        }
        return false
    }

    private static let protectedSubtreePrefixes = [
        "/system",
        "/usr",
        "/bin",
        "/sbin",
        "/var",
        "/etc",
        "/private/var",
        "/private/etc",
        "/private/tmp",
        "/applications",
        "/library",
        "/opt",
        "/cores",
        "/users/shared/adi",
        "/users/shared/sc info",
    ]

    private static let protectedHomeSubtrees = [
        // 인증·키·전역 설정
        "/library/keychains",
        "/library/preferences",
        "/library/accounts",
        "/library/passwords",
        "/.trash",
        "/.agents",
        "/.ssh",
        "/.gnupg",
        "/.aws",
        "/.kube",
        "/.config",
        "/.docker/config.json",
        "/.android/debug.keystore",
        "/.android/adbkey",
        "/.android/adbkey.pub",
        "/.gradle/gradle.properties",
        "/.gradle/init.d",
        // 사용자 원본 문서·미디어·클라우드·메시지·기본 앱 DB
        "/applications",
        "/desktop",
        "/documents",
        "/pictures",
        "/movies",
        "/music",
        "/library/mobile documents",
        "/library/cloudstorage",
        "/library/mail",
        "/library/messages",
        "/library/safari",
        "/library/cookies",
        "/library/calendars",
        "/library/contacts",
        "/library/reminders",
        "/library/notes",
        "/library/homekit",
        "/library/health",
        "/library/metadata",
        "/library/corespotlight",
        "/library/biome",
        "/library/intelligenceplatform",
        "/library/personalizationportrait",
        "/library/trial",
        "/library/daemon containers",
        "/library/application support/mobilesync",
        "/library/application support/addressbook",
        "/library/developer/xcode/userdata",
    ]

    private static let protectedExactSystemPaths: Set<String> = [
        "/",
        "/library",
        "/users",
        "/users/shared",
        "/volumes",
        "/private",
        "/opt",
    ]

    private static let protectedExactHomeSubpaths = [
        "",
        "/library",
        "/library/application support",
        "/library/caches",
        "/library/containers",
        "/library/group containers",
        "/library/developer",
        "/library/developer/xcode",
        "/library/developer/coresimulator",
        "/library/logs",
        "/library/saved application state",
        "/library/httpstorages",
        "/library/webkit",
        "/downloads",
        "/.android",
        "/.gradle",
        "/.docker",
        "/.claude",
        "/.codex",
        "/.gemini",
    ]

    private static func isProtectedAppleHomeContainer(_ candidate: String, normalizedHome: String) -> Bool {
        let prefixes = [
            normalizedHome + "/library/containers/com.apple.",
            normalizedHome + "/library/group containers/group.com.apple.",
            normalizedHome + "/library/application support/com.apple.",
        ]
        if prefixes.contains(where: { candidate.hasPrefix($0) }) {
            return true
        }
        let groupPrefix = normalizedHome + "/library/group containers/"
        if candidate.hasPrefix(groupPrefix) {
            let rest = String(candidate.dropFirst(groupPrefix.count))
            let firstSegment = String(rest.split(separator: "/").first ?? "")
            if firstSegment.contains(".com.apple.") || firstSegment.hasPrefix("com.apple.") {
                return true
            }
        }
        return false
    }

    private static func homeCandidates(for homeDirectory: String) -> [String] {
        let std = (homeDirectory as NSString).standardizingPath
        let res = URL(fileURLWithPath: std).resolvingSymlinksInPath().path
        var list = [std.lowercased()]
        let resLower = res.lowercased()
        if !list.contains(resLower) {
            list.append(resLower)
        }
        return list
    }

    private static func matchingHomeRoot(for candidate: String, homes: [String]) -> String? {
        for h in homes {
            if !h.isEmpty && (candidate == h || candidate.hasPrefix(h + "/")) {
                return h
            }
        }
        return nil
    }

    public static func isKeepProtectedContent(path: String, homeDirectory: String = NSHomeDirectory()) -> Bool {
        let homes = homeCandidates(for: homeDirectory)
        let standardized = (path as NSString).standardizingPath
        let resolved = URL(fileURLWithPath: standardized).resolvingSymlinksInPath().path
        let candidates = Set([standardized.lowercased(), resolved.lowercased()])

        for candidate in candidates {
            if let matchedHome = matchingHomeRoot(for: candidate, homes: homes) {
                for sub in protectedHomeSubtrees {
                    let full = matchedHome + sub
                    if candidate == full || candidate.hasPrefix(full + "/") { return true }
                }
                if isProtectedAppleHomeContainer(candidate, normalizedHome: matchedHome) {
                    return true
                }
            } else {
                for prefix in protectedSubtreePrefixes {
                    if candidate == prefix || candidate.hasPrefix(prefix + "/") { return true }
                }
            }
        }
        return false
    }

    public static func isProtected(path: String, homeDirectory: String = NSHomeDirectory()) -> Bool {
        let homes = homeCandidates(for: homeDirectory)
        let standardized = (path as NSString).standardizingPath
        let resolved = URL(fileURLWithPath: standardized).resolvingSymlinksInPath().path
        let candidates = Set([standardized.lowercased(), resolved.lowercased()])

        for candidate in candidates {
            if let matchedHome = matchingHomeRoot(for: candidate, homes: homes) {
                for sub in protectedExactHomeSubpaths {
                    if candidate == matchedHome + sub { return true }
                }
                for sub in protectedHomeSubtrees {
                    let full = matchedHome + sub
                    if candidate == full || candidate.hasPrefix(full + "/") { return true }
                }
                if isProtectedAppleHomeContainer(candidate, normalizedHome: matchedHome) {
                    return true
                }
            } else {
                if protectedExactSystemPaths.contains(candidate) { return true }
                for prefix in protectedSubtreePrefixes {
                    if candidate == prefix || candidate.hasPrefix(prefix + "/") { return true }
                }
            }
        }
        return false
    }

    private static func isAppleSystemIdentifier(_ lower: String) -> Bool {
        if lower.hasPrefix("com.apple.dt.xcode") { return false }
        return lower.hasPrefix("com.apple.")
            || lower.hasPrefix("group.com.apple.")
            || lower.contains(".com.apple.")
            || lower.hasPrefix("apple.")
    }

    private static func stripSavedStateAndGroupPrefixes(_ lowerName: String) -> [String] {
        var base = lowerName
        if base.hasSuffix(".savedstate") {
            base = String(base.dropLast(".savedstate".count))
        }
        var candidates: [String] = [base]

        var stripped = base
        if let dotIdx = stripped.firstIndex(of: ".") {
            let prefix = stripped[..<dotIdx]
            if prefix.count == 10 && prefix.allSatisfy({ $0.isLetter || $0.isNumber }) {
                stripped = String(stripped[stripped.index(after: dotIdx)...])
                if !candidates.contains(stripped) { candidates.append(stripped) }
            }
        }
        if stripped.hasPrefix("group.") {
            stripped = String(stripped.dropFirst("group.".count))
            if !candidates.contains(stripped) { candidates.append(stripped) }
        }
        return candidates
    }

    public static func matchApp(
        forFolderName folderName: String,
        folderPath: String,
        apps: [AppInfo],
        appsSubfolderNames: [String] = []
    ) -> (app: AppInfo, tag: String)? {
        let lowerName = folderName.lowercased()
        let lowerPath = (folderPath as NSString).standardizingPath.lowercased()

        // System-level roots stay in dedicated macOS system groups rather than merging into user apps
        if lowerPath.hasPrefix("/library/")
            || lowerPath.hasPrefix("/system/")
            || lowerPath.hasPrefix("/opt/")
            || lowerPath.hasPrefix("/usr/")
            || lowerPath.hasPrefix("/cores/") {
            return nil
        }

        // Xcode developer directories (DerivedData, Archives, CoreSimulator, DeviceSupport)
        if lowerPath.contains("/library/developer/xcode")
            || lowerPath.contains("/library/developer/coresimulator")
            || lowerName.hasPrefix("com.apple.dt.xcode") {
            if let xcode = apps.first(where: {
                $0.bundleId?.lowercased() == "com.apple.dt.xcode" || $0.name.lowercased() == "xcode"
            }) {
                return (xcode, "Xcode 개발 도구")
            }
        }

        if isAppleSystemIdentifier(lowerName) {
            return nil
        }

        // 1. Subfolder under apps/ (e.g., ~/.lmstudio/apps/<app> -> <App>.app)
        for sub in appsSubfolderNames {
            let subLower = sub.lowercased()
            if let hit = apps.first(where: { $0.name.lowercased() == subLower || ($0.bundleId?.lowercased().contains(subLower) ?? false) }) {
                return (hit, "apps/\(sub)")
            }
        }

        let nameCandidates = stripSavedStateAndGroupPrefixes(lowerName)

        // 2. Exact bundle ID match (and dot-boundary helper/group container bundle ID match)
        for candidate in nameCandidates {
            if isAppleSystemIdentifier(candidate) { return nil }
            if let hit = apps.first(where: { $0.bundleId?.lowercased() == candidate }) {
                return (hit, "번들 ID")
            }
            if isReverseDomainIdentifier(candidate) {
                if let hit = apps.first(where: {
                    guard let bid = $0.bundleId?.lowercased(), !bid.isEmpty else { return false }
                    return candidate.hasPrefix(bid + ".")
                }) {
                    return (hit, "번들 ID")
                }
            }
        }

        if isReverseDomainIdentifier(nameCandidates[0]) {
            // Check exact alias for reverse-domain prefix like group.com.docker -> com.docker
            for candidate in nameCandidates {
                if let targets = knownAliases[candidate] {
                    for target in targets {
                        if let hit = apps.first(where: {
                            $0.name.lowercased() == target || $0.bundleId?.lowercased() == target
                        }) {
                            return (hit, "별칭")
                        }
                    }
                }
            }
            return nil
        }

        let primaryName = nameCandidates[0]

        // 3. Exact app name match
        for candidate in nameCandidates {
            if let hit = apps.first(where: { $0.name.lowercased() == candidate }) {
                return (hit, "앱 이름")
            }
        }

        // 4. Known alias map
        for candidate in nameCandidates {
            for (key, targets) in knownAliases {
                let matchesKey = candidate == key || (key.count >= 5 && containsWholePhrase(candidate, phrase: key))
                if matchesKey {
                    for target in targets {
                        if let hit = apps.first(where: {
                            $0.name.lowercased() == target ||
                            $0.bundleId?.lowercased() == target
                        }) {
                            return (hit, "별칭")
                        }
                    }
                }
            }
        }

        // 5. Bundle ID last-segment exact match or whole-phrase app name match (min 4 chars)
        if primaryName.count >= 4 {
            if !genericBundleTails.contains(primaryName),
               let hit = apps.first(where: {
                   let tail = $0.bundleId?.split(separator: ".").last.map(String.init)?.lowercased()
                   return tail == primaryName
               }) {
                return (hit, "번들 ID")
            }
            if let hit = apps.first(where: {
                let appLower = $0.name.lowercased()
                return appLower.count >= 4 && containsWholePhrase(primaryName, phrase: appLower)
            }) {
                return (hit, "이름 유사")
            }
        }

        return nil
    }

    public static func classifySafety(
        name: String,
        kind: EntryKind,
        matchedApp: AppInfo?,
        isPartial: Bool = false,
        path: String? = nil,
        homeDirectory: String = NSHomeDirectory()
    ) -> SafetyLevel {
        let lower = name.lowercased()
        let base: SafetyLevel
        if kind == .brew {
            base = .safe
        } else if kind == .system {
            base = .keep
        } else if let path, isKeepProtectedContent(path: path, homeDirectory: homeDirectory) {
            base = .keep
        } else if isAppleSystemIdentifier(lower) {
            base = .keep
        } else if (lower == "homebrew" || lower == "pip") && kind == .cache {
            base = .safe
        } else if lower == ".npm" && (kind == .hidden || kind == .cache) {
            base = .safe
        } else if lower == ".gradle" {
            base = kind == .cache ? .safe : .review
        } else if kind == .cache {
            base = lower.contains("apple.") ? .keep : .safe
        } else if lower == ".lmstudio" || lower == ".ollama" || lower == ".omlx" {
            base = .keep
        } else if lower == "android" || lower == ".android" || lower == ".docker" {
            base = .review
        } else {
            base = .review
        }

        if isPartial && base == .safe {
            return .review
        }
        return base
    }

    public static func impactDetail(for group: MatchedGroup) -> ImpactDetail {
        var hintParts: [String] = []
        if let last = group.lastUsedDate {
            hintParts.append("마지막 사용 \(ByteFormatter.relativeDate(last))")
        } else if let latestMod = group.entries.compactMap(\.lastModified).max() {
            hintParts.append("마지막 변경 \(ByteFormatter.relativeDate(latestMod))")
        }
        if let count = group.useCount, count > 0 {
            hintParts.append("\(count)회 실행")
        }
        let hint = hintParts.isEmpty ? nil : hintParts.joined(separator: " · ")

        if group.isBrewGroup {
            return ImpactDetail(
                level: .low,
                whatIsIt: "Homebrew 다운로드 캐시 및 이전 버전 설치본 \(group.entries.count)개",
                ifDeleted: "현재 사용 중인 최신 버전은 유지되지만, 구버전 설치본과 다운로드 캐시는 영구 삭제됩니다.",
                usageHint: nil
            )
        }

        let lowerName = group.name.lowercased()
        let paths = group.entries.map { $0.path.lowercased() }

        if lowerName.contains("lm studio") || lowerName.contains("lmstudio") || lowerName.contains("ollama") || lowerName.contains("omlx")
            || paths.contains(where: { $0.contains(".lmstudio") || $0.contains(".ollama") || $0.contains(".omlx") }) {
            let isMatchedApp = group.appPath != nil
            return ImpactDetail(
                level: .high,
                whatIsIt: isMatchedApp ? "\(group.name)의 로컬 AI 모델 및 실행 환경 데이터" : "로컬 AI 모델 및 실행 환경 데이터",
                ifDeleted: isMatchedApp
                    ? "지우면 \(group.name) 실행 환경과 내려받은 모델을 다시 받아야 합니다."
                    : "지우면 내려받은 대용량 로컬 AI 모델과 실행 환경을 다시 받아야 합니다.",
                usageHint: hint
            )
        }
        if paths.contains(where: { $0.hasSuffix("/.android") }) {
            return ImpactDetail(
                level: .medium,
                whatIsIt: "Android AVD 및 디버그 서명·ADB 인증키(debug.keystore, adbkey)가 함께 있는 폴더",
                ifDeleted: "루트 전체를 지우면 서명·페어링 키가 사라지니 avd·cache 하위만 정리하세요.",
                usageHint: hint
            )
        }
        if !paths.isEmpty && paths.allSatisfy({ $0.hasSuffix("/.android/cache") }) && group.safety == .safe {
            return ImpactDetail(
                level: .low,
                whatIsIt: "Android 빌드·도구 임시 캐시 (~/.android/cache)",
                ifDeleted: "지워도 다음 빌드나 도구 실행 시 자동으로 다시 생깁니다.",
                usageHint: hint
            )
        }
        if !paths.isEmpty && paths.allSatisfy({ $0.hasSuffix("/.android/avd") }) {
            return ImpactDetail(
                level: .medium,
                whatIsIt: "Android 가상 기기(AVD) 설정 및 디스크 이미지 (debug.keystore·adbkey 인증키 제외)",
                ifDeleted: "지우면 생성해 둔 에뮬레이터 기기를 다시 만들어야 합니다. 사용하지 않는 기기라면 정리 가능합니다.",
                usageHint: hint
            )
        }
        if lowerName.contains("android") || paths.contains(where: { $0.contains("/android") || $0.contains(".android") }) {
            return ImpactDetail(
                level: .medium,
                whatIsIt: "Android SDK 및 가상 기기(AVD·에뮬레이터) 이미지·데이터",
                ifDeleted: "지우면 SDK와 에뮬레이터 이미지를 다시 받아야 합니다. 사용하지 않는 기기·SDK라면 정리 가능합니다.",
                usageHint: hint
            )
        }
        if group.id == "system:macos-system" {
            return ImpactDetail(
                level: .high,
                whatIsIt: "macOS 가상 메모리(스왑)·시스템 캐시·온디맨드 자산 영역 (/private/var · /System)",
                ifDeleted: "macOS가 직접 관리하는 핵심 시스템 영역으로 임의 삭제가 차단됩니다. 스왑과 임시 폴더는 재부팅이나 공간 부족 시 macOS가 자동 정리합니다.",
                usageHint: hint
            )
        }
        if group.id == "system:macos-library" {
            return ImpactDetail(
                level: .high,
                whatIsIt: "모든 사용자 공용 macOS 라이브러리·프레임워크·개발자 런타임 (/Library)",
                ifDeleted: "시스템 서비스와 공용 개발 도구가 사용하는 영역으로 휴지통 이동이 차단됩니다.",
                usageHint: hint
            )
        }
        if group.id == "system:apple-user-library" {
            return ImpactDetail(
                level: .high,
                whatIsIt: "macOS 기본 앱(Notes·Safari·Mail·메시지)·키체인·Spotlight 인덱스 데이터 (~/Library)",
                ifDeleted: "Apple 기본 앱 데이터와 인증키·인덱스 보호를 위해 휴지통 이동이 차단됩니다.",
                usageHint: hint
            )
        }
        if group.id == "system:cloud-storage" || paths.allSatisfy({ $0.contains("/library/cloudstorage/") }) && !paths.isEmpty {
            return ImpactDetail(
                level: .high,
                whatIsIt: "클라우드 스토리지(Google Drive·Dropbox·OneDrive 등) 로컬 동기화 데이터",
                ifDeleted: "폴더를 강제로 지우면 동기화 충돌이나 파일 유실이 발생할 수 있어 차단됩니다. 각 클라우드 앱의 '오프라인 해제/캐시 비우기' 기능을 사용하세요.",
                usageHint: hint
            )
        }
        if group.id == "tool:homebrew-installed" {
            return ImpactDetail(
                level: .high,
                whatIsIt: "현재 설치되어 사용 중인 Homebrew 패키지 및 런타임 (구버전 정리 대상 제외)",
                ifDeleted: "직접 지우면 설치된 CLI 도구들이 깨지므로 차단됩니다. 캐시·구버전 정리는 'Homebrew' 항목의 Brew 정리를, 패키지 제거는 brew uninstall을 사용하세요.",
                usageHint: hint
            )
        }
        if group.id == "system:unix-tools" {
            return ImpactDetail(
                level: .high,
                whatIsIt: "시스템 공용 CLI 도구 및 패키지 영역 (/opt · /usr/local)",
                ifDeleted: "루트·패키지 관리자가 관리하는 경로로 임의 휴지통 이동이 차단됩니다.",
                usageHint: hint
            )
        }
        if group.id == "tool:xcode-cache" {
            return ImpactDetail(
                level: .low,
                whatIsIt: "Xcode 빌드 중간 산출물(DerivedData)·문서 및 시뮬레이터 임시 캐시",
                ifDeleted: "지워도 소스 코드나 인증서에는 영향이 없으며 다음 빌드 시 자동으로 다시 생성됩니다.",
                usageHint: hint
            )
        }
        if group.id == "tool:xcode-data" || lowerName == "xcode" || paths.contains(where: { $0.contains("/library/developer/xcode") || $0.contains("/library/developer/coresimulator") }) {
            return ImpactDetail(
                level: .medium,
                whatIsIt: "Xcode 빌드 캐시(DerivedData), 배포 아카이브(Archives), iOS 시뮬레이터 및 기기 심볼",
                ifDeleted: "DerivedData는 지워도 안전하게 재생성되지만, Archives(배포 기록)와 CoreSimulator Devices(시뮬레이터 기기)는 필요 여부를 확인한 뒤 개별 항목별로 정리하세요.",
                usageHint: hint
            )
        }
        if lowerName.contains("docker") || paths.contains(where: { $0.contains(".docker") || $0.contains("com.docker.docker") }) {
            if !paths.isEmpty && paths.allSatisfy({ $0.hasSuffix("/.docker") }) {
                return ImpactDetail(
                    level: .medium,
                    whatIsIt: "Docker CLI 설정·인증 및 플러그인 폴더 (~/.docker)",
                    ifDeleted: "지우면 레지스트리 인증(config.json)·컨텍스트·플러그인 설정이 초기화될 수 있습니다. (대용량 컨테이너 가상 디스크는 ~/Library/Containers/com.docker.docker에 저장됩니다)",
                    usageHint: hint
                )
            }
            return ImpactDetail(
                level: .medium,
                whatIsIt: "Docker 가상 디스크(Containers)·앱 설정 및 CLI 인증 데이터",
                ifDeleted: "컨테이너·이미지 가상 디스크(~/Library/Containers/com.docker.docker)와 레지스트리 인증(config.json)·설정이 포함됩니다. 전체 초기화가 아니라면 Docker 앱 내 정리(docker system prune)를 권장합니다.",
                usageHint: hint
            )
        }
        if lowerName.contains("claude") {
            return ImpactDetail(
                level: .medium,
                whatIsIt: "Claude 앱의 작업 공간과 임시 파일",
                ifDeleted: "데스크톱 작업 기능을 다시 준비해야 할 수 있습니다. 사용 중이면 유지하세요.",
                usageHint: hint
            )
        }
        if lowerName == "gradle 데몬" || paths.contains(where: { $0.hasSuffix("/.gradle/daemon") }) {
            return ImpactDetail(
                level: .medium,
                whatIsIt: "Gradle 데몬 실행 상태 및 로그 폴더",
                ifDeleted: "실행 중인 Gradle 빌드가 있을 때 지우면 충돌할 수 있습니다. 실행 중인 Gradle 빌드가 없을 때만 정리하세요.",
                usageHint: hint
            )
        }
        if lowerName == "gradle jdk 툴체인" || paths.contains(where: { $0.hasSuffix("/.gradle/jdks") }) {
            return ImpactDetail(
                level: .medium,
                whatIsIt: "Gradle이 프로젝트 빌드용으로 자동 내려받은 JDK 런타임 (~/.gradle/jdks)",
                ifDeleted: "지워도 프로젝트 손상은 없지만, 해당 Java 버전을 쓰는 Gradle 빌드 시 JDK를 다시 내려받습니다.",
                usageHint: hint
            )
        }
        if (lowerName == "gradle 캐시" || paths.contains(where: { $0.hasSuffix("/.gradle/caches") || $0.hasSuffix("/.gradle/wrapper/dists") })) && group.safety == .safe {
            return ImpactDetail(
                level: .low,
                whatIsIt: "Gradle 빌드 캐시 및 배포판 파일 (gradle.properties 설정 제외)",
                ifDeleted: "지워도 다음 빌드 때 자동으로 다시 받습니다. (첫 빌드만 잠시 느려짐)",
                usageHint: hint
            )
        }
        if lowerName == ".gradle" || paths.contains(where: { $0.hasSuffix("/.gradle") }) {
            return ImpactDetail(
                level: .medium,
                whatIsIt: "Gradle 캐시와 전역 설정(gradle.properties, init.d)이 함께 있는 폴더",
                ifDeleted: "루트 전체를 지우면 전역 설정이 사라질 수 있으니 caches 등 하위 캐시만 정리하세요.",
                usageHint: hint
            )
        }
        if lowerName == ".cache" || paths.contains(where: { $0.hasSuffix("/.cache") }) {
            return ImpactDetail(
                level: .medium,
                whatIsIt: "CLI·Python·AI 도구 공용 캐시 폴더 (~/.cache)",
                ifDeleted: "일반 임시 캐시 외에 Hugging Face 대용량 모델·로그인 토큰이나 브라우저 바이너리가 포함될 수 있으니 내부 하위 폴더를 확인한 뒤 정리하세요.",
                usageHint: hint
            )
        }
        if (lowerName == ".npm" || lowerName == "pip") && group.safety == .safe {
            return ImpactDetail(
                level: .low,
                whatIsIt: "개발 도구가 임시로 받아둔 파일",
                ifDeleted: "지워도 필요할 때 자동으로 다시 받습니다.",
                usageHint: hint
            )
        }
        if [".cargo", ".rustup"].contains(lowerName) {
            return ImpactDetail(
                level: .medium,
                whatIsIt: "Rust 컴파일러 툴체인 및 Cargo 패키지·바이너리 저장소 (\(group.name))",
                ifDeleted: "전체 삭제 시 cargo install로 설치한 CLI 도구(rg, fd 등)와 툴체인이 함께 지워집니다. 캐시만 비우려면 하위 registry/cache만 확인하세요.",
                usageHint: hint
            )
        }
        if [".pyenv", ".nvm", ".rbenv", ".sdkman", ".asdf", ".mise", ".volta"].contains(lowerName) {
            return ImpactDetail(
                level: .medium,
                whatIsIt: "프로그래밍 언어 버전 관리자 및 설치된 런타임 (\(group.name))",
                ifDeleted: "지우면 해당 도구로 설치한 언어 버전과 전역 패키지를 다시 설치해야 합니다.",
                usageHint: hint
            )
        }
        if [".uv", ".bun", ".pnpm-store", ".yarn", ".cocoapods", ".pub-cache", ".m2", ".ivy2", ".sbt"].contains(lowerName) {
            return ImpactDetail(
                level: .medium,
                whatIsIt: "패키지 매니저 로컬 저장소·전역 도구 및 다운로드 캐시 (\(group.name))",
                ifDeleted: "단순 캐시 외에 전역 설치 실행 파일이나 하드링크 패키지 저장소가 포함될 수 있으니 사용 여부를 확인 후 정리하세요.",
                usageHint: hint
            )
        }
        if lowerName == ".local" {
            return ImpactDetail(
                level: .medium,
                whatIsIt: "사용자 로컬 CLI 실행 파일 및 앱 데이터 폴더 (~/.local)",
                ifDeleted: "pipx·uv·Claude Code 등 CLI 도구의 실행 바이너리(bin)와 상태 데이터(share)가 포함될 수 있으니 내부를 확인 후 정리하세요.",
                usageHint: hint
            )
        }

        switch group.safety {
        case .safe:
            return ImpactDetail(
                level: .low,
                whatIsIt: "앱을 빨리 열려고 모아둔 임시 파일",
                ifDeleted: "지워도 고장 나지 않으며 필요하면 다시 생깁니다.",
                usageHint: hint
            )
        case .review:
            return ImpactDetail(
                level: .medium,
                whatIsIt: "앱의 설정이나 저장된 파일이 섞여 있는 폴더",
                ifDeleted: "안 쓰는 앱일 때만 정리하세요. 사용 중이면 데이터가 지워질 수 있습니다.",
                usageHint: hint
            )
        case .keep:
            return ImpactDetail(
                level: .high,
                whatIsIt: "시스템이나 앱이 꼭 필요로 하는 파일",
                ifDeleted: "직접 지우면 앱 오류나 시스템 문제가 생길 수 있습니다.",
                usageHint: hint
            )
        }
    }

    public static func entryNote(for entry: DiskEntry) -> String {
        let lower = entry.path.lowercased()
        if entry.kind == .brew {
            return "Homebrew 다운로드 캐시 또는 이전 버전 설치본 (정리 시 영구 삭제)"
        }
        if lower.hasSuffix("/library/android") {
            return "Android SDK 및 에뮬레이터 이미지 (system-images, emulator)"
        }
        if lower.hasSuffix("/.android/avd") {
            return "Android 가상 기기(AVD) 설정 및 디스크 이미지 (debug.keystore·adbkey 인증키 제외)"
        }
        if lower.hasSuffix("/.android/cache") {
            return "Android 빌드·도구 임시 캐시 (지워도 재생성)"
        }
        if lower.hasSuffix("/.android") {
            return "Android AVD 및 디버그 서명·ADB 인증키(debug.keystore, adbkey)가 함께 있는 폴더 — 루트 전체를 지우면 서명·페어링 키가 사라지니 avd·cache 하위만 정리하세요"
        }
        if lower.hasSuffix("/.lmstudio") {
            return "로컬 AI 모델 및 실행 환경 데이터 (.lmstudio)"
        }
        if lower.hasSuffix("/.ollama") {
            return "로컬 AI 모델 저장소 (.ollama)"
        }
        if lower.hasSuffix("/.omlx") {
            return "로컬 MLX AI 모델 저장소 (.omlx)"
        }
        if lower.hasSuffix("/.docker") {
            return "Docker CLI 설정·인증 및 플러그인 폴더 (config.json, buildx 등)"
        }
        if lower.contains("/library/containers/com.docker.docker") {
            return "Docker Desktop 컨테이너·이미지 가상 디스크(Docker.raw) 및 샌드박스 데이터"
        }
        if lower.hasSuffix("/library/developer/xcode/deriveddata") {
            return "Xcode 빌드 중간 산출물·인덱스 캐시 (지워도 다음 빌드 시 자동 재생성)"
        }
        if lower.hasSuffix("/library/developer/xcode/documentationcache") {
            return "Xcode 문서 캐시 (지워도 자동 재생성)"
        }
        if lower.hasSuffix("/library/developer/xcode/archives") {
            return "Xcode 배포·제출용 빌드 아카이브 및 dSYM 심볼"
        }
        if lower.hasSuffix("/library/developer/xcode/userdata") {
            return "Xcode 단축키·코드 스니펫·테마 등 사용자 설정 (보호됨)"
        }
        if lower.contains("/library/developer/xcode/") && lower.contains("devicesupport") {
            return "연결했던 실제 기기(iOS·watchOS 등) 디버그 심볼"
        }
        if lower.hasSuffix("/library/developer/coresimulator/caches") {
            return "CoreSimulator 임시 런타임 캐시 (지워도 재생성)"
        }
        if lower.hasSuffix("/library/developer/coresimulator/devices") {
            return "iOS·watchOS 시뮬레이터 가상 기기 및 설치 앱 데이터"
        }
        if lower.contains("/library/containers/") {
            return entry.safety == .keep
                ? "macOS 기본 샌드박스 앱 컨테이너 (보호됨)"
                : "샌드박스 앱 컨테이너 (앱 로컬 데이터·첨부파일·캐시 포함)"
        }
        if lower.contains("/library/group containers/") {
            return entry.safety == .keep
                ? "macOS 기본 앱 그룹 공유 컨테이너 — Notes·Safari 등 핵심 DB (보호됨)"
                : "앱 그룹 공유 컨테이너 (연동 앱 간 공유 데이터·설정)"
        }
        if lower.contains("/library/cloudstorage/") {
            return "클라우드 드라이브 로컬 동기화 캐시·파일 (클라우드 앱 내부 기능으로 관리 권장 · 보호됨)"
        }
        if lower.contains("/library/logs/") {
            return "앱·진단 로그 파일 (지워도 앱 동작에 영향 없음)"
        }
        if lower.contains("/library/saved application state/") {
            return "앱 마지막 창 위치·열린 상태 복원 데이터 (지워도 재생성)"
        }
        if lower.contains("/library/webkit/") || lower.contains("/library/httpstorages/") {
            return "앱 내장 웹뷰 로컬 저장소·쿠키·세션 데이터"
        }
        if lower == "/opt/homebrew" {
            return "현재 설치된 Homebrew 패키지·런타임 영역 (구버전 정리 대상 제외 · 보호됨)"
        }
        if lower.hasPrefix("/private/var/vm") {
            return "macOS 가상 메모리 스왑·슬립 이미지 (재부팅 시 macOS가 자동 관리 · 보호됨)"
        }
        if lower.hasPrefix("/private/var/folders") {
            return "macOS 사용자별 시스템 런타임 캐시·임시 파일 (재부팅 시 자동 정리 · 보호됨)"
        }
        if lower.hasPrefix("/system/library/assetsv2") || lower.hasPrefix("/system/library/preinstalledassetsv2") {
            return "Apple Intelligence·Siri 음성·시스템 온디맨드 자산 (macOS 관리 · 보호됨)"
        }
        if lower.hasPrefix("/library/") {
            return "모든 사용자 공용 macOS 라이브러리·개발자 런타임 (보호됨)"
        }
        if lower.hasPrefix("/private/var/") {
            return "macOS 시스템 데몬 데이터·로그·런타임 영역 (보호됨)"
        }
        if lower.hasSuffix("/.cargo") || lower.hasSuffix("/.rustup") {
            return "Rust 툴체인·설치 바이너리 및 크레이트 캐시"
        }
        if lower.hasSuffix("/.local") {
            return "사용자 CLI 실행 파일(bin) 및 로컬 공유 데이터(share)"
        }
        if lower.hasSuffix("/.uv") || lower.hasSuffix("/.bun") || lower.hasSuffix("/.pnpm-store") || lower.hasSuffix("/.yarn") || lower.hasSuffix("/.cocoapods") || lower.hasSuffix("/.m2") {
            return "패키지 매니저 로컬 저장소 및 다운로드 캐시"
        }
        if lower.hasSuffix("/.pyenv") || lower.hasSuffix("/.nvm") || lower.hasSuffix("/.rbenv") || lower.hasSuffix("/.sdkman") || lower.hasSuffix("/.asdf") || lower.hasSuffix("/.mise") || lower.hasSuffix("/.volta") {
            return "언어 버전 관리자 및 설치된 런타임 환경"
        }
        if lower.hasSuffix("/.orbstack") || lower.hasSuffix("/.colima") || lower.hasSuffix("/.lima") || lower.hasSuffix("/.minikube") {
            return "컨테이너·리눅스 가상머신 디스크 이미지 및 설정"
        }
        if lower.contains("/application support/claude") {
            return "Claude 작업 공간 (vm_bundles, Cache.noindex)"
        }
        if lower.hasSuffix("/.gradle/caches") {
            return "Gradle 빌드 캐시 (gradle.properties 설정 제외)"
        }
        if lower.hasSuffix("/.gradle/wrapper/dists") {
            return "Gradle Wrapper 배포판 캐시 (빌드 시 자동 재다운로드)"
        }
        if lower.hasSuffix("/.gradle/daemon") {
            return "Gradle 데몬 실행 상태 및 로그 — 실행 중인 Gradle 빌드가 없을 때만 정리"
        }
        if lower.hasSuffix("/.gradle/jdks") {
            return "Gradle 자동 다운로드 JDK 툴체인 런타임"
        }
        if lower.hasSuffix("/.gradle") {
            return "Gradle 루트 폴더 (gradle.properties·init.d 전역 설정 포함 — 하위 캐시만 정리 권장)"
        }
        if lower.hasSuffix("/.npm") {
            return "npm 패키지 다운로드 캐시"
        }
        if lower.hasSuffix("/.cache") {
            return "CLI·Python·AI 도구 공용 캐시 (Hugging Face 모델·토큰, 브라우저 바이너리 포함 가능 — 내부 확인 권장)"
        }
        switch entry.kind {
        case .cache: return "앱 임시 캐시 (지워도 재생성)"
        case .data: return "앱 설정·로컬 데이터"
        case .hidden: return "사용자 홈 숨김 폴더"
        case .brew: return "Homebrew 캐시 및 구버전 설치본"
        case .app: return "설치된 응용 프로그램"
        case .system: return "macOS 시스템 영역"
        }
    }

    public static func impactSummary(for group: MatchedGroup) -> String {
        let d = impactDetail(for: group)
        let base = "\(d.whatIsIt). \(d.ifDeleted)"
        if let hint = d.usageHint {
            return "\(base) (\(hint))"
        }
        return base
    }

    public static func buildGroups(
        entries: [DiskEntry],
        brewItems: [BrewItem],
        apps: [AppInfo]
    ) -> [MatchedGroup] {
        var bucket: [String: (name: String, app: AppInfo?, entries: [DiskEntry], isBrew: Bool)] = [:]

        if !brewItems.isEmpty {
            let brewEntries = brewItems.map {
                DiskEntry(
                    name: $0.name,
                    path: $0.path,
                    bytes: $0.bytes,
                    kind: .brew,
                    safety: .safe,
                    matchedAppName: "Homebrew",
                    matchTag: "설치 캐시"
                )
            }
            bucket["__brew__"] = ("Homebrew", nil, brewEntries, true)
        }

        for entry in entries {
            let key: String
            let label: String
            let matchedApp: AppInfo?
            let lowerPath = entry.path.lowercased()
            if let appName = entry.matchedAppName,
               let app = apps.first(where: { $0.name == appName }) {
                key = "app:\(app.id)"
                label = app.name
                matchedApp = app
            } else if entry.kind == .system {
                if lowerPath.hasSuffix("/opt/homebrew")
                    || lowerPath == "/usr/local/cellar"
                    || lowerPath == "/usr/local/caskroom"
                    || lowerPath == "/usr/local/homebrew" {
                    key = "tool:homebrew-installed"
                    label = "Homebrew 설치 패키지"
                } else if lowerPath.hasPrefix("/opt/") || lowerPath.hasPrefix("/usr/local/") {
                    key = "system:unix-tools"
                    label = "로컬 시스템 도구 (/opt · /usr/local)"
                } else if entry.name.hasPrefix("/Library/") || lowerPath.hasPrefix("/library/") {
                    key = "system:macos-library"
                    label = "macOS 공용 라이브러리 (/Library)"
                } else {
                    key = "system:macos-system"
                    label = "macOS 시스템 영역 (/private/var · Assets)"
                }
                matchedApp = nil
            } else if lowerPath.hasSuffix("/.gradle/caches") || lowerPath.hasSuffix("/.gradle/wrapper/dists") || lowerPath.hasSuffix("/.gradle/wrapper") {
                key = "tool:gradle-cache"
                label = "Gradle 캐시"
                matchedApp = nil
            } else if lowerPath.hasSuffix("/.gradle/daemon") {
                key = "tool:gradle-daemon"
                label = "Gradle 데몬"
                matchedApp = nil
            } else if lowerPath.hasSuffix("/.gradle/jdks") {
                key = "tool:gradle-jdks"
                label = "Gradle JDK 툴체인"
                matchedApp = nil
            } else if lowerPath.hasSuffix("/library/developer/xcode/deriveddata")
                || lowerPath.hasSuffix("/library/developer/xcode/documentationcache")
                || lowerPath.hasSuffix("/library/developer/coresimulator/caches") {
                key = "tool:xcode-cache"
                label = "Xcode 빌드 캐시"
                matchedApp = nil
            } else if lowerPath.contains("/library/developer/") {
                key = "tool:xcode-data"
                label = "Xcode 개발 데이터"
                matchedApp = nil
            } else if lowerPath.contains("/library/cloudstorage/") {
                key = "system:cloud-storage"
                label = "클라우드 스토리지 (CloudStorage)"
                matchedApp = nil
            } else if entry.safety == .keep && lowerPath.contains("/library/") {
                key = "system:apple-user-library"
                label = "macOS 기본 서비스 (~/Library)"
                matchedApp = nil
            } else {
                key = "folder:\(entry.name.lowercased())"
                label = entry.name
                matchedApp = nil
            }
            var cur = bucket[key] ?? (label, matchedApp, [], false)
            cur.entries.append(entry)
            bucket[key] = cur
        }

        return bucket.map { key, val in
            let safety: SafetyLevel
            if val.isBrew {
                safety = .safe
            } else if val.entries.contains(where: { $0.safety == .keep }) {
                safety = .keep
            } else if val.entries.allSatisfy({ $0.safety == .safe && !$0.isPartial }) {
                safety = .safe
            } else {
                safety = .review
            }

            return MatchedGroup(
                id: key,
                name: val.name,
                safety: safety,
                appPath: val.app?.path,
                bundleId: val.app?.bundleId,
                lastUsedDate: val.app?.lastUsedDate,
                useCount: val.app?.useCount,
                entries: val.entries,
                isBrewGroup: val.isBrew
            )
        }
        .sorted { $0.totalBytes > $1.totalBytes }
    }
}

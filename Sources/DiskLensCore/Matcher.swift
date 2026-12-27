import Foundation

public enum DiskMatcher {
    private static let knownAliases: [String: [String]] = [
        "google chrome": ["com.google.chrome", "google chrome"],
        "chrome": ["com.google.chrome", "google chrome"],
        "google drive": ["com.google.drivefs", "google drive"],
        "drivefs": ["com.google.drivefs", "google drive"],
        "code": ["com.microsoft.vscode", "visual studio code"],
        "vscode": ["com.microsoft.vscode", "visual studio code"],
        "android": ["com.google.android.studio", "android studio"],
        ".android": ["com.google.android.studio", "android studio"],
        "claude": ["com.anthropic.claudefordesktop", "claude"],
        ".lmstudio": ["ai.elementlabs.lmstudio", "lm studio"],
        "lm studio": ["ai.elementlabs.lmstudio", "lm studio"],
        ".docker": ["com.docker.docker", "docker", "docker desktop"],
        "docker": ["com.docker.docker", "docker", "docker desktop"],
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
        "/applications",
        "/library/keychains",
        "/opt/homebrew",
    ]

    private static let protectedHomeSubtrees = [
        // 인증·키·전역 설정
        "/library/keychains",
        "/library/preferences",
        "/library/accounts",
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
        // 사용자 원본 문서·미디어·클라우드·메시지·앱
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
        "/library/application support/mobilesync",
    ]

    private static let protectedExactSystemPaths: Set<String> = [
        "/",
        "/library",
        "/users",
        "/volumes",
    ]

    private static let protectedExactHomeSubpaths = [
        "",
        "/library",
        "/library/application support",
        "/library/caches",
        "/library/containers",
        "/library/group containers",
        "/downloads",
        "/.android",
        "/.gradle",
        "/.docker",
    ]

    public static func isProtected(path: String, homeDirectory: String = NSHomeDirectory()) -> Bool {
        let normalizedHome = (homeDirectory as NSString).standardizingPath.lowercased()
        let standardized = (path as NSString).standardizingPath
        let resolved = URL(fileURLWithPath: standardized).resolvingSymlinksInPath().path
        let candidates = Set([standardized.lowercased(), resolved.lowercased()])

        for candidate in candidates {
            if protectedExactSystemPaths.contains(candidate) { return true }
            for sub in protectedExactHomeSubpaths {
                if candidate == normalizedHome + sub { return true }
            }
            for prefix in protectedSubtreePrefixes {
                if candidate == prefix || candidate.hasPrefix(prefix + "/") { return true }
            }
            for sub in protectedHomeSubtrees {
                let full = normalizedHome + sub
                if candidate == full || candidate.hasPrefix(full + "/") { return true }
            }
        }
        return false
    }

    public static func matchApp(
        forFolderName folderName: String,
        folderPath: String,
        apps: [AppInfo],
        appsSubfolderNames: [String] = []
    ) -> (app: AppInfo, tag: String)? {
        let lowerName = folderName.lowercased()

        // 1. Subfolder under apps/ (e.g., ~/.lmstudio/apps/<app> -> <App>.app)
        for sub in appsSubfolderNames {
            let subLower = sub.lowercased()
            if let hit = apps.first(where: { $0.name.lowercased() == subLower || ($0.bundleId?.lowercased().contains(subLower) ?? false) }) {
                return (hit, "apps/\(sub)")
            }
        }

        // 2. Exact bundle ID match (and dot-boundary helper bundle ID match)
        if let hit = apps.first(where: { $0.bundleId?.lowercased() == lowerName }) {
            return (hit, "번들 ID")
        }

        if isReverseDomainIdentifier(lowerName) {
            if let hit = apps.first(where: {
                guard let bid = $0.bundleId?.lowercased(), !bid.isEmpty else { return false }
                return lowerName.hasPrefix(bid + ".")
            }) {
                return (hit, "번들 ID")
            }
            return nil
        }

        // 3. Exact app name match
        if let hit = apps.first(where: { $0.name.lowercased() == lowerName }) {
            return (hit, "앱 이름")
        }

        // 4. Known alias map
        for (key, targets) in knownAliases {
            let matchesKey = lowerName == key || (key.count >= 5 && containsWholePhrase(lowerName, phrase: key))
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

        // 5. Bundle ID last-segment exact match or whole-phrase app name match (min 4 chars)
        if lowerName.count >= 4 {
            if !genericBundleTails.contains(lowerName),
               let hit = apps.first(where: {
                   let tail = $0.bundleId?.split(separator: ".").last.map(String.init)?.lowercased()
                   return tail == lowerName
               }) {
                return (hit, "번들 ID")
            }
            if let hit = apps.first(where: {
                let appLower = $0.name.lowercased()
                return appLower.count >= 4 && containsWholePhrase(lowerName, phrase: appLower)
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
        isPartial: Bool = false
    ) -> SafetyLevel {
        let lower = name.lowercased()
        let base: SafetyLevel
        if kind == .brew {
            base = .safe
        } else if kind == .system {
            base = .keep
        } else if (lower == "homebrew" || lower == "pip") && kind == .cache {
            base = .safe
        } else if lower == ".npm" && (kind == .hidden || kind == .cache) {
            base = .safe
        } else if lower == ".gradle" {
            base = kind == .cache ? .safe : .review
        } else if kind == .cache {
            base = lower.contains("apple.") ? .keep : .safe
        } else if lower == ".lmstudio" || lower == ".ollama" {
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

        if lowerName.contains("lm studio") || lowerName.contains("lmstudio") || lowerName.contains("ollama")
            || paths.contains(where: { $0.contains(".lmstudio") || $0.contains(".ollama") }) {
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
        if lowerName.contains("docker") || paths.contains(where: { $0.contains(".docker") }) {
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
                whatIsIt: "Docker 앱 설정·CLI 인증 및 로컬 지원 파일",
                ifDeleted: "지우면 Docker 앱 설정이나 레지스트리 인증(config.json)·플러그인이 초기화될 수 있습니다. 대용량 컨테이너·이미지 정리는 Docker 앱 내 정리 기능(또는 ~/Library/Containers/com.docker.docker 확인)을 권장합니다.",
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
        if lower.hasSuffix("/.docker") {
            return "Docker CLI 설정·인증 및 플러그인 폴더 (config.json, buildx 등)"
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
            } else if lowerPath.hasSuffix("/.gradle/caches") || lowerPath.hasSuffix("/.gradle/wrapper/dists") {
                key = "tool:gradle-cache"
                label = "Gradle 캐시"
                matchedApp = nil
            } else if lowerPath.hasSuffix("/.gradle/daemon") {
                key = "tool:gradle-daemon"
                label = "Gradle 데몬"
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

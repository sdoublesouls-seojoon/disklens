import Foundation

public enum FixtureData {
    public static func sampleSnapshot() -> ScanSnapshot {
        let now = Date()
        let daysAgo: (Int) -> Date = { Calendar.current.date(byAdding: .day, value: -$0, to: now) ?? now }
        let gb: (Double) -> Int64 = { Int64($0 * 1_000_000_000) }
        let mb: (Double) -> Int64 = { Int64($0 * 1_000_000) }

        let apps: [AppInfo] = [
            AppInfo(name: "Xcode", path: "/Applications/Xcode.app", bundleId: "com.apple.dt.Xcode", bytes: gb(4.06), lastUsedDate: daysAgo(3), useCount: 18),
            AppInfo(name: "LM Studio", path: "/Applications/LM Studio.app", bundleId: "ai.elementlabs.lmstudio", bytes: gb(0.81), lastUsedDate: daysAgo(2), useCount: 9),
            AppInfo(name: "Claude", path: "/Applications/Claude.app", bundleId: "com.anthropic.claudefordesktop", bytes: gb(0.71), lastUsedDate: daysAgo(0), useCount: 142),
            AppInfo(name: "Google Chrome", path: "/Applications/Google Chrome.app", bundleId: "com.google.Chrome", bytes: gb(1.25), lastUsedDate: daysAgo(0), useCount: 210),
            AppInfo(name: "Docker", path: "/Applications/Docker.app", bundleId: "com.docker.docker", bytes: gb(2.1), lastUsedDate: daysAgo(5), useCount: 34),
        ]

        let brewItems: [BrewItem] = [
            BrewItem(name: "example-editor--1.0.dmg", path: "/tmp/fixture/brew/example-editor.dmg", bytes: mb(640)),
            BrewItem(name: "example-tool--2.1.zip", path: "/tmp/fixture/brew/example-tool.zip", bytes: mb(420)),
            BrewItem(name: "example-browser--3.0.dmg", path: "/tmp/fixture/brew/example-browser.dmg", bytes: mb(290)),
        ]

        let entries: [DiskEntry] = [
            DiskEntry(name: "Xcode DerivedData", path: "/tmp/fixture/Library/Developer/Xcode/DerivedData", bytes: gb(12.6), kind: .cache, safety: .safe, lastModified: daysAgo(3), matchedAppName: "Xcode", matchTag: "Xcode 개발 도구"),
            DiskEntry(name: "iOS·watchOS 시뮬레이터 기기", path: "/tmp/fixture/Library/Developer/CoreSimulator/Devices", bytes: gb(8.2), kind: .data, safety: .review, lastModified: daysAgo(7), matchedAppName: "Xcode", matchTag: "Xcode 개발 도구"),
            DiskEntry(name: "com.docker.docker", path: "/tmp/fixture/Library/Containers/com.docker.docker", bytes: gb(18.4), kind: .data, safety: .review, lastModified: daysAgo(5), matchedAppName: "Docker", matchTag: "번들 ID"),
            DiskEntry(name: ".docker", path: "/tmp/fixture/.docker", bytes: mb(48), kind: .hidden, safety: .review, lastModified: daysAgo(5), matchedAppName: "Docker", matchTag: "별칭"),
            DiskEntry(name: "Android SDK", path: "/tmp/fixture/Library/Android", bytes: gb(14.0), kind: .data, safety: .review, lastModified: daysAgo(15), matchedAppName: nil, matchTag: "에뮬레이터"),
            DiskEntry(name: "Android 가상 기기(AVD)", path: "/tmp/fixture/.android/avd", bytes: gb(9.7), kind: .data, safety: .review, lastModified: daysAgo(15), matchedAppName: nil, matchTag: "AVD 이미지"),
            DiskEntry(name: ".lmstudio", path: "/tmp/fixture/.lmstudio", bytes: gb(11.0), kind: .hidden, safety: .keep, lastModified: daysAgo(2), matchedAppName: "LM Studio", matchTag: "별칭"),
            DiskEntry(name: "Claude", path: "/tmp/fixture/Library/Application Support/Claude", bytes: gb(9.4), kind: .data, safety: .review, lastModified: daysAgo(0), matchedAppName: "Claude", matchTag: "앱 이름"),
            DiskEntry(name: "Google Chrome", path: "/tmp/fixture/Library/Application Support/Google/Chrome", bytes: gb(3.1), kind: .data, safety: .review, lastModified: daysAgo(0), matchedAppName: "Google Chrome", matchTag: "앱 이름"),
            DiskEntry(name: "com.google.Chrome", path: "/tmp/fixture/Library/Caches/com.google.Chrome", bytes: gb(2.3), kind: .cache, safety: .safe, lastModified: daysAgo(0), matchedAppName: "Google Chrome", matchTag: "번들 ID"),
            DiskEntry(name: "Gradle 캐시", path: "/tmp/fixture/.gradle/caches", bytes: gb(3.5), kind: .cache, safety: .safe, lastModified: daysAgo(15), matchedAppName: nil, matchTag: "빌드 캐시"),
            DiskEntry(name: "Gradle Wrapper 배포판", path: "/tmp/fixture/.gradle/wrapper/dists", bytes: gb(1.2), kind: .cache, safety: .safe, lastModified: daysAgo(15), matchedAppName: nil, matchTag: "빌드 캐시"),
            DiskEntry(name: ".cache", path: "/tmp/fixture/.cache", bytes: gb(2.8), kind: .hidden, safety: .review, lastModified: daysAgo(4), matchedAppName: nil, matchTag: "숨김 폴더"),
            DiskEntry(name: ".npm", path: "/tmp/fixture/.npm", bytes: gb(1.0), kind: .hidden, safety: .safe, lastModified: daysAgo(10), matchedAppName: nil, matchTag: "숨김 폴더"),
            DiskEntry(name: "/private/var/folders", path: "/private/var/folders", bytes: gb(3.5), kind: .system, safety: .keep, lastModified: daysAgo(0), matchedAppName: nil, matchTag: "시스템 런타임·캐시"),
        ]

        let groups = DiskMatcher.buildGroups(entries: entries, brewItems: brewItems, apps: apps)
        return ScanSnapshot(
            scannedAt: now,
            volumeTotalBytes: gb(2000),
            volumeFreeBytes: gb(1340),
            brewItems: brewItems,
            apps: apps,
            groups: groups,
            unmappedEntries: entries.filter { $0.matchedAppName == nil }
        )
    }
}

import Foundation
import Testing
@testable import DiskLensCore

@Suite("DiskLensCore Tests")
struct DiskLensCoreTests {
    @Test("dynamic apps/ subfolder matching links hidden folder to installed app")
    func appsSubfolderDynamicMatch() {
        let apps = [
            AppInfo(name: "LocalRunner", path: "/Applications/LocalRunner.app", bundleId: "org.example.localrunner", bytes: 800_000_000),
            AppInfo(name: "Claude", path: "/Applications/Claude.app", bundleId: "com.anthropic.claudefordesktop", bytes: 700_000_000),
        ]

        let match = DiskMatcher.matchApp(
            forFolderName: ".lmstudio",
            folderPath: "/Users/test/.lmstudio",
            apps: apps,
            appsSubfolderNames: ["localrunner"]
        )
        #expect(match?.app.name == "LocalRunner")
        #expect(match?.tag == "apps/localrunner")

        let safety = DiskMatcher.classifySafety(name: ".lmstudio", kind: .hidden, matchedApp: match?.app)
        #expect(safety == .keep)
    }

    @Test("known aliases match common macOS and developer apps without vendor or prefix false positives")
    func knownAliasAndBundleMatchingAccuracy() {
        let apps = [
            AppInfo(name: "Google Chrome", path: "/Applications/Google Chrome.app", bundleId: "com.google.Chrome", bytes: 1_200_000_000),
            AppInfo(name: "Visual Studio Code", path: "/Applications/Visual Studio Code.app", bundleId: "com.microsoft.VSCode", bytes: 500_000_000),
            AppInfo(name: "Docker", path: "/Applications/Docker.app", bundleId: "com.docker.docker", bytes: 2_000_000_000),
            AppInfo(name: "Ollama", path: "/Applications/Ollama.app", bundleId: "com.electron.ollama", bytes: 300_000_000),
            AppInfo(name: "LM Studio", path: "/Applications/LM Studio.app", bundleId: "ai.elementlabs.lmstudio", bytes: 900_000_000),
        ]

        #expect(DiskMatcher.matchApp(forFolderName: "com.google.drivefs", folderPath: "/Users/test/Library/Application Support/com.google.drivefs", apps: apps) == nil)
        #expect(DiskMatcher.matchApp(forFolderName: "com.google.Keystone", folderPath: "/Users/test/Library/Caches/com.google.Keystone", apps: apps) == nil)
        #expect(DiskMatcher.matchApp(forFolderName: "Google Drive", folderPath: "/Users/test/Library/Application Support/Google Drive", apps: apps) == nil)
        #expect(DiskMatcher.matchApp(forFolderName: "GoogleUpdater", folderPath: "/Users/test/Library/Caches/GoogleUpdater", apps: apps) == nil)
        #expect(DiskMatcher.matchApp(forFolderName: "Google", folderPath: "/Users/test/Library/Caches/Google", apps: apps) == nil)
        #expect(DiskMatcher.matchApp(forFolderName: "ChromeDriver", folderPath: "/Users/test/Library/Caches/ChromeDriver", apps: apps) == nil)
        #expect(DiskMatcher.matchApp(forFolderName: "chromedriver", folderPath: "/Users/test/Library/Caches/chromedriver", apps: apps) == nil)
        #expect(DiskMatcher.matchApp(forFolderName: "chromedriver_mac64", folderPath: "/Users/test/Library/Caches/chromedriver_mac64", apps: apps) == nil)

        let chromeExact = DiskMatcher.matchApp(forFolderName: "com.google.chrome", folderPath: "/Users/test/Library/Caches/com.google.chrome", apps: apps)
        #expect(chromeExact?.app.name == "Google Chrome")
        #expect(chromeExact?.tag == "번들 ID")

        let chromeHelper = DiskMatcher.matchApp(forFolderName: "com.google.chrome.helper", folderPath: "/Users/test/Library/Caches/com.google.chrome.helper", apps: apps)
        #expect(chromeHelper?.app.name == "Google Chrome")
        #expect(chromeHelper?.tag == "번들 ID")

        let chromeName = DiskMatcher.matchApp(forFolderName: "Google Chrome", folderPath: "/Users/test/Library/Application Support/Google Chrome", apps: apps)
        #expect(chromeName?.app.name == "Google Chrome")

        let chromeCache = DiskMatcher.matchApp(forFolderName: "chrome-cache", folderPath: "/Users/test/Library/Caches/chrome-cache", apps: apps)
        #expect(chromeCache?.app.name == "Google Chrome")

        let vscode = DiskMatcher.matchApp(forFolderName: "Code", folderPath: "/Users/test/Library/Application Support/Code", apps: apps)
        #expect(vscode?.app.name == "Visual Studio Code")

        let xcode = DiskMatcher.matchApp(forFolderName: "Xcode", folderPath: "/Users/test/Library/Caches/Xcode", apps: apps)
        #expect(xcode == nil)

        let docker = DiskMatcher.matchApp(forFolderName: ".docker", folderPath: "/Users/test/.docker", apps: apps)
        #expect(docker?.app.name == "Docker")

        let ollama = DiskMatcher.matchApp(forFolderName: ".ollama", folderPath: "/Users/test/.ollama", apps: apps)
        #expect(ollama?.app.name == "Ollama")
        #expect(DiskMatcher.classifySafety(name: ".ollama", kind: .hidden, matchedApp: ollama?.app) == .keep)

        let lmstudio = DiskMatcher.matchApp(forFolderName: ".lmstudio", folderPath: "/Users/test/.lmstudio", apps: apps)
        #expect(lmstudio?.app.name == "LM Studio")
    }

    @Test("brew cleanup parser extracts all cleanup.rb dry-run formats cleanly")
    func brewCleanupParser() {
        let sample = """
        Warning: Refusing to load untrusted tap.
        Would remove: /Users/test/Library/Caches/Homebrew/Cask/foo--1.0.dmg (512.5MB)
        Would remove: /Users/test/Library/Caches/Homebrew/Cask/bar--2.0.zip (1.2 GB)
        Would remove: /Users/test/Library/Caches/Homebrew/downloads/dir-multi (1,234 files, 45.6MB)
        Would remove: /Users/test/Library/Caches/Homebrew/downloads/dir-comma-size (1,234 files, 1,024.5 MB)
        Would remove: /Users/test/Library/Caches/Homebrew/downloads/dir-one (1 file, 500KB)
        Would remove: /Users/test/Library/Caches/Homebrew/downloads/huge-cache (2 files, 1.5TB)
        Would remove: /Users/test/Library/Caches/Homebrew/Cask/tiny.txt (256B)
        Would prune: /Users/test/Library/Caches/Homebrew/stale-link
        Would prune 3 files from: /tmp/fixture
        Would prune 1,234 files from: /tmp/go-cache
        Would remove (broken link): /tmp/link
        Would remove (empty directory): /tmp/folder
        Would remove: /tmp/empty-abv ()
        Pruned 3 symbolic links and 1 directory from /opt/homebrew
        """
        let items = DiskScanner.parseBrewCleanupOutput(sample)
        #expect(items.count == 13)
        #expect(items[0].name == "huge-cache")
        #expect(items[0].bytes == 1_500_000_000_000)
        #expect(items[1].name == "bar--2.0.zip")
        #expect(items[1].bytes == 1_200_000_000)
        #expect(items[2].name == "dir-comma-size")
        #expect(items[2].bytes == 1_024_500_000)
        #expect(items[3].name == "foo--1.0.dmg")
        #expect(items[3].bytes == 512_500_000)
        #expect(items[4].name == "dir-multi")
        #expect(items[4].bytes == 45_600_000)
        #expect(items[5].name == "dir-one")
        #expect(items[5].bytes == 500_000)
        #expect(items[6].name == "tiny.txt")
        #expect(items[6].bytes == 256)

        let zeroBytePaths = Set(items.filter { $0.bytes == 0 }.map(\.path))
        #expect(zeroBytePaths == [
            "/Users/test/Library/Caches/Homebrew/stale-link",
            "/tmp/empty-abv",
            "/tmp/fixture",
            "/tmp/folder",
            "/tmp/go-cache",
            "/tmp/link",
        ])
        #expect(items.first { $0.path == "/tmp/empty-abv" }?.name == "empty-abv")
        #expect(items.first { $0.path == "/tmp/go-cache" }?.name == "go-cache")
        #expect(items.first { $0.path == "/tmp/link" }?.name == "link")
        #expect(items.first { $0.path == "/tmp/folder" }?.name == "folder")
    }

    @Test("performBrewClean distinguishes post-preview failure from cleanup failure")
    func performBrewCleanOutcomes() throws {
        var previewCalls = 0
        let normal = try DiskScanner.performBrewClean(
            preview: {
                previewCalls += 1
                if previewCalls == 1 {
                    return [
                        BrewItem(name: "a.dmg", path: "/tmp/a.dmg", bytes: 500_000_000),
                        BrewItem(name: "b.zip", path: "/tmp/b.zip", bytes: 200_000_000),
                    ]
                }
                return []
            },
            clean: {
                "Removing: /tmp/a.dmg (500MB)\nRemoving: /tmp/b.zip (200MB)\n"
            }
        )
        #expect(normal.changed == true)
        #expect(normal.removedCount == 2)
        #expect(normal.reclaimedBytes == 700_000_000)
        #expect(normal.warning == nil)

        var postFailCalls = 0
        let postFail = try DiskScanner.performBrewClean(
            preview: {
                postFailCalls += 1
                if postFailCalls == 1 {
                    return [BrewItem(name: "a.dmg", path: "/tmp/a.dmg", bytes: 500_000_000)]
                }
                throw DiskLensError.commandFailed("post-check timeout")
            },
            clean: {
                "Removing: /tmp/a.dmg (500MB)\n"
            }
        )
        #expect(postFail.changed == true)
        #expect(postFail.removedCount == 1)
        #expect(postFail.reclaimedBytes == 500_000_000)
        #expect(postFail.warning?.contains("post-check timeout") == true)

        #expect(throws: DiskLensError.self) {
            _ = try DiskScanner.performBrewClean(
                preview: { [BrewItem(name: "a.dmg", path: "/tmp/a.dmg", bytes: 100)] },
                clean: { throw DiskLensError.commandFailed("brew cleanup failed") }
            )
        }
    }

    @Test("brewPreviewThrowing surfaces failure and scan records brewWarning")
    func brewPreviewFailureHandling() throws {
        let fm = FileManager.default
        let tmpDir = fm.temporaryDirectory.appendingPathComponent("disklens-fakebrew-\(UUID().uuidString)")
        try fm.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: tmpDir) }

        let fakeBrew = tmpDir.appendingPathComponent("fake-brew.sh")
        try "#!/bin/sh\necho 'simulated brew failure' >&2\nexit 1\n".write(to: fakeBrew, atomically: true, encoding: .utf8)
        try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: fakeBrew.path)

        do {
            _ = try DiskScanner.brewPreviewThrowing(brewPath: fakeBrew.path)
            Issue.record("Expected DiskLensError.commandFailed")
        } catch let err as DiskLensError {
            #expect(err.code == "command_failed")
            #expect(err.localizedDescription.contains("simulated brew failure"))
        }

        let snap = DiskScanner.scan(
            homeDirectory: tmpDir.path,
            includeApplications: false,
            includeBrew: true,
            brewExecutablePath: fakeBrew.path
        )
        #expect(snap.brewItems.isEmpty)
        #expect(snap.brewWarning?.contains("simulated brew failure") == true)
    }

    @Test("pip safety depends on kind and ~/.cache is review (excluded from safeReclaimableBytes)")
    func pipAndDotCacheSafety() {
        #expect(DiskMatcher.classifySafety(name: "pip", kind: .cache, matchedApp: nil) == .safe)
        #expect(DiskMatcher.classifySafety(name: "pip", kind: .data, matchedApp: nil) == .review)
        #expect(DiskMatcher.classifySafety(name: "Homebrew", kind: .cache, matchedApp: nil) == .safe)
        #expect(DiskMatcher.classifySafety(name: "Homebrew", kind: .data, matchedApp: nil) == .review)

        #expect(DiskMatcher.classifySafety(name: ".npm", kind: .hidden, matchedApp: nil) == .safe)
        let dotCacheSafety = DiskMatcher.classifySafety(name: ".cache", kind: .hidden, matchedApp: nil)
        #expect(dotCacheSafety == .review)

        let cacheEntry = DiskEntry(name: ".cache", path: "/Users/test/.cache", bytes: 2_800_000_000, kind: .hidden, safety: dotCacheSafety)
        let groups = DiskMatcher.buildGroups(entries: [cacheEntry], brewItems: [], apps: [])
        let snap = ScanSnapshot(volumeTotalBytes: 10_000_000_000, volumeFreeBytes: 5_000_000_000, brewItems: [], apps: [], groups: groups)
        #expect(groups[0].safety == .review)
        #expect(snap.safeReclaimableBytes == 0)

        let impact = DiskMatcher.impactDetail(for: groups[0])
        #expect(impact.level == .medium)
        #expect(impact.ifDeleted.contains("Hugging Face"))
    }

    @Test("partial scan folders downgrade safe to review and are excluded from safeReclaimableBytes")
    func partialScanDowngradesSafety() {
        #expect(DiskMatcher.classifySafety(name: "SomeCache", kind: .cache, matchedApp: nil, isPartial: false) == .safe)
        #expect(DiskMatcher.classifySafety(name: "SomeCache", kind: .cache, matchedApp: nil, isPartial: true) == .review)
        #expect(DiskMatcher.classifySafety(name: ".lmstudio", kind: .hidden, matchedApp: nil, isPartial: true) == .keep)

        let partialEntry = DiskEntry(
            name: "PartialCache",
            path: "/Users/test/Library/Caches/PartialCache",
            bytes: 200_000_000,
            kind: .cache,
            safety: .safe,
            isPartial: true
        )
        let groups = DiskMatcher.buildGroups(entries: [partialEntry], brewItems: [], apps: [])
        #expect(groups.count == 1)
        #expect(groups[0].safety == .review)

        let snap = ScanSnapshot(volumeTotalBytes: 1_000_000_000, volumeFreeBytes: 500_000_000, brewItems: [], apps: [], groups: groups)
        #expect(snap.safeReclaimableBytes == 0)
    }

    @Test("android and gradle roots are protected while safe/review subpaths are accurately classified")
    func androidAndGradleSubpathSafety() {
        let home = "/Users/test"

        // .android root & signing/auth keys are protected; avd & cache subpaths are allowed
        #expect(DiskMatcher.isProtected(path: "\(home)/.android", homeDirectory: home))
        #expect(DiskMatcher.isProtected(path: "\(home)/.android/debug.keystore", homeDirectory: home))
        #expect(DiskMatcher.isProtected(path: "\(home)/.android/adbkey", homeDirectory: home))
        #expect(DiskMatcher.isProtected(path: "\(home)/.android/adbkey.pub", homeDirectory: home))
        #expect(!DiskMatcher.isProtected(path: "\(home)/.android/avd", homeDirectory: home))
        #expect(!DiskMatcher.isProtected(path: "\(home)/.android/cache", homeDirectory: home))

        let avdSafety = DiskMatcher.classifySafety(name: "avd", kind: .data, matchedApp: nil)
        let androidCacheSafety = DiskMatcher.classifySafety(name: "cache", kind: .cache, matchedApp: nil)
        #expect(avdSafety == .review)
        #expect(androidCacheSafety == .safe)

        let avdEntry = DiskEntry(name: "Android 가상 기기(AVD)", path: "\(home)/.android/avd", bytes: 500_000_000, kind: .data, safety: avdSafety)
        #expect(DiskMatcher.entryNote(for: avdEntry).contains("debug.keystore"))
        let androidRootEntry = DiskEntry(name: ".android", path: "\(home)/.android", bytes: 500_000_000, kind: .hidden, safety: .review)
        #expect(DiskMatcher.entryNote(for: androidRootEntry).contains("debug.keystore"))

        // .gradle root & global config are protected; caches/wrapper/dists are allowed
        #expect(DiskMatcher.isProtected(path: "\(home)/.gradle", homeDirectory: home))
        #expect(DiskMatcher.isProtected(path: "\(home)/.gradle/gradle.properties", homeDirectory: home))
        #expect(DiskMatcher.isProtected(path: "\(home)/.gradle/init.d/custom.gradle", homeDirectory: home))
        #expect(!DiskMatcher.isProtected(path: "\(home)/.gradle/caches", homeDirectory: home))
        #expect(!DiskMatcher.isProtected(path: "\(home)/.gradle/wrapper/dists", homeDirectory: home))

        let rootSafety = DiskMatcher.classifySafety(name: ".gradle", kind: .hidden, matchedApp: nil)
        let cachesSafety = DiskMatcher.classifySafety(name: "caches", kind: .cache, matchedApp: nil)
        let distsSafety = DiskMatcher.classifySafety(name: "dists", kind: .cache, matchedApp: nil)
        let daemonSafety = DiskMatcher.classifySafety(name: "daemon", kind: .data, matchedApp: nil)
        #expect(rootSafety == .review)
        #expect(cachesSafety == .safe)
        #expect(distsSafety == .safe)
        #expect(daemonSafety == .review)

        let entries = [
            DiskEntry(name: "Gradle 캐시", path: "\(home)/.gradle/caches", bytes: 500_000_000, kind: .cache, safety: cachesSafety),
            DiskEntry(name: "Gradle Wrapper 배포판", path: "\(home)/.gradle/wrapper/dists", bytes: 200_000_000, kind: .cache, safety: distsSafety),
            DiskEntry(name: "Gradle 데몬", path: "\(home)/.gradle/daemon", bytes: 100_000_000, kind: .data, safety: daemonSafety),
        ]
        let groups = DiskMatcher.buildGroups(entries: entries, brewItems: [], apps: [])
        #expect(groups.count == 2)

        let cacheGroup = groups.first { $0.name == "Gradle 캐시" }
        let daemonGroup = groups.first { $0.name == "Gradle 데몬" }
        #expect(cacheGroup?.safety == .safe)
        #expect(cacheGroup?.totalBytes == 700_000_000)
        #expect(daemonGroup?.safety == .review)
        #expect(daemonGroup?.totalBytes == 100_000_000)

        let cacheImpact = DiskMatcher.impactDetail(for: cacheGroup!)
        #expect(cacheImpact.level == .low)
        #expect(cacheImpact.whatIsIt.contains("gradle.properties 설정 제외"))

        let daemonImpact = DiskMatcher.impactDetail(for: daemonGroup!)
        #expect(daemonImpact.level == .medium)
        #expect(daemonImpact.ifDeleted.contains("실행 중인 Gradle 빌드"))
    }

    @Test("CLIParser rejects unknown, duplicate, relative-path, missing-value, and positional arguments")
    func cliParserStrictValidation() throws {
        #expect(try CLIParser.parse(["--help"]) == .help)
        #expect(try CLIParser.parse(["-h"]) == .help)
        #expect(try CLIParser.parse(["--version"]) == .version)
        #expect(try CLIParser.parse(["scan"]) == .scan(fixture: false))
        #expect(try CLIParser.parse(["scan", "--fixture"]) == .scan(fixture: true))
        #expect(try CLIParser.parse(["brew-preview"]) == .brewPreview(fixture: false))
        #expect(try CLIParser.parse(["brew-preview", "--fixture"]) == .brewPreview(fixture: true))
        #expect(try CLIParser.parse(["brew-clean", "--confirm", "yes"]) == .brewClean(fixture: false))
        #expect(try CLIParser.parse(["brew-clean", "--confirm", "yes", "--fixture"]) == .brewClean(fixture: true))
        #expect(try CLIParser.parse(["trash", "--path", "/tmp/a", "--confirm", "yes"]) == .trash(path: "/tmp/a"))

        for invalidArgs in [
            ["trash", "--path", "relative/path", "--confirm", "yes"],
            ["trash", "--path", "/tmp/a", "--confirm", "yes", "--dry-run"],
            ["trash", "--path", "/tmp/a", "--confirm", "yes", "--fixture"],
            ["trash", "--path", "--confirm", "yes"],
            ["trash", "--path", "", "--confirm", "yes"],
            ["trash", "--path", "/tmp/a", "--path", "/tmp/b", "--confirm", "yes"],
            ["brew-clean", "--confirm", "no", "--confirm", "yes"],
            ["brew-clean", "--confirm", "yes", "--unknown"],
            ["scan", "--unknown"],
            ["scan", "extraPositional"],
            ["--help", "extra"],
        ] {
            do {
                _ = try CLIParser.parse(invalidArgs)
                Issue.record("Expected invalid_argument for \(invalidArgs)")
            } catch let err as CLIParseError {
                #expect(err.code == "invalid_argument")
                #expect(err.exitCode == 2)
            }
        }
    }

    @Test("protected paths block system/user subtrees, cloud/mail/credentials, roots, and symlinks")
    func protectedPaths() throws {
        let home = "/Users/test"
        // System subtrees
        #expect(DiskMatcher.isProtected(path: "/System/Library", homeDirectory: home))
        #expect(DiskMatcher.isProtected(path: "/system/library", homeDirectory: home))
        #expect(DiskMatcher.isProtected(path: "/private/var/db", homeDirectory: home))
        #expect(DiskMatcher.isProtected(path: "/private/etc/hosts", homeDirectory: home))
        #expect(DiskMatcher.isProtected(path: "/Applications", homeDirectory: home))
        #expect(DiskMatcher.isProtected(path: "/Applications/Xcode.app", homeDirectory: home))
        #expect(DiskMatcher.isProtected(path: "/Library/Keychains/System.keychain", homeDirectory: home))
        #expect(DiskMatcher.isProtected(path: "/opt/homebrew/Cellar/foo", homeDirectory: home))

        // Exact system roots
        #expect(DiskMatcher.isProtected(path: "/", homeDirectory: home))
        #expect(DiskMatcher.isProtected(path: "/Library", homeDirectory: home))
        #expect(DiskMatcher.isProtected(path: "/Users", homeDirectory: home))
        #expect(DiskMatcher.isProtected(path: "/Volumes", homeDirectory: home))

        // Home subtrees (user documents, media, cloud, mail, messages, backups, credentials)
        #expect(DiskMatcher.isProtected(path: home, homeDirectory: home))
        #expect(DiskMatcher.isProtected(path: "\(home)/Library", homeDirectory: home))
        #expect(DiskMatcher.isProtected(path: "\(home)/Applications/Custom.app", homeDirectory: home))
        #expect(DiskMatcher.isProtected(path: "\(home)/Desktop/note.txt", homeDirectory: home))
        #expect(DiskMatcher.isProtected(path: "\(home)/Documents/report.pdf", homeDirectory: home))
        #expect(DiskMatcher.isProtected(path: "\(home)/Pictures/photo.jpg", homeDirectory: home))
        #expect(DiskMatcher.isProtected(path: "\(home)/Movies/clip.mp4", homeDirectory: home))
        #expect(DiskMatcher.isProtected(path: "\(home)/Music/song.mp3", homeDirectory: home))
        #expect(DiskMatcher.isProtected(path: "\(home)/Library/Mobile Documents/com~apple~CloudDocs/a.txt", homeDirectory: home))
        #expect(DiskMatcher.isProtected(path: "\(home)/Library/Mail/V10", homeDirectory: home))
        #expect(DiskMatcher.isProtected(path: "\(home)/Library/Messages/chat.db", homeDirectory: home))
        #expect(DiskMatcher.isProtected(path: "\(home)/Library/Application Support/MobileSync/Backup", homeDirectory: home))
        #expect(DiskMatcher.isProtected(path: "\(home)/Library/Keychains/login.keychain-db", homeDirectory: home))
        #expect(DiskMatcher.isProtected(path: "\(home)/.ssh/id_ed25519", homeDirectory: home))
        #expect(DiskMatcher.isProtected(path: "\(home)/.gnupg/pubring.kbx", homeDirectory: home))
        #expect(DiskMatcher.isProtected(path: "\(home)/.aws/credentials", homeDirectory: home))
        #expect(DiskMatcher.isProtected(path: "\(home)/.kube/config", homeDirectory: home))
        #expect(DiskMatcher.isProtected(path: "\(home)/.config", homeDirectory: home))
        #expect(DiskMatcher.isProtected(path: "\(home)/.config/gh/hosts.yml", homeDirectory: home))
        #expect(DiskMatcher.isProtected(path: "\(home)/.docker/config.json", homeDirectory: home))
        #expect(DiskMatcher.isProtected(path: "\(home)/Library/CloudStorage", homeDirectory: home))
        #expect(DiskMatcher.isProtected(path: "\(home)/Library/CloudStorage/GoogleDrive-user/My Drive/a.txt", homeDirectory: home))

        // Exact home roots vs allowed subpaths
        #expect(DiskMatcher.isProtected(path: "\(home)/Library/Application Support", homeDirectory: home))
        #expect(!DiskMatcher.isProtected(path: "\(home)/Library/Application Support/SampleApp", homeDirectory: home))
        #expect(DiskMatcher.isProtected(path: "\(home)/Library/Caches", homeDirectory: home))
        #expect(DiskMatcher.isProtected(path: "\(home)/Library/Containers", homeDirectory: home))
        #expect(!DiskMatcher.isProtected(path: "\(home)/Library/Containers/com.docker.docker", homeDirectory: home))
        #expect(DiskMatcher.isProtected(path: "\(home)/Library/Group Containers", homeDirectory: home))
        #expect(!DiskMatcher.isProtected(path: "\(home)/Library/Group Containers/group.sample", homeDirectory: home))
        #expect(DiskMatcher.isProtected(path: "\(home)/.docker", homeDirectory: home))
        #expect(!DiskMatcher.isProtected(path: "\(home)/.docker/scout", homeDirectory: home))
        #expect(DiskMatcher.isProtected(path: "\(home)/Downloads", homeDirectory: home))
        #expect(!DiskMatcher.isProtected(path: "\(home)/Downloads/temp-archive.zip", homeDirectory: home))
        #expect(!DiskMatcher.isProtected(path: "\(home)/Library/Caches/com.google.Chrome", homeDirectory: home))

        let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("disklens-test-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }
        let symlinkURL = tmpDir.appendingPathComponent("link-to-system")
        try FileManager.default.createSymbolicLink(atPath: symlinkURL.path, withDestinationPath: "/System")
        #expect(DiskMatcher.isProtected(path: symlinkURL.path, homeDirectory: home))
    }

    @Test("permission errors propagate to hadPermissionError, isPartial, review safety, and permissionWarning")
    func permissionErrorDetection() throws {
        guard getuid() != 0 else { return }

        let fm = FileManager.default
        let fakeHome = fm.temporaryDirectory.appendingPathComponent("disklens-perm-\(UUID().uuidString)")
        let cacheParent = fakeHome.appendingPathComponent("Library/Caches/SampleApp")
        let restrictedSubdir = cacheParent.appendingPathComponent("locked")
        try fm.createDirectory(at: restrictedSubdir, withIntermediateDirectories: true)

        let bigFile = cacheParent.appendingPathComponent("payload.bin")
        let payload = Data(count: 11_000_000)
        try payload.write(to: bigFile)

        try fm.setAttributes([.posixPermissions: 0o000], ofItemAtPath: restrictedSubdir.path)
        defer {
            try? fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: restrictedSubdir.path)
            try? fm.removeItem(at: fakeHome)
        }

        let sizeInfo = DiskScanner.directorySize(at: cacheParent)
        #expect(sizeInfo.bytes >= DiskScanner.minimumEntryBytes)
        #expect(sizeInfo.hadPermissionError == true)

        let snap = DiskScanner.scan(
            homeDirectory: fakeHome.path,
            includeApplications: false,
            includeBrew: false
        )
        #expect(snap.permissionWarning == true)
        let expectedPath = cacheParent.resolvingSymlinksInPath().path
        let sampleEntry = snap.groups.flatMap(\.entries).first {
            URL(fileURLWithPath: $0.path).resolvingSymlinksInPath().path == expectedPath
        }
        #expect(sampleEntry != nil)
        #expect(sampleEntry?.isPartial == true)
        #expect(sampleEntry?.safety == .review)
        #expect(snap.safeReclaimableBytes == 0)

        let smallHome = fm.temporaryDirectory.appendingPathComponent("disklens-perm-small-\(UUID().uuidString)")
        let smallCache = smallHome.appendingPathComponent("Library/Caches/TinyLocked")
        try fm.createDirectory(at: smallCache, withIntermediateDirectories: true)
        try fm.setAttributes([.posixPermissions: 0o000], ofItemAtPath: smallCache.path)
        defer {
            try? fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: smallCache.path)
            try? fm.removeItem(at: smallHome)
        }
        let smallSnap = DiskScanner.scan(
            homeDirectory: smallHome.path,
            includeApplications: false,
            includeBrew: false
        )
        #expect(smallSnap.permissionWarning == true)
        #expect(smallSnap.groups.isEmpty)
    }

    @Test("buildGroups merges app entries and escalates safety keep > review > safe")
    func buildGroupsSafetyEscalation() {
        let app = AppInfo(name: "Google Chrome", path: "/Applications/Google Chrome.app", bundleId: "com.google.Chrome", bytes: 1_000_000_000)
        let entries = [
            DiskEntry(name: "com.google.Chrome", path: "/Users/test/Library/Caches/com.google.Chrome", bytes: 200_000_000, kind: .cache, safety: .safe, matchedAppName: "Google Chrome"),
            DiskEntry(name: "Google Chrome", path: "/Users/test/Library/Application Support/Google/Chrome", bytes: 300_000_000, kind: .data, safety: .review, matchedAppName: "Google Chrome"),
        ]
        let groups = DiskMatcher.buildGroups(entries: entries, brewItems: [], apps: [app])
        #expect(groups.count == 1)
        #expect(groups[0].name == "Google Chrome")
        #expect(groups[0].totalBytes == 500_000_000)
        #expect(groups[0].safety == .review)
    }

    @Test("moveToTrash validates path arguments and protected targets")
    func moveToTrashValidation() {
        #expect(throws: DiskLensError.self) {
            _ = try DiskScanner.moveToTrash(path: "relative/path")
        }
        #expect(throws: DiskLensError.self) {
            _ = try DiskScanner.moveToTrash(path: "/System/Library")
        }
        #expect(throws: DiskLensError.self) {
            _ = try DiskScanner.moveToTrash(path: "/tmp/nonexistent-disklens-\(UUID().uuidString)")
        }
    }

    @Test("resolveExecutable finds system binaries and runProcess supports env overrides without deadlock")
    func executableAndProcessPipes() {
        #expect(DiskScanner.resolveExecutable("sh") != nil)
        #expect(DiskScanner.resolveExecutable("definitely-not-a-real-binary-xyz") == nil)

        let envRes = DiskScanner.runProcess(
            executable: "/bin/sh",
            arguments: ["-c", "printf '%s' \"$DISKLENS_TEST_ENV\""],
            environment: ["DISKLENS_TEST_ENV": "ok-123"]
        )
        #expect(envRes.exitCode == 0)
        #expect(envRes.stdout == "ok-123")

        let res = DiskScanner.runProcess(
            executable: "/bin/sh",
            arguments: ["-c", "i=0; while [ $i -lt 2000 ]; do echo 'stderr-line-01234567890123456789012345678901234567890123456789' >&2; echo 'stdout-line-01234567890123456789012345678901234567890123456789'; i=$((i+1)); done"]
        )
        #expect(res.exitCode == 0)
        #expect(res.stdout.count > 100_000)
        #expect(res.stderr.count > 100_000)
    }

    @Test("fixture snapshot totals and groups")
    func fixtureSnapshotTotals() {
        let snap = FixtureData.sampleSnapshot()
        #expect(snap.brewTotalBytes > 1_000_000_000)
        #expect(snap.safeReclaimableBytes > snap.brewTotalBytes)
        #expect(snap.groups.contains { $0.name == "LM Studio" && $0.safety == .keep })
        #expect(snap.groups.contains { $0.name == "Docker" && $0.safety == .review })
        #expect(snap.groups.contains { $0.name == "Gradle 캐시" && $0.safety == .safe })
        #expect(snap.groups.contains { $0.name == ".cache" && $0.safety == .review })
        #expect(snap.groups.contains { $0.isBrewGroup && $0.safety == .safe })
    }

    @Test("impactDetail and entryNote accurately describe Docker CLI config, AI models, Android, and Homebrew")
    func impactDetailAndEntryNotes() {
        let snap = FixtureData.sampleSnapshot()
        let lmstudio = snap.groups.first { $0.name == "LM Studio" }!
        let docker = snap.groups.first { $0.name == "Docker" }!
        let android = snap.groups.first { $0.name == "Android SDK" }!
        let brew = snap.groups.first { $0.isBrewGroup }!

        let lmImpact = DiskMatcher.impactDetail(for: lmstudio)
        #expect(lmImpact.level == .high)
        #expect(lmImpact.whatIsIt.contains("LM Studio"))
        #expect(lmImpact.whatIsIt.contains("로컬 AI"))

        let dockerImpact = DiskMatcher.impactDetail(for: docker)
        #expect(dockerImpact.level == .medium)
        #expect(dockerImpact.whatIsIt.contains("CLI"))
        #expect(dockerImpact.ifDeleted.contains("config.json"))
        #expect(dockerImpact.ifDeleted.contains("Library/Containers"))

        let androidImpact = DiskMatcher.impactDetail(for: android)
        #expect(androidImpact.level == .medium)
        #expect(androidImpact.whatIsIt.contains("Android SDK"))

        let brewImpact = DiskMatcher.impactDetail(for: brew)
        #expect(brewImpact.level == .low)
        #expect(brewImpact.whatIsIt.contains("이전 버전 설치본"))
        #expect(brewImpact.ifDeleted.contains("영구 삭제"))

        let lmEntry = DiskEntry(name: ".lmstudio", path: "/Users/test/.lmstudio", bytes: 100, kind: .hidden, safety: .keep)
        #expect(DiskMatcher.entryNote(for: lmEntry).contains("로컬 AI"))

        let ollamaEntry = DiskEntry(name: ".ollama", path: "/Users/test/.ollama", bytes: 100, kind: .hidden, safety: .keep)
        #expect(DiskMatcher.entryNote(for: ollamaEntry).contains("로컬 AI"))

        let dockerEntry = DiskEntry(name: ".docker", path: "/Users/test/.docker", bytes: 100, kind: .hidden, safety: .review)
        #expect(DiskMatcher.entryNote(for: dockerEntry).contains("config.json"))

        let brewEntry = DiskEntry(name: "pkg.dmg", path: "/tmp/pkg.dmg", bytes: 100, kind: .brew, safety: .safe)
        #expect(DiskMatcher.entryNote(for: brewEntry).contains("이전 버전 설치본"))
    }

    @Test("dynamic scan discovers full ~/Library, ~/.*, and system roots while protecting Apple databases and deduplicating brew")
    func fullSystemDataDynamicScan() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("disklens-fullscan-\(UUID().uuidString)")
        let fakeHome = root.appendingPathComponent("Home")
        let fakeSysLib = root.appendingPathComponent("SystemLibrary")
        let fakeVar = root.appendingPathComponent("PrivateVar")
        let fakeShared = root.appendingPathComponent("UsersShared")
        let fakeAssets = root.appendingPathComponent("AssetsV2")
        let fakeOpt = root.appendingPathComponent("opt")
        defer { try? fm.removeItem(at: root) }

        func writePayload(_ dir: URL, mb: Int, fileName: String = "payload.bin") throws {
            try fm.createDirectory(at: dir, withIntermediateDirectories: true)
            let data = Data(count: mb * 1_000_000)
            try data.write(to: dir.appendingPathComponent(fileName))
        }

        // User ~/Library dynamic areas (previously omitted!)
        try writePayload(fakeHome.appendingPathComponent("Library/Developer/Xcode/DerivedData"), mb: 12)
        try writePayload(fakeHome.appendingPathComponent("Library/Developer/Xcode/Archives"), mb: 11)
        try writePayload(fakeHome.appendingPathComponent("Library/Developer/Xcode/UserData"), mb: 11)
        try writePayload(fakeHome.appendingPathComponent("Library/Developer/CoreSimulator/Caches"), mb: 11)
        try writePayload(fakeHome.appendingPathComponent("Library/Developer/CoreSimulator/Devices"), mb: 13)
        try writePayload(fakeHome.appendingPathComponent("Library/Containers/com.docker.docker"), mb: 15)
        try writePayload(fakeHome.appendingPathComponent("Library/Containers/com.apple.Notes"), mb: 12)
        try writePayload(fakeHome.appendingPathComponent("Library/Group Containers/UBF8T346G9.com.microsoft.VSCode"), mb: 11)
        try writePayload(fakeHome.appendingPathComponent("Library/Group Containers/group.com.apple.notes"), mb: 14)
        try writePayload(fakeHome.appendingPathComponent("Library/Logs/OrphanLogger"), mb: 11)
        try writePayload(fakeHome.appendingPathComponent("Library/Saved Application State/org.example.viewer.savedState"), mb: 11)
        try writePayload(fakeHome.appendingPathComponent("Library/CloudStorage/GoogleDrive-user"), mb: 12)
        try writePayload(fakeHome.appendingPathComponent("Library/Unity"), mb: 11)

        // Home ~/.* dynamic hidden folders (previously omitted!)
        try writePayload(fakeHome.appendingPathComponent(".cargo"), mb: 14)
        try writePayload(fakeHome.appendingPathComponent(".local"), mb: 12)
        try writePayload(fakeHome.appendingPathComponent(".ssh"), mb: 11)
        try writePayload(fakeHome.appendingPathComponent(".Trash"), mb: 20) // Must be skipped!

        // System roots + /opt/homebrew deduplication against brew cleanup
        try writePayload(fakeSysLib.appendingPathComponent("Developer"), mb: 15)
        try writePayload(fakeVar.appendingPathComponent("vm"), mb: 16)
        try writePayload(fakeShared.appendingPathComponent("Epic Games"), mb: 12)
        try writePayload(fakeAssets, mb: 13)
        let fakeHomebrew = fakeOpt.appendingPathComponent("homebrew")
        try writePayload(fakeHomebrew, mb: 30)

        let fakeBrew = root.appendingPathComponent("fake-brew.sh")
        let oldKegPath = fakeHomebrew.appendingPathComponent("Cellar/foo/1.0").path
        try """
        #!/bin/sh
        echo "Would remove: \(oldKegPath) (12MB)"
        """.write(to: fakeBrew, atomically: true, encoding: .utf8)
        try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: fakeBrew.path)

        let snap = DiskScanner.scan(
            homeDirectory: fakeHome.path,
            includeApplications: false,
            includeBrew: true,
            includeSystemRoots: true,
            systemRoots: SystemScanRoots(
                systemLibrary: fakeSysLib.path,
                systemVar: fakeVar.path,
                sharedUsers: fakeShared.path,
                systemAssetsPaths: [fakeAssets.path],
                packagePrefixes: [fakeOpt.path]
            ),
            brewExecutablePath: fakeBrew.path
        )

        let allEntries = snap.groups.flatMap(\.entries)

        // .Trash must never be included in System Data scan
        #expect(!allEntries.contains { $0.path.hasSuffix("/.Trash") })
        #expect(DiskMatcher.isProtected(path: fakeHome.appendingPathComponent(".Trash").path, homeDirectory: fakeHome.path))

        // Dynamic hidden folders discovered as .review (and .omlx as .keep, .agents protected)
        #expect(snap.groups.contains { $0.name == ".cargo" && $0.safety == .review })
        #expect(snap.groups.contains { $0.name == ".local" && $0.safety == .review })
        #expect(allEntries.contains { $0.name == ".ssh" && $0.safety == .keep })
        #expect(DiskMatcher.classifySafety(name: ".omlx", kind: .hidden, matchedApp: nil) == .keep)
        #expect(DiskMatcher.isProtected(path: fakeHome.appendingPathComponent(".agents/skills").path, homeDirectory: fakeHome.path))
        #expect(DiskMatcher.isProtected(path: fakeHome.appendingPathComponent(".gemini").path, homeDirectory: fakeHome.path))
        #expect(snap.homeHiddenBytes > 0)
        #expect(snap.macosSystemDataBytes > 0)
        #expect(snap.macosSystemDataBytes + snap.homeHiddenBytes == snap.systemDataTotalBytes)

        // Dynamic ~/Library subfolders discovered & classified accurately
        #expect(snap.groups.contains { $0.name == "Xcode 빌드 캐시" && $0.safety == .safe })
        #expect(snap.groups.contains { $0.name == "Xcode 개발 데이터" })
        #expect(DiskMatcher.isProtected(path: fakeHome.appendingPathComponent("Library/Developer/Xcode/UserData").path, homeDirectory: fakeHome.path))
        #expect(DiskMatcher.isProtected(path: fakeHome.appendingPathComponent("Library/Containers/com.apple.Notes").path, homeDirectory: fakeHome.path))
        #expect(DiskMatcher.isProtected(path: fakeHome.appendingPathComponent("Library/Group Containers/group.com.apple.notes").path, homeDirectory: fakeHome.path))
        #expect(snap.groups.contains { $0.id == "system:apple-user-library" && $0.safety == .keep })
        #expect(snap.groups.contains { $0.id == "system:cloud-storage" && $0.safety == .keep })
        #expect(snap.groups.contains { $0.name == "OrphanLogger" && $0.safety == .safe })
        #expect(snap.groups.contains { $0.name == "Unity" && $0.safety == .review })

        // System roots & brew prefix deduplication (30MB physical - 12MB brew cleanup >= 10MB remaining)
        #expect(snap.groups.contains { $0.id == "system:macos-system" && $0.safety == .keep })
        let brewEntryInOpt = allEntries.first { $0.path.hasSuffix("/opt/homebrew") }
        #expect(brewEntryInOpt != nil)
        #expect(brewEntryInOpt!.bytes < 25_000_000)

        // Verify Group Container & SavedState & Xcode matching when apps are present
        let sampleApps = [
            AppInfo(name: "Xcode", path: "/Applications/Xcode.app", bundleId: "com.apple.dt.Xcode", bytes: 100),
            AppInfo(name: "Visual Studio Code", path: "/Applications/Visual Studio Code.app", bundleId: "com.microsoft.VSCode", bytes: 100),
            AppInfo(name: "Docker", path: "/Applications/Docker.app", bundleId: "com.docker.docker", bytes: 100),
            AppInfo(name: "Viewer", path: "/Applications/Viewer.app", bundleId: "org.example.viewer", bytes: 100),
        ]
        #expect(DiskMatcher.matchApp(forFolderName: "UBF8T346G9.com.microsoft.VSCode", folderPath: "\(fakeHome.path)/Library/Group Containers/UBF8T346G9.com.microsoft.VSCode", apps: sampleApps)?.app.name == "Visual Studio Code")
        #expect(DiskMatcher.matchApp(forFolderName: "group.com.docker", folderPath: "\(fakeHome.path)/Library/Group Containers/group.com.docker", apps: sampleApps)?.app.name == "Docker")
        #expect(DiskMatcher.matchApp(forFolderName: "org.example.viewer.savedState", folderPath: "\(fakeHome.path)/Library/Saved Application State/org.example.viewer.savedState", apps: sampleApps)?.app.name == "Viewer")
        #expect(DiskMatcher.matchApp(forFolderName: "DerivedData", folderPath: "\(fakeHome.path)/Library/Developer/Xcode/DerivedData", apps: sampleApps)?.app.name == "Xcode")
    }

    @Test("checkFullDiskAccess distinguishes granted, denied, and unknown probe directories")
    func fullDiskAccessDetection() throws {
        guard getuid() != 0 else { return }

        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("disklens-fda-\(UUID().uuidString)")
        defer { try? fm.removeItem(at: root) }

        // No probe directories exist -> .unknown
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        #expect(DiskScanner.checkFullDiskAccess(homeDirectory: root.path) == .unknown)

        // Readable probe directory -> .granted
        let safariDir = root.appendingPathComponent("Library/Safari")
        try fm.createDirectory(at: safariDir, withIntermediateDirectories: true)
        #expect(DiskScanner.checkFullDiskAccess(homeDirectory: root.path) == .granted)

        // Restricted probe directory -> .denied & scan sets permissionWarning
        let mailDir = root.appendingPathComponent("Library/Mail")
        try fm.createDirectory(at: mailDir, withIntermediateDirectories: true)
        try fm.setAttributes([.posixPermissions: 0o000], ofItemAtPath: mailDir.path)
        defer { try? fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: mailDir.path) }

        #expect(DiskScanner.checkFullDiskAccess(homeDirectory: root.path) == .denied)
        let snap = DiskScanner.scan(
            homeDirectory: root.path,
            includeApplications: false,
            includeBrew: false,
            includeSystemRoots: false
        )
        #expect(snap.fullDiskAccess == .denied)
        #expect(snap.permissionWarning == true)
    }

    @Test("an inaccessible parent denies a probe even when another probe is readable")
    func fullDiskAccessRestrictedParent() throws {
        guard getuid() != 0 else { return }

        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("disklens-fda-\(UUID().uuidString)")
        let parent = root.appendingPathComponent("restricted")
        let child = parent.appendingPathComponent("child")
        let missing = root.appendingPathComponent("missing")
        try fm.createDirectory(at: child, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }

        try fm.setAttributes([.posixPermissions: 0o000], ofItemAtPath: parent.path)
        defer { try? fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: parent.path) }

        #expect(DiskScanner.checkFullDiskAccess(probePaths: [missing.path]) == .unknown)
        #expect(DiskScanner.checkFullDiskAccess(probePaths: [root.path, missing.path]) == .granted)
        #expect(DiskScanner.checkFullDiskAccess(probePaths: [root.path, child.path]) == .denied)
    }
}

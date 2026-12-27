import AppKit
import SwiftUI
import DiskLensCore

struct ContentView: View {
    @StateObject private var vm = DiskLensViewModel()

    var body: some View {
        VStack(spacing: 0) {
            // Top bar spanning the entire window
            topControlBar
            Divider()

            if vm.showPermissionOnboarding {
                permissionOnboardingView
            } else if vm.isScanning && vm.snapshot == nil {
                VStack(spacing: 10) {
                    ProgressView()
                    Text("스캔 중…")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if vm.snapshot != nil {
                // Clean 2-column layout: Left = List, Right = Detail & Linked Directories
                HStack(spacing: 0) {
                    listPane
                        .frame(minWidth: 300, idealWidth: 350, maxWidth: 420)

                    Divider()

                    detailPane
                        .frame(minWidth: 460, maxWidth: .infinity, maxHeight: .infinity)
                }
            }
        }
        .background(Color(nsColor: .windowBackgroundColor))
        .task {
            vm.openInitialSettingsIfNeeded()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            vm.handleAppDidBecomeActive()
        }
        .onChange(of: vm.safetyFilter) { _, _ in
            vm.syncSelection()
        }
        .onChange(of: vm.searchText) { _, _ in
            vm.syncSelection()
        }
        .confirmationDialog(
            "Brew 캐시 및 구버전 설치본을 정리할까요?",
            isPresented: $vm.showBrewConfirm,
            titleVisibility: .visible
        ) {
            Button("정리 실행 (\(ByteFormatter.string(from: vm.snapshot?.brewTotalBytes ?? 0)))", role: .destructive) {
                vm.runBrewCleanup()
            }
            Button("취소", role: .cancel) {}
        } message: {
            Text("Homebrew 다운로드 캐시와 이전 버전 설치본(구버전 Formula·Cask)이 영구 삭제됩니다. 현재 사용 중인 최신 버전은 유지되며, 미사용 의존 패키지 자동 제거(autoremove)는 비활성화된 상태로 실행됩니다.")
        }
        .confirmationDialog(
            "휴지통으로 이동할까요?",
            isPresented: Binding(
                get: { vm.pendingTrashEntry != nil },
                set: { if !$0 { vm.pendingTrashEntry = nil } }
            ),
            titleVisibility: .visible
        ) {
            if let entry = vm.pendingTrashEntry {
                Button("\(entry.name) (\(ByteFormatter.string(from: entry.bytes))) 이동", role: .destructive) {
                    vm.trash(entry: entry)
                    vm.pendingTrashEntry = nil
                }
            }
            Button("취소", role: .cancel) {
                vm.pendingTrashEntry = nil
            }
        } message: {
            if let entry = vm.pendingTrashEntry {
                Text(trashConfirmationMessage(for: entry))
            }
        }
        .overlay(alignment: .bottomTrailing) {
            if let msg = vm.toastMessage {
                HStack(spacing: 6) {
                    Image(systemName: vm.toastIsError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                    Text(msg)
                }
                .font(.callout.weight(.medium))
                .padding(.horizontal, 14)
                .padding(.vertical, 9)
                .background(vm.toastIsError ? Color.red.opacity(0.92) : Color.green.opacity(0.92))
                .foregroundStyle(.white)
                .clipShape(Capsule())
                .padding(16)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .frame(minWidth: vm.showPermissionOnboarding ? 680 : 960, minHeight: 680)
    }

    // MARK: - Full-width Header Bar

    private var appIconView: some View {
        Group {
            if let url = Bundle.main.url(forResource: "AppIcon", withExtension: "png"),
               let img = NSImage(contentsOf: url) {
                Image(nsImage: img)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
            } else {
                Image(systemName: "internaldrive.fill")
                    .foregroundStyle(.secondary)
            }
        }
        .frame(width: 26, height: 26)
        .help("DiskLens")
    }

    private var topControlBar: some View {
        HStack(spacing: 14) {
            appIconView

            if let snap = vm.snapshot, !vm.showPermissionOnboarding {
                HStack(spacing: 14) {
                    compactMetric("시스템 데이터", ByteFormatter.string(from: snap.macosSystemDataBytes), .primary)
                    compactMetric("홈 숨김(~/.*)", ByteFormatter.string(from: snap.homeHiddenBytes), .secondary)
                    compactMetric("안전", ByteFormatter.string(from: snap.safeReclaimableBytes), .green)
                    compactMetric("Brew", ByteFormatter.string(from: snap.brewTotalBytes), .mint)
                }
            } else {
                Text("DiskLens")
                    .font(.headline)
            }

            Spacer(minLength: 16)

            if !vm.showPermissionOnboarding {
                HStack(spacing: 10) {
                    Picker("분류", selection: $vm.safetyFilter) {
                        Text("전체").tag(Optional<SafetyLevel>.none)
                        Text("안전").tag(Optional<SafetyLevel>.some(.safe))
                        Text("확인").tag(Optional<SafetyLevel>.some(.review))
                        Text("유지").tag(Optional<SafetyLevel>.some(.keep))
                    }
                    .labelsHidden()
                    .pickerStyle(.segmented)
                    .frame(width: 240)

                    Button {
                        vm.refresh()
                    } label: {
                        Image(systemName: "arrow.clockwise")
                            .frame(width: 24, height: 24)
                    }
                    .buttonStyle(.borderless)
                    .keyboardShortcut("r", modifiers: .command)
                    .help("다시 스캔 (⌘R)")
                    .disabled(vm.isBusy)
                }
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 10)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    // MARK: - Left: Ring Chart + Search + Group List

    private var listPane: some View {
        VStack(spacing: 0) {
            if !vm.filteredGroups.isEmpty {
                ringChartSection
                Divider()
            }

            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                TextField("앱 · 폴더 · 경로 검색", text: $vm.searchText)
                    .textFieldStyle(.plain)
                    .font(.callout)
                if !vm.searchText.isEmpty {
                    Button {
                        vm.searchText = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .help("검색어 지우기")
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(Color(nsColor: .controlBackgroundColor).opacity(0.6))

            Divider()

            if vm.filteredGroups.isEmpty {
                ContentUnavailableView(
                    vm.searchText.isEmpty ? "항목 없음" : "검색 결과 없음",
                    systemImage: "internaldrive"
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(vm.filteredGroups) { group in
                            let isSelected = vm.selectedGroupId == group.id
                            groupRow(group, isSelected: isSelected)
                                .contentShape(Rectangle())
                                .onTapGesture {
                                    vm.selectedGroupId = group.id
                                }
                            Divider()
                                .padding(.leading, 48)
                        }
                    }
                }
                .background(Color(nsColor: .controlBackgroundColor).opacity(0.4))
            }

            if let brewWarning = vm.snapshot?.brewWarning {
                Divider()
                HStack(spacing: 6) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                    Text("Homebrew 미리보기 실패: \(brewWarning)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
            }

            if vm.snapshot?.permissionWarning == true || vm.fullDiskAccess != .granted {
                Divider()
                HStack(spacing: 6) {
                    Image(systemName: "lock.fill")
                        .foregroundStyle(.orange)
                    Text(vm.fullDiskAccess == .unknown ? "전체 디스크 접근 권한 미확인" : "일부 폴더 접근 제한")
                        .font(.caption)
                    Spacer()
                    Button("권한 설정") {
                        vm.presentPermissionGuide()
                    }
                    .buttonStyle(.link)
                    .font(.caption)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
            }
        }
    }

    // MARK: - First-Launch Full Disk Access Onboarding

    @State private var isHoveringDragCard = false

    private var permissionOnboardingView: some View {
        ScrollView {
            VStack(spacing: 16) {
                VStack(spacing: 8) {
                    Text("전체 디스크 접근 권한 설정")
                        .font(.title2.weight(.semibold))
                        .multilineTextAlignment(.center)

                    Text("보호된 폴더의 용량까지 계산하려면 DiskLens에 접근을 허용해 주세요. 권한 없이도 스캔할 수 있습니다.")
                        .font(.body)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: 620)

                HStack(spacing: 14) {
                    stepBadge("1", isCompleted: vm.didOpenSettingsFromOnboarding && !vm.accessSettings.requiresManualSelection)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("시스템 설정에서 ‘전체 디스크 접근 권한’을 선택하세요")
                            .font(.headline)
                        Text("‘개인정보 보호 및 보안’ 목록 아래쪽에 있습니다.")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }

                    Spacer(minLength: 12)

                    Button {
                        vm.openFullDiskAccessSettings()
                    } label: {
                        Label(
                            vm.didOpenSettingsFromOnboarding ? "설정 다시 열기" : "시스템 설정 열기",
                            systemImage: "arrow.up.forward.app.fill"
                        )
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                }
                .padding(16)
                .frame(maxWidth: 620)
                .background(Color(nsColor: .controlBackgroundColor))
                .clipShape(RoundedRectangle(cornerRadius: 14))
                .overlay(
                    RoundedRectangle(cornerRadius: 14)
                        .stroke(Color.primary.opacity(0.08), lineWidth: 1)
                )

                VStack(alignment: .leading, spacing: 14) {
                    if vm.accessSettings.requiresManualSelection {
                        selectAppStep
                    } else {
                        dragAppStep
                    }

                    HStack {
                        Text(shortPath(vm.draggableAppBundleURL.path))
                            .font(.caption.monospaced())
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .textSelection(.enabled)
                        Spacer()
                        if vm.accessSettings.requiresManualSelection {
                            Button("경로 복사") {
                                vm.copyAppPath()
                            }
                            .buttonStyle(.link)
                            .font(.callout)
                        }
                        Button("Finder에서 보기") {
                            vm.revealCurrentAppInFinder()
                        }
                        .buttonStyle(.link)
                        .font(.callout)
                    }
                }
                .padding(16)
                .frame(maxWidth: 620, alignment: .leading)
                .background(Color(nsColor: .controlBackgroundColor))
                .clipShape(RoundedRectangle(cornerRadius: 14))
                .overlay(
                    RoundedRectangle(cornerRadius: 14)
                        .stroke(Color.primary.opacity(0.08), lineWidth: 1)
                )

                // Step 3: Auto-detection & 1-click Restart to Apply
                HStack(spacing: 14) {
                    stepBadge("3", isCompleted: false)

                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 6) {
                            Text("권한을 허용한 뒤 DiskLens로 돌아오세요")
                                .font(.headline)
                            ProgressView()
                                .controlSize(.mini)
                                .help("권한 허용 여부를 실시간으로 확인하고 있습니다")
                        }
                        Text("전체 권한이 확인되면 자동으로 스캔합니다. macOS가 재시작을 요청하면 앱을 다시 열어 주세요.")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }

                    Spacer(minLength: 10)

                    if vm.isRunningFromAppBundle {
                        Button {
                            vm.relaunchApp()
                        } label: {
                            Label("지금 다시 시작", systemImage: "arrow.clockwise.circle.fill")
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.large)
                    }
                }
                .padding(16)
                .frame(maxWidth: 620)
                .background(Color(nsColor: .controlBackgroundColor))
                .clipShape(RoundedRectangle(cornerRadius: 14))
                .overlay(
                    RoundedRectangle(cornerRadius: 14)
                        .stroke(Color.primary.opacity(0.08), lineWidth: 1)
                )

                if let notice = vm.onboardingCheckNotice {
                    HStack(spacing: 8) {
                        Image(systemName: "info.circle.fill")
                            .foregroundStyle(.orange)
                        Text(notice)
                            .font(.caption)
                            .foregroundStyle(.primary)
                        Spacer()
                    }
                    .padding(12)
                    .frame(maxWidth: 620)
                    .background(Color.orange.opacity(0.12))
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                }

                HStack(spacing: 18) {
                    Button("권한 다시 확인") {
                        vm.verifyPermissionAndStartScan()
                    }
                    .buttonStyle(.link)
                    .font(.callout)

                    Text("·")
                        .foregroundStyle(.tertiary)

                    Button(vm.snapshot == nil ? "허용된 범위만 스캔하기" : "스캔 결과로 돌아가기") {
                        vm.skipPermissionOnboarding()
                    }
                    .buttonStyle(.link)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 28)
            .padding(.vertical, 20)
            .frame(maxWidth: .infinity)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ViewBuilder
    private var selectAppStep: some View {
        HStack(spacing: 12) {
            stepBadge("2", isCompleted: false)
            Text("추가(+)를 누르고 DiskLens를 선택하세요")
                .font(.headline)
        }

        HStack(spacing: 10) {
            Image(nsImage: vm.icon(for: vm.draggableAppBundleURL.path))
                .resizable()
                .frame(width: 36, height: 36)
            VStack(alignment: .leading, spacing: 3) {
                Text(vm.draggableAppBundleURL.lastPathComponent)
                    .font(.body.weight(.semibold))
                Text("이미 목록에 있다면 DiskLens 옆의 스위치를 켜세요.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(nsColor: .windowBackgroundColor), in: RoundedRectangle(cornerRadius: 9))

        Text("앱을 찾기 어렵다면 아래 경로를 복사하고, 앱 선택 창에서 ⇧⌘G를 누른 뒤 붙여넣으세요.")
            .font(.callout)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)

        Text("macOS가 접근 범위를 물으면 필요한 폴더만 선택하거나, 모든 파일에 대한 접근이 필요할 때만 전체 디스크 접근 권한을 켜세요.")
            .font(.callout)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder
    private var dragAppStep: some View {
        HStack(spacing: 12) {
            stepBadge("2", isCompleted: vm.didDragAppFromOnboarding)
            VStack(alignment: .leading, spacing: 2) {
                Text("아래 DiskLens 카드를 열린 설정 창 목록으로 끌어다 놓으세요")
                    .font(.headline)
                Text("왼쪽 카드를 목록에 놓고 스위치를 켜거나, 추가(+)를 눌러 DiskLens를 선택하세요.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }

        HStack(spacing: 16) {
            // Draggable App Bundle Tile (native AppKit file drag source)
            ZStack {
                VStack(spacing: 8) {
                    HStack(spacing: 4) {
                        Image(systemName: "hand.draw.fill")
                            .font(.caption2)
                        Text("여기를 잡고 끌기")
                            .font(.caption2.weight(.semibold))
                    }
                    .foregroundStyle(Color.accentColor)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Color.accentColor.opacity(0.14))
                    .clipShape(Capsule())

                    Image(nsImage: vm.icon(for: vm.draggableAppBundleURL.path))
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(width: 54, height: 54)
                        .shadow(color: .black.opacity(0.14), radius: 4, y: 2)

                    Text(vm.draggableAppBundleURL.lastPathComponent)
                        .font(.callout.weight(.semibold))
                        .lineLimit(1)
                }
                .padding(.vertical, 14)
                .padding(.horizontal, 18)
                .frame(width: 185, height: 142)
                .background(
                    RoundedRectangle(cornerRadius: 12)
                        .fill(Color(nsColor: .windowBackgroundColor))
                        .shadow(
                            color: Color.accentColor.opacity(isHoveringDragCard ? 0.25 : 0.08),
                            radius: isHoveringDragCard ? 8 : 3,
                            y: 2
                        )
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 12)
                        .strokeBorder(
                            isHoveringDragCard ? Color.accentColor : Color.accentColor.opacity(0.45),
                            style: StrokeStyle(lineWidth: isHoveringDragCard ? 2 : 1.5, dash: [6, 4])
                        )
                )
                .scaleEffect(isHoveringDragCard ? 1.02 : 1.0)
                .animation(.easeOut(duration: 0.15), value: isHoveringDragCard)

                AppBundleDragSourceRepresentable(
                    appURL: vm.draggableAppBundleURL,
                    icon: vm.icon(for: vm.draggableAppBundleURL.path),
                    onHoverChanged: { hovering in
                        isHoveringDragCard = hovering
                    },
                    onDragStarted: {
                        vm.didDragAppFromOnboarding = true
                    }
                )
            }
            .frame(width: 185, height: 142)
            .help("마우스로 길게 잡고 시스템 설정 > 전체 디스크 접근 권한 목록으로 끌어다 놓으세요")

            // Visual Arrow
            VStack(spacing: 5) {
                Image(systemName: "arrow.right.circle.fill")
                    .font(.title2)
                    .foregroundStyle(Color.accentColor)
                Text("끌어다 놓기")
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(.secondary)
            }
            .frame(width: 72)

            // Visual Mockup of System Settings Target List
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    Image(systemName: "gear")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text("시스템 설정 · 전체 디스크 접근 권한")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                }

                VStack(spacing: 6) {
                    HStack(spacing: 10) {
                        Image(nsImage: vm.icon(for: vm.draggableAppBundleURL.path))
                            .resizable()
                            .aspectRatio(contentMode: .fit)
                            .frame(width: 22, height: 22)
                        Text("DiskLens")
                            .font(.callout.weight(.medium))
                        Spacer()
                        // Mock ON Toggle Pill
                        ZStack(alignment: .trailing) {
                            Capsule()
                                .fill(Color.accentColor)
                                .frame(width: 34, height: 20)
                            Circle()
                                .fill(Color.white)
                                .frame(width: 16, height: 16)
                                .padding(.trailing, 2)
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 9)
                    .background(Color(nsColor: .windowBackgroundColor))
                    .clipShape(RoundedRectangle(cornerRadius: 9))
                    .overlay(
                        RoundedRectangle(cornerRadius: 9)
                            .stroke(Color.accentColor.opacity(0.35), lineWidth: 1)
                    )

                    Text("목록에 놓거나 스위치를 켜 주세요")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, minHeight: 142)
            .background(Color.primary.opacity(0.035))
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .overlay(
                RoundedRectangle(cornerRadius: 12)
                    .stroke(Color.primary.opacity(0.08), lineWidth: 1)
            )
        }
    }

    private func stepBadge(_ number: String, isCompleted: Bool) -> some View {
        Group {
            if isCompleted {
                Image(systemName: "checkmark")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.white)
                    .frame(width: 24, height: 24)
                    .background(Color.green)
                    .clipShape(Circle())
            } else {
                Text(number)
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.white)
                    .frame(width: 24, height: 24)
                    .background(Color.accentColor)
                    .clipShape(Circle())
            }
        }
    }

    private func groupRow(_ group: MatchedGroup, isSelected: Bool) -> some View {
        HStack(spacing: 10) {
            Image(nsImage: vm.icon(for: group.appPath))
                .resizable()
                .aspectRatio(contentMode: .fit)
                .frame(width: 24, height: 24)

            VStack(alignment: .leading, spacing: 2) {
                Text(group.name)
                    .font(.body.weight(.medium))
                    .foregroundStyle(isSelected ? Color.white : Color.primary)
                    .lineLimit(1)
                HStack(spacing: 6) {
                    safetyBadge(group.safety, isSelectedRow: isSelected)
                    if let last = group.lastUsedDate {
                        Text(ByteFormatter.relativeDate(last))
                            .font(.caption)
                            .foregroundStyle(isSelected ? Color.white.opacity(0.85) : Color.secondary)
                    } else if group.entries.count > 1 {
                        Text("\(group.entries.count)개")
                            .font(.caption)
                            .foregroundStyle(isSelected ? Color.white.opacity(0.85) : Color.secondary)
                    }
                }
            }

            Spacer(minLength: 6)

            Text(ByteFormatter.string(from: group.totalBytes))
                .font(.callout.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(isSelected ? Color.white : Color.primary)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .background(isSelected ? Color.accentColor : Color.clear)
    }

    // MARK: - Right: Selected Item Detail & Linked Directories

    @ViewBuilder
    private var detailPane: some View {
        if let group = vm.selectedGroup, vm.filteredGroups.contains(where: { $0.id == group.id }) {
            let impact = DiskMatcher.impactDetail(for: group)
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    // Header
                    HStack(spacing: 14) {
                        Image(nsImage: vm.icon(for: group.appPath))
                            .resizable()
                            .aspectRatio(contentMode: .fit)
                            .frame(width: 44, height: 44)

                        VStack(alignment: .leading, spacing: 3) {
                            HStack(spacing: 8) {
                                Text(group.name)
                                    .font(.title2.weight(.semibold))
                                impactBadge(impact.level)
                                safetyBadge(group.safety, isSelectedRow: false)
                            }
                            HStack(spacing: 10) {
                                Text(ByteFormatter.string(from: group.totalBytes))
                                    .font(.title3.weight(.semibold))
                                    .monospacedDigit()
                                if let hint = impact.usageHint {
                                    Text(hint)
                                        .font(.callout)
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }

                        Spacer()

                        if group.isBrewGroup {
                            Button {
                                vm.showBrewConfirm = true
                            } label: {
                                Label(vm.isCleaningBrew ? "정리 중…" : "Brew 정리", systemImage: "sparkles")
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(.green)
                            .disabled(vm.isBusy || group.entries.isEmpty)
                        }
                    }

                    // Impact & Meaning card (with direct linked directory buttons)
                    VStack(alignment: .leading, spacing: 10) {
                        Text("무엇인가요")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)

                        Text(impact.whatIsIt)
                            .font(.headline)
                            .foregroundStyle(.primary)

                        HStack(alignment: .top, spacing: 8) {
                            Text("지우면")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(impactColor(impact.level))
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(impactColor(impact.level).opacity(0.14))
                                .clipShape(RoundedRectangle(cornerRadius: 4))
                            Text(impact.ifDeleted)
                                .font(.callout)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }

                        if !group.isBrewGroup && !group.entries.isEmpty {
                            VStack(alignment: .leading, spacing: 6) {
                                ForEach(group.entries.prefix(4)) { entry in
                                    Button {
                                        vm.revealInFinder(path: entry.path)
                                    } label: {
                                        HStack(spacing: 6) {
                                            Image(systemName: "folder")
                                                .font(.caption2)
                                                .foregroundStyle(.secondary)
                                            Text(shortPath(entry.path))
                                                .font(.caption.monospaced())
                                                .lineLimit(1)
                                                .truncationMode(.middle)
                                            Spacer(minLength: 4)
                                            Image(systemName: "arrow.up.right")
                                                .font(.caption2)
                                                .foregroundStyle(.secondary)
                                        }
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 5)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .background(Color.primary.opacity(0.05))
                                        .clipShape(RoundedRectangle(cornerRadius: 6))
                                    }
                                    .buttonStyle(.plain)
                                    .help("Finder에서 \(entry.path) 열기")
                                }
                            }
                            .padding(.top, 4)
                        }
                    }
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color(nsColor: .controlBackgroundColor))
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                    .overlay(
                        RoundedRectangle(cornerRadius: 12)
                            .stroke(Color.primary.opacity(0.08), lineWidth: 1)
                    )

                    // References ("쓰이는 곳")
                    if !group.isBrewGroup && !group.id.hasPrefix("system:") && group.id != "tool:homebrew-installed" {
                        referencesCard(for: group)
                    }

                    // Actual Directories / Entries
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Text("연결된 디렉토리 · 파일")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)
                            Spacer()
                            Text("\(group.entries.count)개")
                                .font(.caption)
                                .foregroundStyle(.tertiary)
                        }

                        VStack(spacing: 0) {
                            ForEach(Array(group.entries.enumerated()), id: \.element.id) { idx, entry in
                                entryRow(entry, isBrewGroup: group.isBrewGroup)
                                if idx < group.entries.count - 1 {
                                    Divider()
                                        .padding(.leading, 14)
                                }
                            }
                        }
                        .background(Color(nsColor: .controlBackgroundColor))
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                        .overlay(
                            RoundedRectangle(cornerRadius: 12)
                                .stroke(Color.primary.opacity(0.08), lineWidth: 1)
                        )
                    }
                }
                .padding(20)
            }
            .task(id: "\(group.id)#\(vm.snapshot?.scannedAt.timeIntervalSinceReferenceDate ?? 0)") {
                vm.checkReferences(for: group)
            }
        } else {
            ContentUnavailableView("항목 선택", systemImage: "folder")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func referencesCard(for group: MatchedGroup) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("쓰이는 곳")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                if vm.checkingRefsGroupId == group.id {
                    ProgressView()
                        .controlSize(.small)
                } else {
                    Button {
                        vm.checkReferences(for: group, force: true)
                    } label: {
                        Image(systemName: "arrow.clockwise")
                            .font(.caption)
                    }
                    .buttonStyle(.borderless)
                    .help("다시 찾기")
                }
            }

            if let result = vm.referencesByGroupId[group.id] {
                if !result.missingTools.isEmpty {
                    HStack(spacing: 6) {
                        Image(systemName: "exclamationmark.circle")
                            .font(.caption)
                            .foregroundStyle(.orange)
                        Text("일부 검사를 건너뛰었습니다 (\(result.missingTools.joined(separator: ", ")) 미설치)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                if result.references.isEmpty {
                    Text(
                        result.missingTools.isEmpty
                            ? "설정·가상 기기·프로젝트에서 직접 참조하는 곳을 찾지 못했습니다."
                            : "확인된 범위에서는 직접 참조하는 곳을 찾지 못했습니다."
                    )
                    .font(.callout)
                    .foregroundStyle(.tertiary)
                } else {
                    VStack(spacing: 0) {
                        ForEach(Array(result.references.enumerated()), id: \.element.id) { idx, ref in
                            HStack(spacing: 10) {
                                Text(ref.category)
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(.secondary)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(.quaternary)
                                    .clipShape(RoundedRectangle(cornerRadius: 4))
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(ref.source)
                                        .font(.callout.weight(.medium))
                                    Text(ref.detail)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                        .truncationMode(.middle)
                                }
                                Spacer()
                                Button {
                                    vm.revealInFinder(path: ref.path)
                                } label: {
                                    Image(systemName: "arrow.up.right.square")
                                }
                                .buttonStyle(.borderless)
                                .help("Finder에서 보기")
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            if idx < result.references.count - 1 {
                                Divider()
                                    .padding(.leading, 12)
                            }
                        }
                    }
                    .background(Color(nsColor: .controlBackgroundColor))
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                    .overlay(
                        RoundedRectangle(cornerRadius: 10)
                            .stroke(Color.primary.opacity(0.08), lineWidth: 1)
                    )
                }
            }
        }
    }

    private func entryRow(_ entry: DiskEntry, isBrewGroup: Bool) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(entry.name)
                        .font(.callout.weight(.semibold))
                        .lineLimit(1)
                    if let tag = entry.matchTag {
                        Text(tag)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(.quaternary)
                            .clipShape(RoundedRectangle(cornerRadius: 4))
                    }
                    if entry.isPartial {
                        Text("일부 권한 제한")
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(.orange)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(Color.orange.opacity(0.14))
                            .clipShape(RoundedRectangle(cornerRadius: 4))
                    }
                }
                Text(DiskMatcher.entryNote(for: entry))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Button {
                    vm.revealInFinder(path: entry.path)
                } label: {
                    Text(entry.path)
                        .font(.caption2.monospaced())
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                .buttonStyle(.plain)
                .help("클릭해서 Finder에서 열기")
            }

            Spacer(minLength: 8)

            Text(ByteFormatter.string(from: entry.bytes))
                .font(.callout.weight(.semibold))
                .monospacedDigit()

            Button {
                vm.revealInFinder(path: entry.path)
            } label: {
                Image(systemName: "arrow.up.right.square")
            }
            .buttonStyle(.borderless)
            .help("Finder에서 보기")

            if !isBrewGroup && !DiskMatcher.isProtected(path: entry.path) {
                Button {
                    vm.pendingTrashEntry = entry
                } label: {
                    Image(systemName: "trash")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.borderless)
                .disabled(vm.isBusy)
                .help("휴지통으로 이동")
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }

    // MARK: - Ring Chart

    private struct RingSlice: Identifiable {
        let id: String
        let groupId: String?
        let label: String
        let bytes: Int64
        let startFraction: Double
        let endFraction: Double
        let color: Color
    }

    private var ringSlices: [RingSlice] {
        let groups = vm.filteredGroups
        let total = groups.reduce(Int64(0)) { $0 + $1.totalBytes }
        guard total > 0 else { return [] }

        let maxSlices = 7
        let top = Array(groups.prefix(maxSlices))
        let restBytes = groups.dropFirst(maxSlices).reduce(Int64(0)) { $0 + $1.totalBytes }

        var raw: [(id: String, groupId: String?, label: String, bytes: Int64, color: Color)] =
            top.enumerated().map { idx, g in
                (g.id, g.id, g.name, g.totalBytes, sliceColor(for: g.safety, index: idx))
            }
        if restBytes > 0 {
            raw.append(("__others__", nil, "기타", restBytes, Color.gray.opacity(0.45)))
        }

        var cursor = 0.0
        var slices: [RingSlice] = []
        for item in raw {
            let fraction = Double(item.bytes) / Double(total)
            let start = cursor
            let end = min(1.0, cursor + fraction)
            slices.append(RingSlice(
                id: item.id,
                groupId: item.groupId,
                label: item.label,
                bytes: item.bytes,
                startFraction: start,
                endFraction: end,
                color: item.color
            ))
            cursor = end
        }
        return slices
    }

    private func sliceColor(for safety: SafetyLevel, index: Int) -> Color {
        let opacity = max(0.55, 0.95 - Double(index % 4) * 0.1)
        switch safety {
        case .safe: return Color.green.opacity(opacity)
        case .review: return Color.orange.opacity(opacity)
        case .keep: return Color.blue.opacity(opacity)
        }
    }

    private var ringChartSection: some View {
        let slices = ringSlices
        let totalBytes = vm.filteredGroups.reduce(Int64(0)) { $0 + $1.totalBytes }
        let centerTitle = vm.selectedGroup?.name ?? "표시 합계"
        let centerValue = ByteFormatter.string(from: vm.selectedGroup?.totalBytes ?? totalBytes)

        return VStack(spacing: 8) {
            ZStack {
                Circle()
                    .stroke(Color.primary.opacity(0.06), lineWidth: 20)

                ForEach(slices) { slice in
                    let isSelected = slice.groupId != nil && slice.groupId == vm.selectedGroupId
                    let gap = slices.count > 1 ? 0.004 : 0.0
                    let from = slice.startFraction + gap
                    let to = max(from, slice.endFraction - gap)
                    Circle()
                        .trim(from: from, to: to)
                        .stroke(
                            slice.color,
                            style: StrokeStyle(lineWidth: isSelected ? 24 : 18, lineCap: .butt)
                        )
                        .rotationEffect(.degrees(-90))
                        .allowsHitTesting(false)
                }

                VStack(spacing: 2) {
                    Text(centerValue)
                        .font(.headline.weight(.bold))
                        .monospacedDigit()
                    Text(centerTitle)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .frame(maxWidth: 92)
                }
                .allowsHitTesting(false)
            }
            .frame(width: 146, height: 146)
            .contentShape(Circle())
            .gesture(
                SpatialTapGesture()
                    .onEnded { value in
                        let center = CGPoint(x: 73, y: 73)
                        let dx = value.location.x - center.x
                        let dy = value.location.y - center.y
                        let dist = hypot(dx, dy)
                        guard dist >= 45 && dist <= 85 else { return }
                        var angle = atan2(dy, dx) + .pi / 2
                        if angle < 0 { angle += 2 * .pi }
                        let fraction = angle / (2 * .pi)
                        if let hit = slices.first(where: { fraction >= $0.startFraction && fraction <= $0.endFraction }),
                           let gid = hit.groupId {
                            vm.selectedGroupId = gid
                        }
                    }
            )
            .padding(.top, 6)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
        .background(Color(nsColor: .controlBackgroundColor).opacity(0.25))
    }

    private func trashConfirmationMessage(for entry: DiskEntry) -> String {
        let note = DiskMatcher.entryNote(for: entry)
        var lines = [
            "경로: \(entry.path)",
            "분류: \(entry.safety.label) · \(note)",
        ]
        switch entry.safety {
        case .safe:
            lines.append("임시 캐시로 분류된 항목입니다. 필요하면 휴지통에서 복원할 수 있습니다.")
        case .review:
            lines.append("주의: 설정이나 저장된 데이터가 포함될 수 있습니다. 사용 중인 앱인지 확인 후 이동하세요.")
        case .keep:
            lines.append("주의: 앱 실행 환경이나 대용량 모델 등 핵심 파일일 수 있습니다. 삭제 시 재설치·재다운로드가 필요할 수 있습니다.")
        }
        return lines.joined(separator: "\n")
    }

    private func shortPath(_ path: String) -> String {
        let home = NSHomeDirectory()
        return path.hasPrefix(home) ? "~" + path.dropFirst(home.count) : path
    }

    private func compactMetric(_ title: String, _ value: String, _ color: Color) -> some View {
        HStack(spacing: 4) {
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.callout.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(color)
        }
    }

    private func impactColor(_ level: ImpactLevel) -> Color {
        switch level {
        case .low: .green
        case .medium: .orange
        case .high: .red
        }
    }

    private func impactBadge(_ level: ImpactLevel) -> some View {
        let color = impactColor(level)
        return Text(level.label)
            .font(.caption2.weight(.semibold))
            .foregroundStyle(color)
            .padding(.horizontal, 6)
            .padding(.vertical, 1.5)
            .background(color.opacity(0.14))
            .clipShape(Capsule())
    }

    private func safetyBadge(_ safety: SafetyLevel, isSelectedRow: Bool) -> some View {
        if isSelectedRow {
            return Text(safety.label)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.white)
                .padding(.horizontal, 6)
                .padding(.vertical, 1)
                .background(Color.white.opacity(0.24))
                .clipShape(Capsule())
        }
        let color: Color = switch safety {
        case .safe: .green
        case .review: .orange
        case .keep: .blue
        }
        return Text(safety.label)
            .font(.caption2.weight(.semibold))
            .foregroundStyle(color)
            .padding(.horizontal, 6)
            .padding(.vertical, 1)
            .background(color.opacity(0.14))
            .clipShape(Capsule())
    }
}

// MARK: - Native AppKit File Drag Source for DiskLens.app Bundle

private struct AppBundleDragSourceRepresentable: NSViewRepresentable {
    let appURL: URL
    let icon: NSImage
    let onHoverChanged: (Bool) -> Void
    let onDragStarted: () -> Void

    func makeNSView(context: Context) -> AppBundleDragSourceView {
        let view = AppBundleDragSourceView()
        view.appURL = appURL
        view.dragIcon = icon
        view.onHoverChanged = onHoverChanged
        view.onDragStarted = onDragStarted
        return view
    }

    func updateNSView(_ nsView: AppBundleDragSourceView, context: Context) {
        nsView.appURL = appURL
        nsView.dragIcon = icon
        nsView.onHoverChanged = onHoverChanged
        nsView.onDragStarted = onDragStarted
    }
}

private final class AppBundleDragSourceView: NSView, NSDraggingSource {
    var appURL: URL = Bundle.main.bundleURL
    var dragIcon: NSImage = NSWorkspace.shared.icon(for: .applicationBundle)
    var onHoverChanged: ((Bool) -> Void)?
    var onDragStarted: (() -> Void)?

    private var mouseDownPoint: NSPoint?
    private var didStartDragInCurrentPress = false
    private var trackingAreaRef: NSTrackingArea?

    override var mouseDownCanMoveWindow: Bool { false }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let existing = trackingAreaRef {
            removeTrackingArea(existing)
        }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseEnteredAndExited, .cursorUpdate, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        trackingAreaRef = area
    }

    override func cursorUpdate(with event: NSEvent) {
        NSCursor.openHand.set()
    }

    override func mouseEntered(with event: NSEvent) {
        onHoverChanged?(true)
        NSCursor.openHand.set()
    }

    override func mouseExited(with event: NSEvent) {
        onHoverChanged?(false)
        NSCursor.arrow.set()
    }

    override func mouseDown(with event: NSEvent) {
        mouseDownPoint = convert(event.locationInWindow, from: nil)
        didStartDragInCurrentPress = false
        NSCursor.closedHand.set()
    }

    override func mouseUp(with event: NSEvent) {
        mouseDownPoint = nil
        didStartDragInCurrentPress = false
        NSCursor.openHand.set()
    }

    override func mouseDragged(with event: NSEvent) {
        guard !didStartDragInCurrentPress else { return }
        let current = convert(event.locationInWindow, from: nil)
        if let start = mouseDownPoint, hypot(current.x - start.x, current.y - start.y) < 3 {
            return
        }
        didStartDragInCurrentPress = true
        onDragStarted?()

        let fileURL = appURL.standardizedFileURL as NSURL
        let item = NSDraggingItem(pasteboardWriter: fileURL)

        let iconSize = NSSize(width: 56, height: 56)
        let previewImage = NSImage(size: iconSize, flipped: false) { rect in
            self.dragIcon.draw(in: rect)
            return true
        }
        let origin = NSPoint(x: current.x - iconSize.width / 2, y: current.y - iconSize.height / 2)
        item.setDraggingFrame(NSRect(origin: origin, size: iconSize), contents: previewImage)

        beginDraggingSession(with: [item], event: event, source: self)
    }

    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        context == .outsideApplication ? [.copy, .link, .generic] : []
    }

    func draggingSession(_ session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) {
        mouseDownPoint = nil
        didStartDragInCurrentPress = false
    }
}

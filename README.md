# DiskLens

macOS에서 용량을 크게 차지하는 앱 캐시·지원 폴더(`~/Library/Caches`, `~/Library/Application Support`)와 주요 개발 도구 숨김 폴더를 앱·도구 단위로 묶어 보여주고, 안전하게 정리할 수 있도록 만든 macOS 네이티브 앱 및 CLI 도구입니다.

## 왜 만들었나

macOS에서 저장 공간이 부족해지면 **'시스템 데이터'**가 수십 GB 이상 커져 있는 경우가 많습니다. 그중 상당 부분은 `~/Library/Caches`, `~/Library/Application Support`, Android SDK/AVD, Gradle 캐시, 로컬 AI 모델(`.lmstudio`, `.ollama`), Homebrew 캐시 등이 차지하고 있지만, 막상 정리하려 하면 다음이 늘 막막합니다.

- 이 폴더가 지금 설치된 **어느 앱·도구와 연결**되어 있는지 알기 어렵다.
- 지웠을 때 **단순 캐시라 재생성되는지**, 아니면 **설정·인증키·모델·가상 기기가 날아가는지** 판단하기 어렵다.
- 내 프로젝트나 자동 실행(`LaunchAgents`), AVD 설정 중 **실제로 이 경로를 참조하는 곳**이 있는지 확인하기 번거롭다.

DiskLens는 이 불편함을 줄이기 위해, **별도 공증 바이너리를 배포하는 대신 코드를 공유하고 각자 로컬에서 직접 빌드해 실행할 수 있는 경량 도구**로 만들었습니다.

## 주요 특징

- **임의 경로 영구 삭제(`rm -rf`) 없음 (안전 우선)**
  - 일반 폴더·파일에 대해 `rm -rf` 같은 영구 삭제 기능을 제공하지 않으며, **휴지통 이동**과 **Finder에서 열기**만 지원합니다.
  - Homebrew에 한해서만 공식 `brew cleanup --prune=all`(의존 패키지 자동 제거 비활성화: `HOMEBREW_NO_AUTOREMOVE=1`)을 실행합니다. 현재 사용 중인 최신 버전은 유지되지만, **다운로드 캐시와 이전 버전 설치본(구버전 Formula·Cask)**은 영구 삭제되며 실행 전 미리보기(`brew cleanup --prune=all -n`)와 동일한 범위를 정리합니다.
  - 민감한 인증키·전역 설정이 섞인 `~/.android`와 `~/.gradle`은 루트 통째 스캔을 피하고 안전한 하위 항목(`~/.android/avd`, `~/.android/cache`, `~/.gradle/caches`, `~/.gradle/wrapper/dists`, `~/.gradle/daemon`)만 분리 스캔합니다.
- **보호 경로 차단 (심볼릭 링크 해석 포함)**
  - **하위 경로까지 전체 차단**:
    - 시스템: `/System`, `/usr`, `/bin`, `/sbin`, `/var`, `/etc`, `/private/var`, `/private/etc`, `/Applications`, `/Library/Keychains`, `/opt/homebrew`
    - 홈 인증·키·전역 설정: `~/Library/Keychains`, `~/Library/Preferences`, `~/Library/Accounts`, `~/.ssh`, `~/.gnupg`, `~/.aws`, `~/.kube`, `~/.config`, `~/.docker/config.json`, `~/.android/debug.keystore`, `~/.android/adbkey`, `~/.android/adbkey.pub`, `~/.gradle/gradle.properties`, `~/.gradle/init.d`
    - 홈 사용자 데이터·앱: `~/Applications`, `~/Desktop`, `~/Documents`, `~/Pictures`, `~/Movies`, `~/Music`, `~/Library/Mobile Documents`(iCloud Drive), `~/Library/CloudStorage`(Google Drive 등 클라우드 동기화 폴더), `~/Library/Mail`, `~/Library/Messages`, `~/Library/Application Support/MobileSync`(iOS 백업)
  - **루트 폴더 자체만 차단 (하위 개별 항목·캐시 정리는 허용)**:
    - 시스템: `/`, `/Library`, `/Users`, `/Volumes`
    - 홈: `~`, `~/Library`, `~/Library/Application Support`, `~/Library/Caches`, `~/Library/Containers`, `~/Library/Group Containers`, `~/Downloads`, `~/.android`, `~/.gradle`, `~/.docker`
- **링 차트 시각화 · 영향도 안내 · 참조 위치("쓰이는 곳") 탐색**
  - 설치된 앱과 캐시·데이터·숨김 폴더를 자동 매칭해 앱 단위로 묶어 링 차트와 목록으로 보여줍니다.
  - 항목별로 **안전 / 확인 / 유지** 분류와 "무엇인가요 / 지우면 어떻게 되나요" 영향도 설명을 제공합니다. 권한 제한으로 일부만 스캔된 폴더는 자동으로 `'확인'` 등급으로 강등됩니다.
  - Android AVD(`config.ini`), `LaunchAgents`, 홈 작업 폴더(`~/Developer`, `~/Projects`, `~/Code`, `~/workspace`, `~/repos`) 내 참조 위치를 찾아줍니다.
- **GUI와 코어를 공유하는 JSON CLI (`disklens-cli`)**
  - 앱(`DiskLensApp`)과 CLI(`disklens-cli`)가 동일한 `DiskLensCore` 엔진을 사용합니다.
  - `--help`/`-h`를 제외한 모든 출력은 구조화된 JSON이며, 쓰기 작업(`brew-clean`, `trash`)에는 `--confirm yes` 확인 플래그가 필요합니다. 자세한 CLI 명세는 [docs/agent-cli.md](docs/agent-cli.md)를 참고하세요.

## 스캔 범위 및 한계

DiskLens는 사용자가 자주 정리하게 되는 주요 캐시·앱 지원·개발 도구 경로에 집중하며, macOS 전체 '시스템 데이터'를 100% 포괄하지는 않습니다.

- **현재 스캔 대상** (10 MB 이상 항목 표시 + Homebrew 정리 대상)
  - `~/Library/Caches` (Homebrew 제외)
  - `~/Library/Application Support`
  - `~/Library/Android`, `~/.android/avd`, `~/.android/cache`
  - `~/.gradle/caches`, `~/.gradle/wrapper/dists`, `~/.gradle/daemon`
  - `~/.lmstudio`, `~/.ollama`, `~/.docker`(CLI 설정·인증·플러그인), `~/.cache`, `~/.npm`
  - Homebrew `brew cleanup --prune=all -n` 대상
- **현재 스캔하지 않는 주요 경로**
  - `~/Library/Developer` (Xcode DerivedData·시뮬레이터·아카이브)
  - `~/Library/Containers` (Docker 가상 디스크 `Docker.raw` 및 샌드박스 앱 데이터)
  - `~/Library/Group Containers`, `~/Library/Logs`
  - Time Machine 로컬 스냅샷 및 macOS 시스템 볼륨 내부 영역

## 선택적 외부 도구

아래 도구가 설치되어 있으면 추가 기능이 자동으로 활성화됩니다. 설치되어 있지 않아도 앱과 기본 디스크 스캔은 정상 동작하며, 참조 검사("쓰이는 곳")에서 건너뛴 도구가 있으면 UI에 안내가 표시됩니다.

- `brew` (Homebrew): Homebrew 정리 대상 미리보기 및 `brew cleanup` 실행
- `rg` (ripgrep): 작업 폴더(`~/Developer`, `~/Projects`, `~/Code`, `~/workspace`, `~/repos`) 내 참조 파일 검색
- `fd`: 작업 폴더 내 Android `gradlew` 프로젝트 탐색

## 로컬 빌드 및 실행

DiskLens는 별도 배포용 바이너리를 제공하지 않으며, 로컬 Mac에서 직접 빌드해 실행합니다.

### 요구 사양
- macOS 14 (Sonoma) 이상
- Swift 6 / Xcode 16 이상

### 앱 바로 실행
```bash
swift run DiskLensApp
```

### `.app` 번들 빌드 (로컬 ad-hoc 서명)
```bash
./scripts/build-app.sh
open .build/app.noindex/DiskLens.app
```

필요한 경우 환경 변수로 번들 ID나 코드 서명 인증서를 지정할 수 있습니다.

```bash
BUNDLE_ID=com.example.disklens CODESIGN_IDENTITY="Apple Development: ..." ./scripts/build-app.sh
```

### CLI 실행
```bash
# 실제 로컬 디스크 스캔 (JSON 출력)
swift run disklens-cli scan

# 샘플 픽스처 데이터로 출력 형식 미리 확인
swift run disklens-cli scan --fixture

# Homebrew 정리 대상 미리보기
swift run disklens-cli brew-preview
```

> **공유 시 주의**: 실제 `disklens-cli scan` 출력 JSON에는 로컬 경로·설치된 앱·사용 기록이 포함되므로, GitHub 이슈 등에 공유할 때는 개인정보를 마스킹하거나 `--fixture` 출력을 사용해 주세요.

### 테스트 실행
```bash
swift test
```

## 권한 안내 (전체 디스크 접근 권한)

macOS 보안 정책상 `~/Library` 하위 일부 폴더를 정확하게 읽으려면 **전체 디스크 접근 권한(Full Disk Access)**이 필요할 수 있습니다.

1. **시스템 설정 > 개인정보 보호 및 보안 > 전체 디스크 접근 권한**으로 이동합니다.
2. 빌드한 `DiskLens.app` (또는 CLI를 실행하는 터미널 앱)을 목록에 추가하고 허용합니다.
3. 앱을 다시 실행한 뒤 `⌘R`로 재스캔합니다.

> 권한이 없어도 접근 가능한 경로는 정상 스캔되며, 제한된 폴더가 감지되면 해당 항목에 `'일부 권한 제한'` 배지(자동 `'확인'` 강등)와 좌측 하단 설정 바로가기 배너가 표시됩니다.

## 라이선스

[MIT License](LICENSE)

# DiskLens

macOS의 **'시스템 데이터'**와 홈 숨김 폴더(`~/.*`) 전체를 동적으로 스캔해 앱·도구 단위로 묶어 보여주고, 삭제 영향도를 판단해 안전하게 정리할 수 있도록 만든 macOS 네이티브 앱 및 CLI 도구입니다.

![DiskLens 메인 화면 스크린샷](docs/screenshot.png)

> 위 스크린샷은 샘플 데이터(`FixtureData`)를 사용한 이전 화면입니다. v0.2.0에서는 시스템 데이터와 홈 숨김 용량을 따로 표시합니다.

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
    - 시스템: `/System`, `/Library`, `/usr`, `/bin`, `/sbin`, `/var`, `/etc`, `/private/var`, `/private/etc`, `/private/tmp`, `/Applications`, `/opt`, `/cores`
    - 홈 인증·키·전역 설정: `~/Library/Keychains`, `~/Library/Preferences`, `~/Library/Accounts`, `~/Library/Passwords`, `~/Library/Developer/Xcode/UserData`, `~/.Trash`, `~/.ssh`, `~/.gnupg`, `~/.aws`, `~/.kube`, `~/.config`, `~/.docker/config.json`, `~/.android/debug.keystore`, `~/.android/adbkey`, `~/.android/adbkey.pub`, `~/.gradle/gradle.properties`, `~/.gradle/init.d`
    - 홈 사용자 데이터·기본 앱 DB: `~/Applications`, `~/Desktop`, `~/Documents`, `~/Pictures`, `~/Movies`, `~/Music`, `~/Library/Mobile Documents`(iCloud Drive), `~/Library/CloudStorage`(클라우드 동기화), `~/Library/Mail`, `~/Library/Messages`, `~/Library/Safari`, `~/Library/Cookies`, `~/Library/Calendars`, `~/Library/Contacts`, `~/Library/Reminders`, `~/Library/Notes`, `~/Library/Metadata`, `~/Library/Application Support/MobileSync`(iOS 백업), `~/Library/Application Support/AddressBook`, `~/Library/Containers/com.apple.*`, `~/Library/Group Containers/*com.apple.*`, `~/Library/Application Support/com.apple.*`
  - **루트 폴더 자체만 차단 (하위 개별 항목·캐시 정리는 허용)**:
    - 시스템: `/`, `/Users`, `/Users/Shared`, `/Volumes`, `/private`, `/opt`
    - 홈: `~`, `~/Library`, `~/Library/Application Support`, `~/Library/Caches`, `~/Library/Containers`, `~/Library/Group Containers`, `~/Library/Developer`, `~/Library/Developer/Xcode`, `~/Library/Developer/CoreSimulator`, `~/Library/Logs`, `~/Library/Saved Application State`, `~/Library/HTTPStorages`, `~/Library/WebKit`, `~/Downloads`, `~/.android`, `~/.gradle`, `~/.docker`
- **링 차트 시각화 · 영향도 안내 · 참조 위치("쓰이는 곳") 탐색**
  - 설치된 앱과 캐시·데이터·숨김 폴더를 자동 매칭해 앱 단위로 묶어 링 차트와 목록으로 보여줍니다.
  - 항목별로 **안전 / 확인 / 유지** 분류와 "무엇인가요 / 지우면 어떻게 되나요" 영향도 설명을 제공합니다. 권한 제한으로 일부만 스캔된 폴더는 자동으로 `'확인'` 등급으로 강등됩니다.
  - Android AVD(`config.ini`), `LaunchAgents`, 홈 작업 폴더(`~/Developer`, `~/Projects`, `~/Code`, `~/workspace`, `~/repos`) 내 참조 위치를 찾아줍니다.
- **GUI와 코어를 공유하는 JSON CLI (`disklens-cli`)**
  - 앱(`DiskLensApp`)과 CLI(`disklens-cli`)가 동일한 `DiskLensCore` 엔진을 사용합니다.
  - `--help`/`-h`를 제외한 모든 출력은 구조화된 JSON이며, 쓰기 작업(`brew-clean`, `trash`)에는 `--confirm yes` 확인 플래그가 필요합니다. 자세한 CLI 명세는 [docs/agent-cli.md](docs/agent-cli.md)를 참고하세요.

## 시스템 데이터 스캔 구조

DiskLens는 고정된 몇 개 경로만 찍어 보는 대신, macOS 데이터 볼륨의 **시스템 데이터**와 **홈 숨김 폴더** 영역 전체를 동적으로 탐색(10 MB 이상 항목 표시 + Homebrew 정리 대상)하여 무엇이 공간을 차지하는지 빠짐없이 보여줍니다.

- **사용자 라이브러리 (`~/Library/*` 전체 동적 스캔)**
  - 앱·도구별 세분화 매칭: `Caches`, `Application Support`, `Containers`(Docker 가상 디스크 `Docker.raw`·샌드박스 앱), `Group Containers`, `Developer`(`Xcode/DerivedData`, `Archives`, `DeviceSupport`, `CoreSimulator`), `Logs`, `Saved Application State`, `WebKit`, `HTTPStorages`, `CloudStorage`
  - 그 외 `~/Library` 직속의 모든 폴더(`Android` SDK 등) 자동 탐색 및 Apple 기본 서비스·DB(`com.apple.*`, `Keychains`, `Notes`, `Safari`, `Mail`, `Messages` 등) 자동 보호(`유지`)
- **홈 숨김 폴더 (`~/.*` 전체 동적 스캔, `.Trash` 제외)**
  - `.lmstudio`, `.ollama`, `.cache`, `.npm`, `.docker`, `.cargo`, `.rustup`, `.local`, `.uv`, `.bun`, `.pnpm-store`, `.pyenv`, `.nvm`, `.vscode`, `.cursor` 등 설치된 모든 숨김 폴더 자동 탐색
  - 인증키·전역 설정이 공존하는 `~/.android`(`avd`, `cache` 등)와 `~/.gradle`(`caches`, `wrapper/dists`, `daemon` 등)은 안전한 하위 경로만 분리 스캔
- **공용 및 macOS 시스템 영역**
  - `/Library/*` (공용 앱 지원·캐시·CommandLineTools·시뮬레이터 런타임 등)
  - `/private/var/*` (가상 메모리 스왑 `vm`, 시스템 캐시 `folders`, `db`, `log` 등 — 가상 마운트 볼륨 중복 집계 제외)
  - `/System/Library/AssetsV2` 등 시스템 온디맨드 자산(Apple Intelligence·음성 자산), `/opt/*`(`Homebrew` 설치 패키지 중복 차감), `/usr/local/*`, `/cores`
  - `/Users/Shared` 자체와 하위의 `adi`, `SC Info`는 보호됩니다. 일반 하위 항목은 휴지통으로 옮길 수 있으므로 다른 사용자가 쓰는지 먼저 확인하세요.
  - Homebrew `brew cleanup --prune=all -n` 정리 대상
- **참고 (APFS 스냅샷 및 권한)**
  - Time Machine 로컬 APFS 스냅샷은 일반 디렉토리 파일이 아닌 파일시스템 블록 스냅샷이므로 파일 합계와는 별도로 macOS가 공간 부족 시 자동 회수합니다.
  - 루트(`root`) 전용 시스템 폴더나 **전체 디스크 접근 권한** 허용 전의 일부 `~/Library` 폴더는 읽을 수 있는 범위까지만 집계되며 `'일부 권한 제한'` 배지가 표시됩니다.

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

빌드한 **DiskLens.app**을 처음 실행할 때 보호된 폴더에 접근할 수 없거나 권한을 확인하지 못하면, 스캔 전에 앱 안내와 시스템 설정이 열립니다. 시스템 설정은 사용자별로 한 번만 자동으로 열립니다. 빌드 명령이나 `swift run`, CLI 실행은 시스템 설정을 자동으로 열지 않습니다.

1. **시스템 설정 → 개인정보 보호 및 보안 → 전체 디스크 접근 권한**을 선택합니다. [macOS 27.3부터 상세 화면 바로 가기 지원이 종료](https://developer.apple.com/documentation/macos-release-notes/macos-27_3-release-notes)되어 목록에서 직접 선택해야 합니다. 항목이 보이지 않으면 아래로 스크롤하세요. 이전 버전에서는 상세 화면을 바로 열고 앱 카드를 끌어 놓을 수 있습니다.
2. **추가(+)**를 누르고 실행 중인 **DiskLens.app**을 선택합니다. 파일을 찾기 어려우면 DiskLens의 **경로 복사**를 누른 다음 앱 선택 창에서 **⇧⌘G**를 눌러 붙여넣습니다. 이미 목록에 있으면 앱 옆의 스위치를 켭니다.
3. macOS에서 접근 범위를 물으면 [보호된 폴더만 선택하거나 전체 디스크 접근 권한을 허용](https://support.apple.com/ko-kr/149699)할 수 있습니다. 전체 권한을 허용하면 앱이 개인 파일을 읽고 변경할 수 있으므로 필요한 범위를 검토하세요.
4. DiskLens가 접근을 확인하면 자동으로 스캔합니다. macOS에서 재실행을 요청하면 앱을 다시 엽니다.

전체 권한을 허용하지 않아도 **허용된 범위만 스캔하기**를 선택할 수 있습니다. 나중에 결과 화면 왼쪽 아래의 **권한 설정**에서 안내를 다시 열 수 있습니다. CLI로 스캔할 때는 실행한 터미널의 권한이 적용됩니다.

### 시스템 설정 창의 붉은 테두리

macOS 27.3 이상에서 DiskLens가 설정 목록을 열면 시스템 설정 창 위에 약 4초 동안 안내가 표시됩니다. 한국어 macOS 27.3.1의 740 × 1050pt 창에서는 목록을 끝까지 내린 위치를 기준으로 **전체 디스크 접근 권한** 행을 붉은 테두리로 강조합니다. 다른 배치에서는 설정 창 제목 막대에 항목 이름을 표시합니다.

이 안내는 화면 기록이나 손쉬운 사용 권한을 요청하지 않습니다. 창 위치와 크기를 기준으로 표시하므로 글자 크기나 스크롤 위치가 다르면 테두리가 어긋날 수 있습니다. 항목 이름을 확인하고 직접 선택하세요.

## 라이선스

[MIT License](LICENSE)

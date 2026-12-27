# DiskLens CLI

실행 경로: `disklens-cli` (Swift Package 빌드 산출물 `.build/debug/disklens-cli` 또는 `.build/release/disklens-cli`)

## 명령 표

| 명령 | 설명 | 쓰기 여부 |
|---|---|---|
| `disklens-cli scan [--fixture]` | 앱·폴더·매칭·용량 스캔 JSON 반환 | 읽기 전용 |
| `disklens-cli brew-preview [--fixture]` | `brew cleanup --prune=all -n` 정리 대상 미리보기 (`HOMEBREW_NO_AUTOREMOVE=1`, 실패 시 `command_failed`) | 읽기 전용 |
| `disklens-cli brew-clean --confirm yes [--fixture]` | `brew cleanup --prune=all` 실행 (`HOMEBREW_NO_AUTOREMOVE=1`, 다운로드 캐시 및 이전 버전 설치본 영구 삭제) | 쓰기 |
| `disklens-cli trash --path <절대경로> --confirm yes` | 지정 경로를 휴지통으로 이동 | 쓰기 |
| `disklens-cli --help` / `-h` | 일반 텍스트 사용법 출력 | 읽기 전용 |
| `disklens-cli --version` / `-v` | 버전 JSON 출력 | 읽기 전용 |

## 보호 경로 차단 규칙 (`trash`)

심볼릭 링크 대상 경로까지 해석해 아래 경로의 휴지통 이동을 거부(`protected_path`, 종료 코드 `1`)합니다.

- **하위 경로까지 전체 차단**:
  - 시스템: `/System`, `/Library`, `/usr`, `/bin`, `/sbin`, `/var`, `/etc`, `/private/var`, `/private/etc`, `/private/tmp`, `/Applications`, `/opt`, `/cores`
  - 홈 인증·키·전역 설정: `~/Library/Keychains`, `~/Library/Preferences`, `~/Library/Accounts`, `~/Library/Passwords`, `~/Library/Developer/Xcode/UserData`, `~/.Trash`, `~/.ssh`, `~/.gnupg`, `~/.aws`, `~/.kube`, `~/.config`, `~/.docker/config.json`, `~/.android/debug.keystore`, `~/.android/adbkey`, `~/.android/adbkey.pub`, `~/.gradle/gradle.properties`, `~/.gradle/init.d`
  - 홈 사용자 데이터·기본 앱 DB: `~/Applications`, `~/Desktop`, `~/Documents`, `~/Pictures`, `~/Movies`, `~/Music`, `~/Library/Mobile Documents`, `~/Library/CloudStorage`, `~/Library/Mail`, `~/Library/Messages`, `~/Library/Safari`, `~/Library/Cookies`, `~/Library/Calendars`, `~/Library/Contacts`, `~/Library/Reminders`, `~/Library/Notes`, `~/Library/Metadata`, `~/Library/Application Support/MobileSync`, `~/Library/Application Support/AddressBook`, `~/Library/Containers/com.apple.*`, `~/Library/Group Containers/*com.apple.*`, `~/Library/Application Support/com.apple.*`
- **루트 폴더 자체만 차단 (하위 개별 항목·캐시 정리는 허용)**:
  - 시스템: `/`, `/Users`, `/Users/Shared`, `/Volumes`, `/private`, `/opt`
  - 홈: `~`, `~/Library`, `~/Library/Application Support`, `~/Library/Caches`, `~/Library/Containers`, `~/Library/Group Containers`, `~/Library/Developer`, `~/Library/Developer/Xcode`, `~/Library/Developer/CoreSimulator`, `~/Library/Logs`, `~/Library/Saved Application State`, `~/Library/HTTPStorages`, `~/Library/WebKit`, `~/Downloads`, `~/.android`, `~/.gradle`, `~/.docker`

## 하지 말 것
- 임의 경로에 대한 영구 삭제(`rm -rf`)를 실행하지 않는다. (일반 폴더·파일은 휴지통 이동만 지원하며, Homebrew에 한해서만 공식 `brew cleanup --prune=all`로 다운로드 캐시 및 이전 버전 설치본을 정리한다.)
- 사용자 확인 없이 `--confirm yes`를 붙이지 않는다.

## 인자 검증 및 출력 형식
- `--help` / `-h`만 일반 사용법 텍스트를 출력하며, `--version`을 포함한 **나머지 모든 명령과 오류는 JSON**으로 출력한다.
- 허용되지 않은 옵션, 중복 옵션, 값 누락, 상대 경로(`--path`가 `/`로 시작하지 않음), 불필요한 위치 인자, `--confirm yes` 누락은 실행 전 즉시 거부(종료 코드 `2`)한다.
- 성공: `{"ok": true, "status": "<status>", "result": {...}}` (종료 코드 `0`)
- 실패: `{"ok": false, "error": {"code": "<code>", "message": "<msg>"}}` (런타임·보호 경로·미존재·명령 실패 `1`, 사용법·인자·상대 경로·확인 플래그 오류 `2`)

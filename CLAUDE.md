# DiskLens

macOS '시스템 데이터'와 홈 숨김 폴더의 용량을 앱·도구 단위로 시각화하고 안전하게 정리하는 오픈소스 앱/CLI 프로젝트.

## 설계 원칙
- **간결한 시각화**: 장문 설명 대신 용량, 링 차트, 앱 아이콘, 안전도·영향도 배지로 한눈에 파악한다.
- **안전 우선**: 임의 경로 영구 삭제(`rm -rf`)를 제공하지 않는다. 일반 폴더·파일은 Finder 열기와 휴지통 이동만 지원하며, Homebrew에 한해서만 공식 `brew cleanup --prune=all`(의존 패키지 자동 제거 비활성화, 다운로드 캐시 및 이전 버전 설치본 영구 삭제)을 실행한다. 시스템 및 핵심 개인 경로는 차단한다.
- **단일 코어**: GUI(`DiskLensApp`)와 CLI(`disklens-cli`) 모두 `DiskLensCore`를 공유한다.
- **구조화된 CLI 출력**: `--help`/`-h`(일반 텍스트)를 제외한 모든 명령과 오류는 JSON (`{ok, status, result}` / `{ok:false, error:{code, message}}`)으로 응답한다. 쓰기 명령(`brew-clean`, `trash`)은 `--confirm yes`가 필수다.
- **로컬 빌드 우선**: 별도 공증 바이너리 대신 macOS 로컬 환경에서 직접 빌드·실행할 수 있도록 중립적인 설정과 환경 변수 오버라이드(`BUNDLE_ID`, `CODESIGN_IDENTITY`)를 유지한다.

<img src="docs/icon.png" width="96" alt="">

# CapToss

[English](README.md) | **한국어**

맥의 노치에서 스크린샷과 파일을 SSH 서버로 바로 던져 넣는 앱입니다.

원격 셸에서 작업할 때(예: SSH로 붙어서 Claude Code 사용) 노트북에서 찍은 스크린샷은 원격 세션에 붙여넣을 수 없습니다. CapToss는 이 문제를 해결합니다. 노치에 마우스를 올리고 붙여넣거나 끌어다 놓으면 파일이 업로드되고, **원격 경로가 클립보드에 복사**되어 터미널에 바로 붙여넣을 수 있습니다.

![CapToss 트레이](docs/tray.png)

## 사용법

1. 포인터를 노치로 가져가거나 파일을 노치로 끌고 가면 트레이가 열립니다.
2. `⌘V`로 클립보드 내용(`⌃⇧⌘4` 스크린샷, 복사한 파일)을 보내거나, 파일/폴더를 끌어다 놓습니다.
3. 파일이 원격 서버의 폴더(기본값 `/tmp/captoss`)에 올라가고 원격 경로가 복사됩니다.
4. SSH 세션에서 `⌘V`.

노치가 없는 디스플레이에서는 화면 상단 중앙의 얇은 띠가 같은 역할을 합니다.

## 요구 사항

- macOS 13 이상
- 터미널에서 `ssh <호스트>`가 **비밀번호 입력 없이** 접속되는 서버 (키 또는 에이전트 인증)
- 원격 서버의 POSIX 셸 (Linux, macOS, BSD)

CapToss는 시스템의 `ssh`를 그대로 호출하므로 `~/.ssh/config`의 설정이 모두 적용됩니다: 별칭, `ProxyJump`, `ProxyCommand`, Tailscale 이름, `IdentityAgent`, `ControlMaster`. Tailscale 같은 특정 네트워크가 필요하지 않고, 서버에 따로 설치할 것도 없습니다.

## 빌드

Xcode Command Line Tools만 있으면 됩니다.

```sh
scripts/build-app.sh --run       # build/CapToss.app 빌드(ad-hoc 서명) 후 실행
scripts/build-app.sh --install   # 위와 같지만 /Applications에 설치
```

### 릴리스 빌드와 Gatekeeper

`scripts/build-app.sh --zip`은 `build/CapToss.zip`을 만듭니다. Apple Developer ID가 없으면 앱이 ad-hoc 서명만 되므로, 내려받은 앱은 격리 속성을 지우기 전까지 Gatekeeper에 막힙니다.

```sh
xattr -dr com.apple.quarantine /Applications/CapToss.app
```

경고 없이 열리는 빌드를 배포하려면 스크립트를 실행할 때 `SIGN_IDENTITY`(Developer ID Application 인증서)와 `NOTARY_PROFILE`(`notarytool` 키체인 프로필)을 지정하세요. 그러면 hardened runtime으로 서명하고 공증과 스테이플까지 수행합니다.

소스에서 직접 빌드하면 이 과정이 필요 없습니다.

## 설정

트레이(`~/.ssh/config`의 `Host` 항목이 나열됨)나 메뉴 막대 아이콘에서 호스트를 고릅니다.

메뉴 막대 아이콘 또는 트레이의 톱니 버튼:

| 설정 | 기본값 | 설명 |
| --- | --- | --- |
| 호스트 | 없음 | `ssh`로 접속 가능한 대상 |
| 원격 폴더 | `/tmp/captoss` | 권한 700으로 생성. `~/…`는 원격 홈 기준 |
| 자동 정리 | 1일 | 업로드할 때마다 원격 폴더에서 이 기간이 지난 CapToss 업로드(`ct-*`)를 삭제 |
| 로그인 시 실행 | 꺼짐 | |

## 명령줄

```sh
CapToss.app/Contents/MacOS/CapToss --send shot.png [--host myhost]   # 원격 경로를 출력
CapToss.app/Contents/MacOS/CapToss --paste                           # 클립보드를 업로드
```

## 참고

- 업로드되는 이름은 ASCII의 셸 안전한 형태로 바뀝니다: `ct-MMdd-HHmmss-<이름>`.
- 폴더는 `tar`로 전송합니다.
- 호스트에 연결 공유 설정이 없으면 CapToss가 자체 `ControlMaster` 소켓을 10분간 유지해서 반복 업로드가 즉시 끝납니다.
- 앱은 샌드박스를 쓰지 않습니다(사용자의 설정과 키로 `ssh`를 실행해야 하기 때문).

## 라이선스

MIT. [LICENSE](LICENSE) 참고.

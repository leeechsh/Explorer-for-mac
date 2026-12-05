<div align="center">

[English](README.md) · **한국어** · [日本語](README.ja.md) · [简体中文](README.zh-CN.md) · [Español](README.es.md) · [Deutsch](README.de.md) · [Français](README.fr.md)

<img src="docs/images/icon.png" width="128" alt="탐색기 아이콘">

# Explorer for Mac

**익숙한 Windows 11 파일 탐색기를 macOS 네이티브 앱으로.**

Enter 로 열고, F2 로 이름을 바꾸고, 잘라내기와 붙여넣기가 됩니다.<br>
주소 표시줄에 경로를 바로 입력할 수 있습니다. 모양은 깔끔한 Mac 앱 그대로입니다.

[![최신 릴리스](https://img.shields.io/github/v/release/vp-k/explorer-for-mac?label=release&color=2f6fde)](https://github.com/vp-k/explorer-for-mac/releases/latest)
[![macOS 14+](https://img.shields.io/badge/macOS-14%2B-000000?logo=apple)](#요구-사항)
[![Swift 6](https://img.shields.io/badge/Swift-6-F05138?logo=swift&logoColor=white)](https://swift.org)
[![Apple 공증](https://img.shields.io/badge/Apple-notarized-34c759)](#설치)
[![MIT 라이선스](https://img.shields.io/badge/license-MIT-blue)](LICENSE)

[**내려받기**](https://github.com/vp-k/explorer-for-mac/releases/latest) ·
[기능](#기능) ·
[단축키](#단축키) ·
[직접 빌드](#직접-빌드)

<br>

<img src="docs/images/demo-ko.gif" width="820" alt="데모: Enter 로 열기, F2 이름 바꾸기, 잘라내기와 붙여넣기, 경로 입력, 내 Mac, 탭">

</div>

## 왜 만들었나

Windows 에서 Mac 으로 오면 파일 관리부터 다시 배워야 합니다.
Finder 는 Return 을 누르면 이름을 바꿉니다. 잘라내기가 없고 Backspace 도 동작하지 않습니다.
경로를 입력할 주소 표시줄도 없습니다.

Explorer for Mac 은 Windows 습관을 그대로 살린 Mac 앱입니다.
포팅이나 웹 래퍼가 아닙니다. Swift 와 AppKit 으로 만들어 바로 켜지고, 시스템 테마와 언어를 따릅니다.

| 하고 싶은 것 | Explorer for Mac | Finder |
|---|---|---|
| 선택한 항목 열기 | <kbd>Enter</kbd> | <kbd>⌘</kbd> <kbd>↓</kbd>. Return 은 이름 바꾸기 |
| 이름 바꾸기 | <kbd>F2</kbd> | <kbd>Return</kbd> |
| 잘라내기 후 붙여넣기 | <kbd>⌘</kbd> <kbd>X</kbd> 후 <kbd>⌘</kbd> <kbd>V</kbd> | 복사 후 <kbd>⌥</kbd> <kbd>⌘</kbd> <kbd>V</kbd> 만 |
| 뒤로 | <kbd>Backspace</kbd> | <kbd>⌘</kbd> <kbd>[</kbd> |
| 상위 폴더 | <kbd>⌥</kbd> <kbd>↑</kbd> | <kbd>⌘</kbd> <kbd>↑</kbd> |
| 경로 입력 | 주소 표시줄에서 <kbd>⌘</kbd> <kbd>L</kbd>, <kbd>⌥</kbd> <kbd>D</kbd>, <kbd>F4</kbd> | 별도 대화상자 |
| 폴더 먼저 보기 | 항상. 숫자도 자연 순서로 정렬 | 설정 필요 |
| 새 텍스트 문서 | 새로 만들기 ▸ 텍스트 문서 | 없음 |
| 경로 복사 | 우클릭 ▸ 경로로 복사 | <kbd>⌥</kbd> 누른 채 우클릭 |
| 같은 폴더에 붙여넣기 | `보고서 - 복사본.txt` | `보고서 복사본.txt` |
| 폴더를 같은 이름 폴더에 복사 | Windows 처럼 내용 병합 | 폴더 전체 교체 |

> [!TIP]
> Windows 의 <kbd>Ctrl</kbd> 단축키도 대부분 됩니다. 한글 입력 상태에서도 <kbd>Ctrl</kbd> <kbd>C</kbd> 와 <kbd>Ctrl</kbd> <kbd>V</kbd> 가 동작합니다.

## 기능

### 탐색
- **경로 조각 주소 표시줄.** 조각을 눌러 이동하고, 옆의 `›` 로 하위 폴더를 고릅니다.
- **경로 직접 입력.** `~`, 역슬래시, `%USERPROFILE%` 을 받습니다.
- **탭.** 새 탭에서 열고, 끌어서 순서를 바꾸고, <kbd>Ctrl</kbd> <kbd>Tab</kbd> 으로 넘깁니다.
- **탐색 창.** 홈, 빠른 액세스, 디스크 사용량이 보이는 내 Mac, 휴지통이 있습니다.
- **빠른 액세스.** 폴더를 끌어다 놓거나 우클릭으로 고정합니다. 지금 폴더도 고정할 수 있고, 끌어서 순서를 바꿉니다.
- **내 Mac 화면.** Windows 의 내 PC 처럼 기본 폴더와 디스크 여유 공간을 보여 줍니다.

### 파일
- **잘라내기, 복사, 붙여넣기.** 폴더, 탭, 창 사이에서 됩니다. 잘라낸 항목은 흐리게 보입니다.
- **실행 취소와 다시 실행.** 이동, 복사, 이름 바꾸기, 새 항목, 휴지통에 적용됩니다.
- **충돌 대화상자.** 바꾸기, 건너뛰기, 둘 다 유지를 고르고 모두에 적용할 수 있습니다.
- **진행률 창.** 속도와 남은 시간을 보여 줍니다. 취소하면 복사한 것을 되돌립니다.
- **새 폴더와 새 텍스트 문서.** 만들자마자 이름을 바꿀 수 있습니다.
- **ZIP.** 압축하기와 압축 풀기. 한글 파일 이름은 UTF-8 로 표시합니다.
- **검색.** 지금 폴더와 하위 폴더에서 `*.pdf` 같은 와일드카드로 찾습니다.

### 보기
- **자세히, 목록, 보통 아이콘, 큰 아이콘.** <kbd>⌘</kbd> <kbd>1</kbd> ~ <kbd>⌘</kbd> <kbd>4</kbd> 로 바꿉니다.
- **정렬.** 이름, 수정한 날짜, 유형, 크기, 만든 날짜. 폴더가 항상 먼저입니다.
- **미리 보기 창.** 이미지, 텍스트, 그 밖에 Quick Look 이 보여 주는 파일.
- **속성 창.** 크기, 내용, 날짜, 위치.
- **숨긴 항목**과 **파일 확장명** 표시를 켜고 끕니다.

### Mac 앱답게
- 라이트, 다크, 시스템 테마
- 영어, 한국어, 일본어, 중국어 간체, 스페인어, 독일어, 프랑스어. 시스템 언어를 따릅니다.
- Apple 실리콘과 Intel 을 모두 지원하는 유니버설 앱
- Developer ID 서명과 Apple 공증
- 새 버전이 나오면 알려 줍니다. 사용 기록 수집과 계정은 없습니다.

## 스크린샷

<table>
  <tr>
    <td width="50%"><img src="docs/images/this-mac.png" alt="내 Mac 화면"></td>
    <td width="50%"><img src="docs/images/icons-dark.png" alt="다크 모드 큰 아이콘 보기"></td>
  </tr>
  <tr>
    <td align="center"><b>내 Mac</b> 기본 폴더와 디스크 사용량</td>
    <td align="center">다크 모드 <b>큰 아이콘</b></td>
  </tr>
  <tr>
    <td width="50%"><img src="docs/images/tabs.png" alt="탭이 많을 때 화살표"></td>
    <td width="50%"><img src="docs/images/details-light.png" alt="영어 화면 자세히 보기"></td>
  </tr>
  <tr>
    <td align="center">탭이 많으면 넘겨 보는 <b>탭 줄</b></td>
    <td align="center"><b>영어</b> 화면, 라이트 모드</td>
  </tr>
</table>

## 설치

[Homebrew](https://brew.sh) 를 쓰면 한 줄로 설치합니다.

```sh
brew install --cask vp-k/tap/explorer-for-mac
```

업데이트는 `brew upgrade --cask explorer-for-mac` 로 합니다.

직접 설치하려면 이렇게 합니다.

1. [최신 릴리스](https://github.com/vp-k/explorer-for-mac/releases/latest)에서 `Explorer-x.y.z.zip` 을 받습니다.
2. 압축을 풀고 **Explorer.app** 을 **응용 프로그램** 폴더로 옮깁니다.
3. 실행합니다.

Apple 공증을 받은 앱이라 보안 경고 없이 열립니다.

### 요구 사항

- macOS 14 Sonoma 이상
- Apple 실리콘 또는 Intel Mac

### 권한

데스크탑, 문서, 다운로드 같은 폴더를 처음 열면 macOS 가 접근 허용을 물을 수 있습니다.
**허용**을 눌러야 목록이 보입니다.
묻지 않고 모든 폴더를 보려면 **시스템 설정 ▸ 개인정보 보호 및 보안 ▸ 전체 디스크 접근 권한**에서 켜세요.

## 단축키

<details open>
<summary><b>탐색</b></summary>

| 동작 | 단축키 |
|---|---|
| 열기 | <kbd>Enter</kbd> 또는 <kbd>⌘</kbd> <kbd>↓</kbd> |
| 뒤로 / 앞으로 | <kbd>Backspace</kbd> 또는 <kbd>⌘</kbd> <kbd>[</kbd> / <kbd>⌘</kbd> <kbd>]</kbd> |
| 상위 폴더 | <kbd>⌥</kbd> <kbd>↑</kbd> 또는 <kbd>⌘</kbd> <kbd>↑</kbd> |
| 주소 입력 | <kbd>⌘</kbd> <kbd>L</kbd>, <kbd>⌥</kbd> <kbd>D</kbd>, <kbd>F4</kbd>, <kbd>⌘</kbd> <kbd>⇧</kbd> <kbd>G</kbd> |
| 검색 | <kbd>⌘</kbd> <kbd>F</kbd>, <kbd>F3</kbd>, <kbd>Ctrl</kbd> <kbd>E</kbd> |
| 새로 고침 | <kbd>⌘</kbd> <kbd>R</kbd> 또는 <kbd>F5</kbd> |
| 내 Mac / 홈 | <kbd>⌥</kbd> <kbd>⌘</kbd> <kbd>C</kbd> / <kbd>⌘</kbd> <kbd>⇧</kbd> <kbd>H</kbd> |
| 응용 프로그램 | <kbd>⌘</kbd> <kbd>⇧</kbd> <kbd>A</kbd> |

</details>

<details open>
<summary><b>파일</b></summary>

| 동작 | 단축키 |
|---|---|
| 이름 바꾸기 | <kbd>F2</kbd> |
| 잘라내기 / 복사 / 붙여넣기 | <kbd>⌘</kbd> <kbd>X</kbd> / <kbd>⌘</kbd> <kbd>C</kbd> / <kbd>⌘</kbd> <kbd>V</kbd> |
| 여기로 이동 | <kbd>⌥</kbd> <kbd>⌘</kbd> <kbd>V</kbd> |
| 경로로 복사 | <kbd>⌘</kbd> <kbd>⇧</kbd> <kbd>C</kbd> |
| 복제 | <kbd>⌘</kbd> <kbd>D</kbd> |
| 휴지통으로 이동 | <kbd>Delete</kbd>, <kbd>⌘</kbd> <kbd>Backspace</kbd>, <kbd>Ctrl</kbd> <kbd>D</kbd> |
| 영구 삭제 | <kbd>⇧</kbd> <kbd>Delete</kbd> 또는 <kbd>⌥</kbd> <kbd>⌘</kbd> <kbd>Backspace</kbd> |
| 새 폴더 | <kbd>⌘</kbd> <kbd>⇧</kbd> <kbd>N</kbd> |
| 실행 취소 / 다시 실행 | <kbd>⌘</kbd> <kbd>Z</kbd> / <kbd>⌘</kbd> <kbd>⇧</kbd> <kbd>Z</kbd> 또는 <kbd>Ctrl</kbd> <kbd>Y</kbd> |
| 속성 | <kbd>⌘</kbd> <kbd>I</kbd> |
| 모두 선택 | <kbd>⌘</kbd> <kbd>A</kbd> |

</details>

<details open>
<summary><b>창, 탭, 보기</b></summary>

| 동작 | 단축키 |
|---|---|
| 새 창 / 새 탭 | <kbd>⌘</kbd> <kbd>N</kbd> / <kbd>⌘</kbd> <kbd>T</kbd> |
| 탭 닫기 | <kbd>⌘</kbd> <kbd>W</kbd> |
| 다음 탭 / 이전 탭 | <kbd>Ctrl</kbd> <kbd>Tab</kbd> / <kbd>Ctrl</kbd> <kbd>⇧</kbd> <kbd>Tab</kbd> |
| 자세히 / 목록 / 보통 아이콘 / 큰 아이콘 | <kbd>⌘</kbd> <kbd>1</kbd> ~ <kbd>⌘</kbd> <kbd>4</kbd> |
| 미리 보기 창 | <kbd>⌥</kbd> <kbd>P</kbd> |
| 숨긴 항목 표시 | <kbd>⌘</kbd> <kbd>⇧</kbd> <kbd>.</kbd> |

</details>

표의 `Delete` 는 앞쪽 지우기 키입니다. MacBook 에서는 <kbd>Fn</kbd> <kbd>Backspace</kbd> 입니다.

## 자주 묻는 질문

<details>
<summary><b>Finder 를 대체하나요?</b></summary>

아니요. macOS 가 바탕 화면에 Finder 를 쓰므로 Finder 는 계속 실행됩니다.
Explorer 는 Finder 창 대신 쓰는 별도 앱입니다.
Finder 가 필요하면 우클릭 메뉴의 **Finder 에서 보기**를 누르세요.
</details>

<details>
<summary><b>터미널에서 폴더를 열 수 있나요?</b></summary>

네.

```sh
open -a Explorer ~/Projects
```
</details>

<details>
<summary><b>어떤 언어를 지원하나요?</b></summary>

앱 화면은 영어, 한국어, 일본어, 중국어 간체, 스페인어, 독일어, 프랑스어입니다. 시스템 언어를 따르고, 그 밖의 언어에서는 영어로 보입니다.
README 는 일곱 개 언어로 읽을 수 있습니다.
번역은 `Resources/*.lproj` 에 있습니다. 새 언어 기여를 환영합니다.
</details>

<details>
<summary><b>데이터를 수집하나요?</b></summary>

아니요. 분석 도구가 없습니다.
네트워크 요청은 하루 한 번 GitHub 에서 최신 버전을 확인하는 것뿐이고, 앱 버전 말고는 보내지 않습니다.
**탐색기 ▸ 자동으로 업데이트 확인** 에서 끌 수 있습니다.
</details>

## 직접 빌드

Xcode 16 이상과 Swift 6 툴체인이 필요합니다.

```sh
git clone https://github.com/vp-k/explorer-for-mac.git
cd explorer-for-mac
scripts/build-app.sh
open build/Explorer.app
```

| 명령 | 하는 일 |
|---|---|
| `scripts/build-app.sh` | 유니버설 릴리스 빌드. 임시 서명 |
| `CONFIG=debug scripts/build-app.sh` | 지금 Mac 용 빠른 디버그 빌드 |
| `swift test` | Core 단위 테스트 실행 |
| `python3 scripts/check-strings.py` | 빠지거나 어긋난 번역 찾기 |
| `scripts/package.sh` | 빌드 후 릴리스용 ZIP 생성 |

자기 Apple 개발자 계정으로 서명하고 공증하려면 이렇게 실행합니다.

```sh
SIGN_IDENTITY="Developer ID Application: Your Name (TEAMID)" \
NOTARY_PROFILE=your-notarytool-profile \
scripts/package.sh
```

### 구조

```
Sources/
  ExplorerCore/   파일 작업, 정렬, 탐색 기록, 경로 해석, 검색, 폴더 감시
  Explorer/       AppKit UI. 스토리보드 없이 코드로 작성
Tests/
  ExplorerCoreTests/
Resources/
  en.lproj/       영어 문구
  ko.lproj/       한국어 문구. 한국어 원문이 키
  ja, zh-Hans, es, de, fr.lproj/   일본어, 중국어 간체, 스페인어, 독일어, 프랑스어 문구
scripts/          빌드, 패키징, 번역 검사
```

Core 모듈은 Foundation 만 쓰고 단위 테스트로 검증합니다.
외부 라이브러리는 쓰지 않습니다.

## 기여

버그 제보, 아이디어, 풀 리퀘스트를 환영합니다.
먼저 [CONTRIBUTING.md](CONTRIBUTING.md) 를 읽어 주세요.
질문이나 아이디어는 [Discussions](https://github.com/vp-k/explorer-for-mac/discussions) 에 남겨 주세요.

탐색기가 손에 맞았다면 GitHub 에서 ⭐ 를 눌러 주세요. Windows 에서 넘어오는 다른 분들이 찾기 쉬워집니다.

## 라이선스

[MIT 라이선스](LICENSE)로 배포합니다.

Windows 와 File Explorer 는 Microsoft Corporation 의 상표입니다.
이 프로젝트는 Microsoft 나 Apple 과 관계가 없고 보증을 받지 않았습니다.

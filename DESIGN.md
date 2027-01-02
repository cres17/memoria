---
version: alpha
name: Memoria
description: 사진이 주인공인 필터·편집 앱. 로고의 먹색 필름과 주황빛을 쓴다.
colors:
  primary: "#1F1C1A"
  on-primary: "#FFFFFF"
  accent: "#C2410C"
  primary-container: "#FBE2D0"
  accent-on-dark: "#FF9A3C"
  accent-mark: "#C2410C"
  mask: "#FF6A1F"
  surface: "#FFFFFF"
  surface-panel: "#F6F5F4"
  surface-tint: "#F0EEEC"
  editor-background: "#121110"
  editor-panel: "#1C1A19"
  editor-control: "#343130"
  on-editor: "#FFFFFF"
  on-accent-dark: "#2A1200"
  on-surface: "#1F1C1A"
  on-surface-secondary: "#4A4541"
  outline: "#DFDCD9"
  error: "#B3152A"
  on-error: "#FFFFFF"
typography:
  large-title:
    fontSize: 32px
    fontWeight: 800
    lineHeight: 1.2
  section:
    fontSize: 22px
    fontWeight: 800
    lineHeight: 1.3
  headline:
    fontSize: 17px
    fontWeight: 600
    lineHeight: 1.3
  body:
    fontSize: 17px
    fontWeight: 400
    lineHeight: 1.4
  secondary:
    fontSize: 15px
    fontWeight: 400
    lineHeight: 1.4
  icon-label:
    fontSize: 13px
    fontWeight: 500
    lineHeight: 1.35
rounded:
  sample: 12px
  button: 14px
  tile: 16px
  card: 20px
  full: 999px
spacing:
  margin: 20px
  gap: 12px
  section: 24px
  touch: 48px
motion:
  press:
    duration: 120ms
    timingFunction: cubic-bezier(0.23, 1, 0.32, 1)
  panel:
    duration: 180ms
    timingFunction: cubic-bezier(0.23, 1, 0.32, 1)
components:
  button-primary:
    backgroundColor: "{colors.primary}"
    textColor: "{colors.on-primary}"
    rounded: "{rounded.button}"
  button-secondary:
    backgroundColor: "{colors.surface-tint}"
    textColor: "{colors.primary}"
    rounded: "{rounded.button}"
  button-destructive:
    backgroundColor: "{colors.error}"
    textColor: "{colors.on-error}"
    rounded: "{rounded.button}"
  save-button:
    backgroundColor: "{colors.accent-on-dark}"
    textColor: "{colors.on-accent-dark}"
    rounded: "{rounded.full}"
  editor-icon-button:
    backgroundColor: "{colors.editor-control}"
    textColor: "{colors.on-editor}"
    rounded: "{rounded.full}"
  editor-icon-button-selected:
    backgroundColor: "{colors.accent-on-dark}"
    textColor: "{colors.on-accent-dark}"
    rounded: "{rounded.full}"
  editor-top-bar:
    backgroundColor: "{colors.editor-background}"
    textColor: "{colors.on-editor}"
  editor-panel:
    backgroundColor: "{colors.editor-panel}"
    textColor: "{colors.on-editor}"
  tone-tile:
    backgroundColor: "{colors.primary-container}"
    textColor: "{colors.accent}"
  home-tile:
    backgroundColor: "{colors.primary}"
    textColor: "{colors.on-primary}"
    rounded: "{rounded.tile}"
  changed-dot:
    backgroundColor: "{colors.accent-mark}"
  mask-overlay:
    backgroundColor: "{colors.mask}"
  supporting-text:
    backgroundColor: "{colors.surface}"
    textColor: "{colors.on-surface-secondary}"
  settings-group:
    backgroundColor: "{colors.surface-panel}"
    textColor: "{colors.on-surface}"
---

# Memoria 디자인 기준

화면을 새로 만들거나 고칠 때 이 문서의 값만 씁니다. 색과 움직임은 앱 코드의
`lib/core/theme/app_colors.dart`, `lib/core/theme/app_motion.dart`와 같은 값이고,
어긋나면 `test/core/theme/design_md_test.dart`가 실패합니다.

휴대폰에 원래 들어 있는 앱처럼 보이고 움직이는 것이 기준입니다. 애플의
[Human Interface Guidelines](https://developer.apple.com/design/human-interface-guidelines)와
마이크로소프트의 [Fluent 2](https://fluent2.microsoft.design)에서 글자 크기, 단추, 그림의
기준을 가져왔습니다.

## Overview

사진이 주인공입니다. 꾸미는 그림, 번지는 배경, 유리 같은 판은 두지 않습니다.

흐름은 짧게 잡습니다. 홈의 무엇을 눌러도 다음 화면은 사진 고르기이거나 편집입니다.
설명만 읽히는 칸이나 빈 화면을 거치지 않습니다.

| 하려는 일 | 누르는 순서 |
|---|---|
| 필터 입혀 저장 | 사진 편집 → 사진 → 필터 → 저장 |
| 최근 사진 바로 편집 | 홈의 최근 사진 → 필터 → 저장 |
| 필터부터 고르기 | 홈의 필터 → 사진 → 저장 |
| 사진의 톤으로 필터 만들기 | 톤 가져오기 → 참조 사진 → 예시 사진을 보며 톤 맞추기 → 이름 짓고 저장 → 필터 탭 |
| 편집하던 사진에 다른 사진의 톤 | 필터의 톤 가져오기 → 참조 사진 → 톤 맞추기 → 저장하고 이 사진에 적용 |
| 여러 장을 하나씩 | 사진 편집 → 사진 여러 장 → 위쪽 띠에서 오가며 편집 → 저마다 저장 |
| 같은 보정을 여러 장에 | 저장 → 여러 장에 적용 → 저장 |
| 보정을 프리셋으로 | 저장 → 프리셋 저장 → 이름. 쓸 때는 도구의 맨 앞 |

필터를 만드는 일과 쓰는 일은 나눕니다. 만든 직후에 다른 사진을 고르게 하지 않고, 필터 탭에서 방금
만든 필터를 보여 줍니다. 필터는 색을, 프리셋은 필터와 조절값을 함께 담은 것이고 둘 다 필터 탭에서
이름을 바꾸거나 지웁니다. 내가 만든 필터는 글자로 된 코드로 바꿔 보내고, 받은 코드를 붙여 넣으면 내
필터가 됩니다. 자르기, 회전, 글자처럼 사진마다 다른 것은 프리셋에 넣지 않습니다.

## Colors

로고에서 두 가지를 가져옵니다. 필름의 먹색은 큰 단추와 글자에, 필름에 비친 주황은 고른
것과 켜진 것에 씁니다. 강조색은 이 주황 하나입니다.

고르고 정하는 화면은 흰 바탕, 사진을 만지는 화면(편집, 여러 장)은 어두운 바탕입니다.
사진 둘레가 밝으면 사진이 실제보다 어두워 보이기 때문입니다.

- **primary:** 화면마다 하나뿐인 주된 단추, 홈의 큰 칸
- **accent:** 고른 탭, 글자로 된 단추, 목록의 그림
- **accent-on-dark:** 어두운 바탕에서 고른 것과 마무리 단추
- **surface-tint:** 그다음으로 중요한 단추의 회색 바탕
- **editor-control:** 편집 화면에서 눌리는 그림 단추의 바탕
- **mask:** 붓이 지나간 곳과 찾아낸 하늘을 사진 위에 덧칠하는 색
- **error:** 되돌릴 수 없이 지우거나 실패했을 때만

사진의 색을 나타내는 표시(색상 HSL의 점, 커브의 빨강·초록·파랑, 글자색)만 예외입니다.

## Typography

글자 속이 넓고 담백한 고딕 A1을 씁니다. 앱에 세 굵기(400, 600, 800)를 넣어 두어 어느
기기에서나 같은 모양이고, 글자 크기는 기기의 설정을 따릅니다. 크기는 위의 단계에서 고르고,
그 사이의 차이는 굵기와 색으로 냅니다.

읽는 글은 17, 덧붙이는 글은 15입니다. 13은 그림 아래의 이름에만 쓰고, 그보다 작게 쓰지
않습니다.

시스템 글자 크기를 두 배로 키워도 넘치지 않아야 합니다. 글자가 들어가는 칸은 높이를
고정하지 않고 글자 크기에서 계산합니다.

## Layout

- 좌우 여백 20, 칸 사이 12, 묶음 사이 24
- 눌리는 자리는 가로세로 48 이상. 보이는 크기가 작으면 둘레를 넓힙니다.
- 마무리 단추(저장, 적용)는 화면마다 하나이고 오른쪽에 둡니다.
- 편집 화면은 위에 그림 단추 한 줄, 아래에 판 하나뿐이고 나머지는 모두 사진입니다.
- 홈에는 앱이 하는 큰일만 둡니다(사진 편집, 여러 장 편집, 필터 만들기, 필터). 조절이나
  지우개처럼 편집 안에서 쓰는 도구는 늘어놓지 않습니다.
- 사진 접근을 허용하지 않아도 모든 기능을 씁니다. 사진 고르기는 시스템 창이 맡습니다. 권한은
  '허용'을 누른 사람에게만 묻고, 화면을 여는 것만으로 묻지 않습니다.

  | 상태 | 홈의 최근 사진 자리 | 누르면 |
  |---|---|---|
  | 아직 묻지 않음 | 안내 한 줄과 '허용', 숨기기 | 시스템이 물음 |
  | 거절함 | 같은 안내 | 더 물을 수 있으면 묻고, 아니면 앱 설정 |
  | 일부만 허용 | 허용한 사진과 더하기 칸 | 보여 줄 사진을 더 고름 |
  | 모두 허용 | 최근 사진 | 바로 편집 |

- 편집 화면의 아래 줄은 필터, 조절, 자르기, 도구입니다. 가장 많이 쓰는 조절과 자르기는
  목록을 거치지 않고 바로 엽니다.

## Elevation & Depth

그림자는 고른 쪽이 떠 보여야 하는 스위치에만 씁니다. 칸은 그림자 대신 바탕색으로
구분합니다.

## Shapes

단추 14, 칸 16~20, 견본 12. 그림만 있는 단추는 동그랗게 합니다.

## Motion

- 누르는 즉시 0.97배로 줄였다가 돌아옵니다. 손을 뗄 때까지 기다리지 않습니다.
- 탭이나 도구가 바뀌면 판의 높이를 180ms 동안 이어 사진 크기가 튀지 않게 합니다.
- 손가락으로 움직이는 것(조절 막대, 자르기, 확대)에는 시간을 두지 않고 그대로 따라갑니다.
- 홈의 칸은 기능이 하는 일을 전후 사진으로 보여 줄 때만 움직입니다. 모두 앱이 실제로 만든
  결과이고(`tool/home_demo_test.dart`), 이웃한 칸은 차례로 움직입니다.
- 필터 만들기는 홈에서 바로 해 봅니다. 예시 사진을 누르면 그 사진의 색이 점으로 올라가 위의
  사진을 아래에서부터 물들입니다. 한 번 누른 뒤에는 저절로 바뀌지 않습니다.
- '톤 가져오기'는 예시 사진 아래에 놓인 유리 단추(`GlassButton`)입니다. 위 사진이 흐리게 비치고
  둘레에서 굴절되어, 사진의 톤이 바뀌면 유리의 색도 함께 바뀝니다. 안에서는 빛이 9초에 한 바퀴
  흐르고, 누르면 살짝 부풀며 빛이 손가락으로 모입니다. 사진을 가리지 않도록 겹치지 않습니다.
- 유리는 사진 곁에 있는 가장 중요한 단추 하나에만 씁니다. 비칠 사진이 없으면 흐린 얼룩으로 보이기
  때문입니다. '고대비'를 켠 기기에서는 비치지 않는 주황 단추로 바꿉니다.
- 필터를 만드는 동안에는 고른 사진의 색이 점으로 나와 흑백 견본을 물들입니다. 문지르면 점이
  손가락을 따라오고 지나간 자리에 색이 남습니다. 다 만들면 점이 모인 자리에서 진짜 결과가
  퍼져 나오고, 제목과 그림은 자리를 옮기지 않은 채 이름 칸만 이어서 나타납니다.
- 필터 탭의 '톤 가져오기'와 '코드 붙여넣기' 칸은 하는 일을 그림으로 보여 줍니다. 화면을 열 때와
  누를 때 한 번만 움직입니다.
- 그 밖에는 장식으로 움직이지 않습니다. 기기의 '동작 줄이기'가 켜져 있으면 모두 멈춥니다.

## Voice & Content Strategy

하는 일을 그대로 부릅니다. 같은 것은 어디서나 같은 이름입니다(필터, 도구, 톤 가져오기).
단추 아래에 설명을 덧붙이지 않습니다. 설명이 있어야 알 수 있는 단추라면 이름이나 자리를
고칩니다. 실패하면 무엇이 안 됐고 무엇을 하면 되는지 함께 적습니다.

## Components

- **단추:** 눌리는 것은 모두 바탕을 채웁니다. 먹색(편집 화면에서는 주황)으로 채운 단추는 화면마다
  하나입니다.
- **그림 단추:** 뒤로, 실행 취소, 돌리기, 뒤집기처럼 누구나 아는 동작은 그림만 둡니다.
  길게 누르면 이름이 보이고 화면 낭독기도 이름을 읽습니다.
- **조절:** 동그란 그림 단추로 항목을 고르고 아래의 막대 하나로 맞춥니다. 비슷한 그림이
  많아 이름을 함께 적고, 값을 바꾼 항목에는 점이 붙습니다.
- **필터:** 누르는 즉시 적용됩니다. 이어서 눌러 본 필터는 실행 취소 한 번으로 묶입니다.
- **필터 묶음:** 커스텀, 기본, 후지필름, 라이카 네 묶음만 먼저 보입니다. 누르면 그 오른쪽으로
  펼쳐지고, 다른 묶음을 누르면 앞의 것은 접힙니다. 고른 필터가 든 묶음에는 접혀 있어도 주황
  테두리가 남습니다. 편집 화면과 필터 탭이 똑같이 움직입니다.
- **즐겨찾기:** 하트로 넣고 뺍니다. 하나라도 있으면 맨 앞에 즐겨찾기 묶음이 생기고, 필터가 본래
  있던 묶음에서도 사라지지 않습니다.
- **톤 맞추기:** 막대로만 정합니다. 맨 위의 톤 세기가 밝기·대비, 색감, 채도를 한꺼번에
  움직이고, 아래 막대로 하나씩 고칩니다. 잰 그대로인 100%에서는 막대가 살짝 붙습니다.
- **사진 모으기:** 고른 사진 옆에 늘 더하기 칸을 두어 여러 장을 모을 수 있음을 보입니다.
- **도구:** 아래 줄에서 ✕로 취소하고 ✓로 적용합니다.
- **저장:** 오른쪽 위의 내려받기 그림 단추입니다. 이 줄에서 혼자 주황 바탕입니다. 한 번 누르면 바로 저장하고, 끝나면 공유·여러
  장·다른 사진으로 이어 줍니다.
- **확인 창:** `AppDialog` 하나만 씁니다. 지울 때만 단추가 붉어집니다.

## Do's and Don'ts

- 새 단추는 `RoundIconButton`, `Pressable`이나 머티리얼 단추로 만들고, 화면 낭독기가 읽을
  이름을 붙입니다.
- 화면 코드에 색이나 움직이는 시간을 직접 적지 않고 `AppColors`, `EditorColors`,
  `AppMotion`을 씁니다.
- 그림만으로 뜻이 통하지 않으면 이름을 함께 둡니다.
- 한 번 더 확인하게 하는 창은 되돌릴 수 없는 일에만 띄웁니다.

---
version: alpha
name: Memoria
description: 사진이 주인공인 필터·편집 앱. 강조색은 초록 하나다.
colors:
  primary: "#092717"
  on-primary: "#FFFFFF"
  primary-container: "#D8E6DA"
  accent-on-dark: "#8FDDA8"
  accent-mark: "#2F8F57"
  mask: "#35C77F"
  surface: "#FAF9F7"
  surface-panel: "#F4F4F1"
  surface-tint: "#E8F3EB"
  editor-background: "#111411"
  on-surface: "#1A1C1B"
  on-surface-secondary: "#424843"
  outline: "#E3E2E0"
  error: "#BA1A1A"
  on-error: "#FFFFFF"
typography:
  title:
    fontFamily: Domine
    fontSize: 30px
    fontWeight: 700
    lineHeight: 1.2
  section:
    fontFamily: Domine
    fontSize: 18px
    fontWeight: 700
    lineHeight: 1.3
  card-title:
    fontFamily: NotoSerif
    fontSize: 16px
    fontWeight: 700
    lineHeight: 1.3
  body:
    fontFamily: NotoSerif
    fontSize: 14px
    fontWeight: 400
    lineHeight: 1.5
  caption:
    fontFamily: NotoSerif
    fontSize: 13px
    fontWeight: 600
    lineHeight: 1.35
  tool-label:
    fontFamily: NotoSerif
    fontSize: 12px
    fontWeight: 500
    lineHeight: 1.45
rounded:
  sample: 12px
  tile: 16px
  card: 22px
  hero: 28px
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
    rounded: "{rounded.full}"
  button-secondary:
    backgroundColor: "{colors.surface-tint}"
    textColor: "{colors.primary}"
    rounded: "{rounded.full}"
  button-destructive:
    backgroundColor: "{colors.error}"
    textColor: "{colors.on-error}"
    rounded: "{rounded.full}"
  save-button:
    backgroundColor: "{colors.accent-on-dark}"
    textColor: "{colors.primary}"
    rounded: "{rounded.full}"
  nav-selected:
    backgroundColor: "{colors.primary-container}"
    textColor: "{colors.primary}"
    rounded: "{rounded.full}"
  editor-top-bar:
    backgroundColor: "{colors.editor-background}"
    textColor: "{colors.on-primary}"
  changed-dot:
    backgroundColor: "{colors.accent-mark}"
  mask-overlay:
    backgroundColor: "{colors.mask}"
  supporting-text:
    backgroundColor: "{colors.surface}"
    textColor: "{colors.on-surface-secondary}"
  editor-panel:
    backgroundColor: "{colors.surface-panel}"
    textColor: "{colors.on-surface}"
---

# Memoria 디자인 기준

화면을 새로 만들거나 고칠 때 이 문서의 값만 씁니다. 색과 움직임은 앱 코드의
`lib/core/theme/app_colors.dart`, `lib/core/theme/app_motion.dart`와 같은 값이고,
어긋나면 `test/core/theme/design_md_test.dart`가 실패합니다.

## Overview

사진이 주인공입니다. 단추와 글은 사진에서 눈을 빼앗지 않도록 작고 조용하게 둡니다.

흐름은 짧게 잡습니다. 홈의 무엇을 눌러도 다음 화면은 사진 고르기이거나 편집입니다.
설명만 읽히는 칸이나 빈 화면을 거치지 않습니다.

| 하려는 일 | 누르는 순서 |
|---|---|
| 필터 입혀 저장 | 사진 편집 → 사진 → 필터 → 저장 |
| 필터부터 고르기 | 홈의 필터 → 사진 → 저장 |
| 좋아하는 사진의 톤 입히기 | 톤 가져오기 → 참조 사진 → 톤 맞추기 → 필터 생성 → 이 사진에 적용 |
| 같은 보정을 여러 장에 | 저장 → 여러 장에 적용 → 사진들 → 저장 |

## Colors

강조색은 초록 하나입니다. 밝은 바탕에서는 짙은 초록(`primary`), 사진이나 검은 바탕
위에서는 밝은 초록(`accent-on-dark`)을 씁니다.

- **primary:** 하나뿐인 주된 단추, 고른 것의 테두리와 글자
- **primary-container:** 고른 탭과 메뉴의 바탕, 톤 가져오기 칸
- **accent-mark:** 값을 바꾼 도구의 점, 끝난 일의 체크
- **mask:** 붓이 지나간 곳과 찾아낸 하늘을 사진 위에 덧칠하는 색
- **error:** 되돌릴 수 없이 지우거나 실패했을 때만

사진의 색을 나타내는 표시(색상 HSL의 띠, 커브의 빨강·초록·파랑, 글자색)만 예외입니다.

## Typography

제목은 Domine, 나머지는 NotoSerif입니다. 새 화면의 글자는 위 여섯 단계에서 고르고,
그 사이의 차이는 굵기와 색으로 냅니다. 12px보다 작게 쓰지 않으며, 견본 사진 위의
상표 표시만 예외입니다.

시스템 글자 크기를 두 배로 키워도 넘치지 않아야 합니다. 글자가 들어가는 칸은 높이를
고정하지 않고 글자 크기에서 계산합니다.

## Layout

- 좌우 여백 20, 칸 사이 12, 묶음 사이 24
- 눌리는 자리는 가로세로 48 이상. 보이는 크기가 작으면 둘레를 넓힙니다.
- 마무리 단추(저장, 적용)는 화면마다 하나이고 오른쪽에 둡니다.
- 편집 화면은 위에 아이콘 한 줄, 아래에 판 하나뿐이고 나머지는 모두 사진입니다.

## Elevation & Depth

그림자는 아래 메뉴처럼 내용 위에 떠 있는 것에만 씁니다. 칸은 그림자 대신 옅은 초록
바탕으로 구분합니다.

## Shapes

클수록 둥글게 합니다. 견본 12, 칸 16~22, 첫 화면의 큰 사진 28, 단추는 끝까지 둥글게.

## Motion

- 누르는 즉시 0.97배로 줄였다가 돌아옵니다. 손을 뗄 때까지 기다리지 않습니다.
- 탭이나 도구가 바뀌면 판의 높이를 180ms 동안 이어 사진 크기가 튀지 않게 합니다.
- 손가락으로 움직이는 것(조절 막대, 크롭, 확대)에는 시간을 두지 않고 그대로 따라갑니다.
- 장식으로 움직이지 않습니다. 기기의 '동작 줄이기'가 켜져 있으면 모두 멈춥니다.

## Voice & Content Strategy

하는 일을 그대로 부릅니다. 같은 것은 어디서나 같은 이름입니다(필터, 도구, 톤 가져오기).
실패하면 무엇이 안 됐고 무엇을 하면 되는지 함께 적습니다.

## Components

- **필터:** 누르는 즉시 적용됩니다. 이어서 눌러 본 필터는 실행 취소 한 번으로 묶입니다.
- **도구:** 아래 줄에서 ✕로 취소하고 ✓로 적용합니다.
- **저장:** 한 번 누르면 바로 저장하고, 끝나면 공유·여러 장·다른 사진으로 이어 줍니다.
- **확인 창:** `AppDialog` 하나만 씁니다. 지울 때만 단추가 붉어집니다.

## Do's and Don'ts

- 새 단추는 `Pressable`이나 머티리얼 단추로 만들고, 화면 낭독기가 읽을 이름을 붙입니다.
- 화면 코드에 색이나 움직이는 시간을 직접 적지 않고 `AppColors`, `AppMotion`을 씁니다.
- 아이콘만으로 뜻이 통하지 않으면 이름을 함께 둡니다.
- 한 번 더 확인하게 하는 창은 되돌릴 수 없는 일에만 띄웁니다.

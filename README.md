<p align="center">
  <img src="assets/icons/memoria-mark.png" alt="메모리아 앱 아이콘" width="124">
</p>

<h1 align="center">Memoria</h1>

<p align="center">
  <a href="https://github.com/cres17/memoria/actions/workflows/ios-build.yml"><img src="https://github.com/cres17/memoria/actions/workflows/ios-build.yml/badge.svg?branch=main" alt="iOS Build" height="20"></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/License-MIT-2EA44F" alt="MIT License" height="20"></a>
</p>

<p align="center">
  <img src="https://img.shields.io/badge/Flutter-02569B?style=flat&amp;logoColor=white&amp;logo=flutter" alt="Flutter" height="20">
  <img src="https://img.shields.io/badge/LiteRT%20%2F%20TFLite-FF6F00?style=flat&amp;logoColor=white&amp;logo=tensorflow" alt="LiteRT / TFLite" height="20">
  <img src="https://img.shields.io/badge/MediaPipe-0097A7?style=flat&amp;logoColor=white&amp;logo=mediapipe" alt="MediaPipe" height="20">
  <img src="https://img.shields.io/badge/Swift-F05138?style=flat&amp;logoColor=white&amp;logo=swift" alt="Swift" height="20">
  <br>
  <img src="https://img.shields.io/badge/Core%20Image-000000?style=flat&amp;logoColor=white" alt="Core Image" height="20">
  <img src="https://img.shields.io/badge/PyTorch-EE4C2C?style=flat&amp;logoColor=white&amp;logo=pytorch" alt="PyTorch" height="20">
  <img src="https://img.shields.io/badge/ONNX-005CED?style=flat&amp;logoColor=white&amp;logo=onnx" alt="ONNX" height="20">
  <img src="https://img.shields.io/badge/GitHub%20Actions-2088FF?style=flat&amp;logoColor=white&amp;logo=githubactions" alt="GitHub Actions" height="20">
</p>

마음에 드는 사진의 색감을 필터로 만들어 내 사진에 입히는 사진 편집 앱입니다. 노출, 커브, 색상 조절부터 인물 보정과 지우개까지 편집기도 함께 들어 있습니다. 필터 만들기부터 저장까지 휴대폰 안에서 끝나고, 사진을 서버로 보내지 않습니다.

2026년 3월부터 혼자 만들고 있습니다. 색 변환 모델도 직접 학습해 앱에 넣어 봤는데, 지금은 더 나은 방법을 찾아 필터 만들기에는 쓰지 않습니다. 까닭은 [문제 해결](#문제-해결) 4번에 적었습니다. iOS를 기준으로 만들고 Android 빌드도 함께 확인합니다.

[내려받기](#내려받기) · [화면](#화면) · [아키텍처](#아키텍처) · [문제 해결](#문제-해결) · [실행](#실행) · [자세한 설명](docs/how-it-works.md)

## 내려받기

<p align="center">
  <a href="https://github.com/cres17/memoria/releases/latest/download/Memoria-Android.apk"><img src="https://img.shields.io/badge/Android-APK%20받기-092717?style=for-the-badge&amp;logo=android&amp;logoColor=white" alt="안드로이드 APK 받기" height="40"></a>
  &nbsp;
  <a href="https://github.com/cres17/memoria/releases/latest/download/Memoria-iPhone.ipa"><img src="https://img.shields.io/badge/iPhone-IPA%20받기-092717?style=for-the-badge&amp;logo=apple&amp;logoColor=white" alt="아이폰 IPA 받기" height="40"></a>
</p>

- **안드로이드:** 휴대폰에서 받아 누르면 설치됩니다. Android 7.0 이상에서 돌아갑니다.
- **아이폰:** 애플이 스토어 밖의 앱을 눌러서 설치하게 두지 않아 컴퓨터가 한 번 필요합니다. 자기 Apple ID로 서명해 설치하고, 무료 계정이면 7일마다 다시 서명합니다. iOS 15.0 이상에서 돌아갑니다.

누르는 순서와 설치가 막힐 때 할 일은 [설치 안내](docs/install.md)에 적었습니다.

## 화면

<p align="center">
  <img src="docs/readme/screens/flow.webp" width="100%" alt="홈에서 사진을 고르면 필터 탭이 열린 편집 화면으로 바로 가고, 저장하면 공유, 여러 장에 적용, 다른 사진 편집으로 이어진다. 오른쪽 아래는 방금 쓴 보정을 사진 세 장에 적용하는 화면">
</p>

홈에서 사진을 고르고, 필터를 누르고, 저장하면 끝입니다. 필터를 먼저 고르거나 좋아하는 사진의 톤부터 가져와도 같은 편집 화면으로 이어집니다. 화면을 만드는 기준은 [DESIGN.md](DESIGN.md)에 있습니다.

<p align="center">
  <img src="docs/readme/screens/filters.webp" width="100%" alt="같은 전차 사진을 네 칸으로 나눠 원본, Classic Chrome, ACROS, Velvia 필터를 비교한 모습">
</p>

<p align="center">
  <img src="docs/readme/screens/tone.webp" width="100%" alt="주황색 달리아 사진 한 장의 톤을 삿포로 공원 사진에 담은 모습. 원본, 기본, 사진 그대로 순서로 어두운 곳은 짙은 초록이 되고 하늘은 노을빛이 돈다">
</p>
<p align="center">
  <img src="docs/readme/screens/create.webp" width="49%" alt="톤 맞추기. 고른 사진의 톤을 밝기와 대비, 색감, 채도로 나눠 얼마나 담을지 정한다. 아래 띠의 내 사진들에도 바로 입혀진다">
  <img src="docs/readme/screens/roles.webp" width="49%" alt="여러 장을 골랐을 때. 달리아 사진에서는 색만, 눈 풍경에서는 빛만 가져오도록 사진마다 쓰임을 정한다">
</p>
<p align="center">
  <img src="docs/readme/screens/again.webp" width="49%" alt="만들어 둔 필터를 다시 열어 담은 정도를 바꾸고 저장하는 모습">
  <img src="docs/readme/screens/tools.webp" width="49%" alt="보정 도구 28가지. 보정 7가지, 부분·인물 7가지와 효과 도구가 보인다">
</p>
<p align="center">
  <img src="docs/readme/screens/compare.webp" width="49%" alt="가운데 선을 끌어 원본과 비교. 하코다테 고료카쿠 사진의 왼쪽은 원본, 오른쪽은 보정 후">
  <img src="docs/readme/screens/strength.webp" width="49%" alt="필터를 누르면 바로 적용되고, 내 사진으로 만든 미리보기를 보며 강도를 조절한다. Velvia를 85%로 입힌 모습">
</p>

Fuji 느낌 18종과 Leica 느낌 5종이 기본으로 들어 있습니다. 전차 사진은 앱에서 필터를 하나씩 입힌 화면을, 공원 사진은 사진 한 장의 톤을 담는 정도만 바꾼 화면을 나란히 붙인 것입니다.

## 아키텍처

<p align="center">
  <img src="docs/readme/architecture.png" width="1120" alt="메모리아 아키텍처. 필터 만들기는 참조 사진 1~10장을 sRGB로 맞춰 열며 촬영 기록을 읽고, ReferenceTone이 톤을 두 단계로 읽고, 톤 맞추기 화면에서 담을 정도를 정하면 65³ LUT로 구워 저장한다. 편집은 EditorRenderRecipe를 미리보기와 저장 isolate에 넘기고 같은 EditorRenderer로 계산한다. 학습은 PC에서 LUT 119종으로 3,000쌍을 만들어 조건부 LUT 모델을 학습하지만 지금 앱의 필터 만들기에는 쓰지 않는다. 번호 1과 2는 학습 데이터, 3에서 5는 톤 읽기와 맞추기, 6은 색 프로필, 7은 같은 렌더링.">
</p>

필터를 만드는 길은 두 가지입니다. 마음에 드는 사진을 1~10장 고르면 그 톤을 읽고, 내 사진에 입혀 보면서 얼마나 담을지 정합니다. 보정 전후 한 쌍이면 affine 변환을 맞춘 뒤 남는 오차를 작은 3D 격자로 채웁니다. 결과는 모두 같은 65³ LUT라서 편집기는 어떻게 만든 필터인지 구별하지 않습니다. 사진에서 읽은 톤은 필터 옆에 따로 남겨 두어, 참조 사진이 없어도 나중에 다시 맞출 수 있습니다.

<p align="center">
  <img src="docs/readme/flow.png" width="1120" alt="참조 사진이 필터가 되기까지. 사진 1~10장에서 밝기와 색조, 자주 나오는 색을 읽는다. 톤 맞추기에서 내 사진을 보며 담을 정도를 정하고, 65³ LUT로 구워 적용한다. 썸네일까지 성공하면 필터 목록에 등록하고, 나중에 다시 맞출 수 있다.">
</p>

| 위치 | 내용 |
|---|---|
| [`lib/engine/`](lib/engine) | LUT, 색 보정, 블러, 인물 보정, 인코딩 |
| [`lib/ai/`](lib/ai) | 인물·하늘 분리 모델의 설치와 LiteRT 입출력 |
| [`lib/features/`](lib/features) | 편집기, 필터 만들기, 필터 목록 |
| [`ios/Runner/`](ios/Runner) | Core Image LUT 적용, WebP 인코딩 |
| [`ml_pipeline/`](ml_pipeline) | 학습 데이터, 학습, 평가, 변환 |

## 문제 해결

<p align="center">
  <img src="docs/readme/story.png" width="1120" alt="01 왜 생긴 문제인가: 마음에 드는 사진의 색감을 내 사진에도 쓰고 싶었음. 02 풀어야 했던 문제: 학습한 모델이 단순 보간보다 못했음. 03 어떻게 풀었나: LUT의 색 축을 통일, 카메라 색공간 변환을 바로잡음, 가까운 색끼리만 옮기고 사용자가 정함, 미리보기와 저장이 같은 엔진을 씀. 04 결과: 사진 한 장으로 만든 필터와 고른 사진의 분위기 거리 9.1에서 7.1, 다섯 장일 때 정답 보정과의 색 차이 7.00에서 5.55, 4K JPEG 저장 2.5초.">
</p>

### 1. 평가 점수는 좋은데 앱에서는 색이 틀렸습니다

학습 코드로 잰 평균 ΔE는 12.93으로 괜찮아 보였습니다. 그런데 앱에 들어간 TFLite 파일을 직접 실행해 전처리와 보간까지 똑같이 재현하니, 비슷한 LUT를 섞기만 하는 단순 보간보다 나빴습니다.

| 702장, LUT 15개 | 평균 ΔE2000 |
|---|---|
| 단순 보간 | 13.73 |
| 앱에 들어 있던 모델 | 21.64 |
| 색 축만 바로잡았다고 가정한 값 | 13.03 |

색을 하나씩 넣어 보니 회색과 초록은 오차가 작은데 피부색과 파랑이 크게 틀어졌습니다. 평가 코드는 LUT를 `[R, G, B]` 순서로 읽고 앱은 R이 가장 빨리 변하는 순서로 읽어서, 빨강과 파랑이 뒤집혀 있었습니다. 순서를 함수 하나로 정하고 학습 코드와 앱 양쪽에서 테스트합니다.

```dart
/// R이 가장 빨리 변하고, 다음이 G, 그다음이 B
static int lutFlatIndex(int r, int g, int b, int c, int dim) =>
    (r + g * dim + b * dim * dim) * 3 + c;
```

### 2. 데이터도 틀려 있었습니다

축을 맞춰도 단순 보간을 확실히 이기지는 못했습니다. 이번에는 데이터를 뒤졌습니다. Canon LUT 82개의 헤더는 모두 Cinema Gamut 입력을 요구하는데, 학습 사진을 만들 때 그 변환을 빼먹고 있었습니다. 같은 룩을 CLog2와 CLog3로 만들면 결과가 같아야 하는데 평균 ΔE 11.32만큼 달랐고, 변환을 넣자 0.08로 줄었습니다.

학습 사진 3,000쌍을 다시 만들고 처음부터 학습했습니다. 기준값과 모델을 먼저 고정한 뒤, 남겨 둔 LUT 12개로 한 번만 시험했습니다.

| LUT 12개, 한 번만 채점 | 평균 ΔE2000 |
|---|---|
| 단순 보간 | 12.87 |
| 새 모델 + 색 범위 검사 | 12.04 |

차이는 −0.83이고 95% 신뢰구간은 −1.82에서 −0.11 사이입니다. 크지는 않지만 우연은 아니라고 볼 만한 차이입니다. 12개 중 색이 모자란 5개는 모델 대신 보간이 맡은 값입니다. 여기까지 오면서 접은 시도는 [실험 기록](docs/filter-generation-experiment-inventory.md)에 남겨 두었습니다.

### 3. 초록이 없는 사진으로 초록을 정할 수는 없습니다

색이 적은 사진을 넣으면 모델은 본 적 없는 색까지 지어냈습니다. 흑백 LUT 31종으로 따로 재 보니, 모델에 그대로 맡겼을 때 단순 보간보다 ΔE가 13.7 컸습니다. 그래서 한동안은 사진의 색이 17³ 색 격자의 3%도 못 덮으면 필터를 만들지 않고 이유를 알려 줬습니다.

그런데 막는 것은 답이 아니었습니다. 안개 낀 바다 한 장이 마음에 들어서 고른 사람에게 색이 더 많은 사진을 가져오라고 하는 셈이었습니다. 이 문제는 아래에서 방법을 바꾸면서 풀렸고, 지금은 어떤 사진이든 한 장으로 필터를 만듭니다.

### 4. 톤을 담으랬더니 아무것도 안 한 것보다 못했습니다

위의 평가는 모두 단순 보간과 비교한 값이었습니다. 학습에 없던 보정까지 섞어 필터를 입히지 않은 사진과 비교해 보니, 사진 한 장으로 만든 필터가 오히려 원본보다 정답에서 멀었습니다. 보정하지 않은 사진을 넣어도 모델은 평균 ΔE 8.9만큼 톤을 지어냈습니다.

한 장만 보면 파란 사진이 원래 파란 장면인지 파랗게 보정한 것인지 알 수 없습니다. 노을 사진을 골랐을 때 노을빛까지 원하는지도 고른 사람만 압니다. 그래서 톤을 두 단계로 읽고, 둘째 단계를 얼마나 할지 고르게 했습니다.

- **조심스러운 추정** 무보정 사진의 통계로 장면 때문일 수 있는 차이를 빼고, 남은 보정만 담습니다. 여러 장이면 장면 차이가 평균에서 줄어 더 정확해집니다.
- **가까운 색끼리 옮기기** 보통 사진의 색들을 고른 사진에 있는 가까운 색 쪽으로 당깁니다. 밝기를 먼저 맞추고 비슷한 밝기끼리 색을 맞춥니다. 비슷한 색이 없으면 그대로 둡니다.

둘째 단계는 두 번 고쳤습니다. 처음에는 색 분포 전체를 2×2 행렬 하나로 옮겼습니다. 평균 점수는 좋아졌는데, 숲 사진으로 만든 필터를 입히자 파란 전차가 보라색이 됐습니다. 고른 사진에 없는 색까지 함께 돌아간 것입니다. 그래서 모든 색에 억지로 짝을 지어 주지 않는 불균형 최적 수송으로 바꾸고, 색마다 도는 각도를 제한했습니다. 보정하지 않은 사진 51장으로 재니 피부색이 엉뚱한 색으로 가는 비율이 10.3%에서 3.8%로 줄었습니다('사진 그대로' 기준).

이번에는 노을 사진이 문제였습니다. 밝은 하늘의 주황이 중간 밝기의 푸른빛과 섞여 사라졌습니다. 밝기를 먼저 맞추고 비슷한 밝기의 색끼리 옮기게 하자, 밝은 곳에는 노을빛이 어두운 곳에는 푸른빛이 따로 담겼습니다.

기본은 둘째 단계를 45%만 한 것입니다. 밝기와 대비, 색감, 채도를 따로 0%에서 200%까지 움직일 수 있고, 200%면 사진 그대로입니다. 슬라이더를 움직이면 내 사진 여러 장에 한꺼번에 입혀 보여 줍니다. 여러 장을 골랐으면 사진마다 빛만 가져올지, 색만 가져올지도 정합니다.

| 보정 46종 | 필터 없음 | 이전 | 지금 |
|---|---|---|---|
| 사진 1장, 분위기의 거리 | 10.2 | 9.1 | 7.1 |
| 사진 3장, 분위기의 거리 | 7.8 | 6.5 | 5.5 |
| 사진 1장, 정답과의 ΔE2000 | 8.31 | 8.92 | 7.55 |
| 사진 3장, 정답과의 ΔE2000 | 8.31 | 7.14 | 6.05 |
| 사진 5장, 정답과의 ΔE2000 | 8.26 | 7.00 | 5.55 |

분위기의 거리는 필터를 입힌 사진들과 고른 사진들의 밝기·색 분포가 떨어진 정도입니다. 한 장일 때 정답과의 차이가 원본과 비슷한 것은 장면의 색도 함께 담기 때문입니다. '사진 그대로'까지 올리면 분위기의 거리는 5.1로 줄지만 정답과의 ΔE는 10.01로 커집니다. 어느 쪽이 맞는지는 만드는 사람이 정합니다.

모델의 예측을 20% 섞어 봐도 세 장부터는 도움이 되지 않아 뺐습니다. 코드는 [`tone_transport.dart`](lib/engine/tone_transport.dart), 재는 방법과 접은 시도는 [실험 기록](docs/filter-generation-experiment-inventory.md#8-참조-톤)에 있습니다.

### 5. 카메라마다 다른 톤은 생각보다 작았습니다

요즘 올라오는 사진은 찍은 카메라가 저마다 다릅니다. 후지필름 사진을 고르면 후지필름의 톤이 담기는지 재 봤더니, 4번의 방법은 아무것도 안 하느니만 못했습니다. 필름 시뮬레이션은 표준인 Provia와 평균 ΔE 3쯤 다를 뿐인데 사진마다 장면이 다른 폭은 그보다 훨씬 큽니다. 그래서 파란 하늘이나 누런 벽까지 카메라의 톤으로 읽고 있었습니다.

- **촬영 기록부터 읽습니다.** 후지필름 카메라의 원본 JPEG에는 어떤 필름 시뮬레이션으로 찍었는지 적혀 있습니다. 적혀 있으면 그 톤을 쓰고, 그때는 한 장이면 됩니다.
- **기록이 없으면 저울질합니다.** 보정하지 않은 사진, 알려진 카메라 톤, 따로 보정한 사진 가운데 어느 쪽이 고른 사진을 더 잘 설명하는지 따져 그만큼씩 섞습니다. 장면이 얼마나 다를 수 있는지는 카메라와 휴대폰 180종으로 찍은 사진까지 모은 239장에서 구했습니다.
- **장면의 색을 뺄 수 있습니다.** '톤만'을 고르면 둘째 단계 없이 읽은 톤만 담습니다.

| 카메라 톤을 정답으로 잰 ΔE2000 | 필터 없음 | 고치기 전 기본 | 지금 톤만 |
|---|---|---|---|
| 촬영 기록이 있는 사진 1장 | 2.23 | 7.15 | 1.01 |
| 기록이 없는 사진 1장 | 2.98 | 6.88 | 4.15 |
| 기록이 없는 사진 5장 | 3.07 | 5.00 | 2.73 |
| 기록이 없는 사진 10장 | 3.14 | 3.91 | 2.35 |

정답은 앱에 든 표가 아니라 다른 사람이 따로 재서 공개한 표로 만들었습니다. 첫 줄은 앱이 기록에서 알아보는 다섯 톤, 나머지 줄은 열 톤의 평균입니다.

기록이 없으면 한 장으로는 아직 모자랍니다. SNS를 거친 사진은 기록이 지워지는 일이 많으니, 같은 카메라로 찍은 사진을 다섯 장 넘게 고르는 편이 낫습니다. 라이카를 비롯한 다른 카메라의 톤은 아직 파일에서 읽지 않아 사진에서 보이는 만큼만 담깁니다. 렌즈의 흐림이나 필름 입자는 색을 바꾸는 필터로는 옮길 수 없습니다.

아이폰에서는 '최근 사진'에서 고를 때만 기록이 남아 있습니다. 시스템 사진 선택 창으로 고르면 플러그인이 사진을 JPEG로 다시 저장해서 넘겨주는데, 그때 카메라가 덧붙인 기록이 빠집니다.

### 6. 아이폰 사진의 색이 옅게 읽혔습니다

요즘 아이폰은 사진을 Display P3로 저장합니다. 앱이 쓰던 이미지 라이브러리는 색 프로필을 보지 않아 P3의 숫자를 sRGB로 알고 읽었고, P3 사진 네 장으로 재니 채도가 8~13% 옅어졌습니다. 참조 사진에서 톤을 읽을 때도, 필터를 입혀 저장할 때도 그랬습니다.

지금은 사진을 여는 곳에서 ICC 프로필의 감마와 3×3 행렬을 읽어 sRGB로 한 번만 바꾸고, 그 뒤의 계산은 모두 sRGB로 합니다. 처음에는 HEIC를 기기의 디코더에 맡겼는데, Android 14와 iOS에서는 맞던 색이 Android 16 에뮬레이터에서는 옅게 나왔습니다. 그래서 JPEG, PNG, HEIC 모두 프로필을 파일에서 떼어 낸 뒤 앱이 직접 바꿉니다. 세 환경에서 P3 HEIC의 색이 맞게 나오는지 PR마다 검사합니다.

### 7. 보던 색 그대로 저장되게

원본 크기로 계산하면 슬라이더가 버벅입니다. 화면에는 긴 변 720px로 줄인 사진을 쓰고 저장할 때 원본으로 다시 계산합니다. 두 경로가 갈라지지 않도록 보정값을 불변 객체 `EditorRenderRecipe` 하나로 묶고, 같은 `EditorRenderer`가 같은 순서로 처리합니다. 무거운 계산은 별도 isolate에서 돌려 화면이 멈추지 않습니다. 톤 맞추기의 미리보기도 저장할 필터와 같은 계산을 쓰고, 계조가 끊길 만큼 치우친 톤은 보여 줄 때부터 줄여 둡니다.

흐림은 보정값이 같아도 맞지 않았습니다. 반지름을 픽셀 수로 정해 두어, 1,100만 화소로 저장하면 흐림이 다섯 배쯤 좁아지고 화면에서 흐렸던 배경이 또렷하게 나왔습니다. 반지름을 화면 크기를 기준으로 정하고 사진 크기에 맞춰 넓혔습니다. 넓은 흐림은 원본에서 바로 계산하면 오래 걸려, 줄인 사진을 흐린 뒤 다시 키웁니다. 같은 사진으로 잰 화면과 저장본의 차이(0~255)는 틸트 시프트가 10.1에서 0.4로, 원형 초점 흐림이 13.7에서 0.9로 줄었습니다.

iPhone 17에서 4K JPEG 저장에 2.5초가 걸립니다. Android 실제 휴대폰에서는 아직 재지 못했습니다. 측정 방법은 [품질과 속도 기록](docs/device-quality-performance-validation.md)에 있습니다.

### 8. 배포용 앱만 켜자마자 꺼졌습니다

GitHub에 올릴 APK를 만들어 에뮬레이터에 설치했더니 첫 화면도 뜨기 전에 꺼졌습니다. 테스트 800여 개와 기기 검사는 모두 통과한 뒤였는데, 전부 디버그 빌드로 돌고 있었습니다. 배포용 빌드는 R8이 쓰지 않는 코드를 지웁니다. AGP 9부터는 지키라고 적은 클래스도 기본 생성자는 지우도록 바뀌었고, 광고 SDK가 쓰는 WorkManager는 앱을 켤 때 그 생성자를 이름으로 찾습니다.

생성자를 남기는 규칙을 넣고, 배포할 바로 그 파일을 에뮬레이터에 설치해 홈 화면이 뜨는 것을 본 뒤에만 Releases에 올리도록 했습니다.

## 실행

Flutter 3.44.6을 씁니다. 기본 필터는 저장소에 들어 있어 따로 받을 것이 없습니다.

```bash
flutter pub get --enforce-lockfile
flutter run
```

```bash
flutter analyze --no-fatal-infos
flutter test
```

모델을 다시 학습하는 방법은 [학습 파이프라인](ml_pipeline/README.md)에 있습니다.

## 사진 출처

톤 맞추기 화면의 달리아 사진은 Flickr의 [vultilion](https://www.flickr.com/photos/vultilion/6056698931/)이 [CC BY 2.0](https://creativecommons.org/licenses/by/2.0/)으로 공개한 사진입니다. 앱 화면에 맞춰 자르고 크기를 줄였습니다.

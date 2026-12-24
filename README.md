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

마음에 드는 사진의 색감을 필터로 만들어 내 사진에 입히는 사진 편집 앱입니다. 노출, 커브, 색상 조절부터 인물 보정과 지우개까지 편집기도 함께 들어 있습니다. 필터를 만드는 모델까지 휴대폰 안에서 돌아가고, 사진을 서버로 보내지 않습니다.

2026년 3월부터 혼자 앱을 만들고 색 변환 모델을 학습시키고 있습니다. iOS를 기준으로 만들고 Android 빌드도 함께 확인합니다.

[화면](#화면) · [아키텍처](#아키텍처) · [문제 해결](#문제-해결) · [실행](#실행) · [자세한 설명](docs/how-it-works.md)

## 화면

<p align="center">
  <img src="docs/readme/screens/filters.webp" width="100%" alt="같은 전차 사진을 네 칸으로 나눠 원본, Classic Chrome, ACROS, Velvia 필터를 비교한 모습">
</p>

<p align="center">
  <img src="docs/readme/screens/compare.webp" width="49%" alt="가운데 선을 끌어 원본과 비교. 하코다테 고료카쿠 사진의 왼쪽은 원본, 오른쪽은 보정 후">
  <img src="docs/readme/screens/strength.webp" width="49%" alt="필터를 고르고 강도를 조절. Velvia를 85%로 입힌 모습">
</p>
<p align="center">
  <img src="docs/readme/screens/create.webp" width="49%" alt="사진을 5장까지 골라 필터 만들기. 톤을 모아 팔레트와 특징을 보여 주고 이름을 제안한다">
  <img src="docs/readme/screens/tools.webp" width="49%" alt="보정 도구 28가지. 보정 7가지와 부분·인물 7가지가 보인다">
</p>

Fuji 느낌 18종과 Leica 느낌 5종이 기본으로 들어 있습니다. 첫 번째 그림은 앱에서 필터를 하나씩 입힌 화면을 나란히 붙인 것입니다.

## 아키텍처

<p align="center">
  <img src="docs/readme/architecture.png" width="1120" alt="메모리아 아키텍처. 학습은 PC에서 LUT 119종으로 3,000쌍을 만들고 MobileNetV3 기반 조건부 LUT 모델을 학습해 LiteRT float16으로 변환한다. 휴대폰에서는 참조 사진의 색 범위를 검사하고 ReferenceTone이 사진 통계로 톤을 추정한 뒤 모델 예측을 20% 섞어 필터로 저장한다. 편집은 EditorRenderRecipe를 미리보기와 저장 isolate에 넘기고 같은 EditorRenderer로 계산한다. 번호 1과 2는 학습 데이터, 3은 색 범위 검사, 4는 톤 추정, 5는 같은 렌더링.">
</p>

필터를 만드는 길은 두 가지입니다. 마음에 드는 사진을 1~5장 고르면 공통된 톤을 추정해 필터로 만듭니다. 보정 전후 한 쌍이면 affine 변환을 맞춘 뒤 남는 오차를 작은 3D 격자로 채웁니다. 결과는 모두 같은 65³ LUT라서 편집기는 어떻게 만든 필터인지 구별하지 않습니다.

<p align="center">
  <img src="docs/readme/flow.png" width="1120" alt="참조 사진이 필터가 되기까지. 사진 1~5장에서 특징 17개를 재고 평균해 장면 차이를 줄인다. 톤 값 13개를 65³ LUT로 만들고 LiteRT 모델의 예측을 20% 섞는다. 픽셀마다 LUT를 보간해 내 사진에 적용하고, 썸네일까지 성공하면 필터 목록에 등록한다.">
</p>

| 위치 | 내용 |
|---|---|
| [`lib/engine/`](lib/engine) | LUT, 색 보정, 블러, 인물 보정, 인코딩 |
| [`lib/ai/`](lib/ai) | 모델 설치와 LiteRT 입출력 |
| [`lib/features/`](lib/features) | 편집기, 필터 만들기, 필터 목록 |
| [`ios/Runner/`](ios/Runner) | Core Image LUT 적용, WebP 인코딩 |
| [`ml_pipeline/`](ml_pipeline) | 학습 데이터, 학습, 평가, 변환 |

## 문제 해결

<p align="center">
  <img src="docs/readme/story.png" width="1120" alt="01 왜 생긴 문제인가: 마음에 드는 사진의 색감을 내 사진에도 쓰고 싶었음. 02 풀어야 했던 문제: 학습한 모델이 단순 보간보다 못했음. 03 어떻게 풀었나: LUT의 색 축을 통일, 카메라 색공간 변환을 바로잡음, 장면과 톤을 통계로 나눔, 미리보기와 저장이 같은 엔진을 씀. 04 결과: 사진 한 장으로 만든 필터의 평균 색 차이 ΔE2000이 9.11에서 7.48로, 다섯 장이면 5.89. 모델 추론 p95 135밀리초, 4K JPEG 저장 2.5초.">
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

색이 적은 사진을 넣으면 모델은 본 적 없는 색까지 지어냈습니다. 흑백 LUT 31종으로 따로 재 보니, 모델에 그대로 맡겼을 때 단순 보간보다 ΔE가 13.7 컸습니다. 그래서 모델에 넣기 전에 사진의 색을 HSV 칸으로 세어, 17³ 색 격자의 몇 %를 덮는지 잽니다. 3%에 못 미치면 필터를 만들지 않고 이유를 알려 줍니다. 흑백과 세피아 사진은 색이 없는 것이 곧 톤이라 막지 않고 단색 필터로 만듭니다. 코드는 [`reference_coverage_router.dart`](lib/engine/reference_coverage_router.dart)입니다.

### 4. 모델이 아무것도 안 한 것보다 못했습니다

위의 평가는 모두 단순 보간과 비교한 값이었습니다. 학습에 없던 보정까지 섞어 필터를 입히지 않은 사진과 비교해 보니, 사진 한 장으로 만든 필터가 오히려 원본보다 정답에서 멀었습니다. 보정하지 않은 사진을 넣어도 모델은 평균 ΔE 8.9만큼 톤을 지어냈습니다.

한 장만 보면 파란 사진이 원래 파란 장면인지 파랗게 보정한 것인지 알 수 없습니다. 그래서 무보정 사진으로 장면에 따라 색이 얼마나 달라지는지 미리 재 두고, 그 폭으로 설명되는 만큼은 톤이 아니라고 봅니다. 여러 장을 고르면 장면 차이는 평균에서 줄고 공통된 톤이 남습니다. 모델은 20%만 섞습니다.

| 보정 46종, 평균 ΔE2000 | 필터 없음 | 이전 | 지금 |
|---|---|---|---|
| 사진 1장 | 8.18 | 9.11 | 7.48 |
| 사진 3장 | 8.09 | 6.92 | 6.46 |
| 사진 5장 | 8.27 | 6.81 | 5.89 |

약한 보정을 두 장으로 볼 때는 이전 방식이 조금 나았습니다. 참조 사진의 결을 필름 입자로 잘못 읽어 필터마다 노이즈를 넣던 것도 이때 찾아 뺐습니다. 코드는 [`reference_tone.dart`](lib/engine/reference_tone.dart), 재는 방법은 [실험 기록](docs/filter-generation-experiment-inventory.md#8-참조-톤-추정)에 있습니다.

### 5. 보던 색 그대로 저장되게

원본 크기로 계산하면 슬라이더가 버벅입니다. 화면에는 긴 변 720px로 줄인 사진을 쓰고 저장할 때 원본으로 다시 계산합니다. 두 경로가 갈라지지 않도록 보정값을 불변 객체 `EditorRenderRecipe` 하나로 묶고, 같은 `EditorRenderer`가 같은 순서로 처리합니다. 무거운 계산은 별도 isolate에서 돌려 화면이 멈추지 않습니다.

| iPhone 17, 실제 기기 | 걸린 시간 |
|---|---|
| 사진 한 장의 모델 추론 p95, 30회 | 135ms |
| 4K JPEG 저장 | 2.5초 |

Android 실제 휴대폰에서는 아직 재지 못했습니다. 측정 방법은 [품질과 속도 기록](docs/device-quality-performance-validation.md)에 있습니다.

## 실행

Flutter 3.44.6을 씁니다. 필터와 모델은 저장소에 들어 있어 따로 받을 것이 없습니다.

```bash
flutter pub get --enforce-lockfile
flutter run
```

```bash
flutter analyze --no-fatal-infos
flutter test
```

모델을 다시 학습하는 방법은 [학습 파이프라인](ml_pipeline/README.md)에 있습니다.

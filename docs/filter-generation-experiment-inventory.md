# Memoria 필터 생성 실험 인벤토리

기준일: 2026-08-31

근거: `ml_pipeline/TRAINING_PROGRESS.md`, 로컬 checkpoint·report, 앱 번들 모델 SHA-256

## 결론

현재 채택 후보는 **color-v3 smoothness 0.01, seed 20260830**에서 출발한 G5다.

- PyTorch checkpoint: `conditional_lut_color-v3-smooth010-seed-20260830.pt`
- checkpoint SHA-256: `3674a5a79bc68235bf80c99f8592933d3f83f92f84e016fc189a84bf8385cf47`
- 앱 FP16 TFLite SHA-256: `a1b8ecf00632ba359b2d4dec603de6e35fc031aed9af978b14658422e02241a6`
- 제품 정책: 단일 reference coverage `<0.03`은 생성 차단
- 판정: iOS 실기기 생성·차단·저장 통과, Android 실기기는 미검증
- 2026-12-25부터 앱의 필터 만들기에는 이 모델을 쓰지 않는다. [8절](#8-참조-톤) 참고

이 문서의 `성공`은 해당 실험의 지엽적 목표를 달성했다는 뜻이다. 제품 품질을 통과했다는
뜻으로 확장해 해석하지 않는다.

## 1. 초기 모델과 데이터 기반

| ID | 시도 | 결과 | 현재 처리 |
| --- | --- | --- | --- |
| `LEGACY-DIRECT-001` | 초기 direct LUT 학습 | 실패, Val ΔE 약 14.12 | 폐기 |
| `LEGACY-PCA-V2-001` | PCA basis V2 | 제한적 baseline | 비교 기록만 유지 |
| `LEGACY-PCA-V3-001` | PCA basis V3 | 실패/불확정 | 폐기 |
| `DATA-AUDIT-001` | conditional dataset 무결성 감사 | 성공 | 스크립트 유지 |
| `DATA-SPLIT-001` | 초기 split | family leakage로 실패 | 폐기 |
| `SPLIT-CONTRACT-001` | family-aware split 계약 | 부분 완료 | color-v3 split으로 대체 |
| `HUE-MASK-001` | 17³ hue coverage mask | 성공 | color-v3 mask만 보존 |
| `EVAL-CORE-001` | LUT 평가 코어 | 부분 완료 | 코드 유지 |
| `BASELINE-DUAL-001` | identity·interpolation baseline | 성공 | 평가 기준으로 유지 |
| `LUT-OOG-AUDIT-001` | out-of-gamut 안정성 | 성공 | 감사 기록 유지 |
| `MVP-SKELETON-001` | 1-batch end-to-end smoke | 기계적 성공 | 코드 유지 |
| `STYLE-CONSISTENCY-SMOKE-001~004` | 스타일 일관성 초기 검증 | 실패 | 산출물 폐기 |
| `STYLE-CONSISTENCY-SMOKE-005~006` | smoke 보정 | 005 실패, 006 성공 | 기록만 유지 |
| `RETRIEVAL-BASELINE-001` | 유사 LUT retrieval | 성공 | 비교 기준으로 유지 |

## 2. Direct MVP 학습·파라미터 탐색

| ID | 시도 | 결과 | 현재 처리 |
| --- | --- | --- | --- |
| `MVP-TRAIN-001` | 초기 17³ conditional LUT | pipeline 성공, 성능 실패 | checkpoint 폐기 |
| `MVP-BOTTLENECK-ANALYSIS-001` | output collapse 진단 | 성공 | report 요약만 유지 |
| `MVP-INSTRUMENTED-CONTROL-001` | 계측 가능 control | 성능 실패 재확인 | checkpoint 폐기 |
| `MVP-BOUNDED-RESIDUAL-001` | bounded residual | 실패 | checkpoint 폐기 |
| `MVP-DYNAMICS-COMPARISON-001` | control/ablation dynamics | 진단 성공 | report 요약만 유지 |
| `LUT-FAMILY-HOLDOUT-001` | LUT family holdout | 성공 | color-v3 split으로 대체 |
| `COMPARISON-REPORT-001~005` | baseline/MVP 연속 비교 | 보고서 생성 성공 | 요약 기록만 유지 |
| `MVP-TRAJECTORY-CONTROL-001` | trajectory control | 측정 성공, 품질 미달 | checkpoint 폐기 |
| `MVP-DECODER-CAPACITY-001` | decoder capacity 확대 | 개선, baseline 미달 | checkpoint 폐기 |
| `MVP-ENCODER-LR-001` | encoder LR 조정 | 개선, baseline 미달 | checkpoint 폐기 |
| `MVP-COSINE-SCHEDULE-001` | cosine schedule | 실패 | checkpoint 폐기 |
| `MVP-FIXED-LR-4EPOCH-001` | fixed LR 4 epoch | 개선, baseline 미달 | checkpoint 폐기 |
| `PROTOCOL-AUDIT-001` | sample/LUT macro 평가 계약 감사 | 기존 해석 오류 확정 | 교정 계약 유지 |
| `MVP-PROTOCOL-CORRECTED-CONTROL-001` | 교정 protocol control | 완료 | checkpoint 폐기 |
| `MVP-PROTOCOL-STYLE-WEIGHT-010-001` | style loss 0.10 | 실패 | checkpoint 폐기 |
| `MVP-PROTOCOL-DECODER-CAPACITY-2048-001` | decoder 2048 | 실패 | 139MB checkpoint 폐기 |
| `MVP-PROTOCOL-LONG-TRAJECTORY-8EPOCH-001` | 8 epoch | 당시 best | G5로 대체, checkpoint 폐기 |
| `MVP-PROTOCOL-IMAGE-WEIGHT-010-001` | image weight 0.10 | 당시 best | G5로 대체, checkpoint 폐기 |
| `MVP-PROTOCOL-IMAGE-WEIGHT-000-001` | image weight 0 | 당시 best | G5로 대체, checkpoint 폐기 |
| `MVP-PROTOCOL-SMOOTHNESS-WEIGHT-020-001` | smoothness 0.02 | 당시 best | checkpoint 폐기 |
| `MVP-PROTOCOL-SMOOTHNESS-WEIGHT-040-001` | smoothness 0.04 | single-seed best | replication 후 폐기 |
| `MVP-SMOOTHNESS-MULTISEED-REPLICATION-001` | 0.01/0.04 multi-seed | practical tie, 0.01 선택 | color-v3 0.01로 승계 |

## 3. 구조화 decoder·평가 계약 탐색

| ID | 시도 | 결과 | 현재 처리 |
| --- | --- | --- | --- |
| `MVP-FAMILY-HOLDOUT-SMOOTH-010-001` | family holdout smooth 0.01 | 유효한 비교 완료 | G5로 대체 |
| `V2-FAMILY-HOLDOUT-001` | PCA V2 family baseline | 비교 완료 | checkpoint 폐기 |
| `TONE-CURVE-TARGET-AUDIT-001` | luminance tone target | 채택 가능성 확인 | 감사 코드 유지 |
| `MVP-FAMILY-TONE-CURVE-001` | Tone Curve-only | 품질 실패 | checkpoint 폐기 |
| `HUE-ANCHOR-RESIDUAL-TARGET-AUDIT-001` | hue residual anchor | 6-anchor 최소안 확인 | 감사 코드 유지 |
| `MVP-FAMILY-TONE-HUE-ANCHOR-006-001` | unsupervised 6-anchor | 실패 | checkpoint 폐기 |
| `MVP-FAMILY-TONE-HUE-ANCHOR-006-SUP-001` | supervised 6-anchor | 부분 개선, 최종 거부 | checkpoint 폐기 |
| `PROTOCOL-FIX-001` | family macro·paired bootstrap 교정 | 완료 | 현재 평가 계약으로 유지 |
| `COMPARISON-PROTOCOL-001` | pre-fix 참조 비교 | 성공 | 요약 기록만 유지 |

## 4. 축·색공간 계약 교정과 color-v3

| ID | 시도 | 결과 | 현재 처리 |
| --- | --- | --- | --- |
| `AXIS-V2-DATASET-001` | R-fastest 축 교정 dataset | G1/G2/G3 통과, G4 실패 | dataset/checkpoint 폐기 |
| `AXIS-V2-MULTISEED-001` | axis-v2 3 seed | G3 통과, G4 실패 | checkpoint 폐기 |
| `AXIS-V2-FAILURE-DIAGNOSIS-001` | validation-only 원인 분석 | Canon 계약 문제 확정 | 요약 유지 |
| `CANON-COLOR-CONTRACT-AUDIT-001` | Canon Log/Cinema Gamut 교정 | 원인 확정·교정 | 코드 유지 |
| `COLOR-V3-DATASET-001` | 교정 색공간 3,000쌍 | G1 통과 | **로컬 보존** |
| `COLOR-V3-PILOT-001` | smooth 0.01 대 style 0.10 | Canon 개선, G4 전체 실패 | smooth 0.01만 승계 |
| `COLOR-V3-CANDIDATE-SELECTION-002` | 10분 제한 후보 2개 | 후보 B 선발 | A checkpoint 폐기 |
| `COLOR-V3-FALLBACK-READINESS-003` | coverage 0.03 routing | 독립 calibration 부재로 보류 | 후속 검증으로 승계 |
| `EXTERNAL-CALIBRATION-HIGH-COVERAGE-004` | 독립 high-coverage 10 LUT | high branch 통과 | **로컬 보존** |
| `EXTERNAL-MONOCHROME-CALIBRATION-005` | 독립 low-coverage 31 LUT | low branch·결합 gate 통과 | **로컬 보존** |
| `COLOR-V3-FALLBACK-ONE-TIME-TEST-006` | 고정 test 12 LUT | G4 통과, 재튜닝 금지 | 고정 report만 보존 |
| `COLOR-V3-FALLBACK-G5-PARITY-007` | PyTorch→ONNX→FP16 TFLite | G5 통과 | **현재 채택** |

## 5. 제품 연결·실기기

| ID | 시도 | 결과 | 현재 처리 |
| --- | --- | --- | --- |
| `COLOR-V3-FALLBACK-G6-SIM-PROXY-008` | iOS Simulator 성능 proxy | 선행 통과 | 실기기 결과로 대체 |
| `COLOR-V3-BUNDLE-SWAP-BRANCH-009` | G5 앱 bundle 교체 | 기능 통과, fallback 부재로 일시 보류 | coverage 차단과 함께 채택 |
| `COLOR-V3-RUNTIME-FALLBACK-REJECTION-010` | algorithmic/identity fallback | 모두 품질 실패 | 코드 제거 |
| `G6 iPhone physical` | cold/warm, 4K, 권한, 메모리 | iOS 주요 항목 통과 | Android 실기기 남음 |
| `G5 create-filter black box` | low coverage 차단→정상 생성→저장 | iOS 실기기 통과 | 현재 회귀 gate |

## 6. 로컬 G5 재현 세트

Git에 올리지 않고 로컬에만 보존한다.

| 경로 | 용도 |
| --- | --- |
| `ml_pipeline/checkpoints/conditional_lut_color-v3-smooth010-seed-20260830.pt` | G5 원본 checkpoint |
| `ml_pipeline/data/dataset_color_v3_001/` | 학습·평가 입력 |
| `ml_pipeline/data/dataset_external_calibration_001/` | high-coverage 독립 calibration |
| `ml_pipeline/data/dataset_external_monochrome_calibration_001/` | low-coverage 독립 calibration |
| `LUT/` | color-v3 manifest가 참조하는 원본 LUT·Canon look source |
| `.venv-ml-tflite/` | 고정 Python 3.11 TFLite 변환·parity 환경 |
| `ml_pipeline/reports/splits/color_v3_001/` | 고정 family split |
| `ml_pipeline/reports/hue_masks/color_v3_001/` | 고정 coverage mask |
| `ml_pipeline/reports/validation/color_v3*` | G4·routing 평가 결과 |
| `ml_pipeline/reports/validation/external*` | 독립 calibration 결과 |
| `ml_pipeline/reports/deployment/color_v3_fallback_003_*` | G5 parity 요약·fixture·FP16 산출물 |

앱 실행에 필요한 최종 FP16 TFLite는 `assets/models/` 아래에 Git으로 배포된다. 위 로컬 세트는
재학습·평가·변환 재현을 위한 것이며 앱 runtime에서 읽지 않는다.

## 7. 정리 정책

- 삭제: legacy, axis-v2, 실패 ablation, 이전 best checkpoint와 training state
- 삭제: 이전 dataset, 중간 ONNX/SavedModel/export, 구형 report와 cache
- 보존: G5 checkpoint, color-v3·독립 calibration data, 고정 split/mask, G4/G5 핵심 report
- Git 보존: 재현 스크립트, 실험 요약, 소형 실기기 증거, 최종 앱 TFLite
- Git 제외: dataset, PyTorch checkpoint, training state, ONNX, SavedModel, 대용량 중간 report

## 8. 참조 톤

`REFERENCE-TONE-ABSORB-012` · 2026-12-25 · 채택했다가 013으로 바꿈

앞의 평가는 모두 단순 보간과 비교했고, 필터를 입히지 않은 사진과 비교한 적이 없었다. 학습에 쓰지 않은 보정으로 다시 재니 한 장 경로(G5 모델)의 평균 ΔE2000이 필터를 입히지 않은 사진보다 나빴다. 앞 절의 고정 test LUT 12개는 다시 쓰지 않았다.

방법: 무보정 사진 27장에 알려진 보정을 입혀 참조로 주고, 만든 필터를 참조에 없던 사진 6장에 적용해 두 가지를 쟀다.

- 정답과의 ΔE2000: 같은 사진에 정답 보정을 입힌 것과의 색 차이. 보정만 되찾는지 본다.
- 분위기의 거리: 필터를 입힌 사진들과 참조 사진들의 밝기·색 분포 차이(Oklab에서 40방향으로 비춘 1차원 분포 차이의 제곱평균제곱근, ×100). 고른 사진처럼 보이는지 본다.

사진은 세 묶음으로 나눠 참조로 쓰는 사진은 통계를 구할 때 뺐다. 보정은 앱의 필름 LUT 10종, 공개 라이브러리 pilgram의 필터 12종, 무작위 보정 24종이고 보정마다 두 번 뽑았다(장수마다 n=92). 이전 앱은 기본 강도 80%, 새 방식은 기본 세기 100%로 비교했다. 칸은 `ΔE / 분위기의 거리`다.

| 참조 사진 | 필터 없음 | 이전 앱 | 새 방식 기본 | 새 방식 사진 그대로 |
|---|---|---|---|---|
| 1장 | 8.17 / 11.0 | 9.04 / 9.6 | 8.07 / 8.2 | 12.27 / 5.6 |
| 2장 | 8.20 / 9.0 | 7.15 / 7.6 | 6.85 / 6.5 | 9.62 / 5.1 |
| 3장 | 8.17 / 7.7 | 7.07 / 6.6 | 6.43 / 5.6 | 8.29 / 4.7 |
| 5장 | 8.09 / 6.9 | 6.78 / 5.8 | 5.89 / 5.0 | 7.18 / 4.2 |

기본 세기의 분위기 거리는 80~88%의 경우에서 이전 앱보다 가까웠다. 다만 한 장일 때는 45%에서 정답과의 ΔE가 필터 없음보다 컸다. 장면의 색까지 함께 담기 때문이고, 어디까지 담을지는 톤 맞추기 화면에서 사용자가 정한다.

흑백·단색조 LUT 9종은 앱이 한 장이면 막고 여러 장이면 컬러 필터로 만들던 경우다(장수마다 n=18).

| 참조 사진 | 필터 없음 | 이전 방식 | 새 방식 기본 |
|---|---|---|---|
| 1장 | 14.20 / 10.8 | 11.99 / 9.6 | 6.91 / 7.5 |
| 3장 | 14.79 / 7.4 | 12.49 / 6.2 | 5.48 / 5.7 |

접은 시도

- `REFERENCE-TONE-PRIOR-011`, 조심스러운 추정만 쓰기: 한 장의 ΔE는 더 낮았지만(7.7 대 7.9) 분위기의 거리가 9.4에 머물러 눈으로는 거의 티가 나지 않았다. 지금은 절반만 섞는다.
- 신경망 LUT 섞기: 기본 세기에 20%를 섞으면 한두 장에서 ΔE가 0.2~0.3 줄고 분위기의 거리는 늘었으며, 세 장부터는 둘 다 나빠졌다. 미리보기와 저장 결과를 같게 하려고 뺐다.
- 신경망 LUT를 사진마다 예측해 평균: 처음 보는 보정에서 필터 없음보다 나빴다. 5장에서도 8.5 대 7.3.
- 특징에서 톤으로 가는 2층 신경망: 선형 추정보다 전체 평균이 나빴다(7.32 대 6.80).
- 무채색의 평균 대신 가장 넓은 무채색 계열을 읽기: ΔE가 0.1 남짓 줄었지만 눈으로 구별되지 않았다.
- 톤이 다른 사진을 완전히 빼기: 5장 중 한 장만 다를 때 그 사진을 맞힌 비율이 47%였다. 확연히 다를 때만 비율을 줄이고, 중심 사진은 사용자가 고른다.

한계: 통계에 쓴 사진이 27장으로 적고, 정답이 있는 합성 문제에서 잰 값이다. 분위기의 거리는 새 방식이 줄이려는 값과 닮아 있어, 사람이 더 마음에 들어 하는지는 따로 확인해야 한다.

재현: `54_fit_reference_tone_prior.py`가 통계를 만들고 `55_evaluate_reference_tone.py`가 새 방식을 잰다. 이전 방식은 `e592636`의 `custom_lut_core.dart`를 Python으로 옮겨 쟀고, 같은 사진으로 만든 실제 LUT와의 차이가 ΔE 0.1~0.6임을 확인했다.

### 가까운 색끼리 옮기기

`REFERENCE-TONE-TRANSPORT-013` · 2026-12-25 · 채택. 첫 단계(조심스러운 추정)는 014로 바꿈

012로 만든 필터를 여러 사진에 입혀 보며 다시 점검했다. 평균 점수에서는 보이지 않던 문제가 나왔다.

- 색 분포 전체를 2×2 행렬 하나로 옮기니 참조에 없는 색까지 함께 돌았다. 숲 사진으로 만들면 피부가 녹색으로, 파란 전차가 보라색으로 바뀌었다.
- 아이폰이 쓰는 Display P3 사진을 sRGB로 읽어, 직접 찍은 네 장의 채도가 8~13% 옅어졌다. 참조로 읽을 때와 필터를 입혀 저장할 때 모두 그랬다.
- '사진 그대로'까지 올리면 저장할 때 안전 검사에 걸려 세기가 줄어, 미리 본 색과 저장된 필터가 다른 경우가 있었다.
- 필터 파일을 절대 경로로 기억해, iOS에서 앱을 업데이트하면 만든 필터가 열리지 않았다.

방법: 조심스러운 추정은 그대로 두고 특징을 17개에서 23개로 늘렸다. '그대로 옮기기'는 가까운 색끼리만 옮기는 불균형 최적 수송으로 바꿨다. 밝기를 먼저 맞추고(가깝다고 볼 폭 0.08, 밝기 차이는 색 차이의 0.5배) 비슷한 밝기끼리 색을 맞춘다(폭 0.06, 1.5배). 색마다 돌 수 있는 각도도 제한했다. 평가는 012와 같은 방법이고, 사진을 51장으로 늘려 참조로 쓰는 사진은 통계에서 뺐다. 칸은 `ΔE / 분위기의 거리`이고 보정 46종을 두 번씩 뽑았다(장수마다 n=92).

| 참조 사진 | 필터 없음 | 이전 앱 | 012 기본 | 013 기본 | 012 사진 그대로 | 013 사진 그대로 |
|---|---|---|---|---|---|---|
| 1장 | 8.31 / 10.2 | 8.92 / 9.1 | 7.69 / 7.5 | 7.85 / 6.9 | 10.97 / 5.2 | 10.18 / 5.0 |
| 2장 | 8.35 / 9.3 | 7.21 / 7.7 | 6.70 / 6.8 | 6.42 / 6.2 | 9.08 / 5.2 | 8.15 / 4.8 |
| 3장 | 8.31 / 7.8 | 7.14 / 6.5 | 6.17 / 5.7 | 5.93 / 5.1 | 7.32 / 4.7 | 7.26 / 4.0 |
| 5장 | 8.26 / 7.3 | 7.00 / 6.1 | 5.55 / 5.2 | 5.40 / 4.7 | 6.41 / 4.5 | 6.67 / 3.9 |

기본 세기의 분위기 거리는 83~92%의 경우에서 이전 앱보다 가까웠다. 한 장일 때 48%에서 정답과의 ΔE가 필터 없음보다 큰 것은 012와 같은 이유다.

흑백·단색조 LUT 9종(장수마다 n=18)은 012와 거의 같다.

| 참조 사진 | 필터 없음 | 이전 앱 | 012 기본 | 013 기본 |
|---|---|---|---|---|
| 1장 | 14.55 / 8.5 | 12.11 / 7.8 | 6.89 / 6.3 | 7.22 / 6.4 |
| 3장 | 13.99 / 7.2 | 12.10 / 5.8 | 5.72 / 5.3 | 5.52 / 5.2 |

보정하지 않은 사진 51장을 참조로 썼을 때 색이 얼마나 엉뚱하게 도는지도 쟀다.

| 재는 것 | 012 기본 | 013 기본 | 012 사진 그대로 | 013 사진 그대로 |
|---|---|---|---|---|
| 피부색 17가지가 사람 피부의 색상을 벗어난 비율 | 2.5% | 1.6% | 10.3% | 3.8% |
| 그 비율이 가장 나쁜 사진 | 24% | 24% | 76% | 35% |
| 진한 색의 색상이 돈 각도(평균) | 5.7도 | 6.5도 | 14.2도 | 10.6도 |

나아지지 않은 것: 한 장을 기본 세기로 쓸 때의 ΔE는 012보다 2%, 다섯 장을 사진 그대로 쓸 때의 ΔE는 4% 크다. 흑백은 차이가 거의 없다.

안전: 참조 157가지에 기본, 사진 그대로, 그 위에서 직접 조절을 끝까지 올린 경우와 내린 경우를 저장 기준으로 검사해 걸린 것이 없다.

속도: 앱과 같은 Dart 코드를 CI 서버(Intel Xeon, 한 코어)에서 재면 톤 읽기 62~81ms(빛과 색을 다른 사진에서 가져오면 162ms), 미리보기(긴 변 900px 한 장과 128px 여덟 장) 34ms, 65³ LUT 140ms다. 휴대폰에서 잰 값은 아니다.

접은 시도

- 밝기와 색을 한 번에 옮기기: 013의 첫 모습이다. 노을 사진의 밝은 주황이 중간 밝기의 푸른빛과 섞여 사라졌다. '사진 그대로'에서 밝은 무채색이 참조의 같은 밝기 색을 따라가는 정도(1이면 똑같음)가 그 사진에서 0.40, 무보정 사진 51장에서 0.65였다. 두 번에 나누니 0.69와 0.71이 됐고 분위기의 거리는 같거나 조금 줄었다.
- 한 번에 옮기되 밝기 차이를 크게 치기: 노을빛은 살아나지만(0.63) 밝기 분포가 덜 맞아, 한 장을 사진 그대로 쓸 때의 분위기 거리가 5.3에서 6.1로 커졌다.
- 비슷한 장면의 무보정 사진과 비교하기: 장면이 비슷한 사진만 골라 빼면 나아질 것으로 봤지만 차이가 없었다.
- 장면 차이의 비중 키우기: 값을 바꿔도 결과가 거의 같았다.
- 도는 각도를 LUT 칸마다 제한하기: 피부색의 경계가 가팔라 머리카락 가장자리에 색 띠가 생겼다. 지금은 성긴 격자에서 제한하고 사이를 이어 읽는다.
- 기본 세기 올리기(옮기는 비율 45%에서 60%로): 분위기의 거리는 한 장 6.9에서 6.3으로, 두 장 6.2에서 5.8로 줄지만 정답과의 ΔE가 7.85에서 8.37로, 6.42에서 6.76으로 커졌다. 더 닮게 하고 싶으면 화면에서 올릴 수 있어 기본은 그대로 뒀다.

한계: 정답이 있는 합성 문제에서 잰 값이고, 분위기의 거리는 줄이려는 값과 닮아 있다. 사람이 더 마음에 들어 하는지는 따로 확인해야 한다.

재현: `54_fit_reference_tone_prior.py`와 `55_evaluate_reference_tone.py`가 통계와 새 방식의 값을 만든다. 012는 `a59a309`의 `ml_pipeline/reference_tone.py`로, 이전 앱은 012와 같은 방법으로 쟀다.

### 카메라 톤과 촬영 기록

`REFERENCE-TONE-CAMERA-014` · 2026-12-25 · 채택

여러 카메라로 찍은 사진에서 그 카메라의 톤을 가져올 수 있는지 확인했다. 013으로는 되지 않았다.

- 후지필름의 필름 시뮬레이션 열 가지(벨비아, 아스티아, 클래식 크롬, 프로 네거 스탠더드와 하이, 이터나, 리얼라 에이스, 클래식 네거, 노스탤직 네거, 블리치 바이패스)는 표준인 프로비아와 평균 ΔE 3.0 다를 뿐이다. 사진마다 장면이 다른 폭은 그보다 훨씬 크다.
- 그런 사진 한 장을 013에 주면 기본 세기의 ΔE가 6.88로, 필터를 입히지 않은 것(2.98)보다 멀어졌다. 열 장을 줘도 3.91이었다.
- 보정하지 않은 사진을 줘도 톤을 지어냈다. 원본과의 ΔE가 한 장이면 7.53, 다섯 장이면 4.71이었다.

방법

- 조심스러운 추정에서 세 가지 설명을 견줘 가능성만큼 섞는다. 보정하지 않은 사진, 알려진 카메라 톤 14종, 따로 보정한 사진이다. 따로 보정한 사진일 때만 톤 값 13개를 되짚는다. 사진을 보기 전에는 따로 보정했을 가능성을 보정하지 않았을 가능성의 30배로 잡는다.
- 알려진 톤은 앱에 들어 있는 후지필름 필터에서 만든다. 표가 RAW에 입히도록 만들어진 것이라, 완성된 사진에 그대로 입히면 표준 톤이 두 번 들어간다. 그래서 프로비아로 찍은 사진을 그 톤으로 찍은 사진으로 바꾸는 차이만 쓴다. 이터나, 클래식 네거, 노스탤직 네거는 표의 사용 조건을 확인할 때까지 넣지 않는다.
- 특징을 23개에서 55개로 늘렸다. 색상 여덟 갈래마다 색상이 돈 정도와 진하기와 밝기를 보고, 무채색의 치우침을 밝기 네 군데에서 더 촘촘히 본다.
- 통계를 구한 사진을 51장에서 239장으로 늘렸다. 더한 188장은 카메라와 휴대폰 180종으로 찍은 것이다.
- 후지필름 원본의 촬영 기록에서 필름 시뮬레이션을 읽는다. 사진 절반이 같은 톤을 적고 있으면 그 톤일 가능성을 10¹²배로 본다. 찍은 뒤 세게 보정해 색이 전혀 맞지 않으면 이만큼 곱해도 기록을 따르지 않는다.
- 참조 사진을 10장까지 받고, 둘째 단계 없이 읽은 톤만 담는 '톤만'을 고를 수 있게 했다.

평가: 012, 013과 같은 방법이고 사진만 239장으로 늘렸다. 참조로 쓰는 사진은 통계에서 뺐다. 카메라 톤의 정답은 앱의 표가 아니라 다른 사람이 측정해 공개한 표(FujifilmCameraProfiles)로 만들었다. 칸은 정답과의 ΔE2000이다.

촬영 기록이 없는 카메라 톤 열 가지(장수마다 n=40)

| 참조 사진 | 필터 없음 | 013 기본 | 014 기본 | 014 톤만 |
|---|---|---|---|---|
| 1장 | 2.98 | 6.88 | 6.13 | 4.15 |
| 3장 | 3.04 | 5.37 | 4.12 | 2.91 |
| 5장 | 3.07 | 5.00 | 3.77 | 2.73 |
| 10장 | 3.14 | 3.91 | 2.82 | 2.35 |

앱이 기록에서 알아보는 다섯 가지(벨비아, 아스티아, 클래식 크롬, 프로 네거 둘, 장수마다 n=60)

| 참조 사진 | 필터 없음 | 013 기본 | 014 톤만, 기록 없음 | 014 톤만, 기록 있음 |
|---|---|---|---|---|
| 1장 | 2.23 | 7.15 | 4.10 | 1.01 |
| 3장 | 2.22 | 5.20 | 2.17 | 0.98 |
| 5장 | 2.23 | 4.70 | 1.82 | 1.01 |
| 10장 | 2.23 | 4.01 | 1.58 | 0.98 |

기록이 있을 때 240번 가운데 가장 나쁜 값은 1.74다. 남는 1.0은 앱의 표와 정답으로 쓴 표가 서로 다른 만큼이다.

다른 보정에서 기본 세기의 ΔE(013 → 014)

| 보정 | 1장 | 3장 | 5장 | 10장 |
|---|---|---|---|---|
| 보정 없음 (n=16) | 7.53 → 6.91 | 5.20 → 3.85 | 4.71 → 2.99 | 3.53 → 2.20 |
| 필름 8종 (n=32) | 7.51 → 7.27 | 5.81 → 5.41 | 5.73 → 5.34 | 5.03 → 4.66 |
| 사진 앱 필터 4종 (n=16) | 9.14 → 9.08 | 8.06 → 7.85 | 7.27 → 7.15 | 6.89 → 6.74 |
| 무작위 보정 12종 (n=48) | 7.04 → 6.94 | 4.75 → 4.79 | 4.70 → 4.40 | 3.56 → 3.58 |
| 앱이 아는 흑백 4종 (n=16) | 5.25 → 2.88 | 5.03 → 1.96 | 5.38 → 2.12 | 4.16 → 1.42 |
| 앱이 모르는 흑백 4종 (n=16) | 8.23 → 5.87 | 5.65 → 3.60 | 6.02 → 3.77 | 4.72 → 3.48 |

013과 같은 사진 51장, 같은 보정 46종으로도 다시 쟀다(장수마다 n=92, 칸은 `ΔE / 분위기의 거리`).

| 참조 사진 | 필터 없음 | 이전 앱 | 013 기본 | 014 기본 | 013 사진 그대로 | 014 사진 그대로 |
|---|---|---|---|---|---|---|
| 1장 | 8.31 / 10.2 | 8.92 / 9.1 | 7.85 / 6.9 | 7.55 / 7.1 | 10.18 / 5.0 | 10.01 / 5.1 |
| 2장 | 8.35 / 9.3 | 7.21 / 7.7 | 6.42 / 6.2 | 6.46 / 6.5 | 8.15 / 4.8 | 8.05 / 4.9 |
| 3장 | 8.31 / 7.8 | 7.14 / 6.5 | 5.93 / 5.1 | 6.05 / 5.5 | 7.26 / 4.0 | 7.08 / 4.3 |
| 5장 | 8.26 / 7.3 | 7.00 / 6.1 | 5.40 / 4.7 | 5.55 / 5.1 | 6.67 / 3.9 | 6.40 / 4.2 |

기본 세기의 분위기 거리는 77~88%의 경우에서 이전 앱보다 가까웠다. 흑백·단색조 9종은 한 장에서 7.22 / 6.4가 5.23 / 5.8로, 세 장에서 5.52 / 5.2가 4.63 / 4.9로 줄었다. 이 가운데 다섯은 앱이 아는 톤이다. 보정하지 않은 사진 51장을 참조로 썼을 때 피부색이 벗어나는 비율은 기본 1.6%에서 1.2%, 사진 그대로 3.8%에서 3.0%가 됐고 톤만은 0.2%다.

나아지지 않은 것

- 촬영 기록이 없으면 한 장으로 카메라 톤을 알아낼 수 없다. 톤만으로 담아도 4.15로, 필터를 입히지 않은 것보다 멀다. 다섯 장을 넘겨야 조금 가까워진다.
- 센 보정을 두 장 이상에서 기본 세기로 담으면 013보다 ΔE가 1~3%, 분위기의 거리가 0.3~0.4 크다. 보정하지 않은 사진일 가능성을 남겨 두기 때문이다.

촬영 기록: 후지필름 X100과 X10의 원본 JPEG, X100V의 RAW에서 읽은 값이 다른 EXIF 라이브러리로 읽은 값과 같았고, 다른 카메라의 파일 316개에서는 아무것도 읽지 않았다. iOS 시뮬레이터의 사진 보관함에 X100과 X10의 원본을 넣어 보니, '최근 사진'에서 고르면 기록이 남고 시스템 사진 선택 창의 플러그인이 하는 대로 다시 저장하면 사라졌다.

안전: 참조 157가지와 촬영 기록을 넣은 42가지에 톤만(100%와 200%), 기본, 사진 그대로, 직접 조절을 끝까지 올린 경우와 내린 경우를 저장 기준으로 검사해 걸린 것이 없다.

속도: 앱과 같은 Dart 코드를 CI 서버(AMD EPYC 9V74, 한 코어)에서 재면 열어 둔 사진 한 장의 특징 재기 28ms, 촬영 기록 찾기 0.4ms, 톤 읽기 109ms(빛과 색을 다른 사진에서 가져오면 219ms), 미리보기 41ms, 65³ LUT 165ms다. 톤 읽기는 한 장이든 열 장이든 같다. 휴대폰에서 잰 값은 아니다.

접은 시도

- '톤만'을 더 조심스럽게 따로 만들기: 카메라 톤의 ΔE는 더 낮았지만, 실제 라이카와 후지필름 사진으로 만들면 원본과 눈으로 구별되지 않았다. 추정 하나로 합쳤다.
- 촬영 기록을 10⁶배만 믿기: 하늘만 찍은 사진처럼 장면이 한쪽으로 치우치면 기록이 무시돼, 한 장의 평균이 1.49였다.

한계: 카메라 톤은 공개된 측정 표로 만든 값이고, 같은 장면을 실제 카메라에서 두 톤으로 찍어 견준 것이 아니다. 라이카를 비롯한 다른 카메라는 정답으로 쓸 표가 없어 재지 못했다. 렌즈의 흐림, 입자, 주변부 어두워짐은 색을 바꾸는 필터로 옮길 수 없다.

재현: `54_fit_reference_tone_prior.py`와 `55_evaluate_reference_tone.py --camera-tables`가 통계와 014의 값을 만든다. 013은 `11f8a59`의 `ml_pipeline/reference_tone.py`로 쟀다.

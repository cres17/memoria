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

`REFERENCE-TONE-ABSORB-012` · 2026-12-25 · 채택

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

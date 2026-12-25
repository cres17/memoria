import 'dart:convert';
import 'dart:typed_data';

import 'reference_tone_prior_data.dart';
import 'reference_tone_sample.dart';

// 무보정 사진들에서 구한 통계와 알려진 카메라 톤. reference_tone_prior_data.dart의 글자를 숫자로
// 읽는다. 값이 이어진 순서는 아래에 적은 순서와 같다.

const int _features = ReferenceToneSample.featureCount;

/// 톤 값의 수: 밝기 곡선 6, 색조 a 3, 색조 b 3, 채도.
const int kToneParams = 13;

final Float32List _statistics =
    base64Decode(kToneStatistics).buffer.asFloat32List();

const int _tone = _features;
const int _scene = _tone + _features * _features;
const int _cross = _scene + _features * _features;
const int _plain = _cross + _features * kToneParams;
const int _looks = _plain + _features;
final int _palette = _statistics.length - kPlainPaletteLength * 4;

/// 보정한 사진들까지 모두 더한 특징의 평균.
final Float32List kToneFeatureMean =
    Float32List.sublistView(_statistics, 0, _tone);

/// 센 보정이 특징에 만드는 분산.
final Float32List kToneLookCovariance =
    Float32List.sublistView(_statistics, _tone, _scene);

/// 장면 차이가 특징에 만드는 분산.
final Float32List kToneSceneCovariance =
    Float32List.sublistView(_statistics, _scene, _cross);

/// 특징과 톤 값의 공분산.
final Float32List kToneCrossCovariance =
    Float32List.sublistView(_statistics, _cross, _plain);

/// 보정하지 않은 사진의 특징 평균.
final Float32List kPlainFeatureMean =
    Float32List.sublistView(_statistics, _plain, _looks);

/// 알려진 카메라 톤마다 특징이 달라지는 양. 표준(0번)은 빠져 있다.
final Float32List kCameraLookShifts =
    Float32List.sublistView(_statistics, _looks, _palette);

/// 보정하지 않은 사진들에 흔한 색 (L, a, b)와 넓이.
final Float32List kPlainPalette =
    Float32List.sublistView(_statistics, _palette);

/// 알려진 카메라 톤마다 격자 칸의 색 이동량 (L, a, b). [kCameraLookStep]을 곱해 쓴다.
final Int8List kCameraLookChanges =
    Int8List.sublistView(base64Decode(kCameraLookChangesText));

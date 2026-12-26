import 'dart:math' as math;
import 'dart:typed_data';

// 참조 톤 계산에서 함께 쓰는 작은 수학 함수들.

double toneBell(double value, double center, double width) {
  final z = (value - center) / width;
  return math.exp(-0.5 * z * z);
}

/// [full]이면 1, [none]이면 0. 그 사이는 직선으로 잇는다.
double toneRamp(double value, double full, double none) =>
    ((none - value) / (none - full)).clamp(0.0, 1.0);

/// [low]에서 0, [high]에서 1이 되는 매끄러운 계단.
double toneSmoothstep(double value, double low, double high) {
  final t = ((value - low) / (high - low)).clamp(0.0, 1.0);
  return t * t * (3 - 2 * t);
}

double toneMean(List<double> values) =>
    values.fold(0.0, (sum, value) => sum + value) / values.length;

double toneQuantile(List<double> sorted, double q) {
  final position = (sorted.length - 1) * q;
  final low = position.floor();
  final high = math.min(low + 1, sorted.length - 1);
  return sorted[low] + (sorted[high] - sorted[low]) * (position - low);
}

/// [knots] 위치의 값을 직선으로 이어 읽는다. 바깥은 끝값을 유지한다.
double toneLerp(List<double> knots, List<double> values, double position) {
  if (position <= knots.first) return values.first;
  for (var i = 1; i < knots.length; i++) {
    if (position > knots[i]) continue;
    final part = (position - knots[i - 1]) / (knots[i] - knots[i - 1]);
    return values[i - 1] * (1 - part) + values[i] * part;
  }
  return values[knots.length - 1];
}

/// 0부터 1까지 고르게 나눈 표를 이어 읽는다.
double toneTable(List<double> table, double position) {
  final at = position.clamp(0.0, 1.0) * (table.length - 1);
  final low = at.floor().clamp(0, table.length - 2);
  return table[low] + (table[low + 1] - table[low]) * (at - low);
}

/// 분산 행렬(대칭이고 양의 정부호)을 아래쪽 삼각 행렬로 나눠 둔 것.
class ToneCovariance {
  final int size;
  final Float64List _lower;

  ToneCovariance(this.size, double Function(int row, int column) at)
      : _lower = Float64List(size * size) {
    for (var i = 0; i < size; i++) {
      for (var j = 0; j <= i; j++) {
        var value = at(i, j);
        for (var k = 0; k < j; k++) {
          value -= _lower[i * size + k] * _lower[j * size + k];
        }
        _lower[i * size + j] =
            i == j ? math.sqrt(value) : value / _lower[j * size + j];
      }
    }
  }

  Float64List _forward(List<double> right) {
    final out = Float64List(size);
    for (var i = 0; i < size; i++) {
      var value = right[i];
      for (var k = 0; k < i; k++) {
        value -= _lower[i * size + k] * out[k];
      }
      out[i] = value / _lower[i * size + i];
    }
    return out;
  }

  /// 분산을 감안한 [gap]의 거리의 제곱.
  double squaredDistance(List<double> gap) =>
      _forward(gap).fold(0.0, (sum, value) => sum + value * value);

  /// 이 분산을 가진 정규분포에서 평균과 [gap]만큼 다른 값이 나올 가능성의 로그. 상수는 뺀다.
  double logDensity(List<double> gap) {
    var logRoot = 0.0;
    for (var i = 0; i < size; i++) {
      logRoot += math.log(_lower[i * size + i]);
    }
    return -0.5 * squaredDistance(gap) - logRoot;
  }

  /// 행렬 x 답 = [right]인 답.
  Float64List solve(List<double> right) {
    final out = _forward(right);
    for (var i = size - 1; i >= 0; i--) {
      var value = out[i];
      for (var k = i + 1; k < size; k++) {
        value -= _lower[k * size + i] * out[k];
      }
      out[i] = value / _lower[i * size + i];
    }
    return out;
  }
}

import 'dart:math' as math;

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

/// 부분 피벗 가우스 소거. 공분산 행렬이라 항상 풀린다.
List<double> toneSolve(List<List<double>> matrix, List<double> right) {
  final n = right.length;
  final a = [
    for (var i = 0; i < n; i++) [...matrix[i], right[i]],
  ];
  for (var column = 0; column < n; column++) {
    var pivot = column;
    for (var row = column + 1; row < n; row++) {
      if (a[row][column].abs() > a[pivot][column].abs()) pivot = row;
    }
    final swap = a[column];
    a[column] = a[pivot];
    a[pivot] = swap;
    for (var row = column + 1; row < n; row++) {
      final factor = a[row][column] / a[column][column];
      for (var k = column; k <= n; k++) {
        a[row][k] -= factor * a[column][k];
      }
    }
  }
  final out = List<double>.filled(n, 0);
  for (var row = n - 1; row >= 0; row--) {
    var value = a[row][n];
    for (var k = row + 1; k < n; k++) {
      value -= a[row][k] * out[k];
    }
    out[row] = value / a[row][row];
  }
  return out;
}

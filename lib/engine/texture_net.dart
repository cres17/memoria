import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'texture_net_data.dart';

// 질감을 재는 작은 신경망들. texture_net_data.dart의 글자를 숫자로 읽는다. 값이 이어진 순서는
// ml_pipeline/56_fit_camera_texture.py가 쓴 순서와 같다.

/// 한 단계의 사진에서 뽑는 특징의 수.
const int kTextureFeatures = 58;

/// 가장자리 어두워짐을 볼 때 뽑는 특징의 수.
const int kFalloffFeatures = 19;

/// 입자, 그 어두운·중간·밝은 곳의 비율, 색 노이즈, 선명한 정도.
final TextureNet kTextureNet = _nets.$1;

/// 입자, 색 노이즈, 선명한 정도를 얼마나 틀릴지.
final TextureNet kTextureDoubtNet = _nets.$2;

/// 네 귀퉁이가 어두워진 비율.
final TextureNet kFalloffNet = _nets.$3;

final (TextureNet, TextureNet, TextureNet) _nets = () {
  final values = base64Decode(kTextureNets).buffer.asFloat32List();
  var at = 0;
  TextureNet next(List<int> sizes) {
    final net = TextureNet._(values, at, sizes);
    at = net._end;
    return net;
  }

  return (
    next(const [kTextureFeatures, 32, 16, 6]),
    next(const [kTextureFeatures, 16, 3]),
    next(const [kFalloffFeatures, 12, 1]),
  );
}();

/// 같은 모양으로 세 번 배운 신경망. 세 답을 평균한다.
class TextureNet {
  static const int _copies = 3;

  final Float32List _values;
  final int _start;
  final List<int> _sizes;

  const TextureNet._(this._values, this._start, this._sizes);

  int get _end {
    var length = _sizes.first * 2;
    for (var k = 1; k < _sizes.length; k++) {
      length += _copies * (_sizes[k - 1] + 1) * _sizes[k];
    }
    return _start + length;
  }

  Float64List answer(List<double> features) {
    final inputs = _sizes.first;
    final seen = Float64List(inputs);
    for (var i = 0; i < inputs; i++) {
      seen[i] =
          ((features[i] - _values[_start + i]) / _values[_start + inputs + i])
              .clamp(-4.0, 4.0);
    }
    final total = Float64List(_sizes.last);
    var at = _start + inputs * 2;
    for (var copy = 0; copy < _copies; copy++) {
      var layer = seen;
      for (var k = 1; k < _sizes.length; k++) {
        final from = _sizes[k - 1], to = _sizes[k];
        final next = Float64List(to);
        for (var j = 0; j < to; j++) {
          var sum = _values[at + from * to + j].toDouble();
          for (var i = 0; i < from; i++) {
            sum += layer[i] * _values[at + i * to + j];
          }
          next[j] = k < _sizes.length - 1 ? _tanh(sum) : sum;
        }
        at += (from + 1) * to;
        layer = next;
      }
      for (var j = 0; j < total.length; j++) {
        total[j] += layer[j] / _copies;
      }
    }
    return total;
  }

  static double _tanh(double x) {
    if (x > 20) return 1;
    if (x < -20) return -1;
    final e = math.exp(2 * x);
    return (e - 1) / (e + 1);
  }
}

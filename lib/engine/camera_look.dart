import 'dart:typed_data';

/// 색이 어떻게 바뀌는지 표로 알고 있는 카메라 톤.
///
/// 순서가 곧 번호라서 ml_pipeline/54_fit_reference_tone_prior.py와 같아야 한다.
enum CameraLook {
  standard('Provia'),
  velvia('Velvia'),
  astia('Astia'),
  classicChrome('Classic Chrome'),
  proNegStd('Pro Neg. Std'),
  proNegHi('Pro Neg. Hi'),
  acros('ACROS'),
  acrosYellow('ACROS + Ye'),
  acrosRed('ACROS + R'),
  acrosGreen('ACROS + G'),
  mono('Monochrome'),
  monoYellow('Monochrome + Ye'),
  monoRed('Monochrome + R'),
  monoGreen('Monochrome + G'),
  sepia('Sepia');

  /// 앱의 기본 필터 목록과 같은 이름.
  final String label;

  const CameraLook(this.label);

  bool get isMonochrome => index >= acros.index;

  /// 후지필름 카메라가 원본 [file]에 적어 둔 필름 시뮬레이션.
  ///
  /// 기록이 없거나(SNS에서 받은 사진은 대개 지워져 있다) 표에 없는 톤이면 null이다.
  static CameraLook? recordedIn(Uint8List file) {
    final note = _findNote(file);
    if (note == null) return null;
    final color = _readShort(note, _colorTag);
    return _monochromeCodes[color] ?? _filmCodes[_readShort(note, _filmTag)];
  }
}

const int _filmTag = 0x1401, _colorTag = 0x1003;

const _filmCodes = {
  0x000: CameraLook.standard,
  0x120: CameraLook.astia,
  0x200: CameraLook.velvia,
  0x400: CameraLook.velvia,
  0x500: CameraLook.proNegStd,
  0x501: CameraLook.proNegHi,
  0x600: CameraLook.classicChrome,
};

/// 흑백과 세피아는 필름이 아니라 색 농도 칸에 적힌다.
const _monochromeCodes = {
  0x300: CameraLook.mono,
  0x301: CameraLook.monoRed,
  0x302: CameraLook.monoYellow,
  0x303: CameraLook.monoGreen,
  0x310: CameraLook.sepia,
  0x500: CameraLook.acros,
  0x501: CameraLook.acrosRed,
  0x502: CameraLook.acrosYellow,
  0x503: CameraLook.acrosGreen,
};

/// 후지필름이 덧붙이는 정보는 'FUJIFILM'과 목록의 위치(12)로 시작한다.
const _noteStart = [
  0x46, 0x55, 0x4A, 0x49, 0x46, 0x49, 0x4C, 0x4D, 12, 0, 0, 0, //
];

/// 촬영 정보는 파일 앞쪽에 있어 여기까지만 찾는다.
const int _searchLength = 256 * 1024;

ByteData? _findNote(Uint8List file) {
  final end = file.length < _searchLength ? file.length : _searchLength;
  for (var at = 0; at + _noteStart.length <= end; at++) {
    var same = 0;
    while (same < _noteStart.length && file[at + same] == _noteStart[same]) {
      same++;
    }
    if (same == _noteStart.length) return ByteData.sublistView(file, at);
  }
  return null;
}

int? _readShort(ByteData note, int tag) {
  const first = 12, entrySize = 12, shortType = 3;
  if (note.lengthInBytes < first + 2) return null;
  final count = note.getUint16(first, Endian.little);
  for (var i = 0; i < count; i++) {
    final entry = first + 2 + i * entrySize;
    if (entry + entrySize > note.lengthInBytes) return null;
    if (note.getUint16(entry, Endian.little) != tag) continue;
    return note.getUint16(entry + 2, Endian.little) == shortType
        ? note.getUint16(entry + 8, Endian.little)
        : null;
  }
  return null;
}

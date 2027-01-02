import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:memoria/domain/models/filter_preset.dart';
import 'package:memoria/engine/reference_tone.dart';
import 'package:memoria/engine/reference_tone_prior.dart';

import '../support/tone_fixtures.dart';

void main() {
  CameraLook? read({int? film, int? color, int at = 0}) =>
      CameraLook.recordedIn(Uint8List.fromList(
          [...Uint8List(at), ...fujifilmNote(film: film, color: color)]));

  test('원본에 적힌 필름 시뮬레이션을 읽는다', () {
    expect(read(film: 0x000, color: 0), CameraLook.standard);
    expect(read(film: 0x400, color: 0x100), CameraLook.velvia);
    expect(read(film: 0x120), CameraLook.astia);
    expect(read(film: 0x501, color: 0x400), CameraLook.proNegHi);
    expect(read(film: 0x600, at: 5001), CameraLook.classicChrome);
  });

  test('흑백은 색 농도 칸에 적힌 것을 읽는다', () {
    expect(read(color: 0x500), CameraLook.acros);
    expect(read(color: 0x501), CameraLook.acrosRed);
    expect(read(film: 0, color: 0x303), CameraLook.monoGreen);
    expect(read(color: 0x310), CameraLook.sepia);
  });

  test('표에 없는 톤, 기록이 없는 사진, 잘린 파일은 모른다고 답한다', () {
    expect(read(film: 0x800, color: 0), isNull);
    expect(read(), isNull);
    expect(CameraLook.recordedIn(Uint8List(0)), isNull);
    expect(CameraLook.recordedIn(Uint8List(300000)), isNull);

    final note = fujifilmNote(film: 0x600, color: 0);
    for (var length = 0; length < note.length - 4; length++) {
      expect(
        () => CameraLook.recordedIn(Uint8List.sublistView(note, 0, length)),
        returnsNormally,
      );
    }
  });

  test('이름은 앱의 기본 필터와 같고, 표준을 뺀 톤마다 표가 있다', () {
    final presets = {for (final p in BuiltinPresets.all) p.name};
    // 흑백 필름 시뮬레이션의 Monochrome 계열은 ACROS와 거의 같아 필터로는 두지 않는다.
    expect(
      presets,
      containsAll([
        for (final look in CameraLook.values)
          if (!look.name.startsWith('mono')) look.label,
      ]),
    );
    expect(CameraLook.sepia.isMonochrome, isTrue);
    expect(CameraLook.proNegHi.isMonochrome, isFalse);
    final tables = CameraLook.values.length - 1;
    expect(kCameraLookShifts.length, tables * ReferenceToneSample.featureCount);
    expect(kCameraLookChanges.length % tables, 0);
  });
}

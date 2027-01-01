// 홈 화면의 움직이는 보기에 쓰는 사진을 앱의 실제 필터로 만든다.
//
//   flutter test tool/home_demo_test.dart
//
// 사진은 모두 직접 찍은 것이다. 결과는 assets/home에 저장한다.
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:memoria/domain/models/adjust_params.dart';
import 'package:memoria/domain/models/filter_preset.dart';
import 'package:memoria/engine/custom_lut_core.dart';
import 'package:memoria/engine/lut_engine.dart';
import 'package:memoria/engine/reference_tone.dart';

const _out = 'assets/home';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('홈 보기 사진 만들기', () async {
    img.Image open(String path) =>
        img.bakeOrientation(img.decodeImage(File(path).readAsBytesSync())!);

    /// [x], [y]에서 시작해 가로 [w]만큼, [ratio] 비율로 잘라 [width]로 줄인다.
    img.Image crop(img.Image photo, double x, double y, double w, double ratio,
        int width) {
      final cw = (photo.width * w).round();
      return img.copyResize(
        img.copyCrop(photo,
            x: (photo.width * x).round(),
            y: (photo.height * y).round(),
            width: cw,
            height: (cw / ratio).round()),
        width: width,
        interpolation: img.Interpolation.average,
      );
    }

    img.Image apply(img.Image photo, Uint8List? lut, [AdjustParams? params]) =>
        applyImagePipeline(
          image: photo.clone(),
          params: params ?? AdjustParams.zero,
          lutBytes: lut,
        );

    void save(String name, img.Image photo) => File('$_out/$name.jpg')
        .writeAsBytesSync(img.encodeJpg(photo, quality: 84));

    final tram = open('test/원본_2.jpg');
    final snow = open('test/원본_1.jpg');
    final park = open('assets/images/summer_sapporo.jpg');
    Directory(_out).createSync(recursive: true);

    Future<Uint8List?> filter(String id) => loadLutBytes(
        BuiltinPresets.all.firstWhere((preset) => preset.id == id).lutPath);

    // 톤을 가져올 예시 사진 네 장. 공원과 눈 사진을 저마다 다른 색으로 보정한 것이다.
    final parkView = crop(park, 0.05, 0, 0.9, 1.5, 900);
    final snowView = crop(snow, 0, 0, 1, 1, 900);
    final zero = AdjustParams.zero;
    final references = [
      apply(parkView, await filter('leica_chocolate'),
          zero.copyWith(temperature: 60, exposure: 0.1)),
      apply(snowView, null,
          zero.copyWith(temperature: -60, tint: -10, exposure: -0.35)),
      apply(
          parkView,
          await filter('fuji_nostalgic_neg'),
          zero.copyWith(
              temperature: 130, tint: -25, exposure: -0.1, saturation: 20)),
      apply(snowView, await filter('fuji_acros'), zero.copyWith(contrast: 30)),
    ];

    final wide = crop(tram, 0.0, 0.36, 1, 1.9, 900);
    save('tone_before', wide);
    for (final (index, reference) in references.indexed) {
      save('tone_ref_$index', crop(reference, 0.33, 0, 0.66, 1, 240));
      final look = ReferenceTone.estimate(
        [ReferenceToneSample.fromImage(reference)],
      ).look(const ToneMix().withLevel(2));
      final tone = constrainCustomLut(look.buildLut(),
              monochrome: look.monochrome >= 0.5)
          .bytes;
      save('tone_on_$index', apply(wide, tone));
    }

    // 여러 장에 같은 필터를 입히는 모습.
    final mono = await filter('fuji_acros');
    for (final (name, photo) in [
      ('batch_1', crop(snow, 0.05, 0.02, 0.9, 1, 210)),
      ('batch_2', crop(tram, 0.1, 0.36, 0.8, 1, 210)),
      ('batch_3', crop(park, 0.4, 0, 0.6, 1, 210)),
    ]) {
      save(name, photo);
      save('${name}_after', apply(photo, mono));
    }
  });
}

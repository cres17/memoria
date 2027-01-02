import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:memoria/domain/models/adjust_params.dart';
import 'package:memoria/domain/models/curve_data.dart';
import 'package:memoria/domain/models/filter_preset.dart';
import 'package:memoria/engine/gpu_image_view.dart';
import 'package:memoria/engine/lut_engine.dart';

/// 슬라이더를 끄는 동안 `adjust.frag`가 그리는 그림이 저장할 때의 그림과 같은지 본다.
/// 다르면 손을 떼는 순간 색이 튄다.
void main() {
  const curve = CurveData(channel: CurveChannel.rgb, points: [
    CurvePoint(0, 0.08),
    CurvePoint(0.35, 0.25),
    CurvePoint(1, 0.92),
  ]);
  final cases = <String, AdjustParams>{
    'none': AdjustParams.zero,
    'exposure': const AdjustParams(exposure: 0.6),
    'contrast': const AdjustParams(contrast: 50),
    'saturation': const AdjustParams(saturation: 50),
    'white balance': const AdjustParams(temperature: 50, tint: -40),
    'highlights and shadows': const AdjustParams(highlights: -60, shadows: 60),
    'ambiance': const AdjustParams(ambiance: 60),
    'vignette': const AdjustParams(vignette: 70),
    'vignette moved': const AdjustParams(
        vignette: 80, vignetteX: 0.2, vignetteY: 0.7, vignetteSize: 15),
    'black and white': const AdjustParams(bnwEnabled: true, bnwRed: 40),
    'details by tone': const AdjustParams(
        tonalShadows: 50, tonalMidtones: -30, tonalHighlights: 40),
    'colour bands': const AdjustParams(hsl: {
      HslBand.blue: HslBandParams(hue: 20, saturation: 50, luminance: 20),
      HslBand.red: HslBandParams(luminance: 50),
    }),
    'split toning': const AdjustParams(
        splitShadowHue: 210,
        splitShadowSat: 50,
        splitMidHue: 120,
        splitMidSat: 45,
        splitHighHue: 40,
        splitHighSat: 40),
    'curves':
        const AdjustParams(rgbCurve: curve, redCurve: curve, blueCurve: curve),
    'everything': const AdjustParams(
        exposure: 0.3,
        contrast: 30,
        saturation: -20,
        shadows: 40,
        vignette: 40,
        blueCurve: curve),
  };

  testWidgets('끄는 동안의 색이 저장한 색과 같다', (tester) async {
    final photo = img
        .copyResize(
            img.decodeJpg(File('assets/examples/city.jpg').readAsBytesSync())!,
            width: 360)
        .convert(numChannels: 4);
    tester.view
      ..physicalSize = Size(photo.width.toDouble(), photo.height.toDouble())
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final filter = File(BuiltinPresets.all
            .firstWhere((preset) => preset.lutPath.startsWith('assets/'))
            .lutPath)
        .readAsBytesSync();
    final source = (await tester.runAsync(() async {
      expect(await GpuImageView.load(), isTrue);
      final done = Completer<ui.Image>();
      ui.decodeImageFromPixels(photo.getBytes(order: img.ChannelOrder.rgba),
          photo.width, photo.height, ui.PixelFormat.rgba8888, done.complete);
      return done.future;
    }))!;

    for (final (lut, intensity) in [
      (null, 1.0),
      (filter, 1.0),
      (filter, 0.4),
    ]) {
      final atlas = await tester.runAsync(() => buildLutAtlas(lut));
      for (final MapEntry(key: name, value: params) in cases.entries) {
        final curves = await tester.runAsync(() => buildCurve1DTexture(params));
        final boundary = GlobalKey();
        await tester.pumpWidget(RepaintBoundary(
          key: boundary,
          child: GpuImageView(
            key: UniqueKey(),
            sourceImage: source,
            params: params,
            intensity: intensity,
            lutAtlas: atlas,
            curve1D: curves,
          ),
        ));

        final shown = (await tester.runAsync(() async {
          final picture = await (boundary.currentContext!.findRenderObject()!
                  as RenderRepaintBoundary)
              .toImage();
          final data = (await picture.toByteData())!.buffer.asUint8List();
          picture.dispose();
          return data;
        }))!;
        final saved = applyImagePipeline(
          image: photo,
          params: params,
          lutBytes: lut,
          intensity: intensity,
        ).getBytes(order: img.ChannelOrder.rgba);

        expect(_meanDifference(shown, saved), lessThan(1.0),
            reason: '$name, 필터 ${lut == null ? '없음' : intensity}');
        curves!.dispose();
      }
      atlas?.dispose();
    }
    source.dispose();
  });
}

double _meanDifference(Uint8List a, Uint8List b) {
  var sum = 0;
  for (var i = 0; i < a.length; i++) {
    if (i % 4 != 3) sum += (a[i] - b[i]).abs();
  }
  return sum / (a.length * 3 / 4);
}

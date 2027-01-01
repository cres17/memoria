import 'dart:typed_data';

import 'package:flutter/foundation.dart' show compute;
import 'package:flutter/services.dart' show rootBundle;
import 'package:image/image.dart' as img;

import '../../core/utils/photo_pixels.dart';
import '../../domain/models/editor_look.dart';
import '../../domain/models/filter_preset.dart';
import '../../engine/lut_engine.dart';
import '../create_filter/create_filter_services.dart' show kTonePreviewAsset;
import '../editor/editor_filter_thumbnails.dart';

const _size = 320;

/// 가운데를 정사각형으로 자른 작은 사진.
Future<Uint8List> lookSample(Uint8List photo) async {
  final pixels = await PhotoPixels.decode(photo, longestSide: _size * 2);
  return compute(
    _crop,
    (pixels.rgba, pixels.width, pixels.height),
  );
}

Uint8List _crop((Uint8List, int, int) photo) {
  final (rgba, width, height) = photo;
  return filterThumbnailSample(
    img.Image.fromBytes(
      width: width,
      height: height,
      bytes: rgba.buffer,
      bytesOffset: rgba.offsetInBytes,
      numChannels: 4,
    ),
    size: _size,
  );
}

/// 앱에 든 예시 사진의 [lookSample].
Future<Uint8List> exampleLookSample() async =>
    lookSample(Uint8List.sublistView(await rootBundle.load(kTonePreviewAsset)));

/// [lookSample]에 색 보정과 필터를 입힌 JPEG. 그림 효과와 인물 보정은 작은 칸에서
/// 알아보기 어려워 넣지 않는다.
Future<Uint8List> renderLook(
  Uint8List sample,
  EditorLook look,
  FilterPreset? filter,
) async =>
    compute(
      renderFilterThumbnail,
      EditorFilterThumbnailRequest(
        rgba: sample,
        size: _size,
        params: look.params,
        lutBytes: filter == null ? null : await loadLutBytes(filter.lutPath),
        intensity: look.intensity,
      ),
    );

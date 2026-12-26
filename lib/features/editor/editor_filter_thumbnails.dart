import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as img;
import 'package:memoria/domain/models/adjust_params.dart';
import 'package:memoria/engine/lut_engine.dart';

/// 필터 목록에 지금 편집하는 사진으로 만든 미리보기를 보여 주기 위한 작은 조각.
class EditorFilterThumbnailRequest {
  final Uint8List rgba;
  final int size;
  final AdjustParams params;
  final Uint8List? lutBytes;
  final double intensity;

  const EditorFilterThumbnailRequest({
    required this.rgba,
    required this.size,
    required this.params,
    required this.lutBytes,
    required this.intensity,
  });
}

const filterThumbnailSize = 120;

/// 사진 가운데를 정사각형으로 잘라 줄인 RGBA 픽셀.
Uint8List filterThumbnailSample(
  img.Image photo, {
  int size = filterThumbnailSize,
}) {
  final side = math.min(photo.width, photo.height);
  final cropped = img.copyCrop(
    photo,
    x: (photo.width - side) ~/ 2,
    y: (photo.height - side) ~/ 2,
    width: side,
    height: side,
  );
  return img
      .copyResize(
        cropped,
        width: size,
        height: size,
        interpolation: img.Interpolation.average,
      )
      .convert(format: img.Format.uint8, numChannels: 4)
      .getBytes(order: img.ChannelOrder.rgba);
}

/// 사진 전체 렌더링과 같은 색 처리로 미리보기 한 장을 만든다. 별도 작업에서 돈다.
Uint8List renderFilterThumbnail(EditorFilterThumbnailRequest request) {
  final image = img.Image.fromBytes(
    width: request.size,
    height: request.size,
    bytes: Uint8List.fromList(request.rgba).buffer,
    numChannels: 4,
    order: img.ChannelOrder.rgba,
  );
  return img.encodeJpg(
    applyImagePipeline(
      image: image,
      params: request.params,
      lutBytes: request.lutBytes,
      intensity: request.intensity,
    ),
    quality: 88,
  );
}

import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as img;
import 'package:memoria/engine/inpainting.dart';
import 'package:memoria/features/editor/editor_geometry.dart';
import 'package:memoria/features/editor/editor_render_recipe.dart';

/// Shared spatial stage for preview and full-resolution export.
///
/// The order is heal, canvas expansion, flip, rotation, perspective, crop.
/// Crop comes last so the crop frame is always drawn on the picture the user
/// sees, also after turning or straightening it. Interactive editor tools may
/// opt out of a stage only while Flutter renders that stage live.
class EditorSpatialRenderer {
  /// Computes the exact output dimensions of the spatial stage without
  /// allocating pixels. Text overlays use this geometry before export so their
  /// target canvas matches the renderer after resize/crop/rotation.
  static EditorTargetGeometry outputGeometry(
    int sourceWidth,
    int sourceHeight,
    EditorRenderRecipe recipe, {
    int? maxDimension,
  }) {
    var width = sourceWidth;
    var height = sourceHeight;
    if (maxDimension != null &&
        (width > maxDimension || height > maxDimension)) {
      final scale = maxDimension / math.max(width, height);
      width = (width * scale).round();
      height = (height * scale).round();
    }
    final crop = recipe.crop;
    width +=
        (width * crop.expandLeft).round() + (width * crop.expandRight).round();
    height += (height * crop.expandTop).round() +
        (height * crop.expandBottom).round();
    if (EditorGeometry.quarterTurns(crop.rotation).isOdd) {
      final temporary = width;
      width = height;
      height = temporary;
    }
    final straightened = _straightenedSize(
      width,
      height,
      EditorGeometry.straighten(crop.rotation),
    );
    width = straightened.width;
    height = straightened.height;
    final bounds = _cropBounds(width, height, recipe);
    if (bounds != null) {
      width = bounds.width;
      height = bounds.height;
    }
    return EditorTargetGeometry(width: width, height: height);
  }

  static img.Image apply(
    img.Image source,
    EditorRenderRecipe recipe, {
    bool skipCrop = false,
    bool skipTransforms = false,
    bool skipExpand = false,
    bool skipHeal = false,
  }) {
    final crop = recipe.crop;
    // 지우개는 원본 좌표 기준이라 자르기·회전보다 먼저 적용한다.
    var image = skipHeal || recipe.healStrokes.isEmpty
        ? source
        : applyHealSpots(source, recipe.healStrokes);
    if (!skipExpand &&
        (crop.expandTop > 0 ||
            crop.expandBottom > 0 ||
            crop.expandLeft > 0 ||
            crop.expandRight > 0)) {
      image = _applyExpand(
        image,
        crop.expandTop,
        crop.expandBottom,
        crop.expandLeft,
        crop.expandRight,
        crop.expandMode,
      );
    }
    if (!skipTransforms) {
      if (crop.flipH || crop.flipV) {
        final direction = crop.flipH && crop.flipV
            ? img.FlipDirection.both
            : crop.flipH
                ? img.FlipDirection.horizontal
                : img.FlipDirection.vertical;
        image = img.copyFlip(image, direction: direction);
      }
      final turns = EditorGeometry.quarterTurns(crop.rotation);
      if (turns != 0) image = img.copyRotate(image, angle: turns * 90);
      image = _applyStraighten(
        image,
        EditorGeometry.straighten(crop.rotation),
      );
      if (crop.perspH != 0 || crop.perspV != 0) {
        image = _applyPerspective(image, crop.perspH, crop.perspV);
      }
    }
    return skipCrop ? image : _applyCrop(image, recipe);
  }

  static EditorTargetGeometry _straightenedSize(
    int width,
    int height,
    double degrees,
  ) {
    final scale = EditorGeometry.straightenScale(
      width.toDouble(),
      height.toDouble(),
      degrees,
    );
    return EditorTargetGeometry(
      width: math.max(1, (width * scale).floor()),
      height: math.max(1, (height * scale).floor()),
    );
  }

  /// 기울기를 바로잡고, 생긴 빈 모서리가 보이지 않게 안쪽만 남긴다.
  static img.Image _applyStraighten(img.Image source, double degrees) {
    if (degrees == 0) return source;
    final size = _straightenedSize(source.width, source.height, degrees);
    return _resample(
      source,
      size.width,
      size.height,
      _InverseMap.straighten(degrees),
    );
  }

  static img.Image _applyCrop(img.Image image, EditorRenderRecipe recipe) {
    final bounds = _cropBounds(image.width, image.height, recipe);
    if (bounds == null) return image;
    return img.copyCrop(
      image,
      x: bounds.x,
      y: bounds.y,
      width: bounds.width,
      height: bounds.height,
    );
  }

  static _CropBounds? _cropBounds(
    int imageWidth,
    int imageHeight,
    EditorRenderRecipe recipe,
  ) {
    final crop = recipe.crop;
    if (crop.cropLeft > 0.0 ||
        crop.cropTop > 0.0 ||
        crop.cropRight < 1.0 ||
        crop.cropBottom < 1.0) {
      final x = (imageWidth * crop.cropLeft).round().clamp(0, imageWidth - 1);
      final y = (imageHeight * crop.cropTop).round().clamp(0, imageHeight - 1);
      final width = (imageWidth * (crop.cropRight - crop.cropLeft))
          .round()
          .clamp(1, imageWidth - x);
      final height = (imageHeight * (crop.cropBottom - crop.cropTop))
          .round()
          .clamp(1, imageHeight - y);
      return _CropBounds(x, y, width, height);
    }

    final ratio = recipe.cropAspectRatio;
    if (ratio == null) return null;
    final width = imageWidth.toDouble();
    final height = imageHeight.toDouble();
    final int cropWidth;
    final int cropHeight;
    if (width / height > ratio) {
      cropHeight = height.round();
      cropWidth = (height * ratio).round();
    } else {
      cropWidth = width.round();
      cropHeight = (width / ratio).round();
    }
    final x = (width * crop.centerX - cropWidth / 2)
        .round()
        .clamp(0, width.round() - cropWidth);
    final y = (height * crop.centerY - cropHeight / 2)
        .round()
        .clamp(0, height.round() - cropHeight);
    return _CropBounds(x, y, cropWidth, cropHeight);
  }

  static img.Image _applyPerspective(
    img.Image source,
    double horizontalDegrees,
    double verticalDegrees,
  ) {
    return _resample(
      source,
      source.width,
      source.height,
      _InverseMap.perspective(
        source.width,
        source.height,
        horizontalDegrees,
        verticalDegrees,
      ),
    );
  }

  /// 결과의 각 자리를 [map]으로 원본 자리에 옮겨 이웃 네 픽셀을 섞는다.
  static img.Image _resample(
    img.Image source,
    int width,
    int height,
    _InverseMap map,
  ) {
    final destination =
        img.Image.fromResized(source, width: width, height: height);
    final sourceCenterX = (source.width - 1) / 2;
    final sourceCenterY = (source.height - 1) / 2;
    final centerX = (width - 1) / 2;
    final centerY = (height - 1) / 2;
    final maxX = source.width - 1.0;
    final maxY = source.height - 1.0;

    if (source.format != img.Format.uint8 || source.hasPalette) {
      for (var y = 0; y < height; y++) {
        for (var x = 0; x < width; x++) {
          final dx = x - centerX;
          final dy = y - centerY;
          destination.setPixel(
            x,
            y,
            source.getPixelInterpolate(
              (map.xx * dx + map.xy * dy + sourceCenterX).clamp(0.0, maxX),
              (map.yx * dx + map.yy * dy + sourceCenterY).clamp(0.0, maxY),
              interpolation: img.Interpolation.linear,
            ),
          );
        }
      }
      return destination;
    }

    // 큰 사진에서도 빠르도록 바이트를 직접 읽고 쓴다.
    final channels = source.numChannels;
    final input = source.toUint8List();
    final output = destination.toUint8List();
    final sourceStride = source.width * channels;
    var target = 0;
    for (var y = 0; y < height; y++) {
      final dy = y - centerY;
      var sourceX = map.xx * -centerX + map.xy * dy + sourceCenterX;
      var sourceY = map.yx * -centerX + map.yy * dy + sourceCenterY;
      for (var x = 0; x < width; x++) {
        final sx = sourceX < 0 ? 0.0 : (sourceX > maxX ? maxX : sourceX);
        final sy = sourceY < 0 ? 0.0 : (sourceY > maxY ? maxY : sourceY);
        final x0 = sx.toInt();
        final y0 = sy.toInt();
        final fx = sx - x0;
        final fy = sy - y0;
        final top = y0 * sourceStride + x0 * channels;
        final right = x0 < maxX ? channels : 0;
        final below = y0 < maxY ? sourceStride : 0;
        for (var c = 0; c < channels; c++) {
          final upper = input[top + c] * (1 - fx) + input[top + right + c] * fx;
          final lower = input[top + below + c] * (1 - fx) +
              input[top + below + right + c] * fx;
          output[target++] = (upper * (1 - fy) + lower * fy + 0.5).toInt();
        }
        sourceX += map.xx;
        sourceY += map.yx;
      }
    }
    return destination;
  }

  static img.Image _applyExpand(
    img.Image image,
    double expandTop,
    double expandBottom,
    double expandLeft,
    double expandRight,
    String expandMode,
  ) {
    final addLeft = (image.width * expandLeft).round();
    final addRight = (image.width * expandRight).round();
    final addTop = (image.height * expandTop).round();
    final addBottom = (image.height * expandBottom).round();
    if (addLeft == 0 && addRight == 0 && addTop == 0 && addBottom == 0) {
      return image;
    }

    final newWidth = image.width + addLeft + addRight;
    final newHeight = image.height + addTop + addBottom;
    final destination = img.Image(width: newWidth, height: newHeight);
    if (expandMode == 'black') {
      destination.clear(img.ColorRgba8(0, 0, 0, 255));
    } else if (expandMode == 'white') {
      destination.clear(img.ColorRgba8(255, 255, 255, 255));
    }

    for (var y = 0; y < newHeight; y++) {
      for (var x = 0; x < newWidth; x++) {
        if (x >= addLeft &&
            x < addLeft + image.width &&
            y >= addTop &&
            y < addTop + image.height) {
          destination.setPixel(x, y, image.getPixel(x - addLeft, y - addTop));
        } else if (expandMode == 'smart') {
          destination.setPixel(
            x,
            y,
            image.getPixel(
              _mirroredCoordinate(x - addLeft, image.width),
              _mirroredCoordinate(y - addTop, image.height),
            ),
          );
        }
      }
    }
    return destination;
  }

  static int _mirroredCoordinate(int coordinate, int length) {
    if (length <= 1) return 0;
    final period = length * 2;
    var value = coordinate % period;
    if (value < 0) value += period;
    if (value >= length) value = period - 1 - value;
    return value.clamp(0, length - 1);
  }

  /// Applies the spatial recipe to a segmentation mask in source coordinates.
  ///
  /// A mask is deliberately expanded with zero-valued pixels even when the
  /// image uses the smart expansion mode: generated canvas has no inferred
  /// subject and must not receive portrait-only corrections.
  static EditorSpatialMask applyMask(
    EditorSpatialMask source,
    EditorRenderRecipe recipe, {
    bool skipCrop = false,
    bool skipTransforms = false,
  }) {
    var mask = source;
    final crop = recipe.crop;
    if (crop.expandTop > 0 ||
        crop.expandBottom > 0 ||
        crop.expandLeft > 0 ||
        crop.expandRight > 0) {
      mask = mask.expand(
        crop.expandTop,
        crop.expandBottom,
        crop.expandLeft,
        crop.expandRight,
      );
    }
    if (!skipTransforms) {
      if (crop.flipH) mask = mask.flipHorizontal();
      if (crop.flipV) mask = mask.flipVertical();
      if (crop.rotation != 0) mask = mask.rotate(crop.rotation);
      if (crop.perspH != 0 || crop.perspV != 0) {
        mask = mask.perspective(crop.perspH, crop.perspV);
      }
    }
    if (skipCrop) return mask;
    final bounds = _cropBounds(mask.width, mask.height, recipe);
    return bounds == null ? mask : mask._crop(bounds);
  }
}

/// 결과 사진의 중심에서 잰 거리를 원본의 거리로 되돌리는 2×2 행렬.
class _InverseMap {
  final double xx;
  final double xy;
  final double yx;
  final double yy;

  const _InverseMap(this.xx, this.xy, this.yx, this.yy);

  factory _InverseMap.straighten(double degrees) {
    final radians = degrees * math.pi / 180;
    final cosine = math.cos(radians);
    final sine = math.sin(radians);
    return _InverseMap(cosine, sine, -sine, cosine);
  }

  factory _InverseMap.perspective(
    int width,
    int height,
    double horizontalDegrees,
    double verticalDegrees,
  ) {
    final a = math.tan(horizontalDegrees * math.pi / 180);
    final b = math.tan(verticalDegrees * math.pi / 180);
    final scale = 1 /
        (EditorGeometry.perspectiveDenominator(
              horizontalDegrees,
              verticalDegrees,
            ) *
            EditorGeometry.perspectiveFill(
              width.toDouble(),
              height.toDouble(),
              horizontalDegrees,
              verticalDegrees,
            ));
    return _InverseMap(scale, -b * scale, -a * scale, scale);
  }
}

class EditorTargetGeometry {
  final int width;
  final int height;

  const EditorTargetGeometry({required this.width, required this.height});

  bool get isValid => width > 0 && height > 0;
}

class _CropBounds {
  final int x;
  final int y;
  final int width;
  final int height;

  const _CropBounds(this.x, this.y, this.width, this.height);
}

/// Float32 scalar raster used for coordinate-safe segmentation masks.
class EditorSpatialMask {
  final Float32List data;
  final int width;
  final int height;

  const EditorSpatialMask(this.data, this.width, this.height);

  bool get isValid => width > 0 && height > 0 && data.length == width * height;

  EditorSpatialMask resize(int targetWidth, int targetHeight) {
    if (!isValid || targetWidth <= 0 || targetHeight <= 0) return this;
    if (targetWidth == width && targetHeight == height) return this;
    final output = Float32List(targetWidth * targetHeight);
    for (var y = 0; y < targetHeight; y++) {
      final sourceY =
          targetHeight == 1 ? 0.0 : y * (height - 1) / (targetHeight - 1);
      for (var x = 0; x < targetWidth; x++) {
        final sourceX =
            targetWidth == 1 ? 0.0 : x * (width - 1) / (targetWidth - 1);
        output[y * targetWidth + x] = _sampleLinear(sourceX, sourceY);
      }
    }
    return EditorSpatialMask(output, targetWidth, targetHeight);
  }

  EditorSpatialMask expand(
    double top,
    double bottom,
    double left,
    double right,
  ) {
    if (!isValid) return this;
    final addLeft = (width * left).round();
    final addRight = (width * right).round();
    final addTop = (height * top).round();
    final addBottom = (height * bottom).round();
    if (addLeft == 0 && addRight == 0 && addTop == 0 && addBottom == 0) {
      return this;
    }
    final targetWidth = width + addLeft + addRight;
    final targetHeight = height + addTop + addBottom;
    final output = Float32List(targetWidth * targetHeight);
    for (var y = 0; y < height; y++) {
      final sourceOffset = y * width;
      final targetOffset = (y + addTop) * targetWidth + addLeft;
      output.setRange(targetOffset, targetOffset + width, data, sourceOffset);
    }
    return EditorSpatialMask(output, targetWidth, targetHeight);
  }

  EditorSpatialMask _crop(_CropBounds bounds) {
    if (!isValid) return this;
    final output = Float32List(bounds.width * bounds.height);
    for (var y = 0; y < bounds.height; y++) {
      final sourceOffset = (bounds.y + y) * width + bounds.x;
      final targetOffset = y * bounds.width;
      output.setRange(
        targetOffset,
        targetOffset + bounds.width,
        data,
        sourceOffset,
      );
    }
    return EditorSpatialMask(output, bounds.width, bounds.height);
  }

  EditorSpatialMask flipHorizontal() {
    if (!isValid) return this;
    final output = Float32List(data.length);
    for (var y = 0; y < height; y++) {
      for (var x = 0; x < width; x++) {
        output[y * width + x] = data[y * width + (width - 1 - x)];
      }
    }
    return EditorSpatialMask(output, width, height);
  }

  EditorSpatialMask flipVertical() {
    if (!isValid) return this;
    final output = Float32List(data.length);
    for (var y = 0; y < height; y++) {
      final targetOffset = y * width;
      final sourceOffset = (height - 1 - y) * width;
      output.setRange(targetOffset, targetOffset + width, data, sourceOffset);
    }
    return EditorSpatialMask(output, width, height);
  }

  EditorSpatialMask rotate(double angle) {
    if (!isValid) return this;
    final turned = switch (EditorGeometry.quarterTurns(angle)) {
      1 => _rotate90(),
      2 => _rotate180(),
      3 => _rotate270(),
      _ => this,
    };
    final degrees = EditorGeometry.straighten(angle);
    if (degrees == 0) return turned;
    final size = EditorSpatialRenderer._straightenedSize(
      turned.width,
      turned.height,
      degrees,
    );
    return turned._resample(
      size.width,
      size.height,
      _InverseMap.straighten(degrees),
    );
  }

  EditorSpatialMask _resample(int width, int height, _InverseMap map) {
    final output = Float32List(width * height);
    final centerX = (width - 1) / 2;
    final centerY = (height - 1) / 2;
    for (var y = 0; y < height; y++) {
      for (var x = 0; x < width; x++) {
        final dx = x - centerX;
        final dy = y - centerY;
        output[y * width + x] = _sampleLinear(
          (map.xx * dx + map.xy * dy + (this.width - 1) / 2)
              .clamp(0.0, this.width - 1.0),
          (map.yx * dx + map.yy * dy + (this.height - 1) / 2)
              .clamp(0.0, this.height - 1.0),
        );
      }
    }
    return EditorSpatialMask(output, width, height);
  }

  EditorSpatialMask _rotate90() {
    final output = Float32List(data.length);
    for (var y = 0; y < width; y++) {
      for (var x = 0; x < height; x++) {
        output[y * height + x] = data[(height - 1 - x) * width + y];
      }
    }
    return EditorSpatialMask(output, height, width);
  }

  EditorSpatialMask _rotate180() {
    final output = Float32List(data.length);
    for (var y = 0; y < height; y++) {
      for (var x = 0; x < width; x++) {
        output[y * width + x] = data[(height - 1 - y) * width + width - 1 - x];
      }
    }
    return EditorSpatialMask(output, width, height);
  }

  EditorSpatialMask _rotate270() {
    final output = Float32List(data.length);
    for (var y = 0; y < width; y++) {
      for (var x = 0; x < height; x++) {
        output[y * height + x] = data[x * width + width - 1 - y];
      }
    }
    return EditorSpatialMask(output, height, width);
  }

  EditorSpatialMask perspective(
    double horizontalDegrees,
    double verticalDegrees,
  ) {
    if (!isValid) return this;
    return _resample(
      width,
      height,
      _InverseMap.perspective(
        width,
        height,
        horizontalDegrees,
        verticalDegrees,
      ),
    );
  }

  double _sampleLinear(double x, double y) {
    final x0 = x.toInt();
    final y0 = y.toInt();
    final x1 = (x0 + 1).clamp(0, width - 1);
    final y1 = (y0 + 1).clamp(0, height - 1);
    final dx = x - x0;
    final dy = y - y0;
    final top = data[y0 * width + x0] * (1 - dx) + data[y0 * width + x1] * dx;
    final bottom =
        data[y1 * width + x0] * (1 - dx) + data[y1 * width + x1] * dx;
    return top * (1 - dy) + bottom * dy;
  }
}

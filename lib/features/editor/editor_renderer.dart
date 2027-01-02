import '../../engine/gpu_ops.dart';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as img;
import 'package:memoria/engine/artistic_effects.dart';
import 'package:memoria/engine/blend_modes.dart' as bm;
import 'package:memoria/engine/blur_engine.dart';
import 'package:memoria/engine/face_retouch.dart';
import 'package:memoria/engine/dehaze.dart';
import 'package:memoria/engine/photo_frame.dart';
import 'package:memoria/engine/local_adjust.dart';
import 'package:memoria/engine/lut_engine.dart';
import 'package:memoria/engine/photo_decode.dart';
import 'package:memoria/engine/reference_blur.dart';
import 'package:memoria/engine/sky_mask.dart';
import 'package:memoria/features/editor/editor_render_recipe.dart';
import 'package:memoria/features/editor/editor_spatial_renderer.dart';

class EditorRenderResources {
  /// 얼굴마다의 468개 점. 자르고 돌린 뒤의 사진에서 찾은 것이라 좌표를 옮기지 않는다.
  final List<Float32List> faces;

  /// 하늘 분할 모델이 만든 마스크(정규화 좌표). 없으면 색 기반 [detectSky]를 쓴다.
  final Float32List? skyMask;
  final int skyMaskWidth;
  final int skyMaskHeight;
  final Uint8List? blendImageBytes;
  final String? overlayTextOverride;
  final Uint8List? textOverlayBytes;

  /// 자르고 돌리는 동안에는 테를 두르지 않는다. 사진과 함께 돌아가 보이기 때문이다.
  final bool hideFrame;

  const EditorRenderResources({
    this.faces = const [],
    this.skyMask,
    this.skyMaskWidth = 0,
    this.skyMaskHeight = 0,
    this.blendImageBytes,
    this.overlayTextOverride,
    this.textOverlayBytes,
    this.hideFrame = false,
  });

  EditorRenderResources copyWith({
    Float32List? skyMask,
    int? skyMaskWidth,
    int? skyMaskHeight,
    bool? hideFrame,
  }) {
    return EditorRenderResources(
      faces: faces,
      skyMask: skyMask ?? this.skyMask,
      skyMaskWidth: skyMaskWidth ?? this.skyMaskWidth,
      skyMaskHeight: skyMaskHeight ?? this.skyMaskHeight,
      blendImageBytes: blendImageBytes,
      overlayTextOverride: overlayTextOverride,
      textOverlayBytes: textOverlayBytes,
      hideFrame: hideFrame ?? this.hideFrame,
    );
  }
}

/// Isolate-safe preview render input shared by the editor UI and tests.
///
/// Spatial transforms have already been committed to [imageBytes] by the
/// interactive preview stage. The worker therefore applies only the visual
/// recipe, matching the image shown by [EditorPage] without duplicating crop
/// or rotation.
class EditorPreviewRenderRequest {
  final bool gpuOpsEnabled;
  final int width;
  final int height;
  final Uint8List imageBytes;
  final EditorRenderRecipe recipe;
  final EditorRenderResources resources;

  const EditorPreviewRenderRequest({
    this.gpuOpsEnabled = false,
    required this.width,
    required this.height,
    required this.imageBytes,
    required this.recipe,
    required this.resources,
  });
}

class _GpuRecipeFallback implements Exception {}

/// Canonical production renderer shared by preview and export.
class EditorRenderer {
  /// Preview isolate entrypoint used by the production editor page.
  static Future<Uint8List> renderPreviewBytes(
    EditorPreviewRenderRequest request, {
    GpuOps? gpu,
  }) async {
    var image = img.Image.fromBytes(
      width: request.width,
      height: request.height,
      bytes: request.imageBytes.buffer,
      bytesOffset: request.imageBytes.offsetInBytes,
      numChannels: 4,
      order: img.ChannelOrder.rgba,
    );
    image = await applyVisual(image, request.recipe, request.resources,
        gpu: gpu ?? GpuOps(enabled: request.gpuOpsEnabled));
    return Uint8List.fromList(img.encodePng(image));
  }

  static img.Image preparePreviewSource(
    img.Image source,
    EditorRenderRecipe recipe, {
    int maxLongEdge = kBlurReferenceEdge,
    bool skipCrop = false,
    bool skipTransforms = false,
    bool skipExpand = false,
    bool skipHeal = false,
  }) {
    final spatial = EditorSpatialRenderer.apply(
      source,
      recipe,
      skipCrop: skipCrop,
      skipTransforms: skipTransforms,
      skipExpand: skipExpand,
      skipHeal: skipHeal,
    );
    final longest = math.max(spatial.width, spatial.height);
    if (longest <= maxLongEdge) return spatial;
    final scale = maxLongEdge / longest;
    return img.copyResize(
      spatial,
      width: (spatial.width * scale).round(),
      height: (spatial.height * scale).round(),
      interpolation: img.Interpolation.cubic,
    );
  }

  static img.Image prepareExportSource(
    img.Image source,
    EditorRenderRecipe recipe, {
    int? maxDimension,
  }) {
    final prepared = _resizeExportInput(source, maxDimension: maxDimension);
    return EditorSpatialRenderer.apply(prepared, recipe);
  }

  static img.Image _resizeExportInput(
    img.Image source, {
    int? maxDimension,
  }) {
    var prepared = source;
    if (maxDimension != null &&
        (source.width > maxDimension || source.height > maxDimension)) {
      final scale = maxDimension / math.max(source.width, source.height);
      prepared = img.copyResize(
        source,
        width: (source.width * scale).round(),
        height: (source.height * scale).round(),
        interpolation: img.Interpolation.linear,
      );
    }
    return prepared;
  }

  static Future<img.Image> renderPreview({
    required img.Image source,
    required EditorRenderRecipe recipe,
    EditorRenderResources resources = const EditorRenderResources(),
    int maxLongEdge = kBlurReferenceEdge,
    GpuOps gpu = const GpuOps(),
  }) async {
    final prepared = preparePreviewSource(
      source,
      recipe,
      maxLongEdge: maxLongEdge,
    );
    return applyVisual(
      prepared,
      recipe,
      _alignSkyMask(
        resources,
        recipe,
        sourceWidth: source.width,
        sourceHeight: source.height,
      ),
      gpu: gpu,
    );
  }

  static Future<img.Image> renderExport({
    required img.Image source,
    required EditorRenderRecipe recipe,
    EditorRenderResources resources = const EditorRenderResources(),
    int? maxDimension,
    void Function(double progress)? onProgress,
    GpuOps gpu = const GpuOps(),
  }) async {
    final sourceForSpatial = _resizeExportInput(
      source,
      maxDimension: maxDimension,
    );
    final prepared = prepareExportSource(
      source,
      recipe,
      maxDimension: maxDimension,
    );
    onProgress?.call(0.15);
    return applyVisual(
      prepared,
      recipe,
      _alignSkyMask(
        resources,
        recipe,
        sourceWidth: sourceForSpatial.width,
        sourceHeight: sourceForSpatial.height,
      ),
      onProgress: onProgress,
      gpu: gpu,
    );
  }

  static EditorRenderResources _alignSkyMask(
    EditorRenderResources resources,
    EditorRenderRecipe recipe, {
    required int sourceWidth,
    required int sourceHeight,
  }) {
    final sky = resources.skyMask;
    final skySource = EditorSpatialMask(
      sky ?? Float32List(0),
      resources.skyMaskWidth,
      resources.skyMaskHeight,
    );
    if (sky == null || !skySource.isValid) return resources;
    // 하늘 마스크는 부드러운 큰 영역이라 긴 변 640 안에서 맞추면 충분하다(12MP 크기로 키우지 않는다).
    final scale = math.min(1.0, 640 / math.max(sourceWidth, sourceHeight));
    final w = math.max(1, (sourceWidth * scale).round());
    final h = math.max(1, (sourceHeight * scale).round());
    final aligned =
        EditorSpatialRenderer.applyMask(skySource.resize(w, h), recipe);
    return resources.copyWith(
      skyMask: aligned.data,
      skyMaskWidth: aligned.width,
      skyMaskHeight: aligned.height,
    );
  }

  static Future<img.Image> applyVisual(
    img.Image image,
    EditorRenderRecipe recipe,
    EditorRenderResources resources, {
    void Function(double progress)? onProgress,
    GpuOps gpu = const GpuOps(),
  }) async {
    final scoped = GpuOps(
        enabled: gpu.enabled,
        operationTimeout: gpu.operationTimeout,
        onTiming: gpu.onTiming,
        onFallback: () {
          gpu.onFallback?.call();
          throw _GpuRecipeFallback();
        });
    try {
      return await _applyVisual(image, recipe, resources,
          onProgress: onProgress, gpu: scoped);
    } on _GpuRecipeFallback {
      // Stop the partial attempt immediately; do not calculate its remaining
      // CPU stages and then calculate the complete CPU recipe a second time.
      return _applyVisual(image, recipe, resources, onProgress: onProgress);
    }
  }

  static Future<img.Image> _applyVisual(
    img.Image image,
    EditorRenderRecipe recipe,
    EditorRenderResources resources, {
    void Function(double progress)? onProgress,
    GpuOps gpu = const GpuOps(),
  }) async {
    // 얼굴은 색을 바꾸기 전에 다듬는다. 피부색을 알아보기 쉽고, 나중에 얹는 필름 입자도 남는다.
    var out = await applyImagePipelineAsync(
      gpu: gpu,
      image: applyDehaze(
        retouchFaces(image, resources.faces, recipe.portrait.retouch),
        recipe.adjustParams.dehaze,
      ),
      params: recipe.adjustParams,
      lutBytes: recipe.lutBytes,
      intensity: recipe.intensity,
    );
    onProgress?.call(0.40);

    if (recipe.effect != ArtisticEffect.none) {
      out = await applyArtisticEffect(
        out,
        recipe.effect,
        gpu: gpu,
        strength: recipe.effectStrength,
      );
    }
    onProgress?.call(0.55);

    if (recipe.selectiveActive || recipe.selectiveExtras.isNotEmpty) {
      out = applySelectiveAdjust(out, [
        if (recipe.selectiveActive)
          LocalSelectivePoint(
            x: recipe.selectiveX,
            y: recipe.selectiveY,
            brightness: recipe.selectiveBrightness,
            contrast: recipe.selectiveContrast,
            saturation: recipe.selectiveSaturation,
            radius: recipe.selectiveRadius,
          ),
        ...recipe.selectiveExtras,
      ]);
    }
    if (!recipe.sky.isNeutral || recipe.skyShowMask) {
      final modelSky = resources.skyMask;
      final skyMask = modelSky != null &&
              resources.skyMaskWidth > 0 &&
              resources.skyMaskHeight > 0 &&
              modelSky.length ==
                  resources.skyMaskWidth * resources.skyMaskHeight
          ? SkyMask(modelSky, resources.skyMaskWidth, resources.skyMaskHeight)
          : null;
      out = applySkyAdjust(
        out,
        recipe.sky,
        showMask: recipe.skyShowMask,
        mask: skyMask,
      );
    }
    if (recipe.dodgeBurnActive) {
      final strokes = recipe.brushStrokes.isNotEmpty
          ? recipe.brushStrokes
          : [
              if (recipe.dodgeStrength > 0)
                DodgeBurnStroke(
                  x: 0.5,
                  y: recipe.dodgeY,
                  radius: recipe.dodgeRadius,
                  strength: recipe.dodgeStrength,
                  isDodge: true,
                ),
              if (recipe.burnStrength > 0)
                DodgeBurnStroke(
                  x: 0.5,
                  y: recipe.burnY,
                  radius: recipe.burnRadius,
                  strength: recipe.burnStrength,
                  isDodge: false,
                ),
            ];
      out = applyDodgeBurn(out, strokes);
    }
    if (recipe.tiltActive) {
      out = await applyLinearTiltShiftAsync(
        gpu: gpu,
        image: out,
        focusCenter: recipe.tiltFocusCenter,
        focusBandWidth: recipe.tiltBandWidth,
        maxBlur: recipe.tiltMaxBlur,
      );
    }
    if (recipe.lensActive) {
      out = await applyLensBlurAsync(
        gpu: gpu,
        image: out,
        depthMap: _radialDepthMap(out.width, out.height),
        focusDepth: recipe.lensFocusDepth,
        maxBlurRadius: recipe.lensMaxRadius,
      );
    }
    onProgress?.call(0.70);

    return _applyCreative(out, recipe, resources);
  }

  static Future<img.Image> _applyCreative(
    img.Image image,
    EditorRenderRecipe recipe,
    EditorRenderResources resources,
  ) async {
    var out = image;
    final creative = recipe.creative;
    if (creative.blendOpacity > 0) {
      final blend = resources.blendImageBytes == null
          ? null
          : decodePhoto(resources.blendImageBytes!);
      if (blend != null) {
        out = bm.blendImages(
          dst: out,
          src: blend,
          mode: creative.blendMode,
          opacity: creative.blendOpacity.clamp(0.0, 1.0),
        );
      }
    }

    if (PhotoFrame.at(creative.frameIndex) case final frame?
        when !resources.hideFrame) {
      out = applyPhotoFrame(out, frame);
    }

    if (resources.textOverlayBytes != null) {
      final textImage = img.decodeImage(resources.textOverlayBytes!);
      if (textImage != null) {
        return img.compositeImage(
          out,
          textImage,
          blend: img.BlendMode.alpha,
          dstW: out.width,
          dstH: out.height,
        );
      }
      return out;
    }

    final text = (resources.overlayTextOverride ?? creative.overlayText).trim();
    if (text.isEmpty) return out;
    final colorValue = creative.textColorValue;
    final color = img.ColorRgba8(
      (colorValue >> 16) & 0xff,
      (colorValue >> 8) & 0xff,
      colorValue & 0xff,
      (colorValue >> 24) & 0xff,
    );
    const baseSize = 48.0;
    final scale = (creative.textSize / baseSize).clamp(0.25, 4.0);
    final canvas = img.Image(
      width: out.width,
      height: out.height,
      numChannels: 4,
    );
    img.drawString(
      canvas,
      text,
      font: img.arial48,
      y: (out.height - baseSize * 2.2).round().clamp(0, out.height - 1),
      color: color,
      wrap: true,
    );
    if (scale == 1.0) {
      return img.compositeImage(
        out,
        canvas,
        blend: img.BlendMode.alpha,
        dstW: out.width,
        dstH: out.height,
      );
    }
    final scaledWidth = (out.width * scale).round().clamp(1, out.width * 4);
    final scaledHeight = (out.height * scale).round().clamp(1, out.height * 4);
    final scaled = img.copyResize(
      canvas,
      width: scaledWidth,
      height: scaledHeight,
      interpolation: img.Interpolation.linear,
    );
    final cropX =
        ((scaledWidth - out.width) / 2).round().clamp(0, scaledWidth - 1);
    final cropY = (scaledHeight - out.height).clamp(0, scaledHeight - 1);
    final cropped = img.copyCrop(
      scaled,
      x: cropX,
      y: cropY,
      width: out.width.clamp(1, scaledWidth - cropX),
      height: out.height.clamp(1, scaledHeight - cropY),
    );
    return img.compositeImage(
      out,
      cropped,
      blend: img.BlendMode.alpha,
      dstW: out.width,
      dstH: out.height,
    );
  }

  static Float32List _radialDepthMap(int width, int height) {
    final map = Float32List(width * height);
    final centerX = width / 2.0;
    final centerY = height / 2.0;
    final maxDistance = math.sqrt(centerX * centerX + centerY * centerY);
    for (var y = 0; y < height; y++) {
      for (var x = 0; x < width; x++) {
        final dx = x - centerX;
        final dy = y - centerY;
        map[y * width + x] = math.sqrt(dx * dx + dy * dy) / maxDistance;
      }
    }
    return map;
  }
}

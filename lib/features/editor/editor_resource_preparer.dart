import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:image/image.dart' as img;
import 'package:memoria/features/editor/editor_render_recipe.dart';
import 'package:memoria/features/editor/editor_renderer.dart';
import 'package:memoria/features/editor/editor_spatial_renderer.dart';
import 'package:memoria/features/editor/utils/text_rasterizer.dart';

/// 하늘 분할 모델의 마스크(정규화 좌표, 보통 320×320).
class EditorSkyMaskResource {
  final Float32List data;
  final int width;
  final int height;

  const EditorSkyMaskResource({
    required this.data,
    required this.width,
    required this.height,
  });
}

class EditorResourcePreparationRequest {
  final EditorRenderRecipe recipe;
  final img.Image maskSource;
  final String maskSourceKey;
  final EditorTargetGeometry targetGeometry;
  final int frameIndex;
  final String? blendImagePath;

  /// 얼굴을 찾을, 자르고 돌린 뒤의 사진. 인물 보정을 쓸 때만 준다.
  final img.Image? faceSource;
  final bool prepareTextOverlay;

  /// 하늘 보정이 켜져 있고 하늘 분할 모델을 쓸 수 있을 때만 true.
  final bool prepareSkyMask;

  const EditorResourcePreparationRequest({
    required this.recipe,
    required this.maskSource,
    required this.maskSourceKey,
    required this.targetGeometry,
    required this.frameIndex,
    required this.blendImagePath,
    this.faceSource,
    required this.prepareTextOverlay,
    this.prepareSkyMask = false,
  });
}

class EditorPreparedResources {
  final EditorRenderResources renderResources;
  final EditorTargetGeometry targetGeometry;

  const EditorPreparedResources({
    required this.renderResources,
    required this.targetGeometry,
  });
}

enum EditorResourceFailureKind { frame, blend, faces, textOverlay }

class EditorResourcePreparationFailure implements Exception {
  final EditorResourceFailureKind kind;
  final Object cause;

  const EditorResourcePreparationFailure(this.kind, this.cause);

  @override
  String toString() => 'EditorResourcePreparationFailure(${kind.name})';
}

typedef EditorFrameLoader = Future<Uint8List?> Function(int index);
typedef EditorBlendLoader = Future<Uint8List?> Function(String path);
typedef EditorFaceLoader = Future<List<Float32List>> Function(img.Image source);
typedef EditorSkyMaskLoader = Future<EditorSkyMaskResource?> Function(
    img.Image source, String sourceKey);

/// Prepares all non-recipe renderer inputs in an explicit coordinate space.
///
/// It deliberately returns bytes and dimensions only: neither the renderer nor
/// its isolate workers may read paths or invoke Flutter text APIs.
class EditorResourcePreparer {
  final EditorFrameLoader _loadFrame;
  final EditorBlendLoader _loadBlend;
  final EditorFaceLoader _loadFaces;
  final EditorSkyMaskLoader? _loadSkyMask;

  const EditorResourcePreparer({
    required EditorFrameLoader loadFrame,
    required EditorBlendLoader loadBlend,
    required EditorFaceLoader loadFaces,
    EditorSkyMaskLoader? loadSkyMask,
  })  : _loadFrame = loadFrame,
        _loadBlend = loadBlend,
        _loadFaces = loadFaces,
        _loadSkyMask = loadSkyMask;

  Future<EditorPreparedResources> prepare(
    EditorResourcePreparationRequest request,
  ) async {
    final frameFuture = request.frameIndex < 0
        ? Future<Uint8List?>.value(null)
        : _loadFrame(request.frameIndex);
    final blendPath = request.blendImagePath;
    final blendFuture =
        blendPath == null || request.recipe.creative.blendOpacity <= 0
            ? Future<Uint8List?>.value(null)
            : _loadBlend(blendPath);
    final faceSource = request.faceSource;
    final facesFuture = faceSource == null
        ? Future<List<Float32List>>.value(const [])
        : _loadFaces(faceSource);

    final frameBytes = await _load(
      EditorResourceFailureKind.frame,
      frameFuture,
    );
    final blendBytes = await _load(
      EditorResourceFailureKind.blend,
      blendFuture,
    );
    final faces = await _load(
      EditorResourceFailureKind.faces,
      facesFuture,
    );
    // 하늘 모델은 선택 기능이다. 실패하면 오류로 멈추지 않고 색 기반 인식으로 되돌아간다.
    EditorSkyMaskResource? skyMask;
    final skyLoader = _loadSkyMask;
    if (request.prepareSkyMask && skyLoader != null) {
      try {
        skyMask = await skyLoader(request.maskSource, request.maskSourceKey);
      } catch (_) {
        skyMask = null;
      }
    }
    final textBytes = await _load(
      EditorResourceFailureKind.textOverlay,
      _prepareTextOverlay(request),
    );

    return EditorPreparedResources(
      targetGeometry: request.targetGeometry,
      renderResources: EditorRenderResources(
        faces: faces,
        skyMask: skyMask?.data,
        skyMaskWidth: skyMask?.width ?? 0,
        skyMaskHeight: skyMask?.height ?? 0,
        blendImageBytes: blendBytes,
        frameBytes: frameBytes,
        textOverlayBytes: textBytes,
      ),
    );
  }

  Future<T> _load<T>(
    EditorResourceFailureKind kind,
    Future<T> future,
  ) async {
    try {
      return await future;
    } catch (error) {
      throw EditorResourcePreparationFailure(kind, error);
    }
  }

  Future<Uint8List?> _prepareTextOverlay(
    EditorResourcePreparationRequest request,
  ) async {
    final creative = request.recipe.creative;
    if (!request.prepareTextOverlay ||
        creative.overlayText.trim().isEmpty ||
        !request.targetGeometry.isValid) {
      return null;
    }
    return TextRasterizer.rasterize(
      text: creative.overlayText,
      fontFamily: creative.fontFamily,
      textSize: creative.textSize,
      color: Color(creative.textColorValue),
      textX: creative.textX,
      textY: creative.textY,
      rotationDegrees: creative.textRotation,
      imageWidth: request.targetGeometry.width,
      imageHeight: request.targetGeometry.height,
    );
  }
}

import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:image/image.dart' as img;

import '../../core/error/error_handler.dart';
import '../../core/utils/photo_pixels.dart';
import '../../engine/reference_tone.dart';
import '../../engine/reference_tone_summary.dart';
import '../../engine/texture_meter.dart';

/// 참조 사진을 이 크기로 줄여 연다. 톤을 읽고 목록 그림을 만들기에 충분하다.
const int _readSide = 640;

/// 입자와 선명한 정도는 줄이면 사라지므로, 질감은 이 크기까지 원본 그대로 열어 잰다.
const int _textureSide = 4000;
const int _thumbnailSide = 480;

/// 함께 고를 수 있는 참조 사진의 수. 카메라 톤은 장면이 다른 사진이 많을수록 정확해진다.
const int kMaxReferencePhotos = 10;

class CreateFilterReferenceAnalysis {
  final List<Color> palette;
  final List<ToneTag> tags;

  /// 읽을 수 있었던 사진과 그 톤 정보. 순서가 같다.
  final List<String> readablePaths;
  final List<ReferenceToneSample> samples;

  /// 사진들을 고르게 섞은 톤. 읽은 사진이 없으면 null이다.
  final ReferenceTone? tone;

  /// 첫 사진으로 만든 목록 그림(JPEG).
  final Uint8List? thumbnail;

  /// 열지 못한 사진의 수.
  final int unreadableCount;

  const CreateFilterReferenceAnalysis({
    required this.palette,
    required this.tags,
    this.readablePaths = const [],
    this.samples = const [],
    this.tone,
    this.thumbnail,
    this.unreadableCount = 0,
  });

  /// 카메라가 원본 파일에 적어 둔 톤. 사진 절반 넘게 같을 때만 알려 준다.
  CameraLook? get cameraLook => tone?.recordedLook;

  /// 다른 사진들과 톤이 달라 적게 반영할 사진의 수.
  int get outlierCount => tone?.outliers.length ?? 0;
}

abstract interface class CreateFilterReferenceAnalyzer {
  Future<CreateFilterReferenceAnalysis> analyze(List<String> paths);
}

/// 고른 사진 전체에서 톤을 읽는다. 여기서 읽은 값으로 미리보기와 필터를 모두 만들므로, 화면에
/// 보이는 것과 저장되는 필터가 어긋나지 않는다.
class FileCreateFilterReferenceAnalyzer
    implements CreateFilterReferenceAnalyzer {
  /// 지금 고른 사진에서 읽은 것. 한 장씩 더 고를 때 앞의 사진을 다시 열지 않는다.
  final Map<String, Future<_Photo?>> _known = {};

  @override
  Future<CreateFilterReferenceAnalysis> analyze(List<String> paths) async {
    _known.removeWhere((path, _) => !paths.contains(path));
    final readable = <String>[];
    final photos = <_Photo>[];
    for (final path in paths) {
      final photo = await (_known[path] ??= _open(path));
      if (photo == null) {
        _known.remove(path);
      } else {
        readable.add(path);
        photos.add(photo);
      }
    }
    final unreadable = paths.length - readable.length;
    if (photos.isEmpty) {
      return CreateFilterReferenceAnalysis(
        palette: const [],
        tags: const [],
        unreadableCount: unreadable,
      );
    }

    final samples = [for (final photo in photos) photo.sample];
    final blend = await _blendInBackground(samples);
    return CreateFilterReferenceAnalysis(
      palette: [
        for (final (r, g, b) in blend.palette) Color.fromARGB(255, r, g, b),
      ],
      tags: blend.tags,
      readablePaths: readable,
      samples: samples,
      tone: blend.tone,
      thumbnail: photos.first.thumbnail,
      unreadableCount: unreadable,
    );
  }

  /// 읽을 수 없는 사진이면 null이다.
  Future<_Photo?> _open(String path) async {
    try {
      final file = await File(path).readAsBytes();
      final texture = await _readTextureInBackground(
        await PhotoPixels.decode(
          file,
          longestSide: _textureSide,
          onlyByHalves: true,
        ),
      );
      return await _measureInBackground(
        await PhotoPixels.decode(file, longestSide: _readSide),
        CameraLook.recordedIn(file),
        texture,
      );
    } catch (error, stackTrace) {
      ErrorLogger.log(
        'Reference photo could not be opened',
        error.runtimeType,
        stackTrace,
      );
      return null;
    }
  }
}

/// 사진 한 장에서 남기는 것. 그림은 필터 목록에 쓸 JPEG다.
typedef _Photo = ({ReferenceToneSample sample, Uint8List thumbnail});

typedef _Blend = ({
  List<(int, int, int)> palette,
  List<ToneTag> tags,
  ReferenceTone tone,
});

// 호출한 쪽의 상태를 함께 붙잡으면 다른 isolate로 보낼 수 없어 바깥 함수로 둔다.
Future<TextureReading> _readTextureInBackground(PhotoPixels photo) =>
    Isolate.run(() => readTexture(photo.rgba, photo.width, photo.height, 4));

Future<_Photo> _measureInBackground(
  PhotoPixels photo,
  CameraLook? recorded,
  TextureReading texture,
) =>
    Isolate.run(() => _measure(photo, recorded, texture));

Future<_Blend> _blendInBackground(List<ReferenceToneSample> samples) =>
    Isolate.run(() => _blend(samples));

_Photo _measure(
  PhotoPixels photo,
  CameraLook? recorded,
  TextureReading texture,
) {
  final image = img.Image.fromBytes(
    width: photo.width,
    height: photo.height,
    bytes: photo.rgba.buffer,
    bytesOffset: photo.rgba.offsetInBytes,
    numChannels: 4,
  );
  return (
    sample: ReferenceToneSample.fromImage(
      image,
      recordedLook: recorded,
      texture: texture,
    ),
    thumbnail: img.encodeJpg(
      img.copyResizeCropSquare(
        image,
        size: _thumbnailSide,
        interpolation: img.Interpolation.average,
      ),
      quality: 86,
    ),
  );
}

_Blend _blend(List<ReferenceToneSample> samples) {
  final tone = ReferenceTone.estimate(samples);
  int to8(double value) => (value * 255).round().clamp(0, 255);
  return (
    palette: [
      for (final color in extractPalette(samples, tone.weights))
        (to8(color.r), to8(color.g), to8(color.b)),
    ],
    tags: describeTone(tone),
    tone: tone,
  );
}

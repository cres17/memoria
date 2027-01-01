import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:image/image.dart' as img;
import 'package:image_picker/image_picker.dart';

import '../../core/error/error_handler.dart';
import '../../core/l10n/strings.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_motion.dart';
import '../../core/utils/photo_pixels.dart';
import '../../core/utils/platform_utils.dart';
import '../../engine/reference_tone.dart';
import '../../engine/tone_preview.dart';
import 'create_filter_services.dart' show RecentPhotoItem;

part 'tone_studio_controls.dart';
part 'tone_studio_widgets.dart';

const String kTonePreviewAsset = 'assets/images/summer_sapporo.jpg';

/// 크게 보는 사진의 긴 변. 휴대폰 화면에서 또렷하고 슬라이더를 바로 따라올 만한 크기다.
const int _previewSide = 900;

/// 아래 띠에 놓는 작은 사진의 크기와 장수.
const int _stripSide = 128;
const int _stripCount = 8;

/// 톤 맞추기를 마치고 필터를 만들 때 쓰는 값.
class ToneStudioResult {
  final ReferenceTone tone;
  final ToneMix mix;

  /// 참조 사진마다 고른 쓰임.
  final List<ReferenceRole> roles;

  /// 마지막으로 크게 보던 내 사진의 경로. 예시 사진을 보고 있었으면 null이다.
  final String? previewPath;

  const ToneStudioResult({
    required this.tone,
    required this.mix,
    this.roles = const [],
    this.previewPath,
  });
}

/// 톤을 내 사진에 입혀 보면서 얼마나, 어떻게 담을지 정하는 화면.
class ToneStudioPage extends StatefulWidget {
  final ReferenceTone tone;
  final ToneMix mix;

  /// 참조 사진과 그 톤 정보. 순서가 같다. 저장한 필터를 다시 열 때는 비어 있다.
  final List<String> referencePaths;
  final List<ReferenceToneSample> samples;

  /// 바로 입혀 볼 최근 사진.
  final List<RecentPhotoItem> recentPhotos;
  final Future<String?> Function(String assetId)? resolvePhoto;

  final String? saveLabel;

  const ToneStudioPage({
    super.key,
    required this.tone,
    this.mix = const ToneMix(),
    this.referencePaths = const [],
    this.samples = const [],
    this.recentPhotos = const [],
    this.resolvePhoto,
    this.saveLabel,
  });

  @override
  State<ToneStudioPage> createState() => _ToneStudioPageState();
}

enum _StudioTab { amount, photos, adjust }

/// 띠에 놓인 사진 하나.
class _StripPhoto {
  final String label;

  /// 크게 볼 때 원본을 여는 방법. 앱에 들어 있는 예시 사진은 경로가 없다.
  final Future<(Uint8List, String?)> Function() open;
  final PhotoPixels small;
  ui.Image? filtered;

  _StripPhoto(this.label, this.open, this.small);
}

// 화면 상태를 함께 붙잡으면 다른 isolate로 보낼 수 없어 바깥 함수로 둔다.
Future<List<Uint8List>> _applyInBackground(
  ToneLook look,
  PhotoPixels photo,
  List<Uint8List> strip,
  CameraTexture? texture,
  double amount,
) =>
    Isolate.run(() {
      final out = applyToneToAll(look, [photo.rgba, ...strip]);
      if (texture != null && amount > 0) {
        // 띠의 작은 사진에서는 질감이 보이지 않아 크게 보는 사진에만 입힌다.
        out[0] = applyCameraTexture(
          img.Image.fromBytes(
            width: photo.width,
            height: photo.height,
            bytes: out[0].buffer,
            numChannels: 4,
          ),
          texture,
          amount,
        ).toUint8List();
      }
      return out;
    });

Future<ReferenceTone> _estimateInBackground(
        List<ReferenceToneSample> samples, List<ReferenceRole> roles) =>
    Isolate.run(() => ReferenceTone.estimate(samples, roles: roles));

class _ToneStudioPageState extends State<ToneStudioPage> {
  late ReferenceTone _tone = widget.tone;
  late ToneMix _mix = widget.mix;
  late final List<ReferenceRole> _roles =
      List.filled(widget.samples.length, ReferenceRole.even);
  int _referenceIndex = 0;
  int _estimateVersion = 0;
  Future<void>? _estimating;
  _StudioTab _tab = _StudioTab.amount;

  PhotoPixels? _photo;
  String? _photoPath;
  ui.Image? _original;
  ui.Image? _filtered;
  bool _showOriginal = false;
  int _photoVersion = 0;

  final List<_StripPhoto> _strip = [];
  _StripPhoto? _selected;
  _StripPhoto? _opening;

  bool _rendering = false;
  bool _renderAgain = false;

  bool get _isMono => _tone.monochrome >= 0.5;

  @override
  void initState() {
    super.initState();
    unawaited(_loadPhotos());
  }

  @override
  void dispose() {
    _photoVersion++;
    _original?.dispose();
    _filtered?.dispose();
    for (final photo in _strip) {
      photo.filtered?.dispose();
    }
    super.dispose();
  }

  Future<void> _loadPhotos() async {
    final data = await rootBundle.load(kTonePreviewAsset);
    final bytes =
        data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
    final sample = _StripPhoto(
      S.get('tone.sample'),
      () async => (bytes, null),
      await PhotoPixels.decode(bytes, longestSide: _stripSide),
    );
    if (!mounted) return;
    _strip.add(sample);
    await _open(sample);

    final resolve = widget.resolvePhoto;
    if (resolve == null) return;
    for (final item in widget.recentPhotos.take(_stripCount)) {
      try {
        final small = await PhotoPixels.decode(item.thumbnailBytes,
            longestSide: _stripSide);
        if (!mounted) return;
        _strip.add(_StripPhoto(
          '${S.get('tone.recent')} ${_strip.length}',
          () async {
            final path = await resolve(item.assetId);
            if (path == null) throw const FileSystemException('Photo missing');
            return (await File(path).readAsBytes(), path);
          },
          small,
        ));
      } catch (error, stackTrace) {
        ErrorLogger.log('Recent photo thumbnail could not be opened',
            error.runtimeType, stackTrace);
      }
    }
    if (mounted && _strip.length > 1) await _render();
  }

  /// 고른 사진을 띠에도 놓아, 다른 사진을 보다가 다시 돌아올 수 있게 한다.
  Future<void> _pickPhoto() async {
    hapticLight();
    final file = await ImagePicker().pickImage(source: ImageSource.gallery);
    if (file == null || !mounted) return;
    try {
      final bytes = await File(file.path).readAsBytes();
      final photo = _StripPhoto(
        S.get('tone.my_photo'),
        () async => (bytes, file.path),
        await PhotoPixels.decode(bytes, longestSide: _stripSide),
      );
      if (!mounted) return;
      setState(() => _strip.insert(0, photo));
      await _open(photo);
    } catch (error, stackTrace) {
      _reportUnreadable(error, stackTrace);
    }
  }

  Future<void> _open(_StripPhoto photo) async {
    if (identical(photo, _selected) || _opening != null) return;
    setState(() => _opening = photo);
    try {
      final (bytes, path) = await photo.open();
      final version = ++_photoVersion;
      final pixels = await PhotoPixels.decode(bytes, longestSide: _previewSide);
      final original = await pixels.toImage();
      if (!mounted || version != _photoVersion) {
        original.dispose();
        return;
      }
      setState(() {
        _original?.dispose();
        _filtered?.dispose();
        _filtered = null;
        _photo = pixels;
        _photoPath = path;
        _original = original;
        _selected = photo;
      });
      await _render();
    } catch (error, stackTrace) {
      _reportUnreadable(error, stackTrace);
    } finally {
      if (mounted) setState(() => _opening = null);
    }
  }

  void _reportUnreadable(Object error, StackTrace stackTrace) {
    ErrorLogger.log('Tone preview photo could not be opened', error.runtimeType,
        stackTrace);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(S.get('tone.photo_error')),
      behavior: SnackBarBehavior.floating,
    ));
  }

  /// 계산하는 사이에 값이 또 바뀌면 끝난 뒤 마지막 값으로 한 번만 다시 그린다.
  Future<void> _render() async {
    if (_rendering) {
      _renderAgain = true;
      return;
    }
    _rendering = true;
    try {
      do {
        _renderAgain = false;
        final photo = _photo;
        if (photo == null) return;
        final version = _photoVersion;
        final strip = [..._strip];
        final outputs = await _applyInBackground(
          _tone.look(_mix),
          photo,
          [for (final item in strip) item.small.rgba],
          _tone.texture,
          _mix.texture,
        );
        final images = [
          await photo.toImage(outputs.first),
          for (var i = 0; i < strip.length; i++)
            await strip[i].small.toImage(outputs[i + 1]),
        ];
        if (!mounted) {
          for (final image in images) {
            image.dispose();
          }
          return;
        }
        final stale = version != _photoVersion;
        if (stale) {
          images.first.dispose();
          _renderAgain = true;
        }
        setState(() {
          if (!stale) {
            _filtered?.dispose();
            _filtered = images.first;
          }
          for (var i = 0; i < strip.length; i++) {
            strip[i].filtered?.dispose();
            strip[i].filtered = images[i + 1];
          }
        });
      } while (_renderAgain && mounted);
    } catch (error, stackTrace) {
      ErrorLogger.log(
          'Tone preview rendering failed', error.runtimeType, stackTrace);
    } finally {
      _rendering = false;
    }
  }

  void _setMix(ToneMix mix) {
    if (mix == _mix) return;
    setState(() => _mix = mix);
    unawaited(_render());
  }

  void _setRole(ReferenceRole role) {
    if (_roles[_referenceIndex] == role) return;
    hapticLight();
    setState(() {
      // 중심은 한 장뿐이다. 새로 고르면 먼저 고른 사진은 고르게 섞는 쪽으로 돌아간다.
      if (role == ReferenceRole.lead) {
        for (var i = 0; i < _roles.length; i++) {
          if (_roles[i] == ReferenceRole.lead) _roles[i] = ReferenceRole.even;
        }
      }
      _roles[_referenceIndex] = role;
    });
    _estimating = _estimate();
  }

  Future<void> _estimate() async {
    final version = ++_estimateVersion;
    final tone = await _estimateInBackground(widget.samples, [..._roles]);
    if (!mounted || version != _estimateVersion) return;
    setState(() => _tone = tone);
    await _render();
  }

  Future<void> _finish() async {
    hapticMedium();
    // 쓰임을 바꾸자마자 눌러도 바뀐 톤으로 저장되게 기다린다.
    await _estimating;
    if (!mounted) return;
    Navigator.of(context).pop(ToneStudioResult(
      tone: _tone,
      mix: _mix,
      roles: [..._roles],
      previewPath: _photoPath,
    ));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.mintMist,
      body: SafeArea(
        child: Column(
          children: [
            _StudioHeader(onBack: () => Navigator.of(context).pop()),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: _TonePreview(
                  original: _original,
                  filtered: _filtered,
                  showOriginal: _showOriginal,
                  onCompare: (value) => setState(() => _showOriginal = value),
                ),
              ),
            ),
            _PhotoStrip(
              photos: _strip,
              selected: _selected,
              opening: _opening,
              onOpen: (photo) {
                hapticLight();
                unawaited(_open(photo));
              },
              onPick: _pickPhoto,
            ),
            _StudioPanel(
              tab: _tab,
              onTab: (tab) => setState(() => _tab = tab),
              tone: _tone,
              mix: _mix,
              isMono: _isMono,
              onMix: _setMix,
              referencePaths: widget.referencePaths,
              roles: _roles,
              referenceIndex: _referenceIndex,
              onReference: (index) => setState(() => _referenceIndex = index),
              onRole: _setRole,
              saveLabel: widget.saveLabel ?? S.get('create.btn_save'),
              onSave: _finish,
            ),
          ],
        ),
      ),
    );
  }
}

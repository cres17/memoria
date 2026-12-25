import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:image_picker/image_picker.dart';

import '../../core/error/error_handler.dart';
import '../../core/l10n/strings.dart';
import '../../core/theme/app_colors.dart';
import '../../core/utils/platform_utils.dart';
import '../../engine/reference_tone.dart';
import '../../engine/tone_preview.dart';

part 'tone_studio_widgets.dart';

const String kTonePreviewAsset = 'assets/images/summer_sapporo.jpg';

/// 미리보기 사진의 긴 변. 휴대폰 화면에서 또렷하고 슬라이더를 바로 따라올 만한 크기다.
const int _previewSide = 900;

/// 톤 맞추기를 마치고 필터를 만들 때 쓰는 값.
class ToneStudioResult {
  final ToneMix mix;

  /// 중심으로 고른 참조 사진의 경로.
  final String? leadPath;

  /// 사용자가 미리보기로 고른 자기 사진. 고르지 않았으면 null이다.
  final String? previewPath;

  const ToneStudioResult({required this.mix, this.leadPath, this.previewPath});
}

/// 미리보기에 쓸 사진의 화소.
class TonePreviewPhoto {
  final Uint8List rgba;
  final int width;
  final int height;

  const TonePreviewPhoto({
    required this.rgba,
    required this.width,
    required this.height,
  });

  static Future<TonePreviewPhoto> decode(Uint8List bytes) async {
    final codec = await ui.instantiateImageCodecWithSize(
      await ui.ImmutableBuffer.fromUint8List(bytes),
      getTargetSize: (width, height) {
        final longest = width > height ? width : height;
        if (longest <= _previewSide) {
          return ui.TargetImageSize(width: width, height: height);
        }
        return width > height
            ? const ui.TargetImageSize(width: _previewSide)
            : const ui.TargetImageSize(height: _previewSide);
      },
    );
    final image = (await codec.getNextFrame()).image;
    try {
      final data = await image.toByteData();
      return TonePreviewPhoto(
        rgba: data!.buffer.asUint8List(),
        width: image.width,
        height: image.height,
      );
    } finally {
      image.dispose();
      codec.dispose();
    }
  }

  Future<ui.Image> toImage([Uint8List? pixels]) {
    final done = Completer<ui.Image>();
    ui.decodeImageFromPixels(
        pixels ?? rgba, width, height, ui.PixelFormat.rgba8888, done.complete);
    return done.future;
  }
}

// 화면 상태를 함께 붙잡으면 다른 isolate로 보낼 수 없어 바깥 함수로 둔다.
Future<Uint8List> _applyInBackground(ToneLook look, Uint8List rgba) =>
    Isolate.run(() => applyToneToRgba(look, rgba));

/// 고른 사진의 톤을 내 사진에 입혀 보면서 얼마나 담을지 정하는 화면.
class ToneStudioPage extends StatefulWidget {
  final List<String> referencePaths;

  /// [referencePaths]와 같은 순서의 톤 정보.
  final List<ReferenceToneSample> samples;

  const ToneStudioPage({
    super.key,
    required this.referencePaths,
    required this.samples,
  });

  @override
  State<ToneStudioPage> createState() => _ToneStudioPageState();
}

class _ToneStudioPageState extends State<ToneStudioPage> {
  late ReferenceTone _tone = ReferenceTone.estimate(widget.samples);
  ToneMix _mix = const ToneMix();
  int? _lead;

  TonePreviewPhoto? _photo;
  String? _photoPath;
  ui.Image? _original;
  ui.Image? _filtered;
  bool _showOriginal = false;
  bool _rendering = false;
  bool _renderAgain = false;
  int _photoVersion = 0;

  bool get _isMono => _tone.monochrome >= 0.5;

  @override
  void initState() {
    super.initState();
    unawaited(_loadSample());
  }

  @override
  void dispose() {
    _photoVersion++;
    _original?.dispose();
    _filtered?.dispose();
    super.dispose();
  }

  Future<void> _loadSample() async {
    final data = await rootBundle.load(kTonePreviewAsset);
    await _usePhoto(
        data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes), null);
  }

  Future<void> _pickPhoto() async {
    hapticLight();
    final file = await ImagePicker().pickImage(source: ImageSource.gallery);
    if (file == null || !mounted) return;
    try {
      await _usePhoto(await File(file.path).readAsBytes(), file.path);
    } catch (error, stackTrace) {
      ErrorLogger.log('Tone preview photo could not be opened',
          error.runtimeType, stackTrace);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(S.get('tone.photo_error')),
        behavior: SnackBarBehavior.floating,
      ));
    }
  }

  Future<void> _usePhoto(Uint8List bytes, String? path) async {
    final version = ++_photoVersion;
    final photo = await TonePreviewPhoto.decode(bytes);
    final original = await photo.toImage();
    if (!mounted || version != _photoVersion) {
      original.dispose();
      return;
    }
    setState(() {
      _original?.dispose();
      _filtered?.dispose();
      _filtered = null;
      _photo = photo;
      _photoPath = path;
      _original = original;
    });
    await _render();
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
        final look = _tone.look(_mix);
        final version = _photoVersion;
        final output = await _applyInBackground(look, photo.rgba);
        final image = await photo.toImage(output);
        if (!mounted || version != _photoVersion) {
          image.dispose();
          if (!mounted) return;
          _renderAgain = true;
          continue;
        }
        setState(() {
          _filtered?.dispose();
          _filtered = image;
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

  void _toggleLead(int index) {
    hapticLight();
    setState(() {
      _lead = _lead == index ? null : index;
      _tone = ReferenceTone.estimate(widget.samples, lead: _lead);
    });
    unawaited(_render());
  }

  void _finish() {
    hapticMedium();
    final lead = _lead;
    Navigator.of(context).pop(ToneStudioResult(
      mix: _mix,
      leadPath: lead == null ? null : widget.referencePaths[lead],
      previewPath: _photoPath,
    ));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF4FAF5),
      body: SafeArea(
        child: Column(
          children: [
            _StudioHeader(
              onBack: () => Navigator.of(context).pop(),
              onPickPhoto: _pickPhoto,
            ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 14),
                child: _TonePreview(
                  original: _original,
                  filtered: _filtered,
                  showOriginal: _showOriginal,
                  onCompare: (value) => setState(() => _showOriginal = value),
                ),
              ),
            ),
            _StudioPanel(
              referencePaths: widget.referencePaths,
              tone: _tone,
              lead: _lead,
              mix: _mix,
              isMono: _isMono,
              onToggleLead: _toggleLead,
              onMix: _setMix,
              onCreate: _finish,
            ),
          ],
        ),
      ),
    );
  }
}

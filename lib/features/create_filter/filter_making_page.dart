import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/error/error_handler.dart';
import '../../core/l10n/strings.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_motion.dart';
import '../../core/utils/platform_utils.dart';
import '../../core/widgets/name_dialog.dart' show kLookNameLength;
import '../../domain/models/filter_preset.dart';

/// 만들었지만 아직 저장하지 않은 필터.
class MadeFilter {
  final FilterPreset preset;

  /// 입혀 본 사진의 원본과 결과.
  final String sourcePath;
  final String previewPath;

  /// 결과가 기대와 다를 수 있을 때의 설명.
  final String? note;

  const MadeFilter({
    required this.preset,
    required this.sourcePath,
    required this.previewPath,
    this.note,
  });
}

/// 만드는 동안 화면과 계산이 주고받는 것: 어디까지 왔는지와 그만두라는 말.
class FilterMaking extends ChangeNotifier {
  bool _cancelled = false;
  String _stage = '';
  double _progress = 0;

  bool get cancelled => _cancelled;
  String get stage => _stage;
  double get progress => _progress;

  void report(String stage, double progress) {
    if (_cancelled) return;
    _stage = stage;
    _progress = progress;
    notifyListeners();
  }

  void cancel() => _cancelled = true;
}

/// 필터를 만드는 모습을 보여 주고, 다 만들면 이름을 지어 저장하는 화면.
///
/// 저장하면 필터를 돌려주고, 그만두거나 다시 맞추러 가면 만든 파일을 지우고 null을 돌려준다.
class FilterMakingPage extends StatefulWidget {
  /// 톤을 가져온 사진과 거기서 뽑은 색.
  final List<String> photoPaths;
  final List<Color> palette;
  final String suggestedName;

  /// 만드는 동안과 다 만든 뒤의 제목. 없으면 새로 만든다는 말을 쓴다.
  final String? makingLabel;
  final String? madeLabel;
  final String againLabel;
  final String saveLabel;
  final Future<MadeFilter> Function(FilterMaking making) make;
  final Future<void> Function() onCancel;
  final Future<FilterPreset> Function(MadeFilter made, String name) save;
  final Future<void> Function(MadeFilter made) discard;

  const FilterMakingPage({
    super.key,
    required this.photoPaths,
    required this.palette,
    required this.suggestedName,
    this.makingLabel,
    this.madeLabel,
    required this.againLabel,
    required this.saveLabel,
    required this.make,
    required this.onCancel,
    required this.save,
    required this.discard,
  });

  @override
  State<FilterMakingPage> createState() => _FilterMakingPageState();
}

class _FilterMakingPageState extends State<FilterMakingPage> {
  /// 빠른 기기에서도 무엇을 하는지 알아볼 수 있게 이만큼은 보여 준다.
  static const _shortest = Duration(milliseconds: 1600);

  final _making = FilterMaking();
  late final _name = TextEditingController(text: widget.suggestedName);
  MadeFilter? _made;
  bool _saving = false;
  bool _saved = false;
  bool _showOriginal = false;

  @override
  void initState() {
    super.initState();
    unawaited(_make());
  }

  @override
  void dispose() {
    final made = _made;
    if (made == null) {
      if (!_making.cancelled) {
        _making.cancel();
        unawaited(widget.onCancel());
      }
    } else {
      unawaited(_cleanUp(made));
    }
    _making.dispose();
    _name.dispose();
    super.dispose();
  }

  Future<void> _cleanUp(MadeFilter made) async {
    await FileImage(File(made.previewPath)).evict();
    await FileImage(File(made.sourcePath)).evict();
    if (!_saved) return widget.discard(made);
    try {
      await File(made.previewPath).delete();
    } on FileSystemException catch (error, stackTrace) {
      ErrorLogger.log(
          'Filter preview cleanup failed', error.runtimeType, stackTrace);
    }
  }

  Future<void> _make() async {
    final shown = Stopwatch()..start();
    try {
      final made = await widget.make(_making);
      if (!mounted) return widget.discard(made);
      _making.report(_making.stage, 1);
      final left = _shortest - shown.elapsed;
      if (left > Duration.zero && !AppMotion.reduced(context)) {
        await Future<void>.delayed(left);
      }
      if (!mounted || _making.cancelled) {
        await widget.discard(made);
        if (mounted) Navigator.of(context).pop();
        return;
      }
      hapticMedium();
      setState(() => _made = made);
    } catch (_) {
      // 까닭은 만드는 쪽에서 기록하고 알린다.
      if (mounted) Navigator.of(context).pop();
    }
  }

  void _cancel() {
    if (_making.cancelled) return;
    hapticLight();
    setState(_making.cancel);
    unawaited(widget.onCancel());
  }

  Future<void> _save() async {
    final name = _name.text.trim();
    if (_saving || name.isEmpty) return;
    hapticMedium();
    setState(() => _saving = true);
    try {
      final preset = await widget.save(_made!, name);
      _saved = true;
      if (mounted) Navigator.of(context).pop(preset);
    } catch (error, stackTrace) {
      ErrorLogger.log(
          'Filter could not be saved', error.runtimeType, stackTrace);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(S.get('create.error')),
        behavior: SnackBarBehavior.floating,
      ));
      Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final made = _made;
    return PopScope(
      // 만드는 중에 뒤로 가면 멈춘 다음에 닫힌다.
      canPop: made != null && !_saving,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && made == null) _cancel();
      },
      child: Scaffold(
        backgroundColor: AppColors.cloudPure,
        body: SafeArea(
          child: AnimatedSwitcher(
            duration: AppMotion.duration(context, AppMotion.panel),
            child: made == null ? _makingView() : _namingView(made),
          ),
        ),
      ),
    );
  }

  Widget _makingView() {
    return Padding(
      key: const ValueKey('filter-making'),
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
      child: Column(
        children: [
          Expanded(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: ListenableBuilder(
                listenable: _making,
                builder: (_, __) => _PouringTone(
                  photoPaths: widget.photoPaths,
                  colors: widget.palette,
                  progress: _making.progress,
                ),
              ),
            ),
          ),
          const SizedBox(height: 24),
          Text(
            widget.makingLabel ?? S.get('create.making'),
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 24,
              height: 1.3,
              fontWeight: FontWeight.w800,
              color: AppColors.textPrimary,
            ),
          ),
          const SizedBox(height: 6),
          ListenableBuilder(
            listenable: _making,
            builder: (_, __) => Text(
              '${_making.stage} ${(_making.progress * 100).round()}%',
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 16,
                height: 1.4,
                color: AppColors.textSecondary,
              ),
            ),
          ),
          const SizedBox(height: 28),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton(
              onPressed: _making.cancelled ? null : _cancel,
              child: Text(S.get('common.cancel')),
            ),
          ),
        ],
      ),
    );
  }

  Widget _namingView(MadeFilter made) {
    return Column(
      key: const ValueKey('filter-naming'),
      children: [
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  widget.madeLabel ?? S.get('create.made'),
                  style: const TextStyle(
                    fontSize: 26,
                    height: 1.3,
                    fontWeight: FontWeight.w800,
                    color: AppColors.textPrimary,
                  ),
                ),
                const SizedBox(height: 16),
                _preview(made),
                if (made.note case final note?) ...[
                  const SizedBox(height: 12),
                  Text(
                    note,
                    style: const TextStyle(
                      fontSize: 15,
                      height: 1.4,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ],
                const SizedBox(height: 24),
                TextField(
                  key: const ValueKey('filter-name'),
                  controller: _name,
                  maxLength: kLookNameLength,
                  textInputAction: TextInputAction.done,
                  onSubmitted: (_) => _save(),
                  scrollPadding: const EdgeInsets.all(40),
                  decoration: InputDecoration(
                    labelText: S.get('create.name_label'),
                    hintText: S.get('create.name_hint'),
                    suffixIcon: const Icon(Icons.edit_outlined),
                  ),
                ),
              ],
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ListenableBuilder(
                listenable: _name,
                builder: (_, __) => FilledButton(
                  key: const ValueKey('filter-save'),
                  onPressed:
                      _saving || _name.text.trim().isEmpty ? null : _save,
                  child: Text(widget.saveLabel),
                ),
              ),
              const SizedBox(height: 10),
              OutlinedButton(
                onPressed: _saving ? null : () => Navigator.of(context).pop(),
                child: Text(widget.againLabel),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _preview(MadeFilter made) {
    void compare(bool value) => setState(() => _showOriginal = value);
    return Semantics(
      image: true,
      label: S.get('tone.preview'),
      hint: S.get('tone.hold'),
      child: Listener(
        onPointerDown: (_) => compare(true),
        onPointerUp: (_) => compare(false),
        onPointerCancel: (_) => compare(false),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(20),
          child: AspectRatio(
            aspectRatio: 1,
            child: Stack(
              fit: StackFit.expand,
              children: [
                for (final path in [made.sourcePath, made.previewPath])
                  if (path == made.sourcePath || !_showOriginal)
                    Image.file(
                      File(path),
                      fit: BoxFit.cover,
                      cacheWidth: 1280,
                      gaplessPlayback: true,
                      errorBuilder: (_, __, ___) =>
                          const ColoredBox(color: AppColors.mintSoft),
                    ),
                Positioned(
                  left: 12,
                  bottom: 12,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.5),
                      borderRadius: BorderRadius.circular(99),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 7),
                      child: Text(
                        S.get(_showOriginal ? 'tone.original' : 'tone.hold'),
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 고른 사진에서 색이 떨어져 아래의 필터 칸을 채운다. 찬 높이가 실제로 만든 정도다.
class _PouringTone extends StatefulWidget {
  final List<String> photoPaths;
  final List<Color> colors;
  final double progress;

  const _PouringTone({
    required this.photoPaths,
    required this.colors,
    required this.progress,
  });

  @override
  State<_PouringTone> createState() => _PouringToneState();
}

class _PouringToneState extends State<_PouringTone>
    with SingleTickerProviderStateMixin {
  static const _photo = 150.0, _gap = 96.0, _jar = 150.0, _width = 300.0;

  late final _fall = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1300),
  );

  List<Color> get _colors => widget.colors.isEmpty
      ? const [AppColors.accentOnDark, AppColors.oceanFoam]
      : widget.colors;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (AppMotion.reduced(context)) {
      _fall.stop();
    } else if (!_fall.isAnimating) {
      unawaited(_fall.repeat());
    }
  }

  @override
  void dispose() {
    _fall.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final photos = widget.photoPaths.take(3).toList();
    final spread = photos.length == 1 ? 0.0 : 62.0;
    return ExcludeSemantics(
      child: SizedBox(
        width: _width,
        height: _photo + _gap + _jar,
        child: Stack(
          children: [
            if (photos.isEmpty)
              const Positioned(
                left: (_width - _photo) / 2,
                width: _photo,
                height: _photo,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: AppColors.oceanBlue,
                    borderRadius: BorderRadius.all(Radius.circular(22)),
                  ),
                  child: Icon(Icons.content_paste_rounded,
                      size: 56, color: AppColors.oceanFoam),
                ),
              ),
            for (final (i, path) in photos.indexed)
              Positioned(
                top: 0,
                left: (_width - _photo) / 2 +
                    (i - (photos.length - 1) / 2) * spread,
                width: _photo,
                height: _photo,
                child: DecoratedBox(
                  position: DecorationPosition.foreground,
                  decoration: BoxDecoration(
                    border: Border.all(color: AppColors.cloudPure, width: 4),
                    borderRadius: BorderRadius.circular(22),
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(22),
                    child: Image.file(
                      File(path),
                      fit: BoxFit.cover,
                      cacheWidth: 480,
                      errorBuilder: (_, __, ___) =>
                          const ColoredBox(color: AppColors.mintSoft),
                    ),
                  ),
                ),
              ),
            Positioned(
              left: (_width - _jar) / 2,
              top: _photo + _gap,
              width: _jar,
              height: _jar,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(28),
                child: ColoredBox(
                  color: AppColors.cloudVeil,
                  child: TweenAnimationBuilder<double>(
                    tween: Tween(begin: 0, end: widget.progress),
                    duration: AppMotion.duration(
                        context, const Duration(milliseconds: 700)),
                    curve: AppMotion.easeOut,
                    builder: (_, filled, child) => Align(
                      alignment: Alignment.bottomCenter,
                      child: ClipRect(
                        child: Align(
                          alignment: Alignment.bottomCenter,
                          heightFactor: filled.clamp(0.0, 1.0),
                          child: child,
                        ),
                      ),
                    ),
                    child: SizedBox.square(
                      dimension: _jar,
                      child: Column(
                        children: [
                          for (final color in _colors.reversed)
                            Expanded(
                              child: ColoredBox(
                                color: color,
                                child: const SizedBox.expand(),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
            if (!AppMotion.reduced(context))
              Positioned(
                left: 0,
                right: 0,
                top: _photo,
                height: _gap,
                child: CustomPaint(painter: _Drops(_fall, _colors)),
              ),
          ],
        ),
      ),
    );
  }
}

class _Drops extends CustomPainter {
  final Animation<double> fall;
  final List<Color> colors;

  _Drops(this.fall, this.colors) : super(repaint: fall);

  @override
  void paint(Canvas canvas, Size size) {
    final ring = Paint()..color = AppColors.cloudPure;
    for (final (i, color) in colors.indexed) {
      final t = (fall.value + i / colors.length) % 1;
      // 떨어질수록 빨라지고, 양 끝에서는 작아져 사진과 칸 사이를 드나든다.
      final center = Offset(
        size.width / 2 + (i - (colors.length - 1) / 2) * 20,
        size.height * t * t,
      );
      final radius = 11 * math.min<double>(1, math.sin(math.pi * t) * 2.4);
      canvas
        ..drawCircle(center, radius + 2, ring)
        ..drawCircle(center, radius, Paint()..color = color);
    }
  }

  @override
  bool shouldRepaint(_Drops old) => old.colors != colors;
}

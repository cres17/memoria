import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';

import '../../core/error/error_handler.dart';
import '../../core/l10n/strings.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_motion.dart';
import '../../core/utils/platform_utils.dart';
import '../../core/widgets/name_dialog.dart' show kLookNameLength;
import '../../domain/models/filter_preset.dart';
import 'tone_bloom.dart';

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

  /// 만드는 동안 물들일 사진. 결과를 입혀 볼 사진과 같은 것을 준다.
  final ImageProvider sample;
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
    required this.sample,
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
    await ToneBloom.picture(made.previewPath).evict();
    await ToneBloom.picture(made.sourcePath).evict();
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
      // 결과가 퍼져 나올 때 빈 그림이 보이지 않도록 미리 불러 둔다.
      for (final path in [made.sourcePath, made.previewPath]) {
        if (mounted) {
          await precacheImage(ToneBloom.picture(path), context,
              onError: (_, __) {});
        }
      }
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
          child: Column(
            children: [
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(20, 20, 20, 12),
                  child: _body(made),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: made == null ? [_cancelButton()] : _saveButtons(),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// 만드는 동안 보던 그림이 그대로 결과가 되도록, 제목과 그림은 자리를 옮기지 않는다.
  Widget _body(MadeFilter? made) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          liveRegion: true,
          child: Text(
            made == null
                ? widget.makingLabel ?? S.get('create.making')
                : widget.madeLabel ?? S.get('create.made'),
            style: const TextStyle(
              fontSize: 26,
              height: 1.3,
              fontWeight: FontWeight.w800,
              color: AppColors.textPrimary,
            ),
          ),
        ),
        const SizedBox(height: 16),
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 460),
            child: ToneBloom(
              sample: widget.sample,
              photoPaths: widget.photoPaths,
              colors: widget.palette,
              progress: () => _making.progress,
              result: made == null
                  ? null
                  : (source: made.sourcePath, preview: made.previewPath),
            ),
          ),
        ),
        AnimatedSwitcher(
          duration: AppMotion.duration(context, AppMotion.panel),
          switchInCurve: AppMotion.easeOut,
          layoutBuilder: (current, previous) => Stack(
            alignment: Alignment.topCenter,
            children: [...previous, if (current != null) current],
          ),
          child: made == null ? _progress() : _nameField(made),
        ),
      ],
    );
  }

  Widget _progress() {
    final colors = widget.palette.length < 2
        ? const [AppColors.accentOnDark, AppColors.oceanFoam]
        : widget.palette;
    return Padding(
      key: const ValueKey('filter-making'),
      padding: const EdgeInsets.only(top: 22),
      child: ListenableBuilder(
        listenable: _making,
        builder: (_, __) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ExcludeSemantics(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(99),
                child: ColoredBox(
                  color: AppColors.cloudVeil,
                  child: TweenAnimationBuilder<double>(
                    tween: Tween(begin: 0, end: _making.progress),
                    duration: AppMotion.duration(
                        context, const Duration(milliseconds: 600)),
                    curve: AppMotion.easeOut,
                    builder: (_, filled, __) => FractionallySizedBox(
                      alignment: Alignment.centerLeft,
                      widthFactor: filled.clamp(0.0, 1.0),
                      child: Container(
                        height: 12,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(99),
                          gradient: LinearGradient(colors: colors),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 10),
            Text(
              '${_making.stage} ${(_making.progress * 100).round()}%',
              style: const TextStyle(
                fontSize: 16,
                height: 1.4,
                fontWeight: FontWeight.w600,
                color: AppColors.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _nameField(MadeFilter made) {
    return Padding(
      key: const ValueKey('filter-naming'),
      padding: const EdgeInsets.only(top: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (made.note case final note?)
            Text(
              note,
              style: const TextStyle(
                fontSize: 15,
                height: 1.4,
                color: AppColors.textSecondary,
              ),
            ),
          const SizedBox(height: 12),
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
    );
  }

  Widget _cancelButton() => OutlinedButton(
        onPressed: _making.cancelled ? null : _cancel,
        child: Text(S.get('common.cancel')),
      );

  List<Widget> _saveButtons() => [
        ListenableBuilder(
          listenable: _name,
          builder: (_, __) => FilledButton(
            key: const ValueKey('filter-save'),
            onPressed: _saving || _name.text.trim().isEmpty ? null : _save,
            child: Text(widget.saveLabel),
          ),
        ),
        const SizedBox(height: 10),
        OutlinedButton(
          onPressed: _saving ? null : () => Navigator.of(context).pop(),
          child: Text(widget.againLabel),
        ),
      ];
}

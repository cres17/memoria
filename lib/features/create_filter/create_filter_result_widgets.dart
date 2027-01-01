part of 'create_filter_page.dart';

/// 고른 사진의 톤을 읽는 단계.
enum _AnalysisState { none, reading, ready, failed }

class _ControlPanel extends StatelessWidget {
  final List<Color> palette;
  final List<ToneTag> tags;
  final CameraLook? cameraLook;
  final _AnalysisState analysisState;
  final int outlierCount;
  final int unreadableCount;
  final String nextLabel;
  final String pickLabel;
  final VoidCallback onPick;
  final VoidCallback? onNext;

  const _ControlPanel({
    required this.palette,
    required this.tags,
    required this.cameraLook,
    required this.analysisState,
    required this.outlierCount,
    required this.unreadableCount,
    required this.nextLabel,
    required this.pickLabel,
    required this.onPick,
    required this.onNext,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      key: const ValueKey('create-filter-controls'),
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
      decoration: const BoxDecoration(
        color: AppColors.cloudWhite,
        border: Border(top: BorderSide(color: AppColors.oceanNavy)),
      ),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (analysisState != _AnalysisState.none) ...[
              _AnalysisSummary(
                state: analysisState,
                palette: palette,
                tags: tags,
                cameraLook: cameraLook,
                outlierCount: outlierCount,
                unreadableCount: unreadableCount,
              ),
              const SizedBox(height: 14),
            ],
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: onPick,
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                    ),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(pickLabel),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  flex: 2,
                  child: FilledButton.icon(
                    onPressed: onNext,
                    icon: const Icon(Icons.tune_rounded),
                    label: Text(nextLabel),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// 고른 사진에서 읽은 톤. 사진을 더 고르는 동안에도 자리를 지켜 화면이 들썩이지 않는다.
class _AnalysisSummary extends StatelessWidget {
  final _AnalysisState state;
  final List<Color> palette;
  final List<ToneTag> tags;
  final CameraLook? cameraLook;
  final int outlierCount;
  final int unreadableCount;

  const _AnalysisSummary({
    required this.state,
    required this.palette,
    required this.tags,
    required this.cameraLook,
    required this.outlierCount,
    required this.unreadableCount,
  });

  @override
  Widget build(BuildContext context) {
    final language = localeNotifier.value.languageCode;
    final english = language == 'en';
    final reading = state == _AnalysisState.reading;
    final failed = state == _AnalysisState.failed;
    // 처음 읽는 동안에는 결과가 들어올 자리만 비워 둔다.
    final waiting = palette.isEmpty;
    final colors = waiting ? List.filled(4, AppColors.cloudVeil) : palette;
    final labels = waiting
        ? [
            for (final length in const [8, 12, 10]) '\u00a0' * length
          ]
        : [for (final tag in tags) _toneLabel(tag, language)];
    return Container(
      key: const ValueKey('create-filter-analysis-summary'),
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.cloudSilk,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                failed
                    ? Icons.error_rounded
                    : reading
                        ? Icons.hourglass_top_rounded
                        : Icons.check_circle_rounded,
                size: 20,
                color: AppColors.oceanFoam,
              ),
              const SizedBox(width: 7),
              Expanded(
                child: Text(
                  S.get(switch (state) {
                    _AnalysisState.reading => 'create.analyzing',
                    _AnalysisState.failed => 'create.unreadable',
                    _ => 'create.analysis_done',
                  }),
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    color: AppColors.textPrimary,
                  ),
                ),
              ),
            ],
          ),
          if (!failed) ...[
            const SizedBox(height: 13),
            AnimatedOpacity(
              opacity: reading ? 0.45 : 1,
              duration: AppMotion.duration(context, AppMotion.panel),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: _AnalysisGroup(
                      key: const ValueKey('create-filter-palette-group'),
                      label: S.get('create.palette'),
                      child: Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          for (final color in colors) _ColorDot(color: color),
                        ],
                      ),
                    ),
                  ),
                  if (labels.isNotEmpty) ...[
                    Container(
                      width: 1,
                      height: 54,
                      margin: const EdgeInsets.symmetric(horizontal: 14),
                      color: AppColors.cloudVeil,
                    ),
                    Expanded(
                      flex: 2,
                      child: _AnalysisGroup(
                        key: const ValueKey('create-filter-style-group'),
                        label: S.get('create.detected'),
                        child: Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: [
                            if (cameraLook case final look? when !waiting)
                              _TagChip(
                                look.label,
                                key: const ValueKey('create-filter-camera'),
                                icon: Icons.photo_camera_rounded,
                              ),
                            for (final label in labels) _TagChip(label),
                          ],
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
          if (outlierCount > 0)
            _AnalysisNote(
              key: const ValueKey('create-filter-outlier-note'),
              english
                  ? '$outlierCount photo(s) have a different tone and will count less.'
                  : '사진 $outlierCount장은 톤이 달라 적게 반영해요.',
            ),
          if (unreadableCount > 0 && !failed)
            _AnalysisNote(
              key: const ValueKey('create-filter-unreadable-note'),
              english
                  ? '$unreadableCount photo(s) could not be opened and were left out.'
                  : '사진 $unreadableCount장은 열지 못해 빼고 읽었어요.',
            ),
        ],
      ),
    );
  }
}

class _AnalysisNote extends StatelessWidget {
  final String text;

  const _AnalysisNote(this.text, {super.key});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 12),
        child: Text(
          text,
          style: const TextStyle(
            fontSize: 13,
            height: 1.4,
            color: AppColors.textSecondary,
          ),
        ),
      );
}

class _AnalysisGroup extends StatelessWidget {
  final String label;
  final Widget child;

  const _AnalysisGroup({super.key, required this.label, required this.child});

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: const TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w500,
            color: AppColors.textSecondary,
          ),
        ),
        const SizedBox(height: 8),
        child,
      ],
    );
  }
}

class _ColorDot extends StatelessWidget {
  final Color color;
  const _ColorDot({required this.color});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 28,
      height: 28,
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(9),
        border: Border.all(color: Colors.white, width: 2),
        boxShadow: const [
          BoxShadow(
              color: Color(0x19000000), blurRadius: 5, offset: Offset(0, 2)),
        ],
      ),
    );
  }
}

class _TagChip extends StatelessWidget {
  final String label;
  final IconData? icon;
  const _TagChip(this.label, {super.key, this.icon});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: AppColors.cloudWhite,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: AppColors.oceanNavy),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 18, color: AppColors.oceanFoam),
            const SizedBox(width: 4),
          ],
          Flexible(
            child: Text(
              label,
              style: const TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w800,
                color: AppColors.textPrimary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

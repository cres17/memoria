part of 'tone_studio_page.dart';

class _StudioHeader extends StatelessWidget {
  final VoidCallback onBack;
  final VoidCallback onPickPhoto;

  const _StudioHeader({required this.onBack, required this.onPickPhoto});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 6, 12, 6),
      child: Row(
        children: [
          IconButton(
            tooltip: S.get('editor.go_back'),
            onPressed: onBack,
            icon: Icon(backIcon(), size: 21),
            color: AppColors.oceanFoam,
          ),
          const SizedBox(width: 2),
          Expanded(
            child: Text(
              S.get('tone.title'),
              style: const TextStyle(
                fontFamily: 'Domine',
                fontSize: 20,
                fontWeight: FontWeight.w700,
                color: AppColors.textPrimary,
              ),
            ),
          ),
          TextButton.icon(
            onPressed: onPickPhoto,
            icon: const Icon(Icons.photo_library_outlined, size: 18),
            label: Text(
              S.get('tone.my_photo'),
              style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
            ),
            style: TextButton.styleFrom(
              foregroundColor: AppColors.oceanFoam,
              minimumSize: const Size(48, 48),
            ),
          ),
        ],
      ),
    );
  }
}

class _TonePreview extends StatelessWidget {
  final ui.Image? original;
  final ui.Image? filtered;
  final bool showOriginal;
  final ValueChanged<bool> onCompare;

  const _TonePreview({
    required this.original,
    required this.filtered,
    required this.showOriginal,
    required this.onCompare,
  });

  @override
  Widget build(BuildContext context) {
    final image = showOriginal ? original : filtered ?? original;
    return Semantics(
      image: true,
      label: S.get('tone.preview'),
      hint: S.get('tone.hold'),
      child: Listener(
        onPointerDown: (_) => onCompare(true),
        onPointerUp: (_) => onCompare(false),
        onPointerCancel: (_) => onCompare(false),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(24),
          child: ColoredBox(
            color: const Color(0xFFE6EEE8),
            child: Stack(
              fit: StackFit.expand,
              children: [
                if (image != null)
                  RawImage(
                    image: image,
                    fit: BoxFit.cover,
                    filterQuality: FilterQuality.medium,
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
                        S.get(showOriginal ? 'tone.original' : 'tone.hold'),
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 12.5,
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

class _StudioPanel extends StatelessWidget {
  final List<String> referencePaths;
  final ReferenceTone tone;
  final int? lead;
  final ToneMix mix;
  final bool isMono;
  final ValueChanged<int> onToggleLead;
  final ValueChanged<ToneMix> onMix;
  final VoidCallback onCreate;

  const _StudioPanel({
    required this.referencePaths,
    required this.tone,
    required this.lead,
    required this.mix,
    required this.isMono,
    required this.onToggleLead,
    required this.onMix,
    required this.onCreate,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 14),
      decoration: const BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        boxShadow: [
          BoxShadow(
            color: Color(0x14032111),
            blurRadius: 24,
            offset: Offset(0, -8),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (referencePaths.length > 1) ...[
            Text(S.get('tone.lead_hint'), style: _captionStyle),
            const SizedBox(height: 8),
            SizedBox(
              height: 60,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: referencePaths.length,
                separatorBuilder: (_, __) => const SizedBox(width: 10),
                itemBuilder: (_, index) => _ReferenceTile(
                  key: ValueKey('tone-reference-$index'),
                  path: referencePaths[index],
                  share: tone.weights[index],
                  selected: lead == index,
                  onTap: () => onToggleLead(index),
                ),
              ),
            ),
            const SizedBox(height: 14),
          ],
          _LevelChips(mix: mix, onMix: onMix),
          const SizedBox(height: 8),
          _MixSlider(
            id: 'light',
            label: S.get('tone.light'),
            value: mix.light,
            onChanged: (value) => onMix(mix.copyWith(light: value)),
          ),
          if (!isMono || tone.isTintedMonochrome)
            _MixSlider(
              id: 'color',
              label: S.get('tone.color'),
              value: mix.color,
              onChanged: (value) => onMix(mix.copyWith(color: value)),
            ),
          _MixSlider(
            id: 'saturation',
            label: S.get(isMono ? 'tone.mono' : 'tone.saturation'),
            // 흑백 사진에서는 색을 다 뺀 것이 끝이라 100%까지만 움직인다.
            max: isMono ? 1 : ToneMix.max,
            value: mix.saturation,
            onChanged: (value) => onMix(mix.copyWith(saturation: value)),
          ),
          const SizedBox(height: 10),
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              onPressed: onCreate,
              child: Text(S.get('create.btn_save')),
            ),
          ),
        ],
      ),
    );
  }
}

const _captionStyle = TextStyle(
  fontSize: 13,
  height: 1.35,
  color: AppColors.textSecondary,
);

class _ReferenceTile extends StatelessWidget {
  final String path;
  final double share;
  final bool selected;
  final VoidCallback onTap;

  const _ReferenceTile({
    super.key,
    required this.path,
    required this.share,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final percent = '${(share * 100).round()}%';
    return Semantics(
      button: true,
      selected: selected,
      label: '${S.get('tone.reference')} $percent',
      excludeSemantics: true,
      child: GestureDetector(
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          width: 60,
          padding: EdgeInsets.all(selected ? 3 : 0),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: selected
                ? Border.all(color: AppColors.oceanFoam, width: 2)
                : null,
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(selected ? 11 : 16),
            child: Stack(
              fit: StackFit.expand,
              children: [
                Image.file(File(path), fit: BoxFit.cover, cacheWidth: 180),
                Align(
                  alignment: Alignment.bottomCenter,
                  child: Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(vertical: 2),
                    color: Colors.black.withValues(alpha: 0.5),
                    child: Text(
                      percent,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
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

class _LevelChips extends StatelessWidget {
  final ToneMix mix;
  final ValueChanged<ToneMix> onMix;

  const _LevelChips({required this.mix, required this.onMix});

  static const _levels = <(String, double)>[
    ('tone.level_soft', 0.5),
    ('tone.level_default', 1),
    ('tone.level_strong', 1.5),
    ('tone.level_full', 2),
  ];

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        for (final (index, (label, amount)) in _levels.indexed) ...[
          if (index > 0) const SizedBox(width: 8),
          Expanded(
            child: _LevelChip(
              label: S.get(label),
              selected: mix == ToneMix.all(amount),
              onTap: () {
                hapticLight();
                onMix(ToneMix.all(amount));
              },
            ),
          ),
        ],
      ],
    );
  }
}

class _LevelChip extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _LevelChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      excludeSemantics: true,
      child: Material(
        color: selected ? AppColors.oceanFoam : const Color(0xFFEDF5EF),
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(14),
          child: SizedBox(
            height: 44,
            child: Center(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    label,
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                      color: selected ? Colors.white : AppColors.oceanFoam,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _MixSlider extends StatelessWidget {
  final String id;
  final String label;
  final double value;
  final double max;
  final ValueChanged<double> onChanged;

  const _MixSlider({
    required this.id,
    required this.label,
    required this.value,
    required this.onChanged,
    this.max = ToneMix.max,
  });

  @override
  Widget build(BuildContext context) {
    final shown = value.clamp(0.0, max);
    final percent = '${(shown * 100).round()}%';
    return Row(
      children: [
        SizedBox(
          width: 74,
          child: Text(
            label,
            style: const TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w600,
              color: AppColors.textPrimary,
            ),
          ),
        ),
        Expanded(
          child: SliderTheme(
            data: SliderTheme.of(context).copyWith(
              trackHeight: 4,
              activeTrackColor: AppColors.oceanFoam,
              inactiveTrackColor: const Color(0xFFDCE9DF),
              thumbColor: AppColors.oceanFoam,
              overlayShape: const RoundSliderOverlayShape(overlayRadius: 20),
            ),
            child: Slider(
              key: ValueKey('tone-slider-$id'),
              value: shown,
              max: max,
              label: percent,
              semanticFormatterCallback: (_) => '$label $percent',
              onChanged: onChanged,
            ),
          ),
        ),
        SizedBox(
          width: 46,
          child: Text(
            percent,
            textAlign: TextAlign.end,
            style: const TextStyle(
              fontSize: 13,
              fontFeatures: [ui.FontFeature.tabularFigures()],
              color: AppColors.textSecondary,
            ),
          ),
        ),
      ],
    );
  }
}

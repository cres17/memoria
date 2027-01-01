part of 'tone_studio_page.dart';

// 톤 맞추기 화면의 아래쪽: 담는 정도, 사진마다의 쓰임, 직접 조절.

/// 탭을 바꿔도 위의 사진이 들썩이지 않게 높이를 같게 둔다.
const double _panelHeight = 262;

class _StudioPanel extends StatelessWidget {
  final _StudioTab tab;
  final ValueChanged<_StudioTab> onTab;
  final ReferenceTone tone;
  final ToneMix mix;
  final bool isMono;
  final ValueChanged<ToneMix> onMix;
  final List<String> referencePaths;
  final List<ReferenceRole> roles;
  final int referenceIndex;
  final ValueChanged<int> onReference;
  final ValueChanged<ReferenceRole> onRole;
  final String saveLabel;
  final VoidCallback onSave;

  const _StudioPanel({
    required this.tab,
    required this.onTab,
    required this.tone,
    required this.mix,
    required this.isMono,
    required this.onMix,
    required this.referencePaths,
    required this.roles,
    required this.referenceIndex,
    required this.onReference,
    required this.onRole,
    required this.saveLabel,
    required this.onSave,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
      decoration: const BoxDecoration(
        color: AppColors.cloudWhite,
        border: Border(top: BorderSide(color: AppColors.oceanNavy)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _Tabs(
            tabs: [
              (_StudioTab.amount, S.get('tone.tab_amount')),
              if (referencePaths.length > 1)
                (_StudioTab.photos, S.get('tone.tab_photos')),
              (_StudioTab.adjust, S.get('tone.tab_adjust')),
            ],
            selected: tab,
            onTab: onTab,
          ),
          const SizedBox(height: 10),
          SizedBox(
            height: _panelHeight,
            child: SingleChildScrollView(
              child: switch (tab) {
                _StudioTab.amount => _AmountControls(
                    look: tone.recordedLook,
                    mix: mix,
                    onMix: onMix,
                    isMono: isMono,
                    showsColor: !isMono || tone.isTintedMonochrome,
                    showsTexture: tone.texture != null,
                  ),
                _StudioTab.photos => _RoleControls(
                    paths: referencePaths,
                    shares: tone.weights,
                    roles: roles,
                    index: referenceIndex,
                    onReference: onReference,
                    onRole: onRole,
                  ),
                _StudioTab.adjust => _AdjustControls(mix: mix, onMix: onMix),
              },
            ),
          ),
          const SizedBox(height: 10),
          SizedBox(
            width: double.infinity,
            child: FilledButton(onPressed: onSave, child: Text(saveLabel)),
          ),
        ],
      ),
    );
  }
}

class _Tabs extends StatelessWidget {
  final List<(_StudioTab, String)> tabs;
  final _StudioTab selected;
  final ValueChanged<_StudioTab> onTab;

  const _Tabs({
    required this.tabs,
    required this.selected,
    required this.onTab,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: AppColors.mintSoft,
        borderRadius: BorderRadius.circular(13),
      ),
      child: Row(
        children: [
          for (final (tab, label) in tabs)
            Expanded(child: _segment(label, tab == selected, () => onTab(tab))),
        ],
      ),
    );
  }

  Widget _segment(String label, bool active, VoidCallback onTap) {
    return Semantics(
      button: true,
      selected: active,
      label: label,
      excludeSemantics: true,
      child: Material(
        color: active ? AppColors.cloudWhite : Colors.transparent,
        elevation: active ? 1 : 0,
        shadowColor: const Color(0x40000000),
        borderRadius: BorderRadius.circular(10),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(10),
          child: SizedBox(
            height: 42,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  label,
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: active ? FontWeight.w800 : FontWeight.w500,
                    color: AppColors.textPrimary,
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

/// 참조 사진의 톤을 얼마나 담을지. 맨 위 막대가 아래 세 가지를 한꺼번에 움직인다.
class _AmountControls extends StatelessWidget {
  /// 참조 사진의 원본에 적힌 카메라 톤. 없으면 null이다.
  final CameraLook? look;

  final ToneMix mix;
  final ValueChanged<ToneMix> onMix;
  final bool isMono;
  final bool showsColor;
  final bool showsTexture;

  const _AmountControls({
    required this.look,
    required this.mix,
    required this.onMix,
    required this.isMono,
    required this.showsColor,
    required this.showsTexture,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        _LevelSlider(
          id: 'level',
          label: S.get('tone.level'),
          value: (mix.light + mix.color + mix.saturation) / 3,
          onChanged: (value) =>
              onMix(mix.withLevel(value, toneOnly: mix.toneOnly)),
        ),
        const Divider(height: 9),
        _LevelSlider(
          id: 'light',
          label: S.get('tone.light'),
          value: mix.light,
          onChanged: (value) => onMix(mix.copyWith(light: value)),
        ),
        if (showsColor)
          _LevelSlider(
            id: 'color',
            label: S.get('tone.color'),
            value: mix.color,
            onChanged: (value) => onMix(mix.copyWith(color: value)),
          ),
        _LevelSlider(
          id: 'saturation',
          label: S.get(isMono ? 'tone.mono' : 'tone.saturation'),
          // 흑백 사진에서는 색을 다 뺀 것이 끝이라 100%까지만 움직인다.
          max: isMono ? 1 : ToneMix.max,
          value: mix.saturation,
          onChanged: (value) => onMix(mix.copyWith(saturation: value)),
        ),
        if (showsTexture)
          _LevelSlider(
            id: 'texture',
            label: S.get('tone.texture'),
            value: mix.texture,
            onChanged: (value) => onMix(mix.copyWith(texture: value)),
          ),
        _ToneOnlySwitch(
          hint: switch (look) {
            CameraLook.standard => S.get('tone.hint_standard'),
            final look? =>
              S.get('tone.hint_recorded').replaceAll('{look}', look.label),
            null => S.get('tone.hint_tone'),
          },
          value: mix.toneOnly,
          onChanged: (value) {
            hapticLight();
            onMix(mix.copyWith(toneOnly: value));
          },
        ),
      ],
    );
  }
}

/// 사진 속 물건의 색은 빼고 톤만 담을지 정하는 스위치.
class _ToneOnlySwitch extends StatelessWidget {
  final String hint;
  final bool value;
  final ValueChanged<bool> onChanged;

  const _ToneOnlySwitch({
    required this.hint,
    required this.value,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return MergeSemantics(
      child: InkWell(
        onTap: () => onChanged(!value),
        child: Row(
          children: [
            Text(
              S.get('tone.tone_only'),
              style: const TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w600,
                color: AppColors.textPrimary,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                hint,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 15,
                  height: 1.2,
                  color: AppColors.textSecondary,
                ),
              ),
            ),
            Switch(
              key: const ValueKey('tone-only'),
              value: value,
              activeTrackColor: AppColors.oceanFoam,
              onChanged: onChanged,
            ),
          ],
        ),
      ),
    );
  }
}

/// 참조 사진마다 무엇을 가져올지.
class _RoleControls extends StatelessWidget {
  static const _choices = <(ReferenceRole, String)>[
    (ReferenceRole.even, 'tone.role_even'),
    (ReferenceRole.lead, 'tone.role_lead'),
    (ReferenceRole.lightOnly, 'tone.role_light'),
    (ReferenceRole.colorOnly, 'tone.role_color'),
    (ReferenceRole.off, 'tone.role_off'),
  ];

  final List<String> paths;
  final List<double> shares;
  final List<ReferenceRole> roles;
  final int index;
  final ValueChanged<int> onReference;
  final ValueChanged<ReferenceRole> onRole;

  const _RoleControls({
    required this.paths,
    required this.shares,
    required this.roles,
    required this.index,
    required this.onReference,
    required this.onRole,
  });

  String _label(int i) => switch (roles[i]) {
        ReferenceRole.lightOnly => S.get('tone.role_light'),
        ReferenceRole.colorOnly => S.get('tone.role_color'),
        ReferenceRole.off => S.get('tone.role_off'),
        _ => '${(shares[i] * 100).round()}%',
      };

  @override
  Widget build(BuildContext context) {
    // 마지막 한 장까지 빼면 담을 톤이 없다.
    final isLast =
        roles.where((role) => role != ReferenceRole.off).length == 1 &&
            roles[index] != ReferenceRole.off;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          height: 78,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: paths.length,
            separatorBuilder: (_, __) => const SizedBox(width: 10),
            itemBuilder: (_, i) => _PhotoTile(
              key: ValueKey('tone-reference-$i'),
              size: 78,
              label: '${S.get('tone.reference')} ${i + 1}, ${_label(i)}',
              selected: i == index,
              onTap: () => onReference(i),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  Opacity(
                    opacity: roles[i] == ReferenceRole.off ? 0.3 : 1,
                    child: Image.file(
                      File(paths[i]),
                      fit: BoxFit.cover,
                      cacheWidth: 240,
                      errorBuilder: (_, __, ___) => const SizedBox.shrink(),
                    ),
                  ),
                  Align(
                    alignment: Alignment.bottomCenter,
                    child: Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(vertical: 3),
                      color: Colors.black.withValues(alpha: 0.5),
                      child: Text(
                        _label(i),
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 13,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: 10),
        Text(
          S.get('tone.role_hint'),
          style: const TextStyle(
            fontSize: 15,
            height: 1.35,
            color: AppColors.textSecondary,
          ),
        ),
        const SizedBox(height: 10),
        _ChoiceRow(choices: [
          for (final (role, label) in _choices)
            _Choice(
              label: S.get(label),
              selected: roles[index] == role,
              onTap: role == ReferenceRole.off && isLast
                  ? null
                  : () => onRole(role),
            ),
        ]),
      ],
    );
  }
}

/// 담은 톤 위에서 더 만지는 값.
class _AdjustControls extends StatelessWidget {
  final ToneMix mix;
  final ValueChanged<ToneMix> onMix;

  const _AdjustControls({required this.mix, required this.onMix});

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        SizedBox(
          height: 44,
          child: Row(
            children: [
              Expanded(
                child: Text(
                  S.get('tone.adjust_hint'),
                  style: const TextStyle(
                    fontSize: 15,
                    height: 1.3,
                    color: AppColors.textSecondary,
                  ),
                ),
              ),
              TextButton(
                onPressed: mix.isAdjusted
                    ? () {
                        hapticLight();
                        onMix(mix.copyWith(
                            brightness: 0, contrast: 0, warmth: 0));
                      }
                    : null,
                style: TextButton.styleFrom(
                    foregroundColor: AppColors.oceanFoam,
                    minimumSize: const Size(48, 44)),
                child: Text(S.get('tone.reset')),
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        for (final (id, value, change) in [
          (
            'brightness',
            mix.brightness,
            (double v) => mix.copyWith(brightness: v)
          ),
          ('contrast', mix.contrast, (double v) => mix.copyWith(contrast: v)),
          ('warmth', mix.warmth, (double v) => mix.copyWith(warmth: v)),
        ])
          _BalanceSlider(
            id: id,
            label: S.get('tone.$id'),
            value: value,
            onChanged: (v) => onMix(change(v)),
          ),
      ],
    );
  }
}

class _Choice {
  final String label;
  final bool selected;

  /// 고를 수 없으면 null이다.
  final VoidCallback? onTap;

  const _Choice({
    required this.label,
    required this.selected,
    required this.onTap,
  });
}

/// 하나만 고르는 버튼 줄.
class _ChoiceRow extends StatelessWidget {
  final List<_Choice> choices;

  const _ChoiceRow({required this.choices});

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        for (final (index, choice) in choices.indexed) ...[
          if (index > 0) const SizedBox(width: 6),
          Expanded(child: _button(choice)),
        ],
      ],
    );
  }

  Widget _button(_Choice choice) {
    final color = choice.selected
        ? Colors.white
        : AppColors.textPrimary
            .withValues(alpha: choice.onTap == null ? 0.35 : 1);
    return Semantics(
      button: true,
      enabled: choice.onTap != null,
      selected: choice.selected,
      label: choice.label,
      excludeSemantics: true,
      child: Material(
        color: choice.selected ? AppColors.oceanFoam : AppColors.mintSoft,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          onTap: choice.onTap,
          borderRadius: BorderRadius.circular(14),
          child: SizedBox(
            height: 46,
            child: Center(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    choice.label,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                      color: color,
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

/// 0%에서 시작하는 슬라이더. 잰 그대로인 100% 근처에서는 100%에 붙는다.
class _LevelSlider extends StatelessWidget {
  static const double _snap = 0.04;

  final String id;
  final String label;
  final double value;
  final double max;
  final ValueChanged<double> onChanged;

  const _LevelSlider({
    required this.id,
    required this.label,
    required this.value,
    required this.onChanged,
    this.max = ToneMix.max,
  });

  @override
  Widget build(BuildContext context) {
    final shown = value.clamp(0.0, max);
    return _SliderRow(
      id: id,
      label: label,
      reading: '${(shown * 100).round()}%',
      value: shown,
      max: max,
      onChanged: (next) => onChanged((next - 1).abs() < _snap ? 1 : next),
    );
  }
}

/// 가운데가 0인 슬라이더. 가운데 근처에서는 0에 붙는다.
class _BalanceSlider extends StatelessWidget {
  static const double _snap = 0.05;

  final String id;
  final String label;
  final double value;
  final ValueChanged<double> onChanged;

  const _BalanceSlider({
    required this.id,
    required this.label,
    required this.value,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final percent = (value * 100).round();
    return _SliderRow(
      id: id,
      label: label,
      reading: percent > 0 ? '+$percent' : '$percent',
      value: value,
      min: -1,
      track: const _CenteredTrack(),
      onChanged: (next) => onChanged(next.abs() < _snap ? 0 : next),
    );
  }
}

class _SliderRow extends StatelessWidget {
  final String id;
  final String label;
  final String reading;
  final double value;
  final double min;
  final double max;
  final SliderTrackShape? track;
  final ValueChanged<double> onChanged;

  const _SliderRow({
    required this.id,
    required this.label,
    required this.reading,
    required this.value,
    required this.onChanged,
    this.min = 0,
    this.max = 1,
    this.track,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 41,
      child: Row(
        children: [
          SizedBox(
            width: 74,
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w600,
                color: AppColors.textPrimary,
              ),
            ),
          ),
          Expanded(
            child: SliderTheme(
              data: SliderTheme.of(context).copyWith(
                trackHeight: 5,
                trackShape: track,
                activeTrackColor: AppColors.oceanFoam,
                inactiveTrackColor: AppColors.oceanNavy,
                overlayShape: const RoundSliderOverlayShape(overlayRadius: 20),
              ),
              child: Slider(
                key: ValueKey('tone-slider-$id'),
                value: value,
                min: min,
                max: max,
                semanticFormatterCallback: (_) => '$label $reading',
                onChanged: onChanged,
              ),
            ),
          ),
          SizedBox(
            width: 46,
            child: Text(
              reading,
              textAlign: TextAlign.end,
              style: const TextStyle(
                fontSize: 15,
                fontFeatures: [ui.FontFeature.tabularFigures()],
                color: AppColors.textSecondary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 가운데에서 손잡이까지만 색을 칠하는 트랙.
class _CenteredTrack extends SliderTrackShape with BaseSliderTrackShape {
  const _CenteredTrack();

  @override
  void paint(
    PaintingContext context,
    Offset offset, {
    required RenderBox parentBox,
    required SliderThemeData sliderTheme,
    required Animation<double> enableAnimation,
    required Offset thumbCenter,
    Offset? secondaryOffset,
    bool isEnabled = false,
    bool isDiscrete = false,
    required TextDirection textDirection,
  }) {
    final rect = getPreferredRect(
      parentBox: parentBox,
      offset: offset,
      sliderTheme: sliderTheme,
      isEnabled: isEnabled,
      isDiscrete: isDiscrete,
    );
    final radius = Radius.circular(rect.height / 2);
    final center = rect.center.dx;
    void fill(double left, double right, Color? color) {
      context.canvas.drawRRect(
        RRect.fromLTRBR(left, rect.top, right, rect.bottom, radius),
        Paint()..color = color ?? AppColors.oceanFoam,
      );
    }

    fill(rect.left, rect.right, sliderTheme.inactiveTrackColor);
    fill(math.min(center, thumbCenter.dx), math.max(center, thumbCenter.dx),
        sliderTheme.activeTrackColor);
    context.canvas.drawCircle(Offset(center, rect.center.dy), rect.height,
        Paint()..color = sliderTheme.activeTrackColor ?? AppColors.oceanFoam);
  }
}

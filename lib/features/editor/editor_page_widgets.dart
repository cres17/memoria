part of 'editor_page.dart';

/// 그림만 있는 단추. 동그란 바탕으로 눌리는 것임을 보이고, 눌리는 자리는 48×48이다.
class _EditorIconButton extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;
  final bool enabled;

  /// 이 줄에서 하나뿐인 마무리 단추. 주황 바탕으로 눈에 띄게 한다.
  final bool primary;

  const _EditorIconButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onTap,
    this.enabled = true,
    this.primary = false,
  });

  /// 보이는 동그라미의 지름.
  static const double face = 42;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      enabled: enabled,
      label: tooltip,
      excludeSemantics: true,
      onTap: enabled ? onTap : null,
      child: IconButton(
        tooltip: tooltip,
        constraints: const BoxConstraints.tightFor(width: 48, height: 48),
        padding: EdgeInsets.zero,
        iconSize: 24,
        color: primary ? EditorColors.onAccent : EditorColors.text,
        // 쓸 수 없을 때도 자리는 지키되, 눌리지 않는 것이 보이게 흐리게 둔다.
        disabledColor: const Color(0xFF8A837E),
        onPressed: enabled ? onTap : null,
        icon: Container(
          width: face,
          height: face,
          decoration: BoxDecoration(
            color: primary
                ? EditorColors.accent
                : enabled
                    ? EditorColors.control
                    : Colors.transparent,
            shape: BoxShape.circle,
          ),
          child: Icon(icon),
        ),
      ),
    );
  }
}

/// 편집을 마치는 단추. 이 화면에서 하나뿐인 주황 바탕의 글자 단추다.
class _SaveButton extends StatelessWidget {
  final VoidCallback onTap;

  const _SaveButton({required this.onTap});

  @override
  Widget build(BuildContext context) {
    final label = S.get('editor.save_to_photos');
    return Tooltip(
      message: label,
      excludeFromSemantics: true,
      child: Pressable(
        label: label,
        onTap: onTap,
        child: SizedBox(
          width: 64,
          height: 48,
          child: Center(
            child: Container(
              height: _EditorIconButton.face,
              alignment: Alignment.center,
              padding: const EdgeInsets.symmetric(horizontal: 10),
              decoration: BoxDecoration(
                color: EditorColors.accent,
                borderRadius: BorderRadius.circular(21),
              ),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  S.get('editor.save'),
                  style: const TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                    color: EditorColors.onAccent,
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

/// 색을 그대로 보여 주는 동그란 선택 단추.
class _ColorDot extends StatelessWidget {
  final Color color;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _ColorDot({
    required this.color,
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
      onTap: onTap,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () {
          hapticLight();
          onTap();
        },
        child: SizedBox(
          width: 44,
          height: 44,
          child: Center(
            // 검은 점을 골라도 테두리가 보이도록 점과 테두리 사이를 띄운다.
            child: Container(
              width: 34,
              height: 34,
              padding: const EdgeInsets.all(3),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(
                  color: selected ? EditorColors.accent : Colors.transparent,
                  width: 2,
                ),
              ),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: color,
                  border: Border.all(color: EditorColors.line),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// ── White Balance 프리셋 버튼 행 ──────────────────────────

class _WbPresetRow extends StatelessWidget {
  final ValueChanged<WhiteBalancePreset> onSelect;
  const _WbPresetRow({required this.onSelect});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: EditorChip.height,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        children: [
          for (final preset in WhiteBalancePreset.values)
            EditorChip(
              label: S.get(preset.l10nKey),
              selected: false,
              onTap: () => onSelect(preset),
            ),
        ],
      ),
    );
  }
}

class _SubTabBtn extends StatelessWidget {
  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;

  const _SubTabBtn({
    required this.label,
    required this.icon,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: AppMotion.duration(context, AppMotion.panel),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
        decoration: BoxDecoration(
          color: selected ? EditorColors.accent : EditorColors.control,
          borderRadius: BorderRadius.circular(20),
        ),
        child: Row(
          children: [
            Icon(icon,
                size: 14,
                color: selected ? EditorColors.onAccent : EditorColors.text),
            const SizedBox(width: 5),
            Text(
              label,
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w600,
                color: selected ? EditorColors.onAccent : EditorColors.text,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ── Phase 4: 아티스틱 이펙트 패널 ────────────────────────

class _EffectsPanel extends StatelessWidget {
  final String? imagePath;
  final ArtisticEffect selected;
  final double strength;
  final String? forceGroup;
  final ValueChanged<ArtisticEffect> onEffect;
  final ValueChanged<double> onStrength;

  const _EffectsPanel({
    required this.imagePath,
    required this.selected,
    required this.strength,
    this.forceGroup,
    required this.onEffect,
    required this.onStrength,
  });

  static const _groups = [
    _EffectGroup('effect.none', [ArtisticEffect.none]),
    _EffectGroup('effect.film', [
      ArtisticEffect.grain,
      ArtisticEffect.grainyFilm,
      ArtisticEffect.vintage,
      ArtisticEffect.retrolux
    ]),
    _EffectGroup('effect.drama', [
      ArtisticEffect.drama1,
      ArtisticEffect.drama2,
      ArtisticEffect.dramaBright1,
      ArtisticEffect.dramaBright2,
      ArtisticEffect.dramaDark1,
      ArtisticEffect.dramaDark2
    ]),
    _EffectGroup('HDR', [
      ArtisticEffect.hdrFine,
      ArtisticEffect.hdrNature,
      ArtisticEffect.hdrPeople,
      ArtisticEffect.hdrStrong
    ]),
    _EffectGroup(
        'effect.other', [ArtisticEffect.glamourGlow, ArtisticEffect.grunge]),
  ];

  @override
  Widget build(BuildContext context) {
    final groups = forceGroup != null
        ? _groups.where((g) => g.label == forceGroup).toList()
        : _groups;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // 이펙트 선택 스크롤 행
        SizedBox(
          height: 88,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            itemCount: groups.fold(0, (s, g) => s + g.effects.length) +
                groups.length -
                1, // separators
            separatorBuilder: (_, i) => const SizedBox(width: 12),
            itemBuilder: (context, flatIdx) {
              // flatten groups with separators
              int pos = 0;
              for (int g = 0; g < groups.length; g++) {
                if (g > 0) {
                  if (pos == flatIdx) {
                    return _GroupDivider(label: S.get(groups[g].label));
                  }
                  pos++;
                }
                for (final e in groups[g].effects) {
                  if (pos == flatIdx) {
                    return _EffectChip(
                      imagePath: imagePath,
                      effect: e,
                      selected: e == selected,
                      onTap: () {
                        hapticLight();
                        onEffect(e);
                      },
                    );
                  }
                  pos++;
                }
              }
              return const SizedBox.shrink();
            },
          ),
        ),
        // 강도 슬라이더 (none이면 숨김)
        if (selected != ArtisticEffect.none) ...[
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: EditorSlider(
              label: S.get('editor.effect_strength'),
              value: strength,
              min: 0,
              max: 1,
              neutral: 1,
              format: EditorSlider.percent,
              onChanged: onStrength,
            ),
          ),
        ],
      ],
    );
  }
}

class _EffectGroup {
  final String label;
  final List<ArtisticEffect> effects;
  const _EffectGroup(this.label, this.effects);
}

class _GroupDivider extends StatelessWidget {
  final String label;
  const _GroupDivider({required this.label});

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Container(width: 1.5, height: 32, color: EditorColors.line),
        const SizedBox(height: 4),
        Text(
          label,
          style: const TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.bold,
            color: EditorColors.textDim,
          ),
        ),
      ],
    );
  }
}

class _EffectChip extends StatefulWidget {
  final String? imagePath;
  final ArtisticEffect effect;
  final bool selected;
  final VoidCallback onTap;

  const _EffectChip(
      {required this.imagePath,
      required this.effect,
      required this.selected,
      required this.onTap});

  @override
  State<_EffectChip> createState() => _EffectChipState();
}

class _EffectChipState extends State<_EffectChip> {
  static final Map<String, Future<Uint8List?>> _thumbnailJobs = {};
  static final Map<String, Future<img.Image?>> _sourceProxyJobs = {};

  static Future<img.Image?> _sourceProxy(String imagePath) =>
      _sourceProxyJobs.putIfAbsent(
        imagePath,
        () async {
          try {
            final bytes = await File(imagePath).readAsBytes();
            final decoded = decodePhoto(bytes);
            if (decoded == null) return null;
            return img.copyResize(
              decoded,
              width: 112,
              height: 72,
              interpolation: img.Interpolation.linear,
            );
          } catch (error, stackTrace) {
            ErrorLogger.log(
              'Effect thumbnail source could not be decoded',
              error.runtimeType,
              stackTrace,
            );
            return null;
          }
        },
      );

  Future<Uint8List?> _thumbnail() {
    final imagePath = widget.imagePath;
    if (imagePath == null) return Future.value(null);
    final key = '$imagePath|${widget.effect.name}';
    return _thumbnailJobs.putIfAbsent(
      key,
      () async {
        try {
          final proxy = await _sourceProxy(imagePath);
          if (proxy == null) return null;
          final rendered = widget.effect == ArtisticEffect.none
              ? proxy
              : await applyArtisticEffect(proxy, widget.effect);
          return Uint8List.fromList(img.encodeJpg(rendered, quality: 82));
        } catch (error, stackTrace) {
          ErrorLogger.log(
            'Effect thumbnail rendering failed',
            error.runtimeType,
            stackTrace,
          );
          return null;
        }
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: widget.onTap,
      child: AnimatedContainer(
        duration: AppMotion.duration(context, AppMotion.panel),
        width: 96,
        decoration: BoxDecoration(
          color: EditorColors.control,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: widget.selected ? EditorColors.accent : Colors.transparent,
            width: 2,
          ),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 4, 4, 2),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(7),
                child: SizedBox(
                  width: 84,
                  height: 50,
                  child: FutureBuilder<Uint8List?>(
                    future: _thumbnail(),
                    builder: (context, snapshot) {
                      final bytes = snapshot.data;
                      if (bytes != null) {
                        return Image.memory(
                          bytes,
                          fit: BoxFit.cover,
                          filterQuality: FilterQuality.low,
                          gaplessPlayback: true,
                        );
                      }
                      return Container(
                        color: EditorColors.control,
                        alignment: Alignment.center,
                        child:
                            snapshot.connectionState == ConnectionState.waiting
                                ? const SizedBox(
                                    width: 14,
                                    height: 14,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 1.6,
                                      color: EditorColors.accent,
                                    ),
                                  )
                                : Icon(
                                    _iconFor(widget.effect),
                                    size: 20,
                                    color: EditorColors.accent,
                                  ),
                      );
                    },
                  ),
                ),
              ),
            ),
            Text(
              S.get(widget.effect.l10nKey),
              textAlign: TextAlign.center,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 13,
                height: 1.1,
                fontWeight: widget.selected ? FontWeight.bold : FontWeight.w600,
                color:
                    widget.selected ? EditorColors.accent : EditorColors.text,
              ),
            ),
          ],
        ),
      ),
    );
  }

  IconData _iconFor(ArtisticEffect e) {
    switch (e) {
      case ArtisticEffect.none:
        return Icons.block_rounded;
      case ArtisticEffect.grain:
      case ArtisticEffect.grainyFilm:
        return Icons.grain_rounded;
      case ArtisticEffect.vintage:
      case ArtisticEffect.retrolux:
        return Icons.camera_rounded;
      case ArtisticEffect.drama1:
      case ArtisticEffect.drama2:
      case ArtisticEffect.dramaBright1:
      case ArtisticEffect.dramaBright2:
      case ArtisticEffect.dramaDark1:
      case ArtisticEffect.dramaDark2:
        return Icons.contrast_rounded;
      case ArtisticEffect.hdrFine:
      case ArtisticEffect.hdrNature:
      case ArtisticEffect.hdrPeople:
      case ArtisticEffect.hdrStrong:
        return Icons.hdr_on_rounded;
      case ArtisticEffect.glamourGlow:
        return Icons.light_mode_rounded;
      case ArtisticEffect.grunge:
        return Icons.texture_rounded;
    }
  }
}

// ── 탭 플레이스홀더 (Phase 5~9 도구용 자리 표시) ──────────

// ── Portrait Panel ────────────────────────────────────────

class _PortraitPanel extends StatelessWidget {
  final double smooth, spotlight, skinStrength;
  final SkinTone skinTone;
  final ValueChanged<double> onSmooth, onSpotlight, onSkinStrength;
  final ValueChanged<SkinTone> onSkinTone;

  const _PortraitPanel({
    required this.smooth,
    required this.spotlight,
    required this.skinTone,
    required this.skinStrength,
    required this.onSmooth,
    required this.onSpotlight,
    required this.onSkinTone,
    required this.onSkinStrength,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _portraitModelStatus(),
        _row(S.get('editor.portrait_smooth'), smooth, 0, 100, onSmooth),
        _row(S.get('editor.portrait_brighten'), spotlight, 0, 100, onSpotlight),
        SizedBox(
          height: EditorChip.height,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            children: [
              for (final tone in SkinTone.values)
                EditorChip(
                  label: S.get('skin.${tone.name}'),
                  selected: tone == skinTone,
                  onTap: () => onSkinTone(tone),
                ),
            ],
          ),
        ),
        if (skinTone != SkinTone.none)
          _row(S.get('editor.portrait_tone_strength'), skinStrength, 0, 100,
              onSkinStrength),
      ],
    );
  }

  Widget _portraitModelStatus() {
    return AnimatedBuilder(
      animation: AiManager.instance,
      builder: (context, _) {
        final state = AiManager.instance.stateOf(kModelSelfie.key);
        final isReady = state.status == ModelStatus.ready;
        final isLoading = state.status == ModelStatus.downloading;
        final message = isReady
            ? S.get('editor.portrait_on_device')
            : isLoading
                ? S
                    .get('editor.portrait_preparing')
                    .replaceAll('{n}', '${(state.progress * 100).round()}')
                : S.get('editor.portrait_unavailable');
        return Container(
          margin: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
          decoration: BoxDecoration(
            color: EditorColors.control,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Row(
            children: [
              if (isLoading) ...[
                const SizedBox(
                  width: 14,
                  height: 14,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
                const SizedBox(width: 8),
              ],
              Expanded(
                child: Text(
                  message,
                  style: const TextStyle(
                    fontSize: 13,
                    height: 1.35,
                    color: EditorColors.textDim,
                  ),
                ),
              ),
              if (!isReady && !isLoading)
                TextButton(
                  onPressed: () =>
                      unawaited(AiManager.instance.preload(kModelSelfie)),
                  child: Text(S.get('editor.retry')),
                ),
            ],
          ),
        );
      },
    );
  }

  Widget _row(String label, double value, double min, double max,
      ValueChanged<double> onChange) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: EditorSlider(
        label: label,
        value: value,
        min: min,
        max: max,
        onChanged: onChange,
      ),
    );
  }
}

// ── Creative Panel ────────────────────────────────────────

// frame asset list (small thumbnails)
const _frameAssets = [
  'assets/frames/hp_frame_00_overlay.png',
  'assets/frames/hp_frame_01_overlay.png',
  'assets/frames/hp_frame_02_overlay.png',
  'assets/frames/hp_frame_03_overlay.png',
  'assets/frames/hp_frame_04_overlay.png',
  'assets/frames/hp_frame_05_overlay.png',
  'assets/frames/hp_frame_06_overlay.png',
  'assets/frames/hp_frame_07_overlay.png',
  'assets/frames/hp_frame_08_overlay.png',
  'assets/frames/hp_frame_09_overlay.png',
  'assets/frames/hp_frame_10_overlay.png',
  'assets/frames/hp_frame_11_overlay.png',
  'assets/frames/hp_frame_12_overlay.png',
];

enum _CreativeSubTab { doubleExposure, frame, text }

class _CreativePanel extends StatefulWidget {
  final _CreativeSubTab? forceTab;
  final String? blendImagePath;
  final bm.BlendMode blendMode;
  final double blendOpacity;
  final int frameIndex;
  final String overlayText;
  final double textSize;
  final Color textColor;
  final String textFontFamily;
  final VoidCallback onPickBlend;
  final ValueChanged<bm.BlendMode> onBlendMode;
  final ValueChanged<double> onBlendOpacity;
  final ValueChanged<int> onFrameIndex;
  final ValueChanged<String> onText;
  final ValueChanged<double> onTextSize;
  final ValueChanged<Color> onTextColor;
  final ValueChanged<String> onTextFontFamily;

  const _CreativePanel({
    this.forceTab,
    required this.blendImagePath,
    required this.blendMode,
    required this.blendOpacity,
    required this.frameIndex,
    required this.overlayText,
    required this.textSize,
    required this.textColor,
    required this.textFontFamily,
    required this.onPickBlend,
    required this.onBlendMode,
    required this.onBlendOpacity,
    required this.onFrameIndex,
    required this.onText,
    required this.onTextSize,
    required this.onTextColor,
    required this.onTextFontFamily,
  });

  @override
  State<_CreativePanel> createState() => _CreativePanelState();
}

class _CreativePanelState extends State<_CreativePanel> {
  late _CreativeSubTab _sub;
  late final TextEditingController _textController;

  @override
  void initState() {
    super.initState();
    _sub = widget.forceTab ?? _CreativeSubTab.doubleExposure;
    _textController = TextEditingController(text: widget.overlayText);
  }

  @override
  void didUpdateWidget(covariant _CreativePanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.overlayText != widget.overlayText &&
        _textController.text != widget.overlayText) {
      _textController.value = TextEditingValue(
        text: widget.overlayText,
        selection: TextSelection.collapsed(offset: widget.overlayText.length),
      );
    }
  }

  @override
  void dispose() {
    _textController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (widget.forceTab == null) ...[
          // sub-tab row
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(children: [
                _SubTabBtn(
                    label: S.get('tool.double_exposure'),
                    icon: Icons.layers_rounded,
                    selected: _sub == _CreativeSubTab.doubleExposure,
                    onTap: () =>
                        setState(() => _sub = _CreativeSubTab.doubleExposure)),
                const SizedBox(width: 8),
                _SubTabBtn(
                    label: S.get('tool.frame'),
                    icon: Icons.photo_size_select_large_rounded,
                    selected: _sub == _CreativeSubTab.frame,
                    onTap: () => setState(() => _sub = _CreativeSubTab.frame)),
                const SizedBox(width: 8),
                _SubTabBtn(
                    label: S.get('tool.text'),
                    icon: Icons.text_fields_rounded,
                    selected: _sub == _CreativeSubTab.text,
                    onTap: () => setState(() => _sub = _CreativeSubTab.text)),
              ]),
            ),
          ),
          const SizedBox(height: 10),
        ],
        if (_sub == _CreativeSubTab.doubleExposure)
          _buildDoubleExposure()
        else if (_sub == _CreativeSubTab.frame)
          _buildFrame()
        else
          _buildText(),
      ],
    );
  }

  Widget _buildDoubleExposure() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: GestureDetector(
            onTap: widget.onPickBlend,
            child: Container(
              height: 52,
              decoration: BoxDecoration(
                color: EditorColors.control,
                borderRadius: BorderRadius.circular(14),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const Icon(Icons.add_photo_alternate_rounded,
                      size: 24, color: EditorColors.accent),
                  const SizedBox(width: 8),
                  Text(
                    widget.blendImagePath != null
                        ? S.get('editor.change_image')
                        : S.get('editor.select_image'),
                    style: const TextStyle(
                        fontSize: 15, color: EditorColors.accent),
                  ),
                ],
              ),
            ),
          ),
        ),
        if (widget.blendImagePath != null) ...[
          SizedBox(
            height: EditorChip.height,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              children: [
                for (final mode in bm.BlendMode.values)
                  EditorChip(
                    label: mode.label,
                    selected: mode == widget.blendMode,
                    onTap: () => widget.onBlendMode(mode),
                  ),
              ],
            ),
          ),
          _opacityRow(),
        ],
      ],
    );
  }

  Widget _opacityRow() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: EditorSlider(
        label: S.get('editor.opacity'),
        value: widget.blendOpacity,
        min: 0,
        max: 1,
        neutral: 0.5,
        format: EditorSlider.percent,
        onChanged: widget.onBlendOpacity,
      ),
    );
  }

  Widget _buildFrame() {
    return SizedBox(
      height: 80,
      child: ListView.builder(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        itemCount: _frameAssets.length + 1,
        itemBuilder: (_, i) {
          if (i == 0) {
            // "없음" option
            final sel = widget.frameIndex == -1;
            return GestureDetector(
              onTap: () {
                hapticLight();
                widget.onFrameIndex(-1);
              },
              child: AnimatedContainer(
                duration: AppMotion.duration(context, AppMotion.panel),
                width: 64,
                margin: const EdgeInsets.only(right: 8),
                decoration: BoxDecoration(
                  color: sel ? EditorColors.accent : EditorColors.control,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                      color: sel ? EditorColors.accent : EditorColors.line),
                ),
                child: Center(
                    child: Text(S.get('editor.none'),
                        style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: sel
                                ? EditorColors.onAccent
                                : EditorColors.text))),
              ),
            );
          }
          final idx = i - 1;
          final sel = widget.frameIndex == idx;
          return GestureDetector(
            onTap: () {
              hapticLight();
              widget.onFrameIndex(idx);
            },
            child: AnimatedContainer(
              duration: AppMotion.duration(context, AppMotion.panel),
              width: 64,
              margin: const EdgeInsets.only(right: 8),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: sel ? EditorColors.accent : Colors.transparent,
                  width: 2,
                ),
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: Image.asset(_frameAssets[idx],
                    fit: BoxFit.cover,
                    errorBuilder: (_, __, ___) =>
                        Container(color: EditorColors.line)),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildText() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextField(
            controller: _textController,
            onChanged: widget.onText,
            style: const TextStyle(fontSize: 16, color: EditorColors.text),
            decoration: InputDecoration(
              hintText: S.get('editor.text_input_hint'),
              hintStyle: const TextStyle(color: EditorColors.textDim),
              filled: true,
              fillColor: EditorColors.control,
              border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide.none),
              contentPadding:
                  const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(top: 7),
            child: Text(
              S.get('editor.text_overlay_hint'),
              style: const TextStyle(
                fontSize: 13,
                color: EditorColors.textDim,
              ),
            ),
          ),
          EditorSlider(
            label: S.get('editor.size'),
            value: widget.textSize,
            min: 12,
            max: 96,
            neutral: 32,
            onChanged: widget.onTextSize,
          ),
          Row(
            children: [
              SizedBox(
                  width: 48,
                  child: Text(S.get('editor.font'),
                      style: const TextStyle(
                          fontSize: 13, color: EditorColors.textDim))),
              Expanded(
                child: SizedBox(
                  height: 44,
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    children: TextRasterizer.presetFonts.map((font) {
                      final sel = widget.textFontFamily == font;
                      return GestureDetector(
                        onTap: () {
                          hapticLight();
                          widget.onTextFontFamily(font);
                        },
                        child: AnimatedContainer(
                          duration:
                              AppMotion.duration(context, AppMotion.panel),
                          margin: const EdgeInsets.only(right: 6),
                          padding: const EdgeInsets.symmetric(
                              horizontal: 14, vertical: 4),
                          decoration: BoxDecoration(
                            color: sel
                                ? EditorColors.accent
                                : EditorColors.control,
                            borderRadius: BorderRadius.circular(20),
                          ),
                          alignment: Alignment.center,
                          child: Text(
                            font,
                            style: TextStyle(
                              fontFamily: font,
                              fontSize: 13,
                              color: sel
                                  ? EditorColors.onAccent
                                  : EditorColors.text,
                            ),
                          ),
                        ),
                      );
                    }).toList(),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Text(S.get('editor.color'),
                  style: const TextStyle(
                      fontSize: 13, color: EditorColors.textDim)),
              const SizedBox(width: 12),
              Expanded(
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      for (final (color, name) in TextRasterizer.presetColors)
                        _ColorDot(
                          color: color,
                          label: S.get(name),
                          selected: widget.textColor == color,
                          onTap: () => widget.onTextColor(color),
                        ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

// ── Preview Isolate ───────────────────────────────────────────

class _PreviewParams {
  final RootIsolateToken? rootIsolateToken;
  final bool gpuOpsEnabled;
  final int width;
  final int height;
  final Uint8List imageBytes;
  final EditorRenderRecipe recipe;
  final EditorRenderResources resources;
  final String? overlayTextOverride;

  const _PreviewParams({
    this.rootIsolateToken,
    this.gpuOpsEnabled = false,
    required this.width,
    required this.height,
    required this.imageBytes,
    required this.recipe,
    required this.resources,
    this.overlayTextOverride,
  });
}

Future<Uint8List> _previewWorker(_PreviewParams p) async {
  if (p.gpuOpsEnabled) GpuOps.initializeBackground(p.rootIsolateToken);
  return EditorRenderer.renderPreviewBytes(
    EditorPreviewRenderRequest(
      gpuOpsEnabled: p.gpuOpsEnabled,
      width: p.width,
      height: p.height,
      imageBytes: p.imageBytes,
      recipe: p.recipe,
      resources: EditorRenderResources(
        segmentMask: p.resources.segmentMask,
        segmentMaskWidth: p.resources.segmentMaskWidth,
        segmentMaskHeight: p.resources.segmentMaskHeight,
        skyMask: p.resources.skyMask,
        skyMaskWidth: p.resources.skyMaskWidth,
        skyMaskHeight: p.resources.skyMaskHeight,
        blendImageBytes: p.resources.blendImageBytes,
        frameBytes: p.resources.frameBytes,
        overlayTextOverride: p.overlayTextOverride,
        textOverlayBytes: p.resources.textOverlayBytes,
      ),
    ),
  );
}

/// 지운 자리를 옅은 원으로 표시한다. [previewRadius]는 짧은 변에 대한 비율이다.
class _HealSpotsPainter extends CustomPainter {
  final List<HealHistoryStroke> spots;
  final double strokeWidth;
  final double? previewRadius;

  const _HealSpotsPainter({
    required this.spots,
    required this.strokeWidth,
    required this.previewRadius,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final ring = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..color = Colors.white.withValues(alpha: 0.7);
    for (final spot in spots) {
      canvas.drawCircle(
        Offset(spot.x * size.width, spot.y * size.height),
        spot.radius * size.shortestSide,
        ring,
      );
    }
    final preview = previewRadius;
    if (preview != null) {
      paintSizePreview(
        canvas,
        size.center(Offset.zero),
        preview * size.shortestSide,
      );
    }
  }

  @override
  bool shouldRepaint(_HealSpotsPainter oldDelegate) =>
      oldDelegate.spots.length != spots.length ||
      oldDelegate.strokeWidth != strokeWidth ||
      oldDelegate.previewRadius != previewRadius;
}

class _SplitClipper extends CustomClipper<Rect> {
  final double position;

  const _SplitClipper(this.position);

  @override
  Rect getClip(Size size) =>
      Rect.fromLTWH(0, 0, size.width * position, size.height);

  @override
  bool shouldReclip(_SplitClipper oldClipper) =>
      oldClipper.position != position;
}

class _SplitLabel extends StatelessWidget {
  final String text;

  const _SplitLabel(this.text);

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
          color: Colors.black54,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Text(
          text,
          style: const TextStyle(
              color: Colors.white, fontSize: 13, fontWeight: FontWeight.w700),
        ),
      ),
    );
  }
}

/// 도구 격자의 묶음. 순서가 화면 표시 순서다.
const List<_ToolGroup> _toolGroups = [
  _ToolGroup('editor.group_adjust', [
    'tune',
    'details',
    'curves',
    'white_balance',
    'hsl',
    'split_toning',
    'noise',
  ]),
  _ToolGroup('editor.group_frame', ['crop', 'rotate', 'perspective', 'expand']),
  _ToolGroup('editor.group_local', [
    'selective',
    'brush',
    'heal',
    'sky',
    'tilt_shift',
    'lens_blur',
    'portrait',
  ]),
  _ToolGroup('editor.group_effects', [
    'vignette',
    'grain',
    'glow',
    'light_leak',
    'halation',
    'drama',
    'hdr_scape',
  ]),
  _ToolGroup('editor.group_combine', ['double_exposure', 'frame', 'text']),
];

class _ToolGroup {
  final String l10nKey;
  final List<String> toolIds;

  const _ToolGroup(this.l10nKey, this.toolIds);
}

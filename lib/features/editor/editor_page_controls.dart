part of 'editor_page.dart';

extension _EditorToolControls on _EditorPageState {
  List<AdjustSliderItem> get _sliderItems => [
        _liveItem(S.get('editor.exposure'), _params.exposure, -2, 2,
            (v) => _params.copyWith(exposure: v)),
        _liveItem(S.get('editor.contrast'), _params.contrast, -100, 100,
            (v) => _params.copyWith(contrast: v)),
        _liveItem(S.get('editor.saturation'), _params.saturation, -100, 100,
            (v) => _params.copyWith(saturation: v)),
        _liveItem(S.get('editor.temperature'), _params.temperature, -100, 100,
            (v) => _params.copyWith(temperature: v)),
        _liveItem(S.get('editor.tint'), _params.tint, -100, 100,
            (v) => _params.copyWith(tint: v)),
        _liveItem(S.get('editor.highlights'), _params.highlights, -100, 100,
            (v) => _params.copyWith(highlights: v)),
        _liveItem(S.get('editor.shadows'), _params.shadows, -100, 100,
            (v) => _params.copyWith(shadows: v)),
        _renderedItem(S.get('editor.sharpen'), _params.sharpen, 0, 100,
            (v) => _params.copyWith(sharpen: v)),
        _liveItem(S.get('vignette.strength'), _params.vignette, 0, 100,
            (v) => _params.copyWith(vignette: v)),
        _renderedItem(S.get('editor.structure'), _params.structure, -100, 100,
            (v) => _params.copyWith(structure: v)),
        _renderedItem(S.get('editor.clarity'), _params.clarity, -100, 100,
            (v) => _params.copyWith(clarity: v)),
        _liveItem(S.get('editor.tonal_shadows'), _params.tonalShadows, -100,
            100, (v) => _params.copyWith(tonalShadows: v)),
        _liveItem(S.get('editor.tonal_midtones'), _params.tonalMidtones, -100,
            100, (v) => _params.copyWith(tonalMidtones: v)),
        _liveItem(S.get('editor.tonal_highlights'), _params.tonalHighlights,
            -100, 100, (v) => _params.copyWith(tonalHighlights: v)),
      ];

  /// 손을 떼기 전에도 GPU로 바로 보여 줄 수 있는 보정.
  AdjustSliderItem _liveItem(
    String label,
    double value,
    double min,
    double max,
    AdjustParams Function(double value) apply,
  ) =>
      AdjustSliderItem(
        label: label,
        value: value,
        min: min,
        max: max,
        onChangeStart: (_) => unawaited(_startLiveSliding()),
        onChanged: (v) {
          if (!_isSliding) unawaited(_startLiveSliding());
          _mutate(() => _params = apply(v));
          _updateLiveSliding(_params);
          if (!_isSliding) _debouncedPreview();
        },
        onChangeEnd: (_) => _endLiveSliding(),
      );

  /// 이웃 픽셀을 함께 봐야 해서 다시 그려야 보이는 보정.
  AdjustSliderItem _renderedItem(
    String label,
    double value,
    double min,
    double max,
    AdjustParams Function(double value) apply,
  ) =>
      AdjustSliderItem(
        label: label,
        value: value,
        min: min,
        max: max,
        onChanged: (v) {
          _mutate(() => _params = apply(v));
          _debouncedPreview();
        },
        onChangeEnd: (_) => _renderPreview(),
      );

  /// 화면 상태를 바꾸고 미리보기를 다시 그리는 항목.
  AdjustSliderItem _item(
    String label,
    double value,
    double min,
    double max,
    ValueChanged<double> set, {
    double? neutral,
    String Function(double value)? format,
  }) =>
      AdjustSliderItem(
        label: label,
        value: value,
        min: min,
        max: max,
        neutral: neutral,
        format: format,
        onChanged: (v) {
          _mutate(() => set(v));
          _debouncedPreview();
        },
      );

  Widget _itemPicker(
    List<AdjustSliderItem> items, {
    List<Widget> trailing = const [],
  }) =>
      AdjustParamsPanel(
        items: items,
        selectedIndex: _toolItemIndex,
        onSelectIndex: (i) => _mutate(() => _toolItemIndex = i),
        trailing: trailing,
      );

  Widget _slider(AdjustSliderItem item) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: AdjustSlider(item: item),
      );

  /// 붓·지우개 크기. 조절하는 동안 사진 위에 실제 크기의 원을 보여 준다.
  Widget _sizeSlider(
    double value,
    double min,
    double max,
    ValueChanged<double> set, {
    required double neutral,
  }) =>
      _slider(
        AdjustSliderItem(
          label: S.get('editor.size'),
          value: value,
          min: min,
          max: max,
          neutral: neutral,
          format: (v) => '${(v / max * 100).round()}',
          onChangeStart: (_) => _mutate(() => _showSizePreview = true),
          onChanged: (v) => _mutate(() => set(v)),
          onChangeEnd: (_) => _mutate(() => _showSizePreview = false),
        ),
      );

  Widget _hint(String text) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 2, 16, 4),
        child: Text(
          text,
          style: const TextStyle(
            fontSize: 12,
            height: 1.35,
            color: AppColors.textSecondary,
          ),
        ),
      );

  Widget _panelIcon(IconData icon, String tooltip, VoidCallback? onPressed) =>
      IconButton(
        tooltip: tooltip,
        constraints: const BoxConstraints.tightFor(width: 44, height: 44),
        padding: EdgeInsets.zero,
        iconSize: 23,
        color: AppColors.textPrimary,
        disabledColor: AppColors.cloudMist,
        icon: Icon(icon),
        onPressed: onPressed,
      );

  Widget _buildCropPresetRow() {
    return SizedBox(
      height: EditorChip.height,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        children: [
          for (final preset in CropRatioPreset.values)
            EditorChip(
              label: S.get(preset.l10nKey),
              selected: _cropRatio == preset,
              onTap: () => _setCropRatioPreset(preset),
            ),
        ],
      ),
    );
  }

  void _setCropRatioPreset(CropRatioPreset preset) {
    final imageRatio = _uncroppedAspect;
    final ratio =
        preset == CropRatioPreset.original ? imageRatio : preset.ratio;
    _mutate(() {
      _cropRatio = preset;
      _cropCenterX = 0.5;
      _cropCenterY = 0.5;

      // A ratio change is a fresh framing request, never a resize inside the
      // previous crop. Reusing the old rect was what made repeated switches
      // steadily shrink the crop window.
      if (ratio == null) {
        _cropLeft = 0;
        _cropTop = 0;
        _cropRight = 1;
        _cropBottom = 1;
        return;
      }

      final width = imageRatio > ratio ? ratio / imageRatio : 1.0;
      final height = imageRatio > ratio ? 1.0 : imageRatio / ratio;
      _cropLeft = (1 - width) / 2;
      _cropRight = _cropLeft + width;
      _cropTop = (1 - height) / 2;
      _cropBottom = _cropTop + height;
    });
  }

  Widget _buildActiveToolControls() {
    switch (_activeToolId) {
      case 'tune':
        return AdjustParamsPanel(
          items: _sliderItems,
          selectedIndex: _adjustIndex,
          onSelectIndex: (i) => _mutate(() => _adjustIndex = i),
          toggles: [
            EditorChip(
              label: S.get('editor.bnw'),
              icon: Icons.filter_b_and_w_rounded,
              selected: _params.bnwEnabled,
              onTap: () {
                _mutate(
                  () => _params =
                      _params.copyWith(bnwEnabled: !_params.bnwEnabled),
                );
                _renderPreview();
              },
            ),
          ],
          trailing: [
            _panelIcon(
              Icons.bookmark_add_outlined,
              S.get('editor.adjustment_save'),
              _showSaveAdjustmentDialog,
            ),
            if (_customAdjustments.isNotEmpty)
              _panelIcon(
                Icons.bookmarks_outlined,
                S.get('editor.adjustment_load'),
                _showLoadAdjustmentSheet,
              ),
          ],
        );
      case 'details':
        return DetailsPanel(
          params: _params,
          onChanged: (p) {
            _mutate(() => _params = p);
            _debouncedPreview();
          },
        );
      case 'curves':
        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: CurveEditorPanel(
            curves: _curves,
            onChanged: (channel, data) {
              _mutate(() {
                _curves[channel] = data;
                _params = _params.copyWith(
                  luminanceCurve: _curves[CurveChannel.luminance],
                  rgbCurve: _curves[CurveChannel.rgb],
                  redCurve: _curves[CurveChannel.red],
                  greenCurve: _curves[CurveChannel.green],
                  blueCurve: _curves[CurveChannel.blue],
                );
              });
              _debouncedPreview();
            },
          ),
        );
      case 'white_balance':
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _WbPresetRow(
              onSelect: (preset) {
                _mutate(() => _params = preset.applyTo(_params));
                _renderPreview();
              },
            ),
            _slider(_liveItem(S.get('editor.temperature'), _params.temperature,
                -100, 100, (v) => _params.copyWith(temperature: v))),
            _slider(_liveItem(S.get('editor.tint'), _params.tint, -100, 100,
                (v) => _params.copyWith(tint: v))),
          ],
        );
      case 'crop':
        return _buildCropPresetRow();
      case 'filter':
        return _buildFilterStrip(_selectPreset);
      case 'rotate':
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Expanded(
                  child: _ActionIconButton(
                    icon: const Icon(Icons.rotate_90_degrees_ccw_rounded),
                    label: S.get('editor.rotate_left'),
                    onTap: () => _mutate(
                      () => _editState.turnQuarter(clockwise: false),
                    ),
                  ),
                ),
                Expanded(
                  child: _ActionIconButton(
                    icon: const Icon(Icons.rotate_90_degrees_cw_rounded),
                    label: S.get('editor.rotate_right'),
                    onTap: () => _mutate(
                      () => _editState.turnQuarter(clockwise: true),
                    ),
                  ),
                ),
                Expanded(
                  child: _ActionIconButton(
                    icon: const Icon(Icons.flip_rounded),
                    label: S.get('editor.flip_horizontal'),
                    active: _flipH,
                    onTap: () =>
                        _mutate(() => _editState.mirror(horizontal: true)),
                  ),
                ),
                Expanded(
                  child: _ActionIconButton(
                    icon: const RotatedBox(
                      quarterTurns: 1,
                      child: Icon(Icons.flip_rounded),
                    ),
                    label: S.get('editor.flip_vertical'),
                    active: _flipV,
                    onTap: () =>
                        _mutate(() => _editState.mirror(horizontal: false)),
                  ),
                ),
              ],
            ),
            _slider(
              AdjustSliderItem(
                label: S.get('editor.straighten'),
                value: EditorGeometry.straighten(_rotation),
                min: -45,
                max: 45,
                format: EditorSlider.degrees,
                onChanged: (v) => _mutate(() => _editState.straighten(v)),
              ),
            ),
          ],
        );
      case 'perspective':
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _slider(
              AdjustSliderItem(
                label: S.get('editor.perspective_horizontal'),
                icon: Icons.panorama_horizontal_outlined,
                value: _perspH,
                min: -20,
                max: 20,
                format: EditorSlider.degrees,
                onChanged: (v) => _mutate(() => _perspH = v),
              ),
            ),
            _slider(
              AdjustSliderItem(
                label: S.get('editor.perspective_vertical'),
                icon: Icons.panorama_vertical_outlined,
                value: _perspV,
                min: -20,
                max: 20,
                format: EditorSlider.degrees,
                onChanged: (v) => _mutate(() => _perspV = v),
              ),
            ),
          ],
        );
      case 'expand':
        return _itemPicker(
          [
            _item(S.get('editor.expand_top'), _expandTop, 0, 0.5,
                (v) => _expandTop = v,
                format: EditorSlider.percent),
            _item(S.get('editor.expand_bottom'), _expandBottom, 0, 0.5,
                (v) => _expandBottom = v,
                format: EditorSlider.percent),
            _item(S.get('editor.expand_left'), _expandLeft, 0, 0.5,
                (v) => _expandLeft = v,
                format: EditorSlider.percent),
            _item(S.get('editor.expand_right'), _expandRight, 0, 0.5,
                (v) => _expandRight = v,
                format: EditorSlider.percent),
          ],
          trailing: [
            for (final mode in const ['black', 'white'])
              _ColorDot(
                color: mode == 'black' ? Colors.black : Colors.white,
                label: S.get(mode == 'black' ? 'editor.black' : 'editor.white'),
                selected: _expandMode == mode,
                onTap: () {
                  _mutate(() => _expandMode = mode);
                  _renderPreview();
                },
              ),
          ],
        );
      case 'hsl':
        return HslPanel(
          params: _params,
          onChanged: (p) {
            _mutate(() => _params = p);
            _debouncedPreview();
          },
        );
      case 'selective':
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.only(left: 16, right: 8),
              child: Row(
                children: [
                  Text(
                    '${S.get('editor.point')} $_selectivePointCount/$_maxSelectivePoints',
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: AppColors.textPrimary,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      S.get(
                        _selActive
                            ? 'editor.selective_active_hint'
                            : 'editor.selective_inactive_hint',
                      ),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 12,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ),
                  if (_selActive)
                    _panelIcon(
                      Icons.delete_outline_rounded,
                      S.get('editor.point_delete'),
                      _removeCurrentSelectivePoint,
                    )
                  else
                    const SizedBox(height: 44),
                ],
              ),
            ),
            // 지점을 찍기 전에도 자리를 잡아 두어, 찍는 순간 사진이 밀리지 않는다.
            IgnorePointer(
              ignoring: !_selActive,
              child: Opacity(
                opacity: _selActive ? 1 : 0.35,
                child: _itemPicker([
                  _item(S.get('editor.brightness'), _selBright, -100, 100,
                      (v) => _selBright = v),
                  _item(S.get('editor.contrast'), _selContrast, -100, 100,
                      (v) => _selContrast = v),
                  _item(S.get('editor.saturation'), _selSat, -100, 100,
                      (v) => _selSat = v),
                  _item(S.get('editor.radius'), _selRadius, 0.1, 0.8,
                      (v) => _selRadius = v,
                      neutral: 0.3, format: EditorSlider.percent),
                ]),
              ),
            ),
          ],
        );
      case 'sky':
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _buildSkyModelCard(),
            _hint(
              [
                S.get(_skyNeutral ? 'editor.sky_found' : 'editor.sky_applied'),
                if (_skyNeutral && !(_skyModelReady && !_skyModelFailed))
                  S.get('editor.sky_found_by_color'),
              ].join(' '),
            ),
            _itemPicker([
              _item(S.get('editor.brightness'), _editState.skyBrightness, -100,
                  100, (v) => _editState.skyBrightness = v),
              _item(S.get('editor.saturation'), _editState.skySaturation, -100,
                  100, (v) => _editState.skySaturation = v),
              _item(S.get('editor.sky_warmth'), _editState.skyWarmth, -100, 100,
                  (v) => _editState.skyWarmth = v),
            ]),
          ],
        );
      case 'heal':
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.only(left: 16, right: 8),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      _healSpots.isEmpty
                          ? S.get('editor.heal_hint')
                          : S
                              .get('editor.heal_count')
                              .replaceAll('{n}', '${_healSpots.length}'),
                      style: const TextStyle(
                        fontSize: 12,
                        height: 1.35,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ),
                  _panelIcon(
                    Icons.undo_rounded,
                    S.get('editor.heal_undo'),
                    _healSpots.isEmpty
                        ? null
                        : () {
                            _mutate(() => _healSpots.removeLast());
                            _renderPreview();
                          },
                  ),
                ],
              ),
            ),
            _sizeSlider(_healRadius, 0.01, 0.1, (v) => _healRadius = v,
                neutral: 0.03),
          ],
        );
      case 'brush':
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.only(left: 12, right: 8),
              child: SizedBox(
                height: EditorChip.height,
                child: Row(
                  children: [
                    EditorChip(
                      icon: Icons.light_mode_outlined,
                      label: S.get('editor.brush_brighten'),
                      selected: _brushMode == 'dodge',
                      onTap: () => _mutate(() => _brushMode = 'dodge'),
                    ),
                    EditorChip(
                      icon: Icons.dark_mode_outlined,
                      label: S.get('editor.brush_darken'),
                      selected: _brushMode == 'burn',
                      onTap: () => _mutate(() => _brushMode = 'burn'),
                    ),
                    const Spacer(),
                    _panelIcon(
                      Icons.delete_sweep_outlined,
                      S.get('editor.clear_brush'),
                      _brushStrokes.isEmpty
                          ? null
                          : () {
                              _mutate(_brushStrokes.clear);
                              _renderPreview();
                            },
                    ),
                  ],
                ),
              ),
            ),
            _sizeSlider(
              _brushRadius,
              0.05,
              0.5,
              (v) {
                if (_brushMode == 'dodge') {
                  _dodgeRadius = v;
                } else {
                  _burnRadius = v;
                }
              },
              neutral: 0.25,
            ),
            _slider(
              AdjustSliderItem(
                label: S.get('editor.effect_strength'),
                value: _brushMode == 'dodge' ? _dodgeStrength : _burnStrength,
                min: 0,
                max: 1,
                neutral: 0.3,
                format: EditorSlider.percent,
                onChanged: (v) => _mutate(() {
                  if (_brushMode == 'dodge') {
                    _dodgeStrength = v;
                  } else {
                    _burnStrength = v;
                  }
                }),
              ),
            ),
          ],
        );
      case 'tilt_shift':
        return _itemPicker([
          _item(S.get('editor.max_blur'), _tiltMaxBlur, 0, 20, (v) {
            _tiltActive = v > 0;
            _tiltMaxBlur = v;
          }, neutral: 8),
          _item(S.get('editor.focus_position'), _tiltFocusCenter, 0, 1, (v) {
            _tiltActive = true;
            _tiltFocusCenter = v;
          }, neutral: 0.5, format: EditorSlider.percent),
          _item(S.get('editor.band_width'), _tiltBandWidth, 0.1, 0.6, (v) {
            _tiltActive = true;
            _tiltBandWidth = v;
          }, neutral: 0.3, format: EditorSlider.percent),
        ]);
      case 'lens_blur':
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _hint(S.get('editor.lens_blur_hint')),
            _slider(
                _item(S.get('editor.focus_depth'), _lensFocusDepth, 0, 1, (v) {
              _lensActive = _lensMaxRadius > 0;
              _lensFocusDepth = v;
            }, format: EditorSlider.percent)),
            _slider(
                _item(S.get('editor.blur_radius'), _lensMaxRadius, 0, 20, (v) {
              _lensActive = v > 0;
              _lensMaxRadius = v;
            }, neutral: 8)),
          ],
        );
      case 'vignette':
        return VignettePanel(
          params: _params,
          onChanged: (p) {
            _mutate(() => _params = p);
            _debouncedPreview();
          },
        );
      case 'grain':
        return GrainPanel(
          params: _params,
          onChanged: (p) {
            _mutate(() => _params = p);
            _debouncedPreview();
          },
        );
      case 'split_toning':
        return SplitToningPanel(
          params: _params,
          onChanged: (p) {
            _mutate(() => _params = p);
            _debouncedPreview();
          },
        );
      case 'noise':
        return NoisePanel(
          params: _params,
          onChanged: (p) {
            _mutate(() => _params = p);
            _debouncedPreview();
          },
        );
      case 'glow':
        return GlowPanel(
          params: _params,
          onChanged: (p) {
            _mutate(() => _params = p);
            _debouncedPreview();
          },
        );
      case 'portrait':
        return _PortraitPanel(
          smooth: _portraitSmooth,
          spotlight: _portraitSpotlight,
          skinTone: _skinTone,
          skinStrength: _skinToneStrength,
          onSmooth: (v) {
            _mutate(() => _portraitSmooth = v);
            _debouncedPreview();
          },
          onSpotlight: (v) {
            _mutate(() => _portraitSpotlight = v);
            _debouncedPreview();
          },
          onSkinTone: (t) {
            _mutate(() => _skinTone = t);
            _renderPreview();
          },
          onSkinStrength: (v) {
            _mutate(() => _skinToneStrength = v);
            _debouncedPreview();
          },
        );
      case 'double_exposure':
        return _CreativePanel(
          forceTab: _CreativeSubTab.doubleExposure,
          blendImagePath: _blendImagePath,
          blendMode: _blendMode,
          blendOpacity: _blendOpacity,
          frameIndex: _frameIndex,
          overlayText: _overlayText,
          textSize: _textSize,
          textColor: _textColor,
          textFontFamily: _textFontFamily,
          onPickBlend: _pickBlendImage,
          onBlendMode: (m) {
            _mutate(() => _blendMode = m);
            _renderPreview();
          },
          onBlendOpacity: (o) {
            _mutate(() => _blendOpacity = o);
            _debouncedPreview();
          },
          onFrameIndex: (fi) {
            _mutate(() => _frameIndex = fi);
            _renderPreview();
          },
          onText: (t) {
            _mutate(() => _overlayText = t);
            _debouncedPreview();
          },
          onTextSize: (ts) {
            _mutate(() => _textSize = ts);
            _debouncedPreview();
          },
          onTextColor: (tc) {
            _mutate(() => _textColor = tc);
            _renderPreview();
          },
          onTextFontFamily: (font) {
            _mutate(() => _textFontFamily = font);
            _renderPreview();
          },
        );
      case 'frame':
        return _CreativePanel(
          forceTab: _CreativeSubTab.frame,
          blendImagePath: _blendImagePath,
          blendMode: _blendMode,
          blendOpacity: _blendOpacity,
          frameIndex: _frameIndex,
          overlayText: _overlayText,
          textSize: _textSize,
          textColor: _textColor,
          textFontFamily: _textFontFamily,
          onPickBlend: _pickBlendImage,
          onBlendMode: (m) {
            _mutate(() => _blendMode = m);
            _renderPreview();
          },
          onBlendOpacity: (o) {
            _mutate(() => _blendOpacity = o);
            _debouncedPreview();
          },
          onFrameIndex: (fi) {
            _mutate(() => _frameIndex = fi);
            _renderPreview();
          },
          onText: (t) {
            _mutate(() => _overlayText = t);
            _debouncedPreview();
          },
          onTextSize: (ts) {
            _mutate(() => _textSize = ts);
            _debouncedPreview();
          },
          onTextColor: (tc) {
            _mutate(() => _textColor = tc);
            _renderPreview();
          },
          onTextFontFamily: (font) {
            _mutate(() => _textFontFamily = font);
            _renderPreview();
          },
        );
      case 'text':
        return _CreativePanel(
          forceTab: _CreativeSubTab.text,
          blendImagePath: _blendImagePath,
          blendMode: _blendMode,
          blendOpacity: _blendOpacity,
          frameIndex: _frameIndex,
          overlayText: _overlayText,
          textSize: _textSize,
          textColor: _textColor,
          textFontFamily: _textFontFamily,
          onPickBlend: _pickBlendImage,
          onBlendMode: (m) {
            _mutate(() => _blendMode = m);
            _renderPreview();
          },
          onBlendOpacity: (o) {
            _mutate(() => _blendOpacity = o);
            _debouncedPreview();
          },
          onFrameIndex: (fi) {
            _mutate(() => _frameIndex = fi);
            _renderPreview();
          },
          onText: (t) {
            _mutate(() => _overlayText = t);
            _debouncedPreview();
          },
          onTextSize: (ts) {
            _mutate(() => _textSize = ts);
            _debouncedPreview();
          },
          onTextColor: (tc) {
            _mutate(() => _textColor = tc);
            _renderPreview();
          },
          onTextFontFamily: (font) {
            _mutate(() => _textFontFamily = font);
            _renderPreview();
          },
        );
      case 'light_leak':
        return LightLeakPanel(
          params: _params,
          onChanged: (p) {
            _mutate(() => _params = p);
            _debouncedPreview();
          },
        );
      case 'halation':
        return HalationPanel(
          params: _params,
          onChanged: (p) {
            _mutate(() => _params = p);
            _debouncedPreview();
          },
        );
      case 'drama':
        return _EffectsPanel(
          imagePath: widget.imagePath,
          selected: _effect,
          strength: _effectStrength,
          forceGroup: 'effect.drama',
          onEffect: (e) {
            _mutate(() => _effect = e);
            _renderPreview();
          },
          onStrength: (v) {
            _mutate(() => _effectStrength = v);
            _debouncedPreview();
          },
        );
      case 'hdr_scape':
        return _EffectsPanel(
          imagePath: widget.imagePath,
          selected: _effect,
          strength: _effectStrength,
          forceGroup: 'HDR',
          onEffect: (e) {
            _mutate(() => _effect = e);
            _renderPreview();
          },
          onStrength: (v) {
            _mutate(() => _effectStrength = v);
            _debouncedPreview();
          },
        );
      default:
        return const SizedBox.shrink();
    }
  }
}

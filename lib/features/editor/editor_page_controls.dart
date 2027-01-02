part of 'editor_page.dart';

extension _EditorToolControls on _EditorPageState {
  List<AdjustSliderItem> get _sliderItems => [
        _liveItem(Icons.exposure_rounded, S.get('editor.exposure'),
            _params.exposure, -2, 2, (v) => _params.copyWith(exposure: v)),
        _liveItem(Icons.contrast_rounded, S.get('editor.contrast'),
            _params.contrast, -100, 100, (v) => _params.copyWith(contrast: v)),
        _liveItem(
            Icons.water_drop_outlined,
            S.get('editor.saturation'),
            _params.saturation,
            -100,
            100,
            (v) => _params.copyWith(saturation: v)),
        _liveItem(
            Icons.thermostat_rounded,
            S.get('editor.temperature'),
            _params.temperature,
            -100,
            100,
            (v) => _params.copyWith(temperature: v)),
        _liveItem(Icons.invert_colors_rounded, S.get('editor.tint'),
            _params.tint, -100, 100, (v) => _params.copyWith(tint: v)),
        _liveItem(
            Icons.light_mode_rounded,
            S.get('editor.highlights'),
            _params.highlights,
            -100,
            100,
            (v) => _params.copyWith(highlights: v)),
        _liveItem(Icons.dark_mode_rounded, S.get('editor.shadows'),
            _params.shadows, -100, 100, (v) => _params.copyWith(shadows: v)),
        _renderedItem(Icons.change_history_rounded, S.get('editor.sharpen'),
            _params.sharpen, 0, 100, (v) => _params.copyWith(sharpen: v)),
        _liveItem(Icons.vignette_rounded, S.get('vignette.strength'),
            _params.vignette, 0, 100, (v) => _params.copyWith(vignette: v)),
        _renderedItem(
            Icons.grid_on_rounded,
            S.get('editor.structure'),
            _params.structure,
            -100,
            100,
            (v) => _params.copyWith(structure: v)),
        _renderedItem(Icons.details_rounded, S.get('editor.clarity'),
            _params.clarity, -100, 100, (v) => _params.copyWith(clarity: v)),
        _liveItem(
            Icons.brightness_2_rounded,
            S.get('editor.tonal_shadows'),
            _params.tonalShadows,
            -100,
            100,
            (v) => _params.copyWith(tonalShadows: v)),
        _liveItem(
            Icons.brightness_6_rounded,
            S.get('editor.tonal_midtones'),
            _params.tonalMidtones,
            -100,
            100,
            (v) => _params.copyWith(tonalMidtones: v)),
        _liveItem(
            Icons.brightness_7_rounded,
            S.get('editor.tonal_highlights'),
            _params.tonalHighlights,
            -100,
            100,
            (v) => _params.copyWith(tonalHighlights: v)),
      ];

  /// 손을 떼기 전에도 GPU로 바로 보여 줄 수 있는 보정.
  ///
  /// 화면 낭독기나 키보드로 값을 바꾸면 끄는 동작의 시작과 끝이 없이 [onChanged]만 온다.
  /// 그때는 미리보기를 새로 그린다.
  AdjustSliderItem _liveItem(
    IconData icon,
    String label,
    double value,
    double min,
    double max,
    AdjustParams Function(double value) apply, {
    double? neutral,
  }) =>
      AdjustSliderItem(
        icon: icon,
        label: label,
        value: value,
        min: min,
        max: max,
        neutral: neutral,
        onChangeStart: (_) => unawaited(_startLiveSliding()),
        onChanged: (v) {
          _mutate(() => _params = apply(v));
          _updateLiveSliding(_params);
          if (!_isSliding) _followPreview();
        },
        onChangeEnd: (_) => _endLiveSliding(),
      );

  /// 이웃 픽셀을 함께 봐야 해서 다시 그려야 보이는 보정.
  AdjustSliderItem _renderedItem(
    IconData icon,
    String label,
    double value,
    double min,
    double max,
    AdjustParams Function(double value) apply,
  ) =>
      AdjustSliderItem(
        icon: icon,
        label: label,
        value: value,
        min: min,
        max: max,
        onChanged: (v) {
          _mutate(() => _params = apply(v));
          _followPreview();
        },
        onChangeEnd: (_) => _renderPreview(),
      );

  /// 화면 상태를 바꾸고 미리보기를 다시 그리는 항목.
  AdjustSliderItem _item(
    IconData icon,
    String label,
    double value,
    double min,
    double max,
    ValueChanged<double> set, {
    double? neutral,
    String Function(double value)? format,
  }) =>
      AdjustSliderItem(
        icon: icon,
        label: label,
        value: value,
        min: min,
        max: max,
        neutral: neutral,
        format: format,
        onChanged: (v) {
          _mutate(() => set(v));
          _followPreview();
        },
      );

  Widget _buildPortraitPanel() {
    final p = _portrait;
    AdjustSliderItem item(IconData icon, String key, double value,
            PortraitParams Function(double value) change,
            {double min = 0}) =>
        _item(icon, S.get(key), value, min, 100, (v) => _portrait = change(v));
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (_faces?.isEmpty ?? false)
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
            child: Text(
              keepWords(S.get('editor.no_face')),
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 15,
                height: 1.4,
                color: EditorColors.textDim,
              ),
            ),
          ),
        _itemPicker([
          item(Icons.face_retouching_natural_rounded, 'portrait.smooth',
              p.smooth, (v) => p.copyWith(smooth: v)),
          item(Icons.auto_fix_high_rounded, 'portrait.blemish', p.blemish,
              (v) => p.copyWith(blemish: v)),
          item(Icons.light_mode_rounded, 'portrait.brighten', p.spotlight,
              (v) => p.copyWith(spotlight: v)),
          item(Icons.align_horizontal_center_rounded, 'portrait.slim', p.slim,
              (v) => p.copyWith(slim: v)),
          item(Icons.visibility_rounded, 'portrait.eyes', p.eyes,
              (v) => p.copyWith(eyes: v)),
          item(Icons.favorite_rounded, 'portrait.glow', p.glow,
              (v) => p.copyWith(glow: v),
              min: -100),
        ]),
      ],
    );
  }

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
            fontSize: 15,
            height: 1.35,
            color: EditorColors.textDim,
          ),
        ),
      );

  Widget _panelIcon(IconData icon, String tooltip, VoidCallback? onPressed) =>
      _EditorIconButton(
        icon: icon,
        tooltip: tooltip,
        enabled: onPressed != null,
        onTap: onPressed ?? () {},
      );

  /// 돌리고 뒤집는 그림 단추. 자르기와 회전에서 같은 것을 쓴다.
  Widget _turnButton(String id) {
    final (icon, label) = switch (id) {
      'left' => (Icons.rotate_90_degrees_ccw_rounded, 'editor.rotate_left'),
      'right' => (Icons.rotate_90_degrees_cw_rounded, 'editor.rotate_right'),
      'horizontal' => (Icons.flip_rounded, 'editor.flip_horizontal'),
      _ => (Icons.flip_rounded, 'editor.flip_vertical'),
    };
    return RoundIconButton(
      icon: RotatedBox(
        quarterTurns: id == 'vertical' ? 1 : 0,
        child: Icon(icon),
      ),
      label: S.get(label),
      selected: id == 'horizontal' && _flipH || id == 'vertical' && _flipV,
      onTap: () {
        _mutate(() {
          switch (id) {
            case 'left':
              _editState.turnQuarter(clockwise: false);
            case 'right':
              _editState.turnQuarter(clockwise: true);
            default:
              _editState.mirror(horizontal: id == 'horizontal');
          }
        });
        if (!_isSpatialTool) _renderPreview();
      },
    );
  }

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
            RoundIconButton(
              icon: const Icon(Icons.filter_b_and_w_rounded),
              label: S.get('editor.bnw'),
              caption: true,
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
        );
      case 'details':
        return DetailsPanel(
          params: _params,
          onChanged: (p) {
            _mutate(() => _params = p);
            _followPreview();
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
              _followPreview();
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
            _slider(_liveItem(
                Icons.thermostat_rounded,
                S.get('editor.temperature'),
                _params.temperature,
                -100,
                100,
                (v) => _params.copyWith(temperature: v))),
            _slider(_liveItem(Icons.invert_colors_rounded, S.get('editor.tint'),
                _params.tint, -100, 100, (v) => _params.copyWith(tint: v))),
          ],
        );
      case 'crop':
        // 자르면서 함께 쓰는 돌리기와 뒤집기를 도구를 바꾸지 않고 누르게 둔다.
        return Row(
          children: [
            const SizedBox(width: 16),
            _turnButton('left'),
            const SizedBox(width: 10),
            _turnButton('horizontal'),
            const SizedBox(width: 4),
            Expanded(child: _buildCropPresetRow()),
          ],
        );
      case 'rotate':
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                for (final (index, id) in const [
                  'left',
                  'right',
                  'horizontal',
                  'vertical',
                ].indexed) ...[
                  if (index > 0) const SizedBox(width: 18),
                  _turnButton(id),
                ],
              ],
            ),
            const SizedBox(height: 4),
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
            _item(Icons.arrow_upward_rounded, S.get('editor.expand_top'),
                _expandTop, 0, 0.5, (v) => _expandTop = v,
                format: EditorSlider.percent),
            _item(Icons.arrow_downward_rounded, S.get('editor.expand_bottom'),
                _expandBottom, 0, 0.5, (v) => _expandBottom = v,
                format: EditorSlider.percent),
            _item(Icons.arrow_back_rounded, S.get('editor.expand_left'),
                _expandLeft, 0, 0.5, (v) => _expandLeft = v,
                format: EditorSlider.percent),
            _item(Icons.arrow_forward_rounded, S.get('editor.expand_right'),
                _expandRight, 0, 0.5, (v) => _expandRight = v,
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
            _followPreview();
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
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                      color: EditorColors.text,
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
                        fontSize: 13,
                        color: EditorColors.textDim,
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
                  _item(Icons.light_mode_rounded, S.get('editor.brightness'),
                      _selBright, -100, 100, (v) => _selBright = v),
                  _item(Icons.contrast_rounded, S.get('editor.contrast'),
                      _selContrast, -100, 100, (v) => _selContrast = v),
                  _item(Icons.water_drop_outlined, S.get('editor.saturation'),
                      _selSat, -100, 100, (v) => _selSat = v),
                  _item(Icons.adjust_rounded, S.get('editor.radius'),
                      _selRadius, 0.1, 0.8, (v) => _selRadius = v,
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
              _item(
                  Icons.light_mode_rounded,
                  S.get('editor.brightness'),
                  _editState.skyBrightness,
                  -100,
                  100,
                  (v) => _editState.skyBrightness = v),
              _item(
                  Icons.water_drop_outlined,
                  S.get('editor.saturation'),
                  _editState.skySaturation,
                  -100,
                  100,
                  (v) => _editState.skySaturation = v),
              _item(
                  Icons.thermostat_rounded,
                  S.get('editor.sky_warmth'),
                  _editState.skyWarmth,
                  -100,
                  100,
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
                        fontSize: 13,
                        height: 1.35,
                        color: EditorColors.textDim,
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
          _item(Icons.blur_on_rounded, S.get('editor.max_blur'), _tiltMaxBlur,
              0, 20, (v) {
            _tiltActive = v > 0;
            _tiltMaxBlur = v;
          }, neutral: 8),
          _item(Icons.center_focus_strong_rounded,
              S.get('editor.focus_position'), _tiltFocusCenter, 0, 1, (v) {
            _tiltActive = true;
            _tiltFocusCenter = v;
          }, neutral: 0.5, format: EditorSlider.percent),
          _item(Icons.height_rounded, S.get('editor.band_width'),
              _tiltBandWidth, 0.1, 0.6, (v) {
            _tiltActive = true;
            _tiltBandWidth = v;
          }, neutral: 0.3, format: EditorSlider.percent),
        ]);
      case 'lens_blur':
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _hint(S.get('editor.lens_blur_hint')),
            _slider(_item(Icons.center_focus_strong_rounded,
                S.get('editor.focus_depth'), _lensFocusDepth, 0, 1, (v) {
              _lensActive = _lensMaxRadius > 0;
              _lensFocusDepth = v;
            }, format: EditorSlider.percent)),
            _slider(_item(Icons.blur_on_rounded, S.get('editor.blur_radius'),
                _lensMaxRadius, 0, 20, (v) {
              _lensActive = v > 0;
              _lensMaxRadius = v;
            }, neutral: 8)),
          ],
        );
      case 'dehaze':
        return _slider(_renderedItem(Icons.foggy, S.get('tool.dehaze'),
            _params.dehaze, 0, 100, (v) => _params.copyWith(dehaze: v)));
      case 'vignette':
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _hint(S.get('vignette.hint')),
            _slider(_liveItem(
                Icons.vignette_rounded,
                S.get('vignette.strength'),
                _params.vignette,
                0,
                100,
                (v) => _params.copyWith(vignette: v))),
            _slider(_liveItem(
                Icons.zoom_out_map_rounded,
                S.get('vignette.size'),
                _params.vignetteSize,
                0,
                100,
                // 아직 어둡지 않으면 크기를 바꿔도 보이지 않는다.
                (v) => _params.copyWith(
                    vignetteSize: v,
                    vignette: _params.vignette == 0 ? 40 : null),
                neutral: 50)),
          ],
        );
      case 'grain':
        return GrainPanel(
          params: _params,
          onChanged: (p) {
            _mutate(() => _params = p);
            _followPreview();
          },
        );
      case 'split_toning':
        return SplitToningPanel(
          params: _params,
          onChanged: (p) {
            _mutate(() => _params = p);
            _followPreview();
          },
        );
      case 'noise':
        return NoisePanel(
          params: _params,
          onChanged: (p) {
            _mutate(() => _params = p);
            _followPreview();
          },
        );
      case 'glow':
        return GlowPanel(
          params: _params,
          onChanged: (p) {
            _mutate(() => _params = p);
            _followPreview();
          },
        );
      case 'portrait':
        return _buildPortraitPanel();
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
            _followPreview();
          },
          onFrameIndex: (fi) {
            _mutate(() => _frameIndex = fi);
            _renderPreview();
          },
          onText: (t) {
            _mutate(() => _overlayText = t);
            _followPreview();
          },
          onTextSize: (ts) {
            _mutate(() => _textSize = ts);
            _followPreview();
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
            _followPreview();
          },
          onFrameIndex: (fi) {
            _mutate(() => _frameIndex = fi);
            _renderPreview();
          },
          onText: (t) {
            _mutate(() => _overlayText = t);
            _followPreview();
          },
          onTextSize: (ts) {
            _mutate(() => _textSize = ts);
            _followPreview();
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
            _followPreview();
          },
          onFrameIndex: (fi) {
            _mutate(() => _frameIndex = fi);
            _renderPreview();
          },
          onText: (t) {
            _mutate(() => _overlayText = t);
            _followPreview();
          },
          onTextSize: (ts) {
            _mutate(() => _textSize = ts);
            _followPreview();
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
            _followPreview();
          },
        );
      case 'halation':
        return HalationPanel(
          params: _params,
          onChanged: (p) {
            _mutate(() => _params = p);
            _followPreview();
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
            _followPreview();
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
            _followPreview();
          },
        );
      default:
        return const SizedBox.shrink();
    }
  }
}

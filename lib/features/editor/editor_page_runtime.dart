part of 'editor_page.dart';

extension _EditorRuntimeActions on _EditorPageState {
  Future<void> _loadFavoritesAndTip() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final list = prefs.getStringList('favorite_tool_ids');
      if (list != null) {
        _mutate(() {
          _favoriteToolIds = list;
        });
      }
      final dismissed = prefs.getBool('favorite_tip_dismissed') ?? false;
      _mutate(() {
        _showFavoriteTip = !dismissed;
      });
    } catch (error, stackTrace) {
      ErrorLogger.log(
        'Editor favorites could not be loaded; using defaults',
        error.runtimeType,
        stackTrace,
      );
    }
  }

  Future<void> _saveFavoriteTools() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList('favorite_tool_ids', _favoriteToolIds);
    } catch (error, stackTrace) {
      ErrorLogger.log(
        'Editor favorite tools could not be saved',
        error.runtimeType,
        stackTrace,
      );
    }
  }

  Future<void> _saveFavoriteTipDismissed() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool('favorite_tip_dismissed', true);
    } catch (error, stackTrace) {
      ErrorLogger.log(
        'Editor favorite tip state could not be saved',
        error.runtimeType,
        stackTrace,
      );
    }
  }

  Future<void> _loadEditorState() async {
    try {
      await _loadFavoritesAndTip();
      final flags = await FeatureFlagsService.create();
      // Each source is fetched independently so a failure in one does not
      // prevent the others from loading (favorites and saved adjustments
      // should survive a corrupt custom-preset file).
      final customPresets = await FilterRepositoryImpl()
          .getCustomPresets()
          .catchError((Object error, StackTrace stackTrace) {
        ErrorLogger.log(
          'Custom presets unavailable during editor initialization',
          error.runtimeType,
          stackTrace,
        );
        return <FilterPreset>[];
      });
      final presets = [
        ...customPresets,
        ...BuiltinPresets.all,
      ];
      final favIds = await _favRepo.getFavoriteIds().catchError(
        (Object error, StackTrace stackTrace) {
          ErrorLogger.log(
            'Favorite filters unavailable during editor initialization',
            error.runtimeType,
            stackTrace,
          );
          return <String>{};
        },
      );
      final customAdjs = await _adjRepo.getAll().catchError(
        (Object error, StackTrace stackTrace) {
          ErrorLogger.log(
            'Custom adjustments unavailable during editor initialization',
            error.runtimeType,
            stackTrace,
          );
          return <CustomAdjustment>[];
        },
      );

      FilterPreset? initialPreset;
      if (widget.initialPresetId != null) {
        for (final preset in presets) {
          if (preset.id == widget.initialPresetId) {
            initialPreset = preset;
            break;
          }
        }
      }

      final initialLut = initialPreset == null
          ? null
          : await loadLutBytes(initialPreset.lutPath);

      if (!mounted) return;
      _mutate(() {
        _adService = FullScreenAdService(flags);
        _allPresets = presets;
        _selectedPreset = initialPreset;
        _params = initialPreset?.params ?? AdjustParams.zero;
        _intensity = initialPreset?.defaultIntensity ?? 1.0;
        _lutBytes = initialLut;
        _favoriteFilterIds = favIds;
        _customAdjustments = customAdjs;
        _history.reset();
        _syncCurvesFromParams();
      });
      _liveParamsNotifier.value = _params;
      _liveIntensityNotifier.value = _intensity;
      _preloadPresetLuts(presets);
      await _restoreDraft(presets);
    } catch (error, stackTrace) {
      ErrorLogger.log(
        'Editor initialization degraded to built-in presets',
        error.runtimeType,
        stackTrace,
      );
      if (!mounted) return;
      _mutate(() {
        _allPresets = BuiltinPresets.all;
      });
    }

    if (widget.imagePath != null) {
      await _renderPreview();
    }
  }

  Future<void> _selectPreset(FilterPreset? preset) async {
    // '원본'은 필터를 빼는 것과 같다.
    if (preset != null && preset.lutPath.isEmpty && preset.params.isZero) {
      preset = null;
    }
    final next = preset;
    final token = ++_presetSelectToken;
    _mutate(() {
      _params = paramsAfterPresetChange(
        current: _params,
        previous: _selectedPreset,
        next: next,
      );
      _selectedPreset = next;
      _intensity = next?.defaultIntensity ?? 1.0;
      _lutBytes = null;
      _syncCurvesFromParams();
    });
    _liveParamsNotifier.value = _params;
    _liveIntensityNotifier.value = _intensity;

    final lutBytes =
        next == null ? null : await _loadLutBytesCached(next.lutPath);
    if (!mounted || token != _presetSelectToken) return;
    _mutate(() {
      _lutBytes = lutBytes;
    });
    await _renderPreview();
  }

  Future<void> _selectPresetForPreview(FilterPreset? preset) async {
    // Filters are transactional like every other editing tool. Selecting one
    // only changes the preview; the check in the bottom bar commits it.
    if (!_isToolActive) {
      _activateTool('filter', S.get('nav.filters'));
    }
    await _selectPreset(preset);
  }

  void _debouncedPreview() {
    _previewScheduler.debounce(
      const Duration(milliseconds: 32),
      () => unawaited(_renderPreview()),
    );
  }

  void _setComparePreviewVisible(bool visible) {
    if (_showComparePreview == visible) return;
    if (!visible) _compareLocked = false;
    _mutate(() => _showComparePreview = visible);
    if (visible) unawaited(_prepareOriginal());
  }

  /// 사진을 길게 누르고 있는 동안 원본을 보여 준다.
  void _holdOriginal(bool holding) {
    if (holding) hapticLight();
    _setComparePreviewVisible(holding);
  }

  Future<ui.Image> _imgToUiImage(img.Image image) async {
    final rgbaBytes = image.getBytes(order: img.ChannelOrder.rgba);
    final codec = await ui.ImageDescriptor.raw(
      await ui.ImmutableBuffer.fromUint8List(rgbaBytes),
      width: image.width,
      height: image.height,
      pixelFormat: ui.PixelFormat.rgba8888,
    ).instantiateCodec();
    final frame = await codec.getNextFrame();
    return frame.image;
  }

  Future<void> _startLiveSliding() async {
    if (_slideGestureActive) return;
    _slideGestureActive = true;
    final prepareToken = ++_livePrepareToken;

    if (_liveBaseCacheImage != null) {
      if (mounted) _mutate(() => _isSliding = true);
      return;
    }

    try {
      final decoded = await _decodedSourceImage();
      if (decoded == null) return;
      final preview = _previewBaseImage(decoded);

      final resources = await _resourcePreparer.prepare(
        EditorResourcePreparationRequest(
          recipe: _currentRenderRecipe(),
          maskSource: preview,
          maskSourceKey: _previewBaseKey(),
          targetGeometry: EditorTargetGeometry(
              width: preview.width, height: preview.height),
          frameIndex: _frameIndex,
          blendImagePath: _blendImagePath,
          preparePortraitMask: _portraitActive,
          prepareTextOverlay: true,
        ),
      );

      // Keep only effects that require neighbour samples or multiple passes.
      // Everything else is applied exactly once by the live GPU shader.
      final onlyCpuParams = AdjustParams(
        sharpen: _params.sharpen,
        structure: _params.structure,
        clarity: _params.clarity,
        luminanceNR: _params.luminanceNR,
        colourNR: _params.colourNR,
        nrDetail: _params.nrDetail,
        glowStrength: _params.glowStrength,
        glowSaturation: _params.glowSaturation,
        glowWarmth: _params.glowWarmth,
        hdrStrength: _params.hdrStrength,
        hdrSaturation: _params.hdrSaturation,
        lightLeakStrength: _params.lightLeakStrength,
        lightLeakAngle: _params.lightLeakAngle,
        lightLeakWarmth: _params.lightLeakWarmth,
        halationStrength: _params.halationStrength,
        halationThreshold: _params.halationThreshold,
        halationWarmth: _params.halationWarmth,
      );

      final gpuContext = GpuIsolateContext.capture(
          RemoteConfigService.instance.gpuOpsIosEnabled);
      final workerParams = _PreviewParams(
        rootIsolateToken: gpuContext.rootToken,
        gpuOpsEnabled: gpuContext.enabled,
        width: preview.width,
        height: preview.height,
        imageBytes: preview.getBytes(order: img.ChannelOrder.rgba),
        recipe: _currentRenderRecipe(
          adjustParams: onlyCpuParams,
          lutBytes: null,
          overrideLutBytes: true,
          intensity: 0,
        ),
        resources: resources.renderResources,
      );

      final renderedImgBytes = await compute(_previewWorker, workerParams);
      final renderedImg = img.decodeImage(renderedImgBytes);
      if (renderedImg != null) {
        final uiImg = await _imgToUiImage(renderedImg);
        final lutAtlas = await buildLutAtlas(_lutBytes);
        final curve1D = await buildCurve1DTexture(_params);
        final lumCurve = await buildLumCurveTexture(_params);
        if (!mounted ||
            !_slideGestureActive ||
            prepareToken != _livePrepareToken) {
          uiImg.dispose();
          lutAtlas?.dispose();
          curve1D.dispose();
          lumCurve.dispose();
          return;
        }
        _mutate(() {
          _disposeLiveImages(afterFrame: true);
          _liveBaseCacheImage = uiImg;
          _liveLutAtlas = lutAtlas;
          _liveCurve1D = curve1D;
          _liveLumCurve = lumCurve;
          _isSliding = true;
        });
      }
    } on GpuWorkInterrupted {
      // Keep the existing preview when foreground GPU permission is withdrawn.
    } catch (error, stackTrace) {
      // CPU preview updates continue while the live GPU path is unavailable.
      ErrorLogger.log(
        'Live GPU preview unavailable; continuing with CPU preview',
        error.runtimeType,
        stackTrace,
      );
    }
  }

  void _updateLiveSliding(AdjustParams newParams) {
    _liveParamsNotifier.value = newParams;
  }

  void _endLiveSliding() {
    _slideGestureActive = false;
    _livePrepareToken++;
    _mutate(() {
      _isSliding = false;
      _disposeLiveImages(afterFrame: true);
    });
    _liveParamsNotifier.value = _params;
    unawaited(_renderPreview());
  }

  void _disposeLiveImages({bool afterFrame = false}) {
    final images = <ui.Image?>[
      _liveBaseCacheImage,
      _liveLutAtlas,
      _liveCurve1D,
      _liveLumCurve,
    ];
    _liveBaseCacheImage = null;
    _liveLutAtlas = null;
    _liveCurve1D = null;
    _liveLumCurve = null;

    void disposeImages() {
      for (final image in images) {
        image?.dispose();
      }
    }

    if (afterFrame) {
      WidgetsBinding.instance.addPostFrameCallback((_) => disposeImages());
    } else {
      disposeImages();
    }
  }

  Future<Uint8List?> _loadLutBytesCached(String? lutPath) async {
    if (lutPath == null || lutPath.isEmpty) return null;
    if (_lutByteCache.containsKey(lutPath)) {
      // Re-insert to mark as recently used (LRU).
      final cached = _lutByteCache.remove(lutPath);
      _lutByteCache[lutPath] = cached;
      return cached;
    }
    final bytes = await loadLutBytes(lutPath);
    while (_lutByteCache.length >= 16) {
      _lutByteCache.remove(_lutByteCache.keys.first);
    }
    _lutByteCache[lutPath] = bytes;
    return bytes;
  }

  void _preloadPresetLuts(List<FilterPreset> presets) {
    // Avoid saturating startup I/O with every large LUT. The small warm cache
    // covers the first interactions; all remaining LUTs load on demand.
    for (final preset
        in presets.where((preset) => preset.lutPath.isNotEmpty).take(4)) {
      if (preset.lutPath.isEmpty) continue;
      unawaited(_loadLutBytesCached(preset.lutPath));
    }
  }

  void _syncCurvesFromParams() {
    _editState.syncCurvesFromParams();
  }

  void _scheduleDraftSave() {
    if (widget.imagePath == null) return;
    _draftSaveDebounce?.cancel();
    _draftSaveDebounce =
        Timer(const Duration(milliseconds: 500), () => _saveDraft());
  }

  Future<void> _saveDraft() async {
    final imagePath = widget.imagePath;
    if (imagePath == null) return;
    try {
      // 열어만 본 사진은 남기지 않는다. 도구를 만지다 취소한 것도 지운다.
      if (_history.operations.isEmpty && !_isToolActive) {
        if (_draftWritten) await _draftStore.remove(imagePath);
        _draftWritten = false;
        return;
      }
      _draftWritten = true;
      await _draftStore.save(imagePath: imagePath, draft: _draftJson());
    } on EditorDraftStorageException catch (e, stackTrace) {
      ErrorLogger.log(
          'Editor draft persistence failed (${e.operation})', e, stackTrace);
      // Draft persistence must never block editing.
    }
  }

  Future<void> _restoreDraft(List<FilterPreset> presets) async {
    final imagePath = widget.imagePath;
    if (imagePath == null) return;
    try {
      final json = await _draftStore.read(
        imagePath: imagePath,
        initialPresetId: widget.initialPresetId,
      );
      if (json == null) return;

      final rawSnapshot = json['snapshot'];
      if (rawSnapshot is Map) {
        final snapshot = EditorStateSnapshot.fromDraftJson(
          Map<String, dynamic>.from(rawSnapshot),
        );
        final preset = _presetForId(snapshot.presetId);
        final lutBytes =
            preset == null ? null : await _loadLutBytesCached(preset.lutPath);
        EditorHistoryState? restoredHistory;
        if (json['editSession'] is Map<String, dynamic>) {
          restoredHistory = EditorHistoryController.parseJson(
            json['editSession'] as Map<String, dynamic>,
            expectedImageUri: imagePath,
          );
        }
        if (!mounted) return;
        _mutate(() {
          _applyEditorState(snapshot);
          _localSubTab = _enumByName(
            _LocalSubTab.values,
            snapshot.localSubTabName,
            _LocalSubTab.tiltShift,
          );
          _selectedPreset = preset;
          _lutBytes = lutBytes;
          if (restoredHistory != null) _history.restore(restoredHistory);
          if (json['savedCursor'] == _history.cursor) {
            _savedOperation = _history.activeOperation;
          }
        });
        _liveParamsNotifier.value = _params;
        _liveIntensityNotifier.value = _intensity;
        return;
      }

      final presetId = json['selectedPresetId'] as String?;
      FilterPreset? preset;
      if (presetId != null) {
        for (final p in presets) {
          if (p.id == presetId) {
            preset = p;
            break;
          }
        }
      }
      final lutBytes =
          preset == null ? null : await _loadLutBytesCached(preset.lutPath);
      EditorHistoryState? restoredHistory;
      if (json['editSession'] is Map<String, dynamic>) {
        restoredHistory = EditorHistoryController.parseJson(
          json['editSession'] as Map<String, dynamic>,
          expectedImageUri: imagePath,
        );
      }

      if (!mounted) return;
      _mutate(() {
        _selectedPreset = preset;
        _params =
            AdjustParams.fromJson(json['adjustParams'] as Map<String, dynamic>);
        _syncCurvesFromParams();
        _intensity = _doubleFromJson(json['intensity'], 1.0);
        _effect = _enumByName(ArtisticEffect.values, json['effect'] as String?,
            ArtisticEffect.none);
        _effectStrength = _doubleFromJson(json['effectStrength'], 1.0);
        _grainVariant = (json['grainVariant'] as num?)?.toInt() ?? 3;
        _cropRatio = _enumByName(CropRatioPreset.values,
            json['cropRatio'] as String?, CropRatioPreset.free);
        _cropCenterX = _doubleFromJson(json['cropCenterX'], 0.5);
        _cropCenterY = _doubleFromJson(json['cropCenterY'], 0.5);
        _rotation = _doubleFromJson(json['rotation'], 0.0);
        _flipH = json['flipH'] as bool? ?? false;
        _flipV = json['flipV'] as bool? ?? false;
        _perspH = _doubleFromJson(json['perspH'], 0.0);
        _perspV = _doubleFromJson(json['perspV'], 0.0);
        _cropLeft = _doubleFromJson(json['cropLeft'], 0.0);
        _cropTop = _doubleFromJson(json['cropTop'], 0.0);
        _cropRight = _doubleFromJson(json['cropRight'], 1.0);
        _cropBottom = _doubleFromJson(json['cropBottom'], 1.0);
        _expandTop = _doubleFromJson(json['expandTop'], 0.0);
        _expandBottom = _doubleFromJson(json['expandBottom'], 0.0);
        _expandLeft = _doubleFromJson(json['expandLeft'], 0.0);
        _expandRight = _doubleFromJson(json['expandRight'], 0.0);
        _expandMode = json['expandMode'] as String? ?? 'black';
        _localSubTab = _enumByName(_LocalSubTab.values,
            json['localSubTab'] as String?, _LocalSubTab.tiltShift);
        _selActive = json['selActive'] as bool? ?? false;
        _selX = _doubleFromJson(json['selX'], 0.5);
        _selY = _doubleFromJson(json['selY'], 0.5);
        _selBright = _doubleFromJson(json['selBright'], 0.0);
        _selContrast = _doubleFromJson(json['selContrast'], 0.0);
        _selSat = _doubleFromJson(json['selSat'], 0.0);
        _selRadius = _doubleFromJson(json['selRadius'], 0.3);
        _dbActive = json['dbActive'] as bool? ?? false;
        _brushMode = json['brushMode'] as String? ?? 'dodge';
        _dodgeY = _doubleFromJson(json['dodgeY'], 0.25);
        _dodgeRadius = _doubleFromJson(json['dodgeRadius'], 0.25);
        _dodgeStrength = _doubleFromJson(json['dodgeStrength'], 0.3);
        _burnY = _doubleFromJson(json['burnY'], 0.75);
        _burnRadius = _doubleFromJson(json['burnRadius'], 0.25);
        _burnStrength = _doubleFromJson(json['burnStrength'], 0.3);
        _brushStrokes
          ..clear()
          ..addAll(
            (json['brushStrokes'] as List<dynamic>? ?? const []).map(
              (rawStroke) {
                final stroke = rawStroke as Map<String, dynamic>;
                return DodgeBurnStroke(
                  x: _doubleFromJson(stroke['x'], 0.5),
                  y: _doubleFromJson(stroke['y'], 0.5),
                  radius: _doubleFromJson(stroke['radius'], 0.1),
                  strength: _doubleFromJson(stroke['strength'], 0.3),
                  isDodge: stroke['isDodge'] as bool? ?? true,
                );
              },
            ),
          );
        _tiltActive = json['tiltActive'] as bool? ?? false;
        _tiltFocusCenter = _doubleFromJson(json['tiltFocusCenter'], 0.5);
        _tiltBandWidth = _doubleFromJson(json['tiltBandWidth'], 0.3);
        _tiltMaxBlur = _doubleFromJson(json['tiltMaxBlur'], 8.0);
        _lensActive = json['lensActive'] as bool? ?? false;
        _lensFocusDepth = _doubleFromJson(json['lensFocusDepth'], 0.0);
        _lensMaxRadius = _doubleFromJson(json['lensMaxRadius'], 8.0);
        _portraitSmooth = _doubleFromJson(json['portraitSmooth'], 0.0);
        _portraitSpotlight = _doubleFromJson(json['portraitSpotlight'], 0.0);
        _skinTone = _enumByName(
            SkinTone.values, json['skinTone'] as String?, SkinTone.none);
        _skinToneStrength = _doubleFromJson(json['skinToneStrength'], 50.0);
        _blendImagePath = json['blendImagePath'] as String?;
        _blendMode = _enumByName(bm.BlendMode.values,
            json['blendMode'] as String?, bm.BlendMode.lighten);
        _blendOpacity = _doubleFromJson(json['blendOpacity'], 0.5);
        _frameIndex = (json['frameIndex'] as num?)?.toInt() ?? -1;
        _overlayText = json['overlayText'] as String? ?? '';
        _textFontFamily = json['textFontFamily'] as String? ?? 'Montserrat';
        _textSize = _doubleFromJson(json['textSize'], 32.0);
        _textColor = Color(
          (json['textColor'] as num?)?.toInt() ?? Colors.white.toARGB32(),
        );
        _textX = _doubleFromJson(json['textX'], 0.5).clamp(0.0, 1.0);
        _textY = _doubleFromJson(json['textY'], 0.82).clamp(0.0, 1.0);
        _textRotation = _doubleFromJson(json['textRotation'], 0.0);
        _lutBytes = lutBytes;
        if (restoredHistory != null) _history.restore(restoredHistory);
      });
      _liveParamsNotifier.value = _params;
      _liveIntensityNotifier.value = _intensity;
    } on EditorDraftStorageException catch (e, stackTrace) {
      ErrorLogger.log(
          'Editor draft restoration failed (${e.operation})', e, stackTrace);
      // Corrupt or stale drafts are ignored; the editor falls back to defaults.
    } catch (e, stackTrace) {
      ErrorLogger.log('Editor draft payload migration failed', e, stackTrace);
    }
  }

  Map<String, dynamic> _draftJson() => {
        ..._currentEditorState().toDraftJson(
          imagePath: widget.imagePath,
          initialPresetId: widget.initialPresetId,
          history: _history.toJson(),
        ),
        // 저장까지 마친 편집은 홈의 '이어서 편집'에 다시 권하지 않는다.
        if (!_hasUnsavedEdits) 'savedCursor': _history.cursor,
      };

  T _enumByName<T extends Enum>(List<T> values, String? name, T fallback) {
    if (name == null) return fallback;
    return values.firstWhere((v) => v.name == name, orElse: () => fallback);
  }

  double _doubleFromJson(Object? value, double fallback) =>
      value is num ? value.toDouble() : fallback;

  /// 사진의 구도(지우개 제외)를 정하는 값. 도구에 따라 일부 단계를 빼고 그린다.
  String _geometryKey() {
    final tool = _isToolActive ? _activeToolId : null;
    if (tool == 'heal') return '${widget.imagePath}|source';
    return [
      widget.imagePath,
      _expandTop.toStringAsFixed(3),
      _expandBottom.toStringAsFixed(3),
      _expandLeft.toStringAsFixed(3),
      _expandRight.toStringAsFixed(3),
      _expandMode,
      if (_isSpatialTool)
        'untransformed'
      else ...[
        _flipH,
        _flipV,
        _rotation.toStringAsFixed(2),
        _perspH.toStringAsFixed(2),
        _perspV.toStringAsFixed(2),
        if (tool == 'crop')
          'uncropped'
        else ...[
          _cropRatio.name,
          _cropCenterX.toStringAsFixed(4),
          _cropCenterY.toStringAsFixed(4),
          _cropLeft.toStringAsFixed(4),
          _cropTop.toStringAsFixed(4),
          _cropRight.toStringAsFixed(4),
          _cropBottom.toStringAsFixed(4),
        ],
      ],
    ].join('|');
  }

  String _previewBaseKey() => [
        for (final spot in _healSpots)
          '${spot.x.toStringAsFixed(4)},${spot.y.toStringAsFixed(4)},${spot.radius.toStringAsFixed(4)}',
        _geometryKey(),
      ].join(';');

  String _previewPipelineKey() => [
        _previewBaseKey(),
        // Filter / LUT
        _selectedPreset?.id ?? '',
        _intensity.toStringAsFixed(3),
        // Adjust params — content-based key (identity hashCode differs across copyWith calls)
        _params.toJsonString(),
        // Artistic effect
        _effect.name,
        _effectStrength.toStringAsFixed(2),
        _grainVariant,
        // Selective adjust
        _selActive, _selX.toStringAsFixed(3), _selY.toStringAsFixed(3),
        _selBright.toStringAsFixed(2), _selContrast.toStringAsFixed(2),
        _selSat.toStringAsFixed(2), _selRadius.toStringAsFixed(2),
        _selExtras
            .map((p) =>
                '${p.x.toStringAsFixed(3)},${p.y.toStringAsFixed(3)},${p.brightness.toStringAsFixed(1)},${p.contrast.toStringAsFixed(1)},${p.saturation.toStringAsFixed(1)},${p.radius.toStringAsFixed(2)}')
            .join(';'),
        _editState.skyBrightness.toStringAsFixed(1),
        _editState.skySaturation.toStringAsFixed(1),
        _editState.skyWarmth.toStringAsFixed(1),
        _isToolActive && _activeToolId == 'sky' && _skyNeutral,
        _skyModelWanted,
        // Dodge / burn
        _dbActive,
        _dodgeStrength.toStringAsFixed(2), _dodgeY.toStringAsFixed(3),
        _dodgeRadius.toStringAsFixed(2),
        _burnStrength.toStringAsFixed(2), _burnY.toStringAsFixed(3),
        _burnRadius.toStringAsFixed(2),
        // Tilt shift
        _tiltActive, _tiltFocusCenter.toStringAsFixed(3),
        _tiltBandWidth.toStringAsFixed(3), _tiltMaxBlur.toStringAsFixed(2),
        // Lens blur
        _lensActive, _lensFocusDepth.toStringAsFixed(3),
        _lensMaxRadius.toStringAsFixed(2),
        // Portrait
        _portraitSmooth.toStringAsFixed(2),
        _portraitSpotlight.toStringAsFixed(2),
        _skinTone.name, _skinToneStrength.toStringAsFixed(2),
        // Creative
        _blendImagePath ?? '', _blendMode.name,
        _blendOpacity.toStringAsFixed(2),
        _frameIndex,
        _overlayText, _textSize.toStringAsFixed(1), _textColor.toARGB32(),
        _textX.toStringAsFixed(4), _textY.toStringAsFixed(4),
        _textRotation.toStringAsFixed(2),
        _textFontFamily,
        _isToolActive && _activeToolId == 'text',
        // Brush strokes
        _brushStrokes
            .map((s) =>
                '${s.x.toStringAsFixed(3)},${s.y.toStringAsFixed(3)},${s.radius.toStringAsFixed(3)},${s.strength.toStringAsFixed(2)},${s.isDodge}')
            .join(';'),
      ].join('|');

  Future<img.Image?> _decodedSourceImage() async {
    final path = widget.imagePath;
    if (path == null) return null;
    if (_decodedCachePath == path && _decodedCache != null) {
      return _decodedCache!;
    }
    final decoded = decodePhoto(await File(path).readAsBytes());
    _decodedCachePath = path;
    _decodedCache = decoded;
    _healedSource = null;
    _healedStrokes = const [];
    _smallHealed = null;
    _smallHealedOf = null;
    _smallOriginal = null;
    _previewBaseCache = null;
    _previewBaseCacheKey = null;
    _previewRenderCache.clear();
    return decoded;
  }

  img.Image _previewBaseImage(img.Image decoded) {
    final key = _previewBaseKey();
    if (_previewBaseCacheKey == key && _previewBaseCache != null) {
      return _previewBaseCache!;
    }

    final preview = _framedPreview(_editedSource(decoded));

    _previewBaseCacheKey = key;
    _previewBaseCache = preview;
    return preview;
  }

  /// 지우개까지 적용한, 화면 계산에 쓸 사진.
  img.Image _editedSource(img.Image decoded) {
    if (_healSpots.isNotEmpty) {
      return _sourceFor(_applyHealing(decoded), original: false);
    }
    _healedSource = null;
    _healedStrokes = const [];
    _smallHealed = null;
    _smallHealedOf = null;
    return _sourceFor(decoded, original: true);
  }

  static const _previewLongEdge = 720;
  static const _workingLongEdge = 1600;

  /// 지금 도구에 맞는 구도로 자르고 돌려 화면 크기로 줄인다.
  img.Image _framedPreview(
    img.Image source, {
    int longEdge = _previewLongEdge,
  }) {
    // 지우개는 원본 좌표로 찍으므로 자르기·회전·확장 없이 보여 주고, 회전과
    // 원근은 화면이 직접 돌려 보여 주므로 돌리기 전 사진이 필요하다.
    final healing = _isToolActive && _activeToolId == 'heal';
    final cropping = _isToolActive && _activeToolId == 'crop';
    return EditorRenderer.preparePreviewSource(
      source,
      _currentRenderRecipe(),
      maxLongEdge: longEdge,
      skipHeal: true,
      skipExpand: healing,
      skipTransforms: healing || _isSpatialTool,
      skipCrop: healing || cropping || _isSpatialTool,
    );
  }

  /// 원본 크기 그대로 자르고 돌리면 화면이 멈칫한다. 화면 계산은 줄인 사진으로
  /// 하되, 아주 작게 잘라 낸 때만 원본을 써서 흐려지지 않게 한다.
  img.Image _sourceFor(img.Image full, {required bool original}) {
    final longest = math.max(full.width, full.height);
    final wholeView = _isSpatialTool ||
        (_isToolActive && (_activeToolId == 'crop' || _activeToolId == 'heal'));
    final kept = wholeView
        ? 1.0
        : math.min(_cropRight - _cropLeft, _cropBottom - _cropTop);
    if (longest <= _workingLongEdge || kept < 0.45) return full;
    if (original) return _smallOriginal ??= _shrink(full);
    if (!identical(_smallHealedOf, full)) {
      _smallHealed = _shrink(full);
      _smallHealedOf = full;
    }
    return _smallHealed!;
  }

  img.Image _shrink(img.Image full) {
    final scale = _workingLongEdge / math.max(full.width, full.height);
    return img.copyResize(
      full,
      width: (full.width * scale).round(),
      height: (full.height * scale).round(),
      interpolation: img.Interpolation.average,
    );
  }

  /// 지우개는 원본 크기에서 적용해 저장 결과와 같은 조각을 고르게 한다. 앞서
  /// 지운 것은 다시 계산하지 않고 새로 찍은 것만 더한다.
  img.Image _applyHealing(img.Image decoded) {
    final done = _healedStrokes;
    final previous = _healedSource;
    var reusable = previous != null && done.length <= _healSpots.length;
    for (var i = 0; reusable && i < done.length; i++) {
      reusable = identical(done[i], _healSpots[i]);
    }
    final base = reusable ? previous! : decoded;
    final added = _healSpots.skip(reusable ? done.length : 0);
    final healed = added.isEmpty
        ? base
        : applyHealSpots(base, [
            for (final spot in added)
              HealSpot(x: spot.x, y: spot.y, radius: spot.radius),
          ]);
    _healedSource = healed;
    _healedStrokes = List.of(_healSpots);
    return healed;
  }

  /// 지금 화면과 같은 구도의 보정 전 사진을 준비한다. 지운 것도 되돌려 보인다.
  Future<void> _prepareOriginal() async {
    final decoded = _decodedCache;
    final key = _geometryKey();
    if (decoded == null || _isSpatialTool || _originalKey == key) return;
    _originalKey = key;
    final base = _healSpots.isEmpty
        ? _previewBaseImage(decoded)
        : _framedPreview(_sourceFor(decoded, original: true));
    final image = await _imgToUiImage(base);
    if (!mounted || _originalKey != key) {
      image.dispose();
      return;
    }
    final old = _originalImage;
    _mutate(() => _originalImage = image);
    _disposeAfterFrame(old);
  }

  void _disposeAfterFrame(ui.Image? image) {
    if (image == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) => image.dispose());
  }

  /// 다 그린 사진을 화면에 올린다. 구도가 바뀌었으면 새 그림을 먼저 풀어 두고
  /// 바꿔, 예전 구도의 사진이 한순간 비치지 않게 한다.
  Future<void> _showRendered(
    Uint8List bytes, {
    required String geometryKey,
    required Size size,
    required bool spatial,
    required int token,
  }) async {
    if (spatial) {
      final codec = await ui.instantiateImageCodec(bytes);
      final frame = await codec.getNextFrame();
      codec.dispose();
      if (!mounted || !_previewScheduler.isLatest(token) || !_isSpatialTool) {
        frame.image.dispose();
        return;
      }
      final old = _spatialImage;
      _mutate(() {
        _spatialImage = frame.image;
        _shownGeometryKey = geometryKey;
      });
      _disposeAfterFrame(old);
      return;
    }
    if (geometryKey != _shownGeometryKey && mounted) {
      await precacheImage(MemoryImage(bytes), context);
      if (!mounted || !_previewScheduler.isLatest(token)) return;
    }
    final old = _spatialImage;
    _mutate(() {
      _previewBytes = bytes;
      _shownGeometryKey = geometryKey;
      _shownImageSize = size;
      _spatialImage = null;
    });
    _disposeAfterFrame(old);
  }

  /// 확대한 동안에는 같은 보정을 더 큰 사진에 적용해 선명하게 보여 준다.
  void _scheduleZoomDetail() {
    _zoomDetailTimer?.cancel();
    if (!_zoom.isZoomed || !_canRenderDetail) return;
    _zoomDetailTimer = Timer(const Duration(milliseconds: 250), () {
      if (!mounted || !_zoom.isZoomed || _isSliding || _processingPreview) {
        return;
      }
      _renderPreview(detail: true);
    });
  }

  /// 흐림·선명도·입자처럼 픽셀 크기에 따라 세기가 달라지는 효과가 켜져 있으면
  /// 확대했을 때 느낌이 바뀌므로 원래 크기 그대로 보여 준다.
  bool get _canRenderDetail {
    final p = _params;
    return p.sharpen == 0 &&
        p.structure == 0 &&
        p.clarity == 0 &&
        p.luminanceNR == 0 &&
        p.colourNR == 0 &&
        p.grainStrength == 0 &&
        p.glowStrength == 0 &&
        p.hdrStrength == 0 &&
        p.halationStrength == 0 &&
        _effect == ArtisticEffect.none &&
        !_tiltActive &&
        !_lensActive &&
        !_portraitActive &&
        _blendImagePath == null &&
        _frameIndex < 0 &&
        _overlayText.isEmpty;
  }

  bool get _portraitActive =>
      _portraitSmooth > 0 ||
      _portraitSpotlight > 0 ||
      _skinTone != SkinTone.none;

  /// Lazily loads SelfieSegmenter when Portrait effects are in use.
  Future<void> _ensureSegmenter() async {
    if (_segmenter != null || _segmenterLoading) return;
    if (!AiManager.instance.selfieReady) return;
    _segmenterLoading = true;
    try {
      final path = AiManager.instance.pathOf(kModelSelfie.key);
      if (path != null) {
        _segmenter = await SelfieSegmenter.load(path);
      }
    } finally {
      _segmenterLoading = false;
    }
  }

  /// Returns a segmentation mask for [preview], using a cached result when the
  /// base image hasn't changed. If the on-device model is unavailable, return
  /// an empty mask rather than guessing a face-shaped area in the middle of
  /// every photo.
  Future<Float32List> _getSegmentMask(img.Image preview, String baseKey) async {
    if (_segmentMaskBaseKey == baseKey && _segmentMask != null) {
      return _segmentMask!;
    }
    await _ensureSegmenter();
    final seg = _segmenter;
    // SelfieSegmenter.segment() is synchronous (TFLite runs on this isolate).
    // We run it on the main isolate so the interpreter stays alive; the result
    // Float32List is then passed as plain data into compute().
    final mask = seg != null
        ? seg.segment(preview).data
        : Float32List(preview.width * preview.height);
    _segmentMask = mask;
    _segmentMaskBaseKey = baseKey;
    return mask;
  }

  Future<void> _renderPreview({bool detail = false}) async {
    if (widget.imagePath == null) return;
    _zoomDetailTimer?.cancel();
    // 미리보기를 다시 그린다는 것은 편집이 바뀌었다는 뜻이다. 앱이 갑자기 꺼져도
    // 이어서 편집할 수 있게 바로 저장을 예약한다.
    if (!detail) _scheduleDraftSave();
    final renderToken = _previewScheduler.beginRequest();
    if (_processingPreview) {
      _previewPending = true;
      return;
    }
    _previewPending = false;
    _mutate(() => _processingPreview = true);

    try {
      final decoded = await _decodedSourceImage();
      if (decoded == null) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
                content: Text(S.get('editor.invalid_image')),
                behavior: SnackBarBehavior.floating),
          );
        }
        // No return — fall through to finally so _previewPending
        // re-dispatch below is still reached.
        return;
      }
      final base = _previewBaseImage(decoded);
      final preview = detail
          ? _framedPreview(
              _editedSource(decoded),
              longEdge: _workingLongEdge,
            )
          : base;
      final baseKey = _previewBaseKey();
      final geometryKey = _geometryKey();
      final spatial = _isSpatialTool;
      final shownSize = Size(base.width.toDouble(), base.height.toDouble());
      // 누르는 순간 바로 보이도록 원본도 같은 구도로 미리 준비해 둔다.
      if (_canCompare) unawaited(_prepareOriginal());
      final previewKey = '${_previewPipelineKey()}|$detail';
      final cachedPreview = _previewRenderCache[previewKey];
      if (cachedPreview != null) {
        // Re-insert to mark as recently used (LRU order).
        _previewRenderCache.remove(previewKey);
        _previewRenderCache[previewKey] = cachedPreview;
        if (mounted && _previewScheduler.isLatest(renderToken)) {
          await _showRendered(
            cachedPreview,
            geometryKey: geometryKey,
            size: shownSize,
            spatial: spatial,
            token: renderToken,
          );
        }
        if (!detail) _scheduleZoomDetail();
        return;
      }

      // 글자는 화면에서 바로 고치고, 회전 중에는 글자와 액자가 사진과 함께
      // 돌아가 보이지 않도록 뺀다.
      final hideOverlays =
          spatial || (_isToolActive && _activeToolId == 'text');
      final recipe = _currentRenderRecipe();
      final resources = await _resourcePreparer.prepare(
        EditorResourcePreparationRequest(
          recipe: recipe,
          maskSource: preview,
          maskSourceKey: detail ? '$baseKey|detail' : baseKey,
          targetGeometry: EditorTargetGeometry(
              width: preview.width, height: preview.height),
          frameIndex: spatial ? -1 : _frameIndex,
          blendImagePath: _blendImagePath,
          preparePortraitMask: _portraitActive,
          prepareTextOverlay: !hideOverlays,
          prepareSkyMask: _skyModelWanted,
        ),
      );

      final previewRaw = preview.getBytes(order: img.ChannelOrder.rgba);
      final gpuContext = GpuIsolateContext.capture(
          RemoteConfigService.instance.gpuOpsIosEnabled);
      final params = _PreviewParams(
        rootIsolateToken: gpuContext.rootToken,
        gpuOpsEnabled: gpuContext.enabled,
        width: preview.width,
        height: preview.height,
        imageBytes: previewRaw,
        recipe: recipe,
        resources: resources.renderResources,
        overlayTextOverride: hideOverlays ? '' : null,
      );
      final execution = await _previewScheduler.execute(
        params,
        token: renderToken,
      );
      // Stale token: a newer render was queued — discard this result but
      // still fall through so the pending re-dispatch fires.
      if (!mounted || !execution.isLatest) return;
      final bytes = execution.value;
      // Evict oldest entry (insertion-order) to keep cache at ≤24 entries.
      while (_previewRenderCache.length >= 24) {
        _previewRenderCache.remove(_previewRenderCache.keys.first);
      }
      // 확대용 큰 그림은 메모리를 많이 써서 따로 모아 두지 않는다.
      if (!detail) _previewRenderCache[previewKey] = bytes;
      await _showRendered(
        bytes,
        geometryKey: geometryKey,
        size: shownSize,
        spatial: spatial,
        token: renderToken,
      );
      if (!detail) _scheduleZoomDetail();
    } on GpuWorkInterrupted {
      // A background transition cancels this render without a CPU retry.
    } catch (e, stackTrace) {
      ErrorLogger.log('Preview rendering failed', e, stackTrace);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(S.get('editor.preview_update_failed')),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } finally {
      if (mounted) _mutate(() => _processingPreview = false);
      // Re-dispatch any queued render that arrived while we were processing.
      if (_previewPending && mounted) {
        _previewPending = false;
        unawaited(_renderPreview());
      }
    }
  }

  Future<Uint8List?> _loadFrameBytes(int frameIndex) async {
    if (frameIndex < 0 || frameIndex >= _frameAssets.length) return null;
    try {
      final data = await rootBundle.load(_frameAssets[frameIndex]);
      return data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
    } catch (e, stackTrace) {
      ErrorLogger.log(
          'Frame asset unavailable (index: $frameIndex)', e, stackTrace);
      return null;
    }
  }

  /// Loads the blend source before crossing a render isolate boundary.
  /// The renderer only accepts bytes, never a local path, so preview and
  /// export cannot diverge because one path happened to re-read the file.
  Future<Uint8List?> _loadBlendImageBytesForPath(String blendPath) async {
    if (_blendImageCachedPath == blendPath && _blendImageCachedBytes != null) {
      return _blendImageCachedBytes;
    }
    try {
      final bytes = await File(blendPath).readAsBytes();
      _blendImageCachedPath = blendPath;
      _blendImageCachedBytes = bytes;
      return bytes;
    } catch (error, stackTrace) {
      ErrorLogger.log(
        'Blend source could not be loaded; omitting blend layer',
        error.runtimeType,
        stackTrace,
      );
      return null;
    }
  }

  Future<EditorPortraitMaskResource?> _preparePortraitMask(
    img.Image source,
    String sourceKey,
  ) async {
    final mask = await _getSegmentMask(source, sourceKey);
    return EditorPortraitMaskResource(
      data: mask,
      width: source.width,
      height: source.height,
    );
  }

  Future<void> _export({bool share = false}) async {
    if (_exporting) return;
    if (_adService != null) {
      await _adService!.show(FullScreenAdTrigger.applyOrExport);
    }
    if (!mounted) return;

    _mutate(() {
      _exporting = true;
      _exportProgress = 0;
      _exportForShare = share;
    });

    try {
      final result = await _mediaExportCoordinator.export(
        share: share,
        shareOrigin: () {
          final box = _shareButtonKey.currentContext?.findRenderObject();
          if (box is! RenderBox || !box.attached || !box.hasSize) return null;
          return box.localToGlobal(Offset.zero) & box.size;
        },
        buildRequest: _buildExportRequest,
        onProgress: (progress) {
          if (mounted) _mutate(() => _exportProgress = progress);
        },
        onRetryAtLowerResolution: (dimension) {
          if (!mounted) return;
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(S
                  .get('editor.export_retry_lower_resolution')
                  .replaceAll('{n}', '$dimension')),
              duration: const Duration(seconds: 2),
              behavior: SnackBarBehavior.floating,
            ),
          );
        },
      );
      if (!result.cancelled && mounted) {
        _mutate(() {
          _exportProgress = 1.0;
          _savedOperation = _history.activeOperation;
        });
        _scheduleDraftSave();
        hapticMedium();
        if (!share) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(S.get('editor.saved_to_gallery')),
              behavior: SnackBarBehavior.floating,
            ),
          );
        }
      }
    } catch (error, stackTrace) {
      final failure = EditorExportFailure.fromError(error);
      ErrorLogger.log(
        'Editor media export failed (${failure.kind.name})',
        failure.diagnostic,
        stackTrace,
      );
      if (failure.kind == EditorExportFailureKind.systemInterrupted) {
        _pendingExportInterruption = failure;
        if (WidgetsBinding.instance.lifecycleState ==
            AppLifecycleState.resumed) {
          _showExportInterruption();
        }
      } else if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content:
                Text('${S.get('editor.save_failed')}: ${failure.userMessage}'),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } finally {
      if (mounted) {
        _mutate(() {
          _exporting = false;
          _exportProgress = 0;
        });
      }
    }
  }

  Future<EditorExportRequest> _buildExportRequest(
      EditorMediaExportAttempt attempt) async {
    final fullDecoded = await _decodedSourceImage();
    // 하늘 도구를 연 채로 내보내도 영역 확인용 붉은 표시는 결과에 들어가지 않는다.
    final recipe = _currentRenderRecipe(forExport: true);
    final resources = fullDecoded == null
        ? const EditorPreparedResources(
            renderResources: EditorRenderResources(),
            targetGeometry: EditorTargetGeometry(width: 0, height: 0),
          )
        : await _resourcePreparer.prepare(
            EditorResourcePreparationRequest(
              recipe: recipe,
              maskSource: fullDecoded,
              maskSourceKey:
                  'export:${widget.imagePath}:${attempt.maxDimension ?? 'full'}',
              targetGeometry: EditorSpatialRenderer.outputGeometry(
                fullDecoded.width,
                fullDecoded.height,
                recipe,
                maxDimension: attempt.maxDimension,
              ),
              frameIndex: _frameIndex,
              blendImagePath: _blendImagePath,
              preparePortraitMask: _portraitActive,
              prepareTextOverlay: true,
              prepareSkyMask: _skyModelWanted,
            ),
          );

    return EditorExportRequest(
      imagePath: widget.imagePath!,
      outputPath: attempt.outputPath,
      format: attempt.renderFormat,
      quality: attempt.quality,
      maxDimension: attempt.maxDimension,
      recipe: recipe,
      segmentMask: resources.renderResources.segmentMask,
      segmentMaskWidth: resources.renderResources.segmentMaskWidth,
      segmentMaskHeight: resources.renderResources.segmentMaskHeight,
      skyMask: resources.renderResources.skyMask,
      skyMaskWidth: resources.renderResources.skyMaskWidth,
      skyMaskHeight: resources.renderResources.skyMaskHeight,
      blendImageBytes: resources.renderResources.blendImageBytes,
      frameBytes: resources.renderResources.frameBytes,
      textOverlayBytes: resources.renderResources.textOverlayBytes,
    );
  }

  Future<void> _cancelExport() async {
    if (!_exporting) return;
    await _mediaExportCoordinator.cancel();
    if (mounted) {
      _mutate(() {
        _exporting = false;
        _exportProgress = 0;
      });
    }
  }

  /// 필터 목록에 보이는 칸부터 하나씩, 지금 사진에 필터를 입힌 그림을 만든다.
  void _requestFilterThumbnail(FilterPreset preset) {
    final decoded = _decodedCache;
    if (decoded == null || !_filterThumbnailRequests.add(preset.id)) return;
    _filterThumbnailQueue = _filterThumbnailQueue.then((_) async {
      if (!mounted) return;
      try {
        final request = EditorFilterThumbnailRequest(
          rgba: _filterThumbnailPixels ??= filterThumbnailSample(
            _sourceFor(decoded, original: true),
          ),
          size: filterThumbnailSize,
          params: preset.params,
          lutBytes: await _loadLutBytesCached(preset.lutPath),
          intensity: preset.defaultIntensity,
        );
        final bytes = await compute(renderFilterThumbnail, request);
        if (mounted) _mutate(() => _filterThumbnails[preset.id] = bytes);
      } catch (error, stackTrace) {
        // 미리보기를 못 만들어도 견본 사진으로 고를 수 있다.
        ErrorLogger.log(
            'Filter thumbnail unavailable', error.runtimeType, stackTrace);
      }
    });
  }

  Future<void> _toggleFavorite(String presetId) async {
    // Update in-memory state immediately for instant UI response,
    // then persist — avoids a second async read-back and concurrent-toggle races.
    _mutate(() {
      if (_favoriteFilterIds.contains(presetId)) {
        _favoriteFilterIds = {..._favoriteFilterIds}..remove(presetId);
      } else {
        _favoriteFilterIds = {..._favoriteFilterIds, presetId};
      }
    });
    await _favRepo.toggle(presetId);
  }

  Future<void> _saveCustomAdjustment(String name) async {
    final adj = CustomAdjustment(
      id: 'cadj_${DateTime.now().microsecondsSinceEpoch}',
      name: name,
      params: _params,
      createdAt: DateTime.now(),
      look: _editState.captureLook(),
    );
    await _adjRepo.save(adj);
    final all = await _adjRepo.getAll();
    if (mounted) _mutate(() => _customAdjustments = all);
  }

  Future<void> _deleteCustomAdjustment(String id) async {
    await _adjRepo.delete(id);
    final all = await _adjRepo.getAll();
    if (mounted) _mutate(() => _customAdjustments = all);
  }

  void _applyCustomAdjustment(CustomAdjustment adj) {
    final look = adj.look;
    if (look != null) {
      _applyLook(look);
      return;
    }
    _mutate(() {
      _params = adj.params;
      _selectedPreset =
          null; // clear filter highlight — params now come from custom adj
      _lutBytes = null;
      _intensity = 1.0;
      _syncCurvesFromParams();
    });
    _renderPreview();
  }

  void _showSaveAdjustmentDialog() {
    final ctrl = TextEditingController();
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.oceanMid,
        title: Text(
          S.get('editor.adjustment_preset_save'),
          style: const TextStyle(
            fontFamily: 'NotoSerif',
            color: AppColors.textOnDark,
            fontSize: 16,
            fontWeight: FontWeight.w700,
          ),
        ),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          style: const TextStyle(
            fontFamily: 'NotoSerif',
            color: AppColors.textOnDark,
          ),
          decoration: InputDecoration(
            hintText: S.get('editor.adjustment_preset_name'),
            hintStyle: const TextStyle(color: AppColors.textOnDarkTert),
            filled: true,
            fillColor: AppColors.oceanNavy,
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: BorderSide.none,
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(S.get('common.cancel'),
                style: const TextStyle(color: AppColors.textOnDarkSub)),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppColors.oceanTeal),
            onPressed: () {
              final name = ctrl.text.trim();
              if (name.isNotEmpty) {
                Navigator.pop(ctx);
                _saveCustomAdjustment(name);
              }
            },
            child: Text(S.get('editor.adjustment_save')),
          ),
        ],
      ),
    );
  }

  void _showLoadAdjustmentSheet() {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: AppColors.oceanMid,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) => SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(height: 8),
              Container(
                width: 36,
                height: 4,
                decoration: BoxDecoration(
                  color: AppColors.textOnDarkTert,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              const SizedBox(height: 16),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: Row(
                  children: [
                    Text(
                      S.get('editor.adjustment_presets'),
                      style: const TextStyle(
                        fontFamily: 'NotoSerif',
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textOnDark,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              ..._customAdjustments.map((adj) => ListTile(
                    contentPadding:
                        const EdgeInsets.symmetric(horizontal: 20, vertical: 4),
                    title: Text(
                      adj.name,
                      style: const TextStyle(
                        fontFamily: 'NotoSerif',
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: AppColors.textOnDark,
                      ),
                    ),
                    subtitle: Text(
                      _formatAdjSummary(adj.params),
                      style: const TextStyle(
                        fontFamily: 'NotoSerif',
                        fontSize: 12,
                        color: AppColors.textOnDarkTert,
                      ),
                    ),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        GestureDetector(
                          onTap: () async {
                            await _deleteCustomAdjustment(adj.id);
                            if (!ctx.mounted) return;
                            setSheetState(() {});
                            if (_customAdjustments.isEmpty) {
                              Navigator.pop(ctx);
                            }
                          },
                          child: Container(
                            padding: const EdgeInsets.all(8),
                            child: const Icon(Icons.delete_outline_rounded,
                                color: AppColors.textOnDarkTert, size: 20),
                          ),
                        ),
                        const SizedBox(width: 4),
                        GestureDetector(
                          onTap: () {
                            _applyCustomAdjustment(adj);
                            Navigator.pop(ctx);
                          },
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 14, vertical: 8),
                            decoration: BoxDecoration(
                              color: AppColors.oceanTeal,
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Text(
                              S.get('editor.apply'),
                              style: const TextStyle(
                                fontFamily: 'NotoSerif',
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                                color: AppColors.cloudWhite,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  )),
              const SizedBox(height: 20),
            ],
          ),
        ),
      ),
    );
  }

  String _formatAdjSummary(AdjustParams p) {
    final parts = <String>[];
    if (p.exposure.abs() >= 0.05) {
      parts.add(
          '${S.get('editor.exposure')} ${p.exposure > 0 ? '+' : ''}${p.exposure.toStringAsFixed(1)}');
    }
    if (p.contrast.abs() >= 1) {
      parts.add(
          '${S.get('editor.contrast')} ${p.contrast > 0 ? '+' : ''}${p.contrast.toInt()}');
    }
    if (p.saturation.abs() >= 1) {
      parts.add(
          '${S.get('editor.saturation')} ${p.saturation > 0 ? '+' : ''}${p.saturation.toInt()}');
    }
    if (p.temperature.abs() >= 1) {
      parts.add(
          '${S.get('editor.temperature')} ${p.temperature > 0 ? '+' : ''}${p.temperature.toInt()}');
    }
    if (parts.isEmpty) return S.get('editor.default_value');
    return parts.take(3).join(' · ');
  }

  void _showExportInterruption() {
    final failure = _pendingExportInterruption;
    if (!mounted || failure == null) return;
    _pendingExportInterruption = null;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(failure.userMessage),
      behavior: SnackBarBehavior.floating,
      duration: const Duration(seconds: 8),
    ));
  }

  void _onAiModelChanged() {
    final state = AiManager.instance.stateOf(kModelSkySeg.key);
    final ready = state.status == ModelStatus.ready;
    if (!mounted) return;
    // 다른 모델의 진행 알림이나 같은 퍼센트의 반복 알림으로 화면 전체를 다시 그리지 않는다.
    final signature = '${state.status.name}:${(state.progress * 100).floor()}';
    if (signature == _skyModelSignature && ready == _skyModelReady) return;
    _skyModelSignature = signature;
    if (ready != _skyModelReady) {
      _skyModelReady = ready;
      _skyModelFailed = false;
      _skySegmenter = null;
      _skyMaskCache.clear();
      // 마스크 방식이 바뀌었으니 하늘을 쓰는 화면은 다시 그린다.
      _previewRenderCache.clear();
      if ((_isToolActive && _activeToolId == 'sky') || !_skyNeutral) {
        _renderPreview();
      }
    }
    _mutate(() {});
  }

  Future<void> _downloadSkyModel() async {
    try {
      await AiManager.instance.require(kModelSkySeg);
    } catch (error, stackTrace) {
      ErrorLogger.log(
          'Sky model download failed', error.runtimeType, stackTrace);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(S.get('editor.sky_model_failed')),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  Widget _buildSkyModelCard() {
    final state = AiManager.instance.stateOf(kModelSkySeg.key);
    const textStyle = TextStyle(fontSize: 12, color: AppColors.textSecondary);
    final Widget content;
    if (_skyModelReady && !_skyModelFailed) {
      content = Row(
        children: [
          const Icon(Icons.check_circle_outline_rounded,
              size: 16, color: AppColors.oceanFoam),
          const SizedBox(width: 6),
          Expanded(
            child: Text(S.get('editor.sky_model_ready'), style: textStyle),
          ),
        ],
      );
    } else if (_skyModelFailed) {
      content = Text(S.get('editor.sky_model_fallback'), style: textStyle);
    } else if (state.status == ModelStatus.downloading) {
      content = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
              '${S.get('editor.sky_model_loading')} ${(state.progress * 100).floor()}%',
              style: textStyle),
          const SizedBox(height: 6),
          LinearProgressIndicator(value: state.progress),
        ],
      );
    } else {
      content = Row(
        children: [
          Expanded(
            child: Text(
              S.get('editor.sky_model_offer'),
              style: textStyle,
            ),
          ),
          TextButton(
            key: const ValueKey('sky-model-download'),
            onPressed: _downloadSkyModel,
            child: Text(S.get(
              state.status == ModelStatus.error
                  ? 'editor.retry'
                  : 'editor.download',
            )),
          ),
        ],
      );
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      child: content,
    );
  }

  Future<EditorSkyMaskResource?> _prepareSkyMask(
    img.Image source,
    String sourceKey,
  ) async {
    final cached = _skyMaskCache[sourceKey];
    if (cached != null) return cached;
    final path = AiManager.instance.pathOf(kModelSkySeg.key);
    if (path == null) return null;
    try {
      final segmenter = _skySegmenter ??= SkySegmenter.fromModelFile(path);
      final mask = await segmenter.segment(source);
      final resource = EditorSkyMaskResource(
        data: mask.data,
        width: mask.width,
        height: mask.height,
      );
      while (_skyMaskCache.length >= 4) {
        _skyMaskCache.remove(_skyMaskCache.keys.first);
      }
      _skyMaskCache[sourceKey] = resource;
      return resource;
    } catch (error, stackTrace) {
      // 한 번 실패하면 이번 편집에서는 다시 시도하지 않고 색 기반 인식을 쓴다.
      _skyModelFailed = true;
      ErrorLogger.log('Sky model failed; falling back to color-based detection',
          error.runtimeType, stackTrace);
      if (mounted) _mutate(() {});
      return null;
    }
  }

  void _applyLook(EditorLook look) {
    _mutate(() {
      _editState.applyLook(look, resolvedPreset: _presetForId(look.presetId));
      _lutBytes = null;
    });
    _liveParamsNotifier.value = _params;
    _liveIntensityNotifier.value = _intensity;
    _reloadSelectedPresetLut();
    _saveToHistory();
    _renderPreview();
  }

  void _copyLook() {
    EditorLookClipboard.value = _editState.captureLook();
    _showLookMessage(S.get('editor.look_copied'));
  }

  void _pasteLook() {
    final look = _lookClipboard;
    if (look == null) {
      _showLookMessage(S.get('editor.look_empty'));
      return;
    }
    _applyLook(look);
    _showLookMessage(S.get('editor.look_pasted'));
  }

  void _toggleSplitCompare() {
    _mutate(() {
      _splitCompare = !_splitCompare;
      _splitPosition = 0.5;
    });
    if (_splitCompare) unawaited(_prepareOriginal());
  }

  Widget _buildSplitCompareOverlay() {
    final before = _currentOriginal;
    if (before == null) return const SizedBox.shrink();
    return Positioned.fill(
      child: LayoutBuilder(
        builder: (context, constraints) {
          final width = constraints.maxWidth;
          return GestureDetector(
            behavior: HitTestBehavior.translucent,
            onHorizontalDragUpdate: (details) {
              if (width <= 0) return;
              _mutate(() {
                _splitPosition =
                    (_splitPosition + details.delta.dx / width).clamp(0.0, 1.0);
              });
            },
            onTapDown: (details) {
              if (width <= 0) return;
              _mutate(() {
                _splitPosition =
                    (details.localPosition.dx / width).clamp(0.0, 1.0);
              });
            },
            child: Stack(
              children: [
                ClipRect(
                  clipper: _SplitClipper(_splitPosition),
                  child: _fittedImage(before),
                ),
                Positioned(
                  left: _splitPosition * width - 1,
                  top: 0,
                  bottom: 0,
                  child: Container(width: 2, color: Colors.white),
                ),
                Positioned(
                  left: _splitPosition * width - 18,
                  top: constraints.maxHeight / 2 - 18,
                  child: Container(
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(
                      color: Colors.black54,
                      shape: BoxShape.circle,
                      border: Border.all(color: Colors.white, width: 2),
                    ),
                    child: const Icon(Icons.swap_horiz_rounded,
                        color: Colors.white, size: 20),
                  ),
                ),
                Positioned(
                    left: 10,
                    top: 10,
                    child: _SplitLabel(S.get('editor.before'))),
                Positioned(
                    right: 10,
                    top: 10,
                    child: _SplitLabel(S.get('editor.after'))),
              ],
            ),
          );
        },
      ),
    );
  }

  void _showLookMessage(String text) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(content: Text(text), behavior: SnackBarBehavior.floating),
      );
  }

  void _showLookMenu() {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: AppColors.oceanMid,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: Icon(Icons.vertical_split_rounded,
                  color: _splitCompare
                      ? const Color(0xFFFFC400)
                      : AppColors.textOnDark),
              title: Text(
                  S.get(_splitCompare ? 'editor.split_off' : 'editor.split_on'),
                  style: const TextStyle(color: AppColors.textOnDark)),
              subtitle: Text(S.get('editor.split_hint'),
                  style: const TextStyle(color: AppColors.textOnDarkTert)),
              onTap: () {
                Navigator.pop(ctx);
                _toggleSplitCompare();
              },
            ),
            ListTile(
              leading:
                  const Icon(Icons.copy_rounded, color: AppColors.textOnDark),
              title: Text(S.get('editor.look_copy'),
                  style: const TextStyle(color: AppColors.textOnDark)),
              subtitle: Text(S.get('editor.look_copy_hint'),
                  style: const TextStyle(color: AppColors.textOnDarkTert)),
              onTap: () {
                Navigator.pop(ctx);
                _copyLook();
              },
            ),
            ListTile(
              enabled: _lookClipboard != null,
              leading: Icon(Icons.paste_rounded,
                  color: _lookClipboard != null
                      ? AppColors.textOnDark
                      : AppColors.textOnDarkTert),
              title: Text(S.get('editor.look_paste'),
                  style: TextStyle(
                      color: _lookClipboard != null
                          ? AppColors.textOnDark
                          : AppColors.textOnDarkTert)),
              subtitle: Text(
                  S.get(_lookClipboard != null
                      ? 'editor.look_paste_hint'
                      : 'editor.look_paste_empty'),
                  style: const TextStyle(color: AppColors.textOnDarkTert)),
              onTap: _lookClipboard == null
                  ? null
                  : () {
                      Navigator.pop(ctx);
                      _pasteLook();
                    },
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }

  SelectivePointState _currentSelectivePoint() => SelectivePointState(
        x: _selX,
        y: _selY,
        brightness: _selBright,
        contrast: _selContrast,
        saturation: _selSat,
        radius: _selRadius,
      );

  void _loadSelectivePoint(SelectivePointState point) {
    _selX = point.x;
    _selY = point.y;
    _selBright = point.brightness;
    _selContrast = point.contrast;
    _selSat = point.saturation;
    _selRadius = point.radius;
    _selActive = true;
  }

  /// 다른 지점의 핀을 누르면 그 지점을 편집 대상으로 바꾼다.
  bool _pickSelectivePin(Offset position, Size size) {
    final reach = _pinHitRadius / _zoom.scale;
    for (var i = 0; i < _selExtras.length; i++) {
      final pin = _selExtras[i];
      final dx = pin.x * size.width - position.dx;
      final dy = pin.y * size.height - position.dy;
      if (dx * dx + dy * dy > reach * reach) continue;
      _mutate(() {
        final picked = _selExtras.removeAt(i);
        if (_selActive) _selExtras.add(_currentSelectivePoint());
        _loadSelectivePoint(picked);
      });
      return true;
    }
    return false;
  }

  bool _nearCurrentSelectivePin(Offset position, Size size) {
    if (!_selActive) return false;
    final dx = _selX * size.width - position.dx;
    final dy = _selY * size.height - position.dy;
    final reach = _pinHitRadius / _zoom.scale;
    return dx * dx + dy * dy <= reach * reach;
  }

  /// 빈 곳을 누르면 새 지점을 만든다(최대 8개). 이미 편집 중인 지점은
  /// 목록에 넣어 두고 새 지점이 편집 대상이 된다.
  void _addSelectivePoint(Offset position, Size size) {
    if (size.width <= 0 || size.height <= 0) return;
    final x = (position.dx / size.width).clamp(0.0, 1.0);
    final y = (position.dy / size.height).clamp(0.0, 1.0);
    if (!_selActive) {
      _mutate(() {
        _selX = x;
        _selY = y;
        _selActive = true;
      });
    } else if (_selectivePointCount >= _maxSelectivePoints) {
      _showLookMessage(S
          .get('editor.point_limit')
          .replaceAll('{n}', '$_maxSelectivePoints'));
      return;
    } else {
      _mutate(() {
        _selExtras.add(_currentSelectivePoint());
        _selX = x;
        _selY = y;
        _selBright = 0;
        _selContrast = 0;
        _selSat = 0;
        _selRadius = 0.3;
      });
    }
    _debouncedPreview();
  }

  void _removeCurrentSelectivePoint() {
    _mutate(() {
      if (_selExtras.isNotEmpty) {
        _loadSelectivePoint(_selExtras.removeLast());
      } else {
        _selActive = false;
        _selX = 0.5;
        _selY = 0.5;
        _selBright = 0;
        _selContrast = 0;
        _selSat = 0;
        _selRadius = 0.3;
      }
    });
    _renderPreview();
  }

  Widget _selectivePin({required bool current, required int number}) {
    return IgnorePointer(
      child: Container(
        width: current ? 36 : 28,
        height: current ? 36 : 28,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: current ? null : Colors.black45,
          border: Border.all(
            color: current ? const Color(0xFFFFC400) : Colors.white,
            width: 2,
          ),
          boxShadow: const [BoxShadow(color: Colors.black38, blurRadius: 4)],
        ),
        child: current
            ? const Icon(Icons.adjust_rounded, color: Colors.white, size: 18)
            : Text('$number',
                style: const TextStyle(
                    color: Colors.white,
                    fontSize: 12,
                    fontWeight: FontWeight.w700)),
      ),
    );
  }

  Widget _buildHealTouchOverlay(Size size) {
    return AnimatedBuilder(
      animation: _zoom,
      builder: (context, _) {
        // 확대해서 누르면 그만큼 작은 자리만 지워진다.
        final radius = (_healRadius / _zoom.scale).clamp(0.002, 0.1);
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapUp: (details) {
            if (size.isEmpty) return;
            _mutate(() {
              _healSpots.add(HealHistoryStroke(
                x: (details.localPosition.dx / size.width).clamp(0.0, 1.0),
                y: (details.localPosition.dy / size.height).clamp(0.0, 1.0),
                radius: radius,
              ));
            });
            hapticLight();
            _renderPreview();
          },
          child: CustomPaint(
            size: size,
            painter: _HealSpotsPainter(
              spots: List.of(_healSpots),
              strokeWidth: 1.5 / _zoom.scale,
              previewRadius: _showSizePreview ? radius : null,
            ),
          ),
        );
      },
    );
  }

  /// 도구의 값이 초기 상태와 다른지. 격자·자주 찾는 도구에 점으로 표시한다.
  bool _isToolModified(String id) {
    final p = _params;
    switch (id) {
      case 'tune':
        return p.exposure != 0 ||
            p.contrast != 0 ||
            p.saturation != 0 ||
            p.highlights != 0 ||
            p.shadows != 0 ||
            p.ambiance != 0 ||
            p.tonalShadows != 0 ||
            p.tonalMidtones != 0 ||
            p.tonalHighlights != 0 ||
            p.bnwEnabled;
      case 'details':
        return p.sharpen != 0 || p.structure != 0 || p.clarity != 0;
      case 'curves':
        return p.luminanceCurve != null ||
            p.rgbCurve != null ||
            p.redCurve != null ||
            p.greenCurve != null ||
            p.blueCurve != null;
      case 'white_balance':
        return p.temperature != 0 || p.tint != 0;
      case 'hsl':
        return p.hsl.values.any((band) => !band.isZero);
      case 'split_toning':
        return p.splitShadowSat != 0 ||
            p.splitHighSat != 0 ||
            p.splitBalance != 0;
      case 'noise':
        return p.luminanceNR != 0 || p.colourNR != 0 || p.nrDetail != 0;
      case 'crop':
        return _cropRatio != CropRatioPreset.free ||
            _cropLeft != 0 ||
            _cropTop != 0 ||
            _cropRight != 1 ||
            _cropBottom != 1;
      case 'rotate':
        return _rotation != 0 || _flipH || _flipV;
      case 'perspective':
        return _perspH != 0 || _perspV != 0;
      case 'expand':
        return _expandTop != 0 ||
            _expandBottom != 0 ||
            _expandLeft != 0 ||
            _expandRight != 0;
      case 'selective':
        return _selActive || _selExtras.isNotEmpty;
      case 'heal':
        return _healSpots.isNotEmpty;
      case 'sky':
        return !_skyNeutral;
      case 'brush':
        return _dbActive || _brushStrokes.isNotEmpty;
      case 'tilt_shift':
        return _tiltActive;
      case 'lens_blur':
        return _lensActive;
      case 'portrait':
        return !_editState.captureLook().portrait.isZero;
      case 'vignette':
        return p.vignette != 0;
      case 'grain':
        return p.grainStrength != 0;
      case 'glow':
        return p.glowStrength != 0;
      case 'light_leak':
        return p.lightLeakStrength != 0;
      case 'halation':
        return p.halationStrength != 0;
      case 'drama':
        return _effect.name.startsWith('drama');
      case 'hdr_scape':
        return _effect.name.startsWith('hdr');
      case 'double_exposure':
        return _blendImagePath != null;
      case 'frame':
        return _frameIndex >= 0;
      case 'text':
        return _overlayText.isNotEmpty;
    }
    return false;
  }

  Widget _modifiedDot() => Container(
        width: 8,
        height: 8,
        decoration: const BoxDecoration(
          color: Color(0xFFE5484D),
          shape: BoxShape.circle,
        ),
      );

  /// 도구 타일 높이: 아이콘 + 간격 + 12pt 라벨 두 줄 + 위아래 여백.
  /// 시스템 글자 크기 설정을 반영한다.
  double _toolTileExtent(BuildContext context, {required double iconSize}) {
    final line = MediaQuery.textScalerOf(context).scale(12) * 1.45;
    return iconSize + 6 + line * 2 + 8;
  }

  Widget _buildToolTile(EditorToolDefinition tool) {
    final modified = _isToolModified(tool.id);
    return Semantics(
      button: true,
      label: tool.label,
      value: modified ? S.get('editor.changed') : null,
      excludeSemantics: true,
      onTap: () => _activateTool(tool.id, tool.label),
      child: GestureDetector(
        onTap: () {
          hapticLight();
          _activateTool(tool.id, tool.label);
        },
        behavior: HitTestBehavior.opaque,
        child: SizedBox.expand(
          key: ValueKey('editor-tool-${tool.id}'),
          child: Stack(
            children: [
              Center(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(
                      tool.icon,
                      size: 24,
                      color: AppColors.textPrimary,
                    ),
                    const SizedBox(height: 6),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 2),
                      child: Text(
                        tool.label,
                        textAlign: TextAlign.center,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontFamily: 'NotoSerif',
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: Colors.black87,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              if (modified)
                Positioned(top: 6, right: 14, child: _modifiedDot()),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildNavTabBody(
      _MainNavTab tab, String label, IconData icon, bool active) {
    return GestureDetector(
      onTap: () {
        hapticLight();
        _mutate(() {
          if (_mainNavTab == tab) {
            _mainNavTab = null;
          } else {
            _mainNavTab = tab;
          }
        });
      },
      behavior: HitTestBehavior.opaque,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          height: 40,
          alignment: Alignment.center,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(
            color: active ? const Color(0xFFFFC400) : Colors.transparent,
            borderRadius: BorderRadius.circular(20),
          ),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  icon,
                  size: 20,
                  color: active ? Colors.black : AppColors.textSecondary,
                ),
                const SizedBox(width: 6),
                Text(
                  label,
                  style: TextStyle(
                    fontFamily: 'NotoSerif',
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: active ? Colors.black : AppColors.textSecondary,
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

part of 'editor_page.dart';

extension _EditorHistoryActions on _EditorPageState {
  void _activateTool(String toolId, String toolName) {
    if (_toolTransaction.isActiveTool(toolId)) return;
    if (_isToolActive) {
      // A tool switch is a cancellation, never an implicit commit. Keep this
      // synchronous so the new tool snapshots the restored state.
      _cancelActiveTool();
    }
    _mutate(() {
      _compareLocked = false;
      _showComparePreview = false;
      _toolItemIndex = 0;
      _toolTransaction.begin(
        toolId: toolId,
        toolName: toolName,
        snapshot: _currentEditorState(),
        lutBytes: _lutBytes,
      );
      // 흐림 도구는 열자마자 효과가 보여야 무엇을 조절하는지 알 수 있다.
      // 취소하면 열기 전으로 돌아간다.
      if (toolId == 'tilt_shift' && _tiltMaxBlur > 0) _tiltActive = true;
      if (toolId == 'lens_blur' && _lensMaxRadius > 0) _lensActive = true;
    });
    if (toolId == 'portrait') {
      // Portrait is the only editor tool that needs this network model. Start
      // preparing it on entry so launch and ordinary editing stay contention
      // free, while the status panel can report download progress.
      unawaited(AiManager.instance.preload(kModelSelfie));
    }
    if (!_canZoom) _zoom.reset();
    // 도구마다 화면에 놓이는 사진이 다르다. 글자는 화면에서 바로 고치고,
    // 지우개·크롭·회전은 자르거나 돌리기 전 사진 위에서 다룬다.
    // 하늘 도구는 인식한 자리를 초록으로 덧칠해 보여 준다.
    if (const {'text', 'sky', 'tilt_shift', 'lens_blur'}.contains(toolId) ||
        !_shownPhotoIsCurrent) {
      _renderPreview();
    }
  }

  void _cancelActiveTool() {
    // Ignore an in-flight LUT selection after the state has been restored.
    _presetSelectToken++;
    final entryState = _toolTransaction.cancel();
    _mutate(() {
      if (entryState != null) {
        _applyEditorState(entryState.snapshot);
        _lutBytes = entryState.lutBytes;
      }
      _compareLocked = false;
      _showComparePreview = false;
    });
    _renderPreview();
  }

  /// Resets only the active tool to its neutral state and keeps the tool open.
  /// Previously Reset restored the entry snapshot, which meant a filter or
  /// slider that already had a non-zero value could not actually be reset.
  void _resetActiveTool() {
    if (!_isToolActive) return;
    _mutate(() {
      final result = _toolResetController.reset(_activeToolId, _editState);
      if (result.invalidatePresetSelection) _presetSelectToken++;
      if (result.clearLutBytes) _lutBytes = null;
      _showComparePreview = false;
    });
    _liveParamsNotifier.value = _params;
    _liveIntensityNotifier.value = _intensity;
    _renderPreview();
  }

  void _applyActiveTool() {
    _mutate(() {
      _saveToHistory();
      _toolTransaction.complete();
      _compareLocked = false;
      _showComparePreview = false;
    });
    _renderPreview();
  }

  EditorStateSnapshot _currentEditorState() =>
      _editState.toSnapshot(localSubTabName: _localSubTab.name);

  EditorRenderRecipe _currentRenderRecipe({
    bool forExport = false,
    AdjustParams? adjustParams,
    Uint8List? lutBytes,
    bool overrideLutBytes = false,
    double? intensity,
  }) =>
      _currentEditorState().toRenderRecipe(
        // 하늘 도구를 열고 값이 0일 때는 인식한 영역을 초록으로 덧칠해 보여 준다.
        skyShowMask: !forExport &&
            _isToolActive &&
            _activeToolId == 'sky' &&
            _skyNeutral,
        lutBytes: _lutBytes,
        cropAspectRatio: _currentCropRect(),
        adjustParamsOverride: adjustParams,
        lutBytesOverride: lutBytes,
        overrideLutBytes: overrideLutBytes,
        intensityOverride: intensity,
      );

  void _saveToHistory() {
    _toolApplyController.apply(
      toolId: _activeToolId,
      snapshot: _currentEditorState(),
    );
  }

  void _undo() {
    if (!_history.canUndo) return;
    final op = _history.undo();

    if (op != null) {
      _mutate(() {
        _applyHistorySnapshot(op);
      });
    } else {
      _mutate(() {
        _resetCommittedState();
      });
    }
    _liveParamsNotifier.value = _params;
    _liveIntensityNotifier.value = _intensity;
    _reloadSelectedPresetLut();
    _renderPreview();
  }

  void _redo() {
    if (!_history.canRedo) return;
    final op = _history.redo();
    if (op == null) return;

    _mutate(() {
      _applyHistorySnapshot(op);
    });
    _liveParamsNotifier.value = _params;
    _liveIntensityNotifier.value = _intensity;
    _reloadSelectedPresetLut();
    _renderPreview();
  }

  FilterPreset? _presetForId(String? id) {
    if (id == null) return null;
    for (final preset in _allPresets) {
      if (preset.id == id) return preset;
    }
    return null;
  }

  void _applyHistorySnapshot(EditOperation op) {
    _applyEditorState(EditorStateSnapshot.fromOperation(op));
  }

  void _applyEditorState(EditorStateSnapshot state) {
    _editState.restore(
      state,
      resolvedPreset: _presetForId(state.presetId),
    );
    _lutBytes = null;
  }

  void _resetCommittedState() {
    _applyEditorState(
      EditorStateSnapshot.initial(localSubTabName: _localSubTab.name),
    );
  }

  void _reloadSelectedPresetLut() {
    final preset = _selectedPreset;
    final token = ++_presetSelectToken;
    if (preset == null) return;
    unawaited(() async {
      final bytes = await _loadLutBytesCached(preset.lutPath);
      if (!mounted ||
          token != _presetSelectToken ||
          _selectedPreset != preset) {
        return;
      }
      _mutate(() => _lutBytes = bytes);
      await _renderPreview();
    }());
  }
}

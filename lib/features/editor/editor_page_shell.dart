part of 'editor_page.dart';

const _editorBackground = Color(0xFF111411);
const _cropTouchMargin = 18.0;

extension _EditorPageShell on _EditorPageState {
  Widget _buildScaffold(BuildContext context) {
    if (widget.imagePath == null) return _buildEmptyScaffold(context);
    return PopScope(
      // 저장하지 않은 편집이 없으면 묻지 않고 바로 나간다.
      canPop: !_isToolActive && !_hasUnsavedEdits && !_exporting,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _handleEditorBack();
      },
      child: Scaffold(
        backgroundColor: _editorBackground,
        body: Stack(
          children: [
            Column(
              children: [
                // 도구를 여는 동안에는 위쪽 줄을 접어 사진을 더 크게 보여 준다.
                SafeArea(
                  bottom: false,
                  child: _isToolActive
                      ? const SizedBox(width: double.infinity)
                      : _buildTopBar(),
                ),
                Expanded(child: _buildPreviewArea()),
                _buildBottomPanel(),
              ],
            ),
            if (_exporting) _buildExportOverlay(),
          ],
        ),
      ),
    );
  }

  Widget _buildEmptyScaffold(BuildContext context) {
    return Scaffold(
      backgroundColor: _editorBackground,
      body: SafeArea(
        child: Column(
          children: [
            Align(
              alignment: Alignment.centerLeft,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: _EditorIconButton(
                  icon: backIcon(),
                  tooltip: S.get('editor.go_back'),
                  onTap: () => context.pop(),
                ),
              ),
            ),
            Expanded(child: _buildEmptyState()),
          ],
        ),
      ),
    );
  }

  Future<void> _handleEditorBack() async {
    // First back is always tool cancel. Leaving asks only when there are
    // applied edits that have not been saved or shared yet.
    if (_isToolActive) {
      _cancelActiveTool();
      return;
    }
    if (_exporting) return;
    if (!_hasUnsavedEdits) {
      context.pop();
      return;
    }
    final discard = await showGeneralDialog<bool>(
      context: context,
      barrierDismissible: true,
      barrierLabel: S.get('editor.keep_editing'),
      barrierColor: Colors.black.withValues(alpha: 0.62),
      transitionDuration: const Duration(milliseconds: 260),
      transitionBuilder: (_, animation, __, child) => FadeTransition(
        opacity: CurvedAnimation(parent: animation, curve: Curves.easeOutCubic),
        child: ScaleTransition(
          scale: Tween(begin: 0.92, end: 1.0).animate(
            CurvedAnimation(parent: animation, curve: Curves.easeOutBack),
          ),
          child: child,
        ),
      ),
      pageBuilder: (dialogContext, _, __) => Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 28),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(30),
            child: BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 28, sigmaY: 28),
              child: Container(
                constraints: const BoxConstraints(maxWidth: 390),
                padding: const EdgeInsets.fromLTRB(24, 24, 24, 20),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [
                      const Color(0xFF294737).withValues(alpha: 0.96),
                      const Color(0xFF101B15).withValues(alpha: 0.97),
                    ],
                  ),
                  borderRadius: BorderRadius.circular(30),
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.16),
                  ),
                  boxShadow: const [
                    BoxShadow(
                      color: Color(0x66000000),
                      blurRadius: 40,
                      offset: Offset(0, 18),
                    ),
                  ],
                ),
                child: Material(
                  color: Colors.transparent,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 58,
                        height: 58,
                        decoration: BoxDecoration(
                          color:
                              const Color(0xFFFFDAD6).withValues(alpha: 0.13),
                          shape: BoxShape.circle,
                          border: Border.all(
                            color:
                                const Color(0xFFFFB4AB).withValues(alpha: 0.35),
                          ),
                        ),
                        child: const Icon(
                          Icons.save_alt_rounded,
                          color: Color(0xFFFFB4AB),
                          size: 29,
                        ),
                      ),
                      const SizedBox(height: 18),
                      Text(
                        S.get('editor.discard_title'),
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 22,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -0.4,
                        ),
                      ),
                      const SizedBox(height: 9),
                      Text(
                        S.get('editor.discard_body'),
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.68),
                          fontSize: 14,
                          height: 1.5,
                        ),
                      ),
                      const SizedBox(height: 24),
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton(
                              onPressed: () =>
                                  Navigator.of(dialogContext).pop(false),
                              style: OutlinedButton.styleFrom(
                                foregroundColor: Colors.white,
                                side: BorderSide(
                                  color: Colors.white.withValues(alpha: 0.22),
                                ),
                                backgroundColor:
                                    Colors.white.withValues(alpha: 0.07),
                                minimumSize: const Size.fromHeight(52),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(18),
                                ),
                              ),
                              child: Text(S.get('editor.keep_editing')),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: FilledButton(
                              onPressed: () =>
                                  Navigator.of(dialogContext).pop(true),
                              style: FilledButton.styleFrom(
                                foregroundColor: const Color(0xFF3B0906),
                                backgroundColor: const Color(0xFFFFB4AB),
                                minimumSize: const Size.fromHeight(52),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(18),
                                ),
                              ),
                              child: Text(
                                S.get('editor.discard'),
                                style: const TextStyle(
                                    fontWeight: FontWeight.w800),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    if (discard == true && mounted) context.pop();
  }

  /// 위쪽 줄: 뒤로, 실행 취소, 다시 실행 … 원본 보기, 더보기, 저장.
  Widget _buildTopBar() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Row(
        children: [
          _EditorIconButton(
            icon: backIcon(),
            tooltip: S.get('editor.back'),
            onTap: _handleEditorBack,
          ),
          const SizedBox(width: 4),
          _EditorIconButton(
            icon: Icons.undo_rounded,
            tooltip: S.get('editor.undo'),
            enabled: _history.canUndo,
            onTap: _undo,
          ),
          _EditorIconButton(
            icon: Icons.redo_rounded,
            tooltip: S.get('editor.redo'),
            enabled: _history.canRedo,
            onTap: _redo,
          ),
          const Spacer(),
          _buildCompareButton(color: Colors.white),
          _EditorIconButton(
            icon: Icons.more_horiz_rounded,
            tooltip: S.get('editor.more'),
            onTap: _showLookMenu,
          ),
          _EditorIconButton(
            icon: Icons.save_alt_rounded,
            tooltip: S.get('editor.save_to_photos'),
            onTap: () {
              hapticLight();
              _export();
            },
          ),
        ],
      ),
    );
  }

  Future<void> _pickImageFromEmpty() async {
    if (_pickingEmptyImage) return;
    _pickingEmptyImage = true;
    try {
      final xFile = await ImagePicker().pickImage(source: ImageSource.gallery);
      if (xFile != null && mounted) {
        final photoPath = await resolvePickedPhotoPath(context, xFile.path);
        if (photoPath != null && mounted) {
          context.pop();
          context.pushNamed('editor', extra: photoPath);
        }
      }
    } finally {
      _pickingEmptyImage = false;
    }
  }

  /// 지금 화면에 보이는 사진의 크기. 손가락 위치를 사진 좌표로 바꿀 때 쓴다.
  Size get _currentImageSize {
    final shown = _shownImageSize;
    if (shown != null) return shown;
    final decoded = _decodedCache;
    if (decoded != null) {
      return Size(decoded.width.toDouble(), decoded.height.toDouble());
    }
    return const Size(1000, 1000);
  }

  Widget _buildEmptyState() {
    return Center(
      child: Container(
        width: 304,
        padding: const EdgeInsets.fromLTRB(24, 22, 24, 24),
        decoration: BoxDecoration(
          color: AppColors.cloudWhite,
          borderRadius: BorderRadius.circular(24),
          border: Border.all(color: AppColors.cloudVeil),
          boxShadow: const [
            BoxShadow(
              color: Color(0x10032111),
              blurRadius: 24,
              offset: Offset(0, 10),
            ),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.image_outlined,
                size: 44, color: AppColors.oceanFoam),
            const SizedBox(height: 12),
            Text(
              S.get('editor.no_image_selected'),
              style: const TextStyle(
                fontFamily: 'NotoSerif',
                fontSize: 18,
                fontWeight: FontWeight.w700,
                color: AppColors.textPrimary,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              S.get('editor.no_image_hint'),
              textAlign: TextAlign.center,
              style: const TextStyle(
                height: 1.4,
                fontSize: 13,
                color: AppColors.textSecondary,
              ),
            ),
            const SizedBox(height: 18),
            FilledButton.icon(
              onPressed: _pickImageFromEmpty,
              icon: const Icon(Icons.add_photo_alternate_outlined, size: 19),
              label: Text(S.get('editor.select_photo')),
              style: FilledButton.styleFrom(
                backgroundColor: AppColors.oceanFoam,
                foregroundColor: AppColors.cloudWhite,
                minimumSize: const Size.fromHeight(44),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// 크롭은 모서리를 잡기 쉽게 둘레에 여백을 둔다. 안드로이드에서 화면 끝을
  /// 쓸면 뒤로 가기가 되므로, 그 폭만큼은 사진을 안쪽으로 들인다.
  EdgeInsets _photoInsets(BuildContext context) {
    if (!_isToolActive || _activeToolId != 'crop') return EdgeInsets.zero;
    final gestures = MediaQuery.systemGestureInsetsOf(context);
    return EdgeInsets.fromLTRB(
      math.max(_cropTouchMargin, gestures.left + 6),
      _cropTouchMargin,
      math.max(_cropTouchMargin, gestures.right + 6),
      _cropTouchMargin,
    );
  }

  Widget _buildPreviewArea() {
    return LayoutBuilder(
      builder: (context, constraints) {
        final viewport = constraints.biggest;
        final insets = _photoInsets(context);
        final photo = EditorGeometry.containRect(
          insets.deflateSize(viewport),
          _currentImageSize,
        ).shift(insets.topLeft);
        final original = _showComparePreview ? _currentOriginal : null;
        return Stack(
          children: [
            Positioned.fill(
              child: PhotoZoomArea(
                controller: _zoom,
                photo: photo,
                zoomEnabled: _canZoom,
                doubleTapEnabled: !_toolOwnsTouch && !_splitCompare,
                onHoldOriginal: _toolOwnsTouch || !_canCompare || _splitCompare
                    ? null
                    : _holdOriginal,
                onZoomEnd: _scheduleZoomDetail,
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Positioned.fill(
                      child: Padding(
                        padding: insets,
                        child: original != null
                            ? _fittedImage(original)
                            : _buildPhoto(),
                      ),
                    ),
                    if (_isToolActive &&
                        _activeToolId == 'text' &&
                        _overlayText.trim().isNotEmpty)
                      _buildLiveTextOverlay(constraints),
                    if (_splitCompare && !_isToolActive)
                      _buildSplitCompareOverlay(),
                    if (_isToolActive && _shownPhotoIsCurrent)
                      ..._buildToolOverlays(photo),
                  ],
                ),
              ),
            ),
            if (original != null)
              Positioned(
                top: _zoom.isZoomed ? 10 : photo.top + 10,
                left: 0,
                right: 0,
                child: Center(child: _SplitLabel(S.get('editor.before'))),
              ),
          ],
        );
      },
    );
  }

  Widget _fittedImage(ui.Image image) => RawImage(
        image: image,
        fit: BoxFit.contain,
        width: double.infinity,
        height: double.infinity,
        filterQuality: FilterQuality.high,
      );

  Widget _buildPhoto() {
    final live = _liveBaseCacheImage;
    if (_isSliding && live != null) {
      return GpuImageView(
        sourceImage: live,
        params: _params,
        intensity: _intensity,
        lutAtlas: _liveLutAtlas,
        curve1D: _liveCurve1D,
        lumCurve: _liveLumCurve,
        paramsNotifier: _liveParamsNotifier,
        intensityNotifier: _liveIntensityNotifier,
        onShaderError: _endLiveSliding,
      );
    }
    final spatial = _spatialImage;
    if (spatial != null) {
      return CustomPaint(
        size: Size.infinite,
        painter: SpatialPreviewPainter(
          image: spatial,
          crop: _currentRenderRecipe().crop,
          showGrid: _isSpatialTool,
        ),
      );
    }
    final bytes = _previewBytes;
    if (bytes != null) {
      return Image.memory(
        bytes,
        fit: BoxFit.contain,
        width: double.infinity,
        height: double.infinity,
        filterQuality: FilterQuality.high,
        gaplessPlayback: true,
      );
    }
    return Image.file(
      File(widget.imagePath!),
      fit: BoxFit.contain,
      width: double.infinity,
      height: double.infinity,
      filterQuality: FilterQuality.high,
      gaplessPlayback: true,
    );
  }

  /// 사진 위에서 직접 만지는 표시. 모두 사진이 그려진 자리([photo])에 맞춰
  /// 놓으므로 짚은 자리와 저장되는 자리가 같다.
  List<Widget> _buildToolOverlays(Rect photo) {
    switch (_activeToolId) {
      case 'crop':
        return [
          Positioned.fromRect(
            rect: photo.inflate(_cropTouchMargin),
            child: CropOverlayWidget(
              imageSize: photo.size,
              touchMargin: _cropTouchMargin,
              cropLeft: _cropLeft,
              cropTop: _cropTop,
              cropRight: _cropRight,
              cropBottom: _cropBottom,
              aspectRatio: _resolvedCropAspectRatio(),
              gridMode: CropGridMode.thirds,
              onCropChanged: (left, top, right, bottom) => _mutate(
                () => _editState.cropRect =
                    Rect.fromLTRB(left, top, right, bottom),
              ),
              onDragEnd: _scheduleDraftSave,
            ),
          ),
        ];
      case 'selective':
        return [
          Positioned.fromRect(
            rect: photo,
            child: _buildSelectiveTouchOverlay(photo.size),
          ),
        ];
      case 'heal':
        return [
          Positioned.fromRect(
            rect: photo,
            child: _buildHealTouchOverlay(photo.size),
          ),
        ];
      case 'brush':
        return [
          Positioned.fromRect(
            rect: photo,
            child: AnimatedBuilder(
              animation: _zoom,
              builder: (context, _) => BrushOverlayWidget(
                strokes: _brushStrokes,
                // 확대하면 그만큼 가늘게 칠해진다.
                brushSize: _brushRadius * 200 / _zoom.scale,
                previewSize: _showSizePreview,
                onStroke: (stroke) => _mutate(() {
                  _dbActive = true;
                  _brushStrokes.add(
                    DodgeBurnStroke(
                      x: stroke.x,
                      y: stroke.y,
                      radius: stroke.radius,
                      strength: _brushMode == 'dodge'
                          ? _dodgeStrength
                          : _burnStrength,
                      isDodge: _brushMode == 'dodge',
                    ),
                  );
                }),
                onStrokeEnd: _debouncedPreview,
              ),
            ),
          ),
        ];
      case 'tilt_shift':
        return [
          Positioned.fromRect(
            rect: photo,
            child: FocusOverlayWidget(
              imageSize: photo.size,
              focusCenter: _tiltFocusCenter,
              bandWidth: _tiltBandWidth,
              onFocusCenterChanged: (v) {
                _mutate(() {
                  _tiltActive = true;
                  _tiltFocusCenter = v;
                });
                _debouncedPreview();
              },
              onBandWidthChanged: (v) {
                _mutate(() {
                  _tiltActive = true;
                  _tiltBandWidth = v;
                });
                _debouncedPreview();
              },
              onDragEnd: _debouncedPreview,
            ),
          ),
        ];
      default:
        return const [];
    }
  }

  Widget _buildLiveTextOverlay(BoxConstraints constraints) {
    final source = _currentImageSize;
    if (constraints.maxWidth <= 0 ||
        constraints.maxHeight <= 0 ||
        source.width <= 0 ||
        source.height <= 0) {
      return const SizedBox.shrink();
    }

    // Match the BoxFit.contain image rect exactly. Text coordinates are stored
    // in normalized image space, never in the surrounding editor chrome.
    final sourceAspect = source.width / source.height;
    final viewportAspect = constraints.maxWidth / constraints.maxHeight;
    final imageWidth = viewportAspect > sourceAspect
        ? constraints.maxHeight * sourceAspect
        : constraints.maxWidth;
    final imageHeight = imageWidth / sourceAspect;
    final imageLeft = (constraints.maxWidth - imageWidth) / 2;
    final imageTop = (constraints.maxHeight - imageHeight) / 2;
    final visualSize = (_textSize * (imageHeight / 1080.0)).clamp(14.0, 96.0);
    return Positioned(
      left: imageLeft,
      top: imageTop,
      width: imageWidth,
      height: imageHeight,
      child: Align(
        alignment: Alignment(_textX * 2 - 1, _textY * 2 - 1),
        child: Semantics(
          label: S.get('editor.text_gesture_label'),
          hint: S.get('editor.text_gesture_hint'),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onScaleStart: (_) {
              _textGestureStartSize = _textSize;
              _textGestureStartRotation = _textRotation;
            },
            onScaleUpdate: (details) {
              _mutate(() {
                _textX = (_textX + details.focalPointDelta.dx / imageWidth)
                    .clamp(0.02, 0.98);
                _textY = (_textY + details.focalPointDelta.dy / imageHeight)
                    .clamp(0.02, 0.98);
                _textSize =
                    (_textGestureStartSize * details.scale).clamp(12.0, 96.0);
                _textRotation = (_textGestureStartRotation +
                        details.rotation * 180 / math.pi)
                    .clamp(-180.0, 180.0);
              });
            },
            onScaleEnd: (_) {
              _scheduleDraftSave();
            },
            child: Transform.rotate(
              angle: _textRotation * math.pi / 180,
              child: Container(
                key: const ValueKey('live-text-overlay'),
                constraints: BoxConstraints(maxWidth: imageWidth * 0.8),
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.26),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.86),
                    width: 1.2,
                  ),
                  boxShadow: const [
                    BoxShadow(
                      color: Color(0x99000000),
                      blurRadius: 8,
                      offset: Offset(0, 2),
                    ),
                  ],
                ),
                child: Text(
                  _overlayText,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontFamily: _textFontFamily,
                    fontSize: visualSize,
                    height: 1.05,
                    color: _textColor,
                    shadows: const [
                      Shadow(color: Colors.black87, blurRadius: 4),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildSelectiveTouchOverlay(Size size) {
    return AnimatedBuilder(
      animation: _zoom,
      builder: (context, _) {
        final pinScale = 1 / _zoom.scale;
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          // 핀은 손가락이 처음 닿은 자리에서 잡는다.
          dragStartBehavior: DragStartBehavior.down,
          onTapUp: (details) {
            if (_pickSelectivePin(details.localPosition, size)) {
              _renderPreview();
              return;
            }
            if (_nearCurrentSelectivePin(details.localPosition, size)) return;
            _addSelectivePoint(details.localPosition, size);
          },
          onPanStart: (details) {
            _selectivePanStartedOnPin =
                _nearCurrentSelectivePin(details.localPosition, size);
          },
          onPanUpdate: (details) {
            if (!_selectivePanStartedOnPin || size.isEmpty) return;
            _mutate(() {
              _selX = (details.localPosition.dx / size.width).clamp(0.0, 1.0);
              _selY = (details.localPosition.dy / size.height).clamp(0.0, 1.0);
            });
            _debouncedPreview();
          },
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              for (var i = 0; i < _selExtras.length; i++)
                Positioned(
                  left: _selExtras[i].x * size.width - 14,
                  top: _selExtras[i].y * size.height - 14,
                  child: Transform.scale(
                    scale: pinScale,
                    child: _selectivePin(current: false, number: i + 1),
                  ),
                ),
              if (_selActive)
                Positioned(
                  left: _selX * size.width - 18,
                  top: _selY * size.height - 18,
                  child: Transform.scale(
                    scale: pinScale,
                    child: _selectivePin(current: true, number: 0),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }

  /// 아래 여백까지 같은 색으로 채워 검은 띠가 남지 않게 한다.
  Widget _buildBottomPanel() {
    return DecoratedBox(
      decoration: const BoxDecoration(
        color: Color(0xFFF7F7F5),
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      child: SafeArea(top: false, child: _buildBottomPanelContent()),
    );
  }

  Future<void> _pickBlendImage() async {
    if (_pickingBlendImage) return;
    _pickingBlendImage = true;
    try {
      final xFile = await ImagePicker().pickImage(source: ImageSource.gallery);
      if (xFile != null && mounted) {
        _mutate(() => _blendImagePath = xFile.path);
        _renderPreview();
      }
    } finally {
      _pickingBlendImage = false;
    }
  }
}

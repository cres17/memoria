part of 'editor_page.dart';

extension _EditorPageMenus on _EditorPageState {
  /// 도구를 연 동안의 아래 줄: 취소, 초기화, 도구 이름, 원본 보기, 적용.
  /// 엄지가 닿는 곳에 모두 모아 위쪽은 사진만 남긴다.
  Widget _buildActiveToolBottomBar() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 4, 10, 6),
      child: Row(
        children: [
          _EditorIconButton(
            icon: Icons.close_rounded,
            tooltip: S.get('common.cancel'),
            onTap: () {
              hapticLight();
              _cancelActiveTool();
            },
          ),
          _EditorIconButton(
            icon: Icons.restart_alt_rounded,
            tooltip: S.get('editor.reset'),
            onTap: () {
              hapticLight();
              _resetActiveTool();
            },
          ),
          Expanded(
            child: Text(
              _activeToolName ?? '',
              textAlign: TextAlign.center,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w600,
                color: EditorColors.text,
              ),
            ),
          ),
          if (_canCompare) _buildCompareButton() else const SizedBox(width: 48),
          _EditorIconButton(
            icon: Icons.check_rounded,
            tooltip: S.get('editor.apply'),
            primary: true,
            onTap: () {
              hapticLight();
              _applyActiveTool();
            },
          ),
        ],
      ),
    );
  }

  /// 누르고 있는 동안 원본을 보여 주고, 짧게 누르면 고정한다.
  Widget _buildCompareButton() {
    return Tooltip(
      message: S.get('editor.compare'),
      // 길게 누르기는 원본 보기에 쓰므로 말풍선이 끼어들지 않게 한다.
      triggerMode: TooltipTriggerMode.manual,
      excludeFromSemantics: true,
      child: Semantics(
        button: true,
        toggled: _compareLocked,
        label: S.get('editor.compare_a11y'),
        onTap: () {
          _compareLocked = !_compareLocked;
          _setComparePreviewVisible(_compareLocked);
        },
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          excludeFromSemantics: true,
          onTapDown: (_) {
            hapticLight();
            _comparePressedAt = DateTime.now();
            _setComparePreviewVisible(true);
          },
          onTapUp: (_) {
            final pressedAt = _comparePressedAt;
            final quick = pressedAt != null &&
                DateTime.now().difference(pressedAt) <
                    const Duration(milliseconds: 250);
            if (_compareLocked) {
              _compareLocked = false;
              _setComparePreviewVisible(false);
            } else if (quick) {
              _mutate(() => _compareLocked = true);
            } else {
              _setComparePreviewVisible(false);
            }
          },
          onTapCancel: () {
            if (!_compareLocked) _setComparePreviewVisible(false);
          },
          child: SizedBox(
            width: 48,
            height: 48,
            child: Center(
              child: Container(
                width: _EditorIconButton.face,
                height: _EditorIconButton.face,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: _showComparePreview
                      ? EditorColors.accent
                      : EditorColors.control,
                ),
                child: Icon(
                  Icons.compare_rounded,
                  size: 24,
                  color: _showComparePreview
                      ? EditorColors.onAccent
                      : EditorColors.text,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  void _showCustomizeFavoritesSheet() {
    hapticLight();
    _showEditorSheet<void>(
      isScrollControlled: true,
      builder: (context) {
        return StatefulBuilder(
          builder: (context, setSheetState) {
            return DraggableScrollableSheet(
              initialChildSize: 0.7,
              minChildSize: 0.5,
              maxChildSize: 0.9,
              expand: false,
              builder: (context, scrollController) {
                return Column(
                  children: [
                    const SizedBox(height: 8),
                    Container(
                      width: 40,
                      height: 5,
                      decoration: BoxDecoration(
                        color: EditorColors.line,
                        borderRadius: BorderRadius.circular(2.5),
                      ),
                    ),
                    const SizedBox(height: 16),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 20),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            S.get('editor.customize_favorites'),
                            style: const TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.w800,
                              color: EditorColors.text,
                            ),
                          ),
                          TextButton(
                            onPressed: () {
                              _saveFavoriteTools();
                              Navigator.pop(context);
                              _mutate(() {}); // Refresh parent state
                            },
                            child: Text(
                              S.get('editor.done'),
                              style: const TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w800,
                                color: EditorColors.accent,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 20, vertical: 4),
                      child: Text(
                        S.get('editor.customize_favorites_help'),
                        style: const TextStyle(
                          fontSize: 13,
                          color: EditorColors.textDim,
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Expanded(
                      child: GridView.builder(
                        controller: scrollController,
                        padding: const EdgeInsets.all(16),
                        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: 3,
                          mainAxisSpacing: 12,
                          crossAxisSpacing: 12,
                          mainAxisExtent: _toolTileExtent(context,
                              MediaQuery.sizeOf(context).width / 3 - 20),
                        ),
                        itemCount: _gridTools.length,
                        itemBuilder: (context, index) {
                          final tool = _gridTools[index];
                          final isFav = _favoriteToolIds.contains(tool.id);
                          return GestureDetector(
                            onTap: () {
                              hapticLight();
                              setSheetState(() {
                                if (isFav) {
                                  _favoriteToolIds.remove(tool.id);
                                } else {
                                  _favoriteToolIds.add(tool.id);
                                }
                              });
                            },
                            child: AnimatedContainer(
                              duration:
                                  AppMotion.duration(context, AppMotion.panel),
                              decoration: BoxDecoration(
                                color: EditorColors.control,
                                borderRadius: BorderRadius.circular(16),
                                border: Border.all(
                                  color: isFav
                                      ? EditorColors.accent
                                      : Colors.transparent,
                                  width: 2,
                                ),
                              ),
                              child: Stack(
                                children: [
                                  Center(
                                    child: Column(
                                      mainAxisAlignment:
                                          MainAxisAlignment.center,
                                      children: [
                                        Icon(
                                          tool.icon,
                                          size: 24,
                                          color: EditorColors.text,
                                        ),
                                        const SizedBox(height: 6),
                                        Text(
                                          tool.label,
                                          textAlign: TextAlign.center,
                                          maxLines: 2,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 13,
                                            fontWeight: isFav
                                                ? FontWeight.w800
                                                : FontWeight.normal,
                                            color: EditorColors.text,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  if (isFav)
                                    const Positioned(
                                      top: 8,
                                      right: 8,
                                      child: Icon(
                                        Icons.check_circle_rounded,
                                        size: 22,
                                        color: EditorColors.accent,
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                  ],
                );
              },
            );
          },
        );
      },
    );
  }

  /// 도구 탭에 놓는 도구. 아래 줄에 제 단추가 있는 조절과 자르기는 뺀다.
  List<EditorToolDefinition> get _gridTools => [
        for (final tool in _tools)
          if (!_directTools.contains(tool.id)) tool,
      ];

  Widget _buildToolsGridView() {
    final tools = _gridTools;
    final pinned = [
      for (final tool in tools)
        if (_favoriteToolIds.contains(tool.id)) tool,
    ];
    // 이름의 너비를 판 안의 글자 모양으로 재야 해서 안쪽 context를 쓴다.
    return LayoutBuilder(builder: (context, constraints) {
      final cell = (constraints.maxWidth - 16) / 4;
      final extent = _toolTileExtent(context, cell);
      return SizedBox(
        // 자주 쓰는 줄과 그 아래 한 줄이 잘리지 않고 보인다.
        height: 2 * extent + 76,
        child: CustomScrollView(
          key: const ValueKey('editor-tools-grid'),
          slivers: [
            SliverToBoxAdapter(child: _groupTitle(S.get('preset.title'))),
            SliverToBoxAdapter(child: _buildPresetRow(extent, cell)),
            ..._toolGroup(
              extent,
              S.get('editor.faves'),
              pinned,
              last: _toolTile(
                key: const ValueKey('editor-tools-edit'),
                icon: Icons.edit_outlined,
                label: S.get('editor.edit_favorites'),
                outlined: true,
                onTap: _showCustomizeFavoritesSheet,
              ),
            ),
            for (final group in _toolGroups)
              ..._toolGroup(extent, S.get(group.l10nKey), [
                for (final id in group.toolIds)
                  for (final tool in tools)
                    if (tool.id == id && !pinned.contains(tool)) tool,
              ]),
            const SliverToBoxAdapter(child: SizedBox(height: 8)),
          ],
        ),
      );
    });
  }

  Widget _groupTitle(String title) => Padding(
        padding: const EdgeInsets.fromLTRB(18, 2, 18, 8),
        child: Text(
          title,
          style: const TextStyle(
            fontSize: 15,
            height: 1.4,
            fontWeight: FontWeight.w600,
            color: EditorColors.textDim,
          ),
        ),
      );

  List<Widget> _toolGroup(
    double extent,
    String title,
    List<EditorToolDefinition> tools, {
    Widget? last,
  }) {
    if (tools.isEmpty && last == null) return const [];
    return [
      SliverToBoxAdapter(child: _groupTitle(title)),
      SliverPadding(
        padding: const EdgeInsets.symmetric(horizontal: 8),
        sliver: SliverGrid(
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 4,
            mainAxisExtent: extent,
          ),
          delegate: SliverChildListDelegate([
            for (final tool in tools) _buildToolTile(tool),
            if (last != null) last,
          ]),
        ),
      ),
    ];
  }

  /// 아래 줄. 필터와 도구는 위의 판을 바꾸고, 조절과 자르기는 바로 그 도구를 연다.
  Widget _buildMainBottomNavigation() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 4, 8, 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _navItem(
            label: S.get('editor.style'),
            icon: Icons.animation_rounded,
            selected: _mainNavTab == _MainNavTab.style,
            onTap: () => _mutate(() => _mainNavTab = _MainNavTab.style),
          ),
          for (final id in _directTools) _directToolItem(id),
          _navItem(
            label: S.get('editor.tools'),
            icon: Icons.grid_view_rounded,
            selected: _mainNavTab == _MainNavTab.tools,
            onTap: () => _mutate(() => _mainNavTab = _MainNavTab.tools),
          ),
        ],
      ),
    );
  }

  Widget _directToolItem(String id) {
    final tool = _tools.firstWhere((tool) => tool.id == id);
    return _navItem(
      key: ValueKey('editor-tool-$id'),
      label: tool.label,
      icon: tool.icon,
      changed: _isToolModified(id),
      onTap: () => _activateTool(id, tool.label),
    );
  }

  Widget _navItem({
    Key? key,
    required String label,
    required IconData icon,
    bool? selected,
    bool changed = false,
    required VoidCallback onTap,
  }) {
    final active = selected ?? false;
    final color = active ? EditorColors.accent : EditorColors.text;
    return Expanded(
      child: Pressable(
        label: label,
        selected: selected,
        value: changed ? S.get('editor.changed') : null,
        onTap: () {
          if (active) return;
          hapticLight();
          onTap();
        },
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Column(
            key: key,
            mainAxisSize: MainAxisSize.min,
            children: [
              Stack(
                clipBehavior: Clip.none,
                children: [
                  Icon(icon, size: 28, color: color),
                  if (changed)
                    Positioned(top: -2, right: -6, child: _modifiedDot()),
                ],
              ),
              const SizedBox(height: 4),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  label,
                  maxLines: 1,
                  style: TextStyle(
                    fontSize: 13,
                    height: 1.3,
                    fontWeight: active ? FontWeight.w800 : FontWeight.w500,
                    color: color,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildBottomPanelContent() {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const SizedBox(height: 10),
        if (_isToolActive) ...[
          _buildActiveToolControls(),
          _buildActiveToolBottomBar(),
        ] else ...[
          switch (_mainNavTab) {
            _MainNavTab.style => _buildFilterTab(),
            _MainNavTab.tools => _buildToolsGridView(),
          },
          _buildMainBottomNavigation(),
        ],
      ],
    );
  }

  Widget _buildFilterTab() {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        _buildFilterStrip(),
        if (_showFavoriteTip)
          Container(
            margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            padding: const EdgeInsets.only(left: 12),
            decoration: BoxDecoration(
              color: EditorColors.control,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              children: [
                const Icon(Icons.lightbulb_outline_rounded,
                    color: EditorColors.accent, size: 22),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    S.get('editor.favorite_tip'),
                    style: const TextStyle(
                      fontSize: 15,
                      color: EditorColors.text,
                    ),
                  ),
                ),
                IconButton(
                  tooltip: S.get('editor.got_it'),
                  constraints:
                      const BoxConstraints.tightFor(width: 48, height: 48),
                  icon: const Icon(Icons.close_rounded,
                      color: EditorColors.textDim, size: 22),
                  onPressed: () {
                    _mutate(() => _showFavoriteTip = false);
                    _saveFavoriteTipDismissed();
                  },
                ),
              ],
            ),
          ),
      ],
    );
  }

  /// 필터 고르기와 강도.
  Widget _buildFilterStrip() {
    final preset = _selectedPreset;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        FilterStrip(
          presets: _allPresets,
          selectedId: preset?.id,
          favoriteIds: _favoriteFilterIds,
          thumbnails: _filterThumbnails,
          onThumbnailNeeded: _requestFilterThumbnail,
          onSelect: (preset) => unawaited(_chooseFilter(preset)),
          onFavoriteToggle: _toggleFavorite,
          onImportTone: kPhotoFilterGenerationEnabled
              ? () => unawaited(_importTone())
              : null,
        ),
        if (preset != null && preset.lutPath.isNotEmpty)
          IntensitySlider(
            value: _intensity,
            onChangeStart: (_) => unawaited(_startLiveSliding()),
            onChanged: (v) {
              _mutate(() => _intensity = v);
              _liveIntensityNotifier.value = v;
              if (!_isSliding) _debouncedPreview();
            },
            onChangeEnd: (_) {
              _commitFilter();
              _isSliding ? _endLiveSliding() : _renderPreview();
            },
          ),
      ],
    );
  }

  Widget _buildExportOverlay() {
    return ColoredBox(
      color: const Color(0xB3000000),
      child: Center(
        child: Container(
          width: 264,
          padding: const EdgeInsets.fromLTRB(20, 24, 20, 16),
          decoration: BoxDecoration(
            color: EditorColors.panel,
            borderRadius: BorderRadius.circular(20),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox.square(
                dimension: 76,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    CircularProgressIndicator(
                      value: _exportProgress,
                      strokeWidth: 6,
                      strokeCap: StrokeCap.round,
                      color: EditorColors.accent,
                      backgroundColor: EditorColors.control,
                    ),
                    Center(
                      child: Text(
                        '${(_exportProgress * 100).round()}%',
                        textScaler: TextScaler.noScaling,
                        style: const TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w600,
                          fontFeatures: [FontFeature.tabularFigures()],
                          color: EditorColors.text,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 18),
              Text(
                S.get(_exportForShare ? 'editor.sharing' : 'editor.exporting'),
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w600,
                  color: EditorColors.text,
                ),
              ),
              const SizedBox(height: 18),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton(
                  onPressed: _cancelExport,
                  child: Text(S.get('editor.cancel_export')),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// 편집 화면의 아래 시트. 편집 화면과 같은 어두운 색을 쓴다.
  Future<T?> _showEditorSheet<T>({
    required WidgetBuilder builder,
    bool isScrollControlled = false,
  }) =>
      showModalBottomSheet<T>(
        context: context,
        backgroundColor: EditorColors.panel,
        isScrollControlled: isScrollControlled,
        builder: (_) => Theme(
          data: AppTheme.dark,
          child: Material(
            type: MaterialType.transparency,
            child: Builder(builder: builder),
          ),
        ),
      );
}

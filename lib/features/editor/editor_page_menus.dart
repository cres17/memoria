part of 'editor_page.dart';

extension _EditorPageMenus on _EditorPageState {
  /// 도구를 연 동안의 아래 줄: 취소, 초기화, 도구 이름, 원본 보기, 적용.
  /// 엄지가 닿는 곳에 모두 모아 위쪽은 사진만 남긴다.
  Widget _buildActiveToolBottomBar() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Row(
        children: [
          IconButton(
            tooltip: S.get('common.cancel'),
            constraints: const BoxConstraints.tightFor(width: 48, height: 48),
            icon: const Icon(Icons.close_rounded,
                size: 26, color: AppColors.textPrimary),
            onPressed: () {
              hapticLight();
              _cancelActiveTool();
            },
          ),
          IconButton(
            tooltip: S.get('editor.reset'),
            constraints: const BoxConstraints.tightFor(width: 48, height: 48),
            icon: const Icon(Icons.refresh_rounded,
                size: 24, color: AppColors.textSecondary),
            onPressed: () {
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
                fontFamily: 'NotoSerif',
                fontSize: 14,
                fontWeight: FontWeight.w700,
                color: AppColors.textPrimary,
              ),
            ),
          ),
          if (_canCompare)
            _buildCompareButton(color: AppColors.textSecondary)
          else
            const SizedBox(width: 48),
          IconButton(
            tooltip: S.get('editor.apply'),
            constraints: const BoxConstraints.tightFor(width: 48, height: 48),
            icon: Container(
              width: 36,
              height: 36,
              decoration: const BoxDecoration(
                color: AppColors.oceanFoam,
                shape: BoxShape.circle,
              ),
              child: const Icon(Icons.check_rounded,
                  size: 24, color: Colors.white),
            ),
            padding: EdgeInsets.zero,
            onPressed: () {
              hapticLight();
              _applyActiveTool();
            },
          ),
        ],
      ),
    );
  }

  /// 누르고 있는 동안 원본을 보여 주고, 짧게 누르면 고정한다.
  Widget _buildCompareButton({required Color color}) {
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
            child: Icon(
              Icons.compare_rounded,
              size: 24,
              color: _showComparePreview ? const Color(0xFFFFC400) : color,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildFavoriteToolsDock() {
    final favTools =
        _tools.where((t) => _favoriteToolIds.contains(t.id)).toList();
    return SizedBox(
      height: 84,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        children: [
          for (final tool in favTools)
            _DockButton(
              icon: tool.icon,
              label: tool.label,
              changed: _isToolModified(tool.id),
              onTap: () => _activateTool(tool.id, tool.label),
            ),
          _DockButton(
            icon: Icons.add_rounded,
            label: S.get('editor.customize'),
            subtle: true,
            onTap: _showCustomizeFavoritesSheet,
          ),
        ],
      ),
    );
  }

  void _showCustomizeFavoritesSheet() {
    hapticLight();
    showModalBottomSheet(
      context: context,
      backgroundColor: const Color(0xFFF7F7F5),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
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
                        color: Colors.black12,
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
                              fontFamily: 'NotoSerif',
                              fontSize: 16,
                              fontWeight: FontWeight.bold,
                              color: Colors.black87,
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
                                fontFamily: 'NotoSerif',
                                fontSize: 14,
                                fontWeight: FontWeight.bold,
                                color: Color(0xFFFFC400),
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
                          fontFamily: 'NotoSerif',
                          fontSize: 12,
                          color: Colors.black54,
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
                          mainAxisExtent:
                              _toolTileExtent(context, iconSize: 24) + 8,
                        ),
                        itemCount: _tools.length,
                        itemBuilder: (context, index) {
                          final tool = _tools[index];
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
                              duration: const Duration(milliseconds: 180),
                              decoration: BoxDecoration(
                                color: isFav
                                    ? Colors.white
                                    : const Color(0xFFECECE9),
                                borderRadius: BorderRadius.circular(16),
                                border: Border.all(
                                  color: isFav
                                      ? const Color(0xFFFFC400)
                                      : Colors.transparent,
                                  width: 2.0,
                                ),
                                boxShadow: isFav
                                    ? [
                                        BoxShadow(
                                          color: const Color(0xFFFFC400)
                                              .withValues(alpha: 0.15),
                                          blurRadius: 8,
                                          offset: const Offset(0, 3),
                                        ),
                                      ]
                                    : null,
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
                                          color: isFav
                                              ? Colors.black87
                                              : Colors.black54,
                                        ),
                                        const SizedBox(height: 6),
                                        Text(
                                          tool.label,
                                          textAlign: TextAlign.center,
                                          maxLines: 2,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontFamily: 'NotoSerif',
                                            fontSize: 12,
                                            fontWeight: isFav
                                                ? FontWeight.bold
                                                : FontWeight.normal,
                                            color: isFav
                                                ? Colors.black87
                                                : Colors.black54,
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
                                        size: 16,
                                        color: Color(0xFFFFC400),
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

  Widget _buildToolsGridView() {
    final byId = {for (final tool in _tools) tool.id: tool};
    final columns = MediaQuery.sizeOf(context).width < 360 ? 4 : 5;
    return SizedBox(
      height: 236,
      child: CustomScrollView(
        key: const ValueKey('editor-tools-grid'),
        slivers: [
          for (final group in _toolGroups) ...[
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
                child: Text(
                  S.get(group.l10nKey),
                  style: const TextStyle(
                    fontFamily: 'NotoSerif',
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                    color: Colors.black54,
                  ),
                ),
              ),
            ),
            SliverPadding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              sliver: SliverGrid(
                // 폭 비율이 아니라 아이콘 + 라벨 두 줄 높이로 정한다. 좁은 화면
                // (타일 폭 약 64dp)에서 비율로 정하면 두 줄 라벨이 넘쳤다.
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: columns,
                  mainAxisExtent: _toolTileExtent(context, iconSize: 24),
                ),
                delegate: SliverChildListDelegate([
                  for (final id in group.toolIds)
                    if (byId[id] != null) _buildToolTile(byId[id]!),
                ]),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildMainBottomNavigation() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
      child: Row(
        children: [
          // 좁은 화면·큰 글자에서 넘치지 않도록 각 탭이 남는 폭 안에서 줄어든다.
          Expanded(
              child: _buildNavTabItem(_MainNavTab.style, S.get('editor.style'),
                  Icons.style_outlined)),
          Expanded(
              child: _buildNavTabItem(_MainNavTab.tools, S.get('editor.tools'),
                  Icons.grid_view_rounded)),
          Expanded(
              child: _buildNavTabItem(_MainNavTab.export,
                  S.get('editor.export'), Icons.ios_share_rounded)),
        ],
      ),
    );
  }

  Widget _buildNavTabItem(_MainNavTab tab, String label, IconData icon) {
    final active = _mainNavTab == tab;
    return Semantics(
      button: true,
      selected: active,
      label: label,
      excludeSemantics: true,
      onTap: () => _mutate(() => _mainNavTab = active ? null : tab),
      child: _buildNavTabBody(tab, label, icon, active),
    );
  }

  Widget _buildExportMenu() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Column(
        children: [
          _buildExportTile(
            title: S.get('editor.save_to_photos'),
            subtitle: S.get('editor.save_to_photos_sub'),
            icon: Icons.save_alt_rounded,
            onTap: () {
              hapticLight();
              _export();
            },
          ),
          const SizedBox(height: 12),
          _buildExportTile(
            key: _shareButtonKey,
            title: S.get('editor.share'),
            subtitle: S.get('editor.share_sub'),
            icon: Icons.share_rounded,
            onTap: () {
              hapticLight();
              _export(share: true);
            },
          ),
        ],
      ),
    );
  }

  Widget _buildExportTile({
    Key? key,
    required String title,
    required String subtitle,
    required IconData icon,
    required VoidCallback onTap,
  }) {
    return InkWell(
      key: key,
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: Colors.black.withValues(alpha: 0.04),
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.02),
              blurRadius: 4,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: const Color(0xFFFFC400).withValues(alpha: 0.12),
                shape: BoxShape.circle,
              ),
              child: Icon(
                icon,
                color: Colors.black87,
                size: 20,
              ),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      fontFamily: 'NotoSerif',
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: Colors.black87,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: const TextStyle(
                      fontFamily: 'NotoSerif',
                      fontSize: 12,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
            const Icon(
              Icons.chevron_right_rounded,
              color: AppColors.textSecondary,
              size: 20,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildBottomPanelContent() {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const SizedBox(height: 6),
        if (_isToolActive) ...[
          _buildActiveToolControls(),
          _buildActiveToolBottomBar(),
        ] else ...[
          if (_mainNavTab == null) ...[
            _buildFavoriteToolsDock(),
          ] else if (_mainNavTab == _MainNavTab.style) ...[
            _buildFilterStrip(_selectPresetForPreview),
            if (_showFavoriteTip)
              Container(
                margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(
                  color: const Color(0xFFFFFBE6),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: const Color(0xFFFFE58F)),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.lightbulb_outline_rounded,
                        color: Color(0xFFFAAD14), size: 16),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        S.get('editor.favorite_tip'),
                        style: const TextStyle(
                          fontFamily: 'NotoSerif',
                          fontSize: 12,
                          color: Colors.black87,
                        ),
                      ),
                    ),
                    TextButton(
                      onPressed: () {
                        _mutate(() => _showFavoriteTip = false);
                        _saveFavoriteTipDismissed();
                      },
                      style: TextButton.styleFrom(
                        minimumSize: Size.zero,
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      child: Text(
                        S.get('editor.got_it'),
                        style: const TextStyle(
                          fontFamily: 'NotoSerif',
                          fontSize: 12,
                          color: AppColors.oceanFoam,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
          ] else if (_mainNavTab == _MainNavTab.tools) ...[
            _buildToolsGridView(),
          ] else if (_mainNavTab == _MainNavTab.export) ...[
            _buildExportMenu(),
          ],
          _buildMainBottomNavigation(),
        ],
      ],
    );
  }

  /// 필터 고르기와 강도. 스타일 탭과 필터 도구가 같은 모양을 쓴다.
  Widget _buildFilterStrip(ValueChanged<FilterPreset?> onSelect) {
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
          onSelect: onSelect,
          onFavoriteToggle: _toggleFavorite,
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
            onChangeEnd: (_) =>
                _isSliding ? _endLiveSliding() : _renderPreview(),
          ),
      ],
    );
  }

  Widget _buildExportOverlay() {
    return ClipRect(
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 8.0, sigmaY: 8.0),
        child: Container(
          color: AppColors.overlay40,
          child: Center(
            child: Container(
              margin: const EdgeInsets.symmetric(horizontal: 40),
              padding: const EdgeInsets.all(28),
              decoration: BoxDecoration(
                color: const Color(
                    0xE6092717), // Premium dark theme matching oceanFoam
                borderRadius: BorderRadius.circular(24),
                border: Border.all(
                  color: Colors.white.withValues(alpha: 0.12),
                  width: 1.5,
                ),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.4),
                    blurRadius: 24,
                    offset: const Offset(0, 12),
                  ),
                ],
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.08),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      _exportForShare
                          ? Icons.ios_share_rounded
                          : Icons.save_alt_rounded,
                      color: const Color(0xFFFFC400),
                      size: 28,
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    _exportForShare
                        ? S.get('editor.sharing')
                        : S.get('editor.exporting'),
                    style: const TextStyle(
                      fontFamily: 'NotoSerif',
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                      color: Colors.white,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    _exportForShare
                        ? S.get('editor.sharing_sub')
                        : S.get('editor.exporting_sub'),
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontFamily: 'NotoSerif',
                      fontSize: 12,
                      color: Colors.white.withValues(alpha: 0.7),
                      height: 1.4,
                    ),
                  ),
                  const SizedBox(height: 24),
                  Column(
                    children: [
                      LinearProgressIndicator(
                        value: _exportProgress,
                        minHeight: 4,
                        backgroundColor: Colors.white.withValues(alpha: 0.1),
                        valueColor: const AlwaysStoppedAnimation<Color>(
                            Color(0xFFFFC400)),
                      ),
                      const SizedBox(height: 14),
                      Text(
                        '${(_exportProgress * 100).round()}%',
                        style: const TextStyle(
                          fontFamily: 'NotoSerif',
                          fontSize: 14,
                          fontWeight: FontWeight.bold,
                          color: Colors.white,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 24),
                  GestureDetector(
                    onTap: _cancelExport,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 24, vertical: 10),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.08),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(
                          color: Colors.white.withValues(alpha: 0.12),
                        ),
                      ),
                      child: Text(
                        S.get('editor.cancel_export'),
                        style: const TextStyle(
                          fontFamily: 'NotoSerif',
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: Colors.white70,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

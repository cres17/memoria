part of 'create_filter_page.dart';

/// 두 가지 방법 중 하나를 고르는 스위치. 고른 쪽만 흰 단추로 떠 보인다.
class _ModeToggle extends StatelessWidget {
  final _CreateFilterMode mode;
  final ValueChanged<_CreateFilterMode> onChanged;

  const _ModeToggle({
    required this.mode,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      key: const ValueKey('create-filter-mode-toggle'),
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: AppColors.mintSoft,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          _segment(
            _CreateFilterMode.style,
            S.get('create.mode_style'),
            S.get('create.mode_style_hint'),
          ),
          _segment(
            _CreateFilterMode.pair,
            S.get('create.mode_pair'),
            S.get('create.mode_pair_hint'),
          ),
        ],
      ),
    );
  }

  Widget _segment(_CreateFilterMode value, String label, String hint) {
    final selected = mode == value;
    return Expanded(
      child: Semantics(
        button: true,
        selected: selected,
        label: label,
        hint: hint,
        excludeSemantics: true,
        child: Material(
          color: selected ? AppColors.cloudWhite : Colors.transparent,
          elevation: selected ? 1 : 0,
          shadowColor: const Color(0x40000000),
          borderRadius: BorderRadius.circular(11),
          child: InkWell(
            onTap: () => onChanged(value),
            borderRadius: BorderRadius.circular(11),
            child: Container(
              constraints: const BoxConstraints(minHeight: 48),
              alignment: Alignment.center,
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  label,
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: selected ? FontWeight.w800 : FontWeight.w500,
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

class _PairImageStage extends StatelessWidget {
  final String? beforePath;
  final String? afterPath;
  final _PairSlot activeSlot;
  final bool generating;
  final ValueChanged<_PairSlot> onSelectSlot;
  final ValueChanged<_PairSlot> onClearSlot;
  final VoidCallback onPickImage;

  const _PairImageStage({
    required this.beforePath,
    required this.afterPath,
    required this.activeSlot,
    required this.generating,
    required this.onSelectSlot,
    required this.onClearSlot,
    required this.onPickImage,
  });

  @override
  Widget build(BuildContext context) {
    Widget slot(_PairSlot slot, String label, String? path) => Expanded(
          child: _PairImageSlot(
            key: ValueKey('pair-slot-${slot.name}'),
            label: label,
            imagePath: path,
            selected: activeSlot == slot,
            enabled: !generating,
            onTap: () {
              onSelectSlot(slot);
              onPickImage();
            },
            onClear: () => onClearSlot(slot),
          ),
        );
    return AspectRatio(
      aspectRatio: 5 / 4,
      child: Row(
        children: [
          slot(_PairSlot.before, S.get('create.before'), beforePath),
          const SizedBox(width: 10),
          slot(_PairSlot.after, S.get('create.after'), afterPath),
        ],
      ),
    );
  }
}

class _PairImageSlot extends StatelessWidget {
  final String label;
  final String? imagePath;
  final bool selected;
  final bool enabled;
  final VoidCallback onTap;
  final VoidCallback onClear;

  const _PairImageSlot({
    super.key,
    required this.label,
    required this.imagePath,
    required this.selected,
    required this.enabled,
    required this.onTap,
    required this.onClear,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.mintSoft,
      borderRadius: BorderRadius.circular(20),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: enabled ? onTap : null,
        child: Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: selected ? AppColors.oceanFoam : Colors.transparent,
              width: 3,
            ),
          ),
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (imagePath != null)
                Image.file(
                  File(imagePath!),
                  fit: BoxFit.cover,
                  errorBuilder: (_, __, ___) => const Center(
                    child: Icon(Icons.broken_image_outlined),
                  ),
                )
              else
                const Center(
                  child: Icon(
                    Icons.add_photo_alternate_outlined,
                    size: 44,
                    color: AppColors.oceanFoam,
                  ),
                ),
              Positioned(
                left: 10,
                bottom: 10,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: selected
                        ? AppColors.oceanFoam
                        : AppColors.cloudWhite.withValues(alpha: 0.92),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Padding(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                    child: Text(
                      label,
                      style: TextStyle(
                        color: selected ? Colors.white : AppColors.textPrimary,
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ),
              ),
              if (imagePath != null && enabled)
                Positioned(
                  top: 8,
                  right: 8,
                  child: IconButton.filled(
                    key: ValueKey('pair-slot-clear-${label.toLowerCase()}'),
                    onPressed: onClear,
                    icon: const Icon(Icons.close_rounded, size: 22),
                    style: IconButton.styleFrom(
                      backgroundColor: AppColors.overlay40,
                      foregroundColor: Colors.white,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 톤을 가져올 사진을 모으는 칸. 고른 사진 옆에 늘 더하기 칸이 있어 여러 장을 모을 수
/// 있음을 보인다.
class _ImageStage extends StatelessWidget {
  static const double _gap = 6;

  final List<String> imagePaths;
  final VoidCallback onAdd;
  final ValueChanged<String> onRemove;

  const _ImageStage({
    required this.imagePaths,
    required this.onAdd,
    required this.onRemove,
  });

  @override
  Widget build(BuildContext context) {
    return AspectRatio(
      // 아래의 최근 사진까지 한 화면에 보이게 낮게 둔다. 고른 뒤에도 같은 높이라
      // 사진을 이어서 누르는 동안 줄이 손가락 아래에서 움직이지 않는다.
      aspectRatio: 4 / 3,
      child: imagePaths.isEmpty ? _empty() : _chosen(),
    );
  }

  Widget _empty() => Material(
        color: AppColors.mintSoft,
        borderRadius: BorderRadius.circular(20),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onAdd,
          child: Center(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    FilledButton.icon(
                      key: const ValueKey('style-stage-picker'),
                      onPressed: onAdd,
                      icon: const Icon(Icons.add_photo_alternate_rounded),
                      label: Text(S.get('create.btn_image')),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      S.get('create.count_hint'),
                      style: const TextStyle(
                        fontSize: 15,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );

  Widget _chosen() {
    final cells = [
      for (final path in imagePaths) _photo(path),
      if (imagePaths.length < kMaxReferencePhotos) _add(),
    ];
    final (columns, rows) = switch (cells.length) {
      <= 2 => (2, 1),
      <= 4 => (2, 2),
      <= 6 => (3, 2),
      <= 9 => (3, 3),
      _ => (4, 3),
    };
    return Column(
      children: [
        for (var row = 0; row < rows; row++) ...[
          if (row > 0) const SizedBox(height: _gap),
          Expanded(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var i = row * columns; i < (row + 1) * columns; i++) ...[
                  if (i > row * columns) const SizedBox(width: _gap),
                  Expanded(
                    child: i < cells.length ? cells[i] : const SizedBox(),
                  ),
                ],
              ],
            ),
          ),
        ],
      ],
    );
  }

  Widget _photo(String path) => ClipRRect(
        key: ValueKey('style-photo-$path'),
        borderRadius: BorderRadius.circular(14),
        child: Stack(
          fit: StackFit.expand,
          children: [
            Image.file(
              File(path),
              fit: BoxFit.cover,
              // 원본 크기로 열면 열 장을 고를 때 메모리가 모자란다.
              cacheWidth: 800,
              errorBuilder: (_, __, ___) => const ColoredBox(
                color: AppColors.mintSoft,
                child: Icon(Icons.broken_image_outlined),
              ),
            ),
            Align(
              alignment: Alignment.topRight,
              child: IconButton(
                tooltip: S.get('create.remove_photo'),
                onPressed: () => onRemove(path),
                icon: const DecoratedBox(
                  decoration: BoxDecoration(
                    color: Color(0x99000000),
                    shape: BoxShape.circle,
                  ),
                  child: Padding(
                    padding: EdgeInsets.all(4),
                    child: Icon(Icons.close_rounded,
                        size: 20, color: AppColors.cloudWhite),
                  ),
                ),
              ),
            ),
          ],
        ),
      );

  Widget _add() => Semantics(
        button: true,
        label: S.get('create.btn_add'),
        excludeSemantics: true,
        child: Material(
          color: AppColors.mintSoft,
          borderRadius: BorderRadius.circular(14),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            key: const ValueKey('style-stage-add'),
            onTap: onAdd,
            child: Center(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.add_rounded,
                        size: 36, color: AppColors.oceanFoam),
                    Text(
                      '${imagePaths.length}/$kMaxReferencePhotos',
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        color: AppColors.textSecondary,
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

class _RecentPhotoStrip extends StatelessWidget {
  final List<RecentPhotoItem> items;
  final bool loading;
  final bool loadingMore;
  final RecentPhotoLoadState state;
  final bool hasMore;
  final int unavailableCount;
  final List<String> selectedAssetIds;
  final Set<String> resolvingAssetIds;
  final ValueChanged<RecentPhotoItem> onSelect;
  final VoidCallback onRetry;
  final VoidCallback onLoadMore;
  final VoidCallback onOpenPicker;

  const _RecentPhotoStrip({
    required this.items,
    required this.loading,
    required this.loadingMore,
    required this.state,
    required this.hasMore,
    required this.unavailableCount,
    required this.selectedAssetIds,
    required this.resolvingAssetIds,
    required this.onSelect,
    required this.onRetry,
    required this.onLoadMore,
    required this.onOpenPicker,
  });

  @override
  Widget build(BuildContext context) {
    final isEnglish = Localizations.localeOf(context).languageCode == 'en';
    if (loading) {
      return const SizedBox(
        height: 96,
        child: Center(child: CircularProgressIndicator()),
      );
    }
    if (items.isEmpty) {
      final (icon, message, actionLabel, action) = switch (state) {
        RecentPhotoLoadState.denied => (
            Icons.photo_library_outlined,
            isEnglish
                ? 'Photo access is needed to show recent photos.'
                : '최근 사진을 보려면 사진 접근 권한이 필요해요.',
            isEnglish ? 'Choose photo' : '사진 선택',
            onOpenPicker,
          ),
        RecentPhotoLoadState.empty => (
            Icons.photo_outlined,
            isEnglish
                ? 'There are no recent photos to show.'
                : '표시할 최근 사진이 없어요.',
            isEnglish ? 'Choose photo' : '사진 선택',
            onOpenPicker,
          ),
        RecentPhotoLoadState.unavailable => (
            Icons.cloud_off_outlined,
            isEnglish
                ? 'Photo thumbnails are unavailable. Check iCloud and try again.'
                : '사진 미리보기를 불러올 수 없어요. iCloud 상태를 확인해 주세요.',
            isEnglish ? 'Try again' : '다시 시도',
            onRetry,
          ),
        _ => (
            Icons.refresh_rounded,
            isEnglish
                ? 'Recent photos could not be loaded.'
                : '최근 사진을 불러오지 못했어요.',
            isEnglish ? 'Try again' : '다시 시도',
            onRetry,
          ),
      };
      return Container(
        key: const ValueKey('recent-photo-state'),
        width: double.infinity,
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: AppColors.cloudSilk,
          borderRadius: BorderRadius.circular(14),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(icon, color: AppColors.textSecondary),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    message,
                    style: const TextStyle(
                      fontSize: 15,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ),
              ],
            ),
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: TextButton(
                key: const ValueKey('recent-photo-state-action'),
                onPressed: action,
                child: Text(actionLabel),
              ),
            ),
          ],
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text(
              isEnglish ? 'Recent photos' : '최근 사진',
              style: const TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w600,
                color: AppColors.textPrimary,
              ),
            ),
            if (state == RecentPhotoLoadState.limited) ...[
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  isEnglish ? 'Showing photos you allowed' : '허용한 사진만 표시 중',
                  key: const ValueKey('recent-photo-limited-label'),
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 13,
                    color: AppColors.textTertiary,
                  ),
                ),
              ),
            ],
            if (unavailableCount > 0) ...[
              const SizedBox(width: 8),
              Text(
                isEnglish
                    ? '$unavailableCount unavailable'
                    : '$unavailableCount장 불러오기 실패',
                key: const ValueKey('recent-photo-partial-unavailable'),
                style: const TextStyle(
                  fontSize: 13,
                  color: AppColors.textSecondary,
                ),
              ),
            ],
          ],
        ),
        const SizedBox(height: 8),
        SizedBox(
          height: 88,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: items.length + (hasMore ? 1 : 0),
            separatorBuilder: (_, __) => const SizedBox(width: 8),
            itemBuilder: (_, index) {
              if (index == items.length) {
                return SizedBox(
                  width: 88,
                  child: OutlinedButton(
                    key: const ValueKey('recent-photo-load-more'),
                    onPressed: loadingMore ? null : onLoadMore,
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    child: loadingMore
                        ? const SizedBox.square(
                            dimension: 22,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : Text(isEnglish ? 'More' : '더 보기'),
                  ),
                );
              }
              final item = items[index];
              final selectedIndex = selectedAssetIds.indexOf(item.assetId);
              final selected = selectedIndex >= 0;
              final resolving = resolvingAssetIds.contains(item.assetId);
              return GestureDetector(
                key: ValueKey('recent-photo-$index'),
                onTap: resolving ? null : () => onSelect(item),
                child: Stack(
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(12),
                      child: Image.memory(
                        item.thumbnailBytes,
                        width: 88,
                        height: 88,
                        fit: BoxFit.cover,
                        errorBuilder: (_, __, ___) => const ColoredBox(
                          color: AppColors.cloudVeil,
                          child: SizedBox.square(
                            dimension: 88,
                            child: Icon(
                              Icons.broken_image_outlined,
                              color: AppColors.textTertiary,
                            ),
                          ),
                        ),
                      ),
                    ),
                    if (resolving)
                      const Positioned.fill(
                        child: ColoredBox(
                          color: AppColors.overlay40,
                          child: Center(
                            child: SizedBox.square(
                              dimension: 22,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            ),
                          ),
                        ),
                      ),
                    if (selected)
                      Positioned.fill(
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: AppColors.oceanFoam.withValues(alpha: 0.25),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                                color: AppColors.oceanFoam, width: 3),
                          ),
                        ),
                      ),
                    if (selected)
                      Positioned(
                        top: 6,
                        right: 6,
                        child: Container(
                          key: ValueKey(
                            'recent-photo-selection-${selectedIndex + 1}',
                          ),
                          width: 25,
                          height: 25,
                          alignment: Alignment.center,
                          decoration: const BoxDecoration(
                            color: AppColors.oceanFoam,
                            shape: BoxShape.circle,
                          ),
                          child: Text(
                            '${selectedIndex + 1}',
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
              );
            },
          ),
        ),
      ],
    );
  }
}

import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:image/image.dart' as img;
import '../../../core/theme/app_colors.dart';
import '../../../core/l10n/strings.dart';
import '../../../core/theme/app_motion.dart';
import '../../../core/utils/platform_utils.dart';
import '../../../core/widgets/pressable.dart';
import '../../../domain/models/filter_preset.dart';
import 'editor_slider.dart';

class FilterStrip extends StatefulWidget {
  final List<FilterPreset> presets;
  final String? selectedId;
  final ValueChanged<FilterPreset?> onSelect;
  final Set<String>? favoriteIds;

  /// 지금 편집하는 사진에 필터를 입힌 미리보기(필터 id별). 아직 없으면 견본
  /// 사진을 보여 준다.
  final Map<String, Uint8List> thumbnails;

  /// 화면에 보이는 필터의 미리보기가 필요할 때 부른다.
  final ValueChanged<FilterPreset>? onThumbnailNeeded;
  final ValueChanged<String>? onFavoriteToggle;

  /// 주면 맨 앞에 '톤 가져오기' 칸을 둔다.
  final VoidCallback? onImportTone;

  const FilterStrip({
    super.key,
    required this.presets,
    required this.selectedId,
    required this.onSelect,
    this.favoriteIds,
    this.thumbnails = const {},
    this.onThumbnailNeeded,
    this.onFavoriteToggle,
    this.onImportTone,
  });

  static const _originalId = 'original';

  @override
  State<FilterStrip> createState() => _FilterStripState();
}

class _FilterStripState extends State<FilterStrip> {
  static const _tileWidth = 72.0;
  static const _tileGap = 10.0;
  static const _sidePadding = 16.0;

  final _scroll = ScrollController();

  @override
  void initState() {
    super.initState();
    _revealSelected(animate: false);
  }

  @override
  void didUpdateWidget(FilterStrip oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.selectedId != widget.selectedId ||
        oldWidget.presets.length != widget.presets.length) {
      _revealSelected(animate: true);
    }
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  /// 홈에서 고르고 들어온 필터나 방금 만든 필터가 화면 밖에 있으면 데려온다.
  void _revealSelected({required bool animate}) {
    final id = widget.selectedId;
    if (id == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients) return;
      final index = _ordered.indexWhere((preset) => preset.id == id);
      if (index < 0) return;
      final position = _scroll.position;
      final start = _sidePadding + (index + _leading) * (_tileWidth + _tileGap);
      final visible = start >= position.pixels &&
          start + _tileWidth <= position.pixels + position.viewportDimension;
      if (visible) return;
      final target = (start - (position.viewportDimension - _tileWidth) / 2)
          .clamp(0.0, position.maxScrollExtent);
      if (animate && !AppMotion.reduced(context)) {
        _scroll.animateTo(
          target,
          duration: AppMotion.panel,
          curve: AppMotion.easeOut,
        );
      } else {
        _scroll.jumpTo(target);
      }
    });
  }

  int get _leading => widget.onImportTone == null ? 0 : 1;

  /// 원본, 즐겨찾기, 나머지 순서.
  List<FilterPreset> get _ordered {
    final presets = widget.presets;
    final favorites = widget.favoriteIds ?? const <String>{};
    return [
      ...presets.where((preset) => preset.id == FilterStrip._originalId),
      ...presets.where((preset) =>
          preset.id != FilterStrip._originalId &&
          favorites.contains(preset.id)),
      ...presets.where((preset) =>
          preset.id != FilterStrip._originalId &&
          !favorites.contains(preset.id)),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final presets = _ordered;
    return SizedBox(
      height: 100,
      child: ListView.builder(
        controller: _scroll,
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: _sidePadding),
        itemCount: presets.length + _leading,
        itemBuilder: (context, index) {
          if (index < _leading) return _importTile();
          return _presetTile(presets[index - _leading]);
        },
      ),
    );
  }

  Widget _importTile() {
    return Pressable(
      key: const ValueKey('filter-import-tone'),
      label: S.get('home.tone'),
      onTap: widget.onImportTone,
      child: _tile(
        selected: false,
        name: S.get('home.tone'),
        child: const ColoredBox(
          color: AppColors.oceanBlue,
          child: Icon(
            Icons.colorize_rounded,
            color: AppColors.oceanFoam,
            size: 26,
          ),
        ),
      ),
    );
  }

  Widget _presetTile(FilterPreset preset) {
    final original = preset.id == FilterStrip._originalId;
    final selected =
        preset.id == (widget.selectedId ?? FilterStrip._originalId);
    final favorite = widget.favoriteIds?.contains(preset.id) ?? false;
    final name = original ? S.get('tone.original') : preset.name;
    widget.onThumbnailNeeded?.call(preset);
    return Pressable(
      label: name,
      selected: selected,
      onTap: () {
        hapticLight();
        widget.onSelect(selected ? null : preset);
      },
      onLongPress: widget.onFavoriteToggle == null || original
          ? null
          : () {
              hapticLight();
              widget.onFavoriteToggle!(preset.id);
            },
      child: _tile(
        selected: selected,
        name: name,
        child: _FilterThumbnail(
          preset: preset,
          bytes: widget.thumbnails[preset.id],
          selected: selected,
          isFavorite: favorite,
        ),
      ),
    );
  }

  Widget _tile({
    required bool selected,
    required String name,
    required Widget child,
  }) {
    return AnimatedContainer(
      duration: AppMotion.duration(context, AppMotion.panel),
      curve: AppMotion.easeOut,
      margin: const EdgeInsets.only(right: _tileGap, top: 4, bottom: 4),
      width: _tileWidth,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: selected ? AppColors.oceanFoam : Colors.transparent,
          width: 2.5,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: child,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            name,
            style: TextStyle(
              fontFamily: 'NotoSerif',
              fontSize: 12,
              fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
              color: selected ? AppColors.oceanFoam : AppColors.textSecondary,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }
}

class _FilterThumbnail extends StatelessWidget {
  final FilterPreset preset;
  final Uint8List? bytes;
  final bool selected;
  final bool isFavorite;

  const _FilterThumbnail({
    required this.preset,
    required this.bytes,
    required this.selected,
    required this.isFavorite,
  });

  @override
  Widget build(BuildContext context) {
    final path = preset.thumbnailPath;

    final own = bytes;
    Widget image;
    if (own != null) {
      image = Image.memory(own, fit: BoxFit.cover, gaplessPlayback: true);
    } else if (path.startsWith('assets/')) {
      image = Image.asset(
        path,
        fit: BoxFit.cover,
        errorBuilder: (_, __, ___) => _placeholder(),
      );
    } else if (path.isNotEmpty) {
      image = Image.file(
        File(path),
        fit: BoxFit.cover,
        errorBuilder: (_, __, ___) => _placeholder(),
      );
    } else {
      image = _placeholder();
    }

    return Stack(
      fit: StackFit.expand,
      children: [
        image,
        if (selected)
          Container(
            color: AppColors.oceanFoam.withValues(alpha: 0.15),
          ),
        if (preset.brand != null)
          Positioned(
            top: 4,
            left: 4,
            child: Container(
              key: ValueKey('filter-brand-${preset.id}'),
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.62),
                borderRadius: BorderRadius.circular(4),
                border: Border.all(color: Colors.white.withValues(alpha: 0.35)),
              ),
              child: Text(
                preset.brand!.wordmark,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 6.5,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.35,
                ),
              ),
            ),
          ),
        if (isFavorite)
          Positioned(
            top: 4,
            right: 4,
            child: Container(
              padding: const EdgeInsets.all(2),
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.5),
                shape: BoxShape.circle,
              ),
              child: const Icon(
                Icons.star_rounded,
                color: AppColors.accentOnDark,
                size: 12,
              ),
            ),
          ),
      ],
    );
  }

  Widget _placeholder() {
    return Container(
      color: AppColors.oceanNavy,
      child: const Center(
        child: Icon(Icons.filter_rounded,
            color: AppColors.textOnDarkTert, size: 24),
      ),
    );
  }
}

/// Intensity slider shown below the filter strip
class IntensitySlider extends StatelessWidget {
  final double value; // 0.0 ~ 1.0
  final ValueChanged<double> onChanged;
  final ValueChanged<double>? onChangeStart;
  final ValueChanged<double>? onChangeEnd;

  const IntensitySlider({
    super.key,
    required this.value,
    required this.onChanged,
    this.onChangeStart,
    this.onChangeEnd,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: EditorSlider(
        label: S.get('editor.effect_strength'),
        value: value,
        min: 0,
        max: 1,
        format: EditorSlider.percent,
        onChangeStart: onChangeStart,
        onChanged: onChanged,
        onChangeEnd: onChangeEnd,
      ),
    );
  }
}

img.Image fixedFilterSampleForTest() {
  final image = img.Image(width: 72, height: 72);
  for (int y = 0; y < 72; y++) {
    for (int x = 0; x < 72; x++) {
      // simple non-solid gradient
      final v = (x + y) * 255 ~/ 142;
      image.setPixelRgb(x, y, v, v, v);
    }
  }
  return image;
}

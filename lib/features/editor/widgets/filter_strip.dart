import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:image/image.dart' as img;
import '../../../core/theme/app_colors.dart';
import '../../../core/l10n/strings.dart';
import '../../../core/utils/platform_utils.dart';
import '../../../domain/models/filter_preset.dart';
import 'editor_slider.dart';

class FilterStrip extends StatelessWidget {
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

  const FilterStrip({
    super.key,
    required this.presets,
    required this.selectedId,
    required this.onSelect,
    this.favoriteIds,
    this.thumbnails = const {},
    this.onThumbnailNeeded,
    this.onFavoriteToggle,
  });

  /// 원본, 즐겨찾기, 나머지 순서.
  List<FilterPreset> get _ordered {
    final favorites = favoriteIds ?? const <String>{};
    return [
      ...presets.where((preset) => preset.id == _originalId),
      ...presets.where((preset) =>
          preset.id != _originalId && favorites.contains(preset.id)),
      ...presets.where((preset) =>
          preset.id != _originalId && !favorites.contains(preset.id)),
    ];
  }

  static const _originalId = 'original';

  @override
  Widget build(BuildContext context) {
    final presets = _ordered;
    return SizedBox(
      height: 100,
      child: ListView.builder(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        itemCount: presets.length,
        itemBuilder: (ctx, i) {
          final preset = presets[i];
          final selected = preset.id == (selectedId ?? _originalId);
          onThumbnailNeeded?.call(preset);
          final isFavorite = favoriteIds?.contains(preset.id) ?? false;

          return GestureDetector(
            onTap: () {
              hapticLight();
              onSelect(selected ? null : preset);
            },
            onLongPress: () {
              if (onFavoriteToggle != null) {
                hapticLight();
                onFavoriteToggle!(preset.id);
              }
            },
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 200),
              margin: const EdgeInsets.only(right: 10, top: 4, bottom: 4),
              width: 72,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: selected ? AppColors.oceanFoam : Colors.transparent,
                  width: 2.5,
                ),
              ),
              child: Column(
                children: [
                  Expanded(
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(12),
                      child: _FilterThumbnail(
                        preset: preset,
                        bytes: thumbnails[preset.id],
                        selected: selected,
                        isFavorite: isFavorite,
                      ),
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    preset.id == _originalId
                        ? S.get('tone.original')
                        : preset.name,
                    style: TextStyle(
                      fontFamily: 'NotoSerif',
                      fontSize: 12,
                      fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                      color: selected
                          ? AppColors.oceanFoam
                          : AppColors.textSecondary,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                  ),
                ],
              ),
            ),
          );
        },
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

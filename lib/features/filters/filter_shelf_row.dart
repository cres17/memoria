import 'dart:ui' show lerpDouble;

import 'package:flutter/material.dart';

import '../../core/l10n/strings.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_motion.dart';
import '../../core/utils/platform_utils.dart';
import '../../core/widgets/filter_shelf.dart';
import '../../core/widgets/filter_tile.dart';
import '../../core/widgets/pressable.dart';
import '../../domain/models/filter_preset.dart';

/// 필터 탭의 묶음 한 줄. 누르면 칸이 왼쪽으로 줄어들고 그 오른쪽에 필터가 펼쳐진다.
class FilterShelfRow extends StatelessWidget {
  static const _tile = 112.0;
  static const _tab = 84.0;
  static const _gap = 12.0;
  static const _side = 20.0;

  final FilterShelf shelf;
  final List<FilterPreset> presets;
  final bool open;
  final VoidCallback onTap;
  final Widget Function(FilterPreset preset) tile;

  const FilterShelfRow({
    super.key,
    required this.shelf,
    required this.presets,
    required this.open,
    required this.onTap,
    required this.tile,
  });

  @override
  Widget build(BuildContext context) {
    final scaler = MediaQuery.textScalerOf(context);
    final closed = 44 + (scaler.scale(20) + scaler.scale(15)) * 1.35;
    final opened = FilterTile.heightFor(context, _tile);
    return LayoutBuilder(
      builder: (context, constraints) => TweenAnimationBuilder<double>(
        tween: Tween(end: open ? 1 : 0),
        duration: AppMotion.duration(context, AppMotion.panel),
        curve: AppMotion.easeOut,
        builder: (context, shown, _) => SizedBox(
          height: lerpDouble(closed, opened, shown),
          child: ListView(
            key: PageStorageKey('shelf-${shelf.name}-row'),
            scrollDirection: Axis.horizontal,
            physics: open ? null : const NeverScrollableScrollPhysics(),
            padding: const EdgeInsets.symmetric(horizontal: _side),
            children: [
              SizedBox(
                width:
                    lerpDouble(constraints.maxWidth - _side * 2, _tab, shown),
                child: _buildHandle(shown, scaler.scale(10) > 14),
              ),
              if (shown > 0)
                for (final preset in presets)
                  Opacity(
                    opacity: shown,
                    child: Transform.translate(
                      offset: Offset(-_tile * (1 - shown), 0),
                      child: Padding(
                        padding: const EdgeInsets.only(left: _gap),
                        // 줄이 아직 낮은 동안에도 칸은 제 높이로 두고 아래만 가린다.
                        child: ClipRect(
                          child: SizedBox(
                            width: _tile,
                            child: OverflowBox(
                              alignment: Alignment.topCenter,
                              minHeight: opened,
                              maxHeight: opened,
                              child: tile(preset),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildHandle(double shown, bool largeText) {
    final background = Color.lerp(AppColors.mintSoft, AppColors.ink, shown)!;
    final foreground =
        Color.lerp(AppColors.textPrimary, AppColors.cloudWhite, shown)!;
    final count = S.get('group.count').replaceAll('{n}', '${presets.length}');
    return Semantics(
      expanded: open,
      child: Pressable(
        key: ValueKey('shelf-${shelf.name}'),
        label: '${shelf.label}, $count',
        onTap: () {
          hapticLight();
          onTap();
        },
        child: Container(
          decoration: BoxDecoration(
            color: background,
            borderRadius: BorderRadius.circular(20),
          ),
          clipBehavior: Clip.antiAlias,
          // 줄어드는 동안에도 글자가 두 줄로 꺾이지 않게 저마다 제 크기로 놓는다.
          child: Stack(
            children: [
              if (shown < 1)
                Positioned.fill(
                  child: Opacity(
                    opacity: (1 - shown * 2).clamp(0.0, 1.0),
                    child: _buildClosed(foreground, count, largeText),
                  ),
                ),
              if (shown > 0)
                Positioned.fill(
                  child: Opacity(
                    opacity: (shown * 2 - 1).clamp(0.0, 1.0),
                    child: _buildOpened(foreground),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildClosed(Color foreground, String count, bool largeText) => Row(
        children: [
          const SizedBox(width: 18),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    if (shelf == FilterShelf.favorites) ...[
                      const Icon(Icons.favorite_rounded,
                          color: AppColors.accentPrimary, size: 20),
                      const SizedBox(width: 6),
                    ],
                    Flexible(
                      child: Text(
                        shelf.label,
                        maxLines: 1,
                        softWrap: false,
                        overflow: TextOverflow.fade,
                        style: TextStyle(
                          fontSize: 20,
                          height: 1.35,
                          fontWeight: FontWeight.w800,
                          color: foreground,
                        ),
                      ),
                    ),
                  ],
                ),
                Text(
                  count,
                  maxLines: 1,
                  softWrap: false,
                  style: const TextStyle(
                    fontSize: 15,
                    height: 1.35,
                    color: AppColors.textSecondary,
                  ),
                ),
              ],
            ),
          ),
          // 글자를 크게 쓰면 견본을 줄여 이름에 자리를 내준다.
          if (presets.isNotEmpty)
            _Prints(presets.take(largeText ? 1 : 3).toList()),
          const Padding(
            padding: EdgeInsets.only(left: 6, right: 12),
            child: Icon(Icons.chevron_right_rounded,
                size: 28, color: AppColors.textSecondary),
          ),
        ],
      );

  Widget _buildOpened(Color foreground) => Center(
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Padding(
            padding: const EdgeInsets.all(8),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.chevron_left_rounded, size: 32, color: foreground),
                const SizedBox(height: 4),
                Text(
                  shelf.label,
                  maxLines: 1,
                  style: TextStyle(
                    fontSize: 15,
                    height: 1.35,
                    fontWeight: FontWeight.w800,
                    color: foreground,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
}

/// 묶음에 든 필터의 견본 몇 장을 겹쳐 놓은 그림.
class _Prints extends StatelessWidget {
  static const _size = 58.0;
  static const _step = 34.0;
  static const _angles = [-0.10, 0.05, -0.03];

  final List<FilterPreset> presets;

  const _Prints(this.presets);

  @override
  Widget build(BuildContext context) => SizedBox(
        width: _size + _step * (presets.length - 1) + 8,
        height: _size + 12,
        child: Stack(
          children: [
            for (final (i, preset) in presets.indexed)
              Positioned(
                left: 4 + _step * i,
                top: 6,
                child: Transform.rotate(
                  angle: _angles[i],
                  child: Container(
                    width: _size,
                    height: _size,
                    padding: const EdgeInsets.all(3),
                    decoration: const BoxDecoration(
                      color: AppColors.cloudWhite,
                      borderRadius: BorderRadius.all(Radius.circular(10)),
                      boxShadow: [
                        BoxShadow(
                          color: Color(0x2E000000),
                          blurRadius: 8,
                          offset: Offset(0, 2),
                        ),
                      ],
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(7),
                      child: FilterSample(path: preset.thumbnailPath),
                    ),
                  ),
                ),
              ),
          ],
        ),
      );
}

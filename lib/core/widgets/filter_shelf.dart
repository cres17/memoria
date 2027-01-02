import 'package:flutter/material.dart';

import '../../domain/models/filter_preset.dart';
import '../l10n/strings.dart';
import '../theme/app_motion.dart';

/// 필터를 나눠 담는 묶음. 필터가 많아 처음에는 묶음만 보여 준다.
enum FilterShelf {
  favorites,
  custom,
  basic,
  fujifilm,
  leica;

  String get label => S.get('group.$name');

  /// [preset]이 본래 속한 묶음. 즐겨찾기는 따로 모아 보여 줄 뿐이라 여기에 나오지 않는다.
  static FilterShelf of(FilterPreset preset) => preset.isCustom
      ? custom
      : switch (preset.brand) {
          FilterBrand.fujifilm => fujifilm,
          FilterBrand.leica => leica,
          null => basic,
        };

  List<FilterPreset> pick(
    Iterable<FilterPreset> presets,
    Set<String> favoriteIds,
  ) =>
      [
        for (final preset in presets)
          if (preset.id != BuiltinPresets.originalId &&
              (this == favorites
                  ? favoriteIds.contains(preset.id)
                  : of(preset) == this))
            preset,
      ];
}

/// 왼쪽의 손잡이에서 오른쪽으로 미끄러져 나오는 서랍. 닫혀 있으면 안을 만들지 않는다.
class SideDrawer extends StatelessWidget {
  final bool open;
  final WidgetBuilder builder;

  const SideDrawer({super.key, required this.open, required this.builder});

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
        tween: Tween(end: open ? 1 : 0),
        duration: AppMotion.duration(context, AppMotion.panel),
        curve: AppMotion.easeOut,
        builder: (context, shown, _) => shown == 0
            ? const SizedBox.shrink()
            : ClipRect(
                child: Align(
                  alignment: Alignment.centerRight,
                  widthFactor: shown,
                  child: builder(context),
                ),
              ),
      );
}

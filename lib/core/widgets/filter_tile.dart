import 'dart:io';

import 'package:flutter/material.dart';

import '../l10n/strings.dart';
import '../theme/app_colors.dart';
import '../utils/platform_utils.dart';
import 'pressable.dart';

/// 정사각형 견본과 이름으로 된 필터 한 칸. 홈과 필터 목록이 같은 모양을 쓴다.
class FilterTile extends StatelessWidget {
  final String name;
  final Widget sample;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;

  /// 견본 오른쪽 위에 놓는 단추.
  final Widget? action;

  /// 견본 오른쪽 아래의 즐겨찾기. 주지 않으면 단추를 두지 않는다.
  final bool? favorite;
  final VoidCallback? onFavorite;

  const FilterTile({
    super.key,
    required this.name,
    required this.sample,
    required this.onTap,
    this.onLongPress,
    this.action,
    this.favorite,
    this.onFavorite,
  });

  /// 견본 [width] 아래에 이름 한 줄까지 넣은 높이. 시스템 글자 크기를 따른다.
  static double heightFor(BuildContext context, double width) =>
      width +
      6 +
      // 글자 줄은 소수점 높이를 올려 잡으므로 한 점 여유를 둔다.
      (MediaQuery.textScalerOf(context).scale(15) * 1.35).ceilToDouble() +
      1;

  @override
  Widget build(BuildContext context) {
    final extra = action;
    return Stack(
      children: [
        Pressable(
          label: name,
          onTap: onTap,
          onLongPress: onLongPress,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              AspectRatio(
                aspectRatio: 1,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(16),
                  child: sample,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 15,
                  height: 1.35,
                  fontWeight: FontWeight.w600,
                  color: AppColors.textPrimary,
                ),
              ),
            ],
          ),
        ),
        if (extra != null) Positioned(top: 0, right: 0, child: extra),
        if (favorite case final on?)
          Positioned.fill(
            bottom: null,
            child: AspectRatio(
              aspectRatio: 1,
              child: Align(
                alignment: Alignment.bottomRight,
                child: FavoriteButton(on: on, onTap: onFavorite, onPhoto: true),
              ),
            ),
          ),
      ],
    );
  }
}

/// 하트. 사진 위에서는 어떤 사진에서도 보이도록 어두운 바탕을 깐다.
class FavoriteButton extends StatelessWidget {
  final bool on;
  final VoidCallback? onTap;
  final bool onPhoto;

  const FavoriteButton({
    super.key,
    required this.on,
    required this.onTap,
    this.onPhoto = false,
  });

  @override
  Widget build(BuildContext context) {
    final icon = Icon(
      on ? Icons.favorite_rounded : Icons.favorite_border_rounded,
      size: onPhoto ? 18 : 26,
      color: on ? AppColors.accentOnDark : AppColors.cloudWhite,
    );
    return IconButton(
      tooltip: S.get(on ? 'favorite.remove' : 'favorite.add'),
      isSelected: on,
      constraints: const BoxConstraints.tightFor(width: 48, height: 48),
      padding: EdgeInsets.zero,
      icon: onPhoto
          ? Container(
              width: 32,
              height: 32,
              decoration: const BoxDecoration(
                color: Color(0x991F1C1A),
                shape: BoxShape.circle,
              ),
              child: icon,
            )
          : icon,
      onPressed: onTap == null
          ? null
          : () {
              hapticLight();
              onTap!();
            },
    );
  }
}

/// 필터를 입혀 둔 견본 사진. 파일이 없어도 칸이 비지 않는다.
class FilterSample extends StatelessWidget {
  final String path;

  const FilterSample({super.key, required this.path});

  @override
  Widget build(BuildContext context) {
    if (path.startsWith('assets/')) {
      return Image.asset(
        path,
        fit: BoxFit.cover,
        errorBuilder: (_, __, ___) => const _EmptySample(),
      );
    }
    if (path.isEmpty) return const _EmptySample();
    return Image.file(
      File(path),
      fit: BoxFit.cover,
      errorBuilder: (_, __, ___) => const _EmptySample(),
    );
  }
}

class _EmptySample extends StatelessWidget {
  const _EmptySample();

  @override
  Widget build(BuildContext context) => const ColoredBox(
        color: AppColors.mintSoft,
        child: Center(
          child: Icon(Icons.animation_rounded, color: AppColors.oceanMist),
        ),
      );
}

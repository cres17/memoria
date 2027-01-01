import 'dart:io';

import 'package:flutter/material.dart';

import '../../domain/models/filter_preset.dart';
import '../theme/app_colors.dart';
import 'pressable.dart';

/// 정사각형 견본과 이름으로 된 필터 한 칸. 홈과 필터 목록이 같은 모양을 쓴다.
class FilterTile extends StatelessWidget {
  final FilterPreset preset;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;

  /// 견본 오른쪽 위에 놓는 단추.
  final Widget? action;

  const FilterTile({
    super.key,
    required this.preset,
    required this.onTap,
    this.onLongPress,
    this.action,
  });

  /// 견본 [width] 아래에 이름 한 줄까지 넣은 높이. 시스템 글자 크기를 따른다.
  static double heightFor(BuildContext context, double width) =>
      width +
      6 +
      // 글자 줄은 소수점 높이를 올려 잡으므로 한 점 여유를 둔다.
      (MediaQuery.textScalerOf(context).scale(13) * 1.35).ceilToDouble() +
      1;

  @override
  Widget build(BuildContext context) {
    final extra = action;
    return Stack(
      children: [
        Pressable(
          label: preset.name,
          onTap: onTap,
          onLongPress: onLongPress,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              AspectRatio(
                aspectRatio: 1,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(16),
                  child: FilterSample(path: preset.thumbnailPath),
                ),
              ),
              const SizedBox(height: 6),
              Text(
                preset.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 13,
                  height: 1.35,
                  fontWeight: FontWeight.w600,
                  color: AppColors.textPrimary,
                ),
              ),
            ],
          ),
        ),
        if (extra != null) Positioned(top: 0, right: 0, child: extra),
      ],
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
          child: Icon(Icons.photo_filter_outlined, color: AppColors.oceanMist),
        ),
      );
}

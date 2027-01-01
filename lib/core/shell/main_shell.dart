import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../features/editor/utils/open_photo.dart';
import '../l10n/strings.dart';
import '../theme/app_colors.dart';
import '../utils/platform_utils.dart';
import '../widgets/pressable.dart';

class MainShell extends StatelessWidget {
  final Widget child;
  const MainShell({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    final location = GoRouterState.of(context).matchedLocation;
    return Scaffold(
      body: child,
      bottomNavigationBar: MainBottomBar(
        inFilters: location.startsWith('/filters'),
        onHome: () => context.go('/'),
        onFilters: () => context.go('/filters'),
        onEdit: () => pickPhotoAndEdit(context),
      ),
    );
  }
}

/// 화면을 옮기는 단추 둘과, 그 사이에서 사진을 바로 고르는 단추 하나.
///
/// 편집은 화면이 아니라 동작이라 가운데에 따로 두고, 누르면 빈 편집 화면을 거치지
/// 않고 사진 고르기가 열린다.
class MainBottomBar extends StatelessWidget {
  final bool inFilters;
  final VoidCallback onHome;
  final VoidCallback onFilters;
  final VoidCallback onEdit;

  const MainBottomBar({
    super.key,
    required this.inFilters,
    required this.onHome,
    required this.onFilters,
    required this.onEdit,
  });

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: const BoxDecoration(
        color: AppColors.cloudWhite,
        border: Border(top: BorderSide(color: AppColors.oceanNavy)),
      ),
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          12,
          6,
          12,
          math.max(safeBottom(context), 6),
        ),
        child: Row(
          children: [
            Expanded(
              child: _NavItem(
                icon: Icons.home_outlined,
                selectedIcon: Icons.home_rounded,
                label: S.get('nav.home'),
                selected: !inFilters,
                onTap: onHome,
              ),
            ),
            Pressable(
              key: const ValueKey('nav-pick-photo'),
              label: S.get('nav.pick_photo'),
              onTap: onEdit,
              child: Container(
                width: 56,
                height: 56,
                decoration: const BoxDecoration(
                  color: AppColors.ink,
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.add_photo_alternate_rounded,
                  color: AppColors.cloudWhite,
                  size: 28,
                ),
              ),
            ),
            Expanded(
              child: _NavItem(
                icon: Icons.animation_rounded,
                selectedIcon: Icons.animation_rounded,
                label: S.get('nav.filters'),
                selected: inFilters,
                onTap: onFilters,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _NavItem extends StatelessWidget {
  final IconData icon;
  final IconData selectedIcon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _NavItem({
    required this.icon,
    required this.selectedIcon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final color = selected ? AppColors.oceanFoam : AppColors.textSecondary;
    return Pressable(
      label: label,
      selected: selected,
      onTap: onTap,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const SizedBox(height: 2),
          Icon(selected ? selectedIcon : icon, color: color, size: 28),
          const SizedBox(height: 2),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 13,
              height: 1.3,
              fontWeight: selected ? FontWeight.w800 : FontWeight.w500,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}

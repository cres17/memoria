import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../features/editor/utils/open_photo.dart';
import '../l10n/strings.dart';
import '../theme/app_colors.dart';
import '../theme/app_motion.dart';
import '../utils/platform_utils.dart';
import '../widgets/pressable.dart';

class MainShell extends StatelessWidget {
  final Widget child;
  const MainShell({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    final location = GoRouterState.of(context).matchedLocation;
    return Scaffold(
      extendBody: true,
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
    final bottomPad = safeBottom(context);
    return Container(
      margin: EdgeInsets.fromLTRB(20, 0, 20, bottomPad > 0 ? bottomPad : 18),
      padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 12),
      decoration: const BoxDecoration(
        color: AppColors.cloudWhite,
        borderRadius: BorderRadius.all(Radius.circular(32)),
        boxShadow: [
          BoxShadow(
            color: Color(0x14032111),
            blurRadius: 24,
            offset: Offset(0, 8),
          ),
        ],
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
                color: AppColors.oceanFoam,
                shape: BoxShape.circle,
              ),
              child: const Icon(
                Icons.add_photo_alternate_rounded,
                color: AppColors.cloudWhite,
                size: 26,
              ),
            ),
          ),
          Expanded(
            child: _NavItem(
              icon: Icons.photo_filter_outlined,
              selectedIcon: Icons.photo_filter_rounded,
              label: S.get('nav.filters'),
              selected: inFilters,
              onTap: onFilters,
            ),
          ),
        ],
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
          AnimatedContainer(
            duration: AppMotion.duration(context, AppMotion.panel),
            curve: AppMotion.easeOut,
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 4),
            decoration: BoxDecoration(
              color: selected ? AppColors.oceanBlue : Colors.transparent,
              borderRadius: BorderRadius.circular(20),
            ),
            child: Icon(selected ? selectedIcon : icon, color: color, size: 24),
          ),
          const SizedBox(height: 4),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 12,
              height: 1.3,
              fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}

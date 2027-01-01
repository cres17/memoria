import 'package:flutter/material.dart';
import 'package:memoria/core/l10n/strings.dart';
import 'package:memoria/core/theme/app_colors.dart';
import 'package:memoria/core/utils/platform_utils.dart';
import 'package:memoria/core/widgets/pressable.dart';

enum AfterSaveAction { share, applyToMore, another }

/// 저장을 마친 뒤 이어서 할 일을 그림 단추로 보여 준다. 바깥을 누르거나
/// '계속 편집'을 누르면 편집 화면이 그대로 남는다.
class AfterSaveSheet extends StatelessWidget {
  final bool canApplyToMore;

  const AfterSaveSheet({super.key, required this.canApplyToMore});

  @override
  Widget build(BuildContext context) {
    void choose(AfterSaveAction action) {
      hapticLight();
      Navigator.of(context).pop(action);
    }

    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 24, 20, 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const Icon(
                  Icons.check_circle_rounded,
                  color: AppColors.accentMark,
                  size: 24,
                ),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    S.get('editor.saved_title'),
                    style: const TextStyle(
                      fontFamily: 'NotoSerif',
                      fontSize: 18,
                      height: 1.3,
                      fontWeight: FontWeight.w700,
                      color: AppColors.textPrimary,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 20),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _action(
                  icon: shareIcon(),
                  label: S.get('editor.saved_share'),
                  onTap: () => choose(AfterSaveAction.share),
                ),
                if (canApplyToMore)
                  _action(
                    icon: Icons.photo_library_outlined,
                    label: S.get('editor.saved_batch'),
                    onTap: () => choose(AfterSaveAction.applyToMore),
                  ),
                _action(
                  icon: Icons.add_photo_alternate_outlined,
                  label: S.get('editor.saved_another'),
                  onTap: () => choose(AfterSaveAction.another),
                ),
              ],
            ),
            const SizedBox(height: 12),
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              style: TextButton.styleFrom(
                foregroundColor: AppColors.textSecondary,
                minimumSize: const Size(120, 48),
              ),
              child: Text(S.get('editor.saved_keep')),
            ),
          ],
        ),
      ),
    );
  }

  Widget _action({
    required IconData icon,
    required String label,
    required VoidCallback onTap,
  }) {
    return Expanded(
      child: Pressable(
        label: label,
        onTap: onTap,
        child: Column(
          children: [
            Container(
              width: 60,
              height: 60,
              decoration: const BoxDecoration(
                color: AppColors.mintSoft,
                shape: BoxShape.circle,
              ),
              child: Icon(icon, size: 26, color: AppColors.oceanFoam),
            ),
            const SizedBox(height: 8),
            Text(
              label,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontFamily: 'NotoSerif',
                fontSize: 13,
                height: 1.35,
                fontWeight: FontWeight.w600,
                color: AppColors.textPrimary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

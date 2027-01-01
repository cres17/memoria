import 'package:flutter/material.dart';

import '../l10n/keep_words.dart';
import '../l10n/strings.dart';
import '../theme/app_colors.dart';

/// 사진 접근을 허용하지 않았을 때 최근 사진 자리에 놓는 한 줄.
///
/// 사진 고르기는 허용하지 않아도 되므로 다그치지 않는다. 무엇이 좋아지는지만 적고,
/// 누른 사람에게만 묻는다.
class PhotoAccessRow extends StatelessWidget {
  final VoidCallback onAllow;

  /// 주면 줄을 치우는 단추를 함께 둔다.
  final VoidCallback? onDismiss;

  const PhotoAccessRow({super.key, required this.onAllow, this.onDismiss});

  @override
  Widget build(BuildContext context) {
    final dismiss = onDismiss;
    return Container(
      key: const ValueKey('photo-access-row'),
      padding: EdgeInsets.fromLTRB(14, 6, dismiss == null ? 10 : 2, 6),
      decoration: BoxDecoration(
        color: AppColors.mintSoft,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        children: [
          const Icon(Icons.photo_library_outlined,
              size: 26, color: AppColors.textPrimary),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              keepWords(S.get('photo.access_hint')),
              style: const TextStyle(
                fontSize: 15,
                height: 1.3,
                color: AppColors.textPrimary,
              ),
            ),
          ),
          TextButton(
            key: const ValueKey('photo-access-allow'),
            onPressed: onAllow,
            child: Text(S.get('photo.access_allow')),
          ),
          if (dismiss != null)
            IconButton(
              tooltip: S.get('photo.access_dismiss'),
              icon: const Icon(Icons.close_rounded, size: 22),
              color: AppColors.textSecondary,
              onPressed: dismiss,
            ),
        ],
      ),
    );
  }
}

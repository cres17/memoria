import 'package:flutter/material.dart';

import '../l10n/keep_words.dart';
import '../theme/app_colors.dart';
import '../theme/app_theme.dart';

/// 앱의 모든 확인 창이 함께 쓰는 틀: 흰 바탕, 회색 단추와 먹색 단추.
///
/// 되돌릴 수 없이 지울 때만 [destructive]로 단추를 붉게 바꾼다.
class AppDialog extends StatelessWidget {
  final String title;
  final String? body;

  /// 이름 입력처럼 설명 대신 넣을 내용.
  final Widget? content;
  final String cancelLabel;
  final String confirmLabel;
  final VoidCallback onCancel;
  final VoidCallback onConfirm;
  final bool destructive;
  final Key? cancelKey;
  final Key? confirmKey;

  const AppDialog({
    super.key,
    required this.title,
    this.body,
    this.content,
    required this.cancelLabel,
    required this.confirmLabel,
    required this.onCancel,
    required this.onConfirm,
    this.destructive = false,
    this.cancelKey,
    this.confirmKey,
  });

  @override
  Widget build(BuildContext context) {
    final text = body;
    // 어두운 편집 화면에서 열어도 창은 희다. 입력 칸도 밝은 바탕에 맞춘다.
    return Theme(
      data: AppTheme.light,
      child: _dialog(text),
    );
  }

  Widget _dialog(String? text) {
    return Dialog(
      backgroundColor: AppColors.cloudWhite,
      surfaceTintColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 28, vertical: 24),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 380),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 24, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                title,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 20,
                  height: 1.35,
                  fontWeight: FontWeight.w800,
                  color: AppColors.textPrimary,
                ),
              ),
              if (text != null) ...[
                const SizedBox(height: 8),
                Text(
                  keepWords(text),
                  semanticsLabel: text,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 16,
                    height: 1.5,
                    color: AppColors.textSecondary,
                  ),
                ),
              ],
              if (content != null) ...[
                const SizedBox(height: 16),
                content!,
              ],
              const SizedBox(height: 20),
              IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(
                      child: _button(
                        key: cancelKey,
                        label: cancelLabel,
                        background: AppColors.mintSoft,
                        foreground: AppColors.ink,
                        onPressed: onCancel,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _button(
                        key: confirmKey,
                        label: confirmLabel,
                        background:
                            destructive ? AppColors.accentError : AppColors.ink,
                        foreground: AppColors.cloudWhite,
                        onPressed: onConfirm,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _button({
    required Key? key,
    required String label,
    required Color background,
    required Color foreground,
    required VoidCallback onPressed,
  }) {
    return FilledButton(
      key: key,
      onPressed: onPressed,
      style: FilledButton.styleFrom(
        backgroundColor: background,
        foregroundColor: foreground,
        minimumSize: const Size(0, 54),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        textStyle: const TextStyle(
          fontFamily: AppTheme.family,
          fontSize: 17,
          height: 1.3,
          fontWeight: FontWeight.w600,
        ),
      ),
      child: Text(label, textAlign: TextAlign.center),
    );
  }
}

/// 두 가지 중 하나를 묻고, 확인을 골랐을 때만 true를 돌려준다.
Future<bool> showAppConfirm(
  BuildContext context, {
  required String title,
  required String body,
  required String cancelLabel,
  required String confirmLabel,
  bool destructive = false,
  Key? cancelKey,
  Key? confirmKey,
}) async {
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => AppDialog(
      title: title,
      body: body,
      cancelLabel: cancelLabel,
      confirmLabel: confirmLabel,
      destructive: destructive,
      cancelKey: cancelKey,
      confirmKey: confirmKey,
      onCancel: () => Navigator.of(dialogContext).pop(false),
      onConfirm: () => Navigator.of(dialogContext).pop(true),
    ),
  );
  return confirmed ?? false;
}

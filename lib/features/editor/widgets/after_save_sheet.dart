import 'package:flutter/material.dart';
import 'package:memoria/core/l10n/keep_words.dart';
import 'package:memoria/core/l10n/strings.dart';
import 'package:memoria/core/theme/app_colors.dart';
import 'package:memoria/core/utils/platform_utils.dart';
import 'package:memoria/core/widgets/name_dialog.dart';
import 'package:memoria/core/widgets/pressable.dart';

enum AfterSaveAction { share, applyToMore, next, another }

/// 저장을 마친 뒤 방금 쓴 보정을 프리셋으로 남길지 묻고, 이어서 할 일을 그림 단추로
/// 보여 준다. 바깥을 누르거나 '계속 편집'을 누르면 편집 화면이 그대로 남는다.
class AfterSaveSheet extends StatefulWidget {
  final bool canApplyToMore;

  /// 함께 고른 사진 가운데 아직 저장하지 않은 것이 있는지.
  final bool hasNext;

  /// 정한 이름으로 프리셋을 저장한다. 남길 보정이 없으면 null이고 묻지 않는다.
  final Future<void> Function(String name)? onSavePreset;

  const AfterSaveSheet({
    super.key,
    required this.canApplyToMore,
    this.hasNext = false,
    this.onSavePreset,
  });

  @override
  State<AfterSaveSheet> createState() => _AfterSaveSheetState();
}

class _AfterSaveSheetState extends State<AfterSaveSheet> {
  String? _presetName;

  Future<void> _savePreset() async {
    hapticLight();
    final name =
        await showNameDialog(context, title: S.get('preset.save_title'));
    if (name == null) return;
    await widget.onSavePreset!(name);
    if (mounted) setState(() => _presetName = name);
  }

  void _choose(AfterSaveAction action) {
    hapticLight();
    Navigator.of(context).pop(action);
  }

  @override
  Widget build(BuildContext context) {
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
                  color: EditorColors.accent,
                  size: 24,
                ),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    S.get('editor.saved_title'),
                    style: const TextStyle(
                      fontSize: 20,
                      height: 1.3,
                      fontWeight: FontWeight.w800,
                      color: EditorColors.text,
                    ),
                  ),
                ),
              ],
            ),
            if (widget.onSavePreset != null) ...[
              const SizedBox(height: 20),
              _presetCard(),
            ],
            const SizedBox(height: 20),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _action(
                  icon: shareIcon(),
                  label: S.get('editor.saved_share'),
                  onTap: () => _choose(AfterSaveAction.share),
                ),
                if (widget.canApplyToMore)
                  _action(
                    icon: Icons.photo_library_outlined,
                    label: S.get('editor.saved_batch'),
                    onTap: () => _choose(AfterSaveAction.applyToMore),
                  ),
                if (widget.hasNext)
                  _action(
                    icon: Icons.skip_next_rounded,
                    label: S.get('editor.saved_next'),
                    onTap: () => _choose(AfterSaveAction.next),
                  )
                else
                  _action(
                    icon: Icons.add_photo_alternate_outlined,
                    label: S.get('editor.saved_another'),
                    onTap: () => _choose(AfterSaveAction.another),
                  ),
              ],
            ),
            const SizedBox(height: 20),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: () => Navigator.of(context).pop(),
                style: FilledButton.styleFrom(
                  backgroundColor: EditorColors.control,
                  foregroundColor: EditorColors.text,
                ),
                child: Text(S.get('editor.saved_keep')),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _presetCard() {
    final name = _presetName;
    return Container(
      key: const ValueKey('after-save-preset'),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: EditorColors.control,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            name == null
                ? S.get('preset.ask')
                : S.get('preset.saved').replaceAll('{name}', name),
            style: const TextStyle(
              fontSize: 17,
              height: 1.35,
              fontWeight: FontWeight.w800,
              color: EditorColors.text,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            keepWords(S.get(name == null ? 'preset.scope' : 'preset.where')),
            style: const TextStyle(
              fontSize: 15,
              height: 1.4,
              color: EditorColors.textDim,
            ),
          ),
          if (name == null) ...[
            const SizedBox(height: 12),
            FilledButton.icon(
              onPressed: _savePreset,
              icon: const Icon(Icons.bookmark_add_outlined),
              label: Text(S.get('preset.save')),
            ),
          ],
        ],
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
              width: 64,
              height: 64,
              decoration: const BoxDecoration(
                color: EditorColors.control,
                shape: BoxShape.circle,
              ),
              child: Icon(icon, size: 28, color: EditorColors.accent),
            ),
            const SizedBox(height: 8),
            Text(
              label,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 15,
                height: 1.35,
                fontWeight: FontWeight.w600,
                color: EditorColors.text,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

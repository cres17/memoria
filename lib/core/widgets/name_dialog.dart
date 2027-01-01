import 'package:flutter/material.dart';

import '../l10n/strings.dart';
import 'app_dialog.dart';

/// 필터와 프리셋 이름의 길이. 목록 칸에서 알아볼 수 있는 만큼이다.
const int kLookNameLength = 20;

/// 이름을 물어 앞뒤 빈칸을 뺀 값을 돌려준다. 그만두거나 비워 두면 null이다.
Future<String?> showNameDialog(
  BuildContext context, {
  required String title,
  String name = '',
}) async {
  final entered = await showDialog<String>(
    context: context,
    builder: (_) => _NameDialog(title: title, name: name),
  );
  return entered == null || entered.isEmpty ? null : entered;
}

class _NameDialog extends StatefulWidget {
  final String title;
  final String name;

  const _NameDialog({required this.title, required this.name});

  @override
  State<_NameDialog> createState() => _NameDialogState();
}

class _NameDialogState extends State<_NameDialog> {
  late final _name = TextEditingController(text: widget.name)
    ..selection =
        TextSelection(baseOffset: 0, extentOffset: widget.name.length);

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _save() => Navigator.of(context).pop(_name.text.trim());

  @override
  Widget build(BuildContext context) {
    return AppDialog(
      title: widget.title,
      content: TextField(
        key: const ValueKey('look-name'),
        controller: _name,
        autofocus: true,
        maxLength: kLookNameLength,
        textInputAction: TextInputAction.done,
        onSubmitted: (_) => _save(),
        decoration: InputDecoration(
          labelText: S.get('common.name'),
          counterText: '',
        ),
      ),
      cancelLabel: S.get('common.cancel'),
      confirmLabel: S.get('common.save'),
      onCancel: () => Navigator.of(context).pop(),
      onConfirm: _save,
    );
  }
}

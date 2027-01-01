import 'dart:io';

import 'package:flutter/material.dart';
import 'package:memoria/core/l10n/strings.dart';
import 'package:memoria/core/theme/app_colors.dart';
import 'package:memoria/core/utils/platform_utils.dart';
import 'package:memoria/core/widgets/pressable.dart';

/// 이어서 편집하려고 함께 고른 사진들과, 저마다 어디까지 했는지.
///
/// 사진마다의 편집 내용은 초안으로 저장돼 있어 오가도 그대로 남는다.
class EditorSession extends ChangeNotifier {
  /// 한 번에 고를 수 있는 장수. 남겨 두는 초안 수와 같다.
  static const maxPhotos = 20;

  final List<String> paths;
  final String? presetId;
  final String? lookId;

  int _index = 0;
  final Set<int> _unsaved = {};
  final Set<int> _saved = {};

  EditorSession(this.paths, {this.presetId, this.lookId});

  int get index => _index;
  String get path => paths[_index];
  bool isSaved(int index) => _saved.contains(index);
  bool isUnsaved(int index) => _unsaved.contains(index);

  /// 지금 사진 말고 아직 저장하지 않은 편집이 있는 사진 수.
  int get otherUnsaved => _unsaved.where((i) => i != _index).length;

  /// 아직 손대지 않은 다른 사진들.
  List<String> get untouched => [
        for (var i = 0; i < paths.length; i++)
          if (i != _index && !isSaved(i) && !isUnsaved(i)) paths[i],
      ];

  /// 다음에 편집할 사진. 저장하지 않은 것을 뒤에서부터 돌아가며 찾는다.
  int? get next {
    for (var step = 1; step < paths.length; step++) {
      final i = (_index + step) % paths.length;
      if (!isSaved(i) || isUnsaved(i)) return i;
    }
    return null;
  }

  void markSaved() {
    _saved.add(_index);
    _unsaved.remove(_index);
    notifyListeners();
  }

  /// [unsaved]는 지금 사진에 저장하지 않은 편집이 남았는지다.
  void open(int index, {required bool unsaved}) {
    if (unsaved) {
      _unsaved.add(_index);
    } else {
      _unsaved.remove(_index);
    }
    _index = index;
    notifyListeners();
  }
}

/// 편집 화면 위쪽의 사진 띠. 누르면 그 사진으로 옮겨 간다.
class EditorSessionStrip extends StatefulWidget {
  final EditorSession session;

  /// 지금 사진에 저장하지 않은 편집이 있는지.
  final bool unsaved;
  final ValueChanged<int> onOpen;

  const EditorSessionStrip({
    super.key,
    required this.session,
    required this.unsaved,
    required this.onOpen,
  });

  @override
  State<EditorSessionStrip> createState() => _EditorSessionStripState();
}

class _EditorSessionStripState extends State<EditorSessionStrip> {
  static const _tile = 52.0, _gap = 8.0;

  late final _scroll = ScrollController(
    // 지금 사진이 늘 보이게 앞의 두 장을 함께 두고 연다.
    initialScrollOffset:
        ((widget.session.index - 2) * (_tile + _gap)).clamp(0, 1e6).toDouble(),
  );

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final session = widget.session;
    return SizedBox(
      height: _tile + 12,
      child: ListView.separated(
        key: const ValueKey('editor-session'),
        controller: _scroll,
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
        itemCount: session.paths.length,
        separatorBuilder: (_, __) => const SizedBox(width: _gap),
        itemBuilder: (_, index) => _photo(session, index),
      ),
    );
  }

  Widget _photo(EditorSession session, int index) {
    final current = index == session.index;
    final unsaved = current ? widget.unsaved : session.isUnsaved(index);
    final saved = session.isSaved(index) && !unsaved;
    final state = saved
        ? 'editor.session_saved'
        : unsaved
            ? 'editor.session_unsaved'
            : 'editor.session_untouched';
    return Pressable(
      key: ValueKey('editor-session-$index'),
      label: '${S.get('editor.session_photo')} ${index + 1}, ${S.get(state)}',
      selected: current,
      onTap: () {
        if (current) return;
        hapticLight();
        widget.onOpen(index);
      },
      child: SizedBox.square(
        dimension: _tile,
        child: Stack(
          fit: StackFit.expand,
          children: [
            DecoratedBox(
              position: DecorationPosition.foreground,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(12),
                border: current
                    ? Border.all(color: EditorColors.accent, width: 3)
                    : null,
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: Image.file(
                  File(session.paths[index]),
                  fit: BoxFit.cover,
                  cacheWidth: 180,
                  errorBuilder: (_, __, ___) =>
                      const ColoredBox(color: EditorColors.control),
                ),
              ),
            ),
            if (saved || unsaved)
              Positioned(
                right: 4,
                bottom: 4,
                child: Container(
                  width: 20,
                  height: 20,
                  decoration: BoxDecoration(
                    color: saved ? EditorColors.accent : EditorColors.panel,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    saved ? Icons.check_rounded : Icons.edit_rounded,
                    size: saved ? 16 : 13,
                    color: saved ? EditorColors.onAccent : EditorColors.text,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

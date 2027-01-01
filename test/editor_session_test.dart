import 'package:flutter_test/flutter_test.dart';
import 'package:memoria/features/editor/editor_session.dart';

void main() {
  test('다음 사진은 저장하지 않은 것을 차례로 돌아가며 고른다', () {
    final session = EditorSession(['a', 'b', 'c']);
    expect(session.untouched, ['b', 'c']);
    session.markSaved();
    expect(session.next, 1);

    session.open(2, unsaved: false);
    session.markSaved();
    expect(session.next, 1, reason: '끝까지 가면 앞으로 돌아간다');
    session.open(1, unsaved: false);
    session.markSaved();
    expect(session.next, isNull);
  });

  test('다른 사진에 남은 편집을 세고, 손댄 사진에는 한꺼번에 입히지 않는다', () {
    final session = EditorSession(['a', 'b', 'c']);
    session.open(1, unsaved: true);
    expect(session.otherUnsaved, 1);
    expect(session.untouched, ['c']);
    session.open(0, unsaved: false);
    expect(session.otherUnsaved, 0, reason: '지금 사진은 편집 화면이 따로 센다');
    session.markSaved();
    session.open(1, unsaved: false);
    expect(session.otherUnsaved, 0);
  });
}

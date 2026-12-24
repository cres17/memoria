import 'package:flutter_test/flutter_test.dart';
import 'package:memoria/features/editor/editor_draft_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('round-trips a matching draft without exposing its storage key',
      () async {
    final store = EditorDraftStore();
    const imagePath = '/private/photo.jpg';
    final draft = {
      'imagePath': imagePath,
      'initialPresetId': 'fuji-classic',
      'intensity': 0.75,
    };

    await store.save(imagePath: imagePath, draft: draft);
    final restored = await store.read(
      imagePath: imagePath,
      initialPresetId: 'fuji-classic',
    );

    expect(restored, draft);
  });

  test('ignores a draft from another route context', () async {
    final store = EditorDraftStore();
    await store.save(
      imagePath: '/private/photo.jpg',
      draft: {
        'imagePath': '/private/photo.jpg',
        'initialPresetId': 'first',
      },
    );

    final restored = await store.read(
      imagePath: '/private/photo.jpg',
      initialPresetId: 'second',
    );

    expect(restored, isNull);
  });

  test('keeps only the most recent drafts', () async {
    final store = EditorDraftStore();
    Future<void> save(int index) => store.save(
          imagePath: '/tmp/$index.jpg',
          draft: {'imagePath': '/tmp/$index.jpg', 'initialPresetId': null},
        );
    Future<bool> has(int index) async =>
        await store.read(
          imagePath: '/tmp/$index.jpg',
          initialPresetId: null,
        ) !=
        null;

    for (var i = 0; i < EditorDraftStore.maxDrafts; i++) {
      await save(i);
    }
    // Editing the oldest photo again makes it the most recent one.
    await save(0);
    await save(100);
    await save(101);

    expect(await has(0), isTrue);
    expect(await has(1), isFalse);
    expect(await has(2), isFalse);
    expect(await has(3), isTrue);
    expect(await has(101), isTrue);
    final prefs = await SharedPreferences.getInstance();
    expect(
      prefs.getKeys().where((key) => key.startsWith('editor.draft.')),
      hasLength(EditorDraftStore.maxDrafts),
    );
  });

  test('drafts saved before the order was recorded are pruned first', () async {
    SharedPreferences.setMockInitialValues({
      for (var i = 0; i < 60; i++) 'editor.draft.legacy$i': '{}',
      'unrelated': 'kept',
    });
    final store = EditorDraftStore();
    await store.save(
      imagePath: '/tmp/new.jpg',
      draft: {'imagePath': '/tmp/new.jpg', 'initialPresetId': null},
    );

    expect(
      await store.read(imagePath: '/tmp/new.jpg', initialPresetId: null),
      isNotNull,
    );
    final prefs = await SharedPreferences.getInstance();
    expect(
      prefs.getKeys().where((key) => key.startsWith('editor.draft.')),
      hasLength(EditorDraftStore.maxDrafts),
    );
    expect(prefs.getString('unrelated'), 'kept');
  });
}

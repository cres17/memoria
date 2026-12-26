import 'dart:io';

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

  test('offers the latest edit that was left without saving', () async {
    final store = EditorDraftStore();
    final folder = await Directory.systemTemp.createTemp('memoria-drafts-');
    addTearDown(() => folder.delete(recursive: true));
    Future<String> leave(
      String name, {
      required int cursor,
      int? savedCursor,
      bool keepFile = true,
    }) async {
      final file = File('${folder.path}/$name.jpg');
      if (keepFile) await file.writeAsString('photo');
      await store.save(
        imagePath: file.path,
        draft: {
          'imagePath': file.path,
          'initialPresetId': null,
          'editSession': {'ops': <Object>[], 'undoCursor': cursor},
          if (savedCursor != null) 'savedCursor': savedCursor,
        },
      );
      return file.path;
    }

    expect(await store.latestUnfinished(), isNull);
    final first = await leave('first', cursor: 2);
    final second = await leave('second', cursor: 3, savedCursor: 2);
    await leave('saved', cursor: 1, savedCursor: 1);
    await leave('untouched', cursor: 0);
    await leave('gone', cursor: 4, keepFile: false);

    expect((await store.latestUnfinished())!.imagePath, second);
    await store.remove(second);
    expect((await store.latestUnfinished())!.imagePath, first);
  });
}

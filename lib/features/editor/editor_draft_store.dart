import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Small persistence boundary for an editor draft.
///
/// It owns the storage key and compatibility checks, while `EditorPage` owns
/// the mapping between its UI state and the JSON payload. This keeps image-path
/// keyed persistence out of the screen lifecycle and makes corrupt drafts a
/// typed, recoverable condition.
class EditorDraftStore {
  /// 사진을 고를 때마다 임시 경로가 새로 만들어져 지난 draft는 다시 열리지 않는다.
  /// SharedPreferences는 앱을 켤 때 전부 메모리에 올라가므로 최근 것만 남긴다.
  static const maxDrafts = 50;
  static const _keyPrefix = 'editor.draft.';
  static const _recentKey = 'editor.drafts.recent_v1';

  /// 편집 화면이 닫히며 마지막 draft를 저장할 때마다 값이 늘어난다. 홈이 이걸
  /// 듣고 '이어서 편집'을 새로 고친다.
  static ValueListenable<int> get closed => _closed;
  static final ValueNotifier<int> _closed = ValueNotifier(0);
  static void notifyClosed() => _closed.value++;

  final Future<SharedPreferences> Function() _preferences;

  EditorDraftStore({Future<SharedPreferences> Function()? preferences})
      : _preferences = preferences ?? SharedPreferences.getInstance;

  Future<void> save({
    required String imagePath,
    required Map<String, dynamic> draft,
  }) async {
    try {
      final prefs = await _preferences();
      final key = _keyFor(imagePath);
      await prefs.setString(key, jsonEncode(draft));
      await _keepRecent(prefs, key);
    } catch (error) {
      // Storage details may include the source path. Translate to a stable,
      // privacy-safe boundary error and let EditorPage record the operation.
      throw const EditorDraftStorageException('save');
    }
  }

  Future<Map<String, dynamic>?> read({
    required String imagePath,
    required String? initialPresetId,
  }) async {
    try {
      final prefs = await _preferences();
      final raw = prefs.getString(_keyFor(imagePath));
      if (raw == null) return null;
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) {
        throw const FormatException('Draft root is not a JSON object');
      }
      if (decoded['imagePath'] != imagePath ||
          decoded['initialPresetId'] != initialPresetId) {
        return null;
      }
      return decoded;
    } on EditorDraftStorageException {
      rethrow;
    } catch (error) {
      // JSON/storage failures are intentionally normalized at this boundary.
      throw const EditorDraftStorageException('read');
    }
  }

  /// 저장하지 않고 나온 편집 중 가장 최근 것. 사진 파일이 이미 지워졌거나
  /// 바꾼 것이 없는 draft는 건너뛴다.
  Future<EditorDraftSummary?> latestUnfinished() async {
    try {
      final prefs = await _preferences();
      for (final key in prefs.getStringList(_recentKey) ?? const <String>[]) {
        final summary = _summaryOf(prefs.getString(key));
        if (summary != null && await File(summary.imagePath).exists()) {
          return summary;
        }
      }
      return null;
    } catch (error) {
      throw const EditorDraftStorageException('latest');
    }
  }

  static EditorDraftSummary? _summaryOf(String? raw) {
    if (raw == null) return null;
    try {
      final draft = jsonDecode(raw);
      if (draft is! Map<String, dynamic>) return null;
      final path = draft['imagePath'];
      final session = draft['editSession'];
      if (path is! String || session is! Map<String, dynamic>) return null;
      final cursor = session['undoCursor'];
      if (cursor is! int || cursor == 0 || draft['savedCursor'] == cursor) {
        return null;
      }
      return EditorDraftSummary(
        imagePath: path,
        initialPresetId: draft['initialPresetId'] as String?,
      );
    } catch (_) {
      // 깨진 draft 하나 때문에 다른 편집까지 못 여는 일이 없게 한다.
      return null;
    }
  }

  Future<void> remove(String imagePath) async {
    try {
      final prefs = await _preferences();
      final key = _keyFor(imagePath);
      await prefs.remove(key);
      final recorded = prefs.getStringList(_recentKey) ?? const <String>[];
      await prefs.setStringList(
        _recentKey,
        recorded.where((name) => name != key).toList(),
      );
    } catch (error) {
      throw const EditorDraftStorageException('remove');
    }
  }

  Future<void> removeAll() async {
    try {
      final prefs = await _preferences();
      for (final key in prefs.getKeys().toList()) {
        if (key.startsWith(_keyPrefix)) await prefs.remove(key);
      }
      await prefs.remove(_recentKey);
    } catch (error) {
      throw const EditorDraftStorageException('removeAll');
    }
  }

  /// [key]를 가장 최근으로 기록하고 [maxDrafts]를 넘는 오래된 draft를 지운다.
  /// 순서를 기록하기 전 버전에서 저장한 draft는 가장 오래된 것으로 본다.
  Future<void> _keepRecent(SharedPreferences prefs, String key) async {
    final recorded = prefs.getStringList(_recentKey) ?? const <String>[];
    final stored =
        prefs.getKeys().where((name) => name.startsWith(_keyPrefix)).toSet();
    final ordered = <String>{
      key,
      ...recorded.where(stored.contains),
      ...stored,
    };
    for (final old in ordered.skip(maxDrafts)) {
      await prefs.remove(old);
    }
    if (recorded.isEmpty ||
        recorded.first != key ||
        ordered.length > maxDrafts) {
      await prefs.setStringList(_recentKey, ordered.take(maxDrafts).toList());
    }
  }

  static String _keyFor(String imagePath) =>
      '$_keyPrefix${base64Url.encode(utf8.encode(imagePath))}';
}

class EditorDraftSummary {
  final String imagePath;
  final String? initialPresetId;

  const EditorDraftSummary({
    required this.imagePath,
    required this.initialPresetId,
  });
}

class EditorDraftStorageException implements Exception {
  final String operation;

  const EditorDraftStorageException(this.operation);

  @override
  String toString() => 'EditorDraftStorageException($operation)';
}

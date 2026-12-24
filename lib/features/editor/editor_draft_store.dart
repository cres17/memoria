import 'dart:convert';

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
  static const maxDrafts = 20;
  static const _keyPrefix = 'editor.draft.';
  static const _recentKey = 'editor.drafts.recent_v1';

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

class EditorDraftStorageException implements Exception {
  final String operation;

  const EditorDraftStorageException(this.operation);

  @override
  String toString() => 'EditorDraftStorageException($operation)';
}

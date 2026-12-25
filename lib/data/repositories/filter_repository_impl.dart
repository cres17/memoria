import 'dart:convert';
import 'dart:io';
import 'package:memoria/core/error/error_handler.dart';
import 'package:path_provider/path_provider.dart';
import '../../domain/models/filter_preset.dart';
import '../../domain/repositories/filter_repository.dart';

class FilterRepositoryImpl implements FilterRepository {
  static const _indexFile = 'filters_index.json';

  Future<Directory> get _filtersDir async {
    final base = await getApplicationDocumentsDirectory();
    final dir = Directory('${base.path}/filters');
    if (!await dir.exists()) await dir.create(recursive: true);
    return dir;
  }

  Future<File> get _indexFilePath async {
    final dir = await _filtersDir;
    return File('${dir.path}/$_indexFile');
  }

  Future<List<String>> _readIndex() async {
    final file = await _indexFilePath;
    if (!await file.exists()) return [];
    try {
      final raw = await file.readAsString();
      final list = jsonDecode(raw) as List<dynamic>;
      return list.whereType<String>().toList();
    } catch (error, stackTrace) {
      await _quarantineIndex(file);
      ErrorLogger.log(
        'Custom filter index was unreadable; rebuilding from preset metadata',
        error.runtimeType,
        stackTrace,
      );
      return _rebuildIndex();
    }
  }

  Future<void> _writeIndex(List<String> ids) async {
    final file = await _indexFilePath;
    await _atomicWrite(file, jsonEncode(ids));
  }

  Future<void> _quarantineIndex(File file) async {
    if (!await file.exists()) return;
    final backup =
        File('${file.path}.corrupt.${DateTime.now().millisecondsSinceEpoch}');
    await file.copy(backup.path);
  }

  Future<List<String>> _rebuildIndex() async {
    final dir = await _filtersDir;
    final ids = <String>[];
    await for (final entry in dir.list()) {
      if (entry is! Directory) continue;
      final preset = await getPresetById(
          entry.uri.pathSegments.where((segment) => segment.isNotEmpty).last);
      if (preset != null) ids.add(preset.id);
    }
    ids.sort();
    await _writeIndex(ids);
    return ids;
  }

  Future<void> _atomicWrite(File file, String contents) async {
    final temporary = File('${file.path}.tmp');
    await temporary.writeAsString(contents, flush: true);
    await temporary.rename(file.path);
  }

  @override
  Future<List<FilterPreset>> getCustomPresets() async {
    final ids = await _readIndex();
    final results = <FilterPreset>[];
    final storedIds = <String>[];
    for (final id in ids) {
      final preset = await getPresetById(id);
      if (preset != null) {
        results.add(preset);
        storedIds.add(id);
      } else if (await _hasMetadata(id)) {
        // The files are still on disk but could not be read this time. Dropping
        // the id here would hide the filter for good after one failed read.
        storedIds.add(id);
      }
    }
    if (storedIds.length != ids.length) {
      await _writeIndex(storedIds);
    }
    return results;
  }

  Future<bool> _hasMetadata(String id) async {
    final dir = await _filtersDir;
    return File('${dir.path}/$id/meta.json').exists();
  }

  @override
  Future<FilterPreset?> getPresetById(String id) async {
    final dir = await _filtersDir;
    final metaFile = File('${dir.path}/$id/meta.json');
    if (!await metaFile.exists()) return null;
    try {
      final raw = await metaFile.readAsString();
      return _relocate(
        FilterPreset.fromJson(jsonDecode(raw) as Map<String, dynamic>),
        dir.path,
      );
    } catch (error, stackTrace) {
      ErrorLogger.log(
        'Custom filter metadata was unreadable; skipping the preset',
        error.runtimeType,
        stackTrace,
      );
      return null;
    }
  }

  /// 아이폰은 앱을 업데이트하면 문서 폴더의 위치가 바뀐다. 저장할 때 적어 둔 절대 경로를 믿지 않고
  /// 지금 폴더에 있는 같은 파일을 가리키게 한다.
  FilterPreset _relocate(FilterPreset preset, String filtersPath) {
    final marker = '/filters/${preset.id}/';
    String here(String path) {
      final at = path.lastIndexOf(marker);
      if (at < 0) return path;
      return '$filtersPath/${preset.id}/${path.substring(at + marker.length)}';
    }

    return preset.copyWith(
      lutPath: here(preset.lutPath),
      thumbnailPath: here(preset.thumbnailPath),
    );
  }

  @override
  Future<void> savePreset(FilterPreset preset) async {
    final dir = await _filtersDir;
    final presetDir = Directory('${dir.path}/${preset.id}');
    await presetDir.create(recursive: true);

    final metaFile = File('${presetDir.path}/meta.json');
    await _atomicWrite(metaFile, preset.toJsonString());

    final ids = await _readIndex();
    if (!ids.contains(preset.id)) {
      ids.add(preset.id);
      await _writeIndex(ids);
    }
  }

  @override
  Future<void> deletePreset(String id) async {
    final dir = await _filtersDir;
    final presetDir = Directory('${dir.path}/$id');
    if (await presetDir.exists()) await presetDir.delete(recursive: true);

    final ids = await _readIndex();
    ids.remove(id);
    await _writeIndex(ids);
  }

  @override
  Future<void> updatePreset(FilterPreset preset) async {
    final updated = preset.copyWith(updatedAt: DateTime.now());
    await savePreset(updated);
  }
}

import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform, listEquals, visibleForTesting;
import 'package:image/image.dart' as img;
import 'package:path_provider/path_provider.dart';
import 'package:photo_manager/photo_manager.dart';

import '../../core/error/error_handler.dart';
import '../../core/services/media_permission_service.dart';
import '../../core/utils/photo_pixels.dart';
import '../../domain/models/adjust_params.dart';
import '../../domain/models/filter_preset.dart';
import '../../domain/repositories/filter_repository.dart';
import '../../engine/lut_engine.dart';
import '../../engine/personal_filter_core.dart';
import '../../engine/tone_filter.dart';

typedef CreateFilterProgressCallback = void Function(
  String stage,
  double progress,
);

class CreateFilterCancelledException implements Exception {
  const CreateFilterCancelledException();

  @override
  String toString() => 'Filter generation was cancelled.';
}

class CreateFilterWorkerException implements Exception {
  final String message;

  const CreateFilterWorkerException(this.message);

  @override
  String toString() => message;
}

class CreateFilterPreviewException implements Exception {
  const CreateFilterPreviewException();

  @override
  String toString() => 'Generated filter preview could not be validated.';
}

const String kTonePreviewAsset = 'assets/images/summer_sapporo.jpg';

abstract class CreateFilterGenerator {
  /// 참조 사진에서 읽은 톤을 필터로 저장한다.
  Future<Map<String, dynamic>> generateStyle(
    ToneFilterRequest request, {
    required String basePath,
    required CreateFilterProgressCallback onProgress,
  });

  Future<Map<String, dynamic>> generatePair(
    String beforePath,
    String afterPath, {
    required String basePath,
    required CreateFilterProgressCallback onProgress,
  });

  Future<void> cancel();
}

class _StyleWorkerArgs {
  final ToneFilterRequest request;
  final String basePath;
  final SendPort sendPort;

  const _StyleWorkerArgs(this.request, this.basePath, this.sendPort);
}

class _PairWorkerArgs {
  final String beforePath;
  final String afterPath;
  final String basePath;
  final SendPort sendPort;

  const _PairWorkerArgs(
    this.beforePath,
    this.afterPath,
    this.basePath,
    this.sendPort,
  );
}

class _WorkerProgress {
  final String stage;
  final double progress;

  const _WorkerProgress(this.stage, this.progress);
}

void _styleWorker(_StyleWorkerArgs args) {
  args.sendPort.send(createToneFilter(
    args.request,
    basePath: args.basePath,
    onProgress: (stage, progress) =>
        args.sendPort.send(_WorkerProgress(stage, progress)),
  ));
}

Future<void> _pairWorker(_PairWorkerArgs args) async {
  final result = await generateLutFromBeforeAfterPair(
    args.beforePath,
    args.afterPath,
    basePath: args.basePath,
    onProgress: (stage, progress) =>
        args.sendPort.send(_WorkerProgress(stage, progress)),
  );
  args.sendPort.send(result);
}

/// Runs filter generation in a worker isolate with one result/error/exit port.
///
/// Using the same receive port ensures the result message sent by the worker is
/// observed before its exit message. A timeout and explicit cancellation keep a
/// worker failure from leaving the creation screen in a permanent busy state.
class IsolateCreateFilterGenerator implements CreateFilterGenerator {
  final Duration timeout;

  IsolateCreateFilterGenerator({
    this.timeout = const Duration(seconds: 45),
  });

  Isolate? _activeIsolate;
  Completer<Map<String, dynamic>>? _activeCompleter;
  int _cancelVersion = 0;

  @override
  Future<Map<String, dynamic>> generateStyle(
    ToneFilterRequest request, {
    required String basePath,
    required CreateFilterProgressCallback onProgress,
  }) {
    return _run(
      basePath: basePath,
      onProgress: onProgress,
      generationVersion: _cancelVersion,
      spawn: (port) => Isolate.spawn<_StyleWorkerArgs>(
        _styleWorker,
        _StyleWorkerArgs(request, basePath, port),
        onError: port,
        onExit: port,
        errorsAreFatal: true,
      ),
    );
  }

  @override
  Future<Map<String, dynamic>> generatePair(
    String beforePath,
    String afterPath, {
    required String basePath,
    required CreateFilterProgressCallback onProgress,
  }) {
    final generationVersion = _cancelVersion;
    return _run(
      basePath: basePath,
      onProgress: onProgress,
      generationVersion: generationVersion,
      spawn: (port) => Isolate.spawn<_PairWorkerArgs>(
        _pairWorker,
        _PairWorkerArgs(beforePath, afterPath, basePath, port),
        onError: port,
        onExit: port,
        errorsAreFatal: true,
      ),
    );
  }

  Future<Map<String, dynamic>> _run({
    required String basePath,
    required CreateFilterProgressCallback onProgress,
    required int generationVersion,
    required Future<Isolate> Function(SendPort port) spawn,
  }) async {
    if (_activeCompleter != null) {
      throw StateError('A filter generation worker is already active.');
    }

    final existingFilterDirectories = await _filterDirectoryNames(basePath);
    _throwIfCancelled(generationVersion);
    final receivePort = ReceivePort();
    final completer = Completer<Map<String, dynamic>>();
    _activeCompleter = completer;

    late final StreamSubscription<dynamic> subscription;
    subscription = receivePort.listen((message) {
      if (message is _WorkerProgress) {
        onProgress(message.stage, message.progress);
        return;
      }
      if (message is Map) {
        if (!completer.isCompleted) {
          completer.complete(Map<String, dynamic>.from(message));
        }
        return;
      }
      if (message is List && message.length >= 2) {
        if (!completer.isCompleted) {
          completer.completeError(
            CreateFilterWorkerException(message.first.toString()),
            StackTrace.fromString(message[1].toString()),
          );
        }
        return;
      }
      if (message == null && !completer.isCompleted) {
        completer.completeError(
          const CreateFilterWorkerException(
            'Filter generation worker exited without a result.',
          ),
        );
      }
    });

    var producedResult = false;
    try {
      _activeIsolate = await spawn(receivePort.sendPort);
      final result = await completer.future.timeout(
        timeout,
        onTimeout: () {
          throw TimeoutException(
            'Filter generation exceeded ${timeout.inSeconds} seconds.',
            timeout,
          );
        },
      );
      producedResult = true;
      return result;
    } finally {
      _activeIsolate?.kill(priority: Isolate.immediate);
      await subscription.cancel();
      receivePort.close();
      _activeIsolate = null;
      _activeCompleter = null;
      if (!producedResult) {
        await _deleteNewFilterDirectories(
          basePath,
          existingFilterDirectories,
        );
      }
    }
  }

  Future<Set<String>> _filterDirectoryNames(String basePath) async {
    final root = Directory('$basePath/filters');
    if (!await root.exists()) return <String>{};
    try {
      return (await root.list().where((entry) => entry is Directory).toList())
          .map((entry) => entry.path)
          .toSet();
    } catch (error, stackTrace) {
      ErrorLogger.log(
        'Generated-filter directory snapshot failed',
        error.runtimeType,
        stackTrace,
      );
      return <String>{};
    }
  }

  Future<void> _deleteNewFilterDirectories(
    String basePath,
    Set<String> existingDirectories,
  ) async {
    final root = Directory('$basePath/filters');
    if (!await root.exists()) return;
    try {
      await for (final entry in root.list()) {
        if (entry is Directory &&
            !existingDirectories.contains(entry.path) &&
            await entry.exists()) {
          await entry.delete(recursive: true);
        }
      }
    } catch (error, stackTrace) {
      // Worker failure cleanup is best-effort and never hides the root error.
      ErrorLogger.log(
        'Generated-filter worker cleanup was incomplete',
        error.runtimeType,
        stackTrace,
      );
    }
  }

  @override
  Future<void> cancel() async {
    _cancelVersion++;
    final completer = _activeCompleter;
    if (completer != null && !completer.isCompleted) {
      completer.completeError(const CreateFilterCancelledException());
    }
    _activeIsolate?.kill(priority: Isolate.immediate);
  }

  void _throwIfCancelled(int generationVersion) {
    if (generationVersion != _cancelVersion) {
      throw const CreateFilterCancelledException();
    }
  }
}

enum RecentPhotoLoadState { ready, limited, denied, empty, unavailable, error }

class RecentPhotoItem {
  final String assetId;
  final Uint8List thumbnailBytes;

  const RecentPhotoItem({
    required this.assetId,
    required this.thumbnailBytes,
  });
}

class RecentPhotoPage {
  final RecentPhotoLoadState state;
  final List<RecentPhotoItem> items;
  final int page;
  final bool hasMore;
  final int unavailableCount;
  final String? errorMessage;

  const RecentPhotoPage({
    required this.state,
    this.items = const [],
    this.page = 0,
    this.hasMore = false,
    this.unavailableCount = 0,
    this.errorMessage,
  });
}

abstract class RecentPhotoSource {
  Future<RecentPhotoPage> loadRecent({int page = 0, int size = 30});

  /// Resolves the full local file only after the user chooses an asset.
  Future<String?> resolveOriginalPath(String assetId);
}

/// 기기의 사진 앱에서 최근 사진을 읽는다. 권한을 묻지 않고, 허용되어 있을 때만 읽는다.
class PhotoManagerRecentPhotoSource implements RecentPhotoSource {
  final Map<String, AssetEntity> _assetsById = {};
  final Future<PhotoLibraryAccessState> Function() _checkAccess;

  PhotoManagerRecentPhotoSource({
    Future<PhotoLibraryAccessState> Function()? checkAccess,
  }) : _checkAccess =
            checkAccess ?? MediaPermissionService.currentRecentPhotoAccess;

  @override
  Future<RecentPhotoPage> loadRecent({int page = 0, int size = 30}) async {
    try {
      final permission = await _checkAccess();
      if (!permission.canReadLibrary) {
        return RecentPhotoPage(
          state: RecentPhotoLoadState.denied,
          page: page,
        );
      }
      final albums = await PhotoManager.getAssetPathList(
        type: RequestType.image,
        onlyAll: true,
      );
      if (albums.isEmpty) {
        return RecentPhotoPage(
          state: RecentPhotoLoadState.empty,
          page: page,
        );
      }
      final assets =
          await albums.first.getAssetListPaged(page: page, size: size);
      for (final asset in assets) {
        _assetsById[asset.id] = asset;
      }
      final thumbnails = await Future.wait(
        assets.map(
          (asset) => asset.thumbnailDataWithSize(
            const ThumbnailSize.square(176),
            quality: 82,
          ),
        ),
      );
      final items = <RecentPhotoItem>[];
      var unavailableCount = 0;
      for (var index = 0; index < assets.length; index++) {
        final bytes = thumbnails[index];
        if (bytes == null || bytes.isEmpty) {
          unavailableCount++;
          continue;
        }
        items.add(
          RecentPhotoItem(
            assetId: assets[index].id,
            thumbnailBytes: bytes,
          ),
        );
      }
      return RecentPhotoPage(
        state: assets.isNotEmpty && items.isEmpty
            ? RecentPhotoLoadState.unavailable
            : items.isEmpty
                ? RecentPhotoLoadState.empty
                : permission.isLimited
                    ? RecentPhotoLoadState.limited
                    : RecentPhotoLoadState.ready,
        items: items,
        page: page,
        hasMore: assets.length == size,
        unavailableCount: unavailableCount,
      );
    } catch (error) {
      return RecentPhotoPage(
        state: RecentPhotoLoadState.error,
        page: page,
        errorMessage: error.toString(),
      );
    }
  }

  @override
  Future<String?> resolveOriginalPath(String assetId) async {
    final asset = _assetsById[assetId] ?? await AssetEntity.fromId(assetId);
    if (asset == null) return null;
    _assetsById[assetId] = asset;
    return (await openableFile(asset))?.path;
  }
}

/// 사진 보관함의 사진을 앱이 열 수 있는 파일로 받는다. 카메라가 적어 둔 촬영 기록은 되도록 남긴다.
///
/// iOS의 [AssetEntity.file]은 사진을 JPEG로 다시 저장하면서 촬영 기록을 지운다. 처음부터 JPEG인
/// 사진은 원본을 받고, 앱의 모든 화면이 열지는 못하는 HEIC와 RAW만 다시 저장한 것을 쓴다.
@visibleForTesting
Future<File?> openableFile(AssetEntity asset) async {
  if (defaultTargetPlatform == TargetPlatform.iOS &&
      await asset.mimeTypeAsync == 'image/jpeg') {
    final original = await asset.originFile;
    if (original != null && await _isJpeg(original)) return original;
  }
  return asset.file;
}

Future<bool> _isJpeg(File file) async {
  final start = await file.openRead(0, 2).expand((bytes) => bytes).toList();
  return listEquals(start, const [0xFF, 0xD8]);
}

/// 필터를 입혀 볼 사진을 파일로 둔다. 주지 않으면 앱의 예시 사진을 쓴다. 참조 사진에는 이미
/// 톤이 들어 있어 쓰지 않는다.
Future<String> writePreviewSample([Uint8List? photo]) async {
  final bytes =
      photo ?? Uint8List.sublistView(await rootBundle.load(kTonePreviewAsset));
  final file =
      File('${(await getTemporaryDirectory()).path}/filter_sample.jpg');
  await file.writeAsBytes(bytes, flush: true);
  return file.path;
}

abstract class CreateFilterPreviewRenderer {
  Future<String?> render(FilterPreset preset, String? sourcePath);
}

class FileCreateFilterPreviewRenderer implements CreateFilterPreviewRenderer {
  /// 결과 화면에 보일 크기. 원본 크기로 그리면 큰 사진에서 몇 초씩 걸린다.
  static const int _longestSide = 1280;

  @override
  Future<String?> render(FilterPreset preset, String? sourcePath) async {
    try {
      if (sourcePath == null) return null;
      final photo = await PhotoPixels.decode(
        await File(sourcePath).readAsBytes(),
        longestSide: _longestSide,
      );
      final lutBytes = await loadLutBytes(preset.lutPath);
      final bytes = await _renderInBackground(
          photo, preset.params, lutBytes, preset.defaultIntensity);
      final dir = await getTemporaryDirectory();
      final file = File('${dir.path}/filter_preview_${preset.id}.jpg');
      await file.writeAsBytes(bytes);
      return file.path;
    } catch (error, stackTrace) {
      ErrorLogger.log(
        'Generated-filter preview rendering failed',
        error.runtimeType,
        stackTrace,
      );
      return null;
    }
  }
}

Future<Uint8List> _renderInBackground(
  PhotoPixels photo,
  AdjustParams params,
  Uint8List? lutBytes,
  double intensity,
) =>
    Isolate.run(() => img.encodeJpg(
          applyImagePipeline(
            image: img.Image.fromBytes(
              width: photo.width,
              height: photo.height,
              bytes: photo.rgba.buffer,
              bytesOffset: photo.rgba.offsetInBytes,
              numChannels: 4,
            ),
            params: params,
            lutBytes: lutBytes,
            intensity: intensity,
          ),
          quality: 90,
        ));

/// 만든 필터를 먼저 입혀 보고, 이름을 정한 뒤에 목록에 더한다.
/// 어느 단계에서든 실패하면 만들어 둔 파일을 모두 지운다.
class CreateFilterCommitTransaction {
  final FilterRepository repository;
  final CreateFilterPreviewRenderer previewRenderer;

  const CreateFilterCommitTransaction({
    required this.repository,
    required this.previewRenderer,
  });

  /// 필터를 입힌 사진의 경로. 아직 목록에는 더하지 않는다.
  Future<String> preview({
    required FilterPreset preset,
    required String? sourcePath,
    bool Function()? isCancelled,
  }) async {
    String? path;
    try {
      _throwIfCancelled(isCancelled);
      path = await previewRenderer.render(preset, sourcePath);
      _throwIfCancelled(isCancelled);
      if (path == null || !await File(path).exists()) {
        throw const CreateFilterPreviewException();
      }
      return path;
    } catch (_) {
      await rollback(preset, previewPath: path);
      rethrow;
    }
  }

  Future<void> save(FilterPreset preset, {String? previewPath}) async {
    try {
      await repository.savePreset(preset);
    } catch (_) {
      await rollback(preset, previewPath: previewPath);
      rethrow;
    }
  }

  static void _throwIfCancelled(bool Function()? isCancelled) {
    if (isCancelled?.call() ?? false) {
      throw const CreateFilterCancelledException();
    }
  }

  Future<void> rollback(
    FilterPreset preset, {
    String? previewPath,
  }) async {
    try {
      await repository.deletePreset(preset.id);
    } catch (error, stackTrace) {
      // Continue with direct artifact cleanup even if repository rollback fails.
      ErrorLogger.log(
        'Generated-filter repository rollback failed',
        error.runtimeType,
        stackTrace,
      );
    }
    await deleteFileIfPresent(previewPath);
    try {
      final generatedDir = File(preset.lutPath).parent;
      if (await generatedDir.exists()) {
        await generatedDir.delete(recursive: true);
      }
    } catch (error, stackTrace) {
      // Cleanup is best-effort; the repository has already been rolled back.
      ErrorLogger.log(
        'Generated-filter artifact cleanup failed',
        error.runtimeType,
        stackTrace,
      );
    }
  }

  static Future<void> deleteFileIfPresent(String? path) async {
    if (path == null) return;
    try {
      final file = File(path);
      if (await file.exists()) await file.delete();
    } catch (error, stackTrace) {
      // Temporary preview cleanup must not crash navigation.
      ErrorLogger.log(
        'Generated-filter temporary preview cleanup failed',
        error.runtimeType,
        stackTrace,
      );
    }
  }
}

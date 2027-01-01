import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart' show Uint8List, compute;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show PlatformException;
import 'package:image_picker/image_picker.dart';
import 'package:memoria/core/error/error_handler.dart';
import 'package:memoria/core/l10n/keep_words.dart';
import 'package:memoria/core/l10n/strings.dart';
import 'package:memoria/core/theme/app_colors.dart';
import 'package:memoria/core/theme/app_theme.dart';
import 'package:memoria/core/widgets/app_dialog.dart';
import 'package:memoria/core/widgets/pressable.dart';
import 'package:memoria/data/repositories/custom_adjustment_repository.dart';
import 'package:memoria/data/repositories/filter_repository_impl.dart';
import 'package:memoria/domain/models/custom_adjustment.dart';
import 'package:memoria/domain/models/editor_look.dart';
import 'package:memoria/domain/models/filter_preset.dart';
import 'package:memoria/features/batch/batch_apply_service.dart';
import 'package:memoria/engine/lut_engine.dart';
import 'package:memoria/engine/photo_decode.dart';
import 'package:memoria/features/editor/editor_filter_thumbnails.dart';
import 'package:memoria/features/editor/editor_look_clipboard.dart';
import 'package:memoria/features/editor/widgets/editor_chip.dart';
import 'package:memoria/features/editor/widgets/filter_strip.dart';

String _fileName(String path) => path.split(RegExp(r'[\\/]')).last;

/// 첫 사진을 줄여 필터 견본에 쓸 화소로 만든다. 읽을 수 없으면 null이다.
Uint8List? _readSample(String path) {
  final photo = decodePhoto(File(path).readAsBytesSync());
  return photo == null ? null : filterThumbnailSample(photo);
}

/// 사진을 여러 장 고르고 필터나 복사한 보정을 하나 골라 모두 저장한다.
class BatchApplyPage extends StatefulWidget {
  final BatchApplyService? service;
  final Future<List<String>> Function()? pickPhotos;
  final Future<List<FilterPreset>> Function()? loadCustomPresets;

  /// 열자마자 사진 고르기를 띄울지. 홈이나 저장한 뒤에서 오면 할 일이 정해져 있다.
  final bool openPicker;

  const BatchApplyPage({
    super.key,
    this.service,
    this.pickPhotos,
    this.loadCustomPresets,
    this.openPicker = false,
  });

  @override
  State<BatchApplyPage> createState() => _BatchApplyPageState();
}

class _BatchApplyPageState extends State<BatchApplyPage> {
  late final BatchApplyService _service = widget.service ?? BatchApplyService();
  List<CustomAdjustment> _saved = [];
  List<FilterPreset> _presets = [];
  List<String> _paths = [];
  List<BatchItemResult> _results = [];
  EditorLook? _copied;
  String _sourceKey = 'copied';
  bool _running = false;
  bool _finished = false;
  bool _sourcesLoaded = false;
  String? _startError;
  double _itemProgress = 0;

  Uint8List? _samplePixels;
  final Map<String, Uint8List> _thumbnails = {};
  final Set<String> _requestedThumbnails = {};
  Future<void> _thumbnailQueue = Future<void>.value();
  int _sampleRun = 0;

  @override
  void initState() {
    super.initState();
    _copied = EditorLookClipboard.value;
    if (_copied == null) _sourceKey = '';
    _loadSources();
    if (widget.openPicker) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _pick());
    }
  }

  @override
  void dispose() {
    // 화면을 벗어난 뒤 사용자가 모르는 사이에 갤러리에 계속 저장하지 않는다.
    if (_running) unawaited(_service.cancel());
    super.dispose();
  }

  Future<void> _loadSources() async {
    try {
      final saved = await CustomAdjustmentRepository().getAll();
      final custom = await (widget.loadCustomPresets ??
          FilterRepositoryImpl().getCustomPresets)();
      if (!mounted) return;
      setState(() {
        _saved = saved;
        _presets = [...custom, ...BuiltinPresets.all];
      });
    } catch (error, stackTrace) {
      ErrorLogger.log(
        'Batch apply sources unavailable',
        error.runtimeType,
        stackTrace,
      );
      if (mounted) setState(() => _presets = BuiltinPresets.all);
    } finally {
      if (mounted) setState(() => _sourcesLoaded = true);
    }
  }

  /// 룩에 쓴 필터가 삭제됐거나 읽히지 않는다.
  bool _isFilterMissing(EditorLook? look) {
    if (!_sourcesLoaded || look == null || look.presetId == null) return false;
    return _presetOf(look) == null;
  }

  EditorLook? _selectedLook() {
    if (_sourceKey == 'copied') return _copied;
    if (_sourceKey.startsWith('saved:')) {
      final id = _sourceKey.substring(6);
      for (final adj in _saved) {
        if (adj.id == id) return adj.look ?? EditorLook(params: adj.params);
      }
    }
    final preset = _selectedFilter;
    return preset == null
        ? null
        : EditorLook(
            params: preset.params,
            presetId: preset.id,
            intensity: preset.defaultIntensity,
          );
  }

  static const _filterPrefix = 'filter:';

  FilterPreset? get _selectedFilter {
    if (!_sourceKey.startsWith(_filterPrefix)) return null;
    final id = _sourceKey.substring(_filterPrefix.length);
    for (final preset in _presets) {
      if (preset.id == id) return preset;
    }
    return null;
  }

  void _select(String key) {
    if (_running) return;
    setState(() {
      _sourceKey = key;
      _startError = null;
      _finished = false;
    });
  }

  /// 고른 사진 가운데 첫 장에 필터를 입힌 견본을 만든다.
  Future<void> _prepareSample(String path) async {
    final run = ++_sampleRun;
    setState(() {
      _samplePixels = null;
      _thumbnails.clear();
      _requestedThumbnails.clear();
    });
    try {
      final pixels = await compute(_readSample, path);
      if (!mounted || run != _sampleRun) return;
      setState(() => _samplePixels = pixels);
    } catch (error, stackTrace) {
      // 견본이 없어도 들어 있는 견본 사진을 보고 고를 수 있다.
      ErrorLogger.log(
          'Batch sample unavailable', error.runtimeType, stackTrace);
    }
  }

  void _requestThumbnail(FilterPreset preset) {
    final pixels = _samplePixels;
    if (pixels == null || !_requestedThumbnails.add(preset.id)) return;
    final run = _sampleRun;
    _thumbnailQueue = _thumbnailQueue.then((_) async {
      if (!mounted || run != _sampleRun) return;
      try {
        final bytes = await compute(
          renderFilterThumbnail,
          EditorFilterThumbnailRequest(
            rgba: pixels,
            size: filterThumbnailSize,
            params: preset.params,
            lutBytes: await loadLutBytes(preset.lutPath),
            intensity: preset.defaultIntensity,
          ),
        );
        if (!mounted || run != _sampleRun) return;
        setState(() => _thumbnails[preset.id] = bytes);
      } catch (error, stackTrace) {
        ErrorLogger.log('Batch filter thumbnail unavailable', error.runtimeType,
            stackTrace);
      }
    });
  }

  FilterPreset? _presetOf(EditorLook look) {
    final id = look.presetId;
    if (id == null) return null;
    for (final preset in _presets) {
      if (preset.id == id) return preset;
    }
    return null;
  }

  Future<void> _pick() async {
    if (_running) return;
    List<String> picked;
    try {
      if (widget.pickPhotos != null) {
        picked = await widget.pickPhotos!();
      } else {
        final files = await ImagePicker().pickMultiImage();
        picked = files.map((f) => f.path).toList();
      }
    } on PlatformException catch (error, stackTrace) {
      ErrorLogger.log('Photo picker unavailable', error.code, stackTrace);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(S.get('photo.pick_failed')),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }
    if (!mounted || picked.isEmpty) return;
    setState(() {
      _paths = picked;
      _results = [
        for (final path in picked)
          BatchItemResult(path, BatchItemStatus.pending)
      ];
      _finished = false;
    });
    await _prepareSample(picked.first);
  }

  Future<void> _start() async {
    final look = _selectedLook();
    if (look == null || _paths.isEmpty || _running) return;
    setState(() {
      _running = true;
      _finished = false;
      _startError = null;
      _itemProgress = 0;
      _results = [
        for (final path in _paths)
          BatchItemResult(path, BatchItemStatus.pending)
      ];
    });
    List<BatchItemResult>? results;
    String? startError;
    try {
      results = await _service.run(
        paths: _paths,
        look: look,
        preset: _presetOf(look),
        onItem: (index, result) {
          if (!mounted) return;
          setState(() {
            _itemProgress = 0;
            _results[index] = result;
          });
        },
        onProgress: (index, value) {
          if (!mounted) return;
          setState(() => _itemProgress = value);
        },
      );
    } on BatchFilterUnavailableException {
      startError = _missingFilterMessage;
    } catch (error, stackTrace) {
      ErrorLogger.log('Batch apply stopped', error.runtimeType, stackTrace);
      startError = S.get('batch.error');
    }
    if (!mounted) return;
    setState(() {
      _running = false;
      _finished = results != null;
      _startError = startError;
      if (results != null) _results = results;
    });
  }

  String get _missingFilterMessage => S.get('batch.filter_missing');

  Future<void> _confirmLeave() async {
    final leave = await showAppConfirm(
      context,
      title: S.get('batch.leave_title'),
      body: S.get('batch.leave_body'),
      cancelLabel: S.get('batch.leave_keep'),
      confirmLabel: S.get('batch.leave_stop'),
    );
    if (!leave || !mounted) return;
    await _service.cancel();
    if (mounted) Navigator.of(context).pop();
  }

  int _count(BatchItemStatus status) =>
      _results.where((r) => r.status == status).length;

  @override
  Widget build(BuildContext context) => PopScope(
        canPop: !_running,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) _confirmLeave();
        },
        // 편집 화면과 같은 어두운 바탕이라 사진과 필터의 색이 그대로 보인다.
        child: Theme(data: AppTheme.dark, child: _buildPage(context)),
      );

  Widget _buildPage(BuildContext context) {
    final look = _selectedLook();
    final filterMissing = _isFilterMissing(look);
    // 필터를 쓰는 룩은 필터 목록을 읽은 뒤에 시작할 수 있다.
    final filterReady =
        look?.presetId == null || (_sourcesLoaded && !filterMissing);
    final canStart =
        look != null && filterReady && _paths.isNotEmpty && !_running;
    final notice = filterMissing ? _missingFilterMessage : _startError;
    final completed = _count(BatchItemStatus.done) +
        _count(BatchItemStatus.failed) +
        _count(BatchItemStatus.cancelled);
    final overall = _paths.isEmpty
        ? 0.0
        : (completed + (_running ? _itemProgress : 0)) / _paths.length;

    return Scaffold(
      appBar: AppBar(title: Text(S.get('batch.title'))),
      body: ListView(
        padding: const EdgeInsets.only(top: 4, bottom: 24),
        children: [
          _SectionTitle(
            _paths.isEmpty
                ? S.get('batch.photos')
                : S
                    .get('batch.photos_count')
                    .replaceAll('{n}', '${_paths.length}'),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: _paths.isEmpty ? _buildEmptyPhotos() : _buildPhotoGrid(),
          ),
          const SizedBox(height: 12),
          _SectionTitle(S.get('batch.look')),
          if (_copied != null || _saved.isNotEmpty) _buildLookChips(),
          FilterStrip(
            presets: [
              for (final preset in _presets)
                if (preset.id != BuiltinPresets.original.id) preset,
            ],
            selectedId: _selectedFilter?.id,
            thumbnails: _thumbnails,
            onThumbnailNeeded: _requestThumbnail,
            onSelect: (preset) {
              if (preset != null) _select('$_filterPrefix${preset.id}');
            },
          ),
          if (look != null && _selectedFilter == null)
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
              child: Text(
                keepWords(S.get('batch.scope')),
                semanticsLabel: S.get('batch.scope'),
                style: const TextStyle(
                  fontSize: 15,
                  height: 1.45,
                  color: EditorColors.textDim,
                ),
              ),
            ),
          for (final result in _results)
            if (result.message case final message?)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
                child: Text(
                  '${_fileName(result.path)}: $message',
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 15,
                    height: 1.4,
                    color: EditorColors.text,
                  ),
                ),
              ),
        ],
      ),
      bottomNavigationBar: _buildBottomBar(
        canStart: canStart,
        notice: notice,
        completed: completed,
        overall: overall,
      ),
    );
  }

  Widget _buildEmptyPhotos() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 32, horizontal: 20),
      decoration: BoxDecoration(
        color: EditorColors.control,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Center(
        child: FilledButton.icon(
          onPressed: _pick,
          icon: const Icon(Icons.add_photo_alternate_rounded),
          label: Text(S.get('batch.pick'), textAlign: TextAlign.center),
        ),
      ),
    );
  }

  /// 고른 사진들. 마지막 칸은 사진을 다시 고르는 단추다.
  Widget _buildPhotoGrid() {
    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      padding: EdgeInsets.zero,
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 4,
        mainAxisSpacing: 8,
        crossAxisSpacing: 8,
      ),
      itemCount: _results.length + (_running ? 0 : 1),
      itemBuilder: (context, index) => index < _results.length
          ? _PhotoTile(result: _results[index])
          : Tooltip(
              message: S.get('batch.repick'),
              excludeFromSemantics: true,
              child: Pressable(
                label: S.get('batch.repick'),
                onTap: _pick,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: EditorColors.control,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Icon(
                    Icons.add_photo_alternate_rounded,
                    size: 30,
                    color: EditorColors.accent,
                  ),
                ),
              ),
            ),
    );
  }

  Widget _buildLookChips() {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: SizedBox(
        height: EditorChip.height,
        child: ListView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 17),
          children: [
            if (_copied != null)
              EditorChip(
                label: S.get('batch.copied'),
                icon: Icons.copy_rounded,
                selected: _sourceKey == 'copied',
                onTap: () => _select('copied'),
              ),
            for (final adjustment in _saved)
              EditorChip(
                label: adjustment.name,
                icon: Icons.bookmark_outline_rounded,
                selected: _sourceKey == 'saved:${adjustment.id}',
                onTap: () => _select('saved:${adjustment.id}'),
              ),
          ],
        ),
      ),
    );
  }

  /// 시작 단추와 진행 상황은 사진이 많아도 늘 손 닿는 아래에 있다.
  Widget _buildBottomBar({
    required bool canStart,
    required String? notice,
    required int completed,
    required double overall,
  }) {
    final cancelled = _count(BatchItemStatus.cancelled);
    return DecoratedBox(
      decoration: const BoxDecoration(
        color: EditorColors.panel,
        border: Border(top: BorderSide(color: EditorColors.line)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (_running || _finished) ...[
                LinearProgressIndicator(value: overall.clamp(0.0, 1.0)),
                const SizedBox(height: 8),
                Text(
                  _running
                      ? S
                          .get('batch.running')
                          .replaceAll('{done}', '$completed')
                          .replaceAll('{all}', '${_paths.length}')
                      : S
                              .get('batch.finished')
                              .replaceAll(
                                  '{done}', '${_count(BatchItemStatus.done)}')
                              .replaceAll('{failed}',
                                  '${_count(BatchItemStatus.failed)}') +
                          (cancelled == 0
                              ? ''
                              : S
                                  .get('batch.cancelled')
                                  .replaceAll('{n}', '$cancelled')),
                  style: const TextStyle(
                    fontSize: 15,
                    color: EditorColors.textDim,
                  ),
                ),
                const SizedBox(height: 12),
              ],
              if (notice != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Text(
                    notice,
                    style: const TextStyle(
                      fontSize: 15,
                      height: 1.4,
                      color: EditorColors.text,
                    ),
                  ),
                ),
              if (_running)
                OutlinedButton(
                  onPressed: _service.cancel,
                  child: Text(S.get('batch.stop')),
                )
              else if (_finished &&
                  _results.every((r) => r.status == BatchItemStatus.done))
                // 같은 사진을 한 번 더 저장할 일은 드물다. 다른 필터를 고르면 다시
                // 저장 단추로 바뀐다.
                FilledButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: Text(S.get('batch.close')),
                )
              else
                FilledButton(
                  key: const ValueKey('batch-start'),
                  onPressed: canStart ? _start : null,
                  child: Text(
                    _finished
                        ? S.get('batch.again')
                        : _paths.isEmpty
                            ? S.get('batch.start_empty')
                            : S
                                .get('batch.start')
                                .replaceAll('{n}', '${_paths.length}'),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  final String text;

  const _SectionTitle(this.text);

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 10),
        child: Text(
          text,
          style: const TextStyle(
            fontSize: 17,
            fontWeight: FontWeight.w800,
            color: EditorColors.text,
          ),
        ),
      );
}

/// 사진 한 장과 그 사진의 진행 상태.
class _PhotoTile extends StatelessWidget {
  final BatchItemResult result;

  const _PhotoTile({required this.result});

  @override
  Widget build(BuildContext context) {
    final (icon, color, label) = switch (result.status) {
      BatchItemStatus.pending => (null, null, S.get('batch.item_pending')),
      BatchItemStatus.running => (
          Icons.autorenew_rounded,
          AppColors.ink,
          S.get('batch.item_running'),
        ),
      BatchItemStatus.done => (
          Icons.check_circle_rounded,
          AppColors.ink,
          S.get('batch.item_done'),
        ),
      BatchItemStatus.failed => (
          Icons.error_rounded,
          AppColors.accentError,
          S.get('batch.item_failed'),
        ),
      BatchItemStatus.cancelled => (
          Icons.block_rounded,
          AppColors.textSecondary,
          S.get('batch.item_cancelled'),
        ),
    };
    return Semantics(
      image: true,
      label: '${_fileName(result.path)}, $label',
      child: ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: Stack(
          fit: StackFit.expand,
          children: [
            Image.file(
              File(result.path),
              fit: BoxFit.cover,
              cacheWidth: 240,
              excludeFromSemantics: true,
              errorBuilder: (_, __, ___) => const ColoredBox(
                color: EditorColors.control,
                child: Icon(
                  Icons.image_outlined,
                  color: EditorColors.textDim,
                ),
              ),
            ),
            if (icon != null)
              Positioned(
                right: 6,
                bottom: 6,
                child: DecoratedBox(
                  decoration: const BoxDecoration(
                    color: AppColors.cloudWhite,
                    shape: BoxShape.circle,
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(2),
                    child: Icon(icon, size: 22, color: color),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

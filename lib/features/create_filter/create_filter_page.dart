import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../../core/l10n/app_locale.dart';
import '../../core/l10n/keep_words.dart';
import '../../core/l10n/strings.dart';
import '../../core/error/error_handler.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import '../../core/theme/app_colors.dart';
import '../../core/services/media_permission_service.dart';
import '../../core/theme/app_motion.dart';
import '../../core/utils/platform_utils.dart';
import '../../core/widgets/photo_access_row.dart';
import '../../core/widgets/segment_bar.dart';
import '../../data/repositories/filter_repository_impl.dart';
import '../../domain/models/adjust_params.dart';
import '../../domain/models/filter_preset.dart';
import '../../domain/models/filter_recipe.dart';
import '../../domain/repositories/filter_repository.dart';
import '../../engine/camera_look.dart';
import '../../engine/reference_tone_summary.dart';
import '../../engine/tone_filter.dart';
import '../../monetization/feature_flags_service.dart';
import '../../monetization/fullscreen_ad_service.dart';
import 'create_filter_reference_analyzer.dart';
import 'create_filter_services.dart';
import 'filter_making_page.dart';
import 'tone_bloom.dart';
import 'tone_studio_page.dart';

part 'create_filter_result_widgets.dart';
part 'create_filter_stage_widgets.dart';
part 'create_filter_tone_text.dart';

const bool kPhotoFilterGenerationEnabled = true;

enum _CreateFilterMode { style, pair }

enum _PairSlot { before, after }

class CreateFilterPage extends StatefulWidget {
  final CreateFilterGenerator? generator;
  final RecentPhotoSource? recentPhotoSource;
  final PhotoAccessGate? photoAccess;
  final FilterRepository? repository;
  final CreateFilterPreviewRenderer? previewRenderer;
  final CreateFilterReferenceAnalyzer? referenceAnalyzer;
  final bool loadAdServices;

  /// 편집하던 사진이 있으면 다시 고르게 하지 않고, 만든 필터를 들고 돌아간다.
  final bool returnFilter;

  const CreateFilterPage({
    super.key,
    this.generator,
    this.recentPhotoSource,
    this.photoAccess,
    this.repository,
    this.previewRenderer,
    this.referenceAnalyzer,
    this.loadAdServices = true,
    this.returnFilter = false,
  });

  @override
  State<CreateFilterPage> createState() => _CreateFilterPageState();
}

class _CreateFilterPageState extends State<CreateFilterPage> {
  _CreateFilterMode _mode = _CreateFilterMode.style;
  List<String> _styleImagePaths = [];
  List<RecentPhotoItem> _recentPhotos = [];
  final Map<String, String> _resolvedRecentPhotoPaths = {};
  final Set<String> _resolvingRecentPhotoIds = {};
  bool _loadingRecentPhotos = true;
  bool _loadingMoreRecentPhotos = false;
  RecentPhotoLoadState _recentPhotoState = RecentPhotoLoadState.ready;
  bool _hasMoreRecentPhotos = false;
  int _recentPhotoPage = 0;
  int _unavailableRecentPhotoCount = 0;
  String? _beforeImagePath;
  String? _afterImagePath;
  _PairSlot _activePairSlot = _PairSlot.before;
  List<Color> _palette = [];
  List<ToneTag> _tags = [];
  CameraLook? _cameraLook;
  int _outlierCount = 0;
  int _unreadableCount = 0;
  _AnalysisState _analysisState = _AnalysisState.none;
  Future<CreateFilterReferenceAnalysis?>? _analysis;
  bool _openingStudio = false;

  final _scroll = ScrollController();
  FullScreenAdService? _adService;
  late final CreateFilterGenerator _generator;
  late final RecentPhotoSource _recentPhotoSource;
  late final _photoAccess = widget.photoAccess ?? PhotoAccessGate();
  late final AppLifecycleListener _lifecycle;
  late final FilterRepository _repository;
  late final CreateFilterReferenceAnalyzer _referenceAnalyzer;
  late final CreateFilterCommitTransaction _commitTransaction;
  int _analysisRunId = 0;

  @override
  void initState() {
    super.initState();
    _generator = widget.generator ?? IsolateCreateFilterGenerator();
    _recentPhotoSource =
        widget.recentPhotoSource ?? PhotoManagerRecentPhotoSource();
    _repository = widget.repository ?? FilterRepositoryImpl();
    _referenceAnalyzer =
        widget.referenceAnalyzer ?? FileCreateFilterReferenceAnalyzer();
    _commitTransaction = CreateFilterCommitTransaction(
      repository: _repository,
      previewRenderer:
          widget.previewRenderer ?? FileCreateFilterPreviewRenderer(),
    );
    if (widget.loadAdServices) _loadServices();
    _loadRecentPhotos();
    // 시스템 설정에서 사진 접근을 바꾸고 돌아올 수 있다.
    _lifecycle = AppLifecycleListener(onResume: () {
      if (_recentPhotoState == RecentPhotoLoadState.denied ||
          _recentPhotoState == RecentPhotoLoadState.limited) {
        _loadRecentPhotos(quiet: true);
      }
    });
  }

  Future<void> _allowPhotos() async {
    hapticLight();
    await _photoAccess.allow();
    if (mounted) await _loadRecentPhotos(quiet: true);
  }

  Future<void> _loadServices() async {
    final flags = await FeatureFlagsService.create();
    if (mounted) setState(() => _adService = FullScreenAdService(flags));
  }

  @override
  void dispose() {
    _analysisRunId++;
    _lifecycle.dispose();
    _scroll.dispose();
    unawaited(_generator.cancel());
    super.dispose();
  }

  void _setMode(_CreateFilterMode mode) {
    if (_mode == mode) return;
    setState(() {
      _mode = mode;
      _styleImagePaths = [];
      _beforeImagePath = null;
      _afterImagePath = null;
      _activePairSlot = _PairSlot.before;
      _resolvedRecentPhotoPaths.clear();
      _analyzeStyles(const []);
    });
  }

  /// [quiet]이면 지금 보이는 줄을 그대로 두고 뒤에서 다시 읽는다.
  Future<void> _loadRecentPhotos({
    bool reset = true,
    bool quiet = false,
  }) async {
    if (reset) {
      setState(() {
        _loadingRecentPhotos = !quiet;
        _loadingMoreRecentPhotos = false;
        _recentPhotoPage = 0;
      });
    } else {
      if (_loadingRecentPhotos ||
          _loadingMoreRecentPhotos ||
          !_hasMoreRecentPhotos) {
        return;
      }
      setState(() => _loadingMoreRecentPhotos = true);
    }

    final requestedPage = reset ? 0 : _recentPhotoPage + 1;
    RecentPhotoPage result;
    try {
      result = await _recentPhotoSource.loadRecent(page: requestedPage);
    } catch (error) {
      result = RecentPhotoPage(
        state: RecentPhotoLoadState.error,
        page: requestedPage,
        errorMessage: error.toString(),
      );
    }
    if (!mounted) return;

    setState(() {
      if (reset) {
        _recentPhotos = result.items;
      } else if (result.state != RecentPhotoLoadState.error) {
        final itemsById = {
          for (final item in _recentPhotos) item.assetId: item,
          for (final item in result.items) item.assetId: item,
        };
        _recentPhotos = itemsById.values.toList(growable: false);
      }
      if (reset || result.state != RecentPhotoLoadState.error) {
        _recentPhotoState = result.state;
        _hasMoreRecentPhotos = result.hasMore;
        _recentPhotoPage = result.page;
        _unavailableRecentPhotoCount = result.unavailableCount;
      }
      _loadingRecentPhotos = false;
      _loadingMoreRecentPhotos = false;
    });

    if (!reset && result.state == RecentPhotoLoadState.error) {
      _showSnack('최근 사진을 더 불러오지 못했어요. 다시 시도해 주세요.');
    }
  }

  Future<void> _selectRecentPhoto(RecentPhotoItem item) async {
    if (_resolvingRecentPhotoIds.contains(item.assetId)) return;
    var path = _resolvedRecentPhotoPaths[item.assetId];
    if (path == null) {
      setState(() => _resolvingRecentPhotoIds.add(item.assetId));
      try {
        path = await _recentPhotoSource.resolveOriginalPath(item.assetId);
      } catch (error, stackTrace) {
        ErrorLogger.log(
          'Recent photo original could not be resolved',
          error.runtimeType,
          stackTrace,
        );
        path = null;
      } finally {
        if (mounted) {
          setState(() => _resolvingRecentPhotoIds.remove(item.assetId));
        }
      }
      if (!mounted) return;
      if (path == null) {
        _showSnack('이 사진의 원본을 불러오지 못했어요. iCloud 다운로드 상태를 확인해 주세요.');
        return;
      }
      _resolvedRecentPhotoPaths[item.assetId] = path;
    }
    _selectRecentPhotoPath(path);
  }

  void _selectRecentPhotoPath(String path) {
    hapticLight();
    if (_mode == _CreateFilterMode.style) {
      final first = _styleImagePaths.isEmpty;
      final selected = List<String>.from(_styleImagePaths);
      if (selected.contains(path)) {
        selected.remove(path);
      } else if (selected.length < kMaxReferencePhotos) {
        selected.add(path);
      } else {
        _showSnack('참조 사진은 최대 $kMaxReferencePhotos장까지 선택할 수 있어요.');
        return;
      }
      _setReferences(selected);
      if (first) _showRecentPhotosAbovePanel();
      return;
    }

    setState(() {
      if (_activePairSlot == _PairSlot.before) {
        _beforeImagePath = path;
        _activePairSlot = _PairSlot.after;
      } else {
        _afterImagePath = path;
      }
      _analyzeStyles([_afterImagePath ?? _beforeImagePath!]);
    });
  }

  /// 첫 사진을 고르면 아래에서 판이 올라와 최근 사진 줄을 가린다. 이어서 더 고를 수
  /// 있게 줄을 판 바로 위로 올린다.
  void _showRecentPhotosAbovePanel() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients) return;
      final end = _scroll.position.maxScrollExtent;
      if (AppMotion.reduced(context)) {
        _scroll.jumpTo(end);
      } else {
        _scroll.animateTo(
          end,
          duration: AppMotion.panel,
          curve: AppMotion.easeOut,
        );
      }
    });
  }

  Future<void> _pickReferenceImage() async {
    hapticMedium();
    if (_mode == _CreateFilterMode.style) {
      final room = kMaxReferencePhotos - _styleImagePaths.length;
      if (room <= 0) {
        _showSnack('참조 사진은 최대 $kMaxReferencePhotos장까지 선택할 수 있어요.');
        return;
      }
      // 여러 장 고르기는 두 장부터 제한을 걸 수 있다. 남는 사진은 아래에서 뺀다.
      final xFiles =
          await ImagePicker().pickMultiImage(limit: math.max(room, 2));
      if (xFiles.isEmpty || !mounted) return;
      // 먼저 고른 사진은 그대로 두고 뒤에 더한다.
      _setReferences({..._styleImagePaths, ...xFiles.map((x) => x.path)}
          .take(kMaxReferencePhotos)
          .toList());
      return;
    }

    final xFile = await ImagePicker().pickImage(source: ImageSource.gallery);
    if (xFile == null || !mounted) return;

    setState(() {
      _resolvedRecentPhotoPaths.clear();
      if (_activePairSlot == _PairSlot.before) {
        _beforeImagePath = xFile.path;
        _activePairSlot = _PairSlot.after;
      } else {
        _afterImagePath = xFile.path;
      }
      _analyzeStyles([_afterImagePath ?? _beforeImagePath ?? xFile.path]);
    });
  }

  void _setReferences(List<String> paths) {
    setState(() {
      _styleImagePaths = paths;
      _analyzeStyles(paths);
    });
  }

  void _removeReference(String path) {
    hapticLight();
    _setReferences([..._styleImagePaths]..remove(path));
  }

  void _selectPairSlot(_PairSlot slot) {
    setState(() => _activePairSlot = slot);
  }

  void _clearPairSlot(_PairSlot slot) {
    setState(() {
      final removedPath =
          slot == _PairSlot.before ? _beforeImagePath : _afterImagePath;
      if (slot == _PairSlot.before) {
        _beforeImagePath = null;
      } else {
        _afterImagePath = null;
      }
      _activePairSlot = slot;
      if (removedPath != null) {
        _resolvedRecentPhotoPaths.removeWhere(
          (_, path) => path == removedPath,
        );
      }
      _analyzeStyles(const []);
    });
  }

  /// 새 결과가 나올 때까지 앞의 결과를 그대로 보여 준다. 고른 사진이 없으면 지운다.
  void _analyzeStyles(List<String> paths) {
    final runId = ++_analysisRunId;
    if (paths.isEmpty) {
      _analysis = null;
      _analysisState = _AnalysisState.none;
      _showAnalysis(null);
    } else {
      _analysis = _runAnalysis(paths, runId);
      _analysisState = _AnalysisState.reading;
    }
  }

  void _showAnalysis(CreateFilterReferenceAnalysis? analysis) {
    _palette = analysis?.palette ?? const [];
    _tags = analysis?.tags ?? const [];
    _cameraLook = analysis?.cameraLook;
    _outlierCount = analysis?.outlierCount ?? 0;
    _unreadableCount = analysis?.unreadableCount ?? 0;
  }

  /// 고른 사진의 톤을 읽어 화면에 보여 준다. 읽지 못하면 null이다.
  Future<CreateFilterReferenceAnalysis?> _runAnalysis(
    List<String> paths,
    int runId,
  ) async {
    CreateFilterReferenceAnalysis? analysis;
    try {
      analysis = await _referenceAnalyzer.analyze(List.unmodifiable(paths));
    } catch (error, stackTrace) {
      ErrorLogger.log(
        'Filter reference analysis failed',
        error.runtimeType,
        stackTrace,
      );
    }
    if (!mounted || runId != _analysisRunId) return analysis;
    setState(() {
      _showAnalysis(analysis);
      _analysisState =
          _palette.isEmpty ? _AnalysisState.failed : _AnalysisState.ready;
    });
    return analysis;
  }

  /// 예시 사진을 보며 톤을 맞추는 화면을 연다.
  Future<void> _openToneStudio() async {
    setState(() => _openingStudio = true);
    final analysis = await _analysis;
    if (!mounted) return;
    setState(() => _openingStudio = false);
    final tone = analysis?.tone, thumbnail = analysis?.thumbnail;
    if (analysis == null || tone == null || thumbnail == null) {
      _showSnack(S.get('create.unreadable'));
      return;
    }
    await Navigator.of(context).push<ToneStudioResult>(
      MaterialPageRoute(
        builder: (_) => ToneStudioPage(
          tone: tone,
          referencePaths: analysis.readablePaths,
          samples: analysis.samples,
          saveLabel: S.get('create.btn_make'),
          onDone: (result) async {
            await _makeFilter(
              request: ToneFilterRequest(
                tone: result.tone,
                mix: result.mix,
                roles: result.roles,
                thumbnail: thumbnail,
                skippedReferences: analysis.unreadableCount,
              ),
              preview: result.preview,
            );
            // 저장했으면 이 화면까지 함께 닫혀 있다. 아니면 이어서 맞춘다.
            return false;
          },
        ),
      ),
    );
  }

  Future<void> _next() async {
    if (_mode == _CreateFilterMode.style) return _openToneStudio();
    await _makeFilter();
  }

  /// 필터를 만들고 이름을 지어 저장하는 화면을 연다. 저장하면 필터를 들고 돌아간다.
  ///
  /// [request]가 없으면 보정 전과 후의 사진으로 만든다.
  Future<void> _makeFilter({
    ToneFilterRequest? request,
    Uint8List? preview,
  }) async {
    final mine = ModalRoute.of(context);
    await _adService?.show(FullScreenAdTrigger.createFilter);
    if (!mounted) return;
    hapticMedium();
    final saved = await Navigator.of(context).push<FilterPreset>(
      MaterialPageRoute(
        builder: (_) => FilterMakingPage(
          photoPaths: request != null
              ? _styleImagePaths
              : [_beforeImagePath!, _afterImagePath!],
          palette: _palette,
          sample: _sample(request, preview),
          suggestedName: _cameraLook?.label ??
              _suggestName(_tags, localeNotifier.value.languageCode),
          againLabel: S
              .get(request != null ? 'create.again_tone' : 'create.btn_repick'),
          saveLabel:
              S.get(widget.returnFilter ? 'create.save_apply' : 'common.save'),
          make: (making) => _make(making, request, preview),
          onCancel: _generator.cancel,
          save: (made, name) async {
            final preset = made.preset.copyWith(name: name);
            await _commitTransaction.save(preset,
                previewPath: made.previewPath);
            return preset;
          },
          discard: (made) => _commitTransaction.rollback(made.preset,
              previewPath: made.previewPath),
        ),
      ),
    );
    if (saved == null || !mounted) return;
    Navigator.of(context).popUntil((route) => route == mine);
    _showSnack(S.get('create.saved').replaceAll('{name}', saved.name));
    Navigator.of(context).pop(saved);
  }

  /// 필터를 입혀 볼 사진. [_make]에서 결과를 만드는 사진과 같아야 한다.
  ImageProvider _sample(ToneFilterRequest? request, Uint8List? preview) {
    if (request == null) return ToneBloom.picture(_beforeImagePath!);
    if (preview != null) return MemoryImage(preview);
    return const AssetImage(kTonePreviewAsset);
  }

  Future<MadeFilter> _make(
    FilterMaking making,
    ToneFilterRequest? request,
    Uint8List? preview,
  ) async {
    Map<String, dynamic>? generated;
    try {
      final base = await getApplicationDocumentsDirectory();
      void onProgress(String stage, double progress) => making.report(
          _stageLabel(stage, localeNotifier.value.languageCode), progress);
      onProgress(request != null ? 'lut_build' : 'pair_loading', 0.05);
      final result = generated = request != null
          ? await _generator.generateStyle(
              request,
              basePath: base.path,
              onProgress: onProgress,
            )
          : await _generator.generatePair(
              _beforeImagePath!,
              _afterImagePath!,
              basePath: base.path,
              onProgress: onProgress,
            );
      if (making.cancelled) throw const CreateFilterCancelledException();

      final now = DateTime.now();
      final recipe = result['filterRecipe'];
      final preset = FilterPreset(
        id: result['presetId'] as String,
        name: '',
        type: FilterPresetType.custom,
        lutPath: result['lutPath'] as String,
        params: AdjustParams.fromJson(
            result['defaultParams'] as Map<String, dynamic>),
        defaultIntensity:
            (result['defaultIntensity'] as num?)?.toDouble() ?? 0.8,
        thumbnailPath: result['thumbnailPath'] as String,
        createdAt: now,
        updatedAt: now,
        recipe: recipe is Map
            ? FilterRecipe.fromJson(Map<String, dynamic>.from(recipe))
            : FilterRecipe.legacy(hasLut: true, presetType: 'custom'),
      );
      final source = request == null
          ? _beforeImagePath!
          : await writePreviewSample(preview);
      return MadeFilter(
        preset: preset,
        sourcePath: source,
        previewPath: await _commitTransaction.preview(
          preset: preset,
          sourcePath: source,
          isCancelled: () => making.cancelled,
        ),
        note: _guidance(result, pair: request == null),
      );
    } catch (error, stackTrace) {
      if (generated != null) await _cleanupUncommittedResult(generated);
      final cancelled =
          error is CreateFilterCancelledException || making.cancelled;
      if (!cancelled) {
        ErrorLogger.log('Filter making failed', error.runtimeType, stackTrace);
      }
      if (mounted) {
        _showSnack(S.get(cancelled
            ? 'create.cancelled'
            : error is CreateFilterPreviewException
                ? 'create.preview_failed'
                : 'create.error'));
      }
      rethrow;
    }
  }

  Future<void> _cleanupUncommittedResult(Map<String, dynamic> result) async {
    final lutPath = result['lutPath'] as String?;
    if (lutPath == null) return;
    try {
      final directory = File(lutPath).parent;
      if (await directory.exists()) await directory.delete(recursive: true);
    } catch (error, stackTrace) {
      ErrorLogger.log(
        'Uncommitted generated-filter cleanup failed',
        error.runtimeType,
        stackTrace,
      );
    }
  }

  /// 결과가 기대와 다를 수 있을 때만 까닭과 해 볼 일을 적는다.
  String? _guidance(Map<String, dynamic> result, {required bool pair}) {
    Map<String, dynamic> map(Object? value) =>
        value is Map ? Map<String, dynamic>.from(value) : const {};
    if (!pair) {
      final outliers =
          (map(result['referenceFusion'])['outlierReferenceCount'] as num?)
                  ?.toInt() ??
              0;
      return outliers == 0
          ? null
          : S.get('create.note_outlier').replaceAll('{n}', '$outliers');
    }
    final report = map(result['fitReport']);
    final rmse = (map(report['fitMetrics'])['lutRMSE'] as num?)?.toDouble();
    return report['fallbackReason'] != null || (rmse ?? 0) > 0.04
        ? S.get('create.note_pair')
        : null;
  }

  void _showSnack(String msg) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<Locale>(
      valueListenable: localeNotifier,
      builder: (_, __, ___) => _buildScaffold(context),
    );
  }

  Widget _buildScaffold(BuildContext context) {
    final isPairMode = _mode == _CreateFilterMode.pair;
    final stagePaths = isPairMode
        ? [
            if (_beforeImagePath != null) _beforeImagePath!,
            if (_afterImagePath != null) _afterImagePath!,
          ]
        : _styleImagePaths;
    // 사진을 고르기 전에는 이름이나 톤을 정할 수 없다. 고르기만 남겨 둔다.
    final showControls = isPairMode
        ? _beforeImagePath != null && _afterImagePath != null
        : stagePaths.isNotEmpty;
    final selectedRecentAssetIds = <String>[];
    for (final path in stagePaths) {
      for (final entry in _resolvedRecentPhotoPaths.entries) {
        if (entry.value == path) {
          selectedRecentAssetIds.add(entry.key);
          break;
        }
      }
    }
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          icon: Icon(backIcon(), semanticLabel: S.get('editor.go_back')),
          onPressed: context.pop,
        ),
        title: Text(S.get('create.heading')),
      ),
      body: Stack(
        children: [
          Column(
            children: [
              Expanded(
                child: SingleChildScrollView(
                  controller: _scroll,
                  padding: EdgeInsets.fromLTRB(
                    20,
                    8,
                    20,
                    !showControls
                        ? safeBottom(context) + 32
                        : _analysisState == _AnalysisState.none
                            ? 200
                            : 310,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SegmentBar(
                        key: const ValueKey('create-filter-mode-toggle'),
                        value: _mode,
                        items: [
                          (_CreateFilterMode.style, S.get('create.mode_style')),
                          (_CreateFilterMode.pair, S.get('create.mode_pair')),
                        ],
                        onChanged: _setMode,
                      ),
                      const SizedBox(height: 16),
                      Text(
                        keepWords(
                          S.get(
                            isPairMode
                                ? 'create.subheading_pair'
                                : 'create.subheading',
                          ),
                        ),
                        style: const TextStyle(
                          fontSize: 17,
                          height: 1.4,
                          color: AppColors.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 16),
                      if (isPairMode)
                        _PairImageStage(
                          beforePath: _beforeImagePath,
                          afterPath: _afterImagePath,
                          activeSlot: _activePairSlot,
                          onSelectSlot: _selectPairSlot,
                          onClearSlot: _clearPairSlot,
                          onPickImage: _pickReferenceImage,
                        )
                      else
                        _ImageStage(
                          imagePaths: stagePaths,
                          onAdd: _pickReferenceImage,
                          onRemove: _removeReference,
                        ),
                      const SizedBox(height: 18),
                      _RecentPhotoStrip(
                        items: _recentPhotos,
                        loading: _loadingRecentPhotos,
                        loadingMore: _loadingMoreRecentPhotos,
                        state: _recentPhotoState,
                        hasMore: _hasMoreRecentPhotos,
                        unavailableCount: _unavailableRecentPhotoCount,
                        selectedAssetIds: selectedRecentAssetIds,
                        resolvingAssetIds: _resolvingRecentPhotoIds,
                        onSelect: _selectRecentPhoto,
                        onRetry: _loadRecentPhotos,
                        onLoadMore: () => _loadRecentPhotos(reset: false),
                        onOpenPicker: _pickReferenceImage,
                        onAllow: _allowPhotos,
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          if (showControls)
            Align(
              alignment: Alignment.bottomCenter,
              child: _ControlPanel(
                palette: _palette,
                tags: _tags,
                cameraLook: _cameraLook,
                analysisState: _analysisState,
                outlierCount: _outlierCount,
                unreadableCount: _unreadableCount,
                nextLabel: S.get(
                  _openingStudio
                      ? 'create.analyzing'
                      : isPairMode
                          ? 'create.btn_make'
                          : 'tone.open',
                ),
                pickLabel:
                    S.get(isPairMode ? 'create.btn_repick' : 'create.btn_add'),
                onPick: _pickReferenceImage,
                onNext: _openingStudio ? null : _next,
              ),
            ),
        ],
      ),
    );
  }
}

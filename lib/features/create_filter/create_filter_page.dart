import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:go_router/go_router.dart';
import '../../core/l10n/app_locale.dart';
import '../../core/l10n/strings.dart';
import '../../core/error/error_handler.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_motion.dart';
import '../../core/utils/platform_utils.dart';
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
import '../editor/utils/open_photo.dart';
import 'create_filter_reference_analyzer.dart';
import 'create_filter_services.dart';
import 'tone_studio_page.dart';

part 'create_filter_result_widgets.dart';
part 'create_filter_stage_widgets.dart';
part 'create_filter_tone_text.dart';

const bool kPhotoFilterGenerationEnabled = true;
const bool kPhotoFilterGenerationIsBeta = true;

enum _CreateFilterMode { style, pair }

enum _PairSlot { before, after }

class CreateFilterPage extends StatefulWidget {
  final CreateFilterGenerator? generator;
  final RecentPhotoSource? recentPhotoSource;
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
  bool _generating = false;
  double _progress = 0.0;
  String _stageMsg = '';
  List<Color> _palette = [];
  List<ToneTag> _tags = [];
  CameraLook? _cameraLook;
  int _outlierCount = 0;
  int _unreadableCount = 0;
  _AnalysisState _analysisState = _AnalysisState.none;
  Future<CreateFilterReferenceAnalysis?>? _analysis;
  bool _openingStudio = false;
  String _suggestedName = '';

  final _nameCtrl = TextEditingController();
  final _scroll = ScrollController();
  FullScreenAdService? _adService;
  late final CreateFilterGenerator _generator;
  late final RecentPhotoSource _recentPhotoSource;
  late final FilterRepository _repository;
  late final CreateFilterReferenceAnalyzer _referenceAnalyzer;
  late final CreateFilterCommitTransaction _commitTransaction;
  bool _cancelRequested = false;
  int _generationRunId = 0;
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
  }

  Future<void> _loadServices() async {
    final flags = await FeatureFlagsService.create();
    if (mounted) setState(() => _adService = FullScreenAdService(flags));
  }

  @override
  void dispose() {
    _analysisRunId++;
    _nameCtrl.dispose();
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

  Future<void> _loadRecentPhotos({bool reset = true}) async {
    if (reset) {
      setState(() {
        _loadingRecentPhotos = true;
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
    if (_generating || _resolvingRecentPhotoIds.contains(item.assetId)) return;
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
    if (_generating) return;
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
      setState(() {
        _styleImagePaths = selected;
        _analyzeStyles(selected);
      });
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
      final xFiles =
          await ImagePicker().pickMultiImage(limit: kMaxReferencePhotos);
      if (xFiles.isEmpty || !mounted) return;

      final selectedPaths =
          xFiles.take(kMaxReferencePhotos).map((x) => x.path).toList();
      setState(() {
        _styleImagePaths = selectedPaths;
        _resolvedRecentPhotoPaths.clear();
        _analyzeStyles(selectedPaths);
      });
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

  void _selectPairSlot(_PairSlot slot) {
    if (_generating) return;
    setState(() => _activePairSlot = slot);
  }

  void _clearPairSlot(_PairSlot slot) {
    if (_generating) return;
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
    if (_analysisState == _AnalysisState.failed) return analysis;
    // 사진을 더하면 톤이 달라진다. 직접 지은 이름이 아니면 제안도 따라 바꾼다.
    if (_nameCtrl.text.isEmpty || _nameCtrl.text == _suggestedName) {
      _suggestedName = _cameraLook?.label ??
          _suggestName(_tags, localeNotifier.value.languageCode);
      _nameCtrl.text = _suggestedName;
    }
    return analysis;
  }

  /// 톤을 얼마나 담을지 정하는 화면을 연다. 그만두면 null이다.
  Future<(ToneFilterRequest, String?)?> _openToneStudio() async {
    setState(() => _openingStudio = true);
    final analysis = await _analysis;
    if (!mounted) return null;
    setState(() => _openingStudio = false);
    final tone = analysis?.tone, thumbnail = analysis?.thumbnail;
    if (analysis == null || tone == null || thumbnail == null) {
      _showSnack(S.get('create.unreadable'));
      return null;
    }
    // 참조 사진에는 이미 톤이 들어 있어, 입혀 볼 사진에 섞이면 두 번 입힌 결과가 보인다.
    final others = [
      for (final photo in _recentPhotos)
        if (!_styleImagePaths
            .contains(_resolvedRecentPhotoPaths[photo.assetId]))
          photo,
    ];
    final result = await Navigator.of(context).push<ToneStudioResult>(
      MaterialPageRoute(
        builder: (_) => ToneStudioPage(
          tone: tone,
          referencePaths: analysis.readablePaths,
          samples: analysis.samples,
          recentPhotos: others,
          resolvePhoto: _recentPhotoSource.resolveOriginalPath,
        ),
      ),
    );
    if (result == null) return null;
    return (
      ToneFilterRequest(
        tone: result.tone,
        mix: result.mix,
        roles: result.roles,
        thumbnail: thumbnail,
        skippedReferences: analysis.unreadableCount,
      ),
      result.previewPath,
    );
  }

  Future<void> _generate() async {
    if (_mode == _CreateFilterMode.style && _styleImagePaths.isEmpty) {
      _showSnack(S.get('create.need_image'));
      return;
    }
    if (_mode == _CreateFilterMode.pair &&
        (_beforeImagePath == null || _afterImagePath == null)) {
      _showSnack(S.get('create.need_pair'));
      return;
    }
    final name = _nameCtrl.text.trim();
    if (name.isEmpty) {
      _showSnack(S.get('create.need_name'));
      return;
    }
    if (!kPhotoFilterGenerationEnabled) {
      _showSnack(S.get('create.deferred'));
      return;
    }

    ToneFilterRequest? request;
    String? myPhotoPath;
    if (_mode == _CreateFilterMode.style) {
      final studio = await _openToneStudio();
      if (studio == null || !mounted) return;
      (request, myPhotoPath) = studio;
    }

    if (_adService != null) {
      await _adService!.show(FullScreenAdTrigger.createFilter);
    }

    setState(() {
      _generating = true;
      _cancelRequested = false;
      _progress = 0.05;
      _stageMsg = _stageLabel(
        request != null ? 'lut_build' : 'pair_loading',
        localeNotifier.value.languageCode,
      );
    });
    hapticHeavy();

    final runId = ++_generationRunId;
    Map<String, dynamic>? generatedResult;
    FilterPreset? pendingPreset;
    var committed = false;
    var commitTransactionStarted = false;

    try {
      final base = await getApplicationDocumentsDirectory();
      void onProgress(String stage, double progress) {
        if (!mounted || runId != _generationRunId || _cancelRequested) return;
        setState(() {
          _progress = progress;
          _stageMsg = _stageLabel(
            stage,
            localeNotifier.value.languageCode,
          );
        });
      }

      final result = request != null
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
      generatedResult = result;
      if (!mounted || _cancelRequested || runId != _generationRunId) {
        throw const CreateFilterCancelledException();
      }

      setState(() => _progress = 1.0);

      final fusion = result['referenceFusion'];
      final fusionInfo = fusion is Map
          ? Map<String, dynamic>.from(fusion)
          : const <String, dynamic>{};
      final outlierReferenceCount =
          (fusionInfo['outlierReferenceCount'] as num?)?.toInt() ?? 0;
      final fitReport = result['fitReport'];
      final fitInfo = fitReport is Map
          ? Map<String, dynamic>.from(fitReport)
          : const <String, dynamic>{};
      final referenceGuidance = _buildReferenceGuidance(
        fitInfo: fitInfo,
        mode: _mode,
        outlierReferenceCount: outlierReferenceCount,
      );

      final now = DateTime.now();
      final defaultParamsMap = result['defaultParams'] as Map<String, dynamic>;
      final recipeJson = result['filterRecipe'];
      final recipe = recipeJson is Map
          ? FilterRecipe.fromJson(Map<String, dynamic>.from(recipeJson))
          : FilterRecipe.legacy(hasLut: true, presetType: 'custom');
      final preset = FilterPreset(
        id: result['presetId'] as String,
        name: name,
        type: FilterPresetType.custom,
        lutPath: result['lutPath'] as String,
        params: AdjustParams.fromJson(defaultParamsMap),
        defaultIntensity:
            (result['defaultIntensity'] as num?)?.toDouble() ?? 0.8,
        thumbnailPath: result['thumbnailPath'] as String,
        createdAt: now,
        updatedAt: now,
        recipe: recipe,
      );
      pendingPreset = preset;

      final previewSourcePath = _mode == _CreateFilterMode.pair
          ? _beforeImagePath
          : myPhotoPath ?? await _samplePhotoPath();
      commitTransactionStarted = true;
      final committedResult = await _commitTransaction.commit(
        preset: preset,
        sourcePath: previewSourcePath,
        isCancelled: () =>
            !mounted || _cancelRequested || runId != _generationRunId,
      );
      committed = true;
      hapticMedium();

      if (mounted) {
        _showSuccessSheet(
          preset,
          sourcePath: previewSourcePath,
          sampleAfterPath: committedResult.previewPath,
          referenceGuidance: referenceGuidance,
        );
      }
    } catch (e) {
      if (!committed && pendingPreset != null && !commitTransactionStarted) {
        await _commitTransaction.rollback(pendingPreset);
      } else if (!committed && generatedResult != null) {
        await _cleanupUncommittedResult(generatedResult);
      }
      if (mounted) {
        if (e is CreateFilterCancelledException || _cancelRequested) {
          _showSnack(localeNotifier.value.languageCode == 'en'
              ? 'Filter creation cancelled.'
              : '필터 생성을 취소했어요.');
        } else if (e is CreateFilterPreviewException) {
          _showSnack(localeNotifier.value.languageCode == 'en'
              ? 'The preview failed, so the filter was not saved.'
              : '미리보기를 만들지 못해 필터를 저장하지 않았어요.');
        } else {
          _showSnack(S.get('create.error'));
        }
      }
    } finally {
      if (mounted && runId == _generationRunId) {
        setState(() => _generating = false);
      }
    }
  }

  /// 참조 사진에는 이미 톤이 들어 있어 미리보기로 쓰면 두 번 입힌 결과가 보인다.
  /// 앱에 들어 있는 무보정 사진에 입혀 보여 준다.
  Future<String> _samplePhotoPath() async {
    final data = await rootBundle.load(kTonePreviewAsset);
    final file =
        File('${(await getTemporaryDirectory()).path}/filter_sample.jpg');
    await file.writeAsBytes(
      data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
      flush: true,
    );
    return file.path;
  }

  Future<void> _cancelGeneration() async {
    if (!_generating || _cancelRequested) return;
    setState(() {
      _cancelRequested = true;
      _stageMsg = localeNotifier.value.languageCode == 'en'
          ? 'Cancelling...'
          : '취소하는 중...';
    });
    await _generator.cancel();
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

  String? _buildReferenceGuidance({
    required Map<String, dynamic> fitInfo,
    required _CreateFilterMode mode,
    required int outlierReferenceCount,
  }) {
    final isEnglish = localeNotifier.value.languageCode == 'en';
    if (mode == _CreateFilterMode.style) {
      if (outlierReferenceCount == 0) return null;
      return isEnglish
          ? '$outlierReferenceCount reference photo(s) had a different tone and were counted less. Choose photos with a similar mood for a closer match.'
          : '참조 사진 $outlierReferenceCount장은 톤이 달라 적게 반영했어요. 분위기가 비슷한 사진으로 다시 고르면 더 정확해집니다.';
    }

    final fitMetrics = fitInfo['fitMetrics'];
    final fitInfoMap = fitMetrics is Map
        ? Map<String, dynamic>.from(fitMetrics)
        : const <String, dynamic>{};
    final lutRmse = (fitInfoMap['lutRMSE'] as num?)?.toDouble() ?? 0.0;
    final fallbackReason = fitInfo['fallbackReason'] as String?;
    final needsGuidance = fallbackReason != null || lutRmse > 0.04;
    if (!needsGuidance) return null;
    return isEnglish
        ? 'The before/after pair was only a rough fit. Try a closer crop, fewer local edits, or more consistent exposure.'
        : '보정 전·후 사진의 차이가 거칠게만 맞아서 필터를 보수적으로 만들었어요. 더 비슷한 구도, 더 적은 부분 보정, 비슷한 노출의 사진으로 다시 시도해 보세요.';
  }

  void _showSnack(String msg) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg),
        backgroundColor: AppColors.oceanFoam,
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  void _showSuccessSheet(
    FilterPreset preset, {
    String? sourcePath,
    String? sampleAfterPath,
    String? referenceGuidance,
  }) {
    showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _SuccessSheet(
        preset: preset,
        sourcePath: sourcePath,
        sampleAfterPath: sampleAfterPath,
        referenceGuidance: referenceGuidance,
        editLabel: S.get(
          widget.returnFilter ? 'editor.apply_here' : 'create.btn_edit_now',
        ),
        onReselect: referenceGuidance == null
            ? null
            : () => Navigator.of(context).pop('reselect'),
        onEditNow: () async {
          Navigator.of(context).pop('apply');
        },
      ),
    ).then((action) async {
      try {
        if (!mounted) return;
        if (action == 'reselect') return;
        if (action == 'apply') {
          if (widget.returnFilter) {
            context.pop(preset);
            return;
          }
          await pickPhotoAndEdit(context, presetId: preset.id, replace: true);
          return;
        }
        context.pop();
      } finally {
        await CreateFilterCommitTransaction.deleteFileIfPresent(
          sampleAfterPath,
        );
      }
    });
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
    final showControls = _generating ||
        (isPairMode
            ? _beforeImagePath != null && _afterImagePath != null
            : stagePaths.isNotEmpty);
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
      backgroundColor: AppColors.mintMist,
      body: Stack(
        children: [
          const Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [
                    AppColors.mintMist,
                    AppColors.mintSoft,
                    AppColors.mintMist,
                  ],
                  stops: [0, 0.58, 1],
                ),
              ),
            ),
          ),
          Positioned(
            top: 80,
            right: -90,
            child: IgnorePointer(
              child: Container(
                width: 250,
                height: 250,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: AppColors.accentOnDark.withValues(alpha: 0.22),
                  boxShadow: const [
                    BoxShadow(
                      color: Color(0x338FDDA8),
                      blurRadius: 80,
                      spreadRadius: 25,
                    ),
                  ],
                ),
              ),
            ),
          ),
          Positioned(
            top: 420,
            left: -110,
            child: IgnorePointer(
              child: Container(
                width: 240,
                height: 240,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: AppColors.accentGlow.withValues(alpha: 0.3),
                  boxShadow: const [
                    BoxShadow(
                      color: Color(0x4DC9EBD2),
                      blurRadius: 70,
                      spreadRadius: 22,
                    ),
                  ],
                ),
              ),
            ),
          ),
          Column(
            children: [
              _Header(onBack: context.pop),
              Expanded(
                child: SingleChildScrollView(
                  controller: _scroll,
                  padding: EdgeInsets.fromLTRB(
                    24,
                    8,
                    24,
                    !showControls
                        ? safeBottom(context) + 32
                        : _analysisState == _AnalysisState.none
                            ? 280
                            : 390,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _ModeToggle(
                        mode: _mode,
                        onChanged: _setMode,
                      ),
                      const SizedBox(height: 12),
                      Text(
                        isPairMode
                            ? S.get('create.heading_pair')
                            : S.get('create.heading'),
                        style: const TextStyle(
                          fontFamily: 'Domine',
                          fontSize: 28,
                          fontWeight: FontWeight.w700,
                          color: AppColors.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        isPairMode
                            ? S.get('create.subheading_pair')
                            : S.get('create.subheading'),
                        style: const TextStyle(
                          fontSize: 15,
                          height: 1.5,
                          color: AppColors.textSecondary,
                        ),
                      ),
                      const SizedBox(height: 20),
                      if (isPairMode)
                        _PairImageStage(
                          beforePath: _beforeImagePath,
                          afterPath: _afterImagePath,
                          activeSlot: _activePairSlot,
                          generating: _generating,
                          onSelectSlot: _selectPairSlot,
                          onClearSlot: _clearPairSlot,
                          onPickImage: _pickReferenceImage,
                        )
                      else
                        _ImageStage(
                          imagePaths: stagePaths,
                          recentPhotos: _recentPhotos,
                          generating: _generating,
                          pairMode: false,
                          onTap: _pickReferenceImage,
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
                nameCtrl: _nameCtrl,
                generating: _generating,
                progress: _progress,
                stageMsg: _stageMsg,
                palette: _palette,
                tags: _tags,
                cameraLook: _cameraLook,
                analysisState: _analysisState,
                outlierCount: _outlierCount,
                unreadableCount: _unreadableCount,
                createLabel: S.get(
                  _openingStudio
                      ? 'create.analyzing'
                      : isPairMode
                          ? 'create.btn_save'
                          : 'tone.open',
                ),
                pickLabel: S.get('create.btn_repick'),
                onPick: _pickReferenceImage,
                onGenerate: _openingStudio ? null : _generate,
                onCancel: _cancelGeneration,
              ),
            ),
        ],
      ),
    );
  }
}

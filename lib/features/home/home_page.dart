import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../../core/l10n/app_locale.dart';
import '../../core/l10n/keep_words.dart';
import '../../core/l10n/strings.dart';
import '../../core/error/error_handler.dart';
import '../../core/remote_config/remote_config.dart';
import '../../core/theme/app_colors.dart';
import '../../core/utils/platform_utils.dart';
import '../../core/widgets/filter_tile.dart';
import '../../core/widgets/pressable.dart';
import '../../data/repositories/filter_repository_impl.dart';
import '../../domain/models/filter_preset.dart';
import '../../monetization/banner_ad_widget.dart';
import '../../monetization/feature_flags_service.dart';
import '../create_filter/create_filter_page.dart'
    show kPhotoFilterGenerationEnabled;
import '../editor/editor_draft_store.dart';
import '../editor/utils/open_photo.dart';

/// 첫 화면. 할 수 있는 일 세 가지와 필터가 스크롤 없이 한눈에 들어온다.
///
/// 무엇을 누르든 다음 화면은 사진 고르기이거나 편집이다. 설명만 하는 칸은 없다.
class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  FeatureFlagsService? _flags;
  final _drafts = EditorDraftStore();
  EditorDraftSummary? _resumable;
  List<FilterPreset> _ownFilters = const [];

  @override
  void initState() {
    super.initState();
    _loadFlags();
    _loadResumable();
    _loadOwnFilters();
    EditorDraftStore.closed.addListener(_refresh);
  }

  @override
  void dispose() {
    EditorDraftStore.closed.removeListener(_refresh);
    super.dispose();
  }

  /// 편집 화면을 닫으면 이어서 할 편집과 그 사이 만든 필터를 다시 읽는다.
  void _refresh() {
    _loadResumable();
    _loadOwnFilters();
  }

  Future<void> _loadOwnFilters() async {
    try {
      final presets = await FilterRepositoryImpl().getCustomPresets();
      if (mounted) setState(() => _ownFilters = presets);
    } catch (error, stackTrace) {
      // 내 필터를 못 읽어도 기본 필터로 시작할 수 있다.
      ErrorLogger.log(
          'Home filters unavailable', error.runtimeType, stackTrace);
    }
  }

  Future<void> _loadResumable() async {
    try {
      final summary = await _drafts.latestUnfinished();
      if (mounted) setState(() => _resumable = summary);
    } on EditorDraftStorageException catch (error, stackTrace) {
      ErrorLogger.log('Unfinished edit unavailable', error, stackTrace);
    }
  }

  void _resumeEditing(EditorDraftSummary summary) {
    hapticMedium();
    context.pushNamed(
      'editor',
      extra: <String, String?>{
        'imagePath': summary.imagePath,
        'presetId': summary.initialPresetId,
      },
    );
  }

  Future<void> _dismissResumable(EditorDraftSummary summary) async {
    setState(() => _resumable = null);
    try {
      await _drafts.remove(summary.imagePath);
    } on EditorDraftStorageException catch (error, stackTrace) {
      ErrorLogger.log(
          'Unfinished edit could not be removed', error, stackTrace);
    }
  }

  Future<void> _loadFlags() async {
    try {
      final flags = await FeatureFlagsService.create();
      if (mounted) setState(() => _flags = flags);
    } catch (error, stackTrace) {
      // 플래그 로드 실패 시 기본값(광고 비활성) 유지
      ErrorLogger.log(
        'Home feature flags unavailable; using safe defaults',
        error.runtimeType,
        stackTrace,
      );
    }
  }

  Future<void> _openToneImport() async {
    hapticMedium();
    await context.pushNamed('createFilter');
    await _loadOwnFilters();
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<Locale>(
      valueListenable: localeNotifier,
      builder: (_, __, ___) => _buildScaffold(context),
    );
  }

  Widget _buildScaffold(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.cloudPure,
      body: Column(
        children: [
          Expanded(
            child: CustomScrollView(
              slivers: [
                _buildAppBar(),
                SliverToBoxAdapter(child: _buildActions()),
                SliverToBoxAdapter(child: _buildFilters()),
                SliverToBoxAdapter(
                  child: SizedBox(height: safeBottom(context) + 104),
                ),
              ],
            ),
          ),
          if (_flags != null) BannerAdWidget(flags: _flags!),
        ],
      ),
    );
  }

  Widget _buildAppBar() {
    return SliverAppBar(
      pinned: true,
      backgroundColor: AppColors.cloudPure.withValues(alpha: 0.94),
      surfaceTintColor: Colors.transparent,
      title: const Row(
        children: [
          Icon(
            Icons.auto_awesome_rounded,
            color: AppColors.oceanFoam,
            size: 26,
          ),
          SizedBox(width: 10),
          Text(
            'Memoria',
            style: TextStyle(
              fontFamily: 'Domine',
              fontSize: 26,
              fontWeight: FontWeight.w700,
              color: AppColors.oceanFoam,
            ),
          ),
        ],
      ),
      actions: [
        Padding(
          padding: const EdgeInsets.only(right: 16),
          child: IconButton.filledTonal(
            style: IconButton.styleFrom(
              backgroundColor: AppColors.cloudVeil,
              foregroundColor: AppColors.oceanFoam,
            ),
            tooltip: S.get('home.settings'),
            icon: const Icon(Icons.settings_outlined),
            onPressed: () => context.pushNamed('settings'),
          ),
        ),
      ],
    );
  }

  Widget _buildActions() {
    final summary = _resumable;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _StartCard(onTap: () => pickPhotoAndEdit(context)),
          if (summary != null) ...[
            const SizedBox(height: 12),
            _ResumeCard(
              summary: summary,
              onTap: () => _resumeEditing(summary),
              onDismiss: () => unawaited(_dismissResumable(summary)),
            ),
          ],
          const SizedBox(height: 12),
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (kPhotoFilterGenerationEnabled)
                  Expanded(
                    child: _ActionCard(
                      icon: Icons.colorize_rounded,
                      title: S.get('home.tone'),
                      body: S.get('home.tone_body'),
                      onTap: _openToneImport,
                    ),
                  ),
                if (!RemoteConfigService.instance.current.batchDisabled) ...[
                  const SizedBox(width: 12),
                  Expanded(
                    child: _ActionCard(
                      icon: Icons.photo_library_outlined,
                      title: S.get('home.batch'),
                      body: S.get('home.batch_body'),
                      onTap: () {
                        hapticMedium();
                        context.pushNamed('batchApply', extra: true);
                      },
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// 필터를 먼저 고르고 사진을 고르는 길. 내가 만든 필터가 앞에 온다.
  Widget _buildFilters() {
    final presets = [
      ..._ownFilters,
      ...BuiltinPresets.all.where((preset) => preset.id != 'original'),
    ];
    const tile = 92.0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 20, 8, 0),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  S.get('home.filters'),
                  style: const TextStyle(
                    fontFamily: 'Domine',
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textPrimary,
                  ),
                ),
              ),
              TextButton(
                onPressed: () => context.go('/filters'),
                child: Text(S.get('home.filters_all')),
              ),
            ],
          ),
        ),
        SizedBox(
          height: FilterTile.heightFor(context, tile),
          child: ListView.separated(
            key: const ValueKey('home-filters'),
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 20),
            itemCount: presets.length,
            separatorBuilder: (_, __) => const SizedBox(width: 10),
            itemBuilder: (context, index) => SizedBox(
              width: tile,
              child: FilterTile(
                preset: presets[index],
                onTap: () =>
                    pickPhotoAndEdit(context, presetId: presets[index].id),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// 사진을 골라 편집을 시작하는 가장 큰 칸.
class _StartCard extends StatelessWidget {
  final VoidCallback onTap;

  const _StartCard({required this.onTap});

  @override
  Widget build(BuildContext context) {
    // 작은 휴대폰에서도 아래의 필터까지 첫 화면에 들어오게 높이를 맞춘다.
    final height = (MediaQuery.sizeOf(context).height * 0.275).clamp(168, 240);
    return Pressable(
      key: const ValueKey('home-start'),
      label: S.get('home.start'),
      onTap: onTap,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(28),
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: height.toDouble()),
          child: Stack(
            alignment: Alignment.bottomLeft,
            children: [
              Positioned.fill(
                child: Image.asset(
                  'assets/images/summer_sapporo.jpg',
                  fit: BoxFit.cover,
                  errorBuilder: (_, __, ___) =>
                      const ColoredBox(color: AppColors.oceanTeal),
                ),
              ),
              const Positioned.fill(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      stops: [0.3, 1],
                      colors: [Color(0x00032111), Color(0xE6032111)],
                    ),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(22, 64, 18, 20),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            S.get('home.start'),
                            style: const TextStyle(
                              fontFamily: 'Domine',
                              fontSize: 30,
                              height: 1.2,
                              fontWeight: FontWeight.w700,
                              color: AppColors.cloudWhite,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            keepWords(S.get('home.start_body')),
                            style: const TextStyle(
                              fontSize: 14,
                              height: 1.4,
                              color: AppColors.cloudWhite,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 12),
                    Container(
                      width: 52,
                      height: 52,
                      decoration: const BoxDecoration(
                        color: AppColors.cloudWhite,
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(
                        Icons.add_photo_alternate_rounded,
                        size: 26,
                        color: AppColors.oceanFoam,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 아이콘과 이름, 한 줄 설명으로 된 작은 칸.
class _ActionCard extends StatelessWidget {
  final IconData icon;
  final String title;
  final String body;
  final VoidCallback onTap;

  const _ActionCard({
    required this.icon,
    required this.title,
    required this.body,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Pressable(
      label: title,
      value: body,
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: AppColors.mintSoft,
          borderRadius: BorderRadius.circular(22),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, color: AppColors.oceanFoam, size: 26),
            const SizedBox(height: 12),
            Text(
              title,
              style: const TextStyle(
                fontSize: 16,
                height: 1.3,
                fontWeight: FontWeight.w700,
                color: AppColors.textPrimary,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              keepWords(body),
              style: const TextStyle(
                fontSize: 13,
                height: 1.4,
                color: AppColors.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 저장하지 않고 나온 편집으로 바로 돌아가는 줄.
class _ResumeCard extends StatelessWidget {
  final EditorDraftSummary summary;
  final VoidCallback onTap;
  final VoidCallback onDismiss;

  const _ResumeCard({
    required this.summary,
    required this.onTap,
    required this.onDismiss,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.cloudWhite,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: const BorderSide(color: AppColors.cloudVeil),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(10, 10, 4, 10),
          child: Row(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: Image.file(
                  File(summary.imagePath),
                  width: 52,
                  height: 52,
                  cacheWidth: 160,
                  fit: BoxFit.cover,
                  errorBuilder: (_, __, ___) => const SizedBox(
                    width: 52,
                    height: 52,
                    child: ColoredBox(color: AppColors.cloudVeil),
                  ),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      S.get('home.resume'),
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      S.get('home.resume_body'),
                      style: const TextStyle(
                        fontSize: 13,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: S.get('home.resume_dismiss'),
                icon: const Icon(Icons.close_rounded, size: 20),
                color: AppColors.textTertiary,
                onPressed: onDismiss,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

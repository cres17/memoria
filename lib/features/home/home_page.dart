import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../core/l10n/app_locale.dart';
import '../../core/l10n/strings.dart';
import '../../core/error/error_handler.dart';
import '../../core/remote_config/remote_config.dart';
import '../../core/services/media_permission_service.dart';
import '../../core/theme/app_colors.dart';
import '../../core/utils/platform_utils.dart';
import '../../core/widgets/before_after_wipe.dart';
import '../../core/widgets/filter_shelf.dart';
import '../../core/widgets/filter_tile.dart';
import '../../core/widgets/photo_access_row.dart';
import '../../core/widgets/pressable.dart';
import '../../data/repositories/favorites_repository.dart';
import '../../data/repositories/filter_repository_impl.dart';
import '../../domain/models/filter_preset.dart';
import '../../monetization/banner_ad_widget.dart';
import '../../monetization/feature_flags_service.dart';
import '../create_filter/create_filter_page.dart'
    show kPhotoFilterGenerationEnabled;
import '../create_filter/create_filter_services.dart';
import '../editor/editor_draft_store.dart';
import '../editor/utils/open_photo.dart';
import 'home_tone_card.dart';

/// 첫 화면. 앱이 할 수 있는 일을 칸마다 하나씩 보여 준다.
///
/// 무엇을 하는 칸인지는 글로 설명하지 않고 칸 안의 사진이 바뀌는 모습으로 보인다.
/// 무엇을 누르든 다음 화면은 사진 고르기이거나 편집이다.
class HomePage extends StatefulWidget {
  /// 최근 사진을 읽는 곳. 비우면 기기의 사진 앱에서 읽는다.
  final RecentPhotoSource? recentPhotoSource;

  final PhotoAccessGate? photoAccess;

  const HomePage({super.key, this.recentPhotoSource, this.photoAccess});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  static const _recentCount = 12;
  static const _accessRowHiddenKey = 'home_photo_access_row_hidden';

  FeatureFlagsService? _flags;
  // 홈을 여는 것만으로 권한을 묻지 않는다. 이미 허용한 사람에게만 보여 준다.
  late final _recentSource =
      widget.recentPhotoSource ?? PhotoManagerRecentPhotoSource();
  late final _photoAccess = widget.photoAccess ?? PhotoAccessGate();
  List<RecentPhotoItem> _recentPhotos = const [];
  RecentPhotoLoadState _recentState = RecentPhotoLoadState.empty;
  bool _hidesAccessRow = false;
  late final AppLifecycleListener _lifecycle;
  bool _openingRecent = false;
  final _drafts = EditorDraftStore();
  EditorDraftSummary? _resumable;
  List<FilterPreset> _ownFilters = const [];
  Set<String> _favoriteIds = const {};

  @override
  void initState() {
    super.initState();
    _loadFlags();
    _loadResumable();
    _loadOwnFilters();
    _loadRecentPhotos();
    EditorDraftStore.closed.addListener(_refresh);
    // 시스템 설정에서 사진 접근을 바꾸고 돌아올 수 있다.
    _lifecycle = AppLifecycleListener(onResume: _loadRecentPhotos);
    unawaited(_loadAccessRow());
  }

  @override
  void dispose() {
    EditorDraftStore.closed.removeListener(_refresh);
    _lifecycle.dispose();
    super.dispose();
  }

  /// 편집 화면을 닫으면 이어서 할 편집과 그 사이 만든 필터를 다시 읽는다.
  void _refresh() {
    _loadResumable();
    _loadOwnFilters();
    _loadRecentPhotos();
  }

  Future<void> _loadRecentPhotos() async {
    final page = await _recentSource.loadRecent(size: _recentCount);
    if (!mounted) return;
    setState(() {
      _recentPhotos = page.items;
      _recentState = page.state;
    });
  }

  Future<void> _loadAccessRow() async {
    final preferences = await SharedPreferences.getInstance();
    final hidden = preferences.getBool(_accessRowHiddenKey) ?? false;
    if (mounted && hidden) setState(() => _hidesAccessRow = true);
  }

  Future<void> _hideAccessRow() async {
    setState(() => _hidesAccessRow = true);
    final preferences = await SharedPreferences.getInstance();
    await preferences.setBool(_accessRowHiddenKey, true);
  }

  Future<void> _allowPhotos() async {
    hapticLight();
    await _photoAccess.allow();
    if (mounted) await _loadRecentPhotos();
  }

  /// 최근 사진은 고르기 화면을 거치지 않고 바로 편집으로 연다.
  Future<void> _openRecent(RecentPhotoItem item) async {
    if (_openingRecent) return;
    _openingRecent = true;
    hapticMedium();
    String? path;
    try {
      path = await _recentSource.resolveOriginalPath(item.assetId);
    } catch (error, stackTrace) {
      ErrorLogger.log(
          'Recent photo unavailable', error.runtimeType, stackTrace);
    } finally {
      _openingRecent = false;
    }
    if (!mounted) return;
    if (path == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(S.get('photo.pick_failed'))),
      );
      return;
    }
    context.pushNamed(
      'editor',
      extra: <String, String?>{'imagePath': path, 'presetId': null},
    );
  }

  Future<void> _loadOwnFilters() async {
    try {
      final presets = await FilterRepositoryImpl().getCustomPresets();
      final favorites = await FavoritesRepository().getFavoriteIds();
      if (!mounted) return;
      setState(() {
        _ownFilters = presets;
        _favoriteIds = favorites;
      });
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
    final made = await context.pushNamed('createFilter');
    if (!mounted) return;
    // 만든 필터는 필터 탭에서 바로 보고 이름을 고치거나 지울 수 있다.
    if (made != null) {
      return context.goNamed('filters', extra: FilterShelf.custom);
    }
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
                const SliverToBoxAdapter(child: SizedBox(height: 24)),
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
      toolbarHeight: 64,
      centerTitle: false,
      titleSpacing: 20,
      title: Image.asset(
        'assets/icons/memoria-wordmark.png',
        height: 28,
        filterQuality: FilterQuality.medium,
        semanticLabel: 'Memoria',
      ),
      actions: [
        Padding(
          padding: const EdgeInsets.only(right: 12),
          child: IconButton(
            tooltip: S.get('home.settings'),
            iconSize: 28,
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
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: _InkTile(
                    key: const ValueKey('home-start'),
                    title: S.get('home.start'),
                    picture: const Icon(
                      Icons.add_photo_alternate_outlined,
                      size: 40,
                      color: AppColors.accentOnDark,
                    ),
                    onTap: () => pickPhotoAndEdit(context),
                  ),
                ),
                if (!RemoteConfigService.instance.current.batchDisabled) ...[
                  const SizedBox(width: 10),
                  Expanded(
                    child: _InkTile(
                      title: S.get('home.batch'),
                      picture: const Icon(
                        Icons.photo_library_outlined,
                        size: 40,
                        color: AppColors.accentOnDark,
                      ),
                      onTap: () {
                        hapticMedium();
                        pickPhotoAndEdit(context);
                      },
                    ),
                  ),
                ],
              ],
            ),
          ),
          if (_recentPhotos.isNotEmpty) ...[
            const SizedBox(height: 10),
            _buildRecentPhotos(),
          ] else if (_recentState == RecentPhotoLoadState.denied &&
              !_hidesAccessRow) ...[
            const SizedBox(height: 10),
            PhotoAccessRow(
              onAllow: () => unawaited(_allowPhotos()),
              onDismiss: () => unawaited(_hideAccessRow()),
            ),
          ],
          if (summary != null) ...[
            const SizedBox(height: 10),
            _ResumeCard(
              summary: summary,
              onTap: () => _resumeEditing(summary),
              onDismiss: () => unawaited(_dismissResumable(summary)),
            ),
          ],
          if (kPhotoFilterGenerationEnabled) ...[
            const SizedBox(height: 10),
            HomeToneCard(onStart: _openToneImport),
          ],
        ],
      ),
    );
  }

  Widget _buildRecentPhotos() {
    const size = 84.0;
    final photos = _recentPhotos;
    final limited = _recentState == RecentPhotoLoadState.limited;
    return SizedBox(
      height: size,
      child: ListView.separated(
        key: const ValueKey('home-recent'),
        scrollDirection: Axis.horizontal,
        clipBehavior: Clip.none,
        itemCount: photos.length + (limited ? 1 : 0),
        separatorBuilder: (_, __) => const SizedBox(width: 8),
        itemBuilder: (context, index) => index == photos.length
            ? _buildMorePhotos(size)
            : Pressable(
                key: ValueKey('home-recent-$index'),
                label: '${S.get('home.recent_photo')} ${index + 1}',
                onTap: () => unawaited(_openRecent(_recentPhotos[index])),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: Image.memory(
                    _recentPhotos[index].thumbnailBytes,
                    width: size,
                    height: size,
                    fit: BoxFit.cover,
                    gaplessPlayback: true,
                    errorBuilder: (_, __, ___) => const ColoredBox(
                      color: AppColors.mintSoft,
                      child: SizedBox.square(dimension: size),
                    ),
                  ),
                ),
              ),
      ),
    );
  }

  /// 일부 사진만 허용했을 때 줄 끝에 붙는, 보여 줄 사진을 더 고르는 칸.
  Widget _buildMorePhotos(double size) => Pressable(
        key: const ValueKey('home-recent-more'),
        label: S.get('photo.access_more'),
        onTap: () => unawaited(_allowPhotos()),
        child: Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            color: AppColors.mintSoft,
            borderRadius: BorderRadius.circular(12),
          ),
          child: const Icon(Icons.add_rounded,
              size: 32, color: AppColors.textPrimary),
        ),
      );

  /// 필터를 먼저 고르고 사진을 고르는 길. 내가 만든 필터가 앞에 온다.
  Widget _buildFilters() {
    // 모두 늘어놓으면 너무 길어, 내 것과 어디에나 쓰는 것만 둔다. 나머지는 필터 탭에 있다.
    final all = [..._ownFilters, ...BuiltinPresets.all];
    final presets = [
      ...FilterShelf.favorites.pick(all, _favoriteIds),
      for (final shelf in [FilterShelf.custom, FilterShelf.basic])
        for (final preset in shelf.pick(all, const {}))
          if (!_favoriteIds.contains(preset.id)) preset,
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 20, 8, 4),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  S.get('home.filters'),
                  style: const TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.w800,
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
          height: _FilterCard.heightFor(context),
          child: ListView.separated(
            key: const ValueKey('home-filters'),
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 20),
            itemCount: presets.length,
            separatorBuilder: (_, __) => const SizedBox(width: 10),
            itemBuilder: (context, index) => _FilterCard(
              preset: presets[index],
              // 이웃한 칸이 차례로 움직여 눈이 따라갈 수 있게 한다.
              delay: Duration(milliseconds: 600 + 500 * (index % 4)),
              onTap: () =>
                  pickPhotoAndEdit(context, presetId: presets[index].id),
            ),
          ),
        ),
      ],
    );
  }
}

/// 로고의 필름처럼 먹색인 큰 단추. 이름 아래에 그림이나 움직이는 보기를 둔다.
class _InkTile extends StatelessWidget {
  final String title;
  final Widget picture;
  final VoidCallback onTap;

  const _InkTile({
    super.key,
    required this.title,
    required this.picture,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Pressable(
      label: title,
      onTap: onTap,
      child: Container(
        constraints: const BoxConstraints(minHeight: 112),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: AppColors.ink,
          borderRadius: BorderRadius.circular(16),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              title,
              style: const TextStyle(
                fontSize: 18,
                height: 1.3,
                fontWeight: FontWeight.w800,
                color: AppColors.cloudWhite,
              ),
            ),
            const SizedBox(height: 8),
            Align(alignment: Alignment.centerRight, child: picture),
          ],
        ),
      ),
    );
  }
}

/// 필터 하나를 입히기 전과 후로 보여 주는 칸.
class _FilterCard extends StatelessWidget {
  static const double _width = 128;
  static const double _picture = 156;
  static const _original = AssetImage('assets/images/original_thumb.jpg');

  final FilterPreset preset;
  final Duration delay;
  final VoidCallback onTap;

  const _FilterCard({
    required this.preset,
    required this.delay,
    required this.onTap,
  });

  static double heightFor(BuildContext context) =>
      _picture +
      8 +
      (MediaQuery.textScalerOf(context).scale(16) * 1.35).ceilToDouble() +
      1;

  @override
  Widget build(BuildContext context) {
    final sample = preset.thumbnailPath;
    return Pressable(
      label: preset.name,
      onTap: onTap,
      child: SizedBox(
        width: _width,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(16),
              child: SizedBox(
                width: _width,
                height: _picture,
                // 내가 만든 필터의 견본은 입히기 전 사진이 없다.
                child: sample.startsWith('assets/')
                    ? BeforeAfterWipe(
                        before: _original,
                        after: AssetImage(sample),
                        delay: delay,
                      )
                    : FilterSample(path: sample),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              preset.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 16,
                height: 1.35,
                fontWeight: FontWeight.w600,
                color: AppColors.textPrimary,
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
      color: AppColors.mintSoft,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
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
                child: Text(
                  S.get('home.resume'),
                  style: const TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w600,
                    color: AppColors.textPrimary,
                  ),
                ),
              ),
              IconButton(
                tooltip: S.get('home.resume_dismiss'),
                icon: const Icon(Icons.close_rounded, size: 24),
                color: AppColors.textSecondary,
                onPressed: onDismiss,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

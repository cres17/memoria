import 'dart:isolate';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../../core/l10n/app_locale.dart';
import '../../core/l10n/strings.dart';
import '../../core/error/error_handler.dart';
import '../../core/services/media_permission_service.dart';
import '../../core/theme/app_colors.dart';
import '../../core/utils/platform_utils.dart';
import '../../core/widgets/app_dialog.dart';
import '../../core/widgets/filter_tile.dart';
import '../../core/widgets/pressable.dart';
import '../../data/repositories/filter_repository_impl.dart';
import '../../domain/models/filter_preset.dart';
import '../../engine/reference_tone.dart';
import '../../engine/tone_filter.dart';
import '../../monetization/banner_ad_widget.dart';
import '../../monetization/feature_flags_service.dart';
import '../create_filter/create_filter_page.dart'
    show kPhotoFilterGenerationEnabled;
import '../create_filter/create_filter_services.dart'
    show PhotoManagerRecentPhotoSource;
import '../create_filter/tone_studio_page.dart';
import '../editor/utils/open_photo.dart';

// 화면 상태를 함께 붙잡으면 다른 isolate로 보낼 수 없어 바깥 함수로 둔다.
Future<FilterPreset> _updateInBackground(
        FilterPreset preset, ReferenceTone tone, ToneMix mix) =>
    Isolate.run(() => updateToneFilter(preset, tone, mix));

class FiltersPage extends StatefulWidget {
  const FiltersPage({super.key});

  @override
  State<FiltersPage> createState() => _FiltersPageState();
}

class _FiltersPageState extends State<FiltersPage> {
  List<FilterPreset> _customPresets = [];
  FeatureFlagsService? _flags;
  bool _loading = true;
  bool _loadError = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _loadError = false;
    });
    try {
      final repo = FilterRepositoryImpl();
      final presets = await repo.getCustomPresets();
      final flags = await FeatureFlagsService.create();
      if (mounted) {
        setState(() {
          _customPresets = presets;
          _flags = flags;
          _loading = false;
        });
      }
    } catch (error, stackTrace) {
      ErrorLogger.log(
        'Filter gallery initialization failed',
        error.runtimeType,
        stackTrace,
      );
      if (mounted) {
        setState(() {
          _loading = false;
          _loadError = true;
        });
      }
    }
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
                _buildHeader(),
                if (_loading)
                  SliverFillRemaining(
                    child: Center(
                      child: Text(
                        S.get('filters.loading'),
                        style: const TextStyle(
                          color: AppColors.textSecondary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  )
                else if (_loadError)
                  SliverFillRemaining(
                    child: Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Icons.error_outline_rounded,
                              size: 48, color: AppColors.textSecondary),
                          const SizedBox(height: 16),
                          Text(S.get('filters.load_error'),
                              style: const TextStyle(
                                  color: AppColors.textSecondary)),
                          const SizedBox(height: 16),
                          OutlinedButton(
                            onPressed: _load,
                            child: Text(S.get('filters.retry')),
                          ),
                        ],
                      ),
                    ),
                  )
                else ...[
                  _buildSectionTitle(S.get('filters.custom')),
                  _buildGrid(
                    _customPresets,
                    leading: kPhotoFilterGenerationEnabled
                        ? _ToneTile(onTap: _openCreateFilter)
                        : null,
                  ),
                  for (final brand in FilterBrand.values) ...[
                    _buildSectionTitle(brand.wordmark),
                    _buildGrid([
                      for (final preset in BuiltinPresets.all)
                        if (preset.brand == brand) preset,
                    ]),
                  ],
                  SliverToBoxAdapter(
                    child: SizedBox(height: safeBottom(context) + 116),
                  ),
                ],
              ],
            ),
          ),
          if (_flags != null) BannerAdWidget(flags: _flags!),
        ],
      ),
    );
  }

  Widget _buildHeader() {
    return SliverToBoxAdapter(
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                S.get('nav.filters'),
                key: const ValueKey('filters-title'),
                style: const TextStyle(
                  fontFamily: 'Domine',
                  fontSize: 30,
                  height: 1.2,
                  fontWeight: FontWeight.w700,
                  color: AppColors.textPrimary,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                S.get('filters.subtitle'),
                style: const TextStyle(
                  fontSize: 14,
                  height: 1.4,
                  color: AppColors.textSecondary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSectionTitle(String title) {
    return SliverToBoxAdapter(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 24, 20, 12),
        child: Text(
          title,
          style: const TextStyle(
            fontFamily: 'Domine',
            fontSize: 18,
            fontWeight: FontWeight.w700,
            color: AppColors.textPrimary,
          ),
        ),
      ),
    );
  }

  /// 세 칸짜리 필터 격자. [leading]이 있으면 첫 칸에 놓는다.
  Widget _buildGrid(List<FilterPreset> presets, {Widget? leading}) {
    const gap = 12.0;
    const columns = 3;
    return SliverPadding(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      sliver: SliverLayoutBuilder(
        builder: (context, constraints) {
          final width =
              (constraints.crossAxisExtent - gap * (columns - 1)) / columns;
          final offset = leading == null ? 0 : 1;
          return SliverGrid.builder(
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: columns,
              mainAxisSpacing: 14,
              crossAxisSpacing: gap,
              mainAxisExtent: FilterTile.heightFor(context, width),
            ),
            itemCount: presets.length + offset,
            itemBuilder: (context, index) =>
                index < offset ? leading! : _buildTile(presets[index - offset]),
          );
        },
      ),
    );
  }

  Widget _buildTile(FilterPreset preset) => FilterTile(
        key: ValueKey('filter-${preset.id}'),
        preset: preset,
        onTap: () => pickPhotoAndEdit(context, presetId: preset.id),
        onLongPress: preset.isCustom ? () => _showOwnFilterMenu(preset) : null,
        action: preset.isCustom
            ? IconButton(
                tooltip: S.get('filters.more'),
                constraints: const BoxConstraints.tightFor(
                  width: 48,
                  height: 48,
                ),
                padding: EdgeInsets.zero,
                icon: Container(
                  width: 28,
                  height: 28,
                  decoration: const BoxDecoration(
                    color: Color(0x99032111),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(
                    Icons.more_horiz_rounded,
                    size: 18,
                    color: AppColors.cloudWhite,
                  ),
                ),
                onPressed: () => _showOwnFilterMenu(preset),
              )
            : null,
      );

  /// 작은 칸 안에 단추를 여러 개 겹치지 않도록 내 필터에서 할 일을 모아 보여 준다.
  Future<void> _showOwnFilterMenu(FilterPreset preset) async {
    hapticLight();
    final choice = await showModalBottomSheet<_OwnFilterAction>(
      context: context,
      // 아래 메뉴까지 함께 덮는다.
      useRootNavigator: true,
      builder: (sheetContext) => SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 20, 20, 8),
              child: Text(
                preset.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: AppColors.textPrimary,
                ),
              ),
            ),
            if (canReopenTone(preset))
              ListTile(
                leading: const Icon(Icons.tune_rounded),
                title: Text(S.get('tone.reopen')),
                onTap: () =>
                    Navigator.pop(sheetContext, _OwnFilterAction.adjust),
              ),
            ListTile(
              iconColor: AppColors.accentError,
              textColor: AppColors.accentError,
              leading: const Icon(Icons.delete_outline_rounded),
              title: Text(S.get('filters.delete_title')),
              onTap: () => Navigator.pop(sheetContext, _OwnFilterAction.delete),
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
    if (!mounted) return;
    switch (choice) {
      case _OwnFilterAction.adjust:
        await _adjustTone(preset);
      case _OwnFilterAction.delete:
        await _deletePreset(preset.id);
      case null:
        break;
    }
  }

  void _openCreateFilter() {
    hapticMedium();
    context.pushNamed('createFilter').then((_) => _load());
  }

  /// 사진으로 만든 필터는 참조 사진이 없어도 담는 정도를 다시 고를 수 있다.
  Future<void> _adjustTone(FilterPreset preset) async {
    hapticLight();
    final messenger = ScaffoldMessenger.of(context);
    void say(String key) => messenger.showSnackBar(SnackBar(
          content: Text(S.get(key)),
          behavior: SnackBarBehavior.floating,
        ));

    final saved = await openSavedTone(preset);
    if (!mounted) return;
    if (saved == null) return say('tone.reopen_error');
    final (tone, mix) = saved;
    // 사진 접근을 이미 허락했을 때만 최근 사진을 보여 준다. 여기서 새로 묻지는 않는다.
    final photos = PhotoManagerRecentPhotoSource(
        requestAccess: MediaPermissionService.currentRecentPhotoAccess);
    final recent = await photos.loadRecent(size: 8);
    if (!mounted) return;
    final result = await Navigator.of(context).push<ToneStudioResult>(
      MaterialPageRoute(
        builder: (_) => ToneStudioPage(
          tone: tone,
          mix: mix,
          recentPhotos: recent.items,
          resolvePhoto: photos.resolveOriginalPath,
          saveLabel: S.get('tone.save_changes'),
        ),
      ),
    );
    if (result == null || result.mix == mix) return;
    try {
      await FilterRepositoryImpl()
          .savePreset(await _updateInBackground(preset, tone, result.mix));
      say('tone.saved_changes');
      if (mounted) await _load();
    } catch (error, stackTrace) {
      ErrorLogger.log(
          'Saved filter could not be updated', error.runtimeType, stackTrace);
      say('create.error');
    }
  }

  Future<void> _deletePreset(String id) async {
    final shouldDelete = await showAppConfirm(
      context,
      title: S.get('filters.delete_title'),
      body: S.get('filters.delete_message'),
      cancelLabel: S.get('common.cancel'),
      confirmLabel: S.get('common.delete'),
      destructive: true,
    );
    if (!shouldDelete) return;
    await FilterRepositoryImpl().deletePreset(id);
    await _load();
  }
}

enum _OwnFilterAction { adjust, delete }

/// 내가 만든 필터 자리의 첫 칸. 아직 만든 필터가 없을 때도 이 칸이 안내를 맡는다.
class _ToneTile extends StatelessWidget {
  final VoidCallback onTap;

  const _ToneTile({required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Pressable(
      key: const ValueKey('create-filter-plus'),
      label: S.get('home.tone'),
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AspectRatio(
            aspectRatio: 1,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: AppColors.oceanBlue,
                borderRadius: BorderRadius.circular(16),
              ),
              child: const Icon(
                Icons.colorize_rounded,
                size: 30,
                color: AppColors.oceanFoam,
              ),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            S.get('home.tone'),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 13,
              height: 1.35,
              fontWeight: FontWeight.w600,
              color: AppColors.textPrimary,
            ),
          ),
        ],
      ),
    );
  }
}

import 'dart:async';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../../core/l10n/app_locale.dart';
import '../../core/l10n/keep_words.dart';
import '../../core/l10n/strings.dart';
import '../../core/remote_config/remote_config.dart';
import '../../core/error/error_handler.dart';
import '../../core/theme/app_colors.dart';
import '../../core/utils/platform_utils.dart';
import '../../core/widgets/app_dialog.dart';
import '../../core/widgets/filter_shelf.dart';
import '../../core/widgets/filter_tile.dart';
import '../../core/widgets/name_dialog.dart';
import '../../core/widgets/segment_bar.dart';
import '../../data/repositories/custom_adjustment_repository.dart';
import '../../data/repositories/favorites_repository.dart';
import '../../data/repositories/filter_repository_impl.dart';
import '../../domain/models/custom_adjustment.dart';
import '../../domain/models/editor_look.dart';
import '../../domain/models/filter_preset.dart';
import '../../engine/reference_tone.dart';
import '../../engine/tone_filter.dart';
import '../../monetization/banner_ad_widget.dart';
import '../../monetization/feature_flags_service.dart';
import '../batch/batch_apply_page.dart' show BatchLook;
import '../create_filter/create_filter_page.dart'
    show kPhotoFilterGenerationEnabled;
import '../create_filter/tone_studio_page.dart';
import '../editor/editor_draft_store.dart';
import '../editor/utils/open_photo.dart';
import 'filter_sharing.dart';
import 'filter_shelf_row.dart';
import 'filter_start_cards.dart';
import 'look_thumbnails.dart';

// 화면 상태를 함께 붙잡으면 다른 isolate로 보낼 수 없어 바깥 함수로 둔다.
Future<FilterPreset> _updateInBackground(
        FilterPreset preset, ReferenceTone tone, ToneMix mix) =>
    Isolate.run(() => updateToneFilter(preset, tone, mix));

class FiltersPage extends StatefulWidget {
  /// 처음부터 펼쳐 둘 묶음.
  final FilterShelf? open;

  const FiltersPage({super.key, this.open});

  @override
  State<FiltersPage> createState() => _FiltersPageState();
}

class _FiltersPageState extends State<FiltersPage> {
  List<FilterPreset> _customPresets = [];
  List<CustomAdjustment> _looks = [];
  final Map<String, Uint8List> _lookThumbnails = {};
  bool _showLooks = false;
  Set<String> _favorites = const {};
  late FilterShelf? _open = widget.open;
  FeatureFlagsService? _flags;
  bool _loading = true;
  bool _loadError = false;

  @override
  void initState() {
    super.initState();
    _load();
    // 편집을 마치면 방금 저장한 프리셋이 보이게 한다.
    EditorDraftStore.closed.addListener(_reload);
  }

  @override
  void dispose() {
    EditorDraftStore.closed.removeListener(_reload);
    super.dispose();
  }

  void _reload() => unawaited(_load());

  /// 다시 읽는 동안에는 보이던 목록을 그대로 둔다.
  Future<void> _load() async {
    if (_loadError) {
      setState(() {
        _loading = true;
        _loadError = false;
      });
    }
    try {
      final repo = FilterRepositoryImpl();
      final presets = await repo.getCustomPresets();
      final looks = await CustomAdjustmentRepository().getAll();
      final favorites = await FavoritesRepository().getFavoriteIds();
      final flags = await FeatureFlagsService.create();
      if (mounted) {
        setState(() {
          // 방금 만든 필터가 맨 앞에 보이게 한다.
          _customPresets = presets.reversed.toList();
          _looks = looks.reversed.toList();
          _favorites = favorites;
          _flags = flags;
          _loading = false;
        });
        unawaited(_renderLooks());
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
                else if (_showLooks)
                  ..._buildLooks()
                else ...[
                  const SliverToBoxAdapter(child: SizedBox(height: 20)),
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 20),
                      child: FilterStartCards(
                        onTone: kPhotoFilterGenerationEnabled
                            ? _openCreateFilter
                            : null,
                        onPaste: _importFilter,
                      ),
                    ),
                  ),
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
                      child: OutlinedButton.icon(
                        key: const ValueKey('filter-file'),
                        onPressed: _importFile,
                        icon: const Icon(Icons.folder_open_rounded),
                        label: Text(S.get('lut.open')),
                      ),
                    ),
                  ),
                  ..._buildShelves(),
                  const SliverToBoxAdapter(child: SizedBox(height: 24)),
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
                  fontSize: 32,
                  height: 1.2,
                  fontWeight: FontWeight.w800,
                  color: AppColors.textPrimary,
                ),
              ),
              const SizedBox(height: 14),
              SegmentBar(
                value: _showLooks,
                items: [
                  (false, S.get('nav.filters')),
                  (true, S.get('preset.title')),
                ],
                onChanged: (value) {
                  hapticLight();
                  setState(() => _showLooks = value);
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// 즐겨찾기와 네 묶음. 한 번에 하나만 펼친다.
  List<Widget> _buildShelves() {
    final all = [..._customPresets, ...BuiltinPresets.all];
    return [
      for (final shelf in FilterShelf.values)
        if (shelf.pick(all, _favorites) case final inside
            when inside.isNotEmpty || shelf == FilterShelf.custom)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: FilterShelfRow(
                shelf: shelf,
                presets: inside,
                open: _open == shelf && inside.isNotEmpty,
                onTap: () => _toggleShelf(shelf, inside),
                tile: _buildTile,
              ),
            ),
          ),
    ];
  }

  void _toggleShelf(FilterShelf shelf, List<FilterPreset> inside) {
    // 아직 만든 필터가 없으면 펼칠 것이 없으므로 만드는 화면을 연다.
    if (inside.isEmpty) {
      if (kPhotoFilterGenerationEnabled) _openCreateFilter();
      return;
    }
    setState(() => _open = _open == shelf ? null : shelf);
  }

  Future<void> _toggleFavorite(String id) async {
    setState(() => _favorites = _favorites.contains(id)
        ? ({..._favorites}..remove(id))
        : {..._favorites, id});
    await FavoritesRepository().toggle(id);
  }

  Widget _grid(int count, Widget Function(int index) tile) {
    const gap = 12.0;
    const columns = 3;
    return SliverPadding(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      sliver: SliverLayoutBuilder(
        builder: (context, constraints) {
          final width =
              (constraints.crossAxisExtent - gap * (columns - 1)) / columns;
          return SliverGrid.builder(
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: columns,
              mainAxisSpacing: 14,
              crossAxisSpacing: gap,
              mainAxisExtent: FilterTile.heightFor(context, width),
            ),
            itemCount: count,
            itemBuilder: (_, index) => tile(index),
          );
        },
      ),
    );
  }

  Widget _buildTile(FilterPreset preset) => FilterTile(
        key: ValueKey('filter-${preset.id}'),
        name: preset.name,
        sample: FilterSample(path: preset.thumbnailPath),
        onTap: () => pickPhotoAndEdit(context, presetId: preset.id),
        onLongPress: preset.isCustom ? () => _showOwnFilterMenu(preset) : null,
        action: preset.isCustom
            ? _MoreButton(onTap: () => _showOwnFilterMenu(preset))
            : null,
        favorite: _favorites.contains(preset.id),
        onFavorite: () => unawaited(_toggleFavorite(preset.id)),
      );

  /// 프리셋의 견본. 예시 사진에 그 보정을 입혀 만든다.
  Future<void> _renderLooks() async {
    try {
      Uint8List? sample;
      for (final saved in _looks) {
        if (_lookThumbnails.containsKey(saved.id)) continue;
        sample ??= await exampleLookSample();
        final look = saved.effectiveLook;
        final bytes = await renderLook(sample, look, _filterOf(look));
        if (!mounted) return;
        setState(() => _lookThumbnails[saved.id] = bytes);
      }
    } catch (error, stackTrace) {
      // 견본이 없어도 이름을 보고 고를 수 있다.
      ErrorLogger.log(
          'Preset samples unavailable', error.runtimeType, stackTrace);
    }
  }

  FilterPreset? _filterOf(EditorLook look) => look.presetId == null
      ? null
      : [..._customPresets, ...BuiltinPresets.all]
          .where((preset) => preset.id == look.presetId)
          .firstOrNull;

  List<Widget> _buildLooks() {
    return [
      SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
          child: Text(
            keepWords(S.get(_looks.isEmpty ? 'preset.empty' : 'preset.about')),
            style: const TextStyle(
              fontSize: 16,
              height: 1.45,
              color: AppColors.textSecondary,
            ),
          ),
        ),
      ),
      if (_looks.isEmpty)
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: FilledButton.icon(
              onPressed: () => pickPhotoAndEdit(context),
              icon: const Icon(Icons.add_photo_alternate_outlined),
              label: Text(S.get('home.start')),
            ),
          ),
        )
      else
        _grid(_looks.length, (index) => _buildLook(_looks[index])),
      const SliverToBoxAdapter(child: SizedBox(height: 24)),
    ];
  }

  Widget _buildLook(CustomAdjustment saved) {
    final bytes = _lookThumbnails[saved.id];
    return FilterTile(
      key: ValueKey('look-${saved.id}'),
      name: saved.name,
      sample: bytes == null
          ? const FilterSample(path: '')
          : Image.memory(bytes, fit: BoxFit.cover, gaplessPlayback: true),
      onTap: () => pickPhotoAndEdit(context, lookId: saved.id),
      onLongPress: () => _showLookMenu(saved),
      action: _MoreButton(onTap: () => _showLookMenu(saved)),
    );
  }

  Future<void> _showLookMenu(CustomAdjustment saved) async {
    final choice = await _showMenu(saved.name, [
      (_Action.rename, Icons.edit_outlined, S.get('filters.rename')),
      if (!RemoteConfigService.instance.current.batchDisabled)
        (
          _Action.applyToMore,
          Icons.photo_library_outlined,
          S.get('editor.saved_batch')
        ),
      (_Action.delete, Icons.delete_outline_rounded, S.get('common.delete')),
    ]);
    if (!mounted) return;
    final repository = CustomAdjustmentRepository();
    switch (choice) {
      case _Action.rename:
        final name = await showNameDialog(
          context,
          title: S.get('filters.rename'),
          name: saved.name,
        );
        if (name == null) return;
        await repository.save(saved.renamed(name));
      case _Action.applyToMore:
        await context.pushNamed('batchApply',
            extra: BatchLook(saved.effectiveLook, saved.name));
        return;
      case _Action.delete:
        final sure = await showAppConfirm(
          context,
          title: S.get('preset.delete_title'),
          body: S.get('preset.delete_body').replaceAll('{name}', saved.name),
          cancelLabel: S.get('common.cancel'),
          confirmLabel: S.get('common.delete'),
          destructive: true,
        );
        if (!sure) return;
        await repository.delete(saved.id);
      case _Action.share || _Action.adjust || null:
        return;
    }
    if (mounted) await _load();
  }

  /// 작은 칸 안에 단추를 여러 개 겹치지 않도록 내 필터에서 할 일을 모아 보여 준다.
  Future<void> _showOwnFilterMenu(FilterPreset preset) async {
    final choice = await _showMenu(preset.name, [
      (_Action.share, shareIcon(), S.get('share.menu')),
      (_Action.rename, Icons.edit_outlined, S.get('filters.rename')),
      if (canReopenTone(preset))
        (_Action.adjust, Icons.tune_rounded, S.get('tone.reopen')),
      (_Action.delete, Icons.delete_outline_rounded, S.get('common.delete')),
    ]);
    if (!mounted) return;
    switch (choice) {
      case _Action.share:
        await shareFilter(context, preset);
      case _Action.rename:
        await _rename(preset);
      case _Action.adjust:
        await _adjustTone(preset);
      case _Action.delete:
        await _deletePreset(preset.id);
      case _Action.applyToMore || null:
        break;
    }
  }

  Future<_Action?> _showMenu(
    String title,
    List<(_Action, IconData, String)> items,
  ) {
    hapticLight();
    return showModalBottomSheet<_Action>(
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
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w800,
                  color: AppColors.textPrimary,
                ),
              ),
            ),
            for (final (action, icon, label) in items)
              ListTile(
                iconColor:
                    action == _Action.delete ? AppColors.accentError : null,
                textColor:
                    action == _Action.delete ? AppColors.accentError : null,
                leading: Icon(icon),
                title: Text(label),
                onTap: () => Navigator.pop(sheetContext, action),
              ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }

  Future<void> _importFile() => _keep(importCubeFile(context));

  Future<void> _importFilter() => _keep(importFilter(context));

  Future<void> _keep(Future<FilterPreset?> importing) async {
    final saved = await importing;
    if (saved == null || !mounted) return;
    await _load();
    if (!mounted) return;
    setState(() => _open = FilterShelf.custom);
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(S.get('create.saved').replaceAll('{name}', saved.name)),
      behavior: SnackBarBehavior.floating,
    ));
  }

  void _openCreateFilter() {
    hapticMedium();
    context.pushNamed<FilterPreset>('createFilter').then((made) async {
      await _load();
      if (made != null && mounted) setState(() => _open = FilterShelf.custom);
    });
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
    final result = await Navigator.of(context).push<ToneStudioResult>(
      MaterialPageRoute(
        builder: (_) => ToneStudioPage(
          tone: tone,
          mix: mix,
          saveLabel: S.get('tone.save_changes'),
        ),
      ),
    );
    if (result == null || result.mix == mix) return;
    try {
      await FilterRepositoryImpl()
          .savePreset(await _updateInBackground(preset, tone, result.mix));
      _lookThumbnails.clear();
      say('tone.saved_changes');
      if (mounted) await _load();
    } catch (error, stackTrace) {
      ErrorLogger.log(
          'Saved filter could not be updated', error.runtimeType, stackTrace);
      say('create.error');
    }
  }

  Future<void> _rename(FilterPreset preset) async {
    final name = await showNameDialog(
      context,
      title: S.get('filters.rename'),
      name: preset.name,
    );
    if (name == null || name == preset.name) return;
    try {
      await FilterRepositoryImpl().updatePreset(preset.copyWith(name: name));
    } catch (error, stackTrace) {
      ErrorLogger.log(
          'Filter could not be renamed', error.runtimeType, stackTrace);
    }
    if (mounted) await _load();
  }

  Future<void> _deletePreset(String id) async {
    final using =
        _looks.where((saved) => saved.effectiveLook.presetId == id).length;
    final shouldDelete = await showAppConfirm(
      context,
      title: S.get('filters.delete_title'),
      body: using == 0
          ? S.get('filters.delete_message')
          : S.get('filters.delete_used').replaceAll('{n}', '$using'),
      cancelLabel: S.get('common.cancel'),
      confirmLabel: S.get('common.delete'),
      destructive: true,
    );
    if (!shouldDelete) return;
    await FilterRepositoryImpl().deletePreset(id);
    await FavoritesRepository().remove(id);
    _lookThumbnails.clear();
    await _load();
  }
}

enum _Action { share, rename, adjust, applyToMore, delete }

/// 견본 위의 관리 단추.
class _MoreButton extends StatelessWidget {
  final VoidCallback onTap;

  const _MoreButton({required this.onTap});

  @override
  Widget build(BuildContext context) => IconButton(
        tooltip: S.get('filters.more'),
        constraints: const BoxConstraints.tightFor(
          width: 48,
          height: 48,
        ),
        padding: EdgeInsets.zero,
        icon: Container(
          width: 32,
          height: 32,
          decoration: const BoxDecoration(
            color: Color(0x991F1C1A),
            shape: BoxShape.circle,
          ),
          child: const Icon(
            Icons.more_horiz_rounded,
            size: 22,
            color: AppColors.cloudWhite,
          ),
        ),
        onPressed: onTap,
      );
}

import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import '../../core/l10n/app_locale.dart';
import '../../core/l10n/strings.dart';
import '../../core/error/error_handler.dart';
import '../../core/remote_config/remote_config.dart';
import '../../core/theme/app_colors.dart';
import '../../core/utils/platform_utils.dart';
import '../../monetization/banner_ad_widget.dart';
import '../../monetization/feature_flags_service.dart';
import '../editor/editor_draft_store.dart';
import '../editor/utils/raw_pick.dart';
import '../create_filter/create_filter_page.dart'
    show kPhotoFilterGenerationEnabled, kPhotoFilterGenerationIsBeta;

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  FeatureFlagsService? _flags;
  final _drafts = EditorDraftStore();
  EditorDraftSummary? _resumable;

  @override
  void initState() {
    super.initState();
    _loadFlags();
    _loadResumable();
    EditorDraftStore.closed.addListener(_loadResumable);
  }

  @override
  void dispose() {
    EditorDraftStore.closed.removeListener(_loadResumable);
    super.dispose();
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

  Future<void> _pickImage({String? presetId}) async {
    hapticMedium();
    final xFile = await ImagePicker().pickImage(source: ImageSource.gallery);
    if (xFile == null || !mounted) return;
    final photoPath = await resolvePickedPhotoPath(context, xFile.path);
    if (photoPath != null && mounted) {
      context.pushNamed(
        'editor',
        extra: presetId == null
            ? photoPath
            : <String, String?>{'imagePath': photoPath, 'presetId': presetId},
      );
    }
  }

  Future<void> _openFeaturedLook() => _pickImage(presetId: 'morning');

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
                SliverToBoxAdapter(child: _buildHero()),
                SliverToBoxAdapter(child: _buildFeatureImage()),
                SliverToBoxAdapter(child: _buildQuickCards()),
                SliverToBoxAdapter(
                  child: SizedBox(height: safeBottom(context) + 100),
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

  Widget _buildHero() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 36, 24, 22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            decoration: BoxDecoration(
              color: AppColors.oceanBlue.withValues(alpha: 0.72),
              borderRadius: BorderRadius.circular(999),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(
                  Icons.auto_awesome_rounded,
                  color: AppColors.oceanMist,
                  size: 15,
                ),
                const SizedBox(width: 8),
                Text(
                  S.get('app.tagline'),
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: AppColors.oceanMist,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 26),
          Text(
            S.get('home.headline'),
            style: const TextStyle(
              fontFamily: 'Domine',
              fontSize: 34,
              height: 1.12,
              fontWeight: FontWeight.w700,
              color: AppColors.textPrimary,
            ),
          ),
          const SizedBox(height: 26),
          Text(
            S.get('home.subtitle'),
            style: const TextStyle(
              fontSize: 17,
              height: 1.55,
              color: AppColors.textSecondary,
            ),
          ),
          const SizedBox(height: 34),
          FilledButton.icon(
            onPressed: () => _pickImage(),
            icon: const Icon(Icons.add_a_photo_outlined),
            label: Text(S.get('home.cta')),
          ),
          if (_resumable case final summary?) ...[
            const SizedBox(height: 12),
            _ResumeCard(
              summary: summary,
              onTap: () => _resumeEditing(summary),
              onDismiss: () => unawaited(_dismissResumable(summary)),
            ),
          ],
          if (!RemoteConfigService.instance.current.batchDisabled) ...[
            const SizedBox(height: 8),
            TextButton.icon(
              onPressed: () => context.pushNamed('batchApply'),
              icon: const Icon(Icons.photo_library_outlined),
              label: const Text('여러 장에 같은 보정 적용'),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildFeatureImage() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24),
      child: GestureDetector(
        onTap: _openFeaturedLook,
        child: Container(
          height: 328,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(32),
            boxShadow: const [
              BoxShadow(
                color: Color(0x1A032111),
                blurRadius: 28,
                offset: Offset(0, 14),
              ),
            ],
          ),
          child: Stack(
            children: [
              Positioned.fill(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(32),
                  child: Image.asset(
                    'assets/images/summer_sapporo.jpg',
                    fit: BoxFit.cover,
                    errorBuilder: (_, __, ___) => Container(
                      color: AppColors.cloudVeil,
                      child: const Icon(
                        Icons.photo_outlined,
                        size: 48,
                        color: AppColors.textTertiary,
                      ),
                    ),
                  ),
                ),
              ),
              Positioned.fill(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(32),
                    gradient: const LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [Colors.transparent, Color(0x99000000)],
                    ),
                  ),
                ),
              ),
              Positioned(
                left: 26,
                bottom: 26,
                right: 80,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _Pill(
                      icon: Icons.circle,
                      label: S.get('home.location'),
                      light: true,
                    ),
                    const SizedBox(height: 12),
                    Text(
                      S.get('home.photo_title'),
                      style: const TextStyle(
                        fontFamily: 'Domine',
                        fontSize: 25,
                        height: 1.15,
                        fontWeight: FontWeight.w700,
                        color: AppColors.cloudWhite,
                      ),
                    ),
                  ],
                ),
              ),
              Positioned(
                right: 20,
                top: 20,
                child: _FeaturedEditButton(onTap: _openFeaturedLook),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildQuickCards() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 24, 24, 0),
      child: Column(
        children: [
          _InfoCard(
            icon: Icons.filter_vintage_rounded,
            title: S.get('home.card_tones'),
            body: S.get('home.card_tones_body'),
            onTap: () => context.go('/filters'),
          ),
          if (kPhotoFilterGenerationEnabled) ...[
            const SizedBox(height: 16),
            _InfoCard(
              icon: Icons.auto_awesome_rounded,
              title: S.get('home.card_ai'),
              body: S.get('home.card_ai_body'),
              badge: kPhotoFilterGenerationIsBeta ? 'BETA' : null,
              tinted: true,
              onTap: () => context.pushNamed('createFilter'),
            ),
          ],
        ],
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

class _InfoCard extends StatelessWidget {
  final IconData icon;
  final String title;
  final String body;
  final bool tinted;
  final String? badge;
  final VoidCallback onTap;

  const _InfoCard({
    required this.icon,
    required this.title,
    required this.body,
    required this.onTap,
    this.tinted = false,
    this.badge,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(30),
        decoration: BoxDecoration(
          color: tinted ? AppColors.oceanBlue : AppColors.cloudWhite,
          borderRadius: BorderRadius.circular(32),
          border: Border.all(color: AppColors.cloudVeil),
          boxShadow: const [
            BoxShadow(
              color: Color(0x0F032111),
              blurRadius: 22,
              offset: Offset(0, 10),
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 58,
              height: 58,
              decoration: BoxDecoration(
                color: AppColors.oceanFoam.withValues(alpha: 0.08),
                shape: BoxShape.circle,
              ),
              child: Icon(icon, color: AppColors.oceanFoam, size: 26),
            ),
            const SizedBox(height: 24),
            Row(
              children: [
                Expanded(
                  child: Text(
                    title,
                    style: const TextStyle(
                      fontFamily: 'Domine',
                      fontSize: 24,
                      fontWeight: FontWeight.w700,
                      color: AppColors.textPrimary,
                    ),
                  ),
                ),
                if (badge != null)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 9,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.oceanFoam,
                      borderRadius: BorderRadius.circular(99),
                    ),
                    child: Text(
                      badge!,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 10,
                        fontWeight: FontWeight.w900,
                        letterSpacing: 0.8,
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            Text(
              body,
              style: const TextStyle(
                fontSize: 16,
                height: 1.55,
                color: AppColors.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Pill extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool light;

  const _Pill({required this.icon, required this.label, this.light = false});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
      decoration: BoxDecoration(
        color: light
            ? AppColors.cloudWhite.withValues(alpha: 0.22)
            : AppColors.oceanBlue,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            icon,
            size: 9,
            color: light ? AppColors.accentGlow : AppColors.oceanFoam,
          ),
          const SizedBox(width: 8),
          Text(
            label,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: light ? AppColors.cloudWhite : AppColors.oceanFoam,
            ),
          ),
        ],
      ),
    );
  }
}

class _FeaturedEditButton extends StatelessWidget {
  final VoidCallback onTap;

  const _FeaturedEditButton({required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.cloudWhite.withValues(alpha: 0.9),
      borderRadius: BorderRadius.circular(999),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.auto_fix_high_rounded,
                size: 18,
                color: AppColors.oceanFoam,
              ),
              const SizedBox(width: 7),
              Text(
                S.get('home.photo_edit'),
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: AppColors.oceanFoam,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

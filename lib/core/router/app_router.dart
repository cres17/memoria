import 'package:flutter/foundation.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../../features/home/home_page.dart';
import '../../features/editor/editor_page.dart';
import '../../features/editor/editor_session.dart';
import '../../features/filters/filters_page.dart';
import '../widgets/filter_shelf.dart';
import '../../features/create_filter/create_filter_page.dart';
import '../../features/batch/batch_apply_page.dart';
import '../remote_config/remote_config.dart';
import '../../features/settings/feedback_page.dart';
import '../../features/settings/settings_page.dart';
import '../../features/settings/legal_support_pages.dart';
import '../../features/settings/dev_panel_page.dart';
import '../../features/splash/splash_page.dart';
import '../shell/main_shell.dart';

Page<void> _adaptivePage(GoRouterState state, Widget child) {
  if (defaultTargetPlatform == TargetPlatform.iOS) {
    return CupertinoPage<void>(
      key: state.pageKey,
      name: state.name,
      child: child,
    );
  }
  return MaterialPage<void>(
    key: state.pageKey,
    name: state.name,
    child: child,
  );
}

final appRouter = GoRouter(
  initialLocation: '/splash',
  routes: [
    GoRoute(
      path: '/splash',
      name: 'splash',
      pageBuilder: (context, state) => _adaptivePage(state, const SplashPage()),
    ),
    ShellRoute(
      builder: (context, state, child) => MainShell(child: child),
      routes: [
        GoRoute(
          path: '/',
          name: 'home',
          builder: (context, state) => const HomePage(),
        ),
        GoRoute(
          path: '/filters',
          name: 'filters',
          builder: (context, state) => FiltersPage(
            open: switch (state.extra) {
              final FilterShelf shelf => shelf,
              _ => null,
            },
          ),
        ),
      ],
    ),
    GoRoute(
      path: '/editor',
      name: 'editor',
      pageBuilder: (context, state) {
        final extra = state.extra;
        if (extra is EditorSession) {
          return _adaptivePage(state, EditorPage.forSession(extra));
        }
        if (extra is Map<String, String?>) {
          return _adaptivePage(
              state,
              EditorPage(
                imagePath: extra['imagePath'],
                initialPresetId: extra['presetId'],
                initialLookId: extra['lookId'],
              ));
        }
        return _adaptivePage(state, EditorPage(imagePath: extra as String?));
      },
    ),
    GoRoute(
      path: '/batch',
      name: 'batchApply',
      redirect: (context, state) =>
          RemoteConfigService.instance.current.batchDisabled ? '/' : null,
      pageBuilder: (context, state) => _adaptivePage(
        state,
        BatchApplyPage(
          openPicker: state.extra != null,
          given: state.extra is BatchLook ? state.extra! as BatchLook : null,
        ),
      ),
    ),
    GoRoute(
      path: '/create-filter',
      name: 'createFilter',
      pageBuilder: (context, state) =>
          // 편집 화면에서 열면 만든 필터를 돌려받아 그 사진에 바로 입힌다.
          _adaptivePage(
              state, CreateFilterPage(returnFilter: state.extra == true)),
    ),
    GoRoute(
      path: '/settings',
      name: 'settings',
      pageBuilder: (context, state) =>
          _adaptivePage(state, const SettingsPage()),
    ),
    GoRoute(
      path: '/privacy',
      name: 'privacy',
      pageBuilder: (context, state) =>
          _adaptivePage(state, const PrivacyPolicyPage()),
    ),
    GoRoute(
      path: '/feedback',
      name: 'feedback',
      pageBuilder: (context, state) =>
          _adaptivePage(state, const FeedbackPage()),
    ),
    GoRoute(
      path: '/terms',
      name: 'terms',
      pageBuilder: (context, state) => _adaptivePage(state, const TermsPage()),
    ),
    GoRoute(
      path: '/support',
      name: 'support',
      pageBuilder: (context, state) =>
          _adaptivePage(state, const SupportPage()),
    ),
    if (kDebugMode)
      GoRoute(
        path: '/dev-panel',
        name: 'devPanel',
        pageBuilder: (context, state) =>
            _adaptivePage(state, const DevPanelPage()),
      ),
  ],
);

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:memoria/core/l10n/app_locale.dart';
import 'package:memoria/core/l10n/keep_words.dart';
import 'package:memoria/core/l10n/strings.dart';
import 'package:memoria/features/settings/feedback_page.dart';
import 'package:memoria/features/settings/feedback_service.dart';

const _form = FeedbackForm(
  id: 'FORM',
  kind: '1',
  message: '2',
  contact: '3',
  device: '4',
);

void main() {
  setUp(() => localeNotifier.value = const Locale('ko'));

  Future<void> open(
    WidgetTester tester,
    FeedbackService service, {
    Future<bool> Function(Uri url)? openUrl,
  }) async {
    final router = GoRouter(routes: [
      GoRoute(
        path: '/',
        builder: (context, _) => Scaffold(
          body: TextButton(
            onPressed: () => context.push('/feedback'),
            child: const Text('열기'),
          ),
        ),
        routes: [
          GoRoute(
            path: 'feedback',
            builder: (_, __) =>
                FeedbackPage(service: service, openUrl: openUrl),
          ),
        ],
      ),
    ]);
    addTearDown(router.dispose);
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    await tester.tap(find.text('열기'));
    await tester.pumpAndSettle();
  }

  Future<void> write(WidgetTester tester, String text) async {
    await tester.enterText(
        find.byKey(const ValueKey('feedback-message')), text);
    await tester.pump();
  }

  Future<void> send(WidgetTester tester) async {
    final button = find.byKey(const ValueKey('feedback-send'));
    await tester.ensureVisible(button);
    await tester.pumpAndSettle();
    await tester.tap(button);
    await tester.pumpAndSettle();
  }

  testWidgets('적지 않으면 보낼 수 없고, 적으면 폼으로 보낸 뒤 닫힌다', (tester) async {
    http.Request? sent;
    await open(
      tester,
      FeedbackService(
        form: _form,
        client: () => MockClient((request) async {
          sent = request;
          return http.Response('', 200);
        }),
      ),
    );
    await send(tester);
    expect(sent, isNull);

    await tester.tap(find.text('있으면 좋겠어요'));
    await write(tester, '  격자를 보고 싶어요  ');
    await tester.tap(find.byType(Switch));
    await send(tester);
    expect(sent!.url.toString(),
        'https://docs.google.com/forms/d/e/FORM/formResponse');
    expect(sent!.bodyFields, {'entry.1': 'idea', 'entry.2': '격자를 보고 싶어요'},
        reason: '끈 기기 정보와 비운 이메일은 보내지 않는다');
    expect(find.text('잘 받았어요. 고마워요!'), findsOneWidget);
    expect(find.byType(FeedbackPage), findsNothing);
  });

  testWidgets('보내지 못하면 적은 글을 그대로 두고 알려 준다', (tester) async {
    await open(
      tester,
      FeedbackService(
        form: _form,
        client: () => MockClient((_) async => http.Response('', 400)),
      ),
    );
    await write(tester, '저장이 안 돼요');
    await send(tester);
    expect(find.textContaining('보내지 못했어요'), findsOneWidget);
    expect(find.text('저장이 안 돼요'), findsOneWidget);
  });

  testWidgets('폼이 없으면 공개된다고 알리고 GitHub 글쓰기를 채워 연다', (tester) async {
    Uri? opened;
    await open(
      tester,
      FeedbackService(form: null),
      openUrl: (url) async {
        opened = url;
        return true;
      },
    );
    expect(find.text(keepWords(S.get('feedback.github_note'))), findsOneWidget);
    expect(find.byKey(const ValueKey('feedback-contact')), findsNothing,
        reason: '공개되는 글에 이메일을 적게 하지 않는다');
    await tester.tap(find.text('고장 났어요'));
    await write(tester, '멈춰요\n지우개를 쓸 때마다');
    await send(tester);
    expect(opened!.path, '/cres17/memoria/issues/new');
    expect(opened!.queryParameters['title'], '[고장 났어요] 멈춰요');
    expect(opened!.queryParameters['body'], startsWith('멈춰요\n지우개를 쓸 때마다\n\n'));
    expect(find.text('잘 받았어요. 고마워요!'), findsNothing);
  });
}

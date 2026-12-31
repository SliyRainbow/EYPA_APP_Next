import 'package:eypa/app/app_dependencies.dart';
import 'package:eypa/app/app_router.dart';
import 'package:eypa/app/moderation_target_link.dart';
import 'package:eypa/core/auth/session.dart';
import 'package:eypa/core/media/media_access_coordinator.dart';
import 'package:eypa/core/media/media_image_cache.dart';
import 'package:eypa/core/network/api_client.dart';
import 'package:eypa/data/demo/demo_media_gateway.dart';
import 'package:eypa/data/demo/demo_repositories.dart';
import 'package:eypa/data/demo/memory_token_store.dart';
import 'package:eypa/design_system/app_theme.dart';
import 'package:eypa/domain/models/moderation.dart';
import 'package:eypa/domain/models/page_slice.dart';
import 'package:eypa/domain/models/resource.dart';
import 'package:eypa/domain/repositories/profile_repository.dart';
import 'package:eypa/platform/oauth/oauth_launcher.dart';
import 'package:eypa/platform/playback/media_transport_factory.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/account_fixture.dart';

AppDependencies _routerDeps({
  ApiClient? api,
  required ProfileRepository profiles,
  OAuthLauncher? oauth,
  bool demo = false,
}) {
  final session = Session(AccountFixture(), MemoryTokenStore());
  final media = MediaAccessCoordinator(DemoMediaGateway(), session);
  return AppDependencies(
    api: api ?? DemoApiClient(),
    session: session,
    media: media,
    images: MediaImageCache(media, session),
    transport: createMediaTransport(media, session),
    resources: DemoResourceRepository(),
    community: DemoCommunityRepository(),
    messages: DemoMessageRepository(),
    comments: DemoCommentRepository(),
    profiles: profiles,
    oauth: oauth,
    demo: demo,
  );
}

class _RecordingOAuthLauncher implements OAuthLauncher {
  final List<Uri> opened = [];
  Object? error;

  @override
  Future<Uri> callbackUri() async => Uri.parse('eypa://oauth/callback');

  @override
  Future<Uri> paymentReturnUri() async => Uri.parse('eypa://payment/return');

  @override
  Future<void> openBrowser(Uri url) async {
    if (error != null) throw error!;
    opened.add(url);
  }

  @override
  Stream<Uri> get callbacks => const Stream<Uri>.empty();

  @override
  Stream<Uri> get paymentCallbacks => const Stream<Uri>.empty();

  @override
  void dispose() {}
}

class _SingleReportProfileRepository extends DemoProfileRepository {
  _SingleReportProfileRepository(this.report);

  final MyModerationReport report;

  @override
  Future<PageSlice<MyModerationReport>> myReports(
    int page, {
    ModerationReportStatus? status,
    int size = 20,
  }) async => PageSlice(page == 1 ? [report] : const [], false);
}

void main() {
  group('parseModerationTargetLink', () {
    test('maps all resource paths to ResourceKind', () {
      expect(
        parseModerationTargetLink('/video/101'),
        const ModerationResourceTarget(
          resourceId: 101,
          kind: ResourceKind.video,
        ),
      );
      expect(
        parseModerationTargetLink('/music/202'),
        const ModerationResourceTarget(
          resourceId: 202,
          kind: ResourceKind.music,
        ),
      );
      expect(
        parseModerationTargetLink('/gallery/303'),
        const ModerationResourceTarget(
          resourceId: 303,
          kind: ResourceKind.gallery,
        ),
      );
      expect(
        parseModerationTargetLink('/games/404'),
        const ModerationResourceTarget(
          resourceId: 404,
          kind: ResourceKind.game,
        ),
      );
      expect(
        parseModerationTargetLink('/literature/505'),
        const ModerationResourceTarget(
          resourceId: 505,
          kind: ResourceKind.article,
        ),
      );
      expect(
        parseModerationTargetLink('/articles/606'),
        const ModerationResourceTarget(
          resourceId: 606,
          kind: ResourceKind.article,
        ),
      );
    });

    test('extracts comment ID from fragment or COMMENT targetId', () {
      expect(
        parseModerationTargetLink('/articles/101#comment-4021'),
        const ModerationResourceTarget(
          resourceId: 101,
          kind: ResourceKind.article,
          commentId: 4021,
        ),
      );
      expect(
        parseModerationTargetLink(
          '/video/88',
          targetType: 'COMMENT',
          targetId: '991',
        ),
        const ModerationResourceTarget(
          resourceId: 88,
          kind: ResourceKind.video,
          commentId: 991,
        ),
      );
      // Fragment comment ID takes precedence over targetId.
      expect(
        parseModerationTargetLink(
          '/articles/101#comment-777',
          targetType: 'COMMENT',
          targetId: '4021',
        ),
        const ModerationResourceTarget(
          resourceId: 101,
          kind: ResourceKind.article,
          commentId: 777,
        ),
      );
      // Non-COMMENT targetType does not reuse targetId as commentId.
      expect(
        parseModerationTargetLink(
          '/articles/101',
          targetType: 'ARTICLE',
          targetId: '101',
        ),
        const ModerationResourceTarget(
          resourceId: 101,
          kind: ResourceKind.article,
        ),
      );
    });

    test('maps community topic and user profile routes', () {
      expect(
        parseModerationTargetLink('/community/topic/518'),
        const ModerationCommunityTopicTarget(topicId: 518),
      );
      expect(
        parseModerationTargetLink('/community/518'),
        const ModerationCommunityTopicTarget(topicId: 518),
      );
      expect(
        parseModerationTargetLink('/user/42'),
        const ModerationUserProfileTarget(userId: 42),
      );
      expect(
        parseModerationTargetLink('/users/42'),
        const ModerationUserProfileTarget(userId: 42),
      );
    });

    test('marks other valid internal paths for web fallback', () {
      expect(
        parseModerationTargetLink('/help/guidelines?section=2'),
        const ModerationWebFallbackTarget(path: '/help/guidelines?section=2'),
      );
      expect(
        parseModerationTargetLink('  /community/rules#top  '),
        const ModerationWebFallbackTarget(path: '/community/rules#top'),
      );
      expect(
        parseModerationTargetLink('/video/not-a-number'),
        const ModerationWebFallbackTarget(path: '/video/not-a-number'),
      );
    });

    test('rejects empty, protocol-relative, external, and malformed links', () {
      for (final invalid in const [
        '',
        '   ',
        'articles/101',
        '//evil.example/articles/101',
        'https://evil.example/articles/101',
        'http://eypa.test/articles/101',
        'javascript:alert(1)',
        r'/\evil.example',
        '/articles/101\nEvil: true',
      ]) {
        expect(
          parseModerationTargetLink(invalid),
          isNull,
          reason: 'Expected "$invalid" to be rejected',
        );
      }
    });

    test('parseModerationReportTarget returns null when targetMissing', () {
      const missing = MyModerationReport(
        id: '1',
        targetType: 'ARTICLE',
        targetId: '101',
        targetLink: '/articles/101',
        targetMissing: true,
        reason: 'SPAM',
        status: ModerationReportStatus.resolved,
      );
      expect(parseModerationReportTarget(missing), isNull);
    });
  });

  group('resolveSafeModerationWebUri', () {
    test('resolves HTTPS same-origin paths and strips fragment', () {
      final base = Uri.parse('https://next.eypa.test');
      expect(
        resolveSafeModerationWebUri(base, '/help/rules?ref=mod#sec-1'),
        Uri.parse('https://next.eypa.test/help/rules?ref=mod'),
      );
    });

    test('rejects non-HTTPS baseUri and invalid paths', () {
      final httpBase = Uri.parse('http://next.eypa.test');
      expect(resolveSafeModerationWebUri(httpBase, '/help/rules'), isNull);
      final httpsBase = Uri.parse('https://next.eypa.test');
      expect(resolveSafeModerationWebUri(httpsBase, '//evil.example'), isNull);
      expect(
        resolveSafeModerationWebUri(httpsBase, 'https://evil.example/a'),
        isNull,
      );
    });
  });

  group('AppRouter.moderation web fallback handling', () {
    testWidgets('shows SnackBar for web fallback in demo mode', (tester) async {
      const report = MyModerationReport(
        id: '9101',
        targetType: 'OTHER',
        targetId: '1',
        targetExcerpt: '站内说明页',
        targetLink: '/help/guidelines',
        reason: 'OTHER',
        status: ModerationReportStatus.open,
      );
      final deps = _routerDeps(
        profiles: _SingleReportProfileRepository(report),
        demo: true,
      );
      addTearDown(deps.dispose);
      await deps.session.login('tester', 'password');
      final router = AppRouter(deps);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: Builder(
            builder: (context) => Scaffold(
              body: ElevatedButton(
                onPressed: () => router.moderation(context),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('report-open-target-9101')));
      await tester.pumpAndSettle();
      expect(find.text('离线演示不支持打开外部网页目标'), findsOneWidget);
    });

    testWidgets(
      'opens HTTPS same-origin web fallback via OAuthLauncher when available',
      (tester) async {
        const report = MyModerationReport(
          id: '9102',
          targetType: 'OTHER',
          targetId: '2',
          targetExcerpt: '站内说明页',
          targetLink: '/help/guidelines#rules',
          reason: 'OTHER',
          status: ModerationReportStatus.open,
        );
        final launcher = _RecordingOAuthLauncher();
        final deps = _routerDeps(
          api: ApiClient(baseUri: Uri.parse('https://next.eypa.test')),
          profiles: _SingleReportProfileRepository(report),
          oauth: launcher,
          demo: false,
        );
        addTearDown(deps.dispose);
        await deps.session.login('tester', 'password');
        final router = AppRouter(deps);

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light(),
            home: Builder(
              builder: (context) => Scaffold(
                body: ElevatedButton(
                  onPressed: () => router.moderation(context),
                  child: const Text('open'),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('open'));
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const ValueKey('report-open-target-9102')));
        await tester.pumpAndSettle();
        expect(launcher.opened, [
          Uri.parse('https://next.eypa.test/help/guidelines'),
        ]);
      },
    );

    testWidgets('shows SnackBar when browser launcher is unavailable', (
      tester,
    ) async {
      const report = MyModerationReport(
        id: '9103',
        targetType: 'OTHER',
        targetId: '3',
        targetExcerpt: '站内说明页',
        targetLink: '/help/guidelines',
        reason: 'OTHER',
        status: ModerationReportStatus.open,
      );
      final deps = _routerDeps(
        api: ApiClient(baseUri: Uri.parse('https://next.eypa.test')),
        profiles: _SingleReportProfileRepository(report),
        oauth: null,
        demo: false,
      );
      addTearDown(deps.dispose);
      await deps.session.login('tester', 'password');
      final router = AppRouter(deps);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: Builder(
            builder: (context) => Scaffold(
              body: ElevatedButton(
                onPressed: () => router.moderation(context),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('report-open-target-9103')));
      await tester.pumpAndSettle();
      expect(find.text('当前无法打开该目标链接'), findsOneWidget);
    });
  });
}

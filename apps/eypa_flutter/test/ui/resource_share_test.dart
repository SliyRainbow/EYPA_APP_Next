import 'dart:async';
import 'package:eypa/app/eypa_app.dart';
import 'package:eypa/data/demo/demo_repositories.dart';
import 'package:eypa/domain/models/resource.dart';
import 'package:eypa/features/resources/resource_actions.dart';
import 'package:eypa/platform/sharing/share_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import '../support/ui_dependencies.dart';

class ShareableResources extends DemoResourceRepository {
  ShareableResources(this.kind);
  final ResourceKind kind;
  @override
  Future<Resource> detail(int id) async => Resource(
    id: id,
    title: '可分享的作品',
    cover: '',
    author: '作者',
    authorId: 1,
    avatar: '',
    kind: kind,
    publicUrl: Uri.parse('https://example.test/123.html'),
  );
}

class ControlledSharing implements ShareService {
  int calls = 0;
  Uri? url;
  String? title;
  final result = Completer<void>();
  @override
  Future<void> shareLink(Uri url, {required String title}) {
    calls++;
    this.url = url;
    this.title = title;
    return result.future;
  }
}

void main() {
  for (final kind in [ResourceKind.article, ResourceKind.video]) {
    testWidgets(
      '$kind detail can copy its public link without login at large text scale',
      (tester) async {
        tester.view.physicalSize = const Size(360, 800);
        tester.view.devicePixelRatio = 1;
        tester.platformDispatcher.textScaleFactorTestValue = 2;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
          tester.platformDispatcher.clearTextScaleFactorTestValue();
        });
        final deps = testDependencies(resources: ShareableResources(kind));
        addTearDown(deps.dispose);
        String? copied;
        final messenger =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        messenger.setMockMethodCallHandler(SystemChannels.platform, (
          call,
        ) async {
          if (call.method == 'Clipboard.setData') {
            copied = call.arguments['text'] as String;
          }
          return null;
        });
        addTearDown(
          () =>
              messenger.setMockMethodCallHandler(SystemChannels.platform, null),
        );
        await tester.pumpWidget(
          EypaApp(dependencies: deps, restoreSession: false),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('小马驹和朋友：梦游之行'));
        await tester.pumpAndSettle();
        expect(deps.session.isLoggedIn, isFalse);
        final share = find.byTooltip('分享');
        expect(
          find.ancestor(of: share, matching: find.byType(ResourceActionButton)),
          findsOneWidget,
        );
        expect(
          find.ancestor(of: share, matching: find.byType(AppBar)),
          findsNothing,
        );
        if (kind == ResourceKind.article) {
          expect(
            find.ancestor(
              of: share,
              matching: find.byType(ResourceInteractionBar),
            ),
            findsOneWidget,
          );
        } else {
          expect(
            tester.getTopLeft(share).dy,
            greaterThan(
              tester
                  .getBottomLeft(find.byKey(const ValueKey('resource-title')))
                  .dy,
            ),
          );
        }
        await tester.ensureVisible(share);
        await tester.tap(find.byTooltip('分享'));
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text('复制链接'));
        await tester.tap(find.text('复制链接'));
        await tester.pumpAndSettle();
        expect(copied, 'https://example.test/123.html');
        expect(find.text('链接已复制'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'system sharing coalesces taps and leaves copy available after a native error',
    (tester) async {
      final sharing = ControlledSharing();
      final deps = testDependencies(
        resources: ShareableResources(ResourceKind.article),
        sharing: sharing,
      );
      addTearDown(deps.dispose);
      await tester.pumpWidget(
        EypaApp(dependencies: deps, restoreSession: false),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('小马驹和朋友：梦游之行'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('分享'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('系统分享'));
      await tester.pump();
      await tester.tap(find.text('系统分享'));
      expect(sharing.calls, 1);
      expect(sharing.url.toString(), 'https://example.test/123.html');
      expect(sharing.title, '可分享的作品');
      sharing.result.completeError(const ShareUnavailable());
      await tester.pumpAndSettle();
      expect(find.text(const ShareUnavailable().toString()), findsOneWidget);
      expect(
        tester.widget<ListTile>(find.widgetWithText(ListTile, '复制链接')).enabled,
        isTrue,
      );
      expect(find.text('分享成功'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );
}

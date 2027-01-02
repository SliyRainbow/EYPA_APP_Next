import 'package:eypa/data/demo/demo_repositories.dart';
import 'package:eypa/domain/models/page_slice.dart';
import 'package:eypa/domain/models/user_center.dart';
import 'package:eypa/features/docs/docs_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/ui_dependencies.dart';

class _RecordingUserCenterRepository extends DemoUserCenterRepository {
  final List<String?> requestedKeywords = [];

  @override
  Future<PageSlice<DocSummary>> documents(
    int page, {
    int? categoryId,
    String? keyword,
  }) async {
    requestedKeywords.add(keyword);
    return super.documents(page, categoryId: categoryId, keyword: keyword);
  }
}

void main() {
  testWidgets(
    'DocsScreen normalizes search keywords via normalizeResourceFilterKeyword',
    (tester) async {
      final repo = _RecordingUserCenterRepository();
      final deps = testDependencies(userCenter: repo);
      addTearDown(deps.dispose);

      await tester.pumpWidget(
        MaterialApp(
          home: DocsScreen(repository: repo, images: deps.images),
        ),
      );
      await tester.pumpAndSettle();

      expect(repo.requestedKeywords, [null]);
      expect(find.byTooltip('清除搜索'), findsNothing);

      // Whitespace-only input normalizes to null and avoids a redundant fetch.
      await tester.enterText(find.byType(TextField), '   ');
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pumpAndSettle();
      expect(repo.requestedKeywords, [null]);
      expect(find.byTooltip('清除搜索'), findsNothing);

      // Surrounding whitespace is trimmed before querying documents.
      await tester.enterText(find.byType(TextField), '  马国记忆  ');
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pumpAndSettle();
      expect(repo.requestedKeywords, [null, '马国记忆']);
      expect(find.byTooltip('清除搜索'), findsOneWidget);

      // Clearing search resets keyword to null and hides clear button.
      await tester.tap(find.byTooltip('清除搜索'));
      await tester.pumpAndSettle();
      expect(repo.requestedKeywords, [null, '马国记忆', null]);
      expect(find.byTooltip('清除搜索'), findsNothing);
    },
  );
}

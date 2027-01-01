import 'package:eypa/design_system/app_theme.dart';
import 'package:eypa/features/resources/resource_body.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/ui_dependencies.dart';

void main() {
  testWidgets(
    'ResourceBody expands raw smiley shortcodes and /smilies/ imgs in one pass while preserving code blocks',
    (tester) async {
      final deps = testDependencies();
      addTearDown(deps.dispose);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(
            body: SingleChildScrollView(
              child: ResourceBody(
                images: deps.images,
                content:
                    '<p>你好 [g=经典/aini.gif][g=小马/aj.gif] '
                    '<img src="/smilies/%E7%BB%8F%E5%85%B8/weixiao.gif"> '
                    '<img data-eypa-smiley="assets/smilies/pony/fluttershy.png" alt="fluttershy.png"></p>'
                    '<code>[g=经典/aini.gif]</code>'
                    '<pre>[g=小马/aj.gif]</pre>',
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final assetNames = tester
          .widgetList<Image>(find.byType(Image))
          .map((img) => img.image)
          .whereType<AssetImage>()
          .map((asset) => asset.assetName)
          .toList();

      expect(
        assetNames,
        containsAll([
          'assets/smilies/classic/aini.gif',
          'assets/smilies/pony/aj.gif',
          'assets/smilies/classic/weixiao.gif',
          'assets/smilies/pony/fluttershy.png',
        ]),
      );
      expect(assetNames, hasLength(4));
      expect(
        find.textContaining('[g=经典/aini.gif]', findRichText: true),
        findsOneWidget,
      );
      expect(
        find.textContaining('[g=小马/aj.gif]', findRichText: true),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    },
  );
}

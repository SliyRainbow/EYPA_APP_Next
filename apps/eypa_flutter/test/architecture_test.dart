import 'dart:io';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('legacy backend implementations and endpoints stay removed', () {
    final legacy = Directory('lib/data/wordpress');
    expect(
      legacy.existsSync() ? legacy.listSync().whereType<File>() : <File>[],
      isEmpty,
    );
    for (final file in Directory(
      'lib',
    ).listSync(recursive: true).whereType<File>()) {
      if (!file.path.endsWith('.dart')) continue;
      final content = file.readAsStringSync();
      expect(
        content,
        isNot(matches(r'WordPress|eu-json/|wp-json/|zib_other_data')),
        reason: file.path,
      );
      expect(
        content,
        isNot(matches(r'euframe_token|euframe_refresh|/api/auth/native')),
        reason: file.path,
      );
    }
  });
  test(
    'domain models and ports contain no Flutter, platform or wire-format dependencies',
    () {
      final files = Directory('lib/domain')
          .listSync(recursive: true)
          .whereType<File>()
          .where((f) => f.path.endsWith('.dart'));
      for (final file in files) {
        final source = file.readAsStringSync();
        expect(source, isNot(contains('package:flutter')), reason: file.path);
        expect(source, isNot(contains('/data/')), reason: file.path);
        expect(source, isNot(contains('/core/')), reason: file.path);
        expect(source, isNot(contains('fromJson')), reason: file.path);
        expect(source, isNot(contains('wireValue')), reason: file.path);
      }
    },
  );
  test('NEXT routes and schema stay inside the adapter', () {
    for (final file in Directory(
      'lib',
    ).listSync(recursive: true).whereType<File>()) {
      final path = file.path.replaceAll(r'\', '/');
      if (!path.endsWith('.dart') || path.startsWith('lib/data/next/')) {
        continue;
      }
      expect(
        file.readAsStringSync(),
        isNot(
          matches(
            r'/api/(v1|oauth|auth|content|forum|users|messages|interaction|collections|recommendations|moderation)',
          ),
        ),
        reason: path,
      );
    }
  });
  test(
    'views receive dependencies through constructors instead of importing the app container or adapters',
    () {
      for (final file in Directory(
        'lib/features',
      ).listSync(recursive: true).whereType<File>()) {
        if (!file.path.endsWith('.dart')) continue;
        final source = file.readAsStringSync();
        expect(
          source,
          isNot(matches(r"import '[^']*(/data/|app_dependencies|dart:io)")),
          reason: file.path,
        );
      }
    },
  );
}

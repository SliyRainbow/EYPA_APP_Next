import 'package:eypa/domain/models/content_section.dart';
import 'package:eypa/domain/models/danmaku_settings.dart';
import 'package:eypa/domain/models/list_equality.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('listEquals', () {
    test('returns true for empty lists', () {
      expect(listEquals<String>(const [], const []), isTrue);
      expect(listEquals<String>(<String>[], const []), isTrue);
    });

    test('returns true for identical list references', () {
      final list = ['alpha', 'beta'];
      expect(listEquals(list, list), isTrue);
    });

    test('returns true for distinct lists with equal elements in order', () {
      expect(listEquals(['a', 'b', 'c'], ['a', 'b', 'c']), isTrue);
      expect(listEquals([1, 2, 3], [1, 2, 3]), isTrue);
      expect(listEquals<int?>([1, null, 3], [1, null, 3]), isTrue);
    });

    test('returns false for lists of different lengths', () {
      expect(listEquals(['a'], ['a', 'b']), isFalse);
      expect(listEquals(['a', 'b'], ['a']), isFalse);
      expect(listEquals<String>(const [], ['a']), isFalse);
    });

    test('returns false for same elements in different order', () {
      expect(listEquals(['a', 'b'], ['b', 'a']), isFalse);
      expect(listEquals([1, 2, 3], [1, 3, 2]), isFalse);
    });

    test('returns false when any element differs', () {
      expect(listEquals(['a', 'b'], ['a', 'c']), isFalse);
      expect(listEquals<int?>([1, null], [1, 2]), isFalse);
    });
  });

  group('domain model equality using shared listEquals', () {
    test('SearchFilter compares tags and excludeTags by ordered elements', () {
      final a = SearchFilter(
        sort: SearchSort.newest,
        tags: ['music', 'vocal'],
        excludeTags: ['live'],
      );
      final b = SearchFilter(
        sort: SearchSort.newest,
        tags: List.of(['music', 'vocal']),
        excludeTags: List.of(['live']),
      );
      final reordered = SearchFilter(
        sort: SearchSort.newest,
        tags: ['vocal', 'music'],
        excludeTags: ['live'],
      );
      final differentExclude = SearchFilter(
        sort: SearchSort.newest,
        tags: ['music', 'vocal'],
        excludeTags: const [],
      );

      expect(a, equals(b));
      expect(a.hashCode, equals(b.hashCode));
      expect(a, isNot(equals(reordered)));
      expect(a, isNot(equals(differentExclude)));
    });

    test(
      'DanmakuSettings compares blockedKeywords and blockedRegexes by ordered elements',
      () {
        final a = DanmakuSettings(
          blockedKeywords: ['spoiler', 'ad'],
          blockedRegexes: [r'^\d+$', 'test.*'],
        );
        final b = DanmakuSettings(
          blockedKeywords: ['spoiler', 'ad'],
          blockedRegexes: [r'^\d+$', 'test.*'],
        );
        final reorderedKeywords = DanmakuSettings(
          blockedKeywords: ['ad', 'spoiler'],
          blockedRegexes: [r'^\d+$', 'test.*'],
        );
        final differentRegexes = DanmakuSettings(
          blockedKeywords: ['spoiler', 'ad'],
          blockedRegexes: [r'^\d+$'],
        );

        expect(a, equals(b));
        expect(a.hashCode, equals(b.hashCode));
        expect(a, isNot(equals(reorderedKeywords)));
        expect(a, isNot(equals(differentRegexes)));
      },
    );
  });
}

import 'dart:io';

import 'package:eypa/core/network/api_client.dart';
import 'package:eypa/core/utils/error_formatter.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('formatUserError', () {
    test('returns trimmed message for ApiException', () {
      expect(formatUserError(const ApiException('服务器繁忙')), '服务器繁忙');
      expect(formatUserError(const ApiException('  余额不足  ')), '余额不足');
    });

    test('falls back when ApiException message is blank', () {
      expect(formatUserError(const ApiException('')), '操作失败，请稍后重试');
      expect(
        formatUserError(const ApiException('   \n\t '), fallback: '加载失败，请稍后重试'),
        '加载失败，请稍后重试',
      );
    });

    test('masks generic Dart exceptions with localized fallback', () {
      expect(formatUserError(Exception('socket reset')), '操作失败，请稍后重试');
      expect(
        formatUserError(
          const FormatException('Unexpected character'),
          fallback: '加载失败，请稍后重试',
        ),
        '加载失败，请稍后重试',
      );
      expect(
        formatUserError(
          StateError('Bad state: no element'),
          fallback: '保存失败，请稍后重试',
        ),
        '保存失败，请稍后重试',
      );
      expect(formatUserError('raw string error'), '操作失败，请稍后重试');
    });
  });

  group('lib/features error formatting guardrail', () {
    test('contains no raw exception .toString() or raw \$e interpolations', () {
      final featuresDir = Directory('lib/features');
      expect(featuresDir.existsSync(), isTrue);

      final rawToString = RegExp(r'\b(e|exception|err|error)\.toString\(\)');
      final rawInterpolation = RegExp(
        r'''['"][^'"]*\$(?:\{(?:e|exception|err|error)\}|(?:e|exception|err|error)\b)''',
      );

      final violations = <String>[];
      for (final entity in featuresDir.listSync(recursive: true)) {
        if (entity is! File || !entity.path.endsWith('.dart')) continue;
        final lines = entity.readAsLinesSync();
        for (var i = 0; i < lines.length; i++) {
          final line = lines[i];
          if (rawToString.hasMatch(line) || rawInterpolation.hasMatch(line)) {
            violations.add('${entity.path}:${i + 1}: ${line.trim()}');
          }
        }
      }

      expect(
        violations,
        isEmpty,
        reason:
            'Use formatUserError(...) instead of raw exception strings in lib/features/:\n'
            '${violations.join('\n')}',
      );
    });
  });

  group('lib/data/next error message guardrail', () {
    test('contains no NEXT jargon inside ApiException literals', () {
      final nextDir = Directory('lib/data/next');
      expect(nextDir.existsSync(), isTrue);

      final nextApiException = RegExp(
        r'''ApiException\s*\(\s*(?:r?'[^']*NEXT[^']*'|r?"[^"]*NEXT[^"]*")''',
      );

      final violations = <String>[];
      for (final entity in nextDir.listSync(recursive: true)) {
        if (entity is! File || !entity.path.endsWith('.dart')) continue;
        final source = entity.readAsStringSync();
        for (final match in nextApiException.allMatches(source)) {
          final lineNumber =
              '\n'.allMatches(source.substring(0, match.start)).length + 1;
          final snippet = match.group(0)!.replaceAll(RegExp(r'\s+'), ' ');
          violations.add('${entity.path}:$lineNumber: $snippet');
        }
      }

      expect(
        violations,
        isEmpty,
        reason:
            'Do not expose internal NEXT jargon inside ApiException messages in lib/data/next/:\n'
            '${violations.join('\n')}',
      );
    });
  });
}

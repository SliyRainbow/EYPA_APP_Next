import 'dart:convert';
import 'dart:typed_data';

import 'subtitle_isolate_web.dart'
    if (dart.library.io) 'subtitle_isolate_io.dart';

/// Pure-Dart subtitle cue model and parsers for VTT, SRT, ASS, and SSA tracks.
class SubtitleCue {
  const SubtitleCue({
    required this.start,
    required this.end,
    required this.text,
  });

  final Duration start;
  final Duration end;
  final String text;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is SubtitleCue &&
          start == other.start &&
          end == other.end &&
          text == other.text;

  @override
  int get hashCode => Object.hash(start, end, text);

  @override
  String toString() => 'SubtitleCue($start -> $end, "$text")';
}

/// Result of querying a [SubtitleCueIndex] at a playback timestamp.
///
/// [cues] remains unchanged for every effective timestamp (`position + offset`)
/// in `[effective, validUntil)`, or `[effective, +∞)` when [validUntil] is
/// `null`.
class SubtitleCueLookup {
  const SubtitleCueLookup({required this.cues, required this.validUntil});

  /// Empty lookup result with no active cues and an unbounded validity window.
  static const empty = SubtitleCueLookup(cues: [], validUntil: null);

  final List<SubtitleCue> cues;

  /// Exclusive upper bound of effective playback time during which [cues]
  /// stays constant, or `null` when no later cue start or active cue end
  /// exists.
  final Duration? validUntil;
}

/// Immutable prefix-max index over a chronologically sorted list of
/// [SubtitleCue]s, supporting `O(log N + K)` active-cue lookups and
/// validity-window computation.
class SubtitleCueIndex {
  /// Builds an index in `O(N)` time from chronologically sorted [cues].
  factory SubtitleCueIndex(List<SubtitleCue> cues) {
    if (cues.isEmpty) return const SubtitleCueIndex._empty();
    final prefixMaxEnd = List<Duration>.filled(cues.length, Duration.zero);
    var runningMax = cues[0].end;
    prefixMaxEnd[0] = runningMax;
    for (var i = 1; i < cues.length; i++) {
      final end = cues[i].end;
      if (end > runningMax) {
        runningMax = end;
      }
      prefixMaxEnd[i] = runningMax;
    }
    return SubtitleCueIndex._(cues, prefixMaxEnd);
  }

  const SubtitleCueIndex._empty() : cues = const [], _prefixMaxEnd = const [];

  const SubtitleCueIndex._(this.cues, this._prefixMaxEnd);

  final List<SubtitleCue> cues;
  final List<Duration> _prefixMaxEnd;

  bool get isEmpty => cues.isEmpty;
  int get length => cues.length;

  /// Returns all cues active at [position] + [offset] together with the
  /// exclusive timestamp [SubtitleCueLookup.validUntil] at which the active
  /// set can next change.
  SubtitleCueLookup lookup(
    Duration position, {
    Duration offset = Duration.zero,
  }) {
    if (cues.isEmpty) return SubtitleCueLookup.empty;
    final effective = position + offset;
    if (effective < Duration.zero) {
      final firstStart = cues[0].start;
      return SubtitleCueLookup(
        cues: const [],
        validUntil: firstStart > Duration.zero ? firstStart : Duration.zero,
      );
    }

    // Upper-bound binary search: first index with cue.start > effective.
    var lo = 0;
    var hi = cues.length;
    while (lo < hi) {
      final mid = (lo + hi) >>> 1;
      if (cues[mid].start <= effective) {
        lo = mid + 1;
      } else {
        hi = mid;
      }
    }
    if (lo == 0) {
      return SubtitleCueLookup(cues: const [], validUntil: cues[0].start);
    }

    // Lower-bound binary search on monotonic prefixMaxEnd: first index in
    // [0, lo) whose prefix contains a cue ending after effective.
    var firstCandidate = 0;
    var candidateHi = lo;
    while (firstCandidate < candidateHi) {
      final mid = (firstCandidate + candidateHi) >>> 1;
      if (_prefixMaxEnd[mid] <= effective) {
        firstCandidate = mid + 1;
      } else {
        candidateHi = mid;
      }
    }

    Duration? validUntil = lo < cues.length ? cues[lo].start : null;
    if (firstCandidate >= lo) {
      return SubtitleCueLookup(cues: const [], validUntil: validUntil);
    }

    final active = <SubtitleCue>[];
    for (var i = firstCandidate; i < lo; i++) {
      final cue = cues[i];
      if (cue.end > effective) {
        active.add(cue);
        if (validUntil == null || cue.end < validUntil) {
          validUntil = cue.end;
        }
      }
    }
    if (active.isEmpty) {
      return SubtitleCueLookup(cues: const [], validUntil: validUntil);
    }
    return SubtitleCueLookup(cues: active, validUntil: validUntil);
  }

  /// Convenience wrapper returning only the active cues at [position] + [offset].
  List<SubtitleCue> activeCuesAt(
    Duration position, {
    Duration offset = Duration.zero,
  }) => lookup(position, offset: offset).cues;
}

abstract final class SubtitleParser {
  /// Default payload size (16 KiB) at or above which subtitle decoding and
  /// parsing are offloaded to a background isolate on IO targets.
  static const int defaultIsolateThreshold = 16 * 1024;

  static final RegExp _bomPattern = RegExp(r'^\uFEFF');
  static final RegExp _blankLineSplit = RegExp(r'\n[ \t]*\n+');
  static final RegExp _whitespacePattern = RegExp(r'\s+');
  static final RegExp _htmlTagPattern = RegExp(r'<[^>]*>');
  static final RegExp _vttSrtTimestampPattern = RegExp(
    r'^(?:(\d+):)?(\d{1,2}):(\d{1,2})(?:[.,](\d{1,3}))?$',
  );
  static final RegExp _assTimestampPattern = RegExp(
    r'^(\d+):(\d{1,2}):(\d{1,2})(?:[.,](\d{1,3}))?$',
  );
  static final RegExp _numericEntityPattern = RegExp(r'&#(\d+);');
  static final RegExp _hexEntityPattern = RegExp(
    r'&#x([0-9a-fA-F]+);',
    caseSensitive: false,
  );

  /// Decodes UTF-8 [bytes] (tolerating malformed byte sequences) and parses
  /// them into chronologically sorted [SubtitleCue]s.
  static List<SubtitleCue> parseBytes(
    Uint8List bytes, {
    required String format,
  }) => parse(utf8.decode(bytes, allowMalformed: true), format: format);

  /// Parses raw subtitle text into chronologically sorted [SubtitleCue]s.
  ///
  /// Payloads smaller than [isolateThreshold] UTF-16 code units run inline on
  /// the current isolate to avoid isolate spawn overhead; larger payloads are
  /// offloaded to a background isolate on IO targets.
  static Future<List<SubtitleCue>> parseAsync(
    String raw, {
    required String format,
    int isolateThreshold = defaultIsolateThreshold,
  }) async {
    if (raw.isEmpty) return const [];
    if (raw.length < isolateThreshold) {
      return parse(raw, format: format);
    }
    return runSubtitleIsolate(() => SubtitleParser.parse(raw, format: format));
  }

  /// Decodes UTF-8 [bytes] (tolerating malformed sequences) and parses them
  /// into chronologically sorted [SubtitleCue]s.
  ///
  /// Payloads smaller than [isolateThreshold] bytes run inline on the current
  /// isolate; payloads at or above [isolateThreshold] bytes are offloaded to a
  /// background isolate on IO targets.
  static Future<List<SubtitleCue>> parseBytesAsync(
    Uint8List bytes, {
    required String format,
    int isolateThreshold = defaultIsolateThreshold,
  }) async {
    if (bytes.isEmpty) return const [];
    if (bytes.length < isolateThreshold) {
      return parseBytes(bytes, format: format);
    }
    return runSubtitleIsolate(
      () => SubtitleParser.parseBytes(bytes, format: format),
    );
  }

  /// Parses raw UTF-8 subtitle text into chronologically sorted [SubtitleCue]s.
  static List<SubtitleCue> parse(String raw, {required String format}) {
    final normalized = raw
        .replaceFirst(_bomPattern, '')
        .replaceAll('\r\n', '\n')
        .replaceAll('\r', '\n')
        .trim();
    if (normalized.isEmpty) return const [];

    final upper = format.trim().toUpperCase();
    final List<SubtitleCue> cues;
    if (upper == 'VTT') {
      cues = parseVtt(normalized);
    } else if (upper == 'SRT') {
      cues = parseSrt(normalized);
    } else if (upper == 'ASS' || upper == 'SSA') {
      cues = parseAss(normalized);
    } else if (normalized.startsWith('WEBVTT')) {
      cues = parseVtt(normalized);
    } else if (normalized.contains('[Events]') ||
        normalized.contains('Dialogue:')) {
      cues = parseAss(normalized);
    } else {
      cues = parseSrt(normalized);
    }

    if (cues.length > 1) {
      cues.sort((a, b) {
        final byStart = a.start.compareTo(b.start);
        return byStart != 0 ? byStart : a.end.compareTo(b.end);
      });
    }
    return List.unmodifiable(cues);
  }

  /// Parses WebVTT content into timed cues.
  static List<SubtitleCue> parseVtt(String normalized) {
    final cues = <SubtitleCue>[];
    final blocks = normalized.split(_blankLineSplit);
    for (var i = 0; i < blocks.length; i++) {
      final block = blocks[i].trim();
      if (block.isEmpty) continue;
      final lines = block.split('\n');
      final firstLine = lines.first.trim();
      if (i == 0 && firstLine.startsWith('WEBVTT')) continue;
      if (firstLine.startsWith('NOTE') ||
          firstLine.startsWith('STYLE') ||
          firstLine.startsWith('REGION')) {
        continue;
      }

      final timingIndex = lines.indexWhere((line) => line.contains('-->'));
      if (timingIndex < 0) continue;

      final range = _parseTimingLine(lines[timingIndex]);
      if (range == null) continue;

      final bodyLines = lines.sublist(timingIndex + 1);
      final cleaned = _cleanMarkupLines(bodyLines, stripAssTags: false);
      if (cleaned.isEmpty) continue;

      cues.add(SubtitleCue(start: range.$1, end: range.$2, text: cleaned));
    }
    return cues;
  }

  /// Parses SubRip (SRT) content into timed cues.
  static List<SubtitleCue> parseSrt(String normalized) {
    final cues = <SubtitleCue>[];
    final blocks = normalized.split(_blankLineSplit);
    for (final rawBlock in blocks) {
      final block = rawBlock.trim();
      if (block.isEmpty) continue;
      final lines = block.split('\n');
      final timingIndex = lines.indexWhere((line) => line.contains('-->'));
      if (timingIndex < 0) continue;

      final range = _parseTimingLine(lines[timingIndex]);
      if (range == null) continue;

      final bodyLines = lines.sublist(timingIndex + 1);
      final cleaned = _cleanMarkupLines(bodyLines, stripAssTags: true);
      if (cleaned.isEmpty) continue;

      cues.add(SubtitleCue(start: range.$1, end: range.$2, text: cleaned));
    }
    return cues;
  }

  /// Parses Advanced SubStation Alpha (ASS/SSA) dialogue events into timed cues.
  static List<SubtitleCue> parseAss(String normalized) {
    final cues = <SubtitleCue>[];
    final lines = normalized.split('\n');

    var inEvents = false;
    var sawEventsHeader = false;
    var startIndex = 1;
    var endIndex = 2;
    var textIndex = 9;

    for (final rawLine in lines) {
      final line = rawLine.trim();
      if (line.isEmpty || line.startsWith(';')) continue;
      if (line.startsWith('[') && line.endsWith(']')) {
        inEvents = line.toLowerCase() == '[events]';
        if (inEvents) sawEventsHeader = true;
        continue;
      }
      if (sawEventsHeader && !inEvents) continue;

      final lower = line.toLowerCase();
      if (lower.startsWith('format:')) {
        final fields = line
            .substring(7)
            .split(',')
            .map((field) => field.trim().toLowerCase())
            .toList();
        final sIdx = fields.indexOf('start');
        final eIdx = fields.indexOf('end');
        final tIdx = fields.indexOf('text');
        if (sIdx >= 0) startIndex = sIdx;
        if (eIdx >= 0) endIndex = eIdx;
        if (tIdx >= 0) textIndex = tIdx;
        continue;
      }

      if (!lower.startsWith('dialogue:')) continue;
      final payload = line.substring(9).trimLeft();
      final columns = _splitAssColumns(payload, textIndex + 1);
      if (columns.length <= startIndex ||
          columns.length <= endIndex ||
          columns.length <= textIndex) {
        continue;
      }

      final start = _parseAssTimestamp(columns[startIndex].trim());
      final end = _parseAssTimestamp(columns[endIndex].trim());
      if (start == null || end == null || end <= start) continue;

      final cleaned = _cleanAssText(columns[textIndex]);
      if (cleaned.isEmpty) continue;

      cues.add(SubtitleCue(start: start, end: end, text: cleaned));
    }
    return cues;
  }

  /// Returns all cues active at [position] + [offset] from a chronologically
  /// sorted [cues] list.
  static List<SubtitleCue> activeCuesAt(
    List<SubtitleCue> cues,
    Duration position, {
    Duration offset = Duration.zero,
  }) {
    if (cues.isEmpty) return const [];
    final effective = position + offset;
    if (effective < Duration.zero) return const [];

    // Upper-bound binary search: first index with cue.start > effective.
    var lo = 0;
    var hi = cues.length;
    while (lo < hi) {
      final mid = (lo + hi) >>> 1;
      if (cues[mid].start <= effective) {
        lo = mid + 1;
      } else {
        hi = mid;
      }
    }
    if (lo == 0) return const [];

    final active = <SubtitleCue>[];
    for (var i = 0; i < lo; i++) {
      final cue = cues[i];
      if (cue.end > effective) {
        active.add(cue);
      }
    }
    return active;
  }

  static (Duration, Duration)? _parseTimingLine(String line) {
    final arrowIndex = line.indexOf('-->');
    if (arrowIndex < 0) return null;
    final left = line.substring(0, arrowIndex).trim();
    final rightPart = line.substring(arrowIndex + 3).trim();
    if (left.isEmpty || rightPart.isEmpty) return null;
    // Strip optional VTT cue settings after the end timestamp.
    final rightToken = rightPart.split(_whitespacePattern).first;
    final start = _parseVttSrtTimestamp(left);
    final end = _parseVttSrtTimestamp(rightToken);
    if (start == null || end == null || end <= start) return null;
    return (start, end);
  }

  static Duration? _parseVttSrtTimestamp(String token) {
    final match = _vttSrtTimestampPattern.firstMatch(token);
    if (match == null) return null;
    final hours = match.group(1) != null ? int.parse(match.group(1)!) : 0;
    final minutes = int.parse(match.group(2)!);
    final seconds = int.parse(match.group(3)!);
    if (minutes >= 60 || seconds >= 60) return null;
    final frac = match.group(4);
    final millis = _parseFractionalMs(frac);
    return Duration(
      hours: hours,
      minutes: minutes,
      seconds: seconds,
      milliseconds: millis,
    );
  }

  static Duration? _parseAssTimestamp(String token) {
    final match = _assTimestampPattern.firstMatch(token);
    if (match == null) return null;
    final hours = int.parse(match.group(1)!);
    final minutes = int.parse(match.group(2)!);
    final seconds = int.parse(match.group(3)!);
    if (minutes >= 60 || seconds >= 60) return null;
    final frac = match.group(4);
    final millis = _parseFractionalMs(frac);
    return Duration(
      hours: hours,
      minutes: minutes,
      seconds: seconds,
      milliseconds: millis,
    );
  }

  static int _parseFractionalMs(String? frac) {
    if (frac == null || frac.isEmpty) return 0;
    return switch (frac.length) {
      1 => int.parse(frac) * 100,
      2 => int.parse(frac) * 10,
      _ => int.parse(frac.substring(0, 3)),
    };
  }

  static List<String> _splitAssColumns(String payload, int maxParts) {
    final result = <String>[];
    var start = 0;
    for (var i = 0; i < payload.length && result.length < maxParts - 1; i++) {
      if (payload.codeUnitAt(i) == 44) {
        result.add(payload.substring(start, i));
        start = i + 1;
      }
    }
    result.add(payload.substring(start));
    return result;
  }

  static String _cleanMarkupLines(
    List<String> lines, {
    required bool stripAssTags,
  }) {
    final cleaned = <String>[];
    for (final rawLine in lines) {
      var line = rawLine.replaceAll(_htmlTagPattern, '');
      if (stripAssTags) {
        line = _stripAssTags(line, stripDrawingBlocks: false);
      }
      line = _decodeHtmlEntities(line).trim();
      if (line.isNotEmpty) {
        cleaned.add(line);
      }
    }
    return cleaned.join('\n');
  }

  static String _cleanAssText(String raw) {
    var text = _stripAssTags(raw, stripDrawingBlocks: true);
    text = text
        .replaceAll(r'\N', '\n')
        .replaceAll(r'\n', '\n')
        .replaceAll(r'\h', ' ');
    final lines = <String>[];
    for (final rawLine in text.split('\n')) {
      final trimmed = rawLine.trim();
      if (trimmed.isNotEmpty) {
        lines.add(trimmed);
      }
    }
    return lines.join('\n');
  }

  /// Strips closed `{...}` ASS override blocks (and, when [stripDrawingBlocks]
  /// is `true`, vector drawing content between `\p[1-9]` and `\p0` or end of
  /// line) in guaranteed `O(n)` linear time without regex backtracking.
  static String _stripAssTags(
    String input, {
    required bool stripDrawingBlocks,
  }) {
    var openIndex = input.indexOf('{');
    if (openIndex < 0) return input;

    final buffer = StringBuffer();
    var cursor = 0;
    var inDrawingMode = false;

    while (openIndex >= 0) {
      final closeIndex = input.indexOf('}', openIndex + 1);
      if (closeIndex < 0) {
        if (!inDrawingMode && cursor < input.length) {
          buffer.write(input.substring(cursor));
        }
        cursor = input.length;
        break;
      }

      if (!inDrawingMode && openIndex > cursor) {
        buffer.write(input.substring(cursor, openIndex));
      }

      if (stripDrawingBlocks) {
        inDrawingMode = _updateDrawingMode(
          input,
          openIndex + 1,
          closeIndex,
          inDrawingMode,
        );
      }

      cursor = closeIndex + 1;
      openIndex = input.indexOf('{', cursor);
    }

    if (!inDrawingMode && cursor < input.length) {
      buffer.write(input.substring(cursor));
    }

    return buffer.toString();
  }

  /// Scans the interior `[start, end)` of a closed `{...}` ASS override block
  /// left-to-right for case-insensitive `\p<digits>` tags (`0` disables drawing
  /// mode, non-zero enables it) without matching longer tags such as `\pos`.
  static bool _updateDrawingMode(
    String input,
    int start,
    int end,
    bool currentMode,
  ) {
    var inDrawingMode = currentMode;
    for (var i = start; i + 2 < end; i++) {
      if (input.codeUnitAt(i) != 0x5C) continue; // '\'
      final next = input.codeUnitAt(i + 1);
      if (next != 0x70 && next != 0x50) continue; // 'p' or 'P'
      final digit = input.codeUnitAt(i + 2);
      if (digit >= 0x30 && digit <= 0x39) {
        var nonZero = digit != 0x30;
        var j = i + 3;
        while (j < end) {
          final d = input.codeUnitAt(j);
          if (d < 0x30 || d > 0x39) break;
          if (d != 0x30) nonZero = true;
          j++;
        }
        inDrawingMode = nonZero;
        i = j - 1;
      }
    }
    return inDrawingMode;
  }

  static String _decodeHtmlEntities(String input) {
    if (!input.contains('&')) return input;
    var result = input
        .replaceAll('&nbsp;', ' ')
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .replaceAll('&quot;', '"')
        .replaceAll('&apos;', "'")
        .replaceAll('&#39;', "'");
    result = result.replaceAllMapped(_numericEntityPattern, (m) {
      final code = int.tryParse(m.group(1)!);
      return code != null && code > 0 && code <= 0x10FFFF
          ? String.fromCharCode(code)
          : m.group(0)!;
    });
    result = result.replaceAllMapped(_hexEntityPattern, (m) {
      final code = int.tryParse(m.group(1)!, radix: 16);
      return code != null && code > 0 && code <= 0x10FFFF
          ? String.fromCharCode(code)
          : m.group(0)!;
    });
    return result.replaceAll('&amp;', '&');
  }
}

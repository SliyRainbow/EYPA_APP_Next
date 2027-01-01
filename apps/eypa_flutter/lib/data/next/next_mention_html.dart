import 'dart:convert';
import '../../domain/models/comment.dart';

/// Escapes plain paragraph text for HTML element bodies and converts `\n`
/// line breaks into `<br>` tags.
String escapeNextParagraphText(String text) => const HtmlEscape(
  HtmlEscapeMode.element,
).convert(text).replaceAll('\n', '<br>');

/// Serializes [source] (or the slice `[start, end)`) with [claims] into a
/// single `<p>...</p>` HTML block containing `<span data-mention="...">@name</span>`
/// tags.
///
/// Claims outside `[start, end)`, empty/inverted ranges (`claim.start >= claim.end`),
/// or overlapping claims are safely skipped. Out-of-order claims are sorted by
/// start offset before slicing.
String serializeNextMentionParagraphHtml(
  String source, {
  Iterable<CommentMentionClaim> claims = const [],
  int start = 0,
  int? end,
}) {
  final effectiveStart = start.clamp(0, source.length);
  final effectiveEnd = (end ?? source.length).clamp(
    effectiveStart,
    source.length,
  );

  final inRange = <CommentMentionClaim>[];
  var isSorted = true;
  var prevStart = -1;
  for (final claim in claims) {
    if (claim.start < effectiveStart ||
        claim.end > effectiveEnd ||
        claim.start >= claim.end) {
      continue;
    }
    if (claim.start < prevStart) {
      isSorted = false;
    }
    prevStart = claim.start;
    inRange.add(claim);
  }

  if (inRange.isEmpty) {
    final slice = (effectiveStart == 0 && effectiveEnd == source.length)
        ? source
        : source.substring(effectiveStart, effectiveEnd);
    return '<p>${escapeNextParagraphText(slice)}</p>';
  }

  if (!isSorted) {
    inRange.sort((left, right) {
      final byStart = left.start.compareTo(right.start);
      if (byStart != 0) return byStart;
      return left.end.compareTo(right.end);
    });
  }

  final buffer = StringBuffer('<p>');
  var cursor = effectiveStart;
  for (final claim in inRange) {
    if (claim.start < cursor) continue;
    buffer.write(
      escapeNextParagraphText(source.substring(cursor, claim.start)),
    );
    buffer.write(
      '<span data-mention="${claim.id}">@${escapeNextParagraphText(claim.name)}</span>',
    );
    cursor = claim.end;
  }
  buffer.write(escapeNextParagraphText(source.substring(cursor, effectiveEnd)));
  buffer.write('</p>');
  return buffer.toString();
}

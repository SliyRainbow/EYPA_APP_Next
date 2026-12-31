import 'package:flutter/material.dart';
import '../../domain/models/message_content.dart';

/// Matches `@username` tokens that are not preceded by email-like characters
/// (such as `alice@example.com`).
final RegExp commentMentionTokenPattern = RegExp(
  r'''(?<![A-Za-z0-9._%+-])@([^\s@，。！？、；：“”‘’"'（）()\[\]{}<>,.!?;:]+)''',
);

/// Splits [text] into plain and highlighted `@username` [TextSpan]s.
List<InlineSpan> buildMentionTextSpans(
  String text, {
  required TextStyle? mentionStyle,
}) {
  if (text.isEmpty || !text.contains('@')) {
    return [TextSpan(text: text)];
  }
  final spans = <InlineSpan>[];
  var cursor = 0;
  for (final match in commentMentionTokenPattern.allMatches(text)) {
    if (match.start > cursor) {
      spans.add(TextSpan(text: text.substring(cursor, match.start)));
    }
    spans.add(TextSpan(text: match.group(0), style: mentionStyle));
    cursor = match.end;
  }
  if (cursor < text.length) {
    spans.add(TextSpan(text: text.substring(cursor)));
  }
  return spans;
}

/// Shared inline picture-smiley and text renderer used across private chat,
/// article comments, and forum reply floors.
class SmileyRichText extends StatelessWidget {
  const SmileyRichText({
    super.key,
    required this.text,
    required this.parts,
    this.style,
    this.smileyBaseSize = 26,
    this.selectable = false,
    this.highlightMentions = false,
    this.mentionStyle,
  });

  final String text;
  final List<MessagePart> parts;
  final TextStyle? style;
  final double smileyBaseSize;
  final bool selectable;
  final bool highlightMentions;
  final TextStyle? mentionStyle;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final effectiveStyle = style ?? theme.textTheme.bodyMedium;
    final effectiveMentionStyle = highlightMentions
        ? (mentionStyle ??
              effectiveStyle?.copyWith(
                color: theme.colorScheme.primary,
                fontWeight: FontWeight.w600,
              ) ??
              TextStyle(
                color: theme.colorScheme.primary,
                fontWeight: FontWeight.w600,
              ))
        : null;
    final hasSmiley = parts.any((part) => part is MessageSmiley);
    final hasMentionHighlight =
        highlightMentions && commentMentionTokenPattern.hasMatch(text);
    if (!hasSmiley && !hasMentionHighlight) {
      return selectable
          ? SelectableText(text, style: effectiveStyle)
          : Text(text, style: effectiveStyle);
    }
    if (!hasSmiley) {
      final rich = Text.rich(
        TextSpan(
          children: buildMentionTextSpans(
            text,
            mentionStyle: effectiveMentionStyle,
          ),
        ),
        style: effectiveStyle,
      );
      return selectable ? SelectionArea(child: rich) : rich;
    }
    final size = MediaQuery.textScalerOf(context).scale(smileyBaseSize);
    final rich = Text.rich(
      TextSpan(
        children: [
          for (final part in parts)
            if (part is MessageSmiley)
              WidgetSpan(
                alignment: PlaceholderAlignment.middle,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 1),
                  child: Semantics(
                    label: '表情 ${part.smiley.label}',
                    child: Image.asset(
                      part.smiley.asset,
                      width: size,
                      height: size,
                      fit: BoxFit.contain,
                      excludeFromSemantics: true,
                      errorBuilder: (_, _, _) =>
                          Text(part.text, style: effectiveStyle),
                    ),
                  ),
                ),
              )
            else if (highlightMentions)
              ...buildMentionTextSpans(
                part.text,
                mentionStyle: effectiveMentionStyle,
              )
            else
              TextSpan(text: part.text),
        ],
      ),
      style: effectiveStyle,
    );
    return selectable ? SelectionArea(child: rich) : rich;
  }
}

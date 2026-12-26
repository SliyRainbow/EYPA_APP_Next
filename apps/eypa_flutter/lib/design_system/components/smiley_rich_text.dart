import 'package:flutter/material.dart';
import '../../domain/models/message_content.dart';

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
  });

  final String text;
  final List<MessagePart> parts;
  final TextStyle? style;
  final double smileyBaseSize;
  final bool selectable;

  @override
  Widget build(BuildContext context) {
    final effectiveStyle = style ?? Theme.of(context).textTheme.bodyMedium;
    if (!parts.any((part) => part is MessageSmiley)) {
      return selectable
          ? SelectableText(text, style: effectiveStyle)
          : Text(text, style: effectiveStyle);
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
            else
              TextSpan(text: part.text),
        ],
      ),
      style: effectiveStyle,
    );
    return selectable ? SelectionArea(child: rich) : rich;
  }
}

import 'package:flutter/material.dart';
import '../../domain/models/message_content.dart';
import '../../domain/models/message_summary.dart';

class ChatMessageText extends StatelessWidget {
  const ChatMessageText({
    super.key,
    required this.message,
    this.selectable = true,
  });
  final ChatMessage message;
  final bool selectable;
  @override
  Widget build(BuildContext context) {
    final style = Theme.of(context).textTheme.bodyLarge;
    if (!message.parts.any((part) => part is MessageSmiley)) {
      return selectable
          ? SelectableText(message.text, style: style)
          : Text(message.text, style: style);
    }
    final size = MediaQuery.textScalerOf(context).scale(28);
    final rich = Text.rich(
      TextSpan(
        children: [
          for (final part in message.parts)
            if (part is MessageSmiley)
              WidgetSpan(
                alignment: PlaceholderAlignment.middle,
                child: Semantics(
                  label: '表情 ${part.smiley.label}',
                  child: Image.asset(
                    part.smiley.asset,
                    width: size,
                    height: size,
                    fit: BoxFit.contain,
                    excludeFromSemantics: true,
                    errorBuilder: (_, _, _) => Text(part.text, style: style),
                  ),
                ),
              )
            else
              TextSpan(text: part.text),
        ],
      ),
      style: style,
    );
    return selectable ? SelectionArea(child: rich) : rich;
  }
}

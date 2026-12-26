class Smiley {
  const Smiley(this.code, this.asset, this.label);
  final String code, asset, label;
}

class SmileyCategory {
  const SmileyCategory(this.name, this.items);
  final String name;
  final List<Smiley> items;
}

sealed class MessagePart {
  const MessagePart(this.text);
  final String text;
}

class MessageText extends MessagePart {
  const MessageText(super.text);
}

class MessageSmiley extends MessagePart {
  const MessageSmiley(super.text, this.smiley);
  final Smiley smiley;
}

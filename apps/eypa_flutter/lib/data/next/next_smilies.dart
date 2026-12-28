import 'dart:convert';
import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html;
import '../../domain/models/message_content.dart';
import 'next_smiley_catalog.dart';

final _catalog = {
  for (final group in nextSmileyCategories)
    group.name: {for (final item in group.items) item.label: item},
};
final _byFile = <String, Smiley>{
  for (final group in nextSmileyCategories)
    for (final item in group.items) item.label: item,
};
const _aliases = {
  'fs1.gif': 'fluttershy.png',
  'pp1.gif': 'pp_smile.gif',
  'rd1.gif': 'rdsmile.png',
  'ts1.gif': 'ts_peaceful.gif',
};
final _pattern = RegExp(r'\[(?:g=)?([^\[\]/]+)/([^\[\]/]+)\]');
final _smileySrcPattern = RegExp(r'^/smilies/([^/?#]+)/([^/?#]+)$');

Smiley? _lookupSmiley(String group, String file) =>
    _catalog[group]?[file] ?? _byFile[file] ?? _byFile[_aliases[file]];

/// Match the website's catalog and history aliases. Unknown codes remain text;
/// a message can never supply an image path or arbitrary remote image URL.
List<MessagePart> nextMessageParts(String text) {
  final parts = <MessagePart>[];
  var cursor = 0;
  for (final match in _pattern.allMatches(text)) {
    final group = match[1]!, file = match[2]!;
    final smiley = _lookupSmiley(group, file);
    if (smiley == null) continue;
    if (match.start > cursor) {
      parts.add(MessageText(text.substring(cursor, match.start)));
    }
    parts.add(MessageSmiley(match[0]!, smiley));
    cursor = match.end;
  }
  if (cursor < text.length) parts.add(MessageText(text.substring(cursor)));
  return List.unmodifiable(parts);
}

String nextMessagePreview(String text) => nextMessageParts(
  text,
).map((part) => part is MessageSmiley ? '[表情]' : part.text).join();

/// Replaces `/smilies/{cat}/{file}` image elements in [fragment] with
/// `[g=分类/文件]` shortcodes, removing nodes whose URI escapes are malformed.
void nextReplaceHtmlSmileyImages(dom.DocumentFragment fragment) {
  for (final img in fragment.querySelectorAll('img[src]')) {
    final src = img.attributes['src'] ?? '';
    final match = _smileySrcPattern.firstMatch(src);
    if (match == null) continue;
    try {
      final cat = Uri.decodeComponent(match[1]!);
      final file = Uri.decodeComponent(match[2]!);
      img.replaceWith(dom.Text('[g=$cat/$file]'));
    } on ArgumentError {
      img.remove();
    }
  }
}

/// Converts catalogued `[g=分类/文件]` shortcodes in HTML text nodes (outside
/// `<pre>`/`<code>`) and `/smilies/分类/文件` `<img>` tags into safe local asset
/// markers `<img data-eypa-smiley="assets/smilies/..." alt="...">` for [ResourceBody].
String nextExpandHtmlSmilies(String rawHtml) {
  if (rawHtml.isEmpty ||
      (!rawHtml.contains('[') && !rawHtml.contains('/smilies/'))) {
    return rawHtml;
  }
  final fragment = html.parseFragment(rawHtml);
  for (final img in fragment.querySelectorAll('img[src]')) {
    final src = img.attributes['src'] ?? '';
    final match = _smileySrcPattern.firstMatch(src);
    if (match == null) continue;
    try {
      final group = Uri.decodeComponent(match[1]!);
      final file = Uri.decodeComponent(match[2]!);
      final smiley = _lookupSmiley(group, file);
      if (smiley != null) {
        img.attributes
          ..remove('src')
          ..['data-eypa-smiley'] = smiley.asset
          ..['alt'] = smiley.label;
      }
    } on ArgumentError {
      // Leave malformed URI escapes untouched for ResourceBody's sanitizer.
    }
  }
  _expandTextNodes(fragment);
  return fragment.outerHtml;
}

void _expandTextNodes(dom.Node parent) {
  if (parent is dom.Element &&
      const {'pre', 'code', 'script', 'style'}.contains(parent.localName)) {
    return;
  }
  final children = List<dom.Node>.of(parent.nodes);
  for (final child in children) {
    if (child is dom.Text) {
      final parts = nextMessageParts(child.text);
      if (!parts.any((part) => part is MessageSmiley)) continue;
      final index = parent.nodes.indexOf(child);
      if (index < 0) continue;
      final esc = const HtmlEscape(HtmlEscapeMode.attribute);
      final replacement = html.parseFragment(
        parts
            .map(
              (part) => part is MessageSmiley
                  ? '<img data-eypa-smiley="${esc.convert(part.smiley.asset)}" alt="${esc.convert(part.smiley.label)}">'
                  : const HtmlEscape(HtmlEscapeMode.element).convert(part.text),
            )
            .join(),
      );
      parent.nodes.removeAt(index);
      parent.nodes.insertAll(index, replacement.nodes.toList());
    } else {
      _expandTextNodes(child);
    }
  }
}

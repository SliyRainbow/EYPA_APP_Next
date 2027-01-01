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

/// Expands `/smilies/{group}/{file}` `<img>` tags and catalogued
/// `[g=分类/文件]` shortcodes in [fragment] text nodes (outside
/// `<pre>`, `<code>`, `<script>`, and `<style>`) into safe local asset markers
/// `<img data-eypa-smiley="assets/smilies/..." alt="...">` in place.
void expandSmiliesInFragment(dom.DocumentFragment fragment) {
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
}

/// Converts catalogued `[g=分类/文件]` shortcodes in HTML text nodes (outside
/// `<pre>`/`<code>`) and `/smilies/分类/文件` `<img>` tags into safe local asset
/// markers `<img data-eypa-smiley="assets/smilies/..." alt="...">` for [ResourceBody].
String nextExpandHtmlSmilies(String rawHtml) {
  if (rawHtml.isEmpty ||
      (!_pattern.hasMatch(rawHtml) && !rawHtml.contains('/smilies/'))) {
    return rawHtml;
  }
  final fragment = html.parseFragment(rawHtml);
  expandSmiliesInFragment(fragment);
  return fragment.outerHtml;
}

void _expandTextNodes(dom.Node parent) {
  if (parent is dom.Element &&
      const {'pre', 'code', 'script', 'style'}.contains(parent.localName)) {
    return;
  }
  final nodes = parent.nodes;
  for (var i = 0; i < nodes.length; i++) {
    final child = nodes[i];
    if (child is dom.Text) {
      final text = child.text;
      if (!_pattern.hasMatch(text)) continue;
      final parts = nextMessageParts(text);
      if (!parts.any((part) => part is MessageSmiley)) continue;
      final replacement = <dom.Node>[
        for (final part in parts)
          if (part is MessageSmiley)
            dom.Element.tag('img')
              ..attributes['data-eypa-smiley'] = part.smiley.asset
              ..attributes['alt'] = part.smiley.label
          else
            dom.Text(part.text),
      ];
      nodes.removeAt(i);
      nodes.insertAll(i, replacement);
      i += replacement.length - 1;
    } else {
      _expandTextNodes(child);
    }
  }
}

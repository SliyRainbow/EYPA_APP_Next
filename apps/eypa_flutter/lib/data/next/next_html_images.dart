import 'dart:convert';
import 'package:html/dom.dart' as dom;

/// Allows absolute `http(s)` URLs (without whitespace or HTML delimiter
/// characters) or internal `/api/v1/media/...` paths without path traversal.
final _safeHttpImagePattern = RegExp(
  r'''^https?://[^\s"'<>]+$''',
  caseSensitive: false,
);
final _safeInternalMediaPattern = RegExp(r'^/api/v1/media/(?!.*\.\.)[\w./-]+$');

bool isSafeNextImageUrl(String rawUrl) {
  final url = rawUrl.trim();
  if (url.isEmpty || url.startsWith('//')) return false;
  return _safeHttpImagePattern.hasMatch(url) ||
      _safeInternalMediaPattern.hasMatch(url);
}

/// Extracts safe non-smiley `<img>` URLs from [fragment] in document order.
/// Call `nextReplaceHtmlSmileyImages(fragment)` first if smiley images should
/// be converted to shortcodes instead of ignored.
List<String> extractNextHtmlImageUrls(dom.DocumentFragment fragment) {
  final urls = <String>[];
  for (final img in fragment.querySelectorAll('img[src]')) {
    final src = (img.attributes['src'] ?? '').trim();
    if (src.isEmpty || src.startsWith('/smilies/')) continue;
    if (isSafeNextImageUrl(src)) {
      urls.add(src);
    }
  }
  return List.unmodifiable(urls);
}

/// Serializes validated image URLs into `<p><img ...></p>` blocks matching
/// web `commentTextToHtml`.
String serializeNextHtmlImageTags(Iterable<String> urls) {
  const esc = HtmlEscape(HtmlEscapeMode.attribute);
  final buffer = StringBuffer();
  for (final rawUrl in urls) {
    final url = rawUrl.trim();
    if (!isSafeNextImageUrl(url)) continue;
    buffer.write(
      '<p><img src="${esc.convert(url)}" alt="" loading="lazy" decoding="async"></p>',
    );
  }
  return buffer.toString();
}

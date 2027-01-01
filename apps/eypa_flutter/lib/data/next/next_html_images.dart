import 'dart:convert';
import 'package:html/dom.dart' as dom;
import '../../core/network/api_client.dart';
import '../../domain/models/user_center.dart';
import 'next_media_uploader.dart';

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

/// Uploads [image] as a public image and ensures the returned URL satisfies
/// [isSafeNextImageUrl].
Future<String> uploadSafeNextPublicImage(
  NextMediaUploader uploader,
  UploadableImage image,
) async {
  final url = await uploader.uploadPublicImage(image);
  if (!isSafeNextImageUrl(url)) {
    throw const ApiException('服务器返回了无效的图片地址');
  }
  return url;
}

/// Validates an attachment URL list against [maxCount] and [isSafeNextImageUrl],
/// trimming surrounding whitespace and skipping empty entries.
List<String> validateNextImageUrls(
  List<String> images, {
  required int maxCount,
  required String maxCountMessage,
}) {
  if (images.length > maxCount) {
    throw ApiException(maxCountMessage);
  }
  final valid = <String>[];
  for (final raw in images) {
    final url = raw.trim();
    if (url.isEmpty) continue;
    if (!isSafeNextImageUrl(url)) {
      throw const ApiException('包含无效的图片地址');
    }
    valid.add(url);
  }
  return valid;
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

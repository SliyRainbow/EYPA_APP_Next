import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_widget_from_html_core/flutter_widget_from_html_core.dart';
import 'package:html/parser.dart' as html;

import 'package:eypa/core/media/media_image_cache.dart';
import 'package:eypa/core/utils/clipboard_utils.dart';
import 'package:eypa/core/utils/html_smilies.dart';
import 'package:eypa/core/utils/snackbar_utils.dart';
import 'package:eypa/design_system/components/media_image.dart';

/// Character-length threshold at or above which [ResourceBody] offloads HTML
/// sanitization to a background isolate via [compute].
const int htmlSanitizeIsolateThreshold = 4096;

String _sanitizeHtml(String raw) {
  if (raw.isEmpty) return '';
  final fragment = html.parseFragment(raw);
  for (final element in fragment.querySelectorAll(
    'script,style,iframe,object,embed,form',
  )) {
    element.remove();
  }
  // Keep naked source URLs readable in a narrow article column. The original
  // destination remains available in the link sheet, after validation.
  for (final link in fragment.querySelectorAll('a[href]')) {
    final href = link.attributes['href']!;
    final uri = Uri.tryParse(href);
    if (uri != null &&
        ['http', 'https'].contains(uri.scheme) &&
        link.text.trim() == href) {
      link.text = uri.host;
    }
  }
  expandSmiliesInFragment(fragment);
  return fragment.outerHtml;
}

Future<String> _computeSanitizeHtml(String raw) => compute(_sanitizeHtml, raw);

/// Render published HTML without executing web content. Media always uses the
/// same authorization path as covers, avatars and profile images.
///
/// Sanitizes and normalizes HTML once per [content] value so route transition
/// animations and parent rebuilds never re-parse the DOM synchronously. Large
/// payloads (>= [htmlSanitizeIsolateThreshold] characters) are offloaded to a
/// background isolate via [compute].
class ResourceBody extends StatefulWidget {
  const ResourceBody({
    super.key,
    required this.content,
    required this.images,
    this.asSliver = false,
    this.textStyle,
    @visibleForTesting this.sanitizeAsync,
  });

  final String content;
  final MediaImageCache images;
  final bool asSliver;
  final TextStyle? textStyle;

  /// Optional async sanitizer override used in tests to deterministically
  /// control background sanitization completion order.
  @visibleForTesting
  final Future<String> Function(String raw)? sanitizeAsync;

  @visibleForTesting
  static String sanitizeHtmlSync(String raw) => _sanitizeHtml(raw);

  @visibleForTesting
  static Future<String> sanitizeHtmlAsync(String raw) {
    if (raw.length < htmlSanitizeIsolateThreshold) {
      return SynchronousFuture<String>(_sanitizeHtml(raw));
    }
    return compute(_sanitizeHtml, raw);
  }

  @override
  State<ResourceBody> createState() => _ResourceBodyState();
}

class _ResourceBodyState extends State<ResourceBody> {
  String? _sanitizedHtml;
  int _sanitizeGeneration = 0;

  Color? _cachedPrimaryColor;
  CustomStylesBuilder? _cachedStylesBuilder;

  ColorScheme? _cachedColorScheme;
  TextStyle? _cachedBodyMedium;
  MediaImageCache? _cachedImages;
  CustomWidgetBuilder? _cachedWidgetBuilder;

  late final Future<bool> Function(String) _onTapUrl = _handleTapUrl;

  @override
  void initState() {
    super.initState();
    _scheduleSanitize(widget.content);
  }

  @override
  void didUpdateWidget(covariant ResourceBody oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.content != widget.content) {
      _scheduleSanitize(widget.content);
    }
  }

  void _scheduleSanitize(String raw) {
    final generation = ++_sanitizeGeneration;
    if (raw.length < htmlSanitizeIsolateThreshold) {
      _sanitizedHtml = _sanitizeHtml(raw);
      return;
    }
    _sanitizedHtml = null;
    final runner = widget.sanitizeAsync ?? _computeSanitizeHtml;
    unawaited(_runAsyncSanitize(runner, raw, generation));
  }

  Future<void> _runAsyncSanitize(
    Future<String> Function(String raw) runner,
    String raw,
    int generation,
  ) async {
    final sanitized = await runner(raw);
    if (!mounted || generation != _sanitizeGeneration) return;
    setState(() {
      _sanitizedHtml = sanitized;
    });
  }

  static final RegExp _bundledSmileyAsset = RegExp(
    r'^assets/smilies/(?:classic|pony)/[A-Za-z0-9_.-]+\.(?:gif|png|webp)$',
  );

  static String _lockedLabel(String rule) => switch (rule.toLowerCase()) {
    'signin' => '此处隐藏内容需登录后查看',
    'reply' => '此处隐藏内容需回复后查看',
    'vip' || 'pass' => '此处隐藏内容需持有通行证后查看',
    'pay' => '此处为付费解锁内容，请前往网页端查看',
    _ => '此处包含受保护的隐藏内容',
  };

  void _ensureHandlers(ThemeData theme) {
    final scheme = theme.colorScheme;
    if (_cachedStylesBuilder == null || _cachedPrimaryColor != scheme.primary) {
      _cachedPrimaryColor = scheme.primary;
      final quoteBorderHex = (scheme.primary.toARGB32() & 0xFFFFFF)
          .toRadixString(16)
          .padLeft(6, '0');
      _cachedStylesBuilder = (element) => {
        'font-family': 'inherit',
        if (const [
          'h1',
          'h2',
          'h3',
          'h4',
          'h5',
          'h6',
        ].contains(element.localName)) ...{
          'font-size': element.localName == 'h1' || element.localName == 'h2'
              ? '19px'
              : '17px',
          'font-weight': '600',
          'line-height': '1.45',
          'margin': '16px 0 8px',
        },
        if (element.localName == 'p') 'margin': '0 0 12px',
        if (element.localName == 'blockquote') ...{
          'margin': '12px 0',
          'padding': '4px 12px',
          'border-left': '3px solid #$quoteBorderHex',
        },
        if (element.localName == 'pre') ...{
          'white-space': 'pre-wrap',
          'font-size': '14px',
        },
      };
    }

    final bodyMedium = theme.textTheme.bodyMedium;
    final images = widget.images;
    if (_cachedWidgetBuilder == null ||
        _cachedColorScheme != scheme ||
        _cachedBodyMedium != bodyMedium ||
        !identical(_cachedImages, images)) {
      _cachedColorScheme = scheme;
      _cachedBodyMedium = bodyMedium;
      _cachedImages = images;
      _cachedWidgetBuilder = (element) {
        if (element.localName == 'div' &&
            element.attributes.containsKey('data-hide-locked')) {
          final rule = element.attributes['data-hide-locked'] ?? '';
          return Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              decoration: BoxDecoration(
                color: scheme.surfaceContainerHigh,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                children: [
                  Icon(Icons.lock_outline, size: 18, color: scheme.primary),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      _lockedLabel(rule),
                      style: bodyMedium?.copyWith(
                        color: scheme.onSurfaceVariant,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
        }
        if (element.localName != 'img') return null;
        final smileyAsset = element.attributes['data-eypa-smiley'] ?? '';
        if (smileyAsset.isNotEmpty &&
            _bundledSmileyAsset.hasMatch(smileyAsset)) {
          final size = MediaQuery.textScalerOf(context).scale(24);
          return InlineCustomWidget(
            alignment: PlaceholderAlignment.middle,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 1),
              child: Image.asset(
                smileyAsset,
                width: size,
                height: size,
                fit: BoxFit.contain,
                semanticLabel: element.attributes['alt'],
              ),
            ),
          );
        }
        final source =
            element.attributes['data-eu-r2-src'] ??
            element.attributes['data-src'] ??
            element.attributes['src'] ??
            '';
        if (source.isEmpty) return const SizedBox.shrink();
        final width = double.tryParse(element.attributes['width'] ?? '');
        final height = double.tryParse(element.attributes['height'] ?? '');
        final ratio = width != null && height != null && height > 0
            ? (width / height).clamp(.4, 3.0)
            : 16 / 9;
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: AspectRatio(
              aspectRatio: ratio,
              child: MediaImage(
                source: source,
                cache: images,
                fit: BoxFit.contain,
                semanticLabel: element.attributes['alt'],
              ),
            ),
          ),
        );
      };
    }
  }

  Future<bool> _handleTapUrl(String url) async {
    if (!mounted) return false;
    final uri = Uri.tryParse(url);
    if (uri != null &&
        uri.queryParameters.keys.any(
          (key) => const {
            'token',
            'ticket',
            'cookie',
            'authorization',
            'access_token',
            'signature',
            '_wpnonce',
            'nonce',
          }.contains(key.toLowerCase()),
        )) {
      showAppSnackBar(context, '请在网站查看此链接');
      return true;
    }
    if (uri == null ||
        !['https', 'http'].contains(uri.scheme) ||
        uri.userInfo.isNotEmpty) {
      return false;
    }
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('链接'),
              const SizedBox(height: 12),
              SelectableText(url),
              const SizedBox(height: 20),
              FilledButton.icon(
                onPressed: () {
                  copyToClipboard(url);
                  Navigator.pop(context);
                },
                icon: const Icon(Icons.copy),
                label: const Text('复制链接'),
              ),
            ],
          ),
        ),
      ),
    );
    return true;
  }

  @override
  Widget build(BuildContext context) {
    final sanitized = _sanitizedHtml;
    if (sanitized == null) {
      return widget.asSliver
          ? const SliverToBoxAdapter(child: SizedBox.shrink())
          : const SizedBox.shrink();
    }
    final theme = Theme.of(context);
    _ensureHandlers(theme);
    final rendered = HtmlWidget(
      sanitized,
      renderMode: widget.asSliver ? RenderMode.sliverList : RenderMode.column,
      textStyle:
          widget.textStyle ?? theme.textTheme.bodyLarge?.copyWith(height: 1.65),
      customStylesBuilder: _cachedStylesBuilder,
      customWidgetBuilder: _cachedWidgetBuilder,
      onTapUrl: _onTapUrl,
    );
    return widget.asSliver
        ? rendered
        : RepaintBoundary(child: SelectionArea(child: rendered));
  }
}

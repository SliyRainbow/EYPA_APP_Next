import 'package:flutter/material.dart';
import '../../core/media/image_attachment_controller.dart';
import '../../core/media/media_image_cache.dart';
import 'media_image.dart';

/// Shared rounded thumbnail tile with uploading spinner, failure retry, and
/// top-right remove overlays for multi-image composers.
class ImageAttachmentTile extends StatelessWidget {
  const ImageAttachmentTile({
    super.key,
    required this.item,
    required this.keyPrefix,
    required this.onRetry,
    required this.onRemove,
    this.size = 68,
    this.spinnerSize = 20,
    this.removeIconSize = 13,
    this.removePadding = 3,
    this.retryCompact = false,
    this.disabled = false,
    this.imageCache,
  });

  final ImageAttachmentItem item;
  final String keyPrefix;
  final VoidCallback onRetry;
  final VoidCallback onRemove;
  final double size;
  final double spinnerSize;
  final double removeIconSize;
  final double removePadding;
  final bool retryCompact;
  final bool disabled;
  final MediaImageCache? imageCache;

  Widget _placeholder(ColorScheme scheme) => ColoredBox(
    color: scheme.surfaceContainerHighest,
    child: Icon(Icons.image_outlined, color: scheme.onSurfaceVariant),
  );

  Widget _buildPreview(ColorScheme scheme, int cacheWidth) {
    final bytes = item.source?.bytes;
    if (bytes != null && bytes.isNotEmpty) {
      return Image.memory(
        bytes,
        fit: BoxFit.cover,
        cacheWidth: cacheWidth,
        errorBuilder: (_, _, _) => _placeholder(scheme),
      );
    }
    final url = item.url;
    final cache = imageCache;
    if (url != null && url.isNotEmpty && cache != null) {
      return MediaImage(source: url, cache: cache, decodeWidth: 320);
    }
    return _placeholder(scheme);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final cacheWidth = (size * MediaQuery.devicePixelRatioOf(context))
        .ceil()
        .clamp(136, 360);
    return SizedBox(
      key: ValueKey('$keyPrefix-tile-${item.id}'),
      width: size,
      height: size,
      child: Stack(
        fit: StackFit.expand,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(10),
            child: _buildPreview(scheme, cacheWidth),
          ),
          if (item.status == ImageAttachmentStatus.uploading)
            ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: ColoredBox(
                color: Colors.black.withValues(alpha: 0.45),
                child: Center(
                  child: SizedBox.square(
                    dimension: spinnerSize,
                    child: const CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.white,
                    ),
                  ),
                ),
              ),
            ),
          if (item.status == ImageAttachmentStatus.failed)
            ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: ColoredBox(
                color: scheme.errorContainer.withValues(alpha: 0.85),
                child: Center(
                  child: IconButton(
                    key: ValueKey('$keyPrefix-retry-${item.id}'),
                    tooltip: '重试上传',
                    padding: retryCompact ? EdgeInsets.zero : null,
                    constraints: retryCompact ? const BoxConstraints() : null,
                    onPressed: disabled ? null : onRetry,
                    icon: Icon(
                      Icons.refresh_rounded,
                      size: retryCompact ? 20 : null,
                      color: scheme.onErrorContainer,
                    ),
                  ),
                ),
              ),
            ),
          Positioned(
            top: 2,
            right: 2,
            child: Material(
              color: Colors.black.withValues(alpha: 0.6),
              shape: const CircleBorder(),
              child: InkWell(
                key: ValueKey('$keyPrefix-remove-${item.id}'),
                customBorder: const CircleBorder(),
                onTap: disabled ? null : onRemove,
                child: Padding(
                  padding: EdgeInsets.all(removePadding),
                  child: Icon(
                    Icons.close_rounded,
                    size: removeIconSize,
                    color: Colors.white,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

import 'dart:typed_data';
import 'package:flutter/material.dart';
import '../../core/media/media_image_cache.dart';
import '../../design_system/components/media_image.dart';
import '../../domain/models/commerce.dart';

class UploadedEvidenceDraft {
  const UploadedEvidenceDraft({required this.evidence, this.previewBytes});

  final AfterSaleEvidence evidence;
  final Uint8List? previewBytes;
}

/// Reusable private evidence attachment grid (up to 6 images, preview & remove).
class AfterSaleEvidencePicker extends StatelessWidget {
  const AfterSaleEvidencePicker({
    super.key,
    required this.items,
    required this.uploading,
    required this.onAdd,
    required this.onRemove,
    this.images,
    this.maxCount = 6,
    this.enabled = true,
  });

  final List<UploadedEvidenceDraft> items;
  final bool uploading;
  final VoidCallback? onAdd;
  final ValueChanged<int> onRemove;
  final MediaImageCache? images;
  final int maxCount;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final canAdd =
        enabled && !uploading && items.length < maxCount && onAdd != null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text('凭证图片（选填）', style: theme.textTheme.titleSmall),
            const Spacer(),
            Text(
              '${items.length}/$maxCount',
              style: theme.textTheme.labelMedium?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        Text(
          '图片将以私有方式加密保存，仅买家、商家及平台客服可见；支持 JPEG/PNG/WebP，单张不超过 15 MB。',
          style: theme.textTheme.bodySmall?.copyWith(
            color: scheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            for (var i = 0; i < items.length; i++)
              _EvidenceThumbTile(
                draft: items[i],
                images: images,
                enabled: enabled && !uploading,
                onRemove: () => onRemove(i),
              ),
            if (items.length < maxCount)
              InkWell(
                onTap: canAdd ? onAdd : null,
                borderRadius: BorderRadius.circular(12),
                child: Container(
                  width: 84,
                  height: 84,
                  decoration: BoxDecoration(
                    color: scheme.surfaceContainerHighest.withValues(
                      alpha: 0.6,
                    ),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: scheme.outlineVariant),
                  ),
                  child: uploading
                      ? const Center(
                          child: SizedBox(
                            width: 24,
                            height: 24,
                            child: CircularProgressIndicator(strokeWidth: 2.5),
                          ),
                        )
                      : Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(
                              Icons.add_photo_alternate_outlined,
                              color: canAdd
                                  ? scheme.primary
                                  : scheme.onSurfaceVariant,
                            ),
                            const SizedBox(height: 4),
                            Text(
                              '添加图片',
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: canAdd
                                    ? scheme.primary
                                    : scheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                ),
              ),
          ],
        ),
      ],
    );
  }
}

class _EvidenceThumbTile extends StatelessWidget {
  const _EvidenceThumbTile({
    required this.draft,
    required this.enabled,
    required this.onRemove,
    this.images,
  });

  final UploadedEvidenceDraft draft;
  final MediaImageCache? images;
  final bool enabled;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    Widget imageWidget;
    if (draft.previewBytes != null && draft.previewBytes!.isNotEmpty) {
      final cacheWidth = (84 * MediaQuery.devicePixelRatioOf(context))
          .ceil()
          .clamp(168, 360);
      imageWidget = Image.memory(
        draft.previewBytes!,
        fit: BoxFit.cover,
        cacheWidth: cacheWidth,
        errorBuilder: (_, _, _) => ColoredBox(
          color: scheme.surfaceContainerHighest,
          child: Icon(Icons.image_outlined, color: scheme.onSurfaceVariant),
        ),
      );
    } else if (images != null) {
      imageWidget = MediaImage(
        source: draft.evidence.url,
        cache: images!,
        fit: BoxFit.cover,
        decodeWidth: 240,
      );
    } else {
      imageWidget = ColoredBox(
        color: scheme.surfaceContainerHighest,
        child: Icon(Icons.image_outlined, color: scheme.onSurfaceVariant),
      );
    }

    return SizedBox(
      width: 84,
      height: 84,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned.fill(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: imageWidget,
            ),
          ),
          if (enabled)
            Positioned(
              top: -6,
              right: -6,
              child: Material(
                color: scheme.errorContainer,
                shape: const CircleBorder(),
                child: InkWell(
                  customBorder: const CircleBorder(),
                  onTap: onRemove,
                  child: Padding(
                    padding: const EdgeInsets.all(4),
                    child: Icon(
                      Icons.close,
                      size: 14,
                      color: scheme.onErrorContainer,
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

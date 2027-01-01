import 'package:flutter/material.dart';
import '../../core/media/media_image_cache.dart';
import '../../design_system/components/media_image.dart';
import 'gallery_page_indicator.dart';
import 'retained_media_stage_pager.dart';

class ResourceGalleryPager extends StatelessWidget {
  const ResourceGalleryPager({
    super.key,
    required this.sources,
    required this.images,
    required this.onOpen,
    this.aspectRatio = 4 / 5,
  });

  final double aspectRatio;
  final List<String> sources;
  final MediaImageCache images;
  final void Function(int index) onOpen;

  @override
  Widget build(BuildContext context) {
    return RetainedMediaStagePager(
      storageKeyPrefix: 'gallery-position-',
      sources: sources,
      aspectRatio: aspectRatio,
      itemBuilder: (context, index, isActive) => InkWell(
        onTap: () => onOpen(index),
        child: MediaImage(
          key: ValueKey(sources[index]),
          source: sources[index],
          cache: images,
          fit: BoxFit.contain,
          semanticLabel: '图片 ${index + 1}',
          priority: isActive
              ? ImageLoadPriority.foreground
              : ImageLoadPriority.background,
        ),
      ),
      footerBuilder: sources.length > 1
          ? (context, currentIndex, _) => Padding(
              padding: const EdgeInsets.only(top: 12),
              child: GalleryPageIndicator(
                index: currentIndex,
                count: sources.length,
              ),
            )
          : null,
    );
  }
}

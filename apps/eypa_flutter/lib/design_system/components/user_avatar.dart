import 'package:flutter/material.dart';
import '../../core/media/media_image_cache.dart';
import 'media_image.dart';

class UserAvatar extends StatelessWidget {
  const UserAvatar({
    super.key,
    required this.source,
    required this.images,
    this.size = 40,
    this.priority = ImageLoadPriority.background,
  });
  final String source;
  final MediaImageCache images;
  final double size;
  final ImageLoadPriority priority;
  @override
  Widget build(BuildContext context) => ClipOval(
    child: SizedBox.square(
      dimension: size,
      child: source.isEmpty
          ? ColoredBox(
              color: Theme.of(context).colorScheme.surfaceContainerHigh,
              child: Icon(Icons.person_outline, size: size * .55),
            )
          : MediaImage(
              source: source,
              cache: images,
              decodeWidth: (size * 3).round(),
              priority: priority,
            ),
    ),
  );
}

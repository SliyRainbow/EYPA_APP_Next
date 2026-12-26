import 'dart:math' as math;
import 'package:flutter/material.dart';

class GalleryPageIndicator extends StatelessWidget {
  const GalleryPageIndicator({
    super.key,
    required this.index,
    required this.count,
  });
  final int index, count;
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final capacity = math.max(
        1,
        math.min(19, ((constraints.maxWidth - 24) / 11).floor()),
      );
      final shown = math.min(count, capacity);
      final start = (index - shown ~/ 2).clamp(0, math.max(0, count - shown));
      final scheme = Theme.of(context).colorScheme;
      return Semantics(
        label: '第 ${index + 1} 张，共 $count 张',
        liveRegion: true,
        child: ExcludeSemantics(
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              for (var i = start; i < start + shown; i++)
                AnimatedContainer(
                  key: ValueKey('gallery-dot-$i'),
                  duration: const Duration(milliseconds: 140),
                  width: i == index
                      ? 14
                      : ((i == start && start > 0) ||
                            (i == start + shown - 1 && i < count - 1))
                      ? 3
                      : 5,
                  height: 5,
                  margin: const EdgeInsets.symmetric(horizontal: 3),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(3),
                    color: i == index ? scheme.primary : scheme.outlineVariant,
                  ),
                ),
            ],
          ),
        ),
      );
    },
  );
}

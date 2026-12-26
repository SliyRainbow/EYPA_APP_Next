import 'dart:math' as math;
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

// These constructor names are the widget/render-object API. The backing
// values remain mutable private fields for layout invalidation.
// ignore_for_file: prefer_initializing_formals

/// Shortest-column masonry waterfall sliver matching `next.eqmemory.cn`'s
/// `MasonryGrid.vue` greedy track placement without external dependencies.
///
/// Each child is constrained to the column width and allowed to take its
/// natural intrinsic height, while off-screen visited item heights are cached
/// so scrolling and pagination remain smooth and jump-free.
class SliverMasonryGrid extends SliverMultiBoxAdaptorWidget {
  SliverMasonryGrid.builder({
    super.key,
    required this.crossAxisCount,
    required this.itemCount,
    required IndexedWidgetBuilder itemBuilder,
    this.mainAxisSpacing = 0,
    this.crossAxisSpacing = 0,
    this.prefixSignature,
  }) : assert(crossAxisCount >= 1),
       assert(itemCount >= 0),
       assert(mainAxisSpacing >= 0),
       assert(crossAxisSpacing >= 0),
       super(
         delegate: SliverChildBuilderDelegate(
           itemBuilder,
           childCount: itemCount,
         ),
       );

  final int crossAxisCount;
  final int itemCount;
  final double mainAxisSpacing;
  final double crossAxisSpacing;

  /// Optional identity signature for the leading items of the list. When a new
  /// query/tab/shuffle replaces the list prefix, cached off-screen heights are
  /// invalidated immediately; when pagination appends items, the prefix stays
  /// unchanged and off-screen scroll offsets remain stable.
  final Object? prefixSignature;

  @override
  RenderSliverMasonryGrid createRenderObject(BuildContext context) {
    final element = context as SliverMultiBoxAdaptorElement;
    return RenderSliverMasonryGrid(
      childManager: element,
      crossAxisCount: crossAxisCount,
      mainAxisSpacing: mainAxisSpacing,
      crossAxisSpacing: crossAxisSpacing,
      prefixSignature: prefixSignature,
    );
  }

  @override
  void updateRenderObject(
    BuildContext context,
    RenderSliverMasonryGrid renderObject,
  ) {
    renderObject
      ..crossAxisCount = crossAxisCount
      ..mainAxisSpacing = mainAxisSpacing
      ..crossAxisSpacing = crossAxisSpacing
      ..prefixSignature = prefixSignature;
  }
}

class _MasonryPlacement {
  const _MasonryPlacement({
    required this.column,
    required this.top,
    required this.height,
  });

  final int column;
  final double top;
  final double height;

  double get bottom => top + height;
}

class RenderSliverMasonryGrid extends RenderSliverMultiBoxAdaptor {
  RenderSliverMasonryGrid({
    required super.childManager,
    required int crossAxisCount,
    required double mainAxisSpacing,
    required double crossAxisSpacing,
    Object? prefixSignature,
  }) : _crossAxisCount = crossAxisCount,
       _mainAxisSpacing = mainAxisSpacing,
       _crossAxisSpacing = crossAxisSpacing,
       _prefixSignature = prefixSignature;

  int _crossAxisCount;
  int get crossAxisCount => _crossAxisCount;
  set crossAxisCount(int value) {
    if (_crossAxisCount == value) return;
    _crossAxisCount = value;
    _resetMeasurements();
    markNeedsLayout();
  }

  double _mainAxisSpacing;
  double get mainAxisSpacing => _mainAxisSpacing;
  set mainAxisSpacing(double value) {
    if (_mainAxisSpacing == value) return;
    _mainAxisSpacing = value;
    _resetMeasurements();
    markNeedsLayout();
  }

  double _crossAxisSpacing;
  double get crossAxisSpacing => _crossAxisSpacing;
  set crossAxisSpacing(double value) {
    if (_crossAxisSpacing == value) return;
    _crossAxisSpacing = value;
    _resetMeasurements();
    markNeedsLayout();
  }

  Object? _prefixSignature;
  Object? get prefixSignature => _prefixSignature;
  set prefixSignature(Object? value) {
    if (_prefixSignature == value) return;
    _prefixSignature = value;
    _resetMeasurements();
    markNeedsLayout();
  }

  double _lastChildWidth = -1;
  final List<_MasonryPlacement> _placements = <_MasonryPlacement>[];
  // Individual bottoms are not monotonic. Prefix maxima allow binary search
  // without skipping a tall cell followed by several short cells.
  final _maxBottom = <double>[];
  static const _stride = 32;
  final _checkpoints = <List<double>>[];
  int _baseIndex = 0;
  double _baseOffset = 0;
  int get _endIndex => _baseIndex + _placements.length;

  void _resetMeasurements() {
    _baseIndex = 0;
    _baseOffset = 0;
    _placements.clear();
    _maxBottom.clear();
    _checkpoints.clear();
  }

  void _truncate(int count) {
    _placements.length = count;
    _maxBottom.length = count;
    _checkpoints.length = count ~/ _stride;
  }

  List<double> _columnsAt(int count, int cols) {
    final block = count ~/ _stride;
    final columns = block == 0
        ? List<double>.filled(cols, _baseOffset)
        : _checkpoints[block - 1].toList();
    for (var i = block * _stride; i < count; i++) {
      final item = _placements[i];
      columns[item.column] = item.bottom + _mainAxisSpacing;
    }
    return columns;
  }

  void _record(int index, _MasonryPlacement item, List<double> columns) {
    final offset = index - _baseIndex;
    if (offset < _placements.length) {
      final old = _placements[offset];
      if (old.height == item.height &&
          old.column == item.column &&
          old.top == item.top) {
        return;
      }
      _truncate(offset);
    }
    _placements.add(item);
    _maxBottom.add(math.max(item.bottom, _maxBottom.lastOrNull ?? _baseOffset));
    if (_placements.length % _stride == 0) _checkpoints.add(columns.toList());
  }

  @override
  void setupParentData(RenderObject child) {
    if (child.parentData is! SliverGridParentData) {
      child.parentData = SliverGridParentData();
    }
  }

  @override
  double childCrossAxisPosition(RenderBox child) {
    final parentData = child.parentData! as SliverGridParentData;
    return parentData.crossAxisOffset ?? 0.0;
  }

  int _mountedChildCount() {
    var count = 0;
    RenderBox? walker = firstChild;
    while (walker != null) {
      count++;
      walker = childAfter(walker);
    }
    return count;
  }

  int _shortestColumn(List<double> bottoms) {
    var best = 0;
    for (var col = 1; col < bottoms.length; col++) {
      if (bottoms[col] < bottoms[best]) best = col;
    }
    return best;
  }

  double _minBottom(List<double> bottoms) {
    var result = bottoms[0];
    for (var col = 1; col < bottoms.length; col++) {
      if (bottoms[col] < result) result = bottoms[col];
    }
    return result;
  }

  double _maxContentExtent(List<double> bottoms) {
    var maxCol = 0.0;
    for (final b in bottoms) {
      if (b > 0) {
        final contentBottom = math.max(0.0, b - _mainAxisSpacing);
        if (contentBottom > maxCol) maxCol = contentBottom;
      }
    }
    return maxCol;
  }

  @override
  void performLayout() {
    final constraints = this.constraints;
    childManager.didStartLayout();
    childManager.setDidUnderflow(false);

    final totalCount = childManager.childCount;
    if (totalCount == 0) {
      collectGarbage(_mountedChildCount(), 0);
      _resetMeasurements();
      geometry = SliverGeometry.zero;
      childManager.didFinishLayout();
      return;
    }

    final cols = math.max(1, _crossAxisCount);
    final usableCross = math.max(
      0.0,
      constraints.crossAxisExtent - _crossAxisSpacing * (cols - 1),
    );
    final colWidth = usableCross / cols;
    if ((colWidth - _lastChildWidth).abs() > 0.25) {
      _lastChildWidth = colWidth;
      _resetMeasurements();
    }
    if (_baseIndex >= totalCount) _resetMeasurements();
    if (_endIndex > totalCount) _truncate(totalCount - _baseIndex);
    final scrollOffset = constraints.scrollOffset + constraints.cacheOrigin;
    final remainingExtent = constraints.remainingCacheExtent;
    final targetEndOffset = scrollOffset + remainingExtent;
    final lastEdge = _maxBottom.lastOrNull ?? _baseOffset;
    // For a jump outside the measured range, estimate the starting row.
    // Measure a few rows of overscan and refine with actual child heights.
    // Never inflate the entire skipped prefix just to locate the viewport.
    if (scrollOffset < _baseOffset ||
        scrollOffset - lastEdge > remainingExtent) {
      final meanRow =
          (_placements.isEmpty
                  ? 200.0
                  : (_columnsAt(
                              _placements.length,
                              cols,
                            ).reduce((a, b) => a + b) -
                            _baseOffset * cols) /
                        _placements.length)
              .clamp(1.0, double.infinity);
      final row = math.max(
        0,
        math.min(
          (scrollOffset / meanRow).floor() - 3,
          (totalCount - 1) ~/ cols,
        ),
      );
      _resetMeasurements();
      _baseIndex = row * cols;
      _baseOffset = row * meanRow;
    }
    var low = 0, high = _placements.length;
    while (low < high) {
      final mid = (low + high) >>> 1;
      if (_maxBottom[mid] <= scrollOffset) {
        low = mid + 1;
      } else {
        high = mid;
      }
    }
    final measureStart = _baseIndex + low;
    final columnBottoms = _columnsAt(low, cols);
    if (firstChild != null) {
      if (measureStart > indexOf(lastChild!) ||
          measureStart + _stride < indexOf(firstChild!)) {
        collectGarbage(_mountedChildCount(), 0);
      } else {
        final leadingGarbage = calculateLeadingGarbage(
          firstIndex: measureStart,
        );
        collectGarbage(leadingGarbage, 0);
      }
    } else {
      collectGarbage(0, 0);
    }

    final childConstraints = BoxConstraints(
      minWidth: colWidth,
      maxWidth: colWidth,
    );

    if (firstChild == null) {
      final initialCol = _shortestColumn(columnBottoms);
      if (!addInitialChild(
        index: measureStart,
        layoutOffset: columnBottoms[initialCol],
      )) {
        final maxExtent = _maxContentExtent(columnBottoms);
        geometry = SliverGeometry(
          scrollExtent: maxExtent,
          maxPaintExtent: maxExtent,
          hasVisualOverflow: scrollOffset > 0.0 || constraints.overlap != 0.0,
        );
        childManager.didFinishLayout();
        return;
      }
    }

    // Restore the leading edge when scrolling backwards.
    while (indexOf(firstChild!) > measureStart) {
      final inserted = insertAndLayoutLeadingChild(
        childConstraints,
        parentUsesSize: true,
      );
      if (inserted == null) break;
    }

    RenderBox? current = firstChild;
    RenderBox? previous;
    var reachedEnd = false;
    var index = indexOf(firstChild!);

    while (index < totalCount) {
      final col = _shortestColumn(columnBottoms);
      final top = columnBottoms[col];

      // Stop once EVERY column bottom has passed targetEndOffset and we have
      // laid out at least one child at or past scrollOffset.
      if (top > targetEndOffset &&
          previous != null &&
          _minBottom(columnBottoms) > scrollOffset) {
        break;
      }

      RenderBox? child;
      if (current != null && indexOf(current) == index) {
        child = current;
        child.layout(childConstraints, parentUsesSize: true);
        current = childAfter(child);
      } else {
        child = insertAndLayoutChild(
          childConstraints,
          after: previous,
          parentUsesSize: true,
        );
        if (child == null) {
          reachedEnd = true;
          break;
        }
        current = childAfter(child);
      }

      final height = paintExtentOf(child);
      final parentData = child.parentData! as SliverGridParentData;
      parentData.layoutOffset = top;
      parentData.crossAxisOffset = col * (colWidth + _crossAxisSpacing);

      columnBottoms[col] = top + height + _mainAxisSpacing;
      _record(
        index,
        _MasonryPlacement(column: col, top: top, height: height),
        columnBottoms,
      );
      previous = child;
      index++;
    }

    if (index >= totalCount) {
      reachedEnd = true;
    }

    if (previous == null) {
      collectGarbage(_mountedChildCount(), 0);
      final maxExtent = _maxContentExtent(columnBottoms);
      geometry = SliverGeometry(
        scrollExtent: maxExtent,
        maxPaintExtent: maxExtent,
      );
      childManager.didFinishLayout();
      return;
    }

    final lastLaidOutIndex = indexOf(previous);
    final trailingGarbage = calculateTrailingGarbage(
      lastIndex: lastLaidOutIndex,
    );

    // Also trim any newly-measured leading children that sit completely above
    // scrollOffset (e.g. after a large programmatic jumpTo).
    var firstVisibleIndex = indexOf(firstChild!);
    while (firstVisibleIndex < lastLaidOutIndex &&
        firstVisibleIndex < _endIndex &&
        _placements[firstVisibleIndex - _baseIndex].bottom <= scrollOffset) {
      firstVisibleIndex++;
    }
    final postLeadingGarbage = calculateLeadingGarbage(
      firstIndex: firstVisibleIndex,
    );
    collectGarbage(postLeadingGarbage, trailingGarbage);

    // Last in insertion order need not be the lowest cell.
    if (firstChild == null ||
        (reachedEnd && _maxContentExtent(columnBottoms) <= scrollOffset)) {
      if (firstChild != null) {
        collectGarbage(_mountedChildCount(), 0);
      }
      final maxExtent = _maxContentExtent(columnBottoms);
      geometry = SliverGeometry(
        scrollExtent: maxExtent,
        maxPaintExtent: maxExtent,
        hasVisualOverflow: scrollOffset > 0.0 || constraints.overlap != 0.0,
      );
      childManager.didFinishLayout();
      return;
    }

    final firstIdx = indexOf(firstChild!);
    final lastIdx = indexOf(lastChild!);
    final leadingScrollOffset = _placements[firstIdx - _baseIndex].top;
    var trailingScrollOffset = 0.0;
    for (var i = firstIdx; i <= lastIdx && i < _endIndex; i++) {
      trailingScrollOffset = math.max(
        trailingScrollOffset,
        _placements[i - _baseIndex].bottom,
      );
    }

    final maxMeasuredExtent = _maxContentExtent(columnBottoms);
    final double estimatedTotalExtent;
    if (reachedEnd || _endIndex >= totalCount) {
      trailingScrollOffset = math.max(trailingScrollOffset, maxMeasuredExtent);
      estimatedTotalExtent = _maxBottom.lastOrNull ?? maxMeasuredExtent;
      childManager.setDidUnderflow(reachedEnd);
    } else {
      final measuredCount = _endIndex;
      final avgPerItem = measuredCount > 0
          ? (_maxBottom.lastOrNull ?? maxMeasuredExtent) / measuredCount
          : 200.0;
      estimatedTotalExtent = math.max(
        trailingScrollOffset,
        avgPerItem * totalCount,
      );
    }

    final paintExtent = calculatePaintOffset(
      constraints,
      from: math.min(constraints.scrollOffset, leadingScrollOffset),
      to: trailingScrollOffset,
    );
    final cacheExtent = calculateCacheOffset(
      constraints,
      from: leadingScrollOffset,
      to: trailingScrollOffset,
    );

    geometry = SliverGeometry(
      scrollExtent: estimatedTotalExtent,
      paintExtent: paintExtent,
      maxPaintExtent: estimatedTotalExtent,
      cacheExtent: cacheExtent,
      hasVisualOverflow:
          estimatedTotalExtent > paintExtent ||
          constraints.scrollOffset > 0.0 ||
          constraints.overlap != 0.0,
    );

    childManager.didFinishLayout();
  }
}

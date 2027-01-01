import 'package:flutter/widgets.dart';

/// Resolves the page index to retain when a pager's source list changes.
///
/// Looks up the previously selected source in [newSources] and returns its new
/// index, or `0` if [newSources] is empty, [currentIndex] is out of range, or
/// the previous source is no longer present.
int resolveRetainedPageIndex(
  List<String> oldSources,
  List<String> newSources,
  int currentIndex,
) {
  if (newSources.isEmpty ||
      currentIndex < 0 ||
      currentIndex >= oldSources.length) {
    return 0;
  }
  final retained = newSources.indexOf(oldSources[currentIndex]);
  return retained < 0 ? 0 : retained;
}

/// Restores a previously stored page index from [PageStorage], clamped to
/// `[0, itemCount - 1]` (or `0` when [itemCount] is `0`), and returns a
/// [PageController] initialized to that page with `keepPage: false`.
({int index, PageController controller}) restoreStoredPagerController(
  BuildContext context, {
  required Object storageId,
  required int itemCount,
}) {
  final saved = PageStorage.maybeOf(
    context,
  )?.readState(context, identifier: storageId);
  final index = saved is int && itemCount > 0
      ? saved.clamp(0, itemCount - 1)
      : 0;
  return (
    index: index,
    controller: PageController(initialPage: index, keepPage: false),
  );
}

/// Schedules a post-frame `jumpToPage` to [targetPage] guarded by [isActive]
/// and controller attachment (`hasClients`).
void scheduleRetainedPageJump({
  required int targetPage,
  required bool Function() isActive,
  required PageController? Function() controller,
}) {
  WidgetsBinding.instance.addPostFrameCallback((_) {
    final pages = controller();
    if (isActive() && pages != null && pages.hasClients) {
      pages.jumpToPage(targetPage);
    }
  });
}

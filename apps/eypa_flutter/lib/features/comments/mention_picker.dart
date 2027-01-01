import 'package:flutter/material.dart';
import '../../core/utils/debouncer.dart';
import '../../domain/models/comment.dart';
import '../../domain/models/user_profile.dart';

typedef MentionUserSearch = Future<List<UserProfile>> Function(String query);

/// Describes an active `@query` token immediately preceding the collapsed text
/// selection in a comment composer.
class ActiveMentionQuery {
  const ActiveMentionQuery({
    required this.start,
    required this.end,
    required this.query,
  });

  final int start;
  final int end;
  final String query;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ActiveMentionQuery &&
          start == other.start &&
          end == other.end &&
          query == other.query;

  @override
  int get hashCode => Object.hash(start, end, query);
}

/// Returns whether two nullable [ActiveMentionQuery] spans represent the same
/// `@query` range and text.
bool activeMentionQueryEquals(ActiveMentionQuery? a, ActiveMentionQuery? b) =>
    a == b;

/// Detects an active `@query` token for [value] when [enabled] is `true`, or
/// returns `null` when mention detection is disabled.
ActiveMentionQuery? resolveActiveMentionQuery(
  TextEditingValue value, {
  required bool enabled,
}) => enabled ? detectActiveMentionQuery(value) : null;

bool _isMentionBoundaryChar(int codeUnit) =>
    codeUnit == 0x20 || // space
    codeUnit == 0x0A || // \n
    codeUnit == 0x0D || // \r
    codeUnit == 0x09 || // \t
    codeUnit == 0x28 || // (
    codeUnit == 0x5B || // [
    codeUnit == 0x7B || // {
    codeUnit == 0x2C || // ,
    codeUnit == 0x2E || // .
    codeUnit == 0x3A || // :
    codeUnit == 0x3B || // ;
    codeUnit == 0x3000 || // ideographic space
    codeUnit == 0xFF0C || // ，
    codeUnit == 0x3002 || // 。
    codeUnit == 0x3001 || // 、
    codeUnit == 0xFF08; // （

/// Detects whether the user is currently typing an `@query` token at the
/// collapsed cursor position. Returns `null` for email-like prefixes such as
/// `foo@bar` or when whitespace/newlines separate `@` from the cursor.
ActiveMentionQuery? detectActiveMentionQuery(TextEditingValue value) {
  final selection = value.selection;
  if (!selection.isValid || !selection.isCollapsed) return null;
  final cursor = selection.start;
  if (cursor <= 0 || cursor > value.text.length) return null;

  final text = value.text;
  var atIndex = -1;
  for (var i = cursor - 1; i >= 0; i--) {
    final unit = text.codeUnitAt(i);
    if (unit == 0x40) {
      // '@'
      if (i == 0 || _isMentionBoundaryChar(text.codeUnitAt(i - 1))) {
        atIndex = i;
      }
      break;
    }
    if (unit == 0x20 || unit == 0x0A || unit == 0x0D || unit == 0x09) {
      break;
    }
  }
  if (atIndex < 0) return null;
  final query = text.substring(atIndex + 1, cursor);
  if (query.length > 32) return null;
  return ActiveMentionQuery(start: atIndex, end: cursor, query: query);
}

/// Returns a readable display name for a searched [UserProfile], falling back
/// to `用户{id}` when the profile has an empty display name.
String mentionDisplayName(UserProfile user) {
  final trimmed = user.name.trim();
  return trimmed.isNotEmpty ? trimmed : '用户${user.id}';
}

/// Inserts `@name ` into [controller] at the current selection (or replaces
/// [replacing] when completing an active `@query`). Returns `false` without
/// mutating [controller] if [canInsert] rejects the resulting text. When
/// insertion succeeds, invokes [onInserted] with the normalized
/// [CommentMention].
bool insertMentionIntoController(
  TextEditingController controller,
  CommentMention mention, {
  ActiveMentionQuery? replacing,
  bool Function(String nextText)? canInsert,
  ValueChanged<CommentMention>? onInserted,
}) {
  final name = mention.name.trim();
  if (mention.id <= 0 || name.isEmpty) return false;
  final value = controller.value;
  final selection = value.selection;
  final start = replacing != null
      ? replacing.start
      : (selection.isValid ? selection.start : value.text.length);
  final end = replacing != null
      ? replacing.end
      : (selection.isValid ? selection.end : value.text.length);
  final safeStart = start.clamp(0, value.text.length);
  final safeEnd = end.clamp(safeStart, value.text.length);
  final needsLeadingSpace =
      replacing == null &&
      safeStart > 0 &&
      !_isMentionBoundaryChar(value.text.codeUnitAt(safeStart - 1));
  final insertion = '${needsLeadingSpace ? ' ' : ''}@$name ';
  final nextText = value.text.replaceRange(safeStart, safeEnd, insertion);
  if (canInsert != null && !canInsert(nextText)) {
    return false;
  }
  controller.value = TextEditingValue(
    text: nextText,
    selection: TextSelection.collapsed(offset: safeStart + insertion.length),
  );
  onInserted?.call(CommentMention(id: mention.id, name: name));
  return true;
}

/// Opens a lightweight Material 3 bottom sheet for searching and picking a user
/// to `@mention`.
Future<CommentMention?> showMentionPickerSheet(
  BuildContext context, {
  required MentionUserSearch searchUsers,
  String initialQuery = '',
}) => showModalBottomSheet<CommentMention>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  showDragHandle: true,
  constraints: const BoxConstraints(maxWidth: 640),
  builder: (_) =>
      MentionPickerSheet(searchUsers: searchUsers, initialQuery: initialQuery),
);

/// Orchestrates the shared `@mention` picker flow across composers:
/// invokes [onBeforeOpen] (e.g. hiding an open smiley panel), presents
/// [showMentionPickerSheet], verifies `context.mounted` and [canApply],
/// inserts any selected mention into [controller] via
/// [insertMentionIntoController], and restores keyboard focus to [focusNode].
///
/// Returns the inserted normalized [CommentMention], or `null` if cancelled,
/// aborted, or rejected by [canInsert].
Future<CommentMention?> pickAndInsertMention(
  BuildContext context, {
  required TextEditingController controller,
  required FocusNode focusNode,
  required MentionUserSearch searchUsers,
  ActiveMentionQuery? replacing,
  VoidCallback? onBeforeOpen,
  bool Function()? canApply,
  bool Function(String nextText)? canInsert,
  ValueChanged<CommentMention>? onInserted,
}) async {
  onBeforeOpen?.call();
  final picked = await showMentionPickerSheet(
    context,
    searchUsers: searchUsers,
    initialQuery: replacing?.query ?? '',
  );
  if (!context.mounted || (canApply != null && !canApply())) {
    return null;
  }
  CommentMention? insertedMention;
  if (picked != null) {
    insertMentionIntoController(
      controller,
      picked,
      replacing: replacing,
      canInsert: canInsert,
      onInserted: (normalized) {
        insertedMention = normalized;
        onInserted?.call(normalized);
      },
    );
  }
  focusNode.requestFocus();
  return insertedMention;
}

/// Reusable `@mention` user picker sheet backed by the existing user search API.
class MentionPickerSheet extends StatefulWidget {
  const MentionPickerSheet({
    super.key,
    required this.searchUsers,
    this.initialQuery = '',
    this.debounce = const Duration(milliseconds: 250),
  });

  final MentionUserSearch searchUsers;
  final String initialQuery;
  final Duration debounce;

  @override
  State<MentionPickerSheet> createState() => _MentionPickerSheetState();
}

class _MentionPickerSheetState extends State<MentionPickerSheet> {
  late final TextEditingController _query;
  late Debouncer _debouncer = Debouncer(delay: widget.debounce);
  int _sequence = 0;
  bool _loading = false;
  String? _error;
  List<UserProfile> _results = const [];

  @override
  void initState() {
    super.initState();
    _query = TextEditingController(text: widget.initialQuery);
    if (widget.initialQuery.trim().isNotEmpty) {
      _scheduleSearch(widget.initialQuery);
    }
  }

  @override
  void didUpdateWidget(covariant MentionPickerSheet oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.debounce != widget.debounce) {
      final hadPending = _debouncer.isActive;
      _debouncer.dispose();
      _debouncer = Debouncer(delay: widget.debounce);
      if (hadPending) {
        _scheduleSearch(_query.text);
      }
    }
  }

  void _scheduleSearch(String raw) {
    final trimmed = raw.trim();
    final seq = ++_sequence;
    if (trimmed.isEmpty) {
      _debouncer.cancel();
      setState(() {
        _loading = false;
        _error = null;
        _results = const [];
      });
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    _debouncer.run(() => _runSearch(trimmed, seq));
  }

  Future<void> _runSearch(String query, int seq) async {
    try {
      final users = await widget.searchUsers(query);
      if (!mounted || seq != _sequence) return;
      setState(() {
        _loading = false;
        _error = null;
        _results = users;
      });
    } catch (_) {
      if (!mounted || seq != _sequence) return;
      setState(() {
        _loading = false;
        _error = '搜索用户失败，请稍后重试';
        _results = const [];
      });
    }
  }

  void _select(UserProfile user) {
    Navigator.of(
      context,
    ).pop(CommentMention(id: user.id, name: mentionDisplayName(user)));
  }

  @override
  void dispose() {
    _debouncer.dispose();
    _query.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final trimmed = _query.text.trim();
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SizedBox(
        height: 360,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
              child: Text(
                '提及用户',
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
              child: TextField(
                key: const ValueKey('mention-picker-search'),
                controller: _query,
                autofocus: true,
                textInputAction: TextInputAction.search,
                onChanged: _scheduleSearch,
                decoration: InputDecoration(
                  hintText: '搜索用户昵称…',
                  prefixIcon: const Icon(
                    Icons.alternate_email_rounded,
                    size: 20,
                  ),
                  suffixIcon: trimmed.isEmpty
                      ? null
                      : IconButton(
                          tooltip: '清空搜索',
                          onPressed: () {
                            _query.clear();
                            _scheduleSearch('');
                          },
                          icon: const Icon(Icons.close_rounded, size: 18),
                        ),
                  isDense: true,
                  filled: true,
                  fillColor: scheme.surfaceContainerHighest,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
            ),
            Expanded(
              child: _loading
                  ? const Center(
                      child: SizedBox.square(
                        dimension: 22,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                    )
                  : _error != null
                  ? Center(
                      child: Text(
                        _error!,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: scheme.error,
                        ),
                      ),
                    )
                  : trimmed.isEmpty
                  ? Center(
                      child: Text(
                        '输入昵称搜索要 @ 的用户',
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    )
                  : _results.isEmpty
                  ? Center(
                      child: Text(
                        '没有找到匹配的用户',
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    )
                  : ListView.separated(
                      padding: const EdgeInsets.fromLTRB(12, 0, 12, 16),
                      itemCount: _results.length,
                      separatorBuilder: (_, _) => Divider(
                        height: 1,
                        color: scheme.outlineVariant.withValues(alpha: 0.3),
                      ),
                      itemBuilder: (_, index) {
                        final user = _results[index];
                        final name = mentionDisplayName(user);
                        return ListTile(
                          key: ValueKey('mention-picker-user-${user.id}'),
                          dense: true,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                          leading: CircleAvatar(
                            radius: 16,
                            backgroundColor: scheme.secondaryContainer,
                            child: Text(
                              name.characters.first,
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                                color: scheme.onSecondaryContainer,
                              ),
                            ),
                          ),
                          title: Text(
                            name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          trailing: user.level > 0
                              ? Text(
                                  'Lv.${user.level}',
                                  style: theme.textTheme.labelSmall?.copyWith(
                                    color: scheme.onSurfaceVariant,
                                  ),
                                )
                              : null,
                          onTap: () => _select(user),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Compact inline `@mention` suggestion strip displayed above the composer
/// toolbar while the user is typing `@query`.
class MentionSuggestionStrip extends StatefulWidget {
  const MentionSuggestionStrip({
    super.key,
    required this.query,
    required this.searchUsers,
    required this.onSelected,
    required this.onOpenPicker,
    this.debounce = const Duration(milliseconds: 220),
  });

  final String query;
  final MentionUserSearch searchUsers;
  final ValueChanged<CommentMention> onSelected;
  final VoidCallback onOpenPicker;
  final Duration debounce;

  @override
  State<MentionSuggestionStrip> createState() => _MentionSuggestionStripState();
}

class _MentionSuggestionStripState extends State<MentionSuggestionStrip> {
  late Debouncer _debouncer = Debouncer(delay: widget.debounce);
  int _sequence = 0;
  bool _loading = false;
  List<UserProfile> _results = const [];

  @override
  void initState() {
    super.initState();
    _schedule(widget.query);
  }

  @override
  void didUpdateWidget(covariant MentionSuggestionStrip oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.debounce != widget.debounce) {
      final hadPending = _debouncer.isActive;
      _debouncer.dispose();
      _debouncer = Debouncer(delay: widget.debounce);
      if (hadPending && oldWidget.query == widget.query) {
        _schedule(widget.query);
        return;
      }
    }
    if (oldWidget.query != widget.query) {
      _schedule(widget.query);
    }
  }

  void _schedule(String raw) {
    final trimmed = raw.trim();
    final seq = ++_sequence;
    if (trimmed.isEmpty) {
      _debouncer.cancel();
      setState(() {
        _loading = false;
        _results = const [];
      });
      return;
    }
    setState(() => _loading = true);
    _debouncer.run(() => _run(trimmed, seq));
  }

  Future<void> _run(String query, int seq) async {
    try {
      final users = await widget.searchUsers(query);
      if (!mounted || seq != _sequence) return;
      setState(() {
        _loading = false;
        _results = users;
      });
    } catch (_) {
      if (!mounted || seq != _sequence) return;
      setState(() {
        _loading = false;
        _results = const [];
      });
    }
  }

  @override
  void dispose() {
    _debouncer.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final trimmed = widget.query.trim();
    return Container(
      key: const ValueKey('comment-mention-strip'),
      height: 44,
      margin: const EdgeInsets.fromLTRB(16, 4, 16, 0),
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(12),
      ),
      child: _loading
          ? Row(
              children: [
                const SizedBox.square(
                  dimension: 14,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
                const SizedBox(width: 8),
                Text(
                  '搜索用户中…',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
            )
          : trimmed.isEmpty
          ? Row(
              children: [
                Icon(
                  Icons.alternate_email_rounded,
                  size: 16,
                  color: scheme.primary,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    '继续输入昵称，或点右侧选择用户',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ),
                TextButton(
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                  ),
                  onPressed: widget.onOpenPicker,
                  child: const Text('选人'),
                ),
              ],
            )
          : _results.isEmpty
          ? Row(
              children: [
                Expanded(
                  child: Text(
                    '未找到“$trimmed”相关用户',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ],
            )
          : ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: _results.length,
              separatorBuilder: (_, _) => const SizedBox(width: 6),
              itemBuilder: (_, index) {
                final user = _results[index];
                final name = mentionDisplayName(user);
                return Center(
                  child: ActionChip(
                    key: ValueKey('comment-mention-chip-${user.id}'),
                    visualDensity: VisualDensity.compact,
                    materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    label: Text('@$name'),
                    onPressed: () => widget.onSelected(
                      CommentMention(id: user.id, name: name),
                    ),
                  ),
                );
              },
            ),
    );
  }
}

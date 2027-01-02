import 'dart:async';
import 'package:flutter/material.dart';
import '../../core/auth/session.dart';
import '../../core/auth/session_generation_listener_mixin.dart';
import '../../core/media/media_image_cache.dart';
import '../../core/utils/error_formatter.dart';
import '../../core/utils/snackbar_utils.dart';
import '../../design_system/app_theme.dart';
import '../../design_system/components/shimmer_skeleton.dart';
import '../../design_system/components/state_panel.dart';
import '../../design_system/components/user_avatar.dart';
import '../../domain/models/page_slice.dart';
import '../../domain/models/recommendation_preferences.dart';
import '../../domain/repositories/resource_repository.dart';
import 'settings_screen_helpers.dart';

class FeedPreferencesScreen extends StatefulWidget {
  const FeedPreferencesScreen({
    super.key,
    required this.resources,
    required this.session,
    required this.images,
    required this.onLogin,
  });

  final ResourceRepository resources;
  final Session session;
  final MediaImageCache images;
  final VoidCallback onLogin;

  @override
  State<FeedPreferencesScreen> createState() => _FeedPreferencesScreenState();
}

class _FeedPreferencesScreenState extends State<FeedPreferencesScreen>
    with SingleTickerProviderStateMixin, SessionGenerationListenerMixin {
  late final TabController _tabs;
  InterestOverview? _overview;
  RecommendationPrivacySettings _privacy =
      const RecommendationPrivacySettings();
  Set<int> _selectedInterestIds = {};
  List<DismissedRecommendationArticle> _dismissedArticles = const [];
  bool _hasMoreDismissedArticles = false;
  int _dismissedPage = 1;
  bool _loadingMoreArticles = false;
  List<MutedRecommendationAuthor> _mutedAuthors = const [];
  List<MutedRecommendationTag> _mutedTags = const [];
  bool _preferencesLoading = true;
  bool _preferencesLoaded = false;
  String? _preferencesError;
  bool _mutedLoading = false;
  bool _mutedLoaded = false;
  String? _mutedError;
  bool _savingInterests = false;
  bool _savingPrivacy = false;
  bool _restoringAllArticles = false;
  Set<int> _busyArticleIds = const {};
  Set<int> _busyAuthorIds = const {};
  Set<int> _busyTagIds = const {};
  Set<int> _removingDeclaredIds = const {};

  @override
  Session get watchedSession => widget.session;

  @override
  void initState() {
    super.initState();
    _tabs = TabController(length: 2, vsync: this)
      ..addListener(_handleTabChanged);
    if (widget.session.isLoggedIn) {
      unawaited(_loadPreferencesTab());
    } else {
      _preferencesLoading = false;
    }
  }

  @override
  void dispose() {
    _tabs.removeListener(_handleTabChanged);
    _tabs.dispose();
    super.dispose();
  }

  void _handleTabChanged() {
    if (!widget.session.isLoggedIn) return;
    if (_tabs.index == 1 &&
        !_mutedLoaded &&
        !_mutedLoading &&
        _mutedError == null) {
      unawaited(_loadMutedTab());
    }
  }

  @override
  void onSessionGenerationChanged() {
    if (!widget.session.isLoggedIn && _tabs.index != 0) {
      _tabs.index = 0;
    }
    setState(() {
      _overview = null;
      _privacy = const RecommendationPrivacySettings();
      _selectedInterestIds = {};
      _dismissedArticles = const [];
      _hasMoreDismissedArticles = false;
      _dismissedPage = 1;
      _loadingMoreArticles = false;
      _mutedAuthors = const [];
      _mutedTags = const [];
      _preferencesLoading = widget.session.isLoggedIn;
      _preferencesLoaded = false;
      _preferencesError = null;
      _mutedLoading = false;
      _mutedLoaded = false;
      _mutedError = null;
      _savingInterests = false;
      _savingPrivacy = false;
      _restoringAllArticles = false;
      _busyArticleIds = const {};
      _busyAuthorIds = const {};
      _busyTagIds = const {};
      _removingDeclaredIds = const {};
    });
    if (widget.session.isLoggedIn) {
      unawaited(_loadPreferencesTab());
      if (_tabs.index == 1) {
        unawaited(_loadMutedTab());
      }
    }
  }

  Future<void> _loadPreferencesTab({bool refresh = false}) async {
    final owner = widget.session.generation;
    if (!refresh) {
      setState(() {
        _preferencesLoading = true;
        _preferencesError = null;
      });
    }
    try {
      final results = await Future.wait<Object>([
        widget.resources.interestOverview(),
        widget.resources.recommendationPrivacy(),
      ]);
      if (!mounted || owner != widget.session.generation) return;
      final overview = results[0] as InterestOverview;
      final privacy = results[1] as RecommendationPrivacySettings;
      setState(() {
        _overview = overview;
        _privacy = privacy;
        _selectedInterestIds = {
          for (final tag in overview.declared) tag.id,
          for (final option in overview.options)
            if (option.selected) option.tagId,
        };
        _preferencesLoaded = true;
        _preferencesError = null;
        _preferencesLoading = false;
      });
    } catch (exception) {
      if (!mounted || owner != widget.session.generation) return;
      final message = formatUserError(exception, fallback: '加载推荐偏好失败，请稍后重试');
      if (refresh && _preferencesLoaded) {
        showAppSnackBar(context, message);
      } else {
        setState(() {
          _preferencesError = message;
          _preferencesLoading = false;
        });
      }
    }
  }

  Future<void> _loadMutedTab({bool refresh = false}) async {
    if (_mutedLoading) return;
    final owner = widget.session.generation;
    setState(() {
      _mutedLoading = true;
      if (!refresh) {
        _mutedError = null;
      }
    });
    try {
      final results = await Future.wait<Object>([
        widget.resources.dismissedRecommendationArticles(1),
        widget.resources.mutedRecommendationAuthors(),
        widget.resources.mutedRecommendationTags(),
      ]);
      if (!mounted || owner != widget.session.generation) return;
      final articlesSlice =
          results[0] as PageSlice<DismissedRecommendationArticle>;
      final authors = results[1] as List<MutedRecommendationAuthor>;
      final tags = results[2] as List<MutedRecommendationTag>;
      setState(() {
        _dismissedArticles = articlesSlice.items;
        _hasMoreDismissedArticles = articlesSlice.hasMore;
        _dismissedPage = 1;
        _mutedAuthors = authors;
        _mutedTags = tags;
        _mutedLoaded = true;
        _mutedError = null;
        _mutedLoading = false;
      });
    } catch (exception) {
      if (!mounted || owner != widget.session.generation) return;
      final message = formatUserError(exception, fallback: '加载不想看的内容失败，请稍后重试');
      if (refresh && _mutedLoaded) {
        setState(() => _mutedLoading = false);
        showAppSnackBar(context, message);
      } else {
        setState(() {
          _mutedError = message;
          _mutedLoading = false;
        });
      }
    }
  }

  Future<void> _loadMoreDismissedArticles() async {
    if (_loadingMoreArticles || !_hasMoreDismissedArticles) return;
    final owner = widget.session.generation;
    setState(() => _loadingMoreArticles = true);
    try {
      final nextPage = _dismissedPage + 1;
      final slice = await widget.resources.dismissedRecommendationArticles(
        nextPage,
      );
      if (!mounted || owner != widget.session.generation) return;
      final seen = _dismissedArticles.map((item) => item.content.id).toSet();
      setState(() {
        _dismissedArticles = List.unmodifiable([
          ..._dismissedArticles,
          for (final item in slice.items)
            if (seen.add(item.content.id)) item,
        ]);
        _hasMoreDismissedArticles = slice.hasMore;
        _dismissedPage = nextPage;
      });
    } catch (exception) {
      if (!mounted || owner != widget.session.generation) return;
      showAppSnackBar(
        context,
        formatUserError(exception, fallback: '加载失败，请稍后重试'),
      );
    } finally {
      if (mounted && owner == widget.session.generation) {
        setState(() => _loadingMoreArticles = false);
      }
    }
  }

  Future<void> _updatePrivacy(RecommendationPrivacySettings next) async {
    if (_savingPrivacy || !widget.session.isLoggedIn) return;
    await runOptimisticSettingUpdate<RecommendationPrivacySettings>(
      context: context,
      session: widget.session,
      updateState: setState,
      previous: _privacy,
      next: next,
      assignValue: (value) => _privacy = value,
      assignSaving: (saving) => _savingPrivacy = saving,
      persist: () => widget.resources.updateRecommendationPrivacy(next),
      errorFallback: '更新推荐设置失败，请稍后重试',
    );
  }

  Future<void> _saveInterests() async {
    if (_savingInterests || !widget.session.isLoggedIn) return;
    final owner = widget.session.generation;
    setState(() => _savingInterests = true);
    try {
      final overview = _overview;
      final ordered = <int>{
        if (overview != null) ...[
          for (final option in overview.options)
            if (_selectedInterestIds.contains(option.tagId)) option.tagId,
          for (final tag in overview.declared)
            if (_selectedInterestIds.contains(tag.id)) tag.id,
        ],
      }.toList(growable: false);
      final updated = await widget.resources.declareInterests(ordered);
      if (!mounted || owner != widget.session.generation) return;
      final updatedMutedTags = _mutedTags
          .where((tag) => !ordered.contains(tag.id))
          .toList(growable: false);
      setState(() {
        _overview = updated;
        _selectedInterestIds = {
          for (final tag in updated.declared) tag.id,
          for (final option in updated.options)
            if (option.selected) option.tagId,
        };
        _mutedTags = updatedMutedTags;
      });
      showAppSnackBar(context, '已保存兴趣偏好');
    } catch (exception) {
      if (!mounted || owner != widget.session.generation) return;
      showAppSnackBar(
        context,
        formatUserError(exception, fallback: '保存兴趣偏好失败，请稍后重试'),
      );
    } finally {
      if (mounted && owner == widget.session.generation) {
        setState(() => _savingInterests = false);
      }
    }
  }

  Future<void> _removeDeclaredInterest(RecommendationTagRef tag) async {
    if (!widget.session.isLoggedIn) return;
    await runSessionGuardedItemAction<int>(
      context: context,
      session: widget.session,
      updateState: setState,
      itemId: tag.id,
      readBusyIds: () => _removingDeclaredIds,
      assignBusyIds: (next) => _removingDeclaredIds = next,
      action: () => widget.resources.removeDeclaredInterest(tag.id),
      onSuccessState: () {
        final current = _overview;
        _selectedInterestIds = {..._selectedInterestIds}..remove(tag.id);
        if (current != null) {
          _overview = InterestOverview(
            options: current.options
                .map(
                  (opt) =>
                      opt.tagId == tag.id ? opt.copyWith(selected: false) : opt,
                )
                .toList(growable: false),
            declared: current.declared
                .where((item) => item.id != tag.id)
                .toList(growable: false),
            onboardingPending: current.onboardingPending,
          );
        }
      },
      successMessage: '已移除兴趣「${tag.name}」',
      errorFallback: '移除兴趣失败，请稍后重试',
    );
  }

  Future<void> _restoreArticle(DismissedRecommendationArticle entry) {
    final id = entry.content.id;
    return runSessionGuardedItemAction<int>(
      context: context,
      session: widget.session,
      updateState: setState,
      itemId: id,
      readBusyIds: () => _busyArticleIds,
      assignBusyIds: (next) => _busyArticleIds = next,
      action: () => widget.resources.restoreRecommendationArticle(id),
      onSuccessState: () {
        _dismissedArticles = _dismissedArticles
            .where((item) => item.content.id != id)
            .toList(growable: false);
      },
      successMessage: '已恢复《${entry.content.title}》',
      errorFallback: '恢复内容失败，请稍后重试',
    );
  }

  Future<void> _restoreAllArticles() async {
    if (_restoringAllArticles || _dismissedArticles.isEmpty) return;
    final owner = widget.session.generation;
    setState(() => _restoringAllArticles = true);
    try {
      final restored = await widget.resources
          .restoreAllRecommendationArticles();
      if (!mounted || owner != widget.session.generation) return;
      setState(() {
        _dismissedArticles = const [];
        _hasMoreDismissedArticles = false;
        _dismissedPage = 1;
      });
      showAppSnackBar(context, '已恢复 $restored 条内容');
    } catch (exception) {
      if (!mounted || owner != widget.session.generation) return;
      showAppSnackBar(
        context,
        formatUserError(exception, fallback: '恢复全部内容失败，请稍后重试'),
      );
    } finally {
      if (mounted && owner == widget.session.generation) {
        setState(() => _restoringAllArticles = false);
      }
    }
  }

  Future<void> _unmuteAuthor(MutedRecommendationAuthor author) =>
      runSessionGuardedItemAction<int>(
        context: context,
        session: widget.session,
        updateState: setState,
        itemId: author.id,
        readBusyIds: () => _busyAuthorIds,
        assignBusyIds: (next) => _busyAuthorIds = next,
        action: () => widget.resources.unmuteRecommendationAuthor(author.id),
        onSuccessState: () {
          _mutedAuthors = _mutedAuthors
              .where((item) => item.id != author.id)
              .toList(growable: false);
        },
        successMessage: '已恢复推荐作者「${author.displayName}」',
        errorFallback: '恢复推荐作者失败，请稍后重试',
      );

  Future<void> _unmuteTag(MutedRecommendationTag tag) =>
      runSessionGuardedItemAction<int>(
        context: context,
        session: widget.session,
        updateState: setState,
        itemId: tag.id,
        readBusyIds: () => _busyTagIds,
        assignBusyIds: (next) => _busyTagIds = next,
        action: () => widget.resources.unmuteRecommendationTag(tag.id),
        onSuccessState: () {
          _mutedTags = _mutedTags
              .where((item) => item.id != tag.id)
              .toList(growable: false);
        },
        successMessage: '已恢复推荐标签「${tag.name}」',
        errorFallback: '恢复推荐标签失败，请稍后重试',
      );

  Widget _buildLoadingSkeleton() => Center(
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 720),
      child: ShimmerSweep(
        child: ListView(
          physics: const NeverScrollableScrollPhysics(),
          padding: const EdgeInsets.all(20),
          children: const [
            DetailSectionSkeleton(lineCount: 3, radius: 18),
            SizedBox(height: 20),
            SettingsGroupSkeleton(rowCount: 4),
          ],
        ),
      ),
    ),
  );

  Widget _buildSliverCardRow({
    required ColorScheme scheme,
    required bool isFirst,
    required bool isLast,
    required Widget child,
  }) {
    const corner = Radius.circular(20);
    final borderRadius = BorderRadius.vertical(
      top: isFirst ? corner : Radius.zero,
      bottom: isLast ? corner : Radius.zero,
    );
    return Material(
      color: AppTheme.cardColorOf(scheme),
      shape: AppTheme.cardShapeOf(scheme, borderRadius: borderRadius),
      clipBehavior: Clip.antiAlias,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [child, if (!isLast) const Divider(height: 1)],
      ),
    );
  }

  Widget _buildInterestsTab(ThemeData theme, ColorScheme scheme) {
    if (_preferencesLoading && !_preferencesLoaded) {
      return _buildLoadingSkeleton();
    }
    if (_preferencesError != null && !_preferencesLoaded) {
      return StatePanel(
        message: _preferencesError!,
        action: () => unawaited(_loadPreferencesTab()),
      );
    }

    final overview = _overview;
    final optionIds = {
      for (final option in overview?.options ?? const <InterestOption>[])
        option.tagId,
    };
    final extraDeclared = [
      for (final tag in overview?.declared ?? const <RecommendationTagRef>[])
        if (!optionIds.contains(tag.id)) tag,
    ];

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 720),
        child: RefreshIndicator(
          onRefresh: () => _loadPreferencesTab(refresh: true),
          child: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              Text('推荐开关', style: theme.textTheme.titleLarge),
              const SizedBox(height: 12),
              SettingsSectionCard(
                child: Column(
                  children: [
                    SwitchListTile(
                      key: const ValueKey('feed-pref-personalized-switch'),
                      title: const Text('个性化推荐'),
                      subtitle: const Text('关闭后首页推荐将仅按热度排序，不弹兴趣引导'),
                      value: _privacy.personalizedEnabled,
                      onChanged: _savingPrivacy
                          ? null
                          : (val) => _updatePrivacy(
                              _privacy.copyWith(personalizedEnabled: val),
                            ),
                    ),
                    const Divider(height: 1),
                    SwitchListTile(
                      key: const ValueKey('feed-pref-history-switch'),
                      title: const Text('记录浏览历史'),
                      subtitle: const Text('用于同步阅读记录与优化推荐'),
                      value: _privacy.historyEnabled,
                      onChanged: _savingPrivacy
                          ? null
                          : (val) => _updatePrivacy(
                              _privacy.copyWith(historyEnabled: val),
                            ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 24),
              Row(
                children: [
                  Expanded(
                    child: Text('兴趣标签', style: theme.textTheme.titleLarge),
                  ),
                  FilledButton(
                    key: const ValueKey('feed-pref-save-interests'),
                    onPressed: _savingInterests ? null : _saveInterests,
                    child: _savingInterests
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Text('保存兴趣'),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              SettingsSectionCard(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: (overview == null || overview.options.isEmpty)
                      ? Text(
                          '暂无可选兴趣标签',
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        )
                      : Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            for (final option in overview.options)
                              FilterChip(
                                key: ValueKey(
                                  'settings-interest-chip-${option.tagId}',
                                ),
                                label: Text(option.name),
                                selected: _selectedInterestIds.contains(
                                  option.tagId,
                                ),
                                onSelected: _savingInterests
                                    ? null
                                    : (selected) {
                                        setState(() {
                                          if (selected) {
                                            _selectedInterestIds.add(
                                              option.tagId,
                                            );
                                          } else {
                                            _selectedInterestIds.remove(
                                              option.tagId,
                                            );
                                          }
                                        });
                                      },
                              ),
                          ],
                        ),
                ),
              ),
              if (extraDeclared.isNotEmpty) ...[
                const SizedBox(height: 24),
                Text('其他已选标签', style: theme.textTheme.titleMedium),
                const SizedBox(height: 10),
                SettingsSectionCard(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final tag in extraDeclared)
                          InputChip(
                            key: ValueKey('settings-declared-tag-${tag.id}'),
                            label: Text(tag.name),
                            onDeleted: _removingDeclaredIds.contains(tag.id)
                                ? null
                                : () => _removeDeclaredInterest(tag),
                          ),
                      ],
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildMutedTab(ThemeData theme, ColorScheme scheme) {
    if ((_mutedLoading && !_mutedLoaded) ||
        (!_mutedLoaded && _mutedError == null)) {
      return _buildLoadingSkeleton();
    }
    if (_mutedError != null && !_mutedLoaded) {
      return StatePanel(
        message: _mutedError!,
        action: () => unawaited(_loadMutedTab()),
      );
    }

    final articleRowCount =
        _dismissedArticles.length + (_hasMoreDismissedArticles ? 1 : 0);

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 720),
        child: RefreshIndicator(
          onRefresh: () => _loadMutedTab(refresh: true),
          child: CustomScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            slivers: [
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(20, 20, 20, 12),
                sliver: SliverToBoxAdapter(
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          '不想看的作品 (${_dismissedArticles.length})',
                          style: theme.textTheme.titleLarge,
                        ),
                      ),
                      if (_dismissedArticles.isNotEmpty)
                        TextButton(
                          key: const ValueKey('restore-all-articles-button'),
                          onPressed: _restoringAllArticles
                              ? null
                              : _restoreAllArticles,
                          child: const Text('全部恢复'),
                        ),
                    ],
                  ),
                ),
              ),
              if (_dismissedArticles.isEmpty)
                SliverPadding(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  sliver: SliverToBoxAdapter(
                    child: SettingsSectionCard(
                      child: Padding(
                        padding: const EdgeInsets.all(20),
                        child: Text(
                          '暂无隐藏的作品',
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                    ),
                  ),
                )
              else
                SliverPadding(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  sliver: SliverList.builder(
                    itemCount: articleRowCount,
                    itemBuilder: (context, index) {
                      final isFirst = index == 0;
                      final isLast = index == articleRowCount - 1;
                      if (index == _dismissedArticles.length) {
                        return _buildSliverCardRow(
                          scheme: scheme,
                          isFirst: isFirst,
                          isLast: isLast,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 4),
                            child: Center(
                              child: TextButton(
                                onPressed: _loadingMoreArticles
                                    ? null
                                    : _loadMoreDismissedArticles,
                                child: Text(
                                  _loadingMoreArticles ? '加载中…' : '加载更多',
                                ),
                              ),
                            ),
                          ),
                        );
                      }
                      final entry = _dismissedArticles[index];
                      return _buildSliverCardRow(
                        scheme: scheme,
                        isFirst: isFirst,
                        isLast: isLast,
                        child: ListTile(
                          key: ValueKey(
                            'dismissed-article-tile-${entry.content.id}',
                          ),
                          title: Text(
                            entry.content.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          subtitle: Text(
                            entry.dismissedAt.isEmpty
                                ? entry.content.author
                                : '${entry.content.author} · 隐藏于 ${entry.dismissedAt}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          trailing: OutlinedButton(
                            key: ValueKey(
                              'restore-article-${entry.content.id}',
                            ),
                            onPressed:
                                _busyArticleIds.contains(entry.content.id)
                                ? null
                                : () => _restoreArticle(entry),
                            child: const Text('恢复'),
                          ),
                        ),
                      );
                    },
                  ),
                ),
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(20, 24, 20, 12),
                sliver: SliverToBoxAdapter(
                  child: Text(
                    '减少推荐的作者 (${_mutedAuthors.length})',
                    style: theme.textTheme.titleLarge,
                  ),
                ),
              ),
              if (_mutedAuthors.isEmpty)
                SliverPadding(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  sliver: SliverToBoxAdapter(
                    child: SettingsSectionCard(
                      child: Padding(
                        padding: const EdgeInsets.all(20),
                        child: Text(
                          '暂无减少推荐的作者',
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                    ),
                  ),
                )
              else
                SliverPadding(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  sliver: SliverList.builder(
                    itemCount: _mutedAuthors.length,
                    itemBuilder: (context, index) {
                      final author = _mutedAuthors[index];
                      return _buildSliverCardRow(
                        scheme: scheme,
                        isFirst: index == 0,
                        isLast: index == _mutedAuthors.length - 1,
                        child: ListTile(
                          key: ValueKey('muted-author-tile-${author.id}'),
                          leading: UserAvatar(
                            source: author.avatarUrl,
                            images: widget.images,
                          ),
                          title: Text(author.displayName),
                          subtitle: author.mutedAt.isEmpty
                              ? null
                              : Text('设置于 ${author.mutedAt}'),
                          trailing: OutlinedButton(
                            key: ValueKey('unmute-author-${author.id}'),
                            onPressed: _busyAuthorIds.contains(author.id)
                                ? null
                                : () => _unmuteAuthor(author),
                            child: const Text('恢复'),
                          ),
                        ),
                      );
                    },
                  ),
                ),
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(20, 24, 20, 12),
                sliver: SliverToBoxAdapter(
                  child: Text(
                    '减少推荐的标签 (${_mutedTags.length})',
                    style: theme.textTheme.titleLarge,
                  ),
                ),
              ),
              if (_mutedTags.isEmpty)
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
                  sliver: SliverToBoxAdapter(
                    child: SettingsSectionCard(
                      child: Padding(
                        padding: const EdgeInsets.all(20),
                        child: Text(
                          '暂无减少推荐的标签',
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                    ),
                  ),
                )
              else
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
                  sliver: SliverList.builder(
                    itemCount: _mutedTags.length,
                    itemBuilder: (context, index) {
                      final tag = _mutedTags[index];
                      return _buildSliverCardRow(
                        scheme: scheme,
                        isFirst: index == 0,
                        isLast: index == _mutedTags.length - 1,
                        child: ListTile(
                          key: ValueKey('muted-tag-tile-${tag.id}'),
                          leading: const Icon(Icons.label_off_outlined),
                          title: Text(tag.name),
                          subtitle: tag.mutedAt.isEmpty
                              ? null
                              : Text('设置于 ${tag.mutedAt}'),
                          trailing: OutlinedButton(
                            key: ValueKey('unmute-tag-${tag.id}'),
                            onPressed: _busyTagIds.contains(tag.id)
                                ? null
                                : () => _unmuteTag(tag),
                            child: const Text('恢复'),
                          ),
                        ),
                      );
                    },
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    if (!widget.session.isLoggedIn) {
      return Scaffold(
        appBar: AppBar(title: const Text('兴趣与推荐偏好')),
        body: StatePanel(
          message: '登录后管理兴趣与推荐偏好',
          icon: Icons.tune_outlined,
          actionLabel: '登录',
          action: widget.onLogin,
        ),
      );
    }
    return Scaffold(
      appBar: AppBar(
        title: const Text('兴趣与推荐偏好'),
        bottom: TabBar(
          controller: _tabs,
          tabs: const [
            Tab(key: ValueKey('feed-pref-tab-interests'), text: '兴趣标签'),
            Tab(key: ValueKey('feed-pref-tab-muted'), text: '不想看的内容'),
          ],
        ),
      ),
      body: TabBarView(
        controller: _tabs,
        children: [
          _buildInterestsTab(theme, scheme),
          _buildMutedTab(theme, scheme),
        ],
      ),
    );
  }
}

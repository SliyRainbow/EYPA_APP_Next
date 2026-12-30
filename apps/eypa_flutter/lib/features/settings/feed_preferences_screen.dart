import 'dart:async';
import 'package:flutter/material.dart';
import '../../core/auth/session.dart';
import '../../core/media/media_image_cache.dart';
import '../../core/utils/error_formatter.dart';
import '../../design_system/app_theme.dart';
import '../../design_system/components/shimmer_skeleton.dart';
import '../../design_system/components/state_panel.dart';
import '../../design_system/components/user_avatar.dart';
import '../../domain/models/page_slice.dart';
import '../../domain/models/recommendation_preferences.dart';
import '../../domain/repositories/resource_repository.dart';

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

class _FeedPreferencesScreenState extends State<FeedPreferencesScreen> {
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
  bool _loading = true;
  bool _savingInterests = false;
  bool _savingPrivacy = false;
  bool _restoringAllArticles = false;
  Set<int> _busyArticleIds = const {};
  Set<int> _busyAuthorIds = const {};
  Set<int> _busyTagIds = const {};
  Set<int> _removingDeclaredIds = const {};
  String? _error;
  late int _generation;

  @override
  void initState() {
    super.initState();
    _generation = widget.session.generation;
    widget.session.addListener(_onSessionChanged);
    if (widget.session.isLoggedIn) {
      unawaited(_load());
    } else {
      _loading = false;
    }
  }

  @override
  void dispose() {
    widget.session.removeListener(_onSessionChanged);
    super.dispose();
  }

  void _onSessionChanged() {
    if (_generation == widget.session.generation) return;
    _generation = widget.session.generation;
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
      _savingInterests = false;
      _savingPrivacy = false;
      _restoringAllArticles = false;
      _busyArticleIds = const {};
      _busyAuthorIds = const {};
      _busyTagIds = const {};
      _removingDeclaredIds = const {};
      _error = null;
    });
    if (widget.session.isLoggedIn) {
      unawaited(_load());
    } else {
      setState(() => _loading = false);
    }
  }

  Future<void> _load() async {
    final owner = widget.session.generation;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final results = await Future.wait<Object>([
        widget.resources.interestOverview(),
        widget.resources.recommendationPrivacy(),
        widget.resources.dismissedRecommendationArticles(1),
        widget.resources.mutedRecommendationAuthors(),
        widget.resources.mutedRecommendationTags(),
      ]);
      if (!mounted || owner != widget.session.generation) return;
      final overview = results[0] as InterestOverview;
      final privacy = results[1] as RecommendationPrivacySettings;
      final articlesSlice =
          results[2] as PageSlice<DismissedRecommendationArticle>;
      final authors = results[3] as List<MutedRecommendationAuthor>;
      final tags = results[4] as List<MutedRecommendationTag>;
      setState(() {
        _overview = overview;
        _privacy = privacy;
        _selectedInterestIds = {
          for (final tag in overview.declared) tag.id,
          for (final option in overview.options)
            if (option.selected) option.tagId,
        };
        _dismissedArticles = articlesSlice.items;
        _hasMoreDismissedArticles = articlesSlice.hasMore;
        _dismissedPage = 1;
        _mutedAuthors = authors;
        _mutedTags = tags;
        _loading = false;
      });
    } catch (exception) {
      if (!mounted || owner != widget.session.generation) return;
      setState(() {
        _error = formatUserError(exception, fallback: '加载推荐偏好失败，请稍后重试');
        _loading = false;
      });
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
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(formatUserError(exception, fallback: '加载失败，请稍后重试')),
        ),
      );
    } finally {
      if (mounted && owner == widget.session.generation) {
        setState(() => _loadingMoreArticles = false);
      }
    }
  }

  Future<void> _updatePrivacy(RecommendationPrivacySettings next) async {
    if (_savingPrivacy || !widget.session.isLoggedIn) return;
    final owner = widget.session.generation;
    final previous = _privacy;
    setState(() {
      _privacy = next;
      _savingPrivacy = true;
    });
    try {
      final saved = await widget.resources.updateRecommendationPrivacy(next);
      if (!mounted || owner != widget.session.generation) return;
      setState(() => _privacy = saved);
    } catch (exception) {
      if (!mounted || owner != widget.session.generation) return;
      setState(() => _privacy = previous);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(formatUserError(exception, fallback: '更新推荐设置失败，请稍后重试')),
        ),
      );
    } finally {
      if (mounted && owner == widget.session.generation) {
        setState(() => _savingPrivacy = false);
      }
    }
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
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('已保存兴趣偏好')));
    } catch (exception) {
      if (!mounted || owner != widget.session.generation) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(formatUserError(exception, fallback: '保存兴趣偏好失败，请稍后重试')),
        ),
      );
    } finally {
      if (mounted && owner == widget.session.generation) {
        setState(() => _savingInterests = false);
      }
    }
  }

  Future<void> _removeDeclaredInterest(RecommendationTagRef tag) async {
    if (_removingDeclaredIds.contains(tag.id) || !widget.session.isLoggedIn) {
      return;
    }
    final owner = widget.session.generation;
    setState(() => _removingDeclaredIds = {..._removingDeclaredIds, tag.id});
    try {
      await widget.resources.removeDeclaredInterest(tag.id);
      if (!mounted || owner != widget.session.generation) return;
      final current = _overview;
      setState(() {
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
      });
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('已移除兴趣「${tag.name}」')));
    } catch (exception) {
      if (!mounted || owner != widget.session.generation) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(formatUserError(exception, fallback: '移除兴趣失败，请稍后重试')),
        ),
      );
    } finally {
      if (mounted && owner == widget.session.generation) {
        setState(
          () =>
              _removingDeclaredIds = {..._removingDeclaredIds}..remove(tag.id),
        );
      }
    }
  }

  Future<void> _restoreArticle(DismissedRecommendationArticle entry) async {
    final id = entry.content.id;
    if (_busyArticleIds.contains(id)) return;
    final owner = widget.session.generation;
    setState(() => _busyArticleIds = {..._busyArticleIds, id});
    try {
      await widget.resources.restoreRecommendationArticle(id);
      if (!mounted || owner != widget.session.generation) return;
      setState(() {
        _dismissedArticles = _dismissedArticles
            .where((item) => item.content.id != id)
            .toList(growable: false);
      });
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('已恢复《${entry.content.title}》')));
    } catch (exception) {
      if (!mounted || owner != widget.session.generation) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(formatUserError(exception, fallback: '恢复内容失败，请稍后重试')),
        ),
      );
    } finally {
      if (mounted && owner == widget.session.generation) {
        setState(() => _busyArticleIds = {..._busyArticleIds}..remove(id));
      }
    }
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
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('已恢复 $restored 条内容')));
    } catch (exception) {
      if (!mounted || owner != widget.session.generation) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(formatUserError(exception, fallback: '恢复全部内容失败，请稍后重试')),
        ),
      );
    } finally {
      if (mounted && owner == widget.session.generation) {
        setState(() => _restoringAllArticles = false);
      }
    }
  }

  Future<void> _unmuteAuthor(MutedRecommendationAuthor author) async {
    if (_busyAuthorIds.contains(author.id)) return;
    final owner = widget.session.generation;
    setState(() => _busyAuthorIds = {..._busyAuthorIds, author.id});
    try {
      await widget.resources.unmuteRecommendationAuthor(author.id);
      if (!mounted || owner != widget.session.generation) return;
      setState(() {
        _mutedAuthors = _mutedAuthors
            .where((item) => item.id != author.id)
            .toList(growable: false);
      });
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('已恢复推荐作者「${author.displayName}」')));
    } catch (exception) {
      if (!mounted || owner != widget.session.generation) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(formatUserError(exception, fallback: '恢复推荐作者失败，请稍后重试')),
        ),
      );
    } finally {
      if (mounted && owner == widget.session.generation) {
        setState(() => _busyAuthorIds = {..._busyAuthorIds}..remove(author.id));
      }
    }
  }

  Future<void> _unmuteTag(MutedRecommendationTag tag) async {
    if (_busyTagIds.contains(tag.id)) return;
    final owner = widget.session.generation;
    setState(() => _busyTagIds = {..._busyTagIds, tag.id});
    try {
      await widget.resources.unmuteRecommendationTag(tag.id);
      if (!mounted || owner != widget.session.generation) return;
      setState(() {
        _mutedTags = _mutedTags
            .where((item) => item.id != tag.id)
            .toList(growable: false);
      });
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('已恢复推荐标签「${tag.name}」')));
    } catch (exception) {
      if (!mounted || owner != widget.session.generation) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(formatUserError(exception, fallback: '恢复推荐标签失败，请稍后重试')),
        ),
      );
    } finally {
      if (mounted && owner == widget.session.generation) {
        setState(() => _busyTagIds = {..._busyTagIds}..remove(tag.id));
      }
    }
  }

  Widget _card(ColorScheme scheme, {required Widget child}) => DecoratedBox(
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(20),
      boxShadow: AppTheme.cardShadowOf(scheme),
    ),
    child: Card(shape: AppTheme.cardShapeOf(scheme, radius: 20), child: child),
  );

  Widget _buildInterestsTab(ThemeData theme, ColorScheme scheme) {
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
          onRefresh: _load,
          child: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              Text('推荐开关', style: theme.textTheme.titleLarge),
              const SizedBox(height: 12),
              _card(
                scheme,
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
              _card(
                scheme,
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
                _card(
                  scheme,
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

  Widget _buildMutedTab(ThemeData theme, ColorScheme scheme) => Center(
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 720),
      child: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            Row(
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
            const SizedBox(height: 12),
            _card(
              scheme,
              child: _dismissedArticles.isEmpty
                  ? Padding(
                      padding: const EdgeInsets.all(20),
                      child: Text(
                        '暂无隐藏的作品',
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    )
                  : Column(
                      children: [
                        for (final entry in _dismissedArticles)
                          ListTile(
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
                        if (_hasMoreDismissedArticles)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: TextButton(
                              onPressed: _loadingMoreArticles
                                  ? null
                                  : _loadMoreDismissedArticles,
                              child: Text(
                                _loadingMoreArticles ? '加载中…' : '加载更多',
                              ),
                            ),
                          ),
                      ],
                    ),
            ),
            const SizedBox(height: 24),
            Text(
              '减少推荐的作者 (${_mutedAuthors.length})',
              style: theme.textTheme.titleLarge,
            ),
            const SizedBox(height: 12),
            _card(
              scheme,
              child: _mutedAuthors.isEmpty
                  ? Padding(
                      padding: const EdgeInsets.all(20),
                      child: Text(
                        '暂无减少推荐的作者',
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    )
                  : Column(
                      children: [
                        for (final author in _mutedAuthors)
                          ListTile(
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
                      ],
                    ),
            ),
            const SizedBox(height: 24),
            Text(
              '减少推荐的标签 (${_mutedTags.length})',
              style: theme.textTheme.titleLarge,
            ),
            const SizedBox(height: 12),
            _card(
              scheme,
              child: _mutedTags.isEmpty
                  ? Padding(
                      padding: const EdgeInsets.all(20),
                      child: Text(
                        '暂无减少推荐的标签',
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    )
                  : Column(
                      children: [
                        for (final tag in _mutedTags)
                          ListTile(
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
                      ],
                    ),
            ),
          ],
        ),
      ),
    ),
  );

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
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('兴趣与推荐偏好'),
          bottom: const TabBar(
            tabs: [
              Tab(key: ValueKey('feed-pref-tab-interests'), text: '兴趣标签'),
              Tab(key: ValueKey('feed-pref-tab-muted'), text: '不想看的内容'),
            ],
          ),
        ),
        body: _loading
            ? Center(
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
              )
            : _error != null
            ? StatePanel(message: _error!, action: _load)
            : TabBarView(
                children: [
                  _buildInterestsTab(theme, scheme),
                  _buildMutedTab(theme, scheme),
                ],
              ),
      ),
    );
  }
}

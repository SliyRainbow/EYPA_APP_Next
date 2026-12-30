import 'dart:async';
import 'package:flutter/material.dart';
import '../../core/auth/session.dart';
import '../../core/media/media_image_cache.dart';
import '../../core/utils/error_formatter.dart';
import '../../design_system/app_theme.dart';
import '../../design_system/components/shimmer_skeleton.dart';
import '../../design_system/components/state_panel.dart';
import '../../design_system/components/user_avatar.dart';
import '../../domain/models/content_section.dart';
import '../../domain/models/user_profile.dart';
import '../../domain/repositories/profile_repository.dart';
import '../../domain/repositories/resource_repository.dart';
import 'feed_preferences_screen.dart';

class PrivacySettingsScreen extends StatefulWidget {
  const PrivacySettingsScreen({
    super.key,
    required this.profiles,
    required this.resources,
    required this.session,
    required this.images,
    required this.onLogin,
  });

  final ProfileRepository profiles;
  final ResourceRepository resources;
  final Session session;
  final MediaImageCache images;
  final VoidCallback onLogin;

  @override
  State<PrivacySettingsScreen> createState() => _PrivacySettingsScreenState();
}

class _PrivacySettingsScreenState extends State<PrivacySettingsScreen> {
  UserPrivacySettings _privacy = const UserPrivacySettings();
  CollectionVisibility _collectionVisibility =
      CollectionVisibility.publicCollection;
  List<BlockedUser> _blocked = const [];
  bool _loading = true;
  bool _saving = false;
  Set<int> _unblockingIds = const {};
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
      _privacy = const UserPrivacySettings();
      _collectionVisibility = CollectionVisibility.publicCollection;
      _blocked = const [];
      _unblockingIds = const {};
      _saving = false;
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
        widget.profiles.getPrivacySettings(),
        widget.resources.defaultCollectionVisibility(),
        widget.profiles.blockedUsers(),
      ]);
      if (!mounted || owner != widget.session.generation) return;
      setState(() {
        _privacy = results[0] as UserPrivacySettings;
        _collectionVisibility = results[1] as CollectionVisibility;
        _blocked = results[2] as List<BlockedUser>;
        _loading = false;
      });
    } catch (exception) {
      if (!mounted || owner != widget.session.generation) return;
      setState(() {
        _error = formatUserError(exception, fallback: '加载隐私设置失败，请稍后重试');
        _loading = false;
      });
    }
  }

  Future<void> _updatePrivacy(UserPrivacySettings next) async {
    if (_saving || !widget.session.isLoggedIn) return;
    final owner = widget.session.generation;
    final previous = _privacy;
    setState(() {
      _privacy = next;
      _saving = true;
    });
    try {
      final saved = await widget.profiles.updatePrivacySettings(next);
      if (!mounted || owner != widget.session.generation) return;
      setState(() => _privacy = saved);
    } catch (exception) {
      if (!mounted || owner != widget.session.generation) return;
      setState(() => _privacy = previous);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(formatUserError(exception, fallback: '更新隐私设置失败，请稍后重试')),
        ),
      );
    } finally {
      if (mounted && owner == widget.session.generation) {
        setState(() => _saving = false);
      }
    }
  }

  Future<void> _updateCollectionVisibility(CollectionVisibility next) async {
    if (_saving || next == _collectionVisibility) return;
    final owner = widget.session.generation;
    final previous = _collectionVisibility;
    setState(() {
      _collectionVisibility = next;
      _saving = true;
    });
    try {
      final saved = await widget.resources.setDefaultCollectionVisibility(next);
      if (!mounted || owner != widget.session.generation) return;
      setState(() => _collectionVisibility = saved);
    } catch (exception) {
      if (!mounted || owner != widget.session.generation) return;
      setState(() => _collectionVisibility = previous);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            formatUserError(exception, fallback: '更新收藏可见性失败，请稍后重试'),
          ),
        ),
      );
    } finally {
      if (mounted && owner == widget.session.generation) {
        setState(() => _saving = false);
      }
    }
  }

  Future<void> _unblock(BlockedUser item) async {
    if (_unblockingIds.contains(item.userId)) return;
    final owner = widget.session.generation;
    setState(() => _unblockingIds = {..._unblockingIds, item.userId});
    try {
      await widget.profiles.setBlocked(item.userId, false);
      if (!mounted || owner != widget.session.generation) return;
      setState(() {
        _blocked = _blocked
            .where((u) => u.userId != item.userId)
            .toList(growable: false);
      });
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('已将 ${item.nickname} 移出黑名单')));
    } catch (exception) {
      if (!mounted || owner != widget.session.generation) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(formatUserError(exception, fallback: '移出黑名单失败，请稍后重试')),
        ),
      );
    } finally {
      if (mounted && owner == widget.session.generation) {
        setState(
          () => _unblockingIds = {..._unblockingIds}..remove(item.userId),
        );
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

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    if (!widget.session.isLoggedIn) {
      return Scaffold(
        appBar: AppBar(title: const Text('隐私与黑名单')),
        body: StatePanel(
          message: '登录后管理隐私设置',
          icon: Icons.shield_outlined,
          actionLabel: '登录',
          action: widget.onLogin,
        ),
      );
    }
    return Scaffold(
      appBar: AppBar(title: const Text('隐私与黑名单')),
      body: _loading
          ? Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 720),
                child: ShimmerSweep(
                  child: ListView(
                    physics: const NeverScrollableScrollPhysics(),
                    padding: const EdgeInsets.all(20),
                    children: const [
                      SettingsGroupSkeleton(rowCount: 3),
                      SizedBox(height: 24),
                      SettingsGroupSkeleton(rowCount: 4),
                    ],
                  ),
                ),
              ),
            )
          : _error != null
          ? StatePanel(message: _error!, action: _load)
          : Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 720),
                child: RefreshIndicator(
                  onRefresh: _load,
                  child: ListView(
                    padding: const EdgeInsets.all(20),
                    children: [
                      Text('私信接收权限', style: theme.textTheme.titleLarge),
                      const SizedBox(height: 12),
                      _card(
                        scheme,
                        child: Column(
                          children: [
                            for (final policy in DirectMessagePolicy.values)
                              ListTile(
                                title: Text(policy.label),
                                trailing: _privacy.directMessagePolicy == policy
                                    ? Icon(Icons.check, color: scheme.primary)
                                    : null,
                                selected:
                                    _privacy.directMessagePolicy == policy,
                                onTap: _saving
                                    ? null
                                    : () => _updatePrivacy(
                                        _privacy.copyWith(
                                          directMessagePolicy: policy,
                                        ),
                                      ),
                              ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 24),
                      Text('主页与资料可见性', style: theme.textTheme.titleLarge),
                      const SizedBox(height: 12),
                      _card(
                        scheme,
                        child: Column(
                          children: [
                            for (final level in ProfileVisibilityLevel.values)
                              ListTile(
                                title: Text(level.label),
                                trailing: _privacy.profileVisibility == level
                                    ? Icon(Icons.check, color: scheme.primary)
                                    : null,
                                selected: _privacy.profileVisibility == level,
                                onTap: _saving
                                    ? null
                                    : () => _updatePrivacy(
                                        _privacy.copyWith(
                                          profileVisibility: level,
                                        ),
                                      ),
                              ),
                            const Divider(height: 1),
                            SwitchListTile(
                              title: const Text('公开我的关注列表'),
                              value: _privacy.followingListPublic,
                              onChanged: _saving
                                  ? null
                                  : (val) => _updatePrivacy(
                                      _privacy.copyWith(
                                        followingListPublic: val,
                                      ),
                                    ),
                            ),
                            SwitchListTile(
                              title: const Text('公开我的粉丝列表'),
                              value: _privacy.followerListPublic,
                              onChanged: _saving
                                  ? null
                                  : (val) => _updatePrivacy(
                                      _privacy.copyWith(
                                        followerListPublic: val,
                                      ),
                                    ),
                            ),
                            SwitchListTile(
                              title: const Text('公开生日（仅月日）'),
                              value: _privacy.birthdayPublic,
                              onChanged: _saving
                                  ? null
                                  : (val) => _updatePrivacy(
                                      _privacy.copyWith(birthdayPublic: val),
                                    ),
                            ),
                            SwitchListTile(
                              title: const Text('公开我的默认收藏夹'),
                              value:
                                  _collectionVisibility ==
                                  CollectionVisibility.publicCollection,
                              onChanged: _saving
                                  ? null
                                  : (val) => _updateCollectionVisibility(
                                      val
                                          ? CollectionVisibility
                                                .publicCollection
                                          : CollectionVisibility
                                                .privateCollection,
                                    ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 24),
                      Text('推荐与兴趣偏好', style: theme.textTheme.titleLarge),
                      const SizedBox(height: 12),
                      _card(
                        scheme,
                        child: ListTile(
                          key: const ValueKey('privacy-feed-preferences-entry'),
                          leading: const Icon(Icons.tune_outlined),
                          title: const Text('兴趣与推荐偏好'),
                          subtitle: const Text('管理兴趣标签与不想看的作品、作者和标签'),
                          trailing: const Icon(Icons.chevron_right),
                          onTap: () => Navigator.of(context).push<void>(
                            MaterialPageRoute(
                              builder: (_) => FeedPreferencesScreen(
                                resources: widget.resources,
                                session: widget.session,
                                images: widget.images,
                                onLogin: widget.onLogin,
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 24),
                      Text(
                        '黑名单 (${_blocked.length})',
                        style: theme.textTheme.titleLarge,
                      ),
                      const SizedBox(height: 12),
                      _card(
                        scheme,
                        child: _blocked.isEmpty
                            ? Padding(
                                padding: const EdgeInsets.all(20),
                                child: Text(
                                  '暂无拉黑用户',
                                  style: theme.textTheme.bodyMedium?.copyWith(
                                    color: scheme.onSurfaceVariant,
                                  ),
                                ),
                              )
                            : Column(
                                children: [
                                  for (final user in _blocked)
                                    ListTile(
                                      leading: UserAvatar(
                                        source: user.avatar,
                                        images: widget.images,
                                      ),
                                      title: Text(user.nickname),
                                      subtitle: user.blockedAt.isEmpty
                                          ? null
                                          : Text('拉黑于 ${user.blockedAt}'),
                                      trailing: OutlinedButton(
                                        onPressed:
                                            _unblockingIds.contains(user.userId)
                                            ? null
                                            : () => _unblock(user),
                                        child: const Text('移出'),
                                      ),
                                    ),
                                ],
                              ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
    );
  }
}

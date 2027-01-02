import 'package:flutter/material.dart';
import '../../app/app_settings.dart';
import '../../core/media/media_image_cache.dart';
import '../../core/utils/formatters.dart';
import '../../core/utils/snackbar_utils.dart';
import '../../design_system/app_theme.dart';
import '../../design_system/components/content_report_dialog.dart';
import '../../design_system/components/shimmer_skeleton.dart';
import '../../design_system/components/state_panel.dart';
import '../../domain/models/community_post.dart';
import '../../domain/models/resource.dart';
import '../../domain/models/user_center.dart';
import '../../domain/models/user_profile.dart';
import '../../domain/repositories/profile_repository.dart';
import 'appearance_quick_sheet.dart';
import 'block_user_dialog.dart';
import 'edit_profile_sheet.dart';
import 'profile_header.dart';
import 'profile_view_model.dart';
import 'public_profile_tabs.dart';

class ProfileScreen extends StatefulWidget {
  const ProfileScreen({
    super.key,
    required this.model,
    required this.images,
    required this.onLogin,
    required this.onPosts,
    required this.onRelation,
    required this.onChat,
    required this.onSettings,
    required this.onCollections,
    this.onUserCollections,
    this.onOpenResource,
    this.onOpenTopic,
    this.onOpenShopfront,
    this.onHistory,
    this.onGrowth,
    this.onDocs,
    this.onPass,
    this.onDecorations,
    this.onOrders,
    this.onAddresses,
    this.onPrivacy,
    this.onModeration,
    this.onWallet,
    this.settings,
    this.demo = false,
  });

  final ProfileViewModel model;
  final MediaImageCache images;
  final VoidCallback onLogin, onSettings, onCollections;
  final VoidCallback? onHistory,
      onGrowth,
      onDocs,
      onPass,
      onDecorations,
      onOrders,
      onAddresses,
      onPrivacy,
      onModeration;
  final ValueChanged<WalletRecordType>? onWallet;
  final AppSettings? settings;
  final void Function(int id, String name) onPosts;
  final void Function(int id, String name)? onUserCollections;
  final ValueChanged<Resource>? onOpenResource;
  final ValueChanged<CommunityPost>? onOpenTopic;
  final ValueChanged<UserProfileStorefront>? onOpenShopfront;
  final void Function(int id, String name, String avatar) onChat;
  final void Function(int id, UserRelation relation) onRelation;
  final bool demo;

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(
      length: PublicProfileTab.values.length,
      vsync: this,
    );
    _tabController.addListener(_onTabChanged);
    widget.model.load();
  }

  @override
  void didUpdateWidget(covariant ProfileScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.model != widget.model) {
      if (_tabController.index != 0) {
        _tabController.index = 0;
      }
      widget.model.selectTab(PublicProfileTab.works);
      widget.model.load();
    }
  }

  void _onTabChanged() {
    if (_tabController.indexIsChanging) return;
    final tab = PublicProfileTab.values[_tabController.index];
    widget.model.selectTab(tab);
  }

  void _selectPublicTab(PublicProfileTab tab) {
    widget.model.selectTab(tab);
    if (_tabController.index != tab.index) {
      _tabController.animateTo(tab.index);
    }
  }

  @override
  void dispose() {
    _tabController.removeListener(_onTabChanged);
    _tabController.dispose();
    widget.model.dispose();
    super.dispose();
  }

  Future<void> _follow() async {
    if (!widget.model.isLoggedIn) {
      widget.onLogin();
      return;
    }
    await widget.model.toggleFollow();
  }

  Future<void> _signIn() async {
    if (!widget.model.isLoggedIn) {
      widget.onLogin();
      return;
    }
    final reward = await widget.model.signIn();
    if (!mounted) return;
    if (reward != null) {
      showAppSnackBar(
        context,
        '签到成功！获得 +${reward.rewardPoints} 积分、+${reward.rewardExp} 经验（连续 ${reward.continueDays} 天）',
      );
    }
  }

  Future<void> _pickImage(ProfileImageSlot slot) async {
    final updated = await widget.model.pickAndUploadImage(slot);
    if (!mounted || !updated) return;
    showAppSnackBar(
      context,
      slot == ProfileImageSlot.avatar ? '头像已更新' : '个人头图已更新',
    );
  }

  Future<void> _report() async {
    final targetId = widget.model.id;
    if (!widget.model.isLoggedIn) {
      widget.onLogin();
      return;
    }
    if (targetId == null) return;
    final submitted = await showContentReportDialog(
      context,
      kind: ReportTargetKind.user,
      currentIdentityGeneration: () => widget.model.session.generation,
      onSubmit: (reason, detail) => widget.model.repository.reportTarget(
        ReportTargetKind.user,
        targetId,
        reason: reason,
        description: detail,
      ),
    );
    if (mounted && submitted) {
      showAppSnackBar(context, '举报已提交');
    }
  }

  Future<void> _toggleBlock() async {
    if (!widget.model.isLoggedIn) {
      widget.onLogin();
      return;
    }
    final owner = widget.model.session.generation;
    final wasBlocked = widget.model.blocked;
    if (!wasBlocked) {
      final confirmed = await showConfirmBlockUserDialog(
        context,
        displayName: widget.model.profile?.name ?? '',
      );
      if (!confirmed ||
          !mounted ||
          owner != widget.model.session.generation ||
          widget.model.blocked != wasBlocked) {
        return;
      }
    }
    final ok = await widget.model.toggleBlock();
    if (!mounted || !ok || owner != widget.model.session.generation) return;
    showAppSnackBar(context, wasBlocked ? '已解除拉黑该用户' : '已拉黑该用户');
  }

  @override
  Widget build(BuildContext context) {
    final model = widget.model;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isAccountPage = model.userId == null;

    return Scaffold(
      appBar: AppBar(
        toolbarHeight: isAccountPage ? 48 : kToolbarHeight,
        scrolledUnderElevation: 0,
        title: isAccountPage ? null : const Text('用户主页'),
        actions: [
          if (isAccountPage && widget.settings != null)
            ListenableBuilder(
              listenable: widget.settings!,
              builder: (context, _) {
                final isDark = scheme.brightness == Brightness.dark;
                return IconButton(
                  key: const ValueKey('profile-appearance-action'),
                  tooltip: '外观模式',
                  onPressed: () =>
                      showAppearanceQuickSheet(context, widget.settings!),
                  icon: Icon(
                    isDark
                        ? Icons.dark_mode_outlined
                        : Icons.light_mode_outlined,
                  ),
                );
              },
            ),
          if (isAccountPage)
            IconButton(
              tooltip: '设置',
              onPressed: widget.onSettings,
              icon: const Icon(Icons.settings_outlined),
            )
          else if (!widget.demo)
            ValueListenableBuilder<ProfileBlockState>(
              valueListenable: model.blockStateListenable,
              builder: (context, blockState, _) {
                if (blockState.isOwnProfile) return const SizedBox.shrink();
                return Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      tooltip: blockState.blocked ? '解除拉黑' : '拉黑用户',
                      onPressed: blockState.blockBusy ? null : _toggleBlock,
                      icon: Icon(
                        blockState.blocked
                            ? Icons.person_off_outlined
                            : Icons.block_outlined,
                      ),
                    ),
                    IconButton(
                      tooltip: '举报用户',
                      onPressed: _report,
                      icon: const Icon(Icons.flag_outlined),
                    ),
                  ],
                );
              },
            ),
        ],
      ),
      body: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 840),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final sidePad = constraints.maxWidth > 640 ? 20.0 : 10.0;
              return ValueListenableBuilder<ProfileShellState>(
                valueListenable: model.shellListenable,
                builder: (context, shell, _) {
                  if (!isAccountPage &&
                      shell.mode == ProfileShellMode.publicTabbed &&
                      shell.profileId != null) {
                    return _buildPublicTabbedProfile(
                      theme,
                      scheme,
                      model,
                      shell,
                      sidePad,
                    );
                  }
                  return RefreshIndicator(
                    onRefresh: model.load,
                    child: SingleChildScrollView(
                      physics: const AlwaysScrollableScrollPhysics(),
                      padding: EdgeInsets.fromLTRB(sidePad, 4, sidePad, 24),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (shell.mode == ProfileShellMode.guest)
                            _buildGuestWelcomeHero(theme, scheme)
                          else if (shell.mode == ProfileShellMode.loading)
                            const Padding(
                              padding: EdgeInsets.symmetric(vertical: 8),
                              child: ShimmerSweep(
                                child: Column(
                                  children: [
                                    SkeletonBlock(height: 240, radius: 20),
                                    SizedBox(height: 10),
                                    SkeletonBlock(height: 72, radius: 20),
                                    SizedBox(height: 10),
                                    SkeletonBlock(height: 108, radius: 20),
                                  ],
                                ),
                              ),
                            )
                          else if (shell.mode == ProfileShellMode.error)
                            StatePanel(
                              message: shell.error ?? '暂时无法加载资料',
                              action: model.load,
                            )
                          else
                            ValueListenableBuilder<ProfileHeaderState>(
                              valueListenable: model.headerStateListenable,
                              builder: (context, header, _) {
                                final profile = header.profile;
                                if (profile == null) {
                                  return const SizedBox.shrink();
                                }
                                final canEditOwn =
                                    isAccountPage &&
                                    header.isLoggedIn &&
                                    !widget.demo;
                                final headerWidget = _buildProfileHeader(
                                  model,
                                  header,
                                  profile,
                                  canEditOwn: canEditOwn,
                                  isAccountPage: isAccountPage,
                                );
                                if (!isAccountPage || !header.isLoggedIn) {
                                  return headerWidget;
                                }
                                return Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    headerWidget,
                                    const SizedBox(height: 8),
                                    _buildWalletBentoRow(scheme, profile),
                                  ],
                                );
                              },
                            ),
                          if (isAccountPage)
                            ValueListenableBuilder<ProfileGrowthState>(
                              valueListenable: model.growthStateListenable,
                              builder: (context, growthState, _) {
                                if (growthState.hasGrowthCard) {
                                  return Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.stretch,
                                    children: [
                                      const SizedBox(height: 8),
                                      _buildGrowthSignInCard(
                                        theme,
                                        scheme,
                                        growthState.growth!,
                                        signingIn: growthState.signingIn,
                                        segmentedBottom: true,
                                      ),
                                      const SizedBox(height: 3),
                                      _buildQuickGridCard(
                                        theme,
                                        scheme,
                                        segmentedTop: true,
                                      ),
                                    ],
                                  );
                                }
                                return Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    const SizedBox(height: 8),
                                    _buildQuickGridCard(theme, scheme),
                                  ],
                                );
                              },
                            )
                          else if (shell.mode ==
                              ProfileShellMode.restrictedPublic) ...[
                            const SizedBox(height: 12),
                            _buildRestrictedProfileNotice(theme, scheme),
                          ],
                          _buildActionErrorSlot(model, scheme),
                        ],
                      ),
                    ),
                  );
                },
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _buildActionErrorSlot(ProfileViewModel model, ColorScheme scheme) =>
      ValueListenableBuilder<String?>(
        valueListenable: model.actionErrorListenable,
        builder: (context, message, _) {
          if (message == null) return const SizedBox.shrink();
          return _buildActionErrorBanner(scheme, message);
        },
      );

  Widget _buildProfileHeader(
    ProfileViewModel model,
    ProfileHeaderState header,
    UserProfile profile, {
    required bool canEditOwn,
    required bool isAccountPage,
  }) => ProfileHeader(
    profile: profile,
    images: widget.images,
    followers: header.followers,
    onFollowers: () => widget.onRelation(profile.id, UserRelation.followers),
    onFollowing: () => widget.onRelation(profile.id, UserRelation.following),
    onPosts: isAccountPage
        ? () => widget.onPosts(profile.id, profile.name)
        : header.showPublicTabs
        ? () => _selectPublicTab(PublicProfileTab.works)
        : () {},
    onForumTopics: !isAccountPage && header.showPublicTabs
        ? () => _selectPublicTab(PublicProfileTab.posts)
        : null,
    onOpenStorefront:
        profile.storefront != null &&
            !header.isRestrictedProfile &&
            widget.onOpenShopfront != null
        ? () => widget.onOpenShopfront!(profile.storefront!)
        : null,
    onEditProfile: canEditOwn
        ? () => showEditProfileSheet(context, model: model)
        : null,
    trailingAction: !header.isOwnProfile
        ? _buildPublicAuthorActions(profile, header)
        : null,
    onPickAvatar: canEditOwn && model.imagePicker != null
        ? () => _pickImage(ProfileImageSlot.avatar)
        : null,
    onPickBanner: canEditOwn && model.imagePicker != null
        ? () => _pickImage(ProfileImageSlot.banner)
        : null,
    uploadingAvatar: header.uploadingAvatar,
    uploadingBanner: header.uploadingBanner,
  );

  Widget _buildPublicTabbedProfile(
    ThemeData theme,
    ColorScheme scheme,
    ProfileViewModel model,
    ProfileShellState shell,
    double sidePad,
  ) {
    final profileId = shell.profileId!;
    final generation = shell.sessionGeneration;
    final tabBar = TabBar(
      key: const ValueKey('profile-public-tab-bar'),
      controller: _tabController,
      tabs: const [
        Tab(key: ValueKey('profile-tab-works'), text: '作品'),
        Tab(key: ValueKey('profile-tab-posts'), text: '帖子'),
        Tab(key: ValueKey('profile-tab-collections'), text: '收藏'),
        Tab(key: ValueKey('profile-tab-comments'), text: '评论'),
      ],
    );
    return NestedScrollView(
      key: ValueKey('public-profile-scroll-$profileId-$generation'),
      headerSliverBuilder: (context, _) => [
        SliverPadding(
          padding: EdgeInsets.fromLTRB(sidePad, 4, sidePad, 8),
          sliver: SliverToBoxAdapter(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                ValueListenableBuilder<ProfileHeaderState>(
                  valueListenable: model.headerStateListenable,
                  builder: (context, header, _) {
                    final profile = header.profile;
                    if (profile == null) return const SizedBox.shrink();
                    return _buildProfileHeader(
                      model,
                      header,
                      profile,
                      canEditOwn: false,
                      isAccountPage: false,
                    );
                  },
                ),
                _buildActionErrorSlot(model, scheme),
              ],
            ),
          ),
        ),
        SliverPersistentHeader(
          pinned: true,
          delegate: PublicProfileTabBarDelegate(
            tabBar: tabBar,
            backgroundColor: theme.scaffoldBackgroundColor,
            dividerColor: scheme.outlineVariant.withValues(alpha: 0.35),
          ),
        ),
      ],
      body: TabBarView(
        controller: _tabController,
        children: [
          PublicProfileWorksTab(
            profileModel: model,
            images: widget.images,
            onRefresh: () => model.refreshTab(PublicProfileTab.works),
            onOpenResource: widget.onOpenResource,
            storageKey: 'profile-works-$profileId-$generation',
          ),
          PublicProfileForumPostsTab(
            model: model.forumTopics,
            images: widget.images,
            onRefresh: () => model.refreshTab(PublicProfileTab.posts),
            onOpenTopic: widget.onOpenTopic,
            storageKey: 'profile-posts-$profileId-$generation',
          ),
          PublicProfileCollectionsTab(
            profileModel: model,
            images: widget.images,
            onRefresh: () => model.refreshTab(PublicProfileTab.collections),
            onOpenResource: widget.onOpenResource,
            storageKey: 'profile-collections-$profileId-$generation',
          ),
          PublicProfileCommentsTab(
            model: model.userComments,
            images: widget.images,
            onRefresh: () => model.refreshTab(PublicProfileTab.comments),
            authorName: shell.authorName,
            authorAvatar: shell.authorAvatar,
            onOpenResource: widget.onOpenResource,
            storageKey: 'profile-comments-$profileId-$generation',
          ),
        ],
      ),
    );
  }

  Widget _buildRestrictedProfileNotice(ThemeData theme, ColorScheme scheme) =>
      Card(
        key: const ValueKey('profile-restricted-notice'),
        shape: AppTheme.cardShapeOf(scheme, radius: 16),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
          child: Row(
            children: [
              Icon(
                Icons.gpp_maybe_outlined,
                color: scheme.onSurfaceVariant,
                size: 22,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  '该账号当前状态受限，暂不公开展示内容',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ),
            ],
          ),
        ),
      );

  Widget _buildActionErrorBanner(ColorScheme scheme, String message) => Padding(
    padding: const EdgeInsets.only(top: 10),
    child: DecoratedBox(
      decoration: BoxDecoration(
        color: scheme.errorContainer.withValues(alpha: 0.6),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        child: Text(
          message,
          style: TextStyle(fontSize: 13, color: scheme.onErrorContainer),
        ),
      ),
    ),
  );

  Widget _buildPublicAuthorActions(
    UserProfile profile,
    ProfileHeaderState header,
  ) {
    final model = widget.model;
    return Wrap(
      spacing: 8,
      runSpacing: 6,
      alignment: WrapAlignment.end,
      children: [
        FilledButton.icon(
          style: FilledButton.styleFrom(
            visualDensity: VisualDensity.compact,
            padding: const EdgeInsets.symmetric(horizontal: 12),
          ),
          onPressed: widget.demo || header.busy ? null : _follow,
          icon: Icon(
            header.following ? Icons.check : Icons.person_add_outlined,
            size: 16,
          ),
          label: Text(header.following ? '已关注' : '关注'),
        ),
        OutlinedButton.icon(
          style: OutlinedButton.styleFrom(
            visualDensity: VisualDensity.compact,
            padding: const EdgeInsets.symmetric(horizontal: 12),
          ),
          onPressed: widget.demo
              ? null
              : () {
                  if (!model.isLoggedIn) {
                    widget.onLogin();
                  } else {
                    widget.onChat(profile.id, profile.name, profile.avatar);
                  }
                },
          icon: const Icon(Icons.chat_bubble_outline, size: 15),
          label: const Text('私信'),
        ),
      ],
    );
  }

  /// Restrained PiliPlus / Kazumi-style guest sign-in card:
  /// single borderless tonal person circle, crisp typography, zero fake banner,
  /// zero app-icon avatar, and zero concentric translucent rings.
  Widget _buildGuestWelcomeHero(ThemeData theme, ColorScheme scheme) {
    final largeText = MediaQuery.textScalerOf(context).scale(14) > 19.5;
    final loginButton = widget.demo
        ? null
        : FilledButton(
            key: const ValueKey('profile-guest-login'),
            style: FilledButton.styleFrom(
              visualDensity: VisualDensity.compact,
              minimumSize: const Size(0, 38),
              padding: const EdgeInsets.symmetric(horizontal: 16),
            ),
            onPressed: widget.onLogin,
            child: const Text('立即登录'),
          );

    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        boxShadow: AppTheme.cardShadowOf(scheme),
      ),
      child: Card(
        key: const ValueKey('profile-guest-hero'),
        shape: AppTheme.cardShapeOf(scheme, radius: 20),
        child: InkWell(
          onTap: widget.demo ? null : widget.onLogin,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    SizedBox.square(
                      dimension: 52,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: scheme.secondaryContainer,
                          shape: BoxShape.circle,
                        ),
                        child: Icon(
                          Icons.person_rounded,
                          size: 26,
                          color: scheme.onSecondaryContainer,
                        ),
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            widget.demo ? '马国记忆 · 离线演示' : '点击登录账号',
                            style: theme.textTheme.titleMedium?.copyWith(
                              fontSize: 17.5,
                              fontWeight: FontWeight.w700,
                              height: 1.25,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            widget.demo ? '离线演示模式' : '同步收藏、足迹与每日签到',
                            style: theme.textTheme.bodySmall?.copyWith(
                              fontSize: 12.5,
                              color: scheme.onSurfaceVariant,
                              height: 1.36,
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (loginButton != null && !largeText) ...[
                      const SizedBox(width: 12),
                      loginButton,
                    ],
                  ],
                ),
                if (loginButton != null && largeText) ...[
                  const SizedBox(height: 14),
                  loginButton,
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// Harmonious Material 3 segmented twin asset tiles (`积分` | `余额`).
  Widget _buildWalletBentoRow(ColorScheme scheme, UserProfile profile) {
    final pointsText = profile.points.trim().isEmpty ? '0' : profile.points;
    final balanceText = formatBalance(profile.balance);
    final largeText = MediaQuery.textScalerOf(context).scale(14) > 19.5;
    final openPoints = widget.onWallet == null
        ? null
        : () => widget.onWallet!(WalletRecordType.points);
    final openBalance = widget.onWallet == null
        ? null
        : () => widget.onWallet!(WalletRecordType.balance);

    final pointsTile = _WalletBentoTile(
      key: const ValueKey('profile-wallet-points'),
      label: '积分',
      value: pointsText,
      icon: Icons.stars_rounded,
      iconBg: scheme.primaryContainer.withValues(alpha: 0.78),
      iconFg: scheme.onPrimaryContainer,
      borderRadius: largeText
          ? const BorderRadius.vertical(
              top: Radius.circular(20),
              bottom: Radius.circular(6),
            )
          : const BorderRadius.horizontal(
              left: Radius.circular(20),
              right: Radius.circular(6),
            ),
      onTap: openPoints,
    );
    final balanceTile = _WalletBentoTile(
      key: const ValueKey('profile-wallet-balance'),
      label: '余额',
      value: '¥$balanceText',
      icon: Icons.account_balance_wallet_outlined,
      iconBg: scheme.secondaryContainer.withValues(alpha: 0.82),
      iconFg: scheme.onSecondaryContainer,
      borderRadius: largeText
          ? const BorderRadius.vertical(
              top: Radius.circular(6),
              bottom: Radius.circular(20),
            )
          : const BorderRadius.horizontal(
              left: Radius.circular(6),
              right: Radius.circular(20),
            ),
      onTap: openBalance,
    );

    return KeyedSubtree(
      key: const ValueKey('profile-wallet-card'),
      child: largeText
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [pointsTile, const SizedBox(height: 3), balanceTile],
            )
          : Row(
              children: [
                Expanded(child: pointsTile),
                const SizedBox(width: 4),
                Expanded(child: balanceTile),
              ],
            ),
    );
  }

  /// Compact single-strip check-in and experience progress bar, paired with
  /// [常用服务] as a Kazumi-style segmented Material 3 card group.
  Widget _buildGrowthSignInCard(
    ThemeData theme,
    ColorScheme scheme,
    UserGrowthSummary growth, {
    required bool signingIn,
    bool segmentedBottom = false,
  }) {
    final cal = growth.calendar;
    final ratio = growth.nextLevelExp > 0
        ? (growth.currentExp / growth.nextLevelExp).clamp(0.0, 1.0)
        : 1.0;
    final finishedDaily = growth.dailyTasks.where((t) => t.finished).length;
    final totalDaily = growth.dailyTasks.length;
    final radius = segmentedBottom
        ? const BorderRadius.vertical(
            top: Radius.circular(20),
            bottom: Radius.circular(6),
          )
        : BorderRadius.circular(20);

    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: radius,
        boxShadow: AppTheme.cardShadowOf(scheme),
      ),
      child: Card(
        shape: AppTheme.cardShapeOf(scheme, borderRadius: radius),
        child: InkWell(
          onTap: widget.onGrowth,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 13),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Icon(
                          Icons.event_available_rounded,
                          size: 16,
                          color: scheme.primary,
                        ),
                        Text(
                          cal.continueDays > 0
                              ? '连续签到 ${cal.continueDays} 天'
                              : '每日签到领积分',
                          style: theme.textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        if (totalDaily > 0)
                          Text(
                            '· 任务 $finishedDaily/$totalDaily',
                            style: TextStyle(
                              fontSize: 12,
                              color: scheme.onSurfaceVariant,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                      ],
                    ),
                    FilledButton.tonalIcon(
                      style: FilledButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                      ),
                      onPressed: cal.signedToday || signingIn ? null : _signIn,
                      icon: signingIn
                          ? const SizedBox.square(
                              dimension: 13,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : Icon(
                              cal.signedToday
                                  ? Icons.check_rounded
                                  : Icons.bolt_rounded,
                              size: 15,
                            ),
                      label: Text(cal.signedToday ? '今日已签' : '立即签到'),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                ClipRRect(
                  borderRadius: BorderRadius.circular(999),
                  child: LinearProgressIndicator(
                    value: ratio,
                    minHeight: 5,
                    backgroundColor: scheme.surfaceContainerHighest,
                  ),
                ),
                const SizedBox(height: 5),
                Text(
                  '经验 ${growth.currentExp} / ${growth.nextLevelExp}${growth.expToNextLevel > 0 ? ' · 距下一级还需 ${growth.expToNextLevel}' : ''}',
                  style: TextStyle(
                    fontSize: 11.5,
                    color: scheme.onSurfaceVariant,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// Pure 1x4 core services card ("常用服务") using a single unified tonal
  /// icon container palette rather than 4 clashing rainbow squares.
  Widget _buildQuickGridCard(
    ThemeData theme,
    ColorScheme scheme, {
    bool segmentedTop = false,
  }) {
    final isDark = scheme.brightness == Brightness.dark;
    final unifiedContainer = scheme.secondaryContainer.withValues(
      alpha: isDark ? 0.48 : 0.62,
    );
    final unifiedIconColor = scheme.onSecondaryContainer;
    final items = <_QuickGridItem>[
      _QuickGridItem(
        icon: Icons.bookmarks_outlined,
        label: '我的收藏',
        containerColor: unifiedContainer,
        iconColor: unifiedIconColor,
        onTap: widget.onCollections,
      ),
      if (widget.onHistory != null)
        _QuickGridItem(
          icon: Icons.history_rounded,
          label: '浏览历史',
          containerColor: unifiedContainer,
          iconColor: unifiedIconColor,
          onTap: widget.onHistory!,
        ),
      if (widget.onGrowth != null)
        _QuickGridItem(
          icon: Icons.calendar_month_outlined,
          label: '签到日历',
          containerColor: unifiedContainer,
          iconColor: unifiedIconColor,
          onTap: widget.onGrowth!,
        ),
      if (widget.onDocs != null)
        _QuickGridItem(
          icon: Icons.menu_book_outlined,
          label: '站点文档',
          containerColor: unifiedContainer,
          iconColor: unifiedIconColor,
          onTap: widget.onDocs!,
        ),
      if (widget.onPass != null)
        _QuickGridItem(
          icon: Icons.workspace_premium_outlined,
          label: '内容通行证',
          containerColor: unifiedContainer,
          iconColor: unifiedIconColor,
          onTap: widget.onPass!,
        ),
      if (widget.onDecorations != null)
        _QuickGridItem(
          icon: Icons.palette_outlined,
          label: '个性装扮',
          containerColor: unifiedContainer,
          iconColor: unifiedIconColor,
          onTap: widget.onDecorations!,
        ),
      if (widget.onOrders != null)
        _QuickGridItem(
          icon: Icons.receipt_long_outlined,
          label: '我的订单',
          containerColor: unifiedContainer,
          iconColor: unifiedIconColor,
          onTap: widget.onOrders!,
        ),
      if (widget.onAddresses != null)
        _QuickGridItem(
          icon: Icons.location_on_outlined,
          label: '收货地址',
          containerColor: unifiedContainer,
          iconColor: unifiedIconColor,
          onTap: widget.onAddresses!,
        ),
      if (widget.onPrivacy != null)
        _QuickGridItem(
          icon: Icons.shield_outlined,
          label: '隐私与拉黑',
          containerColor: unifiedContainer,
          iconColor: unifiedIconColor,
          onTap: widget.onPrivacy!,
        ),
      if (widget.onModeration != null)
        _QuickGridItem(
          icon: Icons.gavel_outlined,
          label: '举报与处罚',
          containerColor: unifiedContainer,
          iconColor: unifiedIconColor,
          onTap: widget.onModeration!,
        ),
    ];

    final largeText = MediaQuery.textScalerOf(context).scale(12.5) > 16.5;
    final cols = largeText ? 2 : 4;
    final rows = <List<_QuickGridItem>>[
      for (var i = 0; i < items.length; i += cols)
        items.sublist(i, i + cols > items.length ? items.length : i + cols),
    ];
    final radius = segmentedTop
        ? const BorderRadius.vertical(
            top: Radius.circular(6),
            bottom: Radius.circular(20),
          )
        : BorderRadius.circular(20);

    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: radius,
        boxShadow: AppTheme.cardShadowOf(scheme),
      ),
      child: Card(
        key: const ValueKey('profile-quick-grid'),
        shape: AppTheme.cardShapeOf(scheme, borderRadius: radius),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(left: 4, bottom: 8),
                child: Text(
                  '常用服务',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ),
              for (var r = 0; r < rows.length; r++) ...[
                if (r > 0) const SizedBox(height: 8),
                Row(
                  children: [
                    for (final item in rows[r])
                      Expanded(child: _buildQuickGridTile(theme, item)),
                    for (var pad = rows[r].length; pad < cols; pad++)
                      const Expanded(child: SizedBox.shrink()),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildQuickGridTile(ThemeData theme, _QuickGridItem item) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: item.onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DecoratedBox(
                decoration: BoxDecoration(
                  color: item.containerColor,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: SizedBox.square(
                  dimension: 42,
                  child: Icon(item.icon, size: 20, color: item.iconColor),
                ),
              ),
              const SizedBox(height: 7),
              Text(
                item.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: theme.textTheme.labelMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _WalletBentoTile extends StatelessWidget {
  const _WalletBentoTile({
    super.key,
    required this.label,
    required this.value,
    required this.icon,
    required this.iconBg,
    required this.iconFg,
    required this.borderRadius,
    this.onTap,
  });

  final String label;
  final String value;
  final IconData icon;
  final Color iconBg;
  final Color iconFg;
  final BorderRadius borderRadius;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: borderRadius,
        boxShadow: AppTheme.cardShadowOf(scheme),
      ),
      child: Card(
        shape: AppTheme.cardShapeOf(scheme, borderRadius: borderRadius),
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
            child: Row(
              children: [
                DecoratedBox(
                  decoration: BoxDecoration(
                    color: iconBg,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: SizedBox.square(
                    dimension: 36,
                    child: Icon(icon, size: 19, color: iconFg),
                  ),
                ),
                const SizedBox(width: 11),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        value,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 17.5,
                          fontWeight: FontWeight.w800,
                          height: 1.15,
                          color: scheme.onSurface,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11.5,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                if (onTap != null)
                  Icon(
                    Icons.chevron_right_rounded,
                    size: 17,
                    color: scheme.onSurfaceVariant.withValues(alpha: 0.6),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _QuickGridItem {
  const _QuickGridItem({
    required this.icon,
    required this.label,
    required this.containerColor,
    required this.iconColor,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final Color containerColor;
  final Color iconColor;
  final VoidCallback onTap;
}

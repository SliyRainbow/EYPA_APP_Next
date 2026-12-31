import 'package:flutter/material.dart';
import '../../core/media/media_image_cache.dart';
import '../../design_system/app_theme.dart';
import '../../design_system/components/media_image.dart';
import '../../design_system/components/user_avatar.dart';
import '../../domain/models/user_profile.dart';
import 'expressive_banner_canvas.dart';

/// Shared identity header for the signed-in account hub and public author pages,
/// following tier-1 community app spatial hierarchy (avatar straddling bottom-left
/// of cover, action button aligned top-right below cover, full-width headline/bio,
/// inline metadata, and an airy borderless typographic stats row).
class ProfileHeader extends StatelessWidget {
  const ProfileHeader({
    super.key,
    required this.profile,
    required this.images,
    required this.followers,
    required this.onFollowers,
    required this.onFollowing,
    required this.onPosts,
    this.onForumTopics,
    this.onOpenStorefront,
    this.onEditProfile,
    this.trailingAction,
    this.onPickAvatar,
    this.onPickBanner,
    this.uploadingAvatar = false,
    this.uploadingBanner = false,
  });

  final UserProfile profile;
  final MediaImageCache images;
  final int followers;
  final VoidCallback onFollowers, onFollowing, onPosts;
  final VoidCallback? onForumTopics,
      onOpenStorefront,
      onEditProfile,
      onPickAvatar,
      onPickBanner;
  final Widget? trailingAction;
  final bool uploadingAvatar, uploadingBanner;

  static const _avatarSize = 80.0;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final largeText = MediaQuery.textScalerOf(context).scale(14) > 18.5;
    final locationLabel = profile.location.isNotEmpty
        ? profile.location
        : profile.ipLocation.isNotEmpty
        ? 'IP ${profile.ipLocation}'
        : '';
    final metaParts = <String>[
      if (profile.id > 0) 'UID ${profile.id}',
      if (locationLabel.isNotEmpty) locationLabel,
      if (profile.race.isNotEmpty) profile.race,
      if (profile.birthdayMonthDay.isNotEmpty) '生日 ${profile.birthdayMonthDay}',
      if (onForumTopics == null && profile.forumTopics > 0)
        '${profile.forumTopics} 帖子',
      if (profile.createdAt.isNotEmpty) '${profile.createdAt} 加入',
    ];

    final actionSlot =
        trailingAction ??
        (onEditProfile != null
            ? _EditProfileCapsule(onTap: onEditProfile!)
            : null);

    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        boxShadow: AppTheme.cardShadowOf(scheme),
      ),
      child: Card(
        shape: AppTheme.cardShapeOf(scheme, radius: 20),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final coverHeight = (constraints.maxWidth * .4).clamp(100.0, 180.0);
            return Stack(
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SizedBox(
                      key: const ValueKey('profile-cover'),
                      height: coverHeight,
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          if (profile.cover.isEmpty)
                            const ExpressiveBannerCanvas()
                          else
                            MediaImage(
                              source: profile.cover,
                              cache: images,
                              decodeWidth:
                                  (constraints.maxWidth *
                                          MediaQuery.devicePixelRatioOf(
                                            context,
                                          ))
                                      .ceil()
                                      .clamp(320, 1600),
                            ),
                          if (onPickBanner != null)
                            Positioned(
                              top: 10,
                              right: 12,
                              child: _BannerIconButton(
                                key: const ValueKey('profile-pick-banner'),
                                uploading: uploadingBanner,
                                onTap: uploadingBanner ? null : onPickBanner,
                              ),
                            ),
                        ],
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          // Action strip beside the lower half of the overlapping 80px avatar.
                          ConstrainedBox(
                            constraints: const BoxConstraints(minHeight: 34),
                            child: Padding(
                              padding: const EdgeInsets.only(
                                left: _avatarSize + 12,
                              ),
                              child: Align(
                                alignment: Alignment.centerRight,
                                child: actionSlot ?? const SizedBox.shrink(),
                              ),
                            ),
                          ),
                          const SizedBox(height: 8),
                          // Full-width identity headline (never squeezed beside avatar).
                          Wrap(
                            spacing: 8,
                            runSpacing: 6,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Text(
                                profile.name,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.titleLarge?.copyWith(
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: -0.2,
                                  height: 1.2,
                                ),
                              ),
                              if (profile.level > 0)
                                _pill(
                                  bg: scheme.primaryContainer,
                                  fg: scheme.onPrimaryContainer,
                                  label: 'Lv.${profile.level}',
                                ),
                              if (profile.titleBadge.isNotEmpty)
                                _pill(
                                  bg: scheme.secondaryContainer,
                                  fg: scheme.onSecondaryContainer,
                                  label: profile.titleBadge,
                                ),
                            ],
                          ),
                          if (profile.description.isNotEmpty) ...[
                            const SizedBox(height: 6),
                            Text(
                              profile.description,
                              maxLines: 3,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.bodyMedium?.copyWith(
                                color: scheme.onSurfaceVariant,
                                height: 1.42,
                              ),
                            ),
                          ] else if (profile.isCurrentUser) ...[
                            const SizedBox(height: 6),
                            Text(
                              '点击右上角「编辑资料」添加一句个性签名吧',
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: scheme.onSurfaceVariant.withValues(
                                  alpha: 0.68,
                                ),
                              ),
                            ),
                          ],
                          if (metaParts.isNotEmpty ||
                              onForumTopics != null) ...[
                            const SizedBox(height: 8),
                            Wrap(
                              spacing: 8,
                              runSpacing: 4,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                if (metaParts.isNotEmpty)
                                  Text(
                                    metaParts.join('  ·  '),
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 12,
                                      height: 1.35,
                                      color: scheme.onSurfaceVariant.withValues(
                                        alpha: 0.78,
                                      ),
                                      fontFeatures: const [
                                        FontFeature.tabularFigures(),
                                      ],
                                    ),
                                  ),
                                if (onForumTopics != null)
                                  Material(
                                    color: scheme.secondaryContainer.withValues(
                                      alpha: 0.55,
                                    ),
                                    borderRadius: BorderRadius.circular(999),
                                    clipBehavior: Clip.antiAlias,
                                    child: InkWell(
                                      key: const ValueKey(
                                        'profile-header-forum-topics',
                                      ),
                                      onTap: onForumTopics,
                                      child: Padding(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 9,
                                          vertical: 3,
                                        ),
                                        child: Text(
                                          '${profile.forumTopics} 帖子',
                                          style: TextStyle(
                                            fontSize: 11.5,
                                            fontWeight: FontWeight.w600,
                                            color: scheme.onSecondaryContainer,
                                            fontFeatures: const [
                                              FontFeature.tabularFigures(),
                                            ],
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ],
                          if (profile.storefront != null &&
                              onOpenStorefront != null) ...[
                            const SizedBox(height: 10),
                            _StorefrontCtaChip(
                              storefront: profile.storefront!,
                              onTap: onOpenStorefront!,
                            ),
                          ],
                          const SizedBox(height: 14),
                          Divider(
                            height: 1,
                            thickness: 0.8,
                            color: scheme.outlineVariant.withValues(
                              alpha: 0.28,
                            ),
                          ),
                          const SizedBox(height: 10),
                          _buildTypographicStatsRow(scheme, largeText),
                        ],
                      ),
                    ),
                  ],
                ),
                Positioned(
                  left: 16,
                  top: coverHeight - _avatarSize / 2,
                  child: SizedBox.square(
                    key: const ValueKey('profile-avatar'),
                    dimension: _avatarSize,
                    child: _buildAvatarMedallion(scheme),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _buildAvatarMedallion(ColorScheme scheme) {
    final cutoutColor = AppTheme.cardColorOf(scheme);
    final core = Stack(
      fit: StackFit.expand,
      children: [
        DecoratedBox(
          decoration: BoxDecoration(color: cutoutColor, shape: BoxShape.circle),
          child: Padding(
            padding: const EdgeInsets.all(4),
            child: UserAvatar(
              source: profile.avatar,
              images: images,
              size: _avatarSize - 8,
            ),
          ),
        ),
        if (profile.avatarFrameUrl.isNotEmpty)
          IgnorePointer(
            child: MediaImage(
              source: profile.avatarFrameUrl,
              cache: images,
              fit: BoxFit.contain,
              decodeWidth: 200,
            ),
          ),
        if (onPickAvatar != null)
          Positioned(
            right: 0,
            bottom: 0,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: scheme.primary,
                shape: BoxShape.circle,
                border: Border.all(color: cutoutColor, width: 2),
              ),
              child: SizedBox.square(
                dimension: 24,
                child: Center(
                  child: uploadingAvatar
                      ? SizedBox.square(
                          dimension: 12,
                          child: CircularProgressIndicator(
                            strokeWidth: 1.8,
                            color: scheme.onPrimary,
                          ),
                        )
                      : Icon(
                          Icons.camera_alt_rounded,
                          size: 13,
                          color: scheme.onPrimary,
                        ),
                ),
              ),
            ),
          ),
      ],
    );

    if (onPickAvatar == null) return core;
    return Semantics(
      button: true,
      label: '更换头像',
      child: GestureDetector(
        key: const ValueKey('profile-pick-avatar'),
        behavior: HitTestBehavior.opaque,
        onTap: uploadingAvatar ? null : onPickAvatar,
        child: core,
      ),
    );
  }

  /// Borderless typographic stats bar inspired by Xiaohongshu / TapTap / Coolapk.
  Widget _buildTypographicStatsRow(ColorScheme scheme, bool largeText) {
    final cells = [
      _StatCellData(count: followers, label: '粉丝', onTap: onFollowers),
      _StatCellData(count: profile.following, label: '关注', onTap: onFollowing),
      _StatCellData(count: profile.posts, label: '作品', onTap: onPosts),
      _StatCellData(count: profile.likes, label: '获赞'),
    ];

    if (largeText) {
      return Column(
        children: [
          Row(
            children: [
              Expanded(child: _buildStatItem(scheme, cells[0])),
              Expanded(child: _buildStatItem(scheme, cells[1])),
            ],
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              Expanded(child: _buildStatItem(scheme, cells[2])),
              Expanded(child: _buildStatItem(scheme, cells[3])),
            ],
          ),
        ],
      );
    }

    return Row(
      children: [
        for (final cell in cells) Expanded(child: _buildStatItem(scheme, cell)),
      ],
    );
  }

  Widget _buildStatItem(ColorScheme scheme, _StatCellData cell) {
    final content = Text.rich(
      TextSpan(
        children: [
          TextSpan(
            text: '${cell.count}',
            style: TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.w800,
              color: scheme.onSurface,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          TextSpan(
            text: ' ${cell.label}',
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w500,
              color: scheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    );

    if (cell.onTap == null) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 2),
        child: content,
      );
    }
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: cell.onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 2),
          child: content,
        ),
      ),
    );
  }

  Widget _pill({required Color bg, required Color fg, required String label}) =>
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2.5),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(999),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w700,
            color: fg,
          ),
        ),
      );
}

class _StatCellData {
  const _StatCellData({required this.count, required this.label, this.onTap});

  final int count;
  final String label;
  final VoidCallback? onTap;
}

class _BannerIconButton extends StatelessWidget {
  const _BannerIconButton({
    super.key,
    required this.uploading,
    required this.onTap,
  });

  final bool uploading;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: '更换头图',
      child: Material(
        color: Colors.black.withValues(alpha: 0.36),
        shape: const CircleBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: SizedBox.square(
            dimension: 32,
            child: Center(
              child: uploading
                  ? const SizedBox.square(
                      dimension: 14,
                      child: CircularProgressIndicator(
                        strokeWidth: 1.8,
                        color: Colors.white,
                      ),
                    )
                  : const Icon(
                      Icons.photo_camera_back_outlined,
                      size: 16,
                      color: Colors.white,
                    ),
            ),
          ),
        ),
      ),
    );
  }
}

class _EditProfileCapsule extends StatelessWidget {
  const _EditProfileCapsule({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: scheme.surfaceContainerHighest.withValues(alpha: 0.55),
      shape: StadiumBorder(
        side: BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.55)),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        key: const ValueKey('profile-quick-edit'),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6.5),
          child: Text(
            '编辑资料',
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
              color: scheme.onSurface,
            ),
          ),
        ),
      ),
    );
  }
}

class _StorefrontCtaChip extends StatelessWidget {
  const _StorefrontCtaChip({required this.storefront, required this.onTap});

  final UserProfileStorefront storefront;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final shopLabel = storefront.shopName.trim().isEmpty
        ? '创作者小店'
        : storefront.shopName.trim();
    return Material(
      color: scheme.primaryContainer.withValues(alpha: 0.72),
      shape: StadiumBorder(
        side: BorderSide(color: scheme.primary.withValues(alpha: 0.18)),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        key: const ValueKey('profile-storefront-cta'),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6.5),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.storefront_outlined,
                size: 16,
                color: scheme.onPrimaryContainer,
              ),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  shopLabel,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: scheme.onPrimaryContainer,
                  ),
                ),
              ),
              if (storefront.activeProductCount > 0) ...[
                const SizedBox(width: 6),
                Text(
                  '${storefront.activeProductCount} 件商品',
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w500,
                    color: scheme.onPrimaryContainer.withValues(alpha: 0.8),
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
              const SizedBox(width: 2),
              Icon(
                Icons.chevron_right_rounded,
                size: 16,
                color: scheme.onPrimaryContainer.withValues(alpha: 0.8),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

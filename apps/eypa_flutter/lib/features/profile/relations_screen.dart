import 'package:flutter/material.dart';
import '../../core/media/media_image_cache.dart';
import '../../design_system/components/paged_list.dart';
import '../../design_system/components/shimmer_skeleton.dart';
import '../../design_system/components/user_avatar.dart';
import '../../domain/models/user_profile.dart';
import '../../domain/repositories/profile_repository.dart';
import 'relations_view_model.dart';

class RelationsScreen extends StatefulWidget {
  const RelationsScreen({
    super.key,
    required this.model,
    required this.images,
    required this.onProfile,
  });
  final RelationsViewModel model;
  final MediaImageCache images;
  final ValueChanged<int> onProfile;
  @override
  State<RelationsScreen> createState() => _RelationsScreenState();
}

class _RelationsScreenState extends State<RelationsScreen> {
  @override
  void dispose() {
    widget.model.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(
        widget.model.relation == UserRelation.followers ? '粉丝' : '关注',
      ),
    ),
    body: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 840),
        child: PagedList<UserProfile>(
          model: widget.model.users,
          emptyMessage: '暂无用户',
          skeletonCount: 6,
          skeletonBuilder: (_) =>
              const AvatarRowSkeleton(avatarSize: 40, lines: 2),
          itemBuilder: (context, user) => Card(
            child: ListTile(
              leading: UserAvatar(source: user.avatar, images: widget.images),
              title: Text(user.name),
              subtitle: Text(
                user.description,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => widget.onProfile(user.id),
            ),
          ),
        ),
      ),
    ),
  );
}

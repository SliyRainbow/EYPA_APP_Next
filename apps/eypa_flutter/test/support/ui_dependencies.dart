import 'package:flutter/foundation.dart';
import 'package:eypa/app/app_dependencies.dart';
import 'package:eypa/app/app_settings.dart';
import 'package:eypa/core/auth/session.dart';
import 'package:eypa/core/media/media_access_coordinator.dart';
import 'package:eypa/core/media/media_image_cache.dart';
import 'package:eypa/data/demo/demo_repositories.dart';
import 'package:eypa/data/demo/memory_token_store.dart';
import 'package:eypa/data/demo/demo_media_gateway.dart';
import 'package:eypa/domain/models/message_summary.dart';
import 'package:eypa/domain/models/page_slice.dart';
import 'package:eypa/domain/repositories/comment_repository.dart';
import 'package:eypa/domain/repositories/commerce_repository.dart';
import 'package:eypa/domain/repositories/community_repository.dart';
import 'package:eypa/domain/repositories/message_repository.dart';
import 'package:eypa/domain/repositories/profile_repository.dart';
import 'package:eypa/domain/repositories/resource_repository.dart';
import 'package:eypa/domain/repositories/user_center_repository.dart';
import 'package:eypa/platform/playback/media_transport_factory.dart';
import 'package:eypa/platform/playback/playback_adapter.dart';
import 'package:eypa/platform/playback/video_player_adapter.dart';
import 'package:eypa/platform/sharing/share_service.dart';
import 'account_fixture.dart';
import 'package:eypa/domain/repositories/literature_repository.dart';
export 'account_fixture.dart';

class PreviewMessages extends DemoMessageRepository {
  @override
  Future<PageSlice<MessageSummary>> page(
    int page, {
    required bool private,
    MessageFolder folder = MessageFolder.unread,
  }) async => PageSlice(
    page > 1
        ? []
        : [
            private
                ? const MessageSummary(
                    '2',
                    '测试联系人',
                    '最近一条消息',
                    '今天',
                    targetId: 2,
                  )
                : const MessageSummary('3', '测试通知', '通知正文', '今天'),
          ],
    false,
  );
  @override
  Future<PageSlice<ChatMessage>> conversation(int userId, int page) async =>
      PageSlice(
        page > 1
            ? []
            : [
                const ChatMessage(
                  1,
                  '只有当前账号可见的内容',
                  '今天',
                  isMe: false,
                  isRead: true,
                ),
              ],
        false,
      );
}

AppDependencies testDependencies({
  VoidCallback? onPlayerCreated,
  ResourceRepository? resources,
  CommunityRepository? community,
  CommerceRepository? commerce,
  ProfileRepository? profiles,
  UserCenterRepository? userCenter,
  VideoEpisodeRoomGateway? videoRooms,
  CommentRepository? comments,
  PlaybackAdapter Function()? playerFactory,
  MessageRepository? messages,
  ShareService? sharing,
  Session? sessionOverride,
  LiteratureRepository? literature,
  AppSettings? settings,
}) {
  final api = DemoApiClient(),
      session =
          sessionOverride ?? Session(AccountFixture(), MemoryTokenStore());
  final media = MediaAccessCoordinator(DemoMediaGateway(), session);
  final transport = createMediaTransport(media, session);
  return AppDependencies(
    api: api,
    session: session,
    media: media,
    images: MediaImageCache(media, session),
    transport: transport,
    resources: resources ?? DemoResourceRepository(),
    literature: literature,
    settings: settings,
    sharing: sharing,
    community: community ?? DemoCommunityRepository(),
    commerce: commerce ?? DemoCommerceRepository(),
    userCenter: userCenter ?? DemoUserCenterRepository(),
    videoRooms: videoRooms,
    messages: messages ?? PreviewMessages(),
    comments: comments ?? DemoCommentRepository(),
    profiles: profiles ?? DemoProfileRepository(),
    playerFactory: () {
      onPlayerCreated?.call();
      return playerFactory?.call() ?? VideoPlayerAdapter(transport, session);
    },
  );
}

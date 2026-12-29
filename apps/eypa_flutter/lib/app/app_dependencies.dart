import 'dart:async';
import 'package:flutter/painting.dart';
import '../core/auth/session.dart';
import '../core/downloads/download_service.dart';
import '../core/media/media_access_coordinator.dart';
import '../core/media/media_image_cache.dart';
import '../core/network/api_client.dart';
import '../data/demo/demo_image_picker_service.dart';
import '../data/demo/demo_repositories.dart';
import '../data/demo/memory_token_store.dart';
import '../data/demo/demo_media_gateway.dart';
import '../data/next/next_account_repository.dart';
import '../data/next/next_client.dart';
import '../data/next/next_comment_repository.dart';
import '../data/next/next_commerce_repository.dart';
import '../data/next/next_community_repository.dart';
import '../data/next/next_media_gateway.dart';
import '../data/next/next_message_repository.dart';
import '../data/next/next_profile_repository.dart';
import '../data/next/next_resource_repository.dart';
import '../data/next/next_literature_repository.dart';
import '../data/next/next_user_center_repository.dart';
import '../data/next/next_video_room_gateway.dart';
import '../domain/repositories/commerce_repository.dart';
import '../domain/repositories/literature_repository.dart';
import '../domain/repositories/comment_repository.dart';
import '../domain/repositories/community_repository.dart';
import '../domain/repositories/message_repository.dart';
import '../domain/repositories/profile_repository.dart';
import '../domain/repositories/resource_repository.dart';
import '../domain/repositories/user_center_repository.dart';
import '../platform/credentials/platform_token_store.dart';
import '../platform/credentials/scoped_token_store.dart';
import '../platform/files/platform_file_store.dart';
import '../platform/images/image_picker_service.dart';
import '../platform/images/platform_image_picker_service.dart';
import '../platform/oauth/oauth_launcher.dart';
import '../platform/oauth/platform_oauth_launcher.dart';
import '../platform/playback/media_session_service.dart';
import '../platform/playback/media_transport_factory.dart';
import '../platform/playback/platform_media_session_service.dart';
import '../platform/playback/playback_adapter.dart';
import '../platform/playback/playback_source.dart';
import '../platform/playback/video_player_adapter.dart';
import '../platform/preferences/platform_preferences_store.dart';
import '../platform/preferences/preferences_store.dart';
import '../platform/sharing/share_service.dart';
import '../platform/sharing/platform_share_service.dart';
import 'app_settings.dart';
import '../features/playback/background_music.dart';

/// Application composition and ownership. Replacing a backend means injecting
/// another set of repository implementations, not changing pages or models.
class AppDependencies {
  AppDependencies({
    required this.api,
    required this.session,
    required this.media,
    required this.images,
    required this.transport,
    required this.resources,
    required this.community,
    required this.messages,
    required this.comments,
    required this.profiles,
    UserCenterRepository? userCenter,
    CommerceRepository? commerce,
    CommentRepository? forumComments,
    this.videoRooms,
    this.downloads,
    this.literature,
    this.oauth,
    this.demo = false,
    this.playerFactory,
    AppSettings? settings,
    ShareService? sharing,
    ImagePickerService? imagePicker,
    MediaSessionService? mediaSession,
  }) : forumComments = forumComments ?? comments,
       userCenter = userCenter ?? DemoUserCenterRepository(),
       commerce = commerce ?? DemoCommerceRepository(),
       settings = settings ?? AppSettings(),
       sharing = sharing ?? const PlatformShareService(),
       mediaSession =
           mediaSession ??
           (demo
               ? const NoopMediaSessionService()
               : PlatformMediaSessionService()),
       imagePicker =
           imagePicker ??
           (demo
               ? const DemoImagePickerService()
               : const PlatformImagePickerService()) {
    _generation = session.generation;
    session.addListener(_identityChanged);
  }
  factory AppDependencies.create({
    bool demo = false,
    Uri? apiOrigin,
    OAuthLauncher? oauthLauncher,
    PreferencesStore? preferencesStore,
  }) {
    final api = demo ? DemoApiClient() : ApiClient(baseUri: apiOrigin);
    final oauth = demo ? null : (oauthLauncher ?? PlatformOAuthLauncher());
    final prefs =
        preferencesStore ??
        (demo ? MemoryPreferencesStore() : const PlatformPreferencesStore());
    final accountRepo = demo
        ? DemoAccountRepository()
        : NextAccountRepository(api, oauth: oauth);
    final session = Session(
      accountRepo,
      demo
          ? MemoryTokenStore()
          : ScopedTokenStore(
              PlatformTokenStore(),
              'next:${api.baseUri.origin}',
            ),
    );
    final client = NextClient(api, session);
    if (accountRepo is NextAccountRepository) {
      accountRepo.attachClient(client);
    }
    final nextMedia = demo ? null : NextMediaGateway(client);
    final media = MediaAccessCoordinator(
      nextMedia ?? DemoMediaGateway(),
      session,
    );
    return AppDependencies(
      api: api,
      session: session,
      media: media,
      images: MediaImageCache(media, session),
      transport: createMediaTransport(media, session),
      resources: demo
          ? DemoResourceRepository(seedDemoCollections: true)
          : NextResourceRepository(client, media: media),
      community: demo
          ? DemoCommunityRepository()
          : NextCommunityRepository(client),
      messages: demo ? DemoMessageRepository() : NextMessageRepository(client),
      comments: demo ? DemoCommentRepository() : NextCommentRepository(client),
      forumComments: demo
          ? DemoCommentRepository()
          : NextCommentRepository(client, forum: true),
      profiles: demo ? DemoProfileRepository() : NextProfileRepository(client),
      userCenter: demo
          ? DemoUserCenterRepository()
          : NextUserCenterRepository(client),
      commerce: demo
          ? DemoCommerceRepository()
          : NextCommerceRepository(client),
      videoRooms: demo ? null : NextVideoRoomGateway(client),
      literature: demo ? null : NextLiteratureRepository(client),
      downloads: demo
          ? null
          : DownloadService(
              gateway: nextMedia!,
              files: PlatformFileStore(),
              session: session,
            ),
      settings: AppSettings(store: prefs),
      oauth: oauth,
      demo: demo,
    );
  }
  final AppSettings settings;
  final ShareService sharing;
  final MediaSessionService mediaSession;
  final ImagePickerService imagePicker;
  final ApiClient api;
  final Session session;
  final MediaAccessCoordinator media;
  final MediaImageCache images;
  final MediaTransport transport;
  final ResourceRepository resources;
  final LiteratureRepository? literature;
  final CommunityRepository community;
  final MessageRepository messages;
  final CommentRepository comments;
  final CommentRepository forumComments;
  final ProfileRepository profiles;
  final UserCenterRepository userCenter;
  final CommerceRepository commerce;
  final VideoEpisodeRoomGateway? videoRooms;
  final DownloadService? downloads;
  final OAuthLauncher? oauth;
  final bool demo;
  final PlaybackAdapter Function()? playerFactory;
  late int _generation;
  late final backgroundMusic = BackgroundMusic(mediaSession);
  PlaybackAdapter createPlayer({bool music = false}) =>
      playerFactory?.call() ??
      VideoPlayerAdapter(
        transport,
        session,
        backgroundAudio: music,
        onOpen: backgroundMusic.opening,
        deferBackgroundLoads: media.deferImageLoads,
        shouldAutoPlay: () => settings.autoPlayVideo,
      );

  void clearCaches() {
    images.clear();
    resources.clear();
    userCenter.clear();
    commerce.clear();
    literature?.clear();
    PaintingBinding.instance.imageCache.clear();
    PaintingBinding.instance.imageCache.clearLiveImages();
  }

  void _identityChanged() {
    if (_generation == session.generation) return;
    _generation = session.generation;
    backgroundMusic.stop();
    resources.clear();
    userCenter.clear();
    commerce.clear();
    literature?.clear();
    PaintingBinding.instance.imageCache.clear();
    PaintingBinding.instance.imageCache.clearLiveImages();
  }

  void dispose() {
    session.removeListener(_identityChanged);
    backgroundMusic.dispose();
    userCenter.clear();
    commerce.clear();
    literature?.clear();
    final messageRepository = messages;
    if (messageRepository is RealtimeMessageRepository) {
      messageRepository.dispose();
    }
    downloads?.cancel();
    images.dispose();
    unawaited(transport.close());
    media.dispose();
    session.dispose();
    oauth?.dispose();
    api.close();
    settings.dispose();
  }
}

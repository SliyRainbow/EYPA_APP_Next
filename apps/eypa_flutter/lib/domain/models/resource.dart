import 'download_request.dart';
import 'literature.dart';

enum ResourceKind {
  video('视频'),
  music('音乐'),
  gallery('图集'),
  game('游戏'),
  article('文学');

  const ResourceKind(this.label);
  final String label;
}

enum AuthorWorkSort {
  latest('最新发布'),
  views('最多浏览'),
  likes('最多点赞');

  const AuthorWorkSort(this.label);
  final String label;
}

class MusicLyrics {
  const MusicLyrics({
    required this.id,
    this.languageTag = '',
    this.format = 'PLAIN',
    this.contentText,
    this.source = '',
    this.offsetMs = 0,
    this.isDefault = false,
  });

  final int id;
  final String languageTag;
  final String format;
  final String? contentText;
  final String source;
  final int offsetMs;
  final bool isDefault;

  bool get isLrc => format.toUpperCase() == 'LRC';
}

class MusicInfo {
  const MusicInfo({
    this.albumTitle = '',
    this.albumArtist = '',
    this.releaseDate = '',
    this.durationMs,
  });

  final String albumTitle;
  final String albumArtist;
  final String releaseDate;
  final int? durationMs;
}

enum GamePlatform {
  windows('Windows'),
  macos('macOS'),
  linux('Linux'),
  android('Android'),
  ios('iOS'),
  web('Web'),
  other('其他');

  const GamePlatform(this.label);
  final String label;

  static GamePlatform parse(String raw) => switch (raw.trim().toUpperCase()) {
    'WINDOWS' || 'WIN' || 'PC' => GamePlatform.windows,
    'MACOS' || 'MAC' || 'OSX' => GamePlatform.macos,
    'LINUX' => GamePlatform.linux,
    'ANDROID' || 'APK' => GamePlatform.android,
    'IOS' || 'IPHONE' || 'IPAD' => GamePlatform.ios,
    'WEB' || 'HTML5' || 'BROWSER' => GamePlatform.web,
    _ => GamePlatform.other,
  };
}

class GameExternalLink {
  const GameExternalLink({
    required this.id,
    required this.label,
    required this.platform,
    this.host = '',
    this.policy = 'ALLOW',
  });

  final int id;
  final String label;
  final GamePlatform platform;
  final String host;
  final String policy;
}

class RevealedGameLink {
  const RevealedGameLink({required this.url, this.extractionCode});

  final String url;
  final String? extractionCode;
}

class GameRelease {
  GameRelease({
    required this.id,
    required this.versionName,
    this.releaseDate = '',
    this.notes = '',
    Iterable<DownloadRequest> packages = const [],
    Iterable<GameExternalLink> links = const [],
  }) : packages = List.unmodifiable(packages),
       links = List.unmodifiable(links);

  final int id;
  final String versionName;
  final String releaseDate;
  final String notes;
  final List<DownloadRequest> packages;
  final List<GameExternalLink> links;
}

enum GameShowcaseMediaKind { image, video }

class GameShowcaseMedia {
  const GameShowcaseMedia({
    required this.kind,
    required this.source,
    this.label = '',
    this.mimeType = '',
    this.durationMs,
  });

  final GameShowcaseMediaKind kind;
  final String source;
  final String label;
  final String mimeType;
  final int? durationMs;

  bool get isVideo => kind == GameShowcaseMediaKind.video;
  bool get isImage => kind == GameShowcaseMediaKind.image;
}

class GameInfo {
  GameInfo({
    this.developer = '',
    this.engine = '',
    this.releaseDate = '',
    Iterable<GamePlatform> platforms = const [],
    Iterable<String> screenshots = const [],
    Iterable<GameShowcaseMedia> media = const [],
    Iterable<GameRelease> releases = const [],
  }) : platforms = List.unmodifiable(platforms),
       screenshots = List.unmodifiable(screenshots),
       media = List.unmodifiable(media),
       releases = List.unmodifiable(releases);

  final String developer;
  final String engine;
  final String releaseDate;
  final List<GamePlatform> platforms;
  final List<String> screenshots;
  final List<GameShowcaseMedia> media;
  final List<GameRelease> releases;

  List<GameShowcaseMedia> get trailers =>
      List.unmodifiable(media.where((item) => item.isVideo));
}

class VideoDanmakuItem {
  const VideoDanmakuItem({
    this.messageId,
    required this.text,
    required this.timeSeconds,
    this.colorHex = '#FFFFFF',
    this.mode = 0,
  });

  final String? messageId;
  final String text;
  final double timeSeconds;
  final String colorHex;

  /// 0 = scrolling, 1 = top, 2 = bottom.
  final int mode;
}

class VideoSubtitleTrack {
  const VideoSubtitleTrack({
    required this.id,
    this.languageTag = '',
    this.label = '',
    this.format = 'VTT',
    this.source = '',
    this.position = 0,
    this.isDefault = false,
  });

  final int id;
  final String languageTag;
  final String label;
  final String format;
  final String source;
  final int position;
  final bool isDefault;
}

class Episode {
  Episode(
    this.title,
    this.url, {
    this.id = 0,
    this.durationMs,
    this.artist = '',
    this.trackNumber = 0,
    Iterable<MusicLyrics> lyrics = const [],
    Iterable<VideoSubtitleTrack> subtitles = const [],
  }) : lyrics = List.unmodifiable(lyrics),
       subtitles = List.unmodifiable(subtitles);

  final int id;
  final String title;
  final String url;
  final int? durationMs;
  final String artist;
  final int trackNumber;
  final List<MusicLyrics> lyrics;
  final List<VideoSubtitleTrack> subtitles;
}

class LikeState {
  const LikeState(this.isLiked, this.count);
  final bool isLiked;
  final int count;
}

class Resource {
  Resource({
    required this.id,
    required this.title,
    required this.cover,
    required this.author,
    required this.authorId,
    required this.avatar,
    required this.kind,
    Iterable<Episode> episodes = const [],
    Iterable<String> gallery = const [],
    Iterable<DownloadRequest> attachments = const [],
    Iterable<int> categoryIds = const [],
    Iterable<int> tagIds = const [],
    Iterable<String> tags = const [],
    this.body = '',
    this.excerpt = '',
    this.date = '',
    this.views = 0,
    this.favorites = 0,
    this.isFavorited = false,
    this.isLiked = false,
    this.likes = 0,
    this.comments = 0,
    this.publicUrl,
    this.literature,
    this.music,
    this.game,
    this.durationMs,
    this.wordCount,
    this.readingMinutes,
    this.imageCount = 0,
    this.galleryAspectRatio,
    this.coverAspectRatio,
    this.recommendReason,
  }) : episodes = List.unmodifiable(episodes),
       gallery = List.unmodifiable(gallery),
       categoryIds = List.unmodifiable(categoryIds),
       tagIds = List.unmodifiable(tagIds),
       tags = List.unmodifiable(tags),
       attachments = List.unmodifiable(attachments);

  final int id, authorId, views, likes, comments, favorites, imageCount;
  final String title, cover, author, avatar, body, excerpt, date;
  final ResourceKind kind;
  final Literature? literature;
  final MusicInfo? music;
  final GameInfo? game;
  final int? durationMs;
  final int? wordCount;
  final int? readingMinutes;
  final String? galleryAspectRatio;
  final double? coverAspectRatio;
  final String? recommendReason;

  /// Public website page for sharing; never a media or authorization URL.
  final Uri? publicUrl;
  final List<Episode> episodes;
  final List<String> gallery;
  final List<DownloadRequest> attachments;
  final List<int> categoryIds, tagIds;
  final List<String> tags;
  final bool isFavorited, isLiked;

  Resource copyWith({
    bool? isFavorited,
    int? favorites,
    LikeState? like,
    String? recommendReason,
  }) => Resource(
    id: id,
    title: title,
    cover: cover,
    author: author,
    authorId: authorId,
    avatar: avatar,
    kind: kind,
    publicUrl: publicUrl,
    literature: literature,
    music: music,
    game: game,
    durationMs: durationMs,
    wordCount: wordCount,
    readingMinutes: readingMinutes,
    imageCount: imageCount,
    galleryAspectRatio: galleryAspectRatio,
    coverAspectRatio: coverAspectRatio,
    recommendReason: recommendReason ?? this.recommendReason,
    episodes: episodes,
    gallery: gallery,
    attachments: attachments,
    categoryIds: categoryIds,
    tagIds: tagIds,
    tags: tags,
    body: body,
    excerpt: excerpt,
    date: date,
    views: views,
    favorites: favorites ?? this.favorites,
    comments: comments,
    isFavorited: isFavorited ?? this.isFavorited,
    isLiked: like?.isLiked ?? isLiked,
    likes: like?.count ?? likes,
  );
}

import '../../core/network/api_client.dart';
import '../../domain/models/resource.dart';
import '../../domain/models/download_request.dart';
import 'next_response.dart';
import 'next_literature_mapper.dart';

const nextContentTypes = ['VIDEO', 'MUSIC', 'GALLERY', 'GAME', 'LITERATURE'];
const _playableSubtitleFormats = {'VTT', 'SRT', 'ASS', 'SSA'};
final RegExp _danmakuColorPattern = RegExp(r'^#[0-9A-F]{6}$');

ResourceKind contentKind(dynamic value) {
  final index = nextContentTypes.indexOf('$value');
  if (index < 0) throw const ApiException('暂不支持该作品类型');
  return ResourceKind.values[index];
}

ResourceKind contentKindOrDefault(
  dynamic value, {
  ResourceKind fallback = ResourceKind.article,
}) {
  final normalized = '${value ?? ''}'.trim().toUpperCase();
  final index = nextContentTypes.indexOf(normalized);
  return index >= 0 ? ResourceKind.values[index] : fallback;
}

String mediaSource(dynamic value) {
  final source = objectOrEmpty(value);
  if (source['id'] == null || source['url'] == null) return '';
  return 'eypa-asset:${identifier(source['id'])}';
}

String? formatRecommendationReason(JsonMap? reason) {
  if (reason == null || reason.isEmpty) return null;
  final channel = '${reason['channel'] ?? ''}'.trim().toUpperCase();
  final subject = plainText(reason['subject']).trim();
  return switch (channel) {
    'INTEREST' ||
    'INTEREST_TAG' => subject.isEmpty ? '猜你感兴趣' : '因为你喜欢「$subject」',
    'SIMILAR' ||
    'TITLE' ||
    'COLLABORATIVE' => subject.isEmpty ? '相似作品推荐' : '看过《$subject》的人也在看',
    'FOLLOWING' => '关注作者新作',
    'TRENDING' => '近期热门精选',
    'FRESH' => '最新上架',
    'DISCOVERY' => '探索发现',
    _ => null,
  };
}

int? _positiveOrNull(dynamic value) {
  if (value == null) return null;
  final parsed = int.tryParse('$value');
  return parsed != null && parsed > 0 ? parsed : null;
}

Resource decodeResource(
  JsonMap data,
  Uri origin, {
  String? recommendationReason,
}) {
  final id = identifier(data['id']);
  final kind = contentKind(data['type']);
  final content = objectOrEmpty(data['content']);
  final preview = objectOrEmpty(data['preview']);
  if (content.isNotEmpty && content['kind'] != data['type']) {
    throw const ApiException('作品详情数据异常，请稍后重试');
  }
  final author = objectOrEmpty(data['author']),
      stats = objectOrEmpty(data['stats']);
  final episodes = <Episode>[],
      gallery = <String>[],
      downloads = <DownloadRequest>[];

  void attachment(
    JsonMap source,
    String title, {
    String groupLabel = '',
    String? fallbackExt,
  }) {
    final reference = mediaSource(source);
    if (reference.isEmpty) return;
    var resolvedName = title.trim();
    if (resolvedName.isEmpty) {
      resolvedName = plainText(
        source['originalFilename'] ?? data['title'],
      ).trim();
    }
    if (fallbackExt != null &&
        fallbackExt.isNotEmpty &&
        !resolvedName.contains('.')) {
      resolvedName = '$resolvedName.$fallbackExt';
    }
    downloads.add(
      DownloadRequest(
        source: reference,
        name: resolvedName.isEmpty ? 'EYPA-资源' : resolvedName,
        attachmentId: '${identifier(source['id'])}',
        articleId: id,
        byteSize: _nonNegativeSize(number(source['byteSize'])),
        groupLabel: groupLabel,
      ),
    );
  }

  int? totalDurationMs = _positiveOrNull(preview['durationMs']);

  final tracks = kind == ResourceKind.music
      ? content['tracks']
      : content['episodes'];
  if (tracks is List) {
    final items = objects(tracks)
      ..sort(
        (left, right) =>
            number(left['position']).compareTo(number(right['position'])),
      );
    var accumulatedDuration = 0;
    for (final item in items) {
      final source = objectOrEmpty(item['source']),
          reference = mediaSource(source);
      if (reference.isEmpty) continue;
      final title = plainText(item['title']);
      final itemDuration = _positiveOrNull(source['durationMs']);
      if (itemDuration != null) accumulatedDuration += itemDuration;
      final parsedLyrics = <MusicLyrics>[];
      if (kind == ResourceKind.music && item['lyrics'] is List) {
        for (final lyric in objects(item['lyrics'])) {
          final lyricId = int.tryParse('${lyric['id']}') ?? 0;
          final rawText = lyric['contentText'];
          parsedLyrics.add(
            MusicLyrics(
              id: lyricId,
              languageTag: '${lyric['languageTag'] ?? ''}',
              format: '${lyric['format'] ?? 'PLAIN'}',
              contentText: rawText is String ? rawText : null,
              source: mediaSource(lyric['source']),
              offsetMs: int.tryParse('${lyric['offsetMs']}') ?? 0,
              isDefault: lyric['defaultLyrics'] == true,
            ),
          );
          if (lyric['source'] is Map) {
            final lang = plainText(lyric['languageTag']).trim();
            attachment(
              jsonObject(lyric['source']),
              '${title.isEmpty ? plainText(data['title']) : title}${lang.isEmpty ? '' : ' ($lang)'}.lrc',
              groupLabel: '歌词文件',
            );
          }
        }
      }
      final parsedSubtitles = <VideoSubtitleTrack>[];
      final rawSubtitles =
          kind == ResourceKind.video && item['subtitles'] is List
          ? (objects(item['subtitles'])..sort(
              (left, right) =>
                  number(left['position']).compareTo(number(right['position'])),
            ))
          : const <JsonMap>[];
      if (rawSubtitles.isNotEmpty) {
        final playable = <VideoSubtitleTrack>[];
        for (var idx = 0; idx < rawSubtitles.length; idx++) {
          final sub = rawSubtitles[idx];
          final subSource = mediaSource(sub['source']);
          final format = '${sub['format'] ?? ''}'.trim().toUpperCase();
          final languageTag = '${sub['languageTag'] ?? ''}'.trim();
          final rawLabel = plainText(sub['label']).trim();
          if (subSource.isNotEmpty &&
              _playableSubtitleFormats.contains(format)) {
            final parsedId = int.tryParse('${sub['id']}') ?? 0;
            playable.add(
              VideoSubtitleTrack(
                id: parsedId > 0 ? parsedId : -(idx + 1),
                languageTag: languageTag,
                label: rawLabel.isNotEmpty
                    ? rawLabel
                    : (languageTag.isNotEmpty ? languageTag : '字幕'),
                format: format,
                source: subSource,
                position: number(sub['position']),
                isDefault: sub['defaultSubtitle'] == true,
              ),
            );
          }
        }
        final defaultIndex = playable.indexWhere((track) => track.isDefault);
        if (defaultIndex > 0) {
          final preferred = playable.removeAt(defaultIndex);
          playable.insert(0, preferred);
        }
        final seenLabels = <String, int>{};
        for (final track in playable) {
          final count = (seenLabels[track.label] ?? 0) + 1;
          seenLabels[track.label] = count;
          parsedSubtitles.add(
            count > 1
                ? VideoSubtitleTrack(
                    id: track.id,
                    languageTag: track.languageTag,
                    label: '${track.label} $count',
                    format: track.format,
                    source: track.source,
                    position: track.position,
                    isDefault: track.isDefault,
                  )
                : track,
          );
        }
      }
      episodes.add(
        Episode(
          title.isEmpty ? '第 ${episodes.length + 1} 集' : title,
          reference,
          id: int.tryParse('${item['id']}') ?? 0,
          durationMs: itemDuration,
          artist: plainText(item['artist']).trim(),
          trackNumber: number(item['trackNumber']),
          lyrics: parsedLyrics,
          subtitles: parsedSubtitles,
        ),
      );
      attachment(
        source,
        title.isEmpty ? plainText(data['title']) : title,
        groupLabel: kind == ResourceKind.music ? '音频曲目' : '视频分集',
      );
      for (final sub in rawSubtitles) {
        if (sub['source'] is Map) {
          final subLabel = plainText(
            sub['label'] ?? sub['languageTag'] ?? '字幕',
          ).trim();
          attachment(
            jsonObject(sub['source']),
            '${title.isEmpty ? plainText(data['title']) : title} · $subLabel',
            groupLabel: '字幕文件',
          );
        }
      }
    }
    if (accumulatedDuration > 0 && totalDurationMs == null) {
      totalDurationMs = accumulatedDuration;
    }
  }

  if (content['images'] is List) {
    final images = objects(content['images'])
      ..sort(
        (left, right) =>
            number(left['position']).compareTo(number(right['position'])),
      );
    for (var idx = 0; idx < images.length; idx++) {
      final image = images[idx];
      final source = objectOrEmpty(image['source']);
      final reference = mediaSource(source);
      if (reference.isNotEmpty) {
        gallery.add(reference);
        if (kind == ResourceKind.gallery) {
          final imgTitle = plainText(image['title']).trim();
          final baseTitle = plainText(data['title']).trim();
          attachment(
            source,
            imgTitle.isNotEmpty
                ? imgTitle
                : '${baseTitle.isEmpty ? '画集' : baseTitle}-P${idx + 1}',
            groupLabel: '图集原图',
          );
        }
      }
    }
  }

  MusicInfo? musicInfo;
  if (kind == ResourceKind.music) {
    final albumTitle = plainText(
      content['albumTitle'] ?? preview['album'],
    ).trim();
    final albumArtist = plainText(
      content['albumArtist'] ?? preview['artist'],
    ).trim();
    final releaseDate = '${content['releaseDate'] ?? ''}'.trim();
    if (albumTitle.isNotEmpty ||
        albumArtist.isNotEmpty ||
        releaseDate.isNotEmpty ||
        totalDurationMs != null) {
      musicInfo = MusicInfo(
        albumTitle: albumTitle,
        albumArtist: albumArtist,
        releaseDate: releaseDate,
        durationMs: totalDurationMs,
      );
    }
  }

  GameInfo? gameInfo;
  if (kind == ResourceKind.game) {
    final platformSet = <GamePlatform>{};
    if (preview['platforms'] is List) {
      for (final raw in preview['platforms'] as List) {
        platformSet.add(GamePlatform.parse('$raw'));
      }
    }
    final releases = <GameRelease>[];
    if (content['releases'] is List) {
      final sortedReleases = objects(content['releases'])
        ..sort(
          (left, right) =>
              number(left['position']).compareTo(number(right['position'])),
        );
      for (final release in sortedReleases) {
        final releasePackages = <DownloadRequest>[];
        for (final package in objects(release['packages'] ?? [])) {
          final rawPlatform = '${package['platform'] ?? ''}'.trim();
          if (rawPlatform.isNotEmpty) {
            platformSet.add(GamePlatform.parse(rawPlatform));
          }
          final source = objectOrEmpty(package['source']);
          final reference = mediaSource(source);
          if (reference.isEmpty) continue;
          final label = plainText(
            package['label'] ?? package['fileName'] ?? data['title'],
          ).trim();
          final fileName =
              '${package['fileName'] ?? (label.isEmpty ? data['title'] : label)}';
          final req = DownloadRequest(
            source: reference,
            name: fileName,
            attachmentId: '${identifier(source['id'])}',
            articleId: id,
            byteSize: _nonNegativeSize(number(source['byteSize'])),
            groupLabel: plainText(release['versionName']).trim().isNotEmpty
                ? '游戏包 · ${plainText(release['versionName']).trim()}'
                : '游戏安装包',
          );
          releasePackages.add(req);
          downloads.add(req);
        }
        final releaseLinks = <GameExternalLink>[];
        for (final link in objects(release['links'] ?? [])) {
          final linkId = int.tryParse('${link['id']}') ?? 0;
          if (linkId <= 0) continue;
          final platform = GamePlatform.parse('${link['platform'] ?? ''}');
          platformSet.add(platform);
          releaseLinks.add(
            GameExternalLink(
              id: linkId,
              label: plainText(link['label']).trim(),
              platform: platform,
              host: plainText(link['host']).trim(),
              policy: '${link['downloadPolicy'] ?? 'ALLOW'}',
            ),
          );
        }
        releases.add(
          GameRelease(
            id: int.tryParse('${release['id']}') ?? releases.length + 1,
            versionName: plainText(release['versionName']).trim(),
            releaseDate: '${release['releaseDate'] ?? ''}'.trim(),
            notes: plainText(release['notes']).trim(),
            packages: releasePackages,
            links: releaseLinks,
          ),
        );
      }
    }
    final screenshots = <String>[];
    final showcaseMedia = <GameShowcaseMedia>[];
    if (content['media'] is List) {
      final mediaItems = objects(content['media'])
        ..sort(
          (left, right) =>
              number(left['position']).compareTo(number(right['position'])),
        );
      for (final mediaItem in mediaItems) {
        final src = objectOrEmpty(mediaItem['source']);
        final reference = mediaSource(src);
        if (reference.isEmpty) continue;
        final mime = '${src['mimeType'] ?? ''}'.trim().toLowerCase();
        final label = plainText(mediaItem['label']).trim();
        if (mime.startsWith('video/')) {
          showcaseMedia.add(
            GameShowcaseMedia(
              kind: GameShowcaseMediaKind.video,
              source: reference,
              label: label,
              mimeType: mime,
              durationMs: _positiveOrNull(src['durationMs']),
            ),
          );
        } else if (mime.isEmpty || mime.startsWith('image/')) {
          screenshots.add(reference);
          showcaseMedia.add(
            GameShowcaseMedia(
              kind: GameShowcaseMediaKind.image,
              source: reference,
              label: label,
              mimeType: mime,
            ),
          );
        }
      }
    } else if (preview['screenshots'] is List) {
      for (final url in preview['screenshots'] as List) {
        final text = '$url'.trim();
        if (text.isNotEmpty) {
          screenshots.add(text);
          showcaseMedia.add(
            GameShowcaseMedia(kind: GameShowcaseMediaKind.image, source: text),
          );
        }
      }
    }
    if (gallery.isEmpty && screenshots.isNotEmpty) {
      gallery.addAll(screenshots);
    }
    gameInfo = GameInfo(
      developer: plainText(content['developer']).trim(),
      engine: plainText(content['engine'] ?? preview['engine']).trim(),
      releaseDate: '${content['releaseDate'] ?? ''}'.trim(),
      platforms: platformSet,
      screenshots: screenshots,
      media: showcaseMedia,
      releases: releases,
    );
  }

  final literature = kind == ResourceKind.article && content.isNotEmpty
      ? decodeLiterature(content)
      : null;

  var ebookPolicy = 'ALLOW';
  if (data['downloads'] is Map) {
    final downloadSettings = objectOrEmpty(data['downloads']);
    final rawEbookPolicy = '${downloadSettings['ebookPolicy'] ?? 'ALLOW'}'
        .trim()
        .toUpperCase();
    if (rawEbookPolicy.isNotEmpty) {
      ebookPolicy = rawEbookPolicy;
    }
    final extraResources = downloadSettings['resources'];
    if (extraResources is List) {
      final configByAssetId = <String, JsonMap>{};
      for (final item in objects(extraResources)) {
        final assetId = '${item['assetId'] ?? ''}'.trim();
        if (assetId.isNotEmpty) {
          configByAssetId[assetId] = item;
        }
      }
      final usedAssetIds = <String>{};
      final filtered = <DownloadRequest>[];
      for (final existing in downloads) {
        final assetId = existing.attachmentId;
        if (assetId == null) {
          filtered.add(existing);
          continue;
        }
        final config = configByAssetId[assetId];
        if (config == null || usedAssetIds.contains(assetId)) continue;
        final policy = '${config['policy'] ?? 'ALLOW'}'.trim().toUpperCase();
        if (policy == 'DISABLED') continue;
        usedAssetIds.add(assetId);
        final configSize = _nonNegativeSize(number(config['byteSize']));
        final configFilename = plainText(config['filename']).trim();
        filtered.add(
          existing.copyWith(
            name: existing.name.isEmpty && configFilename.isNotEmpty
                ? configFilename
                : existing.name,
            byteSize: configSize > 0 ? configSize : existing.byteSize,
            policy: policy.isEmpty ? 'ALLOW' : policy,
          ),
        );
      }
      final coverAssetId = data['cover'] is Map
          ? '${objectOrEmpty(data['cover'])['id'] ?? ''}'.trim()
          : '';
      for (final entry in configByAssetId.entries) {
        if (usedAssetIds.contains(entry.key)) continue;
        final parsedId = int.tryParse(entry.key);
        if (parsedId == null || parsedId <= 0) continue;
        final item = entry.value;
        final policy = '${item['policy'] ?? 'ALLOW'}'.trim().toUpperCase();
        if (policy == 'DISABLED') continue;
        final isCover = coverAssetId.isNotEmpty && entry.key == coverAssetId;
        filtered.add(
          DownloadRequest(
            source: 'eypa-asset:$parsedId',
            name: plainText(item['filename'] ?? data['title']).trim(),
            attachmentId: '$parsedId',
            articleId: id,
            byteSize: _nonNegativeSize(number(item['byteSize'])),
            policy: policy.isEmpty ? 'ALLOW' : policy,
            groupLabel: isCover ? '封面图片' : '附加文件',
          ),
        );
      }
      downloads
        ..clear()
        ..addAll(filtered);
    }
  }

  if (literature != null &&
      literature.chapters.isNotEmpty &&
      ebookPolicy != 'DISABLED') {
    final bookTitle = plainText(data['title']).trim();
    final safeBook = bookTitle.isEmpty ? '文学作品-$id' : bookTitle;
    downloads.insertAll(0, [
      DownloadRequest(
        source: 'eypa-ebook:$id:EPUB',
        name: '$safeBook.epub',
        articleId: id,
        policy: ebookPolicy,
        groupLabel: '电子书导出',
      ),
      DownloadRequest(
        source: 'eypa-ebook:$id:TXT',
        name: '$safeBook.txt',
        articleId: id,
        policy: ebookPolicy,
        groupLabel: '电子书导出',
      ),
    ]);
  }

  final tags = <String>[];
  if (data['tags'] is List) {
    for (final raw in data['tags'] as List) {
      final tag = plainText(raw).trim();
      if (tag.isNotEmpty && !tags.contains(tag)) tags.add(tag);
    }
  }

  final wordCount =
      literature?.wordCount ?? _positiveOrNull(preview['wordCount']);
  final readingMinutes =
      literature?.readingMinutes ?? _positiveOrNull(preview['readingMinutes']);

  final editorRec = plainText(data['editorRecommendation']).trim();
  final summaryText = plainText(data['summary']).trim();
  final resolvedExcerpt = summaryText.isNotEmpty ? summaryText : editorRec;

  final route = switch (kind) {
    ResourceKind.video => 'video',
    ResourceKind.music => 'music',
    ResourceKind.gallery => 'gallery',
    ResourceKind.game => 'games',
    ResourceKind.article => 'literature',
  };

  double? coverAspectRatio;
  final coverMap = objectOrEmpty(data['cover']);
  final rawCoverWidth = _positiveOrNull(
    coverMap['width'] ?? data['coverWidth'],
  );
  final rawCoverHeight = _positiveOrNull(
    coverMap['height'] ?? data['coverHeight'],
  );
  if (rawCoverWidth != null && rawCoverHeight != null) {
    coverAspectRatio = (rawCoverWidth / rawCoverHeight).clamp(0.65, 1.8);
  }

  return Resource(
    id: id,
    kind: kind,
    title: plainText(data['title']),
    cover: data['cover'] is Map
        ? mediaSource(data['cover'])
        : '${data['coverUrl'] ?? ''}',
    author: plainText(author['displayName'] ?? data['authorNickname'] ?? '用户'),
    authorId: identifier(author['id'] ?? data['authorId']),
    avatar: '${author['avatarUrl'] ?? data['authorAvatar'] ?? ''}',
    body: '${data['bodyHtml'] ?? ''}',
    literature: literature,
    music: musicInfo,
    game: gameInfo,
    durationMs: totalDurationMs,
    wordCount: wordCount,
    readingMinutes: readingMinutes,
    imageCount: gallery.length,
    galleryAspectRatio: preview['aspectRatio'] is String
        ? '${preview['aspectRatio']}'
        : null,
    coverAspectRatio: coverAspectRatio,
    recommendReason: recommendationReason,
    tags: tags,
    excerpt: resolvedExcerpt,
    date: '${data['publishedAt'] ?? data['createdAt'] ?? ''}',
    views: number(stats['views'] ?? data['viewCount']),
    likes: number(stats['likes'] ?? data['likeCount']),
    comments: number(stats['comments'] ?? data['commentCount']),
    favorites: number(stats['favorites'] ?? data['favoriteCount']),
    episodes: episodes,
    gallery: gallery,
    attachments: downloads,
    publicUrl: origin.resolve('/$route/$id'),
  );
}

int _nonNegativeSize(int value) => value < 0 ? 0 : value;

VideoDanmakuItem? parseVideoDanmakuItem(JsonMap raw) {
  final text = plainText(raw['text']).trim();
  if (text.isEmpty) return null;
  final rawTime = raw['time'];
  final timeSeconds = rawTime is num
      ? rawTime.toDouble()
      : (double.tryParse('$rawTime') ?? 0.0);
  if (!timeSeconds.isFinite) return null;
  final rawColor = '${raw['color'] ?? ''}'.trim().toUpperCase();
  final colorHex = _danmakuColorPattern.hasMatch(rawColor)
      ? rawColor
      : '#FFFFFF';
  final rawMode = number(raw['mode']);
  final mode = rawMode == 1 ? 1 : (rawMode == 2 ? 2 : 0);
  return VideoDanmakuItem(
    messageId: raw['messageId']?.toString(),
    text: text,
    timeSeconds: timeSeconds < 0 ? 0 : timeSeconds,
    colorHex: colorHex,
    mode: mode,
  );
}

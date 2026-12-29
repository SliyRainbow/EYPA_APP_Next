import 'resource.dart';

class ContentSection {
  const ContentSection(this.id, this.title);
  final int? id;
  final String title;
}

enum CollectionVisibility {
  publicCollection('公开'),
  privateCollection('仅自己可见');

  const CollectionVisibility(this.label);
  final String label;
}

class TaxonomyTerm {
  const TaxonomyTerm({
    required this.id,
    required this.kind,
    required this.key,
    required this.nameZh,
    this.nameEn = '',
    this.description = '',
    this.icon = '',
    this.parentId,
    this.position = 0,
  });

  final int id;
  final ResourceKind kind;
  final String key;
  final String nameZh;
  final String nameEn;
  final String description;
  final String icon;
  final int? parentId;
  final int position;
}

class SearchOverview {
  const SearchOverview({
    this.videoCount = 0,
    this.musicCount = 0,
    this.galleryCount = 0,
    this.literatureCount = 0,
    this.gameCount = 0,
    this.topicCount = 0,
    this.userCount = 0,
  });

  final int videoCount;
  final int musicCount;
  final int galleryCount;
  final int literatureCount;
  final int gameCount;
  final int topicCount;
  final int userCount;

  int get worksCount =>
      videoCount + musicCount + galleryCount + literatureCount + gameCount;

  int countForKind(ResourceKind kind) => switch (kind) {
    ResourceKind.video => videoCount,
    ResourceKind.music => musicCount,
    ResourceKind.gallery => galleryCount,
    ResourceKind.game => gameCount,
    ResourceKind.article => literatureCount,
  };
}

class TrendingSearchTerm {
  const TrendingSearchTerm({
    required this.term,
    this.tagId,
    this.count = 0,
    this.score = 0,
  });

  final String term;
  final String? tagId;
  final int count;
  final double score;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is TrendingSearchTerm &&
          term == other.term &&
          tagId == other.tagId &&
          count == other.count &&
          score == other.score;

  @override
  int get hashCode => Object.hash(term, tagId, count, score);
}

enum SearchSort {
  relevance('综合相关'),
  newest('最新发布'),
  popular('最多点赞');

  const SearchSort(this.label);
  final String label;
}

enum SearchPublishedWithin {
  all('全部时间'),
  day('24小时内'),
  week('一周内'),
  month('一月内'),
  year('一年内');

  const SearchPublishedWithin(this.label);
  final String label;
}

class SearchFilter {
  const SearchFilter({
    this.sort = SearchSort.relevance,
    this.publishedWithin = SearchPublishedWithin.all,
    this.tags = const [],
    this.excludeTags = const [],
  });

  static const int maxTagsPerList = 10;
  static const int maxTagLength = 60;
  static const empty = SearchFilter();

  final SearchSort sort;
  final SearchPublishedWithin publishedWithin;
  final List<String> tags;
  final List<String> excludeTags;

  bool get hasActiveFilters =>
      sort != SearchSort.relevance ||
      publishedWithin != SearchPublishedWithin.all ||
      tags.isNotEmpty ||
      excludeTags.isNotEmpty;

  bool get hasIncludedTags => tags.isNotEmpty;

  int get tagFilterCount => tags.length + excludeTags.length;

  static List<String> normalizeTags(Iterable<String> rawTags) {
    final normalized = <String>[];
    final seen = <String>{};
    for (final entry in rawTags) {
      for (final piece in entry.split(RegExp(r'[,，]'))) {
        final trimmed = piece.trim();
        if (trimmed.isEmpty || trimmed.length > maxTagLength) continue;
        final key = trimmed.toLowerCase();
        if (seen.add(key)) {
          normalized.add(trimmed);
          if (normalized.length >= maxTagsPerList) {
            return List.unmodifiable(normalized);
          }
        }
      }
    }
    return List.unmodifiable(normalized);
  }

  SearchFilter copyWith({
    SearchSort? sort,
    SearchPublishedWithin? publishedWithin,
    List<String>? tags,
    List<String>? excludeTags,
  }) => SearchFilter(
    sort: sort ?? this.sort,
    publishedWithin: publishedWithin ?? this.publishedWithin,
    tags: tags == null ? this.tags : List.unmodifiable(tags),
    excludeTags: excludeTags == null
        ? this.excludeTags
        : List.unmodifiable(excludeTags),
  );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is SearchFilter &&
          sort == other.sort &&
          publishedWithin == other.publishedWithin &&
          _listEquals(tags, other.tags) &&
          _listEquals(excludeTags, other.excludeTags);

  @override
  int get hashCode => Object.hash(
    sort,
    publishedWithin,
    Object.hashAll(tags),
    Object.hashAll(excludeTags),
  );

  static bool _listEquals(List<String> a, List<String> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}

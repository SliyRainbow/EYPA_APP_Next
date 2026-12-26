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

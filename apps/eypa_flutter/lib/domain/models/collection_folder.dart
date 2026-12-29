import 'content_section.dart';

export 'content_section.dart' show CollectionVisibility;

class CollectionFolder {
  const CollectionFolder({
    required this.id,
    required this.name,
    this.description,
    this.visibility = CollectionVisibility.publicCollection,
    this.isDefault = false,
    this.itemCount = 0,
    this.createdAt = '',
    this.updatedAt = '',
  });

  final int id;
  final String name;
  final String? description;
  final CollectionVisibility visibility;
  final bool isDefault;
  final int itemCount;
  final String createdAt;
  final String updatedAt;

  bool get isPublic => visibility == CollectionVisibility.publicCollection;

  CollectionFolder copyWith({
    int? id,
    String? name,
    String? description,
    bool clearDescription = false,
    CollectionVisibility? visibility,
    bool? isDefault,
    int? itemCount,
    String? createdAt,
    String? updatedAt,
  }) => CollectionFolder(
    id: id ?? this.id,
    name: name ?? this.name,
    description: clearDescription ? null : (description ?? this.description),
    visibility: visibility ?? this.visibility,
    isDefault: isDefault ?? this.isDefault,
    itemCount: itemCount ?? this.itemCount,
    createdAt: createdAt ?? this.createdAt,
    updatedAt: updatedAt ?? this.updatedAt,
  );
}

class ArticleCollectionMembership {
  const ArticleCollectionMembership({
    required this.collected,
    required this.collectionIds,
  });

  final bool collected;
  final List<int> collectionIds;

  bool containsFolder(int collectionId) => collectionIds.contains(collectionId);
}

class LiteratureChapterSummary {
  const LiteratureChapterSummary({
    required this.id,
    required this.position,
    required this.title,
    required this.wordCount,
    this.publishedAt = '',
  });
  final int id, position, wordCount;
  final String title, publishedAt;
}

class Literature {
  Literature({
    required this.wordCount,
    required this.readingMinutes,
    required Iterable<LiteratureChapterSummary> chapters,
  }) : chapters = List.unmodifiable(chapters);
  final int wordCount, readingMinutes;
  final List<LiteratureChapterSummary> chapters;
}

class LiteratureChapter {
  const LiteratureChapter({
    required this.id,
    required this.articleId,
    required this.position,
    required this.title,
    required this.body,
    required this.wordCount,
    this.publishedAt = '',
    this.updatedAt = '',
    this.previousId,
    this.nextId,
  });
  final int id, articleId, position, wordCount;
  final String title, body, publishedAt, updatedAt;
  final int? previousId, nextId;
}

double clampReadingScrollRatio(double value) {
  if (value.isNaN || value.isInfinite || value <= 0) return 0;
  if (value >= 1) return 1;
  return value;
}

class LiteratureReadingProgress {
  LiteratureReadingProgress({
    required this.articleId,
    required this.chapterId,
    required double scrollRatio,
    required DateTime updatedAt,
  }) : scrollRatio = clampReadingScrollRatio(scrollRatio),
       updatedAt = updatedAt.toUtc();

  final int articleId;
  final int chapterId;
  final double scrollRatio;
  final DateTime updatedAt;

  LiteratureReadingProgress copyWith({
    int? articleId,
    int? chapterId,
    double? scrollRatio,
    DateTime? updatedAt,
  }) => LiteratureReadingProgress(
    articleId: articleId ?? this.articleId,
    chapterId: chapterId ?? this.chapterId,
    scrollRatio: scrollRatio ?? this.scrollRatio,
    updatedAt: updatedAt ?? this.updatedAt,
  );

  static LiteratureReadingProgress? mergeLatest({
    LiteratureReadingProgress? local,
    LiteratureReadingProgress? remote,
  }) {
    if (local == null) return remote;
    if (remote == null) return local;
    return local.updatedAt.isAfter(remote.updatedAt) ? local : remote;
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is LiteratureReadingProgress &&
          other.articleId == articleId &&
          other.chapterId == chapterId &&
          other.scrollRatio == scrollRatio &&
          other.updatedAt == updatedAt;

  @override
  int get hashCode => Object.hash(articleId, chapterId, scrollRatio, updatedAt);
}

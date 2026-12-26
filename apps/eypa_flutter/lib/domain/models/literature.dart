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

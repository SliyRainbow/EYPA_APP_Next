import 'resource.dart';

class InterestOption {
  const InterestOption({
    required this.tagId,
    required this.name,
    required this.selected,
  });

  final int tagId;
  final String name;
  final bool selected;

  InterestOption copyWith({bool? selected}) => InterestOption(
    tagId: tagId,
    name: name,
    selected: selected ?? this.selected,
  );
}

class RecommendationTagRef {
  const RecommendationTagRef({required this.id, required this.name});

  final int id;
  final String name;
}

class InterestOverview {
  InterestOverview({
    Iterable<InterestOption> options = const [],
    Iterable<RecommendationTagRef> declared = const [],
    required this.onboardingPending,
  }) : options = List.unmodifiable(options),
       declared = List.unmodifiable(declared);

  final List<InterestOption> options;
  final List<RecommendationTagRef> declared;
  final bool onboardingPending;

  bool get shouldShowOnboarding => onboardingPending;
}

class RecommendationPrivacySettings {
  const RecommendationPrivacySettings({
    this.historyEnabled = true,
    this.personalizedEnabled = true,
  });

  final bool historyEnabled;
  final bool personalizedEnabled;

  RecommendationPrivacySettings copyWith({
    bool? historyEnabled,
    bool? personalizedEnabled,
  }) => RecommendationPrivacySettings(
    historyEnabled: historyEnabled ?? this.historyEnabled,
    personalizedEnabled: personalizedEnabled ?? this.personalizedEnabled,
  );
}

class RecommendationFeedbackAuthor {
  const RecommendationFeedbackAuthor({
    required this.id,
    required this.displayName,
  });

  final int id;
  final String displayName;
}

class RecommendationFeedbackTargets {
  RecommendationFeedbackTargets({
    required this.articleId,
    this.author,
    Iterable<RecommendationTagRef> tags = const [],
  }) : tags = List.unmodifiable(tags);

  final int articleId;
  final RecommendationFeedbackAuthor? author;
  final List<RecommendationTagRef> tags;
}

class DismissedRecommendationArticle {
  const DismissedRecommendationArticle({
    required this.dismissedAt,
    required this.content,
  });

  final String dismissedAt;
  final Resource content;
}

class MutedRecommendationAuthor {
  const MutedRecommendationAuthor({
    required this.id,
    required this.displayName,
    this.avatarUrl = '',
    this.mutedAt = '',
  });

  final int id;
  final String displayName;
  final String avatarUrl;
  final String mutedAt;
}

class MutedRecommendationTag {
  const MutedRecommendationTag({
    required this.id,
    required this.name,
    this.mutedAt = '',
  });

  final int id;
  final String name;
  final String mutedAt;
}

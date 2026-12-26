/// A user-selected file, independent of the backend's download protocol.
class DownloadRequest {
  const DownloadRequest({
    required this.source,
    required this.name,
    this.attachmentId,
    this.articleId,
    this.byteSize = 0,
    this.policy = 'ALLOW',
    this.groupLabel = '',
  });

  final String source, name;
  final String? attachmentId;
  final int? articleId;
  final int byteSize;
  final String policy;
  final String groupLabel;

  DownloadRequest copyWith({
    String? name,
    int? byteSize,
    String? policy,
    String? groupLabel,
  }) => DownloadRequest(
    source: source,
    name: name ?? this.name,
    attachmentId: attachmentId,
    articleId: articleId,
    byteSize: byteSize ?? this.byteSize,
    policy: policy ?? this.policy,
    groupLabel: groupLabel ?? this.groupLabel,
  );
}

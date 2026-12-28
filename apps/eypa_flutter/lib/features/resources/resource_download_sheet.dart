import 'package:flutter/material.dart';
import '../../core/utils/clipboard_utils.dart';
import '../../domain/models/download_request.dart';
import '../../domain/models/resource.dart';
import 'resource_detail_view_model.dart';

bool resourceHasDownloads(Resource resource) {
  if (resource.attachments.isNotEmpty) return true;
  final releases = resource.game?.releases ?? const [];
  return releases.any(
    (release) =>
        release.packages.isNotEmpty ||
        release.links.any((link) => link.policy.toUpperCase() != 'DISABLED'),
  );
}

Future<void> showResourceDownloadSheet(
  BuildContext context, {
  required ResourceDetailViewModel model,
  required ValueChanged<DownloadRequest> onDownload,
  required VoidCallback onLogin,
}) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  showDragHandle: true,
  builder: (_) => _ResourceDownloadSheet(
    model: model,
    onDownload: onDownload,
    onLogin: onLogin,
  ),
);

class _ResourceDownloadSheet extends StatelessWidget {
  const _ResourceDownloadSheet({
    required this.model,
    required this.onDownload,
    required this.onLogin,
  });

  final ResourceDetailViewModel model;
  final ValueChanged<DownloadRequest> onDownload;
  final VoidCallback onLogin;

  static String _formatBytes(int bytes) {
    if (bytes <= 0) return '';
    if (bytes < 1024 * 1024) {
      return '${(bytes / 1024).toStringAsFixed(0)} KB';
    }
    if (bytes < 1024 * 1024 * 1024) {
      return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    }
    return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
  }

  static String? _policyLabel(String raw) => switch (raw.toUpperCase()) {
    'SIGNIN' => '登录可下载',
    'REPLY' => '评论后可下载',
    'PASS' => '通行证专享',
    _ => null,
  };

  static IconData _iconFor(DownloadRequest item, ResourceKind kind) {
    final lower = item.name.toLowerCase();
    final group = item.groupLabel;
    if (item.source.startsWith('eypa-ebook:') ||
        lower.endsWith('.epub') ||
        lower.endsWith('.txt')) {
      return Icons.menu_book_outlined;
    }
    if (group.contains('字幕')) return Icons.subtitles_outlined;
    if (group.contains('歌词') || lower.endsWith('.lrc')) {
      return Icons.lyrics_outlined;
    }
    if (group.contains('游戏') ||
        lower.endsWith('.zip') ||
        lower.endsWith('.7z') ||
        lower.endsWith('.rar') ||
        lower.endsWith('.apk')) {
      return Icons.archive_outlined;
    }
    if (group.contains('图') || kind == ResourceKind.gallery) {
      return Icons.image_outlined;
    }
    if (group.contains('音频') || kind == ResourceKind.music) {
      return Icons.music_note_outlined;
    }
    if (group.contains('视频') || kind == ResourceKind.video) {
      return Icons.movie_outlined;
    }
    return Icons.insert_drive_file_outlined;
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: model,
    builder: (context, _) {
      final theme = Theme.of(context);
      final scheme = theme.colorScheme;
      final resource = model.resource;
      final grouped = <String, List<DownloadRequest>>{};
      for (final item in resource.attachments) {
        final key = item.groupLabel.isNotEmpty ? item.groupLabel : '可下载文件';
        (grouped[key] ??= []).add(item);
      }
      final activeGameLinks = <({String version, GameExternalLink link})>[];
      for (final release in resource.game?.releases ?? const <GameRelease>[]) {
        for (final link in release.links) {
          if (link.policy.toUpperCase() != 'DISABLED') {
            activeGameLinks.add((version: release.versionName, link: link));
          }
        }
      }
      final totalCount = resource.attachments.length + activeGameLinks.length;

      return ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.78,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 2, 20, 10),
              child: Row(
                children: [
                  Icon(Icons.download_rounded, size: 20, color: scheme.primary),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      '下载资源',
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  Text(
                    '共 $totalCount 项',
                    style: TextStyle(
                      fontSize: 12,
                      color: scheme.onSurfaceVariant,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),
            ),
            Divider(
              height: 1,
              color: scheme.outlineVariant.withValues(alpha: 0.4),
            ),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
                children: [
                  for (final entry in grouped.entries) ...[
                    Padding(
                      padding: const EdgeInsets.fromLTRB(4, 2, 4, 8),
                      child: Text(
                        entry.key,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                    for (final item in entry.value)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: _buildFileTile(
                          context,
                          scheme,
                          item,
                          resource.kind,
                        ),
                      ),
                    const SizedBox(height: 6),
                  ],
                  if (activeGameLinks.isNotEmpty) ...[
                    Padding(
                      padding: const EdgeInsets.fromLTRB(4, 2, 4, 8),
                      child: Text(
                        '网盘与外部下载',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                    for (final entry in activeGameLinks)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: _buildCloudLinkTile(
                          context,
                          scheme,
                          entry.link,
                          entry.version,
                        ),
                      ),
                  ],
                ],
              ),
            ),
          ],
        ),
      );
    },
  );

  Widget _buildFileTile(
    BuildContext context,
    ColorScheme scheme,
    DownloadRequest item,
    ResourceKind kind,
  ) {
    final sizeText = _formatBytes(item.byteSize);
    final policyText = _policyLabel(item.policy);
    final meta = <String>[if (sizeText.isNotEmpty) sizeText, ?policyText];

    return Material(
      color: scheme.surfaceContainerLow,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () {
          Navigator.pop(context);
          if (item.policy.toUpperCase() != 'ALLOW' && !model.isLoggedIn) {
            onLogin();
            return;
          }
          onDownload(item);
        },
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
          child: Row(
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: scheme.primaryContainer.withValues(alpha: 0.55),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(
                  _iconFor(item, kind),
                  size: 19,
                  color: scheme.onPrimaryContainer,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    if (meta.isNotEmpty) ...[
                      const SizedBox(height: 2.5),
                      Text(
                        meta.join(' · '),
                        style: TextStyle(
                          fontSize: 11.5,
                          color: policyText != null
                              ? scheme.primary
                              : scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 10),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 5,
                ),
                decoration: BoxDecoration(
                  color: scheme.secondaryContainer,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.download_rounded,
                      size: 15,
                      color: scheme.onSecondaryContainer,
                    ),
                    const SizedBox(width: 3),
                    Text(
                      '下载',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: scheme.onSecondaryContainer,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildCloudLinkTile(
    BuildContext context,
    ColorScheme scheme,
    GameExternalLink link,
    String version,
  ) {
    final revealed = model.revealedLinks[link.id];
    final busy = model.revealingLinkIds.contains(link.id);
    final code = revealed?.extractionCode ?? '';
    final title = link.label.isNotEmpty ? link.label : link.platform.label;
    final subParts = <String>[
      if (version.isNotEmpty) version,
      link.platform.label,
      if (link.host.isNotEmpty) link.host,
    ];

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.cloud_download_outlined,
                size: 20,
                color: scheme.primary,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    if (subParts.isNotEmpty)
                      Text(
                        subParts.join(' · '),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11.5,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                  ],
                ),
              ),
              if (revealed == null)
                FilledButton.tonal(
                  style: FilledButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                  ),
                  onPressed: busy
                      ? null
                      : () async {
                          if (!model.isLoggedIn) {
                            Navigator.pop(context);
                            onLogin();
                            return;
                          }
                          await model.revealGameLink(link.id);
                        },
                  child: Text(busy ? '获取中…' : '获取链接'),
                ),
            ],
          ),
          if (revealed != null) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                if (code.isNotEmpty)
                  ActionChip(
                    visualDensity: VisualDensity.compact,
                    avatar: const Icon(Icons.key_outlined, size: 15),
                    label: Text('提取码 $code'),
                    onPressed: () => copyToClipboard(
                      code,
                      context: context,
                      feedbackMessage: '已复制提取码',
                    ),
                  ),
                ActionChip(
                  visualDensity: VisualDensity.compact,
                  avatar: const Icon(Icons.copy_rounded, size: 15),
                  label: const Text('复制下载链接'),
                  onPressed: () => copyToClipboard(
                    revealed.url,
                    context: context,
                    feedbackMessage: '已复制下载链接',
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

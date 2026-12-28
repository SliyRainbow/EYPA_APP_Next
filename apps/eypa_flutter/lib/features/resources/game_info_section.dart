import 'package:flutter/material.dart';
import '../../core/utils/clipboard_utils.dart';
import '../../domain/models/download_request.dart';
import '../../domain/models/resource.dart';

/// Displays structured game specifications (developer, engine, platforms) and
/// release download entries including authenticated cloud-drive link reveal.
class GameInfoSection extends StatelessWidget {
  const GameInfoSection({
    super.key,
    required this.game,
    required this.isLoggedIn,
    required this.revealedLinks,
    required this.revealingLinkIds,
    required this.onRevealLink,
    required this.onDownload,
    required this.onLogin,
  });

  final GameInfo game;
  final bool isLoggedIn;
  final Map<int, RevealedGameLink> revealedLinks;
  final Set<int> revealingLinkIds;
  final Future<RevealedGameLink?> Function(int linkId) onRevealLink;
  final ValueChanged<DownloadRequest> onDownload;
  final VoidCallback onLogin;

  static IconData _platformIcon(GamePlatform platform) => switch (platform) {
    GamePlatform.windows ||
    GamePlatform.macos ||
    GamePlatform.linux => Icons.desktop_windows_outlined,
    GamePlatform.android => Icons.android_outlined,
    GamePlatform.ios => Icons.phone_iphone_outlined,
    GamePlatform.web => Icons.language_outlined,
    GamePlatform.other => Icons.sports_esports_outlined,
  };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final hasSpecs =
        game.developer.isNotEmpty ||
        game.engine.isNotEmpty ||
        game.releaseDate.isNotEmpty ||
        game.platforms.isNotEmpty;

    if (!hasSpecs && game.releases.isEmpty) {
      return const SizedBox.shrink();
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (hasSpecs) ...[
          Card(
            margin: EdgeInsets.zero,
            color: scheme.surfaceContainerLow,
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        Icons.sports_esports_outlined,
                        size: 18,
                        color: scheme.primary,
                      ),
                      const SizedBox(width: 6),
                      Text('游戏信息', style: theme.textTheme.titleSmall),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 12,
                    runSpacing: 8,
                    children: [
                      if (game.developer.isNotEmpty)
                        _specPill(scheme, '开发 / 发行', game.developer),
                      if (game.engine.isNotEmpty)
                        _specPill(scheme, '引擎', game.engine),
                      if (game.releaseDate.isNotEmpty)
                        _specPill(scheme, '发行日', game.releaseDate),
                    ],
                  ),
                  if (game.platforms.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        for (final platform in game.platforms)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: scheme.secondaryContainer.withValues(
                                alpha: 0.7,
                              ),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  _platformIcon(platform),
                                  size: 13,
                                  color: scheme.onSecondaryContainer,
                                ),
                                const SizedBox(width: 4),
                                Text(
                                  platform.label,
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: scheme.onSecondaryContainer,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
        ],
        if (game.releases.isNotEmpty) ...[
          Text('版本与下载', style: theme.textTheme.titleMedium),
          const SizedBox(height: 8),
          for (final release in game.releases)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Card(
                margin: EdgeInsets.zero,
                color: scheme.surfaceContainerLow,
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              release.versionName.isNotEmpty
                                  ? release.versionName
                                  : '正式版',
                              style: theme.textTheme.titleSmall,
                            ),
                          ),
                          if (release.releaseDate.isNotEmpty)
                            Text(
                              release.releaseDate,
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                        ],
                      ),
                      if (release.notes.isNotEmpty) ...[
                        const SizedBox(height: 6),
                        Text(
                          release.notes,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                      for (final pkg in release.packages) ...[
                        const SizedBox(height: 8),
                        ListTile(
                          dense: true,
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 8,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                          tileColor: scheme.surfaceContainer,
                          leading: Icon(
                            Icons.archive_outlined,
                            color: scheme.primary,
                          ),
                          title: Text(pkg.name),
                          trailing: const Icon(Icons.download_rounded),
                          onTap: () => onDownload(pkg),
                        ),
                      ],
                      for (final link in release.links) ...[
                        const SizedBox(height: 8),
                        _buildExternalLinkTile(context, scheme, link),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          const SizedBox(height: 8),
        ],
      ],
    );
  }

  Widget _specPill(ColorScheme scheme, String label, String value) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Text(
        '$label：',
        style: TextStyle(fontSize: 12.5, color: scheme.onSurfaceVariant),
      ),
      Flexible(
        child: Text(
          value,
          style: TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w600,
            color: scheme.onSurface,
          ),
        ),
      ),
    ],
  );

  Widget _buildExternalLinkTile(
    BuildContext context,
    ColorScheme scheme,
    GameExternalLink link,
  ) {
    final revealed = revealedLinks[link.id];
    final busy = revealingLinkIds.contains(link.id);
    final code = revealed?.extractionCode ?? '';
    final providerText = link.label.isNotEmpty
        ? link.label
        : link.host.isNotEmpty
        ? '${link.platform.label} · ${link.host}'
        : '${link.platform.label} 网盘下载';

    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: scheme.surfaceContainer,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.cloud_download_outlined,
                size: 18,
                color: scheme.primary,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  providerText,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              if (revealed == null)
                FilledButton.tonal(
                  style: FilledButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                  ),
                  onPressed: busy
                      ? null
                      : () async {
                          if (!isLoggedIn) {
                            onLogin();
                            return;
                          }
                          await onRevealLink(link.id);
                        },
                  child: busy
                      ? const SizedBox.square(
                          dimension: 14,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : Text(isLoggedIn ? '获取下载链接' : '登录后获取'),
                ),
            ],
          ),
          if (revealed != null) ...[
            const SizedBox(height: 8),
            SelectableText(
              revealed.url,
              style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                FilledButton.tonalIcon(
                  style: FilledButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                  ),
                  onPressed: () => copyToClipboard(
                    revealed.url,
                    context: context,
                    feedbackMessage: '已复制下载链接',
                  ),
                  icon: const Icon(Icons.copy, size: 15),
                  label: const Text('复制链接'),
                ),
                if (code.isNotEmpty)
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                    ),
                    onPressed: () => copyToClipboard(
                      code,
                      context: context,
                      feedbackMessage: '已复制提取码',
                    ),
                    icon: const Icon(Icons.key_outlined, size: 15),
                    label: Text('提取码 $code'),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

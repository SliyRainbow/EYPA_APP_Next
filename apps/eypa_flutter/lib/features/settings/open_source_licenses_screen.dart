import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import '../../design_system/app_theme.dart';
import '../../design_system/components/brand_emblem_badge.dart';
import '../../design_system/components/shimmer_skeleton.dart';
import 'settings_screen_helpers.dart';

class _PackageLicenseGroup {
  _PackageLicenseGroup(this.name) : lowerName = name.toLowerCase();
  final String name;
  final String lowerName;
  final List<LicenseEntry> entries = [];
}

class OpenSourceLicensesScreen extends StatefulWidget {
  const OpenSourceLicensesScreen({
    super.key,
    this.appName = 'EYPA APP',
    this.appVersion = 'v0.6.1012A',
  });

  final String appName;
  final String appVersion;

  static Future<List<_PackageLicenseGroup>>? _cachedGroupsFuture;
  static List<_PackageLicenseGroup>? _cachedGroups;

  @visibleForTesting
  static void resetLicenseCacheForTesting() {
    _cachedGroupsFuture = null;
    _cachedGroups = null;
  }

  static Future<List<_PackageLicenseGroup>> _loadLicenseGroups() {
    final cached = _cachedGroupsFuture;
    if (cached != null) return cached;
    final future = _collectLicenseGroups();
    _cachedGroupsFuture = future;
    unawaited(
      future.then<void>(
        (groups) {
          if (identical(_cachedGroupsFuture, future)) {
            _cachedGroups = groups;
          }
        },
        onError: (Object _) {
          if (identical(_cachedGroupsFuture, future)) {
            _cachedGroupsFuture = null;
          }
        },
      ),
    );
    return future;
  }

  static Future<List<_PackageLicenseGroup>> _collectLicenseGroups() async {
    final byPackage = <String, _PackageLicenseGroup>{};
    await for (final entry in LicenseRegistry.licenses) {
      for (final pkg in entry.packages) {
        final trimmed = pkg.trim();
        if (trimmed.isEmpty) continue;
        (byPackage[trimmed] ??= _PackageLicenseGroup(
          trimmed,
        )).entries.add(entry);
      }
    }
    final sorted = byPackage.values.toList()
      ..sort((a, b) {
        final aInternal = a.name.startsWith('_');
        final bInternal = b.name.startsWith('_');
        if (aInternal != bInternal) return aInternal ? 1 : -1;
        return a.lowerName.compareTo(b.lowerName);
      });
    return List<_PackageLicenseGroup>.unmodifiable(sorted);
  }

  @override
  State<OpenSourceLicensesScreen> createState() =>
      _OpenSourceLicensesScreenState();
}

class _OpenSourceLicensesScreenState extends State<OpenSourceLicensesScreen> {
  final TextEditingController _searchController = TextEditingController();
  final ValueNotifier<String> _queryNotifier = ValueNotifier<String>('');
  List<_PackageLicenseGroup> _groups = const [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    final cached = OpenSourceLicensesScreen._cachedGroups;
    if (cached != null) {
      _groups = cached;
      _loading = false;
    } else {
      unawaited(_collectLicenses());
    }
  }

  @override
  void dispose() {
    _searchController.dispose();
    _queryNotifier.dispose();
    super.dispose();
  }

  Future<void> _collectLicenses() async {
    try {
      final sorted = await OpenSourceLicensesScreen._loadLicenseGroups();
      if (!mounted) return;
      setState(() {
        _groups = sorted;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
      });
    }
  }

  void _openPackageDetail(_PackageLicenseGroup group) {
    Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => _PackageLicenseDetailPage(group: group),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return Scaffold(
      appBar: AppBar(title: const Text('开源许可')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 760),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final sidePad = constraints.maxWidth > 640 ? 20.0 : 10.0;
              return CustomScrollView(
                slivers: [
                  SliverPadding(
                    padding: EdgeInsets.fromLTRB(sidePad, 6, sidePad, 10),
                    sliver: SliverToBoxAdapter(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          SettingsSectionCard(
                            radius: 18,
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 15,
                                vertical: 14,
                              ),
                              child: Row(
                                children: [
                                  const BrandEmblemBadge(size: 44, radius: 12),
                                  const SizedBox(width: 13),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Row(
                                          children: [
                                            Flexible(
                                              child: Text(
                                                widget.appName,
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: theme
                                                    .textTheme
                                                    .titleMedium
                                                    ?.copyWith(
                                                      fontWeight:
                                                          FontWeight.w800,
                                                    ),
                                              ),
                                            ),
                                            const SizedBox(width: 8),
                                            Container(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                    horizontal: 7.5,
                                                    vertical: 2,
                                                  ),
                                              decoration: BoxDecoration(
                                                color:
                                                    scheme.surfaceContainerHigh,
                                                borderRadius:
                                                    BorderRadius.circular(6),
                                              ),
                                              child: Text(
                                                widget.appVersion,
                                                style: TextStyle(
                                                  fontSize: 11,
                                                  fontWeight: FontWeight.w600,
                                                  color:
                                                      scheme.onSurfaceVariant,
                                                  fontFeatures: const [
                                                    FontFeature.tabularFigures(),
                                                  ],
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                        const SizedBox(height: 3),
                                        Text(
                                          '基于 Flutter 构建',
                                          style: TextStyle(
                                            fontSize: 12,
                                            color: scheme.onSurfaceVariant,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          const SizedBox(height: 10),
                          TextField(
                            controller: _searchController,
                            onChanged: (val) => _queryNotifier.value = val,
                            style: const TextStyle(fontSize: 13.5),
                            decoration: InputDecoration(
                              hintText: '搜索开源组件名称…',
                              hintStyle: TextStyle(
                                fontSize: 13,
                                color: scheme.onSurfaceVariant,
                              ),
                              prefixIcon: Icon(
                                Icons.search_rounded,
                                size: 19,
                                color: scheme.onSurfaceVariant,
                              ),
                              suffixIconConstraints: const BoxConstraints(
                                minWidth: 0,
                                minHeight: 0,
                              ),
                              suffixIcon: ValueListenableBuilder<String>(
                                valueListenable: _queryNotifier,
                                builder: (context, query, _) {
                                  if (query.isEmpty) {
                                    return const SizedBox.shrink();
                                  }
                                  return IconButton(
                                    visualDensity: VisualDensity.compact,
                                    tooltip: '清除搜索',
                                    onPressed: () {
                                      _searchController.clear();
                                      _queryNotifier.value = '';
                                    },
                                    icon: const Icon(
                                      Icons.close_rounded,
                                      size: 18,
                                    ),
                                  );
                                },
                              ),
                              isDense: true,
                              filled: true,
                              fillColor: AppTheme.cardColorOf(scheme),
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 10,
                              ),
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(14),
                                borderSide: BorderSide.none,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  if (_loading)
                    SliverPadding(
                      padding: EdgeInsets.fromLTRB(sidePad, 0, sidePad, 28),
                      sliver: const SliverToBoxAdapter(
                        child: ShimmerSweep(
                          child: Column(
                            children: [
                              AvatarRowSkeleton(
                                avatarSize: 32,
                                avatarRadius: 9,
                                lines: 1,
                                showTrailingPill: true,
                                trailingWidth: 44,
                                trailingHeight: 16,
                                radius: 14,
                                padding: EdgeInsets.symmetric(
                                  horizontal: 14,
                                  vertical: 12,
                                ),
                              ),
                              SizedBox(height: 6),
                              AvatarRowSkeleton(
                                avatarSize: 32,
                                avatarRadius: 9,
                                lines: 1,
                                showTrailingPill: true,
                                trailingWidth: 44,
                                trailingHeight: 16,
                                radius: 14,
                                padding: EdgeInsets.symmetric(
                                  horizontal: 14,
                                  vertical: 12,
                                ),
                              ),
                              SizedBox(height: 6),
                              AvatarRowSkeleton(
                                avatarSize: 32,
                                avatarRadius: 9,
                                lines: 1,
                                showTrailingPill: true,
                                trailingWidth: 44,
                                trailingHeight: 16,
                                radius: 14,
                                padding: EdgeInsets.symmetric(
                                  horizontal: 14,
                                  vertical: 12,
                                ),
                              ),
                              SizedBox(height: 6),
                              AvatarRowSkeleton(
                                avatarSize: 32,
                                avatarRadius: 9,
                                lines: 1,
                                showTrailingPill: true,
                                trailingWidth: 44,
                                trailingHeight: 16,
                                radius: 14,
                                padding: EdgeInsets.symmetric(
                                  horizontal: 14,
                                  vertical: 12,
                                ),
                              ),
                              SizedBox(height: 6),
                              AvatarRowSkeleton(
                                avatarSize: 32,
                                avatarRadius: 9,
                                lines: 1,
                                showTrailingPill: true,
                                trailingWidth: 44,
                                trailingHeight: 16,
                                radius: 14,
                                padding: EdgeInsets.symmetric(
                                  horizontal: 14,
                                  vertical: 12,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    )
                  else
                    ValueListenableBuilder<String>(
                      valueListenable: _queryNotifier,
                      builder: (context, query, _) {
                        final needle = query.trim().toLowerCase();
                        final filtered = needle.isEmpty
                            ? _groups
                            : _groups
                                  .where((g) => g.lowerName.contains(needle))
                                  .toList(growable: false);
                        if (filtered.isEmpty) {
                          return SliverFillRemaining(
                            hasScrollBody: false,
                            child: Center(
                              child: Text(
                                '没有匹配的开源组件',
                                style: TextStyle(
                                  color: scheme.onSurfaceVariant,
                                ),
                              ),
                            ),
                          );
                        }
                        return SliverPadding(
                          padding: EdgeInsets.fromLTRB(sidePad, 0, sidePad, 28),
                          sliver: SliverList.separated(
                            itemCount: filtered.length,
                            separatorBuilder: (_, _) =>
                                const SizedBox(height: 6),
                            itemBuilder: (context, index) {
                              final group = filtered[index];
                              return DecoratedBox(
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(14),
                                  boxShadow: AppTheme.cardShadowOf(scheme),
                                ),
                                child: Material(
                                  color: AppTheme.cardColorOf(scheme),
                                  borderRadius: BorderRadius.circular(14),
                                  clipBehavior: Clip.antiAlias,
                                  child: InkWell(
                                    onTap: () => _openPackageDetail(group),
                                    child: Padding(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 14,
                                        vertical: 12,
                                      ),
                                      child: Row(
                                        children: [
                                          Container(
                                            width: 32,
                                            height: 32,
                                            decoration: BoxDecoration(
                                              color: scheme.secondaryContainer
                                                  .withValues(alpha: 0.55),
                                              borderRadius:
                                                  BorderRadius.circular(9),
                                            ),
                                            child: Icon(
                                              Icons.code_rounded,
                                              size: 17,
                                              color:
                                                  scheme.onSecondaryContainer,
                                            ),
                                          ),
                                          const SizedBox(width: 11),
                                          Expanded(
                                            child: Text(
                                              group.name,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: const TextStyle(
                                                fontSize: 13.5,
                                                fontWeight: FontWeight.w600,
                                              ),
                                            ),
                                          ),
                                          const SizedBox(width: 8),
                                          Container(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 7.5,
                                              vertical: 2,
                                            ),
                                            decoration: BoxDecoration(
                                              color: scheme.surfaceContainerHigh
                                                  .withValues(alpha: 0.7),
                                              borderRadius:
                                                  BorderRadius.circular(999),
                                            ),
                                            child: Text(
                                              '${group.entries.length} 份许可',
                                              style: TextStyle(
                                                fontSize: 11,
                                                fontWeight: FontWeight.w500,
                                                color: scheme.onSurfaceVariant,
                                                fontFeatures: const [
                                                  FontFeature.tabularFigures(),
                                                ],
                                              ),
                                            ),
                                          ),
                                          const SizedBox(width: 4),
                                          Icon(
                                            Icons.chevron_right_rounded,
                                            size: 18,
                                            color: scheme.onSurfaceVariant,
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                              );
                            },
                          ),
                        );
                      },
                    ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

sealed class _LicenseDetailRow {
  const _LicenseDetailRow();
}

final class _LicenseEntryHeaderRow extends _LicenseDetailRow {
  const _LicenseEntryHeaderRow({
    required this.entryNumber,
    required this.showDivider,
  });

  final int entryNumber;
  final bool showDivider;
}

final class _LicenseParagraphRow extends _LicenseDetailRow {
  const _LicenseParagraphRow({
    required this.paragraph,
    required this.topSpacing,
  });

  final LicenseParagraph paragraph;
  final double topSpacing;
}

class _PackageLicenseDetailPage extends StatefulWidget {
  const _PackageLicenseDetailPage({required this.group});

  final _PackageLicenseGroup group;

  @override
  State<_PackageLicenseDetailPage> createState() =>
      _PackageLicenseDetailPageState();
}

class _PackageLicenseDetailPageState extends State<_PackageLicenseDetailPage> {
  late List<_LicenseDetailRow> _rows;

  @override
  void initState() {
    super.initState();
    _rows = _buildRows(widget.group.entries);
  }

  @override
  void didUpdateWidget(covariant _PackageLicenseDetailPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.group, widget.group)) {
      _rows = _buildRows(widget.group.entries);
    }
  }

  List<_LicenseDetailRow> _buildRows(List<LicenseEntry> entries) {
    final rows = <_LicenseDetailRow>[];
    final showEntryHeaders = entries.length > 1;
    for (var entryIndex = 0; entryIndex < entries.length; entryIndex++) {
      if (showEntryHeaders) {
        rows.add(
          _LicenseEntryHeaderRow(
            entryNumber: entryIndex + 1,
            showDivider: entryIndex > 0,
          ),
        );
      }
      var paragraphIndex = 0;
      for (final paragraph in entries[entryIndex].paragraphs) {
        rows.add(
          _LicenseParagraphRow(
            paragraph: paragraph,
            topSpacing: paragraphIndex > 0 ? 10.0 : 0.0,
          ),
        );
        paragraphIndex++;
      }
    }
    return rows;
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final paragraphStyle = TextStyle(
      fontSize: 12.5,
      height: 1.5,
      color: scheme.onSurface,
    );
    final headerStyle = TextStyle(
      fontSize: 11.5,
      fontWeight: FontWeight.w600,
      color: scheme.onSurfaceVariant,
      fontFeatures: const [FontFeature.tabularFigures()],
    );

    return Scaffold(
      appBar: AppBar(title: Text(widget.group.name)),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 760),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(10, 8, 10, 28),
            child: SettingsSectionCard(
              radius: 16,
              child: SelectionArea(
                child: ListView.builder(
                  padding: const EdgeInsets.all(15),
                  itemCount: _rows.length,
                  itemBuilder: (context, index) {
                    final row = _rows[index];
                    return switch (row) {
                      _LicenseEntryHeaderRow() => Padding(
                        padding: EdgeInsets.only(
                          top: row.showDivider ? 14 : 0,
                          bottom: 8,
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (row.showDivider) ...[
                              Divider(
                                height: 1,
                                color: scheme.outlineVariant.withValues(
                                  alpha: 0.6,
                                ),
                              ),
                              const SizedBox(height: 14),
                            ],
                            Text('许可 ${row.entryNumber}', style: headerStyle),
                          ],
                        ),
                      ),
                      _LicenseParagraphRow() => Padding(
                        padding: EdgeInsets.only(
                          top: row.topSpacing,
                          left:
                              row.paragraph.indent ==
                                  LicenseParagraph.centeredIndent
                              ? 0
                              : (row.paragraph.indent * 14.0).clamp(0, 42),
                        ),
                        child: Text(
                          row.paragraph.text,
                          textAlign:
                              row.paragraph.indent ==
                                  LicenseParagraph.centeredIndent
                              ? TextAlign.center
                              : TextAlign.start,
                          style: paragraphStyle,
                        ),
                      ),
                    };
                  },
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

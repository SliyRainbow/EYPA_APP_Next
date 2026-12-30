import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import '../../design_system/app_theme.dart';
import '../../design_system/components/brand_emblem_badge.dart';
import '../../design_system/components/shimmer_skeleton.dart';

class _PackageLicenseGroup {
  _PackageLicenseGroup(this.name);
  final String name;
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

  @override
  State<OpenSourceLicensesScreen> createState() =>
      _OpenSourceLicensesScreenState();
}

class _OpenSourceLicensesScreenState extends State<OpenSourceLicensesScreen> {
  final TextEditingController _searchController = TextEditingController();
  List<_PackageLicenseGroup> _groups = const [];
  bool _loading = true;
  String _query = '';

  @override
  void initState() {
    super.initState();
    unawaited(_collectLicenses());
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _collectLicenses() async {
    final byPackage = <String, _PackageLicenseGroup>{};
    await for (final entry in LicenseRegistry.licenses) {
      if (!mounted) return;
      for (final pkg in entry.packages) {
        final trimmed = pkg.trim();
        if (trimmed.isEmpty) continue;
        (byPackage[trimmed] ??= _PackageLicenseGroup(
          trimmed,
        )).entries.add(entry);
      }
    }
    if (!mounted) return;
    final sorted = byPackage.values.toList()
      ..sort((a, b) {
        final aInternal = a.name.startsWith('_');
        final bInternal = b.name.startsWith('_');
        if (aInternal != bInternal) return aInternal ? 1 : -1;
        return a.name.toLowerCase().compareTo(b.name.toLowerCase());
      });
    setState(() {
      _groups = sorted;
      _loading = false;
    });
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
    final needle = _query.trim().toLowerCase();
    final filtered = needle.isEmpty
        ? _groups
        : _groups
              .where((g) => g.name.toLowerCase().contains(needle))
              .toList(growable: false);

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
                          DecoratedBox(
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(18),
                              boxShadow: AppTheme.cardShadowOf(scheme),
                            ),
                            child: Card(
                              shape: AppTheme.cardShapeOf(scheme, radius: 18),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 15,
                                  vertical: 14,
                                ),
                                child: Row(
                                  children: [
                                    const BrandEmblemBadge(
                                      size: 44,
                                      radius: 12,
                                    ),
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
                                                  overflow:
                                                      TextOverflow.ellipsis,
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
                                                  color: scheme
                                                      .surfaceContainerHigh,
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
                          ),
                          const SizedBox(height: 10),
                          TextField(
                            controller: _searchController,
                            onChanged: (val) => setState(() => _query = val),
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
                              suffixIcon: _query.isEmpty
                                  ? null
                                  : IconButton(
                                      visualDensity: VisualDensity.compact,
                                      tooltip: '清除搜索',
                                      onPressed: () {
                                        _searchController.clear();
                                        setState(() => _query = '');
                                      },
                                      icon: const Icon(
                                        Icons.close_rounded,
                                        size: 18,
                                      ),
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
                  else if (filtered.isEmpty)
                    SliverFillRemaining(
                      hasScrollBody: false,
                      child: Center(
                        child: Text(
                          '没有匹配的开源组件',
                          style: TextStyle(color: scheme.onSurfaceVariant),
                        ),
                      ),
                    )
                  else
                    SliverPadding(
                      padding: EdgeInsets.fromLTRB(sidePad, 0, sidePad, 28),
                      sliver: SliverList.separated(
                        itemCount: filtered.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 6),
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
                                          borderRadius: BorderRadius.circular(
                                            9,
                                          ),
                                        ),
                                        child: Icon(
                                          Icons.code_rounded,
                                          size: 17,
                                          color: scheme.onSecondaryContainer,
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
                                          borderRadius: BorderRadius.circular(
                                            999,
                                          ),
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

class _PackageLicenseDetailPage extends StatelessWidget {
  const _PackageLicenseDetailPage({required this.group});

  final _PackageLicenseGroup group;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: Text(group.name)),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 760),
          child: ListView.separated(
            padding: const EdgeInsets.fromLTRB(10, 8, 10, 28),
            itemCount: group.entries.length,
            separatorBuilder: (_, _) => const SizedBox(height: 10),
            itemBuilder: (context, index) {
              final paragraphs = group.entries[index].paragraphs.toList(
                growable: false,
              );
              return DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(16),
                  boxShadow: AppTheme.cardShadowOf(scheme),
                ),
                child: Card(
                  shape: AppTheme.cardShapeOf(scheme, radius: 16),
                  child: Padding(
                    padding: const EdgeInsets.all(15),
                    child: SelectionArea(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          for (var i = 0; i < paragraphs.length; i++) ...[
                            if (i > 0) const SizedBox(height: 10),
                            Padding(
                              padding: EdgeInsets.only(
                                left:
                                    paragraphs[i].indent ==
                                        LicenseParagraph.centeredIndent
                                    ? 0
                                    : (paragraphs[i].indent * 14.0).clamp(
                                        0,
                                        42,
                                      ),
                              ),
                              child: Text(
                                paragraphs[i].text,
                                textAlign:
                                    paragraphs[i].indent ==
                                        LicenseParagraph.centeredIndent
                                    ? TextAlign.center
                                    : TextAlign.start,
                                style: TextStyle(
                                  fontSize: 12.5,
                                  height: 1.5,
                                  color: scheme.onSurface,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

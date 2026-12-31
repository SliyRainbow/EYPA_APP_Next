import 'dart:async';
import 'package:flutter/material.dart';
import '../../core/auth/session.dart';
import '../../core/media/media_image_cache.dart';
import '../../core/paging/paged_list_view_model.dart';
import '../../core/utils/color_utils.dart';
import '../../core/utils/error_formatter.dart';
import '../../core/utils/formatters.dart';
import '../../design_system/app_theme.dart';
import '../../design_system/components/media_image.dart';
import '../../design_system/components/paged_list.dart';
import '../../design_system/components/shimmer_skeleton.dart';
import '../../design_system/components/state_panel.dart';
import '../../domain/models/user_center.dart';
import '../../domain/repositories/profile_repository.dart';
import '../../domain/repositories/user_center_repository.dart';

class DecorationsScreen extends StatefulWidget {
  const DecorationsScreen({
    super.key,
    required this.repository,
    required this.profiles,
    required this.session,
    required this.images,
    required this.onLogin,
    this.onOpenGrowth,
    this.demo = false,
  });

  final UserCenterRepository repository;
  final ProfileRepository profiles;
  final Session session;
  final MediaImageCache images;
  final VoidCallback onLogin;
  final VoidCallback? onOpenGrowth;
  final bool demo;

  @override
  State<DecorationsScreen> createState() => _DecorationsScreenState();
}

class _DecorationsScreenState extends State<DecorationsScreen> {
  DecorationKind? _kindFilter;
  late final PagedListViewModel<DecorationItem> _shopModel;
  List<WardrobeItem> _wardrobe = const [];
  bool _wardrobeLoading = false;
  String? _wardrobeError;
  bool _busy = false;
  late int _generation;

  @override
  void initState() {
    super.initState();
    _generation = widget.session.generation;
    _shopModel = PagedListViewModel<DecorationItem>(
      (page) => widget.repository.decorationShop(page, kind: _kindFilter),
      (item) => item.id,
    );
    widget.session.addListener(_onSessionChanged);
    unawaited(_loadWardrobe());
  }

  @override
  void dispose() {
    widget.session.removeListener(_onSessionChanged);
    _shopModel.dispose();
    super.dispose();
  }

  void _onSessionChanged() {
    if (_generation == widget.session.generation) {
      if (mounted) setState(() {});
      return;
    }
    _generation = widget.session.generation;
    _busy = false;
    _wardrobe = const [];
    _wardrobeError = null;
    unawaited(_shopModel.refresh(discard: true));
    unawaited(_loadWardrobe());
  }

  Future<void> _refreshProfile(int owner) async {
    if (!widget.session.isLoggedIn || widget.demo) return;
    try {
      final refreshed = await widget.profiles.getMyProfile();
      if (mounted && owner == widget.session.generation) {
        widget.session.syncProfile(refreshed);
      }
    } catch (_) {
      /* Profile balance refresh is best-effort. */
    }
  }

  Future<void> _refreshShop() async {
    final owner = widget.session.generation;
    await Future.wait([_shopModel.refresh(), _refreshProfile(owner)]);
  }

  Future<void> _refreshWardrobe() async {
    final owner = widget.session.generation;
    await Future.wait([_loadWardrobe(), _refreshProfile(owner)]);
  }

  Future<void> _loadWardrobe() async {
    if (!widget.session.isLoggedIn || widget.demo) {
      if (mounted) {
        setState(() {
          _wardrobe = const [];
          _wardrobeLoading = false;
          _wardrobeError = null;
        });
      }
      return;
    }
    final owner = widget.session.generation;
    setState(() {
      _wardrobeLoading = true;
      _wardrobeError = null;
    });
    try {
      final result = await widget.repository.myWardrobe();
      if (!mounted || owner != widget.session.generation) return;
      setState(() {
        _wardrobe = result;
        _wardrobeLoading = false;
      });
    } catch (exception) {
      if (!mounted || owner != widget.session.generation) return;
      setState(() {
        _wardrobeError = formatUserError(exception, fallback: '加载装扮失败，请稍后重试');
        _wardrobeLoading = false;
      });
    }
  }

  void _setKindFilter(DecorationKind? next) {
    if (_kindFilter == next) return;
    setState(() => _kindFilter = next);
    unawaited(_shopModel.refresh(discard: true));
  }

  Future<void> _buyItem(DecorationItem item) async {
    if (widget.demo) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('离线演示不执行账号操作')));
      return;
    }
    if (!widget.session.isLoggedIn) {
      widget.onLogin();
      return;
    }
    final pricePoints = item.pricePoints;
    if (pricePoints == null) return;
    final owner = _generation;
    final availablePoints = parsePointsBalance(widget.session.profile?.points);
    final shortfall = availablePoints != null && availablePoints < pricePoints
        ? pricePoints - availablePoints
        : 0;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        final theme = Theme.of(dialogContext);
        final scheme = theme.colorScheme;
        return AlertDialog(
          title: Text('兑换「${item.name}」'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                item.durationDays == null
                    ? '有效期：永久拥有'
                    : '有效期：+${item.durationDays} 天',
              ),
              const SizedBox(height: 8),
              Text(
                '价格：$pricePoints 积分',
                style: theme.textTheme.titleSmall?.copyWith(
                  color: scheme.primary,
                  fontWeight: FontWeight.w700,
                ),
              ),
              if (availablePoints != null) ...[
                const SizedBox(height: 4),
                Text(
                  '当前可用积分：$availablePoints 积分',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
              if (shortfall > 0) ...[
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: scheme.errorContainer.withValues(alpha: 0.55),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '积分不足，还差 $shortfall 积分',
                        key: const ValueKey('decoration-points-shortfall'),
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: scheme.onErrorContainer,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '装扮商城仅支持积分兑换，可通过每日签到与任务赚取积分。',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: scheme.onErrorContainer,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('取消'),
            ),
            if (shortfall > 0 && widget.onOpenGrowth != null)
              FilledButton.tonal(
                key: const ValueKey('decoration-dialog-earn-points-cta'),
                onPressed: () {
                  Navigator.pop(dialogContext, false);
                  widget.onOpenGrowth!();
                },
                child: const Text('去签到赚积分'),
              ),
            FilledButton(
              key: const ValueKey('decoration-confirm-purchase'),
              onPressed: shortfall > 0
                  ? null
                  : () => Navigator.pop(dialogContext, true),
              child: const Text('确认兑换'),
            ),
          ],
        );
      },
    );
    if (confirmed != true || !mounted || owner != widget.session.generation) {
      return;
    }
    setState(() => _busy = true);
    try {
      await widget.repository.purchaseDecoration(
        itemId: item.id,
        method: WalletPaymentMethod.points,
        confirmedPrice: '$pricePoints',
      );
      if (!mounted || owner != widget.session.generation) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('已兑换「${item.name}」')));
      await Future.wait([_loadWardrobe(), _shopModel.refresh()]);
      if (!mounted || owner != widget.session.generation) return;
      await _refreshProfile(owner);
    } catch (exception) {
      if (!mounted || owner != widget.session.generation) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(formatUserError(exception, fallback: '兑换装扮失败，请稍后重试')),
        ),
      );
    } finally {
      if (mounted && owner == widget.session.generation) {
        setState(() => _busy = false);
      }
    }
  }

  Future<void> _toggleEquip(WardrobeItem entry) async {
    if (_busy || !widget.session.isLoggedIn || !_wardrobe.contains(entry)) {
      return;
    }
    final owner = _generation;
    setState(() => _busy = true);
    try {
      if (entry.equipped) {
        await widget.repository.unequipDecoration(entry.item.kind);
      } else {
        await widget.repository.equipDecoration(entry.item.id);
      }
      if (!mounted || owner != _generation) return;
      await _loadWardrobe();
      if (!mounted || owner != widget.session.generation) return;
      await _refreshProfile(owner);
    } catch (exception) {
      if (!mounted || owner != _generation) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(formatUserError(exception, fallback: '操作失败，请稍后重试')),
        ),
      );
    } finally {
      if (mounted && owner == _generation) setState(() => _busy = false);
    }
  }

  Widget _buildPointsBalanceHeader(ThemeData theme, ColorScheme scheme) {
    final rawPoints = (widget.session.profile?.points ?? '').trim();
    final pointsText = rawPoints.isEmpty ? '0' : rawPoints;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(18),
          boxShadow: AppTheme.cardShadowOf(scheme),
        ),
        child: Card(
          shape: AppTheme.cardShapeOf(scheme, radius: 18),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: Row(
              children: [
                DecoratedBox(
                  decoration: BoxDecoration(
                    color: scheme.secondaryContainer,
                    shape: BoxShape.circle,
                  ),
                  child: SizedBox.square(
                    dimension: 40,
                    child: Icon(
                      Icons.stars_rounded,
                      color: scheme.onSecondaryContainer,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '当前可用积分',
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '$pointsText 积分',
                        key: const ValueKey('decorations-points-balance'),
                        style: theme.textTheme.titleMedium?.copyWith(
                          color: scheme.primary,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
                if (widget.onOpenGrowth != null)
                  FilledButton.tonalIcon(
                    key: const ValueKey('decorations-earn-points-cta'),
                    onPressed: widget.onOpenGrowth,
                    icon: const Icon(Icons.event_available_outlined, size: 18),
                    label: const Text('去签到赚积分'),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildPreview(ColorScheme scheme, DecorationItem item) {
    if (item.kind == DecorationKind.avatarFrame && item.imageUrl.isNotEmpty) {
      return SizedBox.square(
        dimension: 56,
        child: MediaImage(
          source: item.imageUrl,
          cache: widget.images,
          fit: BoxFit.contain,
        ),
      );
    }
    final badgeColor = parseHexColor(item.colorHex, fallback: scheme.primary);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: badgeColor.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        item.titleText.isNotEmpty ? item.titleText : item.name,
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w700,
          color: badgeColor,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('个性装扮'),
          bottom: const TabBar(
            tabs: [
              Tab(text: '装扮商城'),
              Tab(text: '我的衣柜'),
            ],
          ),
        ),
        body: Column(
          children: [
            if (widget.session.isLoggedIn || widget.demo)
              _buildPointsBalanceHeader(theme, scheme),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
              child: Row(
                children: [
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(
                      label: const Text('全部'),
                      selected: _kindFilter == null,
                      onSelected: (_) => _setKindFilter(null),
                    ),
                  ),
                  for (final kind in DecorationKind.values)
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: ChoiceChip(
                        label: Text(kind.label),
                        selected: _kindFilter == kind,
                        onSelected: (_) => _setKindFilter(kind),
                      ),
                    ),
                ],
              ),
            ),
            Expanded(
              child: TabBarView(
                children: [
                  _buildShopList(theme, scheme),
                  _buildWardrobeList(theme, scheme),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildShopList(ThemeData theme, ColorScheme scheme) {
    final availablePoints = widget.session.isLoggedIn
        ? parsePointsBalance(widget.session.profile?.points)
        : null;
    return PagedList<DecorationItem>(
      model: _shopModel,
      onRefresh: _refreshShop,
      emptyMessage: '当前暂无在售装扮',
      padding: const EdgeInsets.all(16),
      separatorBuilder: (_, _) => const SizedBox(height: 12),
      skeletonBuilder: (_) =>
          const ProductCardSkeleton(showTrailingPill: true, radius: 18),
      itemBuilder: (context, item) {
        final owned = _wardrobe.where((w) => w.item.id == item.id).firstOrNull;
        final permanentOwned = owned != null && owned.isPermanent;
        final pricePoints = item.pricePoints;
        final priceText = pricePoints != null ? '$pricePoints 积分' : '暂未定价';
        final shortfall =
            !permanentOwned &&
                pricePoints != null &&
                availablePoints != null &&
                availablePoints < pricePoints
            ? pricePoints - availablePoints
            : 0;
        return DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            boxShadow: AppTheme.cardShadowOf(scheme),
          ),
          child: Card(
            shape: AppTheme.cardShapeOf(scheme, radius: 18),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Row(
                children: [
                  _buildPreview(scheme, item),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          item.name,
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        if (item.description.isNotEmpty) ...[
                          const SizedBox(height: 3),
                          Text(
                            item.description,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                        const SizedBox(height: 6),
                        Text(
                          '$priceText · ${item.durationDays == null ? '永久' : '${item.durationDays} 天'}',
                          style: theme.textTheme.labelMedium?.copyWith(
                            color: scheme.primary,
                          ),
                        ),
                        if (shortfall > 0) ...[
                          const SizedBox(height: 4),
                          Text(
                            '还差 $shortfall 积分',
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: scheme.error,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(width: 10),
                  FilledButton.tonal(
                    onPressed: _busy || permanentOwned || pricePoints == null
                        ? null
                        : () => _buyItem(item),
                    child: Text(
                      permanentOwned ? '已拥有' : (owned != null ? '续费' : '兑换'),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildWardrobeList(ThemeData theme, ColorScheme scheme) {
    if (!widget.session.isLoggedIn) {
      return StatePanel(
        message: widget.demo ? '离线演示不包含个人衣柜' : '登录后查看和穿戴已拥有的装扮',
        icon: Icons.checkroom_outlined,
        actionLabel: '登录',
        action: widget.demo ? null : widget.onLogin,
      );
    }
    if (_wardrobeLoading) {
      return ShimmerSweep(
        child: ListView.separated(
          physics: const NeverScrollableScrollPhysics(),
          padding: const EdgeInsets.all(16),
          itemCount: 4,
          separatorBuilder: (_, _) => const SizedBox(height: 12),
          itemBuilder: (_, _) =>
              const ProductCardSkeleton(showTrailingPill: true, radius: 18),
        ),
      );
    }
    if (_wardrobeError != null) {
      return StatePanel(message: _wardrobeError!, action: _refreshWardrobe);
    }
    final filtered = _wardrobe
        .where((w) => _kindFilter == null || w.item.kind == _kindFilter)
        .toList(growable: false);
    if (filtered.isEmpty) {
      return RefreshIndicator(
        onRefresh: _refreshWardrobe,
        child: LayoutBuilder(
          builder: (context, constraints) => SingleChildScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: constraints.maxHeight),
              child: const StatePanel(message: '衣柜中还没有这类装扮'),
            ),
          ),
        ),
      );
    }
    return RefreshIndicator(
      onRefresh: _refreshWardrobe,
      child: ListView.builder(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(16),
        itemCount: filtered.length,
        itemBuilder: (_, index) {
          final entry = filtered[index];
          return Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Card(
              shape: AppTheme.cardShapeOf(scheme, radius: 18),
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Row(
                  children: [
                    _buildPreview(scheme, entry.item),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            entry.item.name,
                            style: theme.textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            entry.isPermanent
                                ? '永久有效'
                                : '${entry.active ? '到期时间' : '已过期'}：${entry.expiresAt}',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (entry.active || entry.equipped)
                      FilledButton.tonal(
                        onPressed: _busy ? null : () => _toggleEquip(entry),
                        child: Text(entry.equipped ? '卸下' : '佩戴'),
                      ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

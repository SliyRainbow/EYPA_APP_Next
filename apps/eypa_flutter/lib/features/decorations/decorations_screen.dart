import 'dart:async';
import 'package:flutter/material.dart';
import '../../core/auth/session.dart';
import '../../core/media/media_image_cache.dart';
import '../../core/utils/color_utils.dart';
import '../../design_system/app_theme.dart';
import '../../design_system/components/media_image.dart';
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
    this.demo = false,
  });

  final UserCenterRepository repository;
  final ProfileRepository profiles;
  final Session session;
  final MediaImageCache images;
  final VoidCallback onLogin;
  final bool demo;

  @override
  State<DecorationsScreen> createState() => _DecorationsScreenState();
}

class _DecorationsScreenState extends State<DecorationsScreen> {
  DecorationKind? _kindFilter;
  List<DecorationItem> _shopItems = const [];
  List<WardrobeItem> _wardrobe = const [];
  bool _loading = true;
  bool _busy = false;
  String? _error;
  late int _generation;

  @override
  void initState() {
    super.initState();
    _generation = widget.session.generation;
    widget.session.addListener(_onSessionChanged);
    unawaited(_load());
  }

  @override
  void dispose() {
    widget.session.removeListener(_onSessionChanged);
    super.dispose();
  }

  void _onSessionChanged() {
    if (_generation == widget.session.generation) return;
    _generation = widget.session.generation;
    _busy = false;
    _wardrobe = const [];
    unawaited(_load());
  }

  Future<void> _load() async {
    final owner = widget.session.generation;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final shopFuture = widget.repository.decorationShop(1, kind: _kindFilter);
      final wardrobeFuture = widget.session.isLoggedIn && !widget.demo
          ? widget.repository.myWardrobe()
          : Future.value(const <WardrobeItem>[]);
      final results = await Future.wait<Object>([shopFuture, wardrobeFuture]);
      if (!mounted || owner != widget.session.generation) return;
      setState(() {
        _shopItems = (results[0] as dynamic).items as List<DecorationItem>;
        _wardrobe = results[1] as List<WardrobeItem>;
        _loading = false;
      });
    } catch (exception) {
      if (!mounted || owner != widget.session.generation) return;
      setState(() {
        _error = exception.toString();
        _loading = false;
      });
    }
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
    final owner = _generation;
    final methods = <WalletPaymentMethod>[
      if (item.pricePoints != null) WalletPaymentMethod.points,
      if (item.priceAmount != null) WalletPaymentMethod.balance,
    ];
    if (methods.isEmpty) return;

    var selected = methods.first;
    final confirmed = await showDialog<WalletPaymentMethod>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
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
              const SizedBox(height: 12),
              if (methods.length > 1)
                SegmentedButton<WalletPaymentMethod>(
                  segments: [
                    for (final m in methods)
                      ButtonSegment(
                        value: m,
                        label: Text(
                          m == WalletPaymentMethod.points
                              ? '${item.pricePoints} 积分'
                              : '¥${item.priceAmount}',
                        ),
                      ),
                  ],
                  selected: {selected},
                  onSelectionChanged: (s) =>
                      setDialogState(() => selected = s.first),
                )
              else
                Text(
                  '价格：${selected == WalletPaymentMethod.points ? '${item.pricePoints} 积分' : '¥${item.priceAmount}'}',
                ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, selected),
              child: const Text('确认兑换'),
            ),
          ],
        ),
      ),
    );
    if (confirmed == null || !mounted || owner != widget.session.generation) {
      return;
    }
    setState(() => _busy = true);
    try {
      final price = confirmed == WalletPaymentMethod.points
          ? '${item.pricePoints}'
          : '${item.priceAmount}';
      await widget.repository.purchaseDecoration(
        itemId: item.id,
        method: confirmed,
        confirmedPrice: price,
      );
      if (!mounted || owner != widget.session.generation) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('已兑换「${item.name}」')));
      await _load();
      if (!mounted || owner != _generation) return;
      try {
        await widget.profiles.getMyProfile();
      } catch (_) {}
    } catch (exception) {
      if (!mounted || owner != widget.session.generation) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(exception.toString())));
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
      await _load();
      if (!mounted || owner != _generation) return;
      try {
        await widget.profiles.getMyProfile();
      } catch (_) {}
    } catch (exception) {
      if (!mounted || owner != _generation) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(exception.toString())));
    } finally {
      if (mounted && owner == _generation) setState(() => _busy = false);
    }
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
                      onSelected: (_) {
                        setState(() => _kindFilter = null);
                        unawaited(_load());
                      },
                    ),
                  ),
                  for (final kind in DecorationKind.values)
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: ChoiceChip(
                        label: Text(kind.label),
                        selected: _kindFilter == kind,
                        onSelected: (_) {
                          setState(() => _kindFilter = kind);
                          unawaited(_load());
                        },
                      ),
                    ),
                ],
              ),
            ),
            Expanded(
              child: _loading
                  ? ShimmerSweep(
                      child: ListView.separated(
                        physics: const NeverScrollableScrollPhysics(),
                        padding: const EdgeInsets.all(16),
                        itemCount: 4,
                        separatorBuilder: (_, _) => const SizedBox(height: 12),
                        itemBuilder: (_, _) => const ProductCardSkeleton(
                          showTrailingPill: true,
                          radius: 18,
                        ),
                      ),
                    )
                  : _error != null
                  ? StatePanel(message: _error!, action: _load)
                  : TabBarView(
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
    if (_shopItems.isEmpty) {
      return const StatePanel(message: '当前暂无在售装扮');
    }
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView.builder(
        padding: const EdgeInsets.all(16),
        itemCount: _shopItems.length,
        itemBuilder: (_, index) {
          final item = _shopItems[index];
          final owned = _wardrobe
              .where((w) => w.item.id == item.id)
              .firstOrNull;
          final permanentOwned = owned != null && owned.isPermanent;
          final priceLabels = <String>[
            if (item.pricePoints != null) '${item.pricePoints} 积分',
            if (item.priceAmount != null) '¥${item.priceAmount}',
          ];
          return Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: DecoratedBox(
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
                              '${priceLabels.join(' / ')} · ${item.durationDays == null ? '永久' : '${item.durationDays} 天'}',
                              style: theme.textTheme.labelMedium?.copyWith(
                                color: scheme.primary,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 10),
                      FilledButton.tonal(
                        onPressed: _busy || permanentOwned
                            ? null
                            : () => _buyItem(item),
                        child: Text(
                          permanentOwned
                              ? '已拥有'
                              : (owned != null ? '续费' : '兑换'),
                        ),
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
    final filtered = _wardrobe
        .where((w) => _kindFilter == null || w.item.kind == _kindFilter)
        .toList(growable: false);
    if (filtered.isEmpty) {
      return const StatePanel(message: '衣柜中还没有这类装扮');
    }
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView.builder(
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

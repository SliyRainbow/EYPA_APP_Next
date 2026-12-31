import 'dart:async';
import 'package:flutter/material.dart';
import '../../core/auth/session.dart';
import '../../core/auth/session_view_model.dart';
import '../../core/media/media_image_cache.dart';
import '../../core/utils/error_formatter.dart';
import '../../design_system/app_theme.dart';
import '../../design_system/components/discard_changes_dialog.dart';
import '../../design_system/components/media_image.dart';
import '../../design_system/components/shimmer_skeleton.dart';
import '../../design_system/components/state_panel.dart';
import '../../domain/models/commerce.dart';
import '../../domain/repositories/commerce_repository.dart';
import '../../platform/images/image_picker_service.dart';
import 'after_sale_evidence_picker.dart';

class AfterSaleDetailViewModel extends SessionViewModel {
  AfterSaleDetailViewModel(
    this.repository,
    this.afterSaleId,
    super.session, {
    this.demo = false,
  }) {
    if (demo || isLoggedIn) {
      unawaited(load());
    } else {
      onIdentityChanged();
    }
  }

  final CommerceRepository repository;
  final int afterSaleId;
  final bool demo;

  AfterSaleDetail? detail;
  bool loading = false;
  bool busy = false;
  bool invalid = false;
  String? error;

  AfterSaleClaim? get claim => detail?.claim;

  @override
  void onIdentityChanged() {
    if (demo) return;
    invalid = true;
    detail = null;
    loading = false;
    busy = false;
    error = '登录状态已改变，请返回售后列表';
  }

  Future<void> load() async {
    if (disposed || invalid || (!demo && !isLoggedIn) || loading || busy) {
      return;
    }
    final token = revision;
    loading = true;
    error = null;
    notifyListeners();
    try {
      final result = await repository.afterSaleDetail(afterSaleId);
      if (token == revision) detail = result;
    } catch (e) {
      if (token == revision) {
        error = formatUserError(e, fallback: '加载售后详情失败，请稍后重试');
      }
    } finally {
      if (token == revision) {
        loading = false;
        notifyListeners();
      }
    }
  }

  Future<String?> withdraw() async {
    final current = claim;
    if (disposed ||
        invalid ||
        busy ||
        loading ||
        current == null ||
        !current.status.canWithdraw) {
      return null;
    }
    final token = revision;
    busy = true;
    notifyListeners();
    try {
      await repository.withdrawAfterSale(afterSaleId);
      if (token != revision) return null;
      detail = await repository.afterSaleDetail(afterSaleId);
      return '已撤回售后申请';
    } catch (e) {
      if (token == revision) {
        return formatUserError(e, fallback: '撤回售后申请失败，请稍后重试');
      }
      return null;
    } finally {
      if (token == revision) {
        busy = false;
        notifyListeners();
      }
    }
  }

  Future<String?> shipReturn({
    required String carrier,
    required String trackingNo,
  }) async {
    final current = claim;
    if (disposed ||
        invalid ||
        busy ||
        loading ||
        current == null ||
        !current.status.canShipReturn) {
      return null;
    }
    final token = revision;
    busy = true;
    notifyListeners();
    try {
      await repository.shipAfterSaleReturn(
        afterSaleId,
        carrier: carrier,
        trackingNo: trackingNo,
      );
      if (token != revision) return null;
      detail = await repository.afterSaleDetail(afterSaleId);
      return '已提交退货物流单号';
    } catch (e) {
      if (token == revision) {
        return formatUserError(e, fallback: '提交退货物流失败，请稍后重试');
      }
      return null;
    } finally {
      if (token == revision) {
        busy = false;
        notifyListeners();
      }
    }
  }

  Future<String?> escalate({
    String? rebuttalNote,
    List<int> evidenceAssetIds = const [],
  }) async {
    final current = claim;
    if (disposed ||
        invalid ||
        busy ||
        loading ||
        current == null ||
        !current.status.canEscalate) {
      return null;
    }
    final token = revision;
    busy = true;
    notifyListeners();
    try {
      await repository.escalateAfterSale(
        afterSaleId,
        rebuttalNote: rebuttalNote,
        evidenceAssetIds: evidenceAssetIds,
      );
      if (token != revision) return null;
      detail = await repository.afterSaleDetail(afterSaleId);
      return '已提交平台介入申诉';
    } catch (e) {
      if (token == revision) {
        return formatUserError(e, fallback: '提交平台介入失败，请稍后重试');
      }
      return null;
    } finally {
      if (token == revision) {
        busy = false;
        notifyListeners();
      }
    }
  }
}

class AfterSaleDetailScreen extends StatefulWidget {
  const AfterSaleDetailScreen({
    super.key,
    required this.repository,
    required this.afterSaleId,
    required this.session,
    required this.images,
    required this.imagePicker,
    required this.onGallery,
    this.onContactShop,
    this.demo = false,
  });

  final CommerceRepository repository;
  final int afterSaleId;
  final Session session;
  final MediaImageCache images;
  final ImagePickerService imagePicker;
  final void Function(List<String> sources, int initialIndex) onGallery;
  final FutureOr<void> Function(ShopContactTarget target)? onContactShop;
  final bool demo;

  @override
  State<AfterSaleDetailScreen> createState() => _AfterSaleDetailScreenState();
}

class _AfterSaleDetailScreenState extends State<AfterSaleDetailScreen> {
  late final AfterSaleDetailViewModel _model;
  bool _contactingShop = false;

  @override
  void initState() {
    super.initState();
    _model = AfterSaleDetailViewModel(
      widget.repository,
      widget.afterSaleId,
      widget.session,
      demo: widget.demo,
    )..addListener(_onChanged);
  }

  void _onChanged() => setState(() {});

  @override
  void dispose() {
    _model.dispose();
    super.dispose();
  }

  void _showSnack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _contactShop(AfterSaleClaim claim) async {
    final callback = widget.onContactShop;
    if (callback == null || _contactingShop || claim.merchantId <= 0) return;
    if (widget.demo) {
      _showSnack('离线演示不执行账号操作');
      return;
    }
    if (!widget.session.isLoggedIn) {
      _showSnack('请先登录');
      return;
    }
    final generation = widget.session.generation;
    setState(() => _contactingShop = true);
    try {
      final target = await widget.repository.shopContact(
        claim.merchantId,
        orderId: claim.orderId > 0 ? claim.orderId : null,
      );
      if (!mounted || generation != widget.session.generation) return;
      if (target == null) {
        _showSnack('暂无法联系该店铺');
        return;
      }
      if (widget.session.profile?.id == target.userId) {
        _showSnack('不能联系自己的店铺');
        return;
      }
      await callback(target);
    } catch (exception) {
      if (!mounted || generation != widget.session.generation) return;
      _showSnack(formatUserError(exception, fallback: '联系店铺失败，请稍后重试'));
    } finally {
      if (mounted) setState(() => _contactingShop = false);
    }
  }

  Future<void> _confirmWithdraw() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('撤回售后申请'),
        content: const Text('确定要撤回当前的售后申请吗？撤回后若仍在售后期限内可重新发起。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('确认撤回'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    final msg = await _model.withdraw();
    if (msg != null) _showSnack(msg);
  }

  Future<void> _openReturnShipmentSheet() async {
    final result =
        await showModalBottomSheet<({String carrier, String trackingNo})>(
          context: context,
          isScrollControlled: true,
          useSafeArea: true,
          showDragHandle: true,
          builder: (_) => const _ReturnShipmentSheet(),
        );
    if (result == null) return;
    final msg = await _model.shipReturn(
      carrier: result.carrier,
      trackingNo: result.trackingNo,
    );
    if (msg != null) _showSnack(msg);
  }

  Future<void> _openEscalateSheet() async {
    final result =
        await showModalBottomSheet<
          ({String rebuttalNote, List<int> evidenceAssetIds})
        >(
          context: context,
          isScrollControlled: true,
          useSafeArea: true,
          showDragHandle: true,
          builder: (_) => _EscalateRebuttalSheet(
            repository: widget.repository,
            imagePicker: widget.imagePicker,
            images: widget.images,
          ),
        );
    if (result == null) return;
    final msg = await _model.escalate(
      rebuttalNote: result.rebuttalNote,
      evidenceAssetIds: result.evidenceAssetIds,
    );
    if (msg != null) _showSnack(msg);
  }

  Color _statusColor(AfterSaleStatus status, ColorScheme scheme) =>
      switch (status) {
        AfterSaleStatus.rejected => scheme.error,
        AfterSaleStatus.escalated => scheme.tertiary,
        AfterSaleStatus.refunded => Colors.green.shade700,
        AfterSaleStatus.withdrawn ||
        AfterSaleStatus.closed => scheme.onSurfaceVariant,
        _ => scheme.primary,
      };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final detail = _model.detail;
    final claim = detail?.claim;

    return Scaffold(
      appBar: AppBar(title: const Text('售后详情')),
      body: _model.loading
          ? Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 760),
                child: ShimmerSweep(
                  child: ListView(
                    physics: const NeverScrollableScrollPhysics(),
                    padding: const EdgeInsets.all(20),
                    children: const [
                      DetailSectionSkeleton(lineCount: 2),
                      SizedBox(height: 14),
                      DetailSectionSkeleton(lineCount: 3, showDivider: true),
                      SizedBox(height: 14),
                      DetailSectionSkeleton(lineCount: 4, showDivider: true),
                    ],
                  ),
                ),
              ),
            )
          : _model.error != null || detail == null || claim == null
          ? StatePanel(
              message: _model.error ?? '无法加载售后详情',
              action: _model.invalid ? null : _model.load,
            )
          : Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 760),
                child: RefreshIndicator(
                  onRefresh: _model.load,
                  child: ListView(
                    padding: const EdgeInsets.all(20),
                    children: [
                      _StatusHeaderCard(
                        claim: claim,
                        statusColor: _statusColor(claim.status, scheme),
                      ),
                      const SizedBox(height: 14),
                      _SummaryCard(claim: claim, refunds: detail.refunds),
                      if (claim.hasReturnAddress ||
                          claim.hasReturnShipment) ...[
                        const SizedBox(height: 14),
                        _ReturnInfoCard(claim: claim),
                      ],
                      const SizedBox(height: 14),
                      _TimelineCard(
                        events: detail.events,
                        images: widget.images,
                        onGallery: widget.onGallery,
                      ),
                      const SizedBox(height: 20),
                      Wrap(
                        spacing: 10,
                        runSpacing: 10,
                        alignment: WrapAlignment.end,
                        children: [
                          if (widget.onContactShop != null &&
                              claim.merchantId > 0)
                            OutlinedButton.icon(
                              key: ValueKey(
                                'after-sale-detail-contact-shop-${claim.id}',
                              ),
                              onPressed: _model.busy || _contactingShop
                                  ? null
                                  : () => _contactShop(claim),
                              icon: _contactingShop
                                  ? const SizedBox.square(
                                      dimension: 16,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                      ),
                                    )
                                  : const Icon(
                                      Icons.chat_bubble_outline,
                                      size: 18,
                                    ),
                              label: const Text('联系店铺'),
                            ),
                          if (claim.status.canWithdraw)
                            OutlinedButton(
                              onPressed: _model.busy ? null : _confirmWithdraw,
                              child: const Text('撤回申请'),
                            ),
                          if (claim.status.canShipReturn)
                            FilledButton(
                              onPressed: _model.busy
                                  ? null
                                  : _openReturnShipmentSheet,
                              child: const Text('填写退货单号'),
                            ),
                          if (claim.status.canEscalate)
                            FilledButton(
                              onPressed: _model.busy
                                  ? null
                                  : _openEscalateSheet,
                              child: const Text('申请平台介入'),
                            ),
                        ],
                      ),
                      const SizedBox(height: 24),
                    ],
                  ),
                ),
              ),
            ),
    );
  }
}

class _StatusHeaderCard extends StatelessWidget {
  const _StatusHeaderCard({required this.claim, required this.statusColor});

  final AfterSaleClaim claim;
  final Color statusColor;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Card(
      shape: AppTheme.cardShapeOf(scheme, radius: 18),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    claim.status.label,
                    style: theme.textTheme.titleLarge?.copyWith(
                      color: statusColor,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                Chip(
                  visualDensity: VisualDensity.compact,
                  label: Text(claim.type.label),
                ),
              ],
            ),
            if (claim.dueAt.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(
                '处理截止：${claim.dueAt}',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ],
            if (claim.resolutionNote.isNotEmpty) ...[
              const SizedBox(height: 10),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: statusColor.withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  '处理说明：${claim.resolutionNote}',
                  style: theme.textTheme.bodyMedium,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _SummaryCard extends StatelessWidget {
  const _SummaryCard({required this.claim, required this.refunds});

  final AfterSaleClaim claim;
  final List<AfterSaleRefund> refunds;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Card(
      shape: AppTheme.cardShapeOf(scheme, radius: 18),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('售后信息', style: theme.textTheme.titleMedium),
            const Divider(height: 18),
            Text('店铺：${claim.merchantName}'),
            const SizedBox(height: 4),
            Text('订单号：${claim.orderNo}'),
            const SizedBox(height: 4),
            Text(
              '退款金额：${claim.refundSummary}',
              style: theme.textTheme.titleSmall?.copyWith(
                color: scheme.primary,
                fontWeight: FontWeight.w700,
              ),
            ),
            if (claim.reason.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text('申请原因：${claim.reason}'),
            ],
            if (claim.createdAt.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(
                '申请时间：${claim.createdAt}',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ],
            if (refunds.isNotEmpty) ...[
              const Divider(height: 20),
              Text('退款记录', style: theme.textTheme.titleSmall),
              const SizedBox(height: 6),
              for (final refund in refunds)
                Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '单号 ${refund.refundNo} · ${refund.status.label}${refund.amount != null ? ' · ¥${refund.amount}' : ''}${refund.points != null && refund.points! > 0 ? ' · ${refund.points} 积分' : ''}',
                        style: theme.textTheme.bodySmall,
                      ),
                      if (refund.failureReason.trim().isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 2),
                          child: Text(
                            '失败原因：${refund.failureReason.trim()}',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: scheme.error,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }
}

class _ReturnInfoCard extends StatelessWidget {
  const _ReturnInfoCard({required this.claim});

  final AfterSaleClaim claim;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Card(
      shape: AppTheme.cardShapeOf(scheme, radius: 18),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('退货物流', style: theme.textTheme.titleMedium),
            const Divider(height: 18),
            if (claim.hasReturnAddress) ...[
              Text(
                '收件人：${claim.returnReceiverName} ${claim.returnReceiverPhone}',
                style: theme.textTheme.titleSmall,
              ),
              const SizedBox(height: 4),
              Text('退货地址：${claim.returnReceiverAddress}'),
            ],
            if (claim.hasReturnShipment) ...[
              if (claim.hasReturnAddress) const Divider(height: 18),
              Text('已寄回物流：${claim.returnCarrier} ${claim.returnTrackingNo}'),
              if (claim.returnShippedAt.isNotEmpty)
                Text(
                  '寄出时间：${claim.returnShippedAt}',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }
}

class _TimelineCard extends StatelessWidget {
  const _TimelineCard({
    required this.events,
    required this.images,
    required this.onGallery,
  });

  final List<AfterSaleEvent> events;
  final MediaImageCache images;
  final void Function(List<String> sources, int initialIndex) onGallery;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Card(
      shape: AppTheme.cardShapeOf(scheme, radius: 18),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('协商与处理记录', style: theme.textTheme.titleMedium),
            const Divider(height: 18),
            if (events.isEmpty)
              Text(
                '暂无流转记录',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              )
            else
              for (var i = 0; i < events.length; i++)
                _TimelineEventRow(
                  event: events[i],
                  isLast: i == events.length - 1,
                  images: images,
                  onGallery: onGallery,
                ),
          ],
        ),
      ),
    );
  }
}

class _TimelineEventRow extends StatelessWidget {
  const _TimelineEventRow({
    required this.event,
    required this.isLast,
    required this.images,
    required this.onGallery,
  });

  final AfterSaleEvent event;
  final bool isLast;
  final MediaImageCache images;
  final void Function(List<String> sources, int initialIndex) onGallery;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final evidenceUrls = [for (final e in event.evidences) e.url];

    return Padding(
      padding: EdgeInsets.only(bottom: isLast ? 0 : 16),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Column(
            children: [
              Container(
                width: 10,
                height: 10,
                margin: const EdgeInsets.only(top: 5),
                decoration: BoxDecoration(
                  color: scheme.primary,
                  shape: BoxShape.circle,
                ),
              ),
              if (!isLast)
                Container(
                  width: 2,
                  height: 40,
                  margin: const EdgeInsets.only(top: 4),
                  color: scheme.outlineVariant,
                ),
            ],
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: scheme.secondaryContainer,
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        event.actor.label,
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: scheme.onSecondaryContainer,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    Text(
                      event.toStatus.label,
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    if (event.createdAt.isNotEmpty)
                      Text(
                        event.createdAt,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                  ],
                ),
                if (event.note.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Text(event.note),
                ],
                if (event.evidences.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (var idx = 0; idx < event.evidences.length; idx++)
                        InkWell(
                          borderRadius: BorderRadius.circular(10),
                          onTap: () => onGallery(evidenceUrls, idx),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(10),
                            child: SizedBox(
                              width: 76,
                              height: 76,
                              child: MediaImage(
                                source: event.evidences[idx].url,
                                cache: images,
                                fit: BoxFit.cover,
                                decodeWidth: 240,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ReturnShipmentSheet extends StatefulWidget {
  const _ReturnShipmentSheet();

  @override
  State<_ReturnShipmentSheet> createState() => _ReturnShipmentSheetState();
}

class _ReturnShipmentSheetState extends State<_ReturnShipmentSheet> {
  final _carrierController = TextEditingController();
  final _trackingController = TextEditingController();
  bool _dirty = false;
  bool _allowPop = false;
  bool _confirmingDiscard = false;
  String? _validationError;

  bool get _isDirty =>
      _carrierController.text.trim().isNotEmpty ||
      _trackingController.text.trim().isNotEmpty;

  void _syncDirty() {
    final next = _isDirty;
    if (next != _dirty && mounted) {
      setState(() => _dirty = next);
    }
  }

  Future<void> _confirmDiscard() async {
    if (_confirmingDiscard || !mounted) return;
    _confirmingDiscard = true;
    try {
      final discard = await showDiscardChangesDialog(context);
      if (discard && mounted) {
        setState(() => _allowPop = true);
        Navigator.of(context).pop();
      }
    } finally {
      _confirmingDiscard = false;
    }
  }

  @override
  void initState() {
    super.initState();
    _carrierController.addListener(_syncDirty);
    _trackingController.addListener(_syncDirty);
  }

  @override
  void dispose() {
    _carrierController.removeListener(_syncDirty);
    _trackingController.removeListener(_syncDirty);
    _carrierController.dispose();
    _trackingController.dispose();
    super.dispose();
  }

  void _submit() {
    final carrier = _carrierController.text.trim();
    final trackingNo = _trackingController.text.trim();
    if (carrier.isEmpty || trackingNo.isEmpty) {
      setState(() => _validationError = '请完整填写物流公司与运单号');
      return;
    }
    Navigator.of(context).pop((carrier: carrier, trackingNo: trackingNo));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    return PopScope(
      canPop: _allowPop || !_isDirty,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        if (_isDirty) {
          _confirmDiscard();
        }
      },
      child: Padding(
        padding: EdgeInsets.fromLTRB(20, 8, 20, 20 + bottomInset),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('填写退货物流', style: theme.textTheme.titleMedium),
            const SizedBox(height: 14),
            TextField(
              controller: _carrierController,
              maxLength: 40,
              decoration: const InputDecoration(
                labelText: '物流公司',
                hintText: '如：顺丰速运、中通快递',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _trackingController,
              maxLength: 60,
              decoration: const InputDecoration(
                labelText: '运单号',
                hintText: '请输入退货运单号',
                border: OutlineInputBorder(),
              ),
            ),
            if (_validationError != null) ...[
              const SizedBox(height: 6),
              Text(
                _validationError!,
                style: TextStyle(color: theme.colorScheme.error),
              ),
            ],
            const SizedBox(height: 16),
            FilledButton(onPressed: _submit, child: const Text('提交退货单号')),
          ],
        ),
      ),
    );
  }
}

class _EscalateRebuttalSheet extends StatefulWidget {
  const _EscalateRebuttalSheet({
    required this.repository,
    required this.imagePicker,
    required this.images,
  });

  final CommerceRepository repository;
  final ImagePickerService imagePicker;
  final MediaImageCache images;

  @override
  State<_EscalateRebuttalSheet> createState() => _EscalateRebuttalSheetState();
}

class _EscalateRebuttalSheetState extends State<_EscalateRebuttalSheet> {
  final _noteController = TextEditingController();
  final List<UploadedEvidenceDraft> _evidences = [];
  bool _uploading = false;
  bool _dirty = false;
  bool _allowPop = false;
  bool _confirmingDiscard = false;
  String? _error;

  bool get _isDirty =>
      _noteController.text.trim().isNotEmpty || _evidences.isNotEmpty;

  void _syncDirty() {
    final next = _isDirty;
    if (next != _dirty && mounted) {
      setState(() => _dirty = next);
    }
  }

  Future<void> _confirmDiscard() async {
    if (_confirmingDiscard || !mounted) return;
    _confirmingDiscard = true;
    try {
      final discard = await showDiscardChangesDialog(context);
      if (discard && mounted) {
        setState(() => _allowPop = true);
        Navigator.of(context).pop();
      }
    } finally {
      _confirmingDiscard = false;
    }
  }

  @override
  void initState() {
    super.initState();
    _noteController.addListener(_syncDirty);
  }

  @override
  void dispose() {
    _noteController.removeListener(_syncDirty);
    _noteController.dispose();
    super.dispose();
  }

  Future<void> _addPhoto() async {
    if (_uploading || _evidences.length >= 6) return;
    setState(() {
      _uploading = true;
      _error = null;
    });
    try {
      final picked = await widget.imagePicker.pickEvidenceImage();
      if (!mounted || picked == null) return;
      final uploaded = await widget.repository.uploadAfterSaleEvidence(picked);
      if (!mounted) return;
      setState(() {
        _evidences.add(
          UploadedEvidenceDraft(evidence: uploaded, previewBytes: picked.bytes),
        );
      });
    } catch (e) {
      if (mounted) {
        setState(() => _error = formatUserError(e, fallback: '上传凭证失败，请稍后重试'));
      }
    } finally {
      if (mounted) setState(() => _uploading = false);
    }
  }

  void _removePhoto(int index) {
    if (_uploading || index < 0 || index >= _evidences.length) return;
    setState(() => _evidences.removeAt(index));
  }

  void _submit() {
    if (_uploading) return;
    Navigator.of(context).pop((
      rebuttalNote: _noteController.text.trim(),
      evidenceAssetIds: [for (final item in _evidences) item.evidence.assetId],
    ));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    return PopScope(
      canPop: _allowPop || (!_isDirty && !_uploading),
      onPopInvokedWithResult: (didPop, _) {
        if (didPop || _uploading) return;
        if (_isDirty) {
          _confirmDiscard();
        }
      },
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(20, 8, 20, 20 + bottomInset),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('申请平台介入', style: theme.textTheme.titleMedium),
            const SizedBox(height: 6),
            Text(
              '可补充申诉说明与私有凭证图片，供平台客服结合双方记录进行裁定。',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 14),
            TextField(
              controller: _noteController,
              enabled: !_uploading,
              minLines: 3,
              maxLines: 5,
              maxLength: 500,
              decoration: const InputDecoration(
                labelText: '申诉说明（选填）',
                hintText: '补充说明商品损坏细节、沟通记录或反驳理由…',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            AfterSaleEvidencePicker(
              items: _evidences,
              uploading: _uploading,
              enabled: !_uploading,
              images: widget.images,
              onAdd: _addPhoto,
              onRemove: _removePhoto,
            ),
            if (_error != null) ...[
              const SizedBox(height: 8),
              Text(_error!, style: TextStyle(color: theme.colorScheme.error)),
            ],
            const SizedBox(height: 18),
            FilledButton(
              onPressed: _uploading ? null : _submit,
              child: const Text('确认提交平台介入'),
            ),
          ],
        ),
      ),
    );
  }
}

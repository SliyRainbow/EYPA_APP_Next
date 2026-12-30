import 'package:flutter/material.dart';
import '../../core/auth/session.dart';
import '../../core/auth/session_view_model.dart';
import '../../core/media/media_image_cache.dart';
import '../../core/utils/error_formatter.dart';
import '../../core/utils/formatters.dart';
import '../../design_system/app_theme.dart';
import '../../design_system/components/state_panel.dart';
import '../../domain/models/commerce.dart';
import '../../domain/repositories/commerce_repository.dart';
import '../../platform/images/image_picker_service.dart';
import 'after_sale_evidence_picker.dart';

class AfterSaleApplyViewModel extends SessionViewModel {
  AfterSaleApplyViewModel(
    this.repository,
    this.order,
    super.session, {
    required this.imagePicker,
    this.demo = false,
  }) {
    _type = order.canReturnAndRefund
        ? AfterSaleType.returnAndRefund
        : AfterSaleType.refundOnly;
    if (!demo && !isLoggedIn) {
      onIdentityChanged();
    }
  }

  static const int maxReasonLength = 500;
  static const int maxEvidenceCount = 6;

  final CommerceRepository repository;
  final ShopOrder order;
  final ImagePickerService imagePicker;
  final bool demo;

  late AfterSaleType _type;
  AfterSaleType get type => _type;

  final List<UploadedEvidenceDraft> _evidences = [];
  List<UploadedEvidenceDraft> get evidences => List.unmodifiable(_evidences);

  bool uploading = false;
  bool submitting = false;
  bool invalid = false;
  String? error;

  @override
  void onIdentityChanged() {
    if (demo) return;
    invalid = true;
    uploading = false;
    submitting = false;
    error = '登录状态已改变，请返回重试';
  }

  void selectType(AfterSaleType next) {
    if (next == AfterSaleType.returnAndRefund && !order.canReturnAndRefund) {
      return;
    }
    if (_type == next) return;
    _type = next;
    notifyListeners();
  }

  Future<String?> pickAndUploadEvidence() async {
    if (disposed || invalid || uploading || submitting) return null;
    if (_evidences.length >= maxEvidenceCount) {
      return '单次最多上传 $maxEvidenceCount 张凭证图片';
    }
    final token = revision;
    uploading = true;
    error = null;
    notifyListeners();
    try {
      final picked = await imagePicker.pickEvidenceImage();
      if (token != revision || picked == null) return null;
      final uploaded = await repository.uploadAfterSaleEvidence(picked);
      if (token != revision) return null;
      _evidences.add(
        UploadedEvidenceDraft(evidence: uploaded, previewBytes: picked.bytes),
      );
      return null;
    } catch (e) {
      if (token == revision) {
        return formatUserError(e, fallback: '上传凭证失败，请稍后重试');
      }
      return null;
    } finally {
      if (token == revision) {
        uploading = false;
        notifyListeners();
      }
    }
  }

  void removeEvidenceAt(int index) {
    if (uploading || submitting || index < 0 || index >= _evidences.length) {
      return;
    }
    _evidences.removeAt(index);
    notifyListeners();
  }

  Future<({AfterSaleClaim? claim, String? error})> submit(String reason) async {
    if (disposed || invalid || uploading || submitting) {
      return (claim: null, error: null);
    }
    final trimmed = reason.trim();
    if (trimmed.isEmpty) {
      return (claim: null, error: '请填写申请售后的具体原因');
    }
    if (trimmed.length > maxReasonLength) {
      return (claim: null, error: '售后原因不能超过 $maxReasonLength 字');
    }
    final token = revision;
    submitting = true;
    error = null;
    notifyListeners();
    try {
      final claim = await repository.applyAfterSale(
        orderId: order.id,
        type: _type,
        reason: trimmed,
        evidenceAssetIds: [
          for (final item in _evidences) item.evidence.assetId,
        ],
      );
      if (token != revision) return (claim: null, error: null);
      return (claim: claim, error: null);
    } catch (e) {
      if (token == revision) {
        return (
          claim: null,
          error: formatUserError(e, fallback: '提交售后申请失败，请稍后重试'),
        );
      }
      return (claim: null, error: null);
    } finally {
      if (token == revision) {
        submitting = false;
        notifyListeners();
      }
    }
  }
}

class AfterSaleApplyScreen extends StatefulWidget {
  const AfterSaleApplyScreen({
    super.key,
    required this.repository,
    required this.order,
    required this.session,
    required this.imagePicker,
    this.images,
    this.demo = false,
  });

  final CommerceRepository repository;
  final ShopOrder order;
  final Session session;
  final ImagePickerService imagePicker;
  final MediaImageCache? images;
  final bool demo;

  @override
  State<AfterSaleApplyScreen> createState() => _AfterSaleApplyScreenState();
}

class _AfterSaleApplyScreenState extends State<AfterSaleApplyScreen> {
  late final AfterSaleApplyViewModel _model;
  late final AfterSaleType _initialType;
  final _reasonController = TextEditingController();
  bool _dirty = false;
  bool _allowPop = false;
  bool _confirmingDiscard = false;

  bool get _hasUnsavedChanges =>
      _reasonController.text.trim().isNotEmpty ||
      _model.evidences.isNotEmpty ||
      _model.type != _initialType;

  void _syncDirty() {
    final next = _hasUnsavedChanges;
    if (next != _dirty && mounted) {
      setState(() => _dirty = next);
    }
  }

  Future<void> _confirmDiscard() async {
    if (_confirmingDiscard || !mounted) return;
    _confirmingDiscard = true;
    try {
      final discard = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('放弃售后申请？'),
          content: const Text('已填写的售后原因或上传的凭证尚未提交，离开后将丢失当前内容。'),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('继续填写'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text('放弃'),
            ),
          ],
        ),
      );
      if (discard == true && mounted) {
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
    _model = AfterSaleApplyViewModel(
      widget.repository,
      widget.order,
      widget.session,
      imagePicker: widget.imagePicker,
      demo: widget.demo,
    )..addListener(_onChanged);
    _initialType = _model.type;
    _reasonController.addListener(_syncDirty);
  }

  void _onChanged() => setState(() {
    _dirty = _hasUnsavedChanges;
  });

  @override
  void dispose() {
    _reasonController.removeListener(_syncDirty);
    _model.dispose();
    _reasonController.dispose();
    super.dispose();
  }

  Future<void> _addPhoto() async {
    final msg = await _model.pickAndUploadEvidence();
    if (mounted && msg != null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
    }
  }

  Future<void> _submit() async {
    final result = await _model.submit(_reasonController.text);
    if (!mounted) return;
    if (result.error != null) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(result.error!)));
      return;
    }
    if (result.claim != null) {
      Navigator.of(context).pop<AfterSaleClaim>(result.claim);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final order = widget.order;
    final busy = _model.uploading || _model.submitting;
    final dirty = _hasUnsavedChanges;

    return PopScope(
      canPop: _allowPop || _model.invalid || (!busy && !dirty),
      onPopInvokedWithResult: (didPop, _) {
        if (didPop || busy || _model.invalid) return;
        if (_hasUnsavedChanges) {
          _confirmDiscard();
        }
      },
      child: Scaffold(
        appBar: AppBar(title: const Text('申请售后')),
        body: _model.invalid
            ? StatePanel(message: _model.error ?? '登录状态已改变，请返回')
            : Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 760),
                  child: ListView(
                    padding: const EdgeInsets.all(20),
                    children: [
                      Card(
                        shape: AppTheme.cardShapeOf(scheme, radius: 18),
                        child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                order.merchantName,
                                style: theme.textTheme.titleSmall,
                              ),
                              const SizedBox(height: 4),
                              Text(
                                '订单号：${order.orderNo}',
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: scheme.onSurfaceVariant,
                                ),
                              ),
                              const SizedBox(height: 8),
                              Text(
                                '整单退款金额：${formatDualCurrency(amount: order.totalAmount, points: order.totalPoints)}',
                                style: theme.textTheme.titleSmall?.copyWith(
                                  color: scheme.primary,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 16),
                      Card(
                        shape: AppTheme.cardShapeOf(scheme, radius: 18),
                        child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('售后类型', style: theme.textTheme.titleSmall),
                              const SizedBox(height: 10),
                              Wrap(
                                spacing: 10,
                                runSpacing: 8,
                                children: [
                                  ChoiceChip(
                                    label: Text(AfterSaleType.refundOnly.label),
                                    selected:
                                        _model.type == AfterSaleType.refundOnly,
                                    onSelected: busy
                                        ? null
                                        : (_) => _model.selectType(
                                            AfterSaleType.refundOnly,
                                          ),
                                  ),
                                  ChoiceChip(
                                    label: Text(
                                      AfterSaleType.returnAndRefund.label,
                                    ),
                                    selected:
                                        _model.type ==
                                        AfterSaleType.returnAndRefund,
                                    onSelected:
                                        busy || !order.canReturnAndRefund
                                        ? null
                                        : (_) => _model.selectType(
                                            AfterSaleType.returnAndRefund,
                                          ),
                                  ),
                                ],
                              ),
                              if (!order.canReturnAndRefund) ...[
                                const SizedBox(height: 8),
                                Text(
                                  '订单尚未发货，当前仅支持申请「仅退款」。',
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    color: scheme.onSurfaceVariant,
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 16),
                      Card(
                        shape: AppTheme.cardShapeOf(scheme, radius: 18),
                        child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('售后原因', style: theme.textTheme.titleSmall),
                              const SizedBox(height: 10),
                              TextField(
                                controller: _reasonController,
                                enabled: !busy,
                                minLines: 4,
                                maxLines: 6,
                                maxLength:
                                    AfterSaleApplyViewModel.maxReasonLength,
                                decoration: const InputDecoration(
                                  hintText: '请描述商品破损、缺件或与描述不符的具体情况…',
                                  border: OutlineInputBorder(),
                                ),
                              ),
                              const SizedBox(height: 16),
                              AfterSaleEvidencePicker(
                                items: _model.evidences,
                                uploading: _model.uploading,
                                enabled: !busy,
                                images: widget.images,
                                onAdd: _addPhoto,
                                onRemove: _model.removeEvidenceAt,
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 24),
                      FilledButton(
                        onPressed: busy ? null : _submit,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          child: _model.submitting
                              ? const SizedBox(
                                  width: 20,
                                  height: 20,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              : const Text('提交售后申请'),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
      ),
    );
  }
}

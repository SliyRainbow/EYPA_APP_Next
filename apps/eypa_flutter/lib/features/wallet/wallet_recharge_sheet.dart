import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../core/auth/session.dart';
import '../../core/utils/error_formatter.dart';
import '../../domain/models/commerce.dart';
import '../../domain/repositories/commerce_repository.dart';
import '../../domain/repositories/profile_repository.dart';
import '../../platform/oauth/oauth_launcher.dart';
import '../commerce/online_payment_support.dart';
import '../commerce/payment_channel_selector.dart';

class PendingWalletRecharge {
  const PendingWalletRecharge({required this.payNo, required this.amount});

  final String payNo;
  final String amount;
}

class WalletRechargeSheetOutcome {
  const WalletRechargeSheetOutcome({
    this.completedResult,
    this.pendingRecharge,
  });

  final WalletRechargeResult? completedResult;
  final PendingWalletRecharge? pendingRecharge;
}

final RegExp _rechargeAmountPattern = RegExp(r'^\d+(?:\.\d{1,2})?$');

/// Validates and normalizes a user-entered recharge amount to 2 decimal places.
/// Returns `null` when invalid (non-positive, > 2 decimal places, or > 100000).
String? normalizeRechargeAmount(String raw) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty) return null;
  if (!_rechargeAmountPattern.hasMatch(trimmed)) return null;
  final parsed = double.tryParse(trimmed);
  if (parsed == null || parsed <= 0 || parsed > 100000) return null;
  return parsed.toStringAsFixed(2);
}

class WalletRechargeSheet extends StatefulWidget {
  const WalletRechargeSheet({
    super.key,
    required this.commerce,
    required this.session,
    this.profiles,
    this.oauth,
    this.demo = false,
    this.initialPending,
  });

  final CommerceRepository commerce;
  final Session session;
  final ProfileRepository? profiles;
  final OAuthLauncher? oauth;
  final bool demo;
  final PendingWalletRecharge? initialPending;

  @override
  State<WalletRechargeSheet> createState() => _WalletRechargeSheetState();
}

class _WalletRechargeSheetState extends State<WalletRechargeSheet> {
  static const _presetAmounts = <String>[
    '10.00',
    '30.00',
    '50.00',
    '100.00',
    '200.00',
  ];
  static final TextInputFormatter _amountInputFormatter =
      FilteringTextInputFormatter.allow(RegExp(r'[\d.]'));

  late final TextEditingController _amountController = TextEditingController(
    text: widget.initialPending?.amount ?? '30.00',
  );
  late final int _generation = widget.session.generation;

  List<OnlinePaymentChannel> _channels = const [];
  OnlinePaymentChannel? _selectedChannel;
  PendingWalletRecharge? _pending;
  bool _loadingChannels = true;
  bool _submitting = false;
  bool _syncing = false;
  String? _statusMessage;
  String? _errorMessage;
  late final OnlinePaymentReturnObserver _paymentReturnObserver;

  bool get _sessionValid =>
      widget.session.generation == _generation && widget.session.isLoggedIn;

  @override
  void initState() {
    super.initState();
    _pending = widget.initialPending;
    widget.session.addListener(_onSessionChanged);
    _paymentReturnObserver = OnlinePaymentReturnObserver(
      oauth: widget.oauth,
      onResume: _onAppResumed,
      onCallback: _onPaymentCallback,
    );
    unawaited(_loadChannels());
  }

  @override
  void dispose() {
    _paymentReturnObserver.dispose();
    widget.session.removeListener(_onSessionChanged);
    _amountController.dispose();
    super.dispose();
  }

  void _onSessionChanged() {
    if (!mounted) return;
    if (!_sessionValid) {
      Navigator.of(context).pop(const WalletRechargeSheetOutcome());
    }
  }

  void _onAppResumed() {
    if (_pending != null) {
      unawaited(_syncRecharge(automatic: true));
    }
  }

  void _onPaymentCallback(Uri uri) {
    final active = _pending;
    if (active == null || !_sessionValid) return;
    final callbackPayNo = uri.queryParameters['payNo'];
    if (callbackPayNo == null || callbackPayNo == active.payNo) {
      unawaited(_syncRecharge(automatic: true));
    }
  }

  Future<void> _loadChannels() async {
    if (widget.demo || !_sessionValid) {
      setState(() {
        _loadingChannels = false;
        _channels = const [];
      });
      return;
    }
    try {
      final loaded = await loadOnlinePaymentChannels(
        widget.commerce,
        currentSelection: _selectedChannel,
      );
      if (!mounted || !_sessionValid) return;
      setState(() {
        _channels = loaded.channels;
        _selectedChannel = loaded.selectedChannel;
        _loadingChannels = false;
      });
    } catch (e) {
      if (!mounted || !_sessionValid) return;
      setState(() {
        _loadingChannels = false;
        _errorMessage = '获取支付渠道失败：${formatUserError(e, fallback: '请稍后重试')}';
      });
    }
  }

  void _selectPreset(String amount) {
    _amountController.text = amount;
    if (_errorMessage != null) {
      setState(() {
        _errorMessage = null;
      });
    }
  }

  Future<void> _initiateRecharge() async {
    if (!_sessionValid || _submitting || _syncing) return;
    if (widget.demo) {
      setState(() => _errorMessage = '离线演示不支持在线充值');
      return;
    }
    final normalized = normalizeRechargeAmount(_amountController.text);
    if (normalized == null) {
      setState(() => _errorMessage = '请输入大于 0 的有效金额（最多两位小数）');
      return;
    }
    final channel = _selectedChannel;
    if (channel == null) {
      setState(() => _errorMessage = '请选择在线支付渠道');
      return;
    }
    final launcher = widget.oauth;
    if (launcher == null) {
      setState(() => _errorMessage = '当前平台暂不支持打开系统浏览器完成充值');
      return;
    }

    setState(() {
      _submitting = true;
      _errorMessage = null;
      _statusMessage = null;
    });
    try {
      String? returnTarget;
      try {
        returnTarget = (await launcher.paymentReturnUri()).toString();
      } catch (_) {
        returnTarget = null;
      }
      if (!mounted || !_sessionValid) return;
      final initiation = await widget.commerce.initiateWalletRecharge(
        amount: normalized,
        channel: channel,
        returnTarget: returnTarget,
      );
      if (!mounted || !_sessionValid) return;
      final launchUri = OAuthLauncher.parseValidHttpsLaunchUrl(
        initiation.launchUrl,
      );
      if (launchUri == null) {
        setState(() => _errorMessage = '充值支付链接无效，请稍后重试');
        return;
      }
      setState(() {
        _pending = PendingWalletRecharge(
          payNo: initiation.payNo,
          amount: initiation.amount,
        );
      });
      await launcher.openBrowser(launchUri);
      if (!mounted || !_sessionValid) return;
      setState(() {
        _statusMessage = '已在系统浏览器中打开${channel.label}，完成支付后返回应用将自动同步。';
      });
    } catch (e) {
      if (!mounted) return;
      setState(
        () => _errorMessage = formatUserError(e, fallback: '发起充值失败，请稍后重试'),
      );
    } finally {
      if (mounted) {
        setState(() => _submitting = false);
      }
    }
  }

  Future<void> _syncRecharge({bool automatic = false}) async {
    final active = _pending;
    if (active == null || !_sessionValid || _submitting || _syncing) return;
    if (widget.demo) {
      if (!automatic) {
        setState(() => _errorMessage = '离线演示不支持同步充值状态');
      }
      return;
    }
    setState(() {
      _syncing = true;
      if (!automatic) {
        _errorMessage = null;
      }
    });
    try {
      final result = await widget.commerce.syncWalletRecharge(active.payNo);
      if (!mounted || !_sessionValid) return;
      if (result.status.isPaid) {
        await refreshSessionProfile(
          profiles: widget.profiles,
          session: widget.session,
          isValid: () => _sessionValid,
        );
        if (!mounted || !_sessionValid) return;
        Navigator.of(
          context,
        ).pop(WalletRechargeSheetOutcome(completedResult: result));
        return;
      }
      if (result.status.isTerminal) {
        setState(() {
          _pending = null;
          _statusMessage = '该充值单状态为「${result.status.label}」，请重新发起充值。';
        });
        return;
      }
      if (!automatic) {
        setState(() {
          _statusMessage = '暂未查询到充值到账记录，请完成支付后稍后再试。';
        });
      }
    } catch (e) {
      if (!mounted) return;
      if (!automatic) {
        setState(
          () => _errorMessage =
              '同步充值状态失败：${formatUserError(e, fallback: '请稍后重试')}',
        );
      }
    } finally {
      if (mounted) {
        setState(() => _syncing = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final busy = _submitting || _syncing;
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;

    return PopScope<WalletRechargeSheetOutcome>(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        Navigator.of(
          context,
        ).pop(WalletRechargeSheetOutcome(pendingRecharge: _pending));
      },
      child: Padding(
        padding: EdgeInsets.fromLTRB(20, 8, 20, 20 + bottomInset),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      '余额充值',
                      style: theme.textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: '关闭',
                    onPressed: () => Navigator.of(context).pop(
                      WalletRechargeSheetOutcome(pendingRecharge: _pending),
                    ),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                '选择充值金额和支付方式，将通过系统浏览器完成安全支付。',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 14),
              ValueListenableBuilder<TextEditingValue>(
                valueListenable: _amountController,
                builder: (context, value, _) {
                  final normalizedAmount = normalizeRechargeAmount(value.text);
                  return Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final preset in _presetAmounts)
                        ChoiceChip(
                          label: Text('¥${preset.replaceFirst('.00', '')}'),
                          selected: normalizedAmount == preset,
                          onSelected: busy
                              ? null
                              : (_) => _selectPreset(preset),
                        ),
                    ],
                  );
                },
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _amountController,
                enabled: !busy,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                inputFormatters: [_amountInputFormatter],
                decoration: const InputDecoration(
                  labelText: '自定义充值金额',
                  prefixText: '¥ ',
                  hintText: '例如 25.00',
                  border: OutlineInputBorder(),
                ),
                onChanged: (_) {
                  if (_errorMessage != null) {
                    setState(() => _errorMessage = null);
                  }
                },
              ),
              const SizedBox(height: 16),
              Text(
                '支付方式',
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 8),
              if (_loadingChannels)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 8),
                  child: LinearProgressIndicator(),
                )
              else if (_channels.isEmpty)
                Text(
                  widget.demo ? '离线演示不支持在线充值' : '暂未开启在线充值渠道',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                )
              else
                PaymentChannelSelector(
                  channels: _channels,
                  selectedChannel: _selectedChannel,
                  enabled: !busy,
                  onSelected: (channel) =>
                      setState(() => _selectedChannel = channel),
                ),
              if (_pending != null) ...[
                const SizedBox(height: 14),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: scheme.primaryContainer.withValues(alpha: 0.45),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '待确认充值单：¥${_pending!.amount}',
                        style: theme.textTheme.titleSmall?.copyWith(
                          color: scheme.onPrimaryContainer,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '单号：${_pending!.payNo}',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: scheme.onPrimaryContainer,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              if (_statusMessage != null) ...[
                const SizedBox(height: 10),
                Text(
                  _statusMessage!,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: scheme.primary,
                  ),
                ),
              ],
              if (_errorMessage != null) ...[
                const SizedBox(height: 10),
                Text(
                  _errorMessage!,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: scheme.error,
                  ),
                ),
              ],
              const SizedBox(height: 16),
              Wrap(
                spacing: 10,
                runSpacing: 10,
                alignment: WrapAlignment.end,
                children: [
                  if (_pending != null)
                    OutlinedButton.icon(
                      onPressed: busy ? null : () => _syncRecharge(),
                      icon: _syncing
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.sync, size: 18),
                      label: const Text('我已充值 / 刷新状态'),
                    ),
                  FilledButton.icon(
                    onPressed:
                        busy ||
                            _loadingChannels ||
                            _channels.isEmpty ||
                            _selectedChannel == null
                        ? null
                        : _initiateRecharge,
                    icon: _submitting
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.open_in_browser_outlined, size: 18),
                    label: Text(
                      _selectedChannel == null
                          ? '立即充值'
                          : '使用${_selectedChannel!.label}充值',
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

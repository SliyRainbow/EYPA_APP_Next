import 'dart:async';
import 'package:flutter/material.dart';
import '../../core/auth/session.dart';
import '../../core/auth/session_generation_listener_mixin.dart';
import '../../design_system/app_theme.dart';
import '../../design_system/components/shimmer_skeleton.dart';
import '../../design_system/components/state_panel.dart';
import '../../domain/models/active_session.dart';
import '../../domain/repositories/account_repository.dart';
import 'account_security_view_model.dart';

class AccountSecurityScreen extends StatefulWidget {
  const AccountSecurityScreen({
    super.key,
    required this.accounts,
    required this.session,
    required this.onLogin,
  });

  final AccountRepository accounts;
  final Session session;
  final VoidCallback onLogin;

  @override
  State<AccountSecurityScreen> createState() => _AccountSecurityScreenState();
}

class _AccountSecurityScreenState extends State<AccountSecurityScreen>
    with SessionGenerationListenerMixin {
  late final AccountSecurityViewModel _model;

  @override
  Session get watchedSession => widget.session;

  @override
  void initState() {
    // Register the SessionViewModel listener before the screen mixin listener
    // so identity invalidation runs prior to triggering a reload.
    _model = AccountSecurityViewModel(widget.accounts, widget.session);
    super.initState();
    if (widget.session.isLoggedIn) {
      unawaited(_model.load());
    }
  }

  @override
  void dispose() {
    _model.dispose();
    super.dispose();
  }

  @override
  void onSessionGenerationChanged() {
    if (widget.session.isLoggedIn) {
      unawaited(_model.load());
    }
  }

  void _showFeedback(String message) {
    final messenger = ScaffoldMessenger.of(context);
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _confirmRevokeSession(ActiveSession session) async {
    if (session.current) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('下线该设备'),
        content: Text('确定要下线该${session.channel.label}会话吗？下线后该设备将立即退出登录。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('确认下线'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final error = await _model.revokeSession(session);
    if (!mounted) return;
    _showFeedback(error ?? '已下线该设备会话');
  }

  Future<void> _confirmRevokeOthers() async {
    final otherCount = _model.otherSessions.length;
    if (otherCount == 0) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('下线所有其他设备'),
        content: Text('确定要下线除当前设备外的全部 $otherCount 个活跃会话吗？这些设备将立即退出登录。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('全部下线'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final error = await _model.revokeOtherSessions();
    if (!mounted) return;
    _showFeedback(error ?? '已下线所有其他设备');
  }

  Future<void> _openWebSecurityCenter() async {
    final error = await _model.openWebSecurityPage();
    if (!mounted) return;
    if (error != null) {
      _showFeedback(error);
    }
  }

  Widget _card(ColorScheme scheme, {required Widget child}) => DecoratedBox(
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(18),
      boxShadow: AppTheme.cardShadowOf(scheme),
    ),
    child: Card(
      clipBehavior: Clip.antiAlias,
      shape: AppTheme.cardShapeOf(scheme, radius: 18),
      child: child,
    ),
  );

  static IconData _channelIcon(SessionChannel channel) => switch (channel) {
    SessionChannel.web => Icons.language_rounded,
    SessionChannel.native => Icons.smartphone_rounded,
    SessionChannel.unknown => Icons.devices_other_rounded,
  };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return ListenableBuilder(
      listenable: _model,
      builder: (context, _) {
        if (!_model.isLoggedIn) {
          return Scaffold(
            appBar: AppBar(title: const Text('账号安全')),
            body: StatePanel(
              message: '登录后查看并管理活跃登录设备',
              icon: Icons.verified_user_outlined,
              actionLabel: '登录',
              action: widget.onLogin,
            ),
          );
        }

        final showInitialLoader = _model.loading && !_model.hasLoaded;
        final showBlockingError =
            !_model.loading && _model.error != null && !_model.hasLoaded;

        return Scaffold(
          appBar: AppBar(
            title: const Text('账号安全'),
            actions: [
              IconButton(
                tooltip: '刷新活跃会话',
                onPressed: _model.loading ? null : _model.load,
                icon: const Icon(Icons.refresh_rounded),
              ),
            ],
          ),
          body: showInitialLoader
              ? Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 720),
                    child: ShimmerSweep(
                      child: ListView(
                        physics: const NeverScrollableScrollPhysics(),
                        padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
                        children: const [
                          DetailSectionSkeleton(lineCount: 2, radius: 18),
                          SizedBox(height: 20),
                          SettingsGroupSkeleton(rowCount: 3),
                        ],
                      ),
                    ),
                  ),
                )
              : showBlockingError
              ? StatePanel(
                  message: _model.error!,
                  icon: Icons.error_outline_rounded,
                  action: _model.load,
                )
              : Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 720),
                    child: RefreshIndicator(
                      onRefresh: _model.load,
                      child: ListView(
                        padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
                        children: [
                          _buildSummaryCard(theme, scheme),
                          if (_model.error != null && _model.hasLoaded) ...[
                            const SizedBox(height: 12),
                            _buildInlineErrorBanner(scheme, _model.error!),
                          ],
                          const SizedBox(height: 20),
                          Padding(
                            padding: const EdgeInsets.fromLTRB(6, 0, 6, 8),
                            child: Text(
                              '活跃登录会话 (${_model.sessions.length})',
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w700,
                                color: scheme.primary,
                                letterSpacing: 0.2,
                              ),
                            ),
                          ),
                          if (_model.sessions.isEmpty)
                            _card(
                              scheme,
                              child: Padding(
                                padding: const EdgeInsets.all(20),
                                child: Text(
                                  '当前没有可显示的活跃登录会话',
                                  style: theme.textTheme.bodyMedium?.copyWith(
                                    color: scheme.onSurfaceVariant,
                                  ),
                                ),
                              ),
                            )
                          else
                            for (
                              var i = 0;
                              i < _model.sessions.length;
                              i++
                            ) ...[
                              if (i > 0) const SizedBox(height: 10),
                              _buildSessionCard(
                                theme,
                                scheme,
                                _model.sessions[i],
                              ),
                            ],
                          const SizedBox(height: 20),
                          Padding(
                            padding: const EdgeInsets.fromLTRB(6, 0, 6, 8),
                            child: Text(
                              '密码与邮箱安全',
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w700,
                                color: scheme.primary,
                                letterSpacing: 0.2,
                              ),
                            ),
                          ),
                          _buildCredentialSecurityCard(theme, scheme),
                        ],
                      ),
                    ),
                  ),
                ),
        );
      },
    );
  }

  Widget _buildCredentialSecurityCard(ThemeData theme, ColorScheme scheme) {
    final isDark = scheme.brightness == Brightness.dark;
    final busy = _model.openingWebPage;
    return _card(
      scheme,
      child: Column(
        key: const ValueKey('security-credentials-card'),
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildCredentialActionRow(
            key: const ValueKey('security-change-password-tile'),
            theme: theme,
            scheme: scheme,
            isDark: isDark,
            icon: Icons.lock_reset_rounded,
            title: '修改密码',
            subtitle: '前往网页安全中心修改登录密码',
            busy: busy,
            onTap: busy ? null : _openWebSecurityCenter,
          ),
          Divider(
            height: 1,
            indent: 16,
            endIndent: 16,
            color: scheme.outlineVariant.withValues(alpha: 0.5),
          ),
          _buildCredentialActionRow(
            key: const ValueKey('security-manage-email-tile'),
            theme: theme,
            scheme: scheme,
            isDark: isDark,
            icon: Icons.mark_email_read_outlined,
            title: '管理邮箱',
            subtitle: '前往网页安全中心绑定或更换安全邮箱',
            busy: busy,
            onTap: busy ? null : _openWebSecurityCenter,
          ),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
            color: scheme.surfaceContainerHighest.withValues(
              alpha: isDark ? 0.28 : 0.45,
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Icon(
                    Icons.shield_outlined,
                    size: 15,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '为保障账号安全，密码与邮箱等敏感凭据变更将在系统浏览器中打开网页安全中心完成，客户端不会触碰您的登录密码。',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                      height: 1.45,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCredentialActionRow({
    required Key key,
    required ThemeData theme,
    required ColorScheme scheme,
    required bool isDark,
    required IconData icon,
    required String title,
    required String subtitle,
    required bool busy,
    required VoidCallback? onTap,
  }) {
    return InkWell(
      key: key,
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 14),
        child: Row(
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: scheme.secondaryContainer.withValues(
                  alpha: isDark ? 0.48 : 0.62,
                ),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(icon, size: 20, color: scheme.onSecondaryContainer),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            busy
                ? SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: scheme.primary,
                    ),
                  )
                : Icon(
                    Icons.open_in_browser_outlined,
                    size: 20,
                    color: scheme.onSurfaceVariant,
                  ),
          ],
        ),
      ),
    );
  }

  Widget _buildSummaryCard(ThemeData theme, ColorScheme scheme) {
    final total = _model.sessions.length;
    final others = _model.otherSessions.length;
    return _card(
      scheme,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: scheme.primaryContainer,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(
                    Icons.verified_user_outlined,
                    size: 22,
                    color: scheme.onPrimaryContainer,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '活跃设备管理',
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        others > 0
                            ? '当前共有 $total 台设备保持登录（含 $others 台其他设备）'
                            : '当前仅本设备保持登录',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Text(
              '如发现异常登录设备，可随时将其单独下线或一键退出所有其他设备，当前设备将继续保持登录状态。',
              style: theme.textTheme.bodySmall?.copyWith(
                color: scheme.onSurfaceVariant,
                height: 1.45,
              ),
            ),
            if (_model.hasOtherSessions) ...[
              const SizedBox(height: 14),
              SizedBox(
                width: double.infinity,
                child: FilledButton.tonalIcon(
                  key: const ValueKey('security-revoke-others-button'),
                  onPressed: _model.revokingOthers || _model.loading
                      ? null
                      : _confirmRevokeOthers,
                  style: FilledButton.styleFrom(
                    backgroundColor: scheme.errorContainer,
                    foregroundColor: scheme.onErrorContainer,
                  ),
                  icon: _model.revokingOthers
                      ? SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: scheme.onErrorContainer,
                          ),
                        )
                      : const Icon(Icons.logout_rounded, size: 18),
                  label: Text(
                    _model.revokingOthers ? '正在下线其他设备...' : '下线所有其他设备',
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildInlineErrorBanner(ColorScheme scheme, String message) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: scheme.errorContainer,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          Icon(
            Icons.error_outline_rounded,
            size: 18,
            color: scheme.onErrorContainer,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              message,
              style: TextStyle(fontSize: 12.5, color: scheme.onErrorContainer),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSessionCard(
    ThemeData theme,
    ColorScheme scheme,
    ActiveSession item,
  ) {
    final isDark = scheme.brightness == Brightness.dark;
    final revoking = _model.isRevoking(item.id);
    return _card(
      scheme,
      child: Padding(
        key: ValueKey('session-card-${item.id}'),
        padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 14),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: item.current
                    ? scheme.primaryContainer
                    : scheme.secondaryContainer.withValues(
                        alpha: isDark ? 0.48 : 0.62,
                      ),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(
                _channelIcon(item.channel),
                size: 20,
                color: item.current
                    ? scheme.onPrimaryContainer
                    : scheme.onSecondaryContainer,
              ),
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
                      Text(
                        item.channel.label,
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      if (item.current)
                        Container(
                          key: ValueKey('session-current-badge-${item.id}'),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: scheme.primaryContainer,
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            '当前设备',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: scheme.onPrimaryContainer,
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    '登录时间：${item.issuedAt.isEmpty ? '未知' : item.issuedAt}',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '有效期至：${item.expiresAt.isEmpty ? '未知' : item.expiresAt}',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),
            ),
            if (!item.current) ...[
              const SizedBox(width: 10),
              OutlinedButton(
                key: ValueKey('session-revoke-${item.id}'),
                onPressed: revoking || _model.revokingOthers
                    ? null
                    : () => _confirmRevokeSession(item),
                child: revoking
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Text('下线'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

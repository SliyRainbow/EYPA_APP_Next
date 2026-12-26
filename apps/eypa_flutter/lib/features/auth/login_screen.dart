import 'package:flutter/material.dart';
import '../../domain/models/user_profile.dart';
import 'login_view_model.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key, required this.model});
  final LoginViewModel model;
  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  Future<void> _authorize() async {
    final success = await widget.model.authorize();
    if (mounted && success) Navigator.of(context).pop();
  }

  @override
  void dispose() {
    widget.model.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.model,
    builder: (context, _) {
      final model = widget.model, theme = Theme.of(context);
      return Scaffold(
        appBar: AppBar(),
        body: SafeArea(
          child: Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 400),
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(28, 36, 28, 40),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Center(
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(20),
                        child: Image.asset(
                          'assets/brand/eypa-mark.webp',
                          width: 80,
                          height: 80,
                          semanticLabel: 'EYPA',
                        ),
                      ),
                    ),
                    const SizedBox(height: 24),
                    Text(
                      '登录马国记忆',
                      textAlign: TextAlign.center,
                      style: theme.textTheme.headlineSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      '同步云端收藏、参与讨论与收发私信',
                      textAlign: TextAlign.center,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                    if (model.error != null || model.message != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 20),
                        child: Semantics(
                          liveRegion: true,
                          child: Text(
                            model.error ?? model.message!,
                            textAlign: TextAlign.center,
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color: model.error != null
                                  ? theme.colorScheme.error
                                  : theme.colorScheme.secondary,
                            ),
                          ),
                        ),
                      ),
                    const SizedBox(height: 32),
                    FilledButton(
                      style: FilledButton.styleFrom(
                        minimumSize: const Size.fromHeight(48),
                      ),
                      onPressed: model.busy ? null : _authorize,
                      child: model.busy
                          ? Row(
                              mainAxisSize: MainAxisSize.min,
                              children: const [
                                SizedBox.square(
                                  dimension: 18,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                ),
                                SizedBox(width: 10),
                                Text('正在等待授权…'),
                              ],
                            )
                          : const Text('账号登录'),
                    ),
                    if (model.busy) ...[
                      const SizedBox(height: 12),
                      OutlinedButton(
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size.fromHeight(44),
                        ),
                        onPressed: model.cancel,
                        child: const Text('取消'),
                      ),
                    ],
                    const SizedBox(height: 16),
                    Wrap(
                      alignment: WrapAlignment.center,
                      spacing: 8,
                      runSpacing: 4,
                      children: [
                        TextButton(
                          onPressed: model.busy || model.openingPage
                              ? null
                              : () => model.openWebPage(
                                  AccountWebPage.registration,
                                ),
                          child: const Text('注册账号'),
                        ),
                        TextButton(
                          onPressed: model.busy || model.openingPage
                              ? null
                              : () => model.openWebPage(
                                  AccountWebPage.passwordReset,
                                ),
                          child: const Text('找回密码'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    },
  );
}

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'package:eypa/design_system/app_theme.dart';
import 'package:eypa/design_system/app_system_ui.dart';
import 'package:eypa/app/app_dependencies.dart';
import 'package:eypa/app/app_shell.dart';
import '../domain/repositories/message_repository.dart';

class EypaApp extends StatefulWidget {
  const EypaApp({
    super.key,
    required this.dependencies,
    this.restoreSession = true,
    this.themeMode,
  });
  final AppDependencies dependencies;
  final bool restoreSession;
  final ThemeMode? themeMode;
  @override
  State<EypaApp> createState() => _EypaAppState();
}

class _EypaAppState extends State<EypaApp> with WidgetsBindingObserver {
  static final ThemeData _lightTheme = AppTheme.light();
  static final ThemeData _darkTheme = AppTheme.dark();

  final _messenger = GlobalKey<ScaffoldMessengerState>();
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _setMessageForeground(WidgetsBinding.instance.lifecycleState);
    unawaited(SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge));
    unawaited(widget.dependencies.settings.restore());
    if (!widget.dependencies.demo) {
      unawaited(widget.dependencies.media.warmUp());
    }
    if (widget.restoreSession && !widget.dependencies.demo) {
      unawaited(_restore());
    }
  }

  void _setMessageForeground(AppLifecycleState? state) {
    final repository = widget.dependencies.messages;
    if (repository is RealtimeMessageRepository) {
      repository.setForeground(
        state == null || state == AppLifecycleState.resumed,
      );
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _setMessageForeground(state);
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.detached) {
      unawaited(widget.dependencies.settings.flushPersistence());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _setMessageForeground(AppLifecycleState.detached);
    unawaited(widget.dependencies.settings.flushPersistence());
    super.dispose();
  }

  Future<void> _restore() async {
    try {
      await widget.dependencies.session.restore();
    } catch (_) {
      if (!mounted) return;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _messenger.currentState?.showSnackBar(
          const SnackBar(content: Text('暂时无法恢复登录，请检查网络或重新登录')),
        );
      });
    }
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<ThemeMode>(
    valueListenable: widget.dependencies.settings.themeModeListenable,
    builder: (context, settingsThemeMode, _) => MaterialApp(
      title: 'EYPA',
      locale: const Locale('zh', 'CN'),
      supportedLocales: const [Locale('zh', 'CN')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      debugShowCheckedModeBanner: false,
      scaffoldMessengerKey: _messenger,
      theme: _lightTheme,
      darkTheme: _darkTheme,
      themeMode: widget.themeMode ?? settingsThemeMode,
      builder: (context, child) => AnnotatedRegion<SystemUiOverlayStyle>(
        value: AppSystemUi.style(Theme.of(context).brightness),
        child: ColoredBox(
          color: Theme.of(context).colorScheme.surface,
          child: child ?? const SizedBox.shrink(),
        ),
      ),
      home: AppShell(dependencies: widget.dependencies),
    ),
  );
}

import 'package:flutter/material.dart';

/// Custom semantic colors aligned with `next.eqmemory.cn` MD3 tokens.
@immutable
class EypaSemanticColors extends ThemeExtension<EypaSemanticColors> {
  const EypaSemanticColors({
    required this.success,
    required this.onSuccess,
    required this.successContainer,
    required this.onSuccessContainer,
    required this.warning,
    required this.onWarning,
    required this.warningContainer,
    required this.onWarningContainer,
    required this.rating,
  });

  final Color success;
  final Color onSuccess;
  final Color successContainer;
  final Color onSuccessContainer;
  final Color warning;
  final Color onWarning;
  final Color warningContainer;
  final Color onWarningContainer;
  final Color rating;

  @override
  EypaSemanticColors copyWith({
    Color? success,
    Color? onSuccess,
    Color? successContainer,
    Color? onSuccessContainer,
    Color? warning,
    Color? onWarning,
    Color? warningContainer,
    Color? onWarningContainer,
    Color? rating,
  }) => EypaSemanticColors(
    success: success ?? this.success,
    onSuccess: onSuccess ?? this.onSuccess,
    successContainer: successContainer ?? this.successContainer,
    onSuccessContainer: onSuccessContainer ?? this.onSuccessContainer,
    warning: warning ?? this.warning,
    onWarning: onWarning ?? this.onWarning,
    warningContainer: warningContainer ?? this.warningContainer,
    onWarningContainer: onWarningContainer ?? this.onWarningContainer,
    rating: rating ?? this.rating,
  );

  @override
  EypaSemanticColors lerp(
    covariant ThemeExtension<EypaSemanticColors>? other,
    double t,
  ) {
    if (other is! EypaSemanticColors) return this;
    return EypaSemanticColors(
      success: Color.lerp(success, other.success, t)!,
      onSuccess: Color.lerp(onSuccess, other.onSuccess, t)!,
      successContainer: Color.lerp(
        successContainer,
        other.successContainer,
        t,
      )!,
      onSuccessContainer: Color.lerp(
        onSuccessContainer,
        other.onSuccessContainer,
        t,
      )!,
      warning: Color.lerp(warning, other.warning, t)!,
      onWarning: Color.lerp(onWarning, other.onWarning, t)!,
      warningContainer: Color.lerp(
        warningContainer,
        other.warningContainer,
        t,
      )!,
      onWarningContainer: Color.lerp(
        onWarningContainer,
        other.onWarningContainer,
        t,
      )!,
      rating: Color.lerp(rating, other.rating, t)!,
    );
  }
}

/// Material 3 Twilight Lavender design system synchronized with `next.eqmemory.cn`.
abstract final class AppTheme {
  static ThemeData light() => _theme(Brightness.light);
  static ThemeData dark() => _theme(Brightness.dark);

  /// Borderless Material 3 Filled-Tonal card shape relying on stepped surface
  /// luminance and soft ambient depth rather than paper-thin wireframe borders.
  static RoundedRectangleBorder cardShapeOf(
    ColorScheme scheme, {
    double radius = 14,
    BorderRadiusGeometry? borderRadius,
  }) => RoundedRectangleBorder(
    borderRadius: borderRadius ?? BorderRadius.circular(radius),
    side: BorderSide.none,
  );

  /// Canonical elevated-tonal fill color for Material 3 cards:
  /// crisp `#FFFFFF` over `#F3EFF8` lavender-stone canvas in Light mode, and
  /// solid `#211E29` twilight-slate block over `#0F0D13` obsidian canvas in Dark mode.
  static Color cardColorOf(ColorScheme scheme) =>
      scheme.brightness == Brightness.light
      ? scheme.surfaceContainerLowest
      : scheme.surfaceContainer;

  /// Subtle ambient elevation shadow: whisper-light in Light mode where pure
  /// `#FFFFFF` cards already stand out against the `#F3EFF8` canvas, and
  /// restrained depth in Dark mode without Material 2 drop-shadow heaviness.
  static List<BoxShadow> cardShadowOf(ColorScheme scheme) {
    final dark = scheme.brightness == Brightness.dark;
    return [
      BoxShadow(
        color: dark ? const Color(0x42000000) : const Color(0x081E1438),
        blurRadius: dark ? 12 : 6,
        spreadRadius: 0,
        offset: Offset(0, dark ? 3 : 1.5),
      ),
    ];
  }

  static ThemeData _theme(Brightness brightness) {
    final dark = brightness == Brightness.dark;

    final scheme =
        ColorScheme.fromSeed(
          seedColor: const Color(0xFF6750A4),
          brightness: brightness,
        ).copyWith(
          primary: dark ? const Color(0xFFD0BCFF) : const Color(0xFF4F378B),
          onPrimary: dark ? const Color(0xFF381E72) : const Color(0xFFFFFFFF),
          primaryContainer: dark
              ? const Color(0xFF4F378B)
              : const Color(0xFFE9DDFF),
          onPrimaryContainer: dark
              ? const Color(0xFFEADDFF)
              : const Color(0xFF22005D),
          secondary: dark ? const Color(0xFFCCC2DC) : const Color(0xFF625B71),
          onSecondary: dark ? const Color(0xFF332D41) : const Color(0xFFFFFFFF),
          secondaryContainer: dark
              ? const Color(0xFF3A334A)
              : const Color(0xFFE8DEF8),
          onSecondaryContainer: dark
              ? const Color(0xFFEADDFF)
              : const Color(0xFF1D192B),
          tertiary: dark ? const Color(0xFFEFB8C8) : const Color(0xFF7D5260),
          onTertiary: dark ? const Color(0xFF492532) : const Color(0xFFFFFFFF),
          tertiaryContainer: dark
              ? const Color(0xFF633B48)
              : const Color(0xFFFFD8E4),
          onTertiaryContainer: dark
              ? const Color(0xFFFFD8E4)
              : const Color(0xFF31111D),
          error: dark ? const Color(0xFFFFB4AB) : const Color(0xFFBA1A1A),
          onError: dark ? const Color(0xFF690005) : const Color(0xFFFFFFFF),
          errorContainer: dark
              ? const Color(0xFF93000A)
              : const Color(0xFFFFDAD6),
          onErrorContainer: dark
              ? const Color(0xFFFFDAD6)
              : const Color(0xFF410002),
          surface: dark ? const Color(0xFF0F0D13) : const Color(0xFFF3EFF8),
          surfaceContainerLowest: dark
              ? const Color(0xFF0A090E)
              : const Color(0xFFFFFFFF),
          surfaceContainerLow: dark
              ? const Color(0xFF17151E)
              : const Color(0xFFFFFFFF),
          surfaceContainer: dark
              ? const Color(0xFF211E29)
              : const Color(0xFFECE6F4),
          surfaceContainerHigh: dark
              ? const Color(0xFF2C2836)
              : const Color(0xFFEAE3F1),
          surfaceContainerHighest: dark
              ? const Color(0xFF373244)
              : const Color(0xFFE2DBE9),
          onSurface: dark ? const Color(0xFFECE6F2) : const Color(0xFF1D1B20),
          onSurfaceVariant: dark
              ? const Color(0xFFC7C0D0)
              : const Color(0xFF49454F),
          outline: dark ? const Color(0xFF938F99) : const Color(0xFF79747E),
          outlineVariant: dark
              ? const Color(0xFF464150)
              : const Color(0xFFCAC4D0),
          inverseSurface: dark
              ? const Color(0xFFE6E0E9)
              : const Color(0xFF322F35),
          onInverseSurface: dark
              ? const Color(0xFF322F35)
              : const Color(0xFFF5EFF7),
          inversePrimary: dark
              ? const Color(0xFF6750A4)
              : const Color(0xFFD0BCFF),
        );

    final semantic = dark
        ? const EypaSemanticColors(
            success: Color(0xFF9BD5A1),
            onSuccess: Color(0xFF003914),
            successContainer: Color(0xFF1C5229),
            onSuccessContainer: Color(0xFFB7F2BC),
            warning: Color(0xFFEBC249),
            onWarning: Color(0xFF3E2E00),
            warningContainer: Color(0xFF594400),
            onWarningContainer: Color(0xFFFFDF91),
            rating: Color(0xFFEBC249),
          )
        : const EypaSemanticColors(
            success: Color(0xFF356A3F),
            onSuccess: Color(0xFFFFFFFF),
            successContainer: Color(0xFFB7F2BC),
            onSuccessContainer: Color(0xFF00210A),
            warning: Color(0xFF765A00),
            onWarning: Color(0xFFFFFFFF),
            warningContainer: Color(0xFFFFDF91),
            onWarningContainer: Color(0xFF251A00),
            rating: Color(0xFFC27C00),
          );

    final forwardTransition = FadeForwardsPageTransitionsBuilder(
      backgroundColor: scheme.surface,
    );
    final transitionBuilders = <TargetPlatform, PageTransitionsBuilder>{
      // Each SDK supplies its own default Cupertino transitions.
      ...const PageTransitionsTheme().builders,
      TargetPlatform.android: forwardTransition,
      TargetPlatform.windows: forwardTransition,
      TargetPlatform.linux: forwardTransition,
      for (final platform in TargetPlatform.values)
        if (platform.name == 'ohos') platform: forwardTransition,
    };

    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      scaffoldBackgroundColor: scheme.surface,
      extensions: [semantic],
      pageTransitionsTheme: PageTransitionsTheme(builders: transitionBuilders),
      appBarTheme: AppBarTheme(
        backgroundColor: scheme.surface,
        surfaceTintColor: Colors.transparent,
        centerTitle: false,
        elevation: 0,
        scrolledUnderElevation: 1,
        leadingWidth: 46,
        titleSpacing: 4,
        titleTextStyle: TextStyle(
          fontSize: 20,
          fontWeight: FontWeight.w600,
          color: scheme.onSurface,
        ),
      ),
      cardTheme: CardThemeData(
        color: cardColorOf(scheme),
        surfaceTintColor: Colors.transparent,
        shadowColor: Colors.transparent,
        elevation: 0,
        margin: EdgeInsets.zero,
        clipBehavior: Clip.antiAlias,
        shape: cardShapeOf(scheme, radius: 14),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: scheme.surfaceContainer,
        selectedColor: scheme.secondaryContainer,
        side: BorderSide.none,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999)),
        labelStyle: TextStyle(
          fontSize: 12.5,
          fontWeight: FontWeight.w500,
          color: scheme.onSurfaceVariant,
        ),
      ),
      tabBarTheme: TabBarThemeData(
        dividerColor: Colors.transparent,
        indicatorSize: TabBarIndicatorSize.label,
        labelColor: scheme.primary,
        unselectedLabelColor: scheme.onSurfaceVariant,
        labelStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
        unselectedLabelStyle: const TextStyle(
          fontSize: 14,
          fontWeight: FontWeight.w500,
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        height: 72,
        backgroundColor: scheme.surfaceContainerLow,
        surfaceTintColor: Colors.transparent,
        indicatorColor: scheme.secondaryContainer,
        labelTextStyle: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return TextStyle(
            fontSize: 12,
            fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
            color: selected ? scheme.onSurface : scheme.onSurfaceVariant,
          );
        }),
      ),
      navigationRailTheme: NavigationRailThemeData(
        backgroundColor: scheme.surfaceContainerLow,
        indicatorColor: scheme.secondaryContainer,
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: scheme.surfaceContainer,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide.none,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(
            color: scheme.outlineVariant.withValues(alpha: 0.45),
          ),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(color: scheme.primary, width: 1.5),
        ),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 18,
          vertical: 16,
        ),
      ),
      searchBarTheme: SearchBarThemeData(
        elevation: const WidgetStatePropertyAll(0),
        backgroundColor: WidgetStatePropertyAll(scheme.surfaceContainerHigh),
        side: const WidgetStatePropertyAll(BorderSide.none),
        padding: const WidgetStatePropertyAll(
          EdgeInsets.symmetric(horizontal: 14),
        ),
      ),
      dividerTheme: DividerThemeData(
        color: scheme.outlineVariant.withValues(alpha: 0.55),
        space: 1,
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(48, 48),
          padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 12),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(999),
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(48, 48),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(999),
          ),
        ),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(minimumSize: const Size(48, 48)),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: scheme.surfaceContainerLow,
        surfaceTintColor: Colors.transparent,
        showDragHandle: true,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: scheme.surfaceContainerHigh,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      ),
      textTheme: const TextTheme(
        headlineMedium: TextStyle(
          fontSize: 25,
          height: 1.35,
          fontWeight: FontWeight.w700,
        ),
        headlineSmall: TextStyle(
          fontSize: 21,
          height: 1.35,
          fontWeight: FontWeight.w600,
        ),
        titleLarge: TextStyle(fontSize: 19, fontWeight: FontWeight.w600),
        titleMedium: TextStyle(
          fontSize: 15.5,
          height: 1.4,
          fontWeight: FontWeight.w600,
        ),
        titleSmall: TextStyle(
          fontSize: 14,
          height: 1.4,
          fontWeight: FontWeight.w600,
        ),
        bodyLarge: TextStyle(fontSize: 16, height: 1.65),
        bodyMedium: TextStyle(fontSize: 14, height: 1.5),
        bodySmall: TextStyle(fontSize: 12, height: 1.4),
        labelLarge: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
        labelSmall: TextStyle(fontSize: 11, fontWeight: FontWeight.w500),
      ),
    );
  }
}

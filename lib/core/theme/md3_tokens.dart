import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';

/// Official Material Design 3 width breakpoints (left-closed, right-open).
/// Ref: `01-Foundations/layout.md`
enum Md3WindowSizeClass {
  compact,
  medium,
  expanded,
  large,
  extraLarge;

  bool get isCompact => this == Md3WindowSizeClass.compact;
  bool get isTwoPaneEligible => index >= Md3WindowSizeClass.expanded.index;
  bool get isLargeOrWider => index >= Md3WindowSizeClass.large.index;
}

class Md3Breakpoints {
  static const double medium = 600.0;
  static const double expanded = 840.0;
  static const double large = 1200.0;
  static const double extraLarge = 1600.0;

  static Md3WindowSizeClass ofWidth(double width) {
    if (width < medium) return Md3WindowSizeClass.compact;
    if (width < expanded) return Md3WindowSizeClass.medium;
    if (width < large) return Md3WindowSizeClass.expanded;
    if (width < extraLarge) return Md3WindowSizeClass.large;
    return Md3WindowSizeClass.extraLarge;
  }

  /// Compact uses 16dp leading/trailing margins; Medium+ use 24dp.
  static double pageMargin(double width) {
    return width < medium ? 16.0 : 24.0;
  }

  static const double paneSpacer = 24.0;

  /// Fixed pane width in multi-pane layouts: 360dp on Expanded, 412dp on Large/XL.
  static double fixedPaneWidth(double width) {
    return width < large ? 360.0 : 412.0;
  }

  /// Scales horizontal chip strip height cleanly under large accessibility font scales (up to 200%).
  static double scaledChipBarHeight(BuildContext context, [double base = 44.0]) {
    final scale = MediaQuery.textScalerOf(context).scale(1.0).clamp(1.0, 1.55);
    return base * scale;
  }
}

/// Strict MD3 tonal surface hierarchy replacing deprecated `surfaceTint`.
enum MD3SurfaceLevel {
  level0,
  level1,
  level2,
  level3,
  level4,
  level5;

  Color resolve(ColorScheme scheme, {bool amoledBlack = false}) {
    final isDark = scheme.brightness == Brightness.dark;
    switch (this) {
      case MD3SurfaceLevel.level0:
        if (isDark && amoledBlack) return const Color(0xFF000000);
        return isDark ? scheme.surface : scheme.surfaceContainerLowest;
      case MD3SurfaceLevel.level1:
        return isDark ? scheme.surfaceContainerLow : scheme.surfaceBright;
      case MD3SurfaceLevel.level2:
        return isDark ? scheme.surfaceContainer : scheme.surfaceContainerLow;
      case MD3SurfaceLevel.level3:
        return isDark ? scheme.surfaceContainerHigh : scheme.surfaceContainer;
      case MD3SurfaceLevel.level4:
        return scheme.surfaceContainerHigh;
      case MD3SurfaceLevel.level5:
        return scheme.surfaceContainerHighest;
    }
  }

  MD3SurfaceLevel stepUp() {
    final nextIdx = (index + 1).clamp(0, MD3SurfaceLevel.values.length - 1);
    return MD3SurfaceLevel.values[nextIdx];
  }
}

/// Official MD3 z-order elevation levels (`0..3` resting, `4..5` interactive hover/drag only).
class MD3Elevation {
  static const double level0 = 0.0;
  static const double level1 = 1.0;
  static const double level2 = 3.0;
  static const double level3 = 6.0;
  static const double level4 = 8.0;
  static const double level5 = 12.0;

  static double ofLevel(int level) => switch (level.clamp(0, 5)) {
    0 => level0,
    1 => level1,
    2 => level2,
    3 => level3,
    4 => level4,
    _ => level5,
  };
}

/// MD3 interaction state layer opacities.
class MD3StateLayer {
  static const double hover = 0.08;
  static const double focus = 0.10;
  static const double pressed = 0.10;
  static const double dragged = 0.16;
  static const double disabledContainer = 0.12;
  static const double disabledContent = 0.38;
  static const double scrim = 0.32;
}

/// Canonical AuraChroma MD3 spacing tokens (`space0..space800`).
class MD3Spacing {
  static const double space0 = 0.0;
  static const double space25 = 2.0;
  static const double space50 = 4.0;
  static const double space75 = 6.0;
  static const double space100 = 8.0;
  static const double space125 = 10.0;
  static const double space150 = 12.0;
  static const double space175 = 14.0;
  static const double space200 = 16.0;
  static const double space225 = 18.0;
  static const double space250 = 20.0;
  static const double space275 = 22.0;
  static const double space300 = 24.0;
  static const double space350 = 28.0;
  static const double space400 = 32.0;
  static const double space500 = 40.0;
  static const double space600 = 48.0;
  static const double space800 = 64.0;
}

/// 4dp spacing scale alias for existing feature layouts.
class Md3Spacing {
  static const double s2 = MD3Spacing.space25;
  static const double s4 = MD3Spacing.space50;
  static const double s8 = MD3Spacing.space100;
  static const double s12 = MD3Spacing.space150;
  static const double s16 = MD3Spacing.space200;
  static const double s24 = MD3Spacing.space300;
  static const double s32 = MD3Spacing.space400;

  /// M3 Cards spec horizontal/vertical collection gap (`02-Components/cards.md`).
  static const double cardHorizontalGap = MD3Spacing.space100;
  static const double cardVerticalGap = MD3Spacing.space150;
}

/// Canonical AuraChroma MD3 superellipse corner tokens.
class MD3Radius {
  static const double none = 0.0;
  static const double extraSmall = 4.0;
  static const double small = 8.0;
  static const double medium = 12.0;
  static const double large = 16.0;
  static const double largeIncreased = 20.0;
  static const double extraLarge = 28.0;
  static const double extraLargeIncreased = 32.0;
  static const double extraExtraLarge = 48.0;
  static const double full = 9999.0;

  static RoundedSuperellipseBorder superellipse(
    double radius, {
    BorderSide side = BorderSide.none,
  }) {
    return RoundedSuperellipseBorder(
      borderRadius: BorderRadius.circular(radius),
      side: side,
    );
  }
}

/// 10-step Material Design 3 Shape Scale (`01-Foundations/shape-system.md`).
class Md3Shapes {
  static const double none = MD3Radius.none;
  static const double extraSmall = MD3Radius.extraSmall;
  static const double small = MD3Radius.small;
  static const double medium = MD3Radius.medium;
  static const double large = MD3Radius.large;
  static const double largeIncreased = MD3Radius.largeIncreased;
  static const double extraLarge = MD3Radius.extraLarge;
  static const double extraLargeIncreased = MD3Radius.extraLargeIncreased;
  static const double extraExtraLarge = MD3Radius.extraExtraLarge;
  static const double full = MD3Radius.full;

  static BorderRadius rounded(double radius) => BorderRadius.circular(radius);

  static BorderRadius topRounded(double radius) => BorderRadius.vertical(
    top: Radius.circular(radius),
  );

  /// Concentric inner radius keeping optical alignment inside an outer container.
  static double concentricInner(double outerRadius, double inset) {
    return (outerRadius - inset).clamp(extraSmall, outerRadius);
  }

  /// Segmented list item shape (`02-Components/lists.md`: 16dp outer, 4dp inner).
  static BorderRadius segmentedItem(int index, int count) {
    if (count <= 1) return BorderRadius.circular(large);
    if (index == 0) {
      return const BorderRadius.vertical(
        top: Radius.circular(large),
        bottom: Radius.circular(extraSmall),
      );
    }
    if (index == count - 1) {
      return const BorderRadius.vertical(
        top: Radius.circular(extraSmall),
        bottom: Radius.circular(large),
      );
    }
    return BorderRadius.circular(extraSmall);
  }
}

/// Canonical MD3 durations (`short1..extraLong4`). Never hardcode `Duration` in UI widgets.
class MD3Duration {
  static const Duration short1 = Duration(milliseconds: 50);
  static const Duration short2 = Duration(milliseconds: 100);
  static const Duration short3 = Duration(milliseconds: 150);
  static const Duration short4 = Duration(milliseconds: 200);

  static const Duration medium1 = Duration(milliseconds: 250);
  static const Duration medium2 = Duration(milliseconds: 300);
  static const Duration medium3 = Duration(milliseconds: 350);
  static const Duration medium4 = Duration(milliseconds: 400);

  static const Duration long1 = Duration(milliseconds: 450);
  static const Duration long2 = Duration(milliseconds: 500);
  static const Duration long3 = Duration(milliseconds: 550);
  static const Duration long4 = Duration(milliseconds: 600);

  static const Duration extraLong1 = Duration(milliseconds: 700);
  static const Duration extraLong2 = Duration(milliseconds: 800);
  static const Duration extraLong3 = Duration(milliseconds: 900);
  static const Duration extraLong4 = Duration(milliseconds: 1000);
}

/// Canonical MD3 easing curves. Never hardcode `Curves.*` in UI widgets.
class MD3Easing {
  static const Curve emphasized = Cubic(0.2, 0.0, 0.0, 1.0);
  static const Curve emphasizedDecelerate = Cubic(0.05, 0.7, 0.1, 1.0);
  static const Curve emphasizedAccelerate = Cubic(0.3, 0.0, 0.8, 0.15);

  static const Curve standard = Cubic(0.2, 0.0, 0.0, 1.0);
  static const Curve standardDecelerate = Cubic(0.0, 0.0, 0.0, 1.0);
  static const Curve standardAccelerate = Cubic(0.3, 0.0, 1.0, 1.0);

  /// Spatial & Effect M3 expressive physics curves.
  static const Curve fastSpatial = Cubic(0.42, 1.67, 0.21, 0.90);
  static const Curve defaultSpatial = Cubic(0.38, 1.21, 0.22, 1.00);
  static const Curve fastEffects = Cubic(0.31, 0.94, 0.34, 1.00);
  static const Curve defaultEffects = Cubic(0.34, 0.80, 0.34, 1.00);
}

/// Spatial (`zeta < 1.0`) and critically damped Effects (`zeta == 1.0`) spring presets.
class MD3Spring {
  static final SpringDescription standardFastSpatial =
      SpringDescription.withDampingRatio(mass: 1, stiffness: 1400, ratio: 0.9);
  static final SpringDescription standardDefaultSpatial =
      SpringDescription.withDampingRatio(mass: 1, stiffness: 700, ratio: 0.9);
  static final SpringDescription expressiveFastSpatial =
      SpringDescription.withDampingRatio(mass: 1, stiffness: 800, ratio: 0.6);
  static final SpringDescription expressiveDefaultSpatial =
      SpringDescription.withDampingRatio(mass: 1, stiffness: 380, ratio: 0.8);

  /// FlClash liquid-glass sliding capsule lens spring.
  static final SpringDescription droplet =
      SpringDescription.withDampingRatio(mass: 1, stiffness: 165, ratio: 0.8);

  /// Tactile scale-down spring for interactive surfaces and buttons.
  static final SpringDescription tactilePress =
      SpringDescription.withDampingRatio(mass: 1, stiffness: 900, ratio: 0.78);

  /// Page transition spring (`prism_ui/lib/page_transition.dart`).
  static final SpringDescription routeTransition =
      SpringDescription.withDurationAndBounce(duration: MD3Duration.medium2);

  /// Critically damped (`zeta == 1.0`, zero overshoot) effects springs.
  static final SpringDescription fastEffects =
      SpringDescription.withDampingRatio(mass: 1, stiffness: 3800, ratio: 1.0);
  static final SpringDescription defaultEffects =
      SpringDescription.withDampingRatio(mass: 1, stiffness: 1600, ratio: 1.0);
  static final SpringDescription slowEffects =
      SpringDescription.withDampingRatio(mass: 1, stiffness: 800, ratio: 1.0);
}

/// Reduced-motion-safe helpers for resolving durations, curves, and interrupted springs.
class MD3Motion {
  static Duration resolveDuration(BuildContext context, Duration base) {
    return MediaQuery.disableAnimationsOf(context) ? Duration.zero : base;
  }

  static Curve resolveCurve(BuildContext context, Curve base) {
    return MediaQuery.disableAnimationsOf(context) ? Curves.linear : base;
  }

  static TickerFuture? runSpring(
    AnimationController controller,
    BuildContext context, {
    required double target,
    required SpringDescription spring,
    double? velocity,
  }) {
    if (MediaQuery.disableAnimationsOf(context)) {
      controller.value = target;
      return null;
    }
    return controller.animateWith(
      SpringSimulation(
        spring,
        controller.value,
        target,
        velocity ?? controller.velocity,
      ),
    );
  }
}

/// Motion physics & reduced-motion compatibility aliases (`Md3Motion`).
class Md3Motion {
  static const Duration fastSpatialDuration = MD3Duration.medium3;
  static const Duration defaultSpatialDuration = MD3Duration.long2;
  static const Duration fastEffectsDuration = MD3Duration.short3;
  static const Duration defaultEffectsDuration = MD3Duration.short4;

  static const Curve fastSpatialCurve = MD3Easing.fastSpatial;
  static const Curve defaultSpatialCurve = MD3Easing.defaultSpatial;
  static const Curve fastEffectsCurve = MD3Easing.fastEffects;
  static const Curve defaultEffectsCurve = MD3Easing.defaultEffects;

  static Duration duration(BuildContext context, Duration base) =>
      MD3Motion.resolveDuration(context, base);

  static Curve curve(BuildContext context, Curve base) =>
      MD3Motion.resolveCurve(context, base);
}

/// Convenience tabular-figures extension matching `aurachroma_md3`.
extension AuraTabularText on TextStyle {
  TextStyle get tabular => copyWith(
    fontFeatures: const [FontFeature.tabularFigures()],
  );
}

/// CJK language height (+7%) & tabular figures helpers (`01-Foundations/typography.md`).
class Md3Typography {
  static const double cjkLanguageHeightScale = 1.07;

  static TextTheme applyCjkLanguageHeight(TextTheme base) {
    TextStyle? scale(
      TextStyle? style,
      double fallbackRatio, {
      FontWeight? weight,
    }) {
      if (style == null) return null;
      final baseRatio = style.height ?? fallbackRatio;
      return style.copyWith(
        height: baseRatio * cjkLanguageHeightScale,
        fontWeight: weight ?? style.fontWeight,
      );
    }

    return base.copyWith(
      displayLarge: scale(base.displayLarge, 1.12),
      displayMedium: scale(base.displayMedium, 1.15),
      displaySmall: scale(base.displaySmall, 1.22),
      headlineLarge: scale(base.headlineLarge, 1.25),
      headlineMedium: scale(base.headlineMedium, 1.28),
      headlineSmall: scale(base.headlineSmall, 1.33, weight: FontWeight.w500),
      titleLarge: scale(base.titleLarge, 1.27, weight: FontWeight.w500),
      titleMedium: scale(base.titleMedium, 1.45, weight: FontWeight.w500),
      titleSmall: scale(base.titleSmall, 1.42, weight: FontWeight.w500),
      bodyLarge: scale(base.bodyLarge, 1.50),
      bodyMedium: scale(base.bodyMedium, 1.45),
      bodySmall: scale(base.bodySmall, 1.40),
      labelLarge: scale(base.labelLarge, 1.40, weight: FontWeight.w500),
      labelMedium: scale(base.labelMedium, 1.33, weight: FontWeight.w500),
      labelSmall: scale(base.labelSmall, 1.33, weight: FontWeight.w500),
    );
  }

  /// Applies emphasized weight (`w600` instead of blurry CJK `w800`) without altering size.
  static TextStyle? emphasized(TextStyle? style) {
    return style?.copyWith(fontWeight: FontWeight.w600);
  }

  /// Enables proportional-width avoidance for dynamic counters/ratings/latencies.
  static TextStyle? tabularFigures(TextStyle? style) {
    return style?.tabular;
  }
}

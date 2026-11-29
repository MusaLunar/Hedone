import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/theme/md3_tokens.dart';
import 'prism_motion.dart';

/// Enforces the AuraChroma GPU blur budget (`maxNestedDepth: 1` by default)
/// so nested frosted-glass surfaces degrade gracefully to tonal MD3 fills.
class GlassBudgetScope extends InheritedWidget {
  const GlassBudgetScope({
    super.key,
    this.maxNestedDepth = 1,
    this.currentDepth = 0,
    required super.child,
  });

  final int maxNestedDepth;
  final int currentDepth;

  static GlassBudgetScope? maybeOf(BuildContext context) {
    return context.dependOnInheritedWidgetOfExactType<GlassBudgetScope>();
  }

  static bool canUseGlass(BuildContext context) {
    final scope = maybeOf(context);
    if (scope == null) return true;
    return scope.currentDepth < scope.maxNestedDepth;
  }

  @override
  bool updateShouldNotify(GlassBudgetScope oldWidget) =>
      maxNestedDepth != oldWidget.maxNestedDepth ||
      currentDepth != oldWidget.currentDepth;
}

/// Increments [GlassBudgetScope.currentDepth] around an active `BackdropFilter` region.
class GlassBudgetDepthIncrement extends StatelessWidget {
  const GlassBudgetDepthIncrement({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final parent = GlassBudgetScope.maybeOf(context);
    return GlassBudgetScope(
      maxNestedDepth: parent?.maxNestedDepth ?? 1,
      currentDepth: (parent?.currentDepth ?? 0) + 1,
      child: child,
    );
  }
}

/// Propagates current [MD3SurfaceLevel] so nested [SurfaceCard]s auto-step cleanly.
class AuraSurfaceScope extends InheritedWidget {
  const AuraSurfaceScope({
    super.key,
    required this.level,
    required super.child,
  });

  final MD3SurfaceLevel level;

  static MD3SurfaceLevel of(BuildContext context) {
    return context
            .dependOnInheritedWidgetOfExactType<AuraSurfaceScope>()
            ?.level ??
        MD3SurfaceLevel.level0;
  }

  @override
  bool updateShouldNotify(AuraSurfaceScope oldWidget) =>
      level != oldWidget.level;
}

/// Adaptive superellipse container implementing AuraChroma MD3 surface elevation,
/// single-layer GPU glass budget, hover border emphasis, and RepaintBoundary-isolated
/// expandable content.
class SurfaceCard extends StatefulWidget {
  const SurfaceCard({
    super.key,
    this.level,
    this.restingElevation = 0,
    this.enableGlass = false,
    this.backgroundColor,
    this.padding = const EdgeInsetsDirectional.all(MD3Spacing.space200),
    this.cornerRadius = MD3Radius.large,
    this.borderSide,
    this.isExpanded = false,
    this.onExpansionChanged,
    this.onTap,
    this.onLongPress,
    this.interactiveScale = 0.985,
    this.enableHoverLift = false,
    this.semanticLabel,
    this.header,
    required this.child,
    this.expandedChild,
  }) : assert(restingElevation >= 0 && restingElevation <= 3);

  final MD3SurfaceLevel? level;
  final int restingElevation;
  final bool enableGlass;
  final Color? backgroundColor;
  final EdgeInsetsGeometry padding;
  final double cornerRadius;
  final BorderSide? borderSide;
  final bool isExpanded;
  final ValueChanged<bool>? onExpansionChanged;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final double interactiveScale;
  final bool enableHoverLift;
  final String? semanticLabel;
  final Widget? header;
  final Widget child;
  final Widget? expandedChild;

  @override
  State<SurfaceCard> createState() => _SurfaceCardState();
}

class _SurfaceCardState extends State<SurfaceCard> {
  bool _hovered = false;

  bool get _isInteractive =>
      widget.onTap != null ||
      widget.onLongPress != null ||
      widget.onExpansionChanged != null;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final parentLevel = AuraSurfaceScope.of(context);
    final effectiveLevel = widget.level ?? parentLevel.stepUp();

    final allowGlass = widget.enableGlass && GlassBudgetScope.canUseGlass(context);
    final restingFill = widget.backgroundColor ?? effectiveLevel.resolve(cs);
    final effectiveFill = allowGlass
        ? restingFill.withValues(alpha: isDark ? 0.76 : 0.84)
        : restingFill;

    final effectiveElevation = _hovered && widget.enableHoverLift
        ? MD3Elevation.level4
        : MD3Elevation.ofLevel(widget.restingElevation);

    final border = widget.borderSide ??
        (effectiveElevation <= 0
            ? BorderSide(
                color: _hovered && _isInteractive
                    ? cs.primary.withValues(alpha: 0.48)
                    : cs.outlineVariant.withValues(alpha: isDark ? 0.45 : 0.65),
                width: _hovered && _isInteractive ? 1.1 : 0.8,
              )
            : (isDark
                ? BorderSide(
                    color: Colors.white.withValues(alpha: 0.12),
                    width: 0.8,
                  )
                : BorderSide.none));

    final shape = MD3Radius.superellipse(widget.cornerRadius, side: border);
    final animDuration = MD3Motion.resolveDuration(context, MD3Duration.medium1);
    final animCurve =
        MD3Motion.resolveCurve(context, MD3Easing.emphasizedDecelerate);

    Widget content = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (widget.header != null) ...[
          widget.header!,
          const SizedBox(height: MD3Spacing.space100),
        ],
        widget.child,
        if (widget.expandedChild != null)
          RepaintBoundary(
            child: ClipRect(
              child: AnimatedCrossFade(
                duration: animDuration,
                sizeCurve: animCurve,
                firstCurve: animCurve,
                secondCurve: animCurve,
                crossFadeState: widget.isExpanded
                    ? CrossFadeState.showSecond
                    : CrossFadeState.showFirst,
                firstChild: const SizedBox(width: double.infinity, height: 0),
                secondChild: Padding(
                  padding: const EdgeInsetsDirectional.only(
                    top: MD3Spacing.space150,
                  ),
                  child: widget.expandedChild!,
                ),
              ),
            ),
          ),
      ],
    );

    content = Padding(padding: widget.padding, child: content);

    final VoidCallback? effectiveTap = widget.onTap ??
        (widget.onExpansionChanged != null
            ? () => widget.onExpansionChanged!(!widget.isExpanded)
            : null);

    Widget body = AuraSurfaceScope(
      level: effectiveLevel,
      child: Material(
        color: allowGlass ? Colors.transparent : effectiveFill,
        elevation: allowGlass ? 0 : effectiveElevation,
        surfaceTintColor: Colors.transparent,
        shadowColor: cs.shadow.withValues(alpha: isDark ? 0.42 : 0.18),
        shape: shape,
        clipBehavior: Clip.antiAlias,
        child: _isInteractive
            ? InkWell(
                customBorder: shape,
                onTap: effectiveTap,
                onLongPress: widget.onLongPress,
                hoverColor: cs.onSurface.withValues(alpha: MD3StateLayer.hover),
                highlightColor:
                    cs.onSurface.withValues(alpha: MD3StateLayer.pressed),
                child: content,
              )
            : content,
      ),
    );

    if (allowGlass) {
      body = DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(widget.cornerRadius),
          boxShadow: effectiveElevation > 0
              ? [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: isDark ? 0.34 : 0.12),
                    blurRadius: effectiveElevation * 3.2,
                    offset: Offset(0, effectiveElevation),
                  ),
                ]
              : null,
        ),
        child: ClipRSuperellipse(
          borderRadius: BorderRadius.circular(widget.cornerRadius),
          child: RepaintBoundary(
            child: BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
              child: DecoratedBox(
                decoration: ShapeDecoration(
                  color: effectiveFill,
                  shape: shape,
                ),
                child: GlassBudgetDepthIncrement(child: body),
              ),
            ),
          ),
        ),
      );
    }

    if (_isInteractive) {
      body = MouseRegion(
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: PrismElasticPress(
          scaleDown: widget.interactiveScale,
          child: body,
        ),
      );
    }

    if (widget.semanticLabel != null) {
      body = Semantics(label: widget.semanticLabel, child: body);
    }
    return body;
  }
}

/// Operate-mode section wrapper establishing generous vertical separation above
/// headings and tight association with section content.
class PageSection extends StatelessWidget {
  const PageSection({
    super.key,
    required this.title,
    this.subtitle,
    this.trailing,
    this.padding = EdgeInsetsDirectional.zero,
    required this.child,
  });

  final String title;
  final String? subtitle;
  final Widget? trailing;
  final EdgeInsetsGeometry padding;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;

    return Padding(
      padding: padding,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsetsDirectional.only(
              start: MD3Spacing.space50,
              end: MD3Spacing.space50,
              bottom: MD3Spacing.space100,
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: Md3Typography.emphasized(
                          theme.textTheme.titleSmall?.copyWith(
                            color: cs.primary,
                          ),
                        ),
                      ),
                      if (subtitle != null && subtitle!.isNotEmpty) ...[
                        const SizedBox(height: MD3Spacing.space25),
                        Text(
                          subtitle!,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: cs.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                ?trailing,
              ],
            ),
          ),
          child,
        ],
      ),
    );
  }
}

enum AuraStatusTone { ok, info, warning, error, neutral }

/// Semantic MD3 pill badge with strict container / `on*` contrast and optional
/// RepaintBoundary-isolated live status pulse.
class StatusBadge extends StatefulWidget {
  const StatusBadge({
    super.key,
    required this.label,
    this.tone = AuraStatusTone.neutral,
    this.icon,
    this.livePulse = false,
  });

  final String label;
  final AuraStatusTone tone;
  final IconData? icon;
  final bool livePulse;

  @override
  State<StatusBadge> createState() => _StatusBadgeState();
}

class _StatusBadgeState extends State<StatusBadge>
    with SingleTickerProviderStateMixin {
  AnimationController? _pulseController;

  @override
  void initState() {
    super.initState();
    _syncPulse();
  }

  @override
  void didUpdateWidget(covariant StatusBadge oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.livePulse != widget.livePulse) {
      _syncPulse();
    }
  }

  void _syncPulse() {
    if (widget.livePulse) {
      _pulseController ??= AnimationController(
        vsync: this,
        duration: MD3Duration.extraLong4,
      )..repeat(reverse: true);
    } else {
      _pulseController?.dispose();
      _pulseController = null;
    }
  }

  @override
  void dispose() {
    _pulseController?.dispose();
    super.dispose();
  }

  ({Color bg, Color fg}) _resolveTone(ColorScheme cs, bool isDark) {
    return switch (widget.tone) {
      AuraStatusTone.ok => (
        bg: isDark ? const Color(0xFF163829) : const Color(0xFFD8F3E4),
        fg: isDark ? const Color(0xFF8FE3B5) : const Color(0xFF0E5333),
      ),
      AuraStatusTone.warning => (
        bg: isDark ? const Color(0xFF3E2D0F) : const Color(0xFFFFECC6),
        fg: isDark ? const Color(0xFFF6C667) : const Color(0xFF6B4500),
      ),
      AuraStatusTone.error => (
        bg: cs.errorContainer,
        fg: cs.onErrorContainer,
      ),
      AuraStatusTone.info => (
        bg: cs.primaryContainer,
        fg: cs.onPrimaryContainer,
      ),
      AuraStatusTone.neutral => (
        bg: cs.surfaceContainerHighest,
        fg: cs.onSurfaceVariant,
      ),
    };
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final (:bg, :fg) = _resolveTone(cs, isDark);
    final disableAnim = MediaQuery.disableAnimationsOf(context);

    return DecoratedBox(
      decoration: ShapeDecoration(
        color: bg,
        shape: const StadiumBorder(),
      ),
      child: Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(
          MD3Spacing.space100,
          MD3Spacing.space25,
          MD3Spacing.space100,
          MD3Spacing.space25,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (widget.livePulse && _pulseController != null) ...[
              RepaintBoundary(
                child: AnimatedBuilder(
                  animation: _pulseController!,
                  builder: (context, _) {
                    final alpha = disableAnim
                        ? 1.0
                        : 0.45 + 0.55 * _pulseController!.value;
                    return Container(
                      width: 7,
                      height: 7,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: fg.withValues(alpha: alpha),
                      ),
                    );
                  },
                ),
              ),
              const SizedBox(width: MD3Spacing.space75),
            ] else if (widget.icon != null) ...[
              Icon(widget.icon, size: 13, color: fg),
              const SizedBox(width: MD3Spacing.space50),
            ],
            Flexible(
              child: Text(
                widget.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: (theme.textTheme.labelSmall ?? const TextStyle())
                    .tabular
                    .copyWith(color: fg, fontWeight: FontWeight.w600),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

enum FluidButtonVariant { filled, tonal, outlined, ghost, destructive }

enum FluidButtonSize { compact, medium, large }

/// Tactile AuraChroma action button with `PrismElasticPress`, strict `on*` contrast,
/// reduced-motion morphing loading indicator, and optional haptic feedback.
class FluidButton extends StatelessWidget {
  const FluidButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.variant = FluidButtonVariant.filled,
    this.size = FluidButtonSize.medium,
    this.isLoading = false,
    this.expanded = false,
    this.enableHaptics = false,
    this.cornerRadius = MD3Radius.full,
    this.semanticLabel,
    this.icon,
    this.trailingIcon,
  });

  final String label;
  final VoidCallback? onPressed;
  final FluidButtonVariant variant;
  final FluidButtonSize size;
  final bool isLoading;
  final bool expanded;
  final bool enableHaptics;
  final double cornerRadius;
  final String? semanticLabel;
  final IconData? icon;
  final IconData? trailingIcon;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final enabled = onPressed != null && !isLoading;

    final ({Color bg, Color fg, BorderSide side}) style = switch (variant) {
      FluidButtonVariant.filled => (
        bg: cs.primary,
        fg: cs.onPrimary,
        side: BorderSide.none,
      ),
      FluidButtonVariant.tonal => (
        bg: cs.secondaryContainer,
        fg: cs.onSecondaryContainer,
        side: BorderSide.none,
      ),
      FluidButtonVariant.outlined => (
        bg: Colors.transparent,
        fg: cs.primary,
        side: BorderSide(color: cs.outline, width: 1),
      ),
      FluidButtonVariant.ghost => (
        bg: Colors.transparent,
        fg: cs.primary,
        side: BorderSide.none,
      ),
      FluidButtonVariant.destructive => (
        bg: cs.errorContainer,
        fg: cs.onErrorContainer,
        side: BorderSide.none,
      ),
    };

    final effectiveBg = enabled
        ? style.bg
        : (variant == FluidButtonVariant.ghost ||
                variant == FluidButtonVariant.outlined
            ? Colors.transparent
            : cs.onSurface.withValues(alpha: MD3StateLayer.disabledContainer));
    final effectiveFg = enabled
        ? style.fg
        : cs.onSurface.withValues(alpha: MD3StateLayer.disabledContent);

    final (minHeight, hPad) = switch (size) {
      FluidButtonSize.compact => (38.0, MD3Spacing.space150),
      FluidButtonSize.medium => (44.0, MD3Spacing.space200),
      FluidButtonSize.large => (50.0, MD3Spacing.space300),
    };

    final shape = MD3Radius.superellipse(
      cornerRadius,
      side: enabled
          ? style.side
          : (variant == FluidButtonVariant.outlined
              ? BorderSide(
                  color: cs.onSurface.withValues(alpha: 0.12),
                  width: 1,
                )
              : BorderSide.none),
    );

    final inner = ConstrainedBox(
      constraints: BoxConstraints(
        minHeight: minHeight,
        minWidth: expanded ? double.infinity : 0,
      ),
      child: Padding(
        padding: EdgeInsetsDirectional.symmetric(
          horizontal: hPad,
          vertical: MD3Spacing.space100,
        ),
        child: Row(
          mainAxisSize: expanded ? MainAxisSize.max : MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (isLoading) ...[
              SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: effectiveFg,
                ),
              ),
              const SizedBox(width: MD3Spacing.space100),
            ] else if (icon != null) ...[
              Icon(icon, size: 18, color: effectiveFg),
              const SizedBox(width: MD3Spacing.space100),
            ],
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: (theme.textTheme.labelLarge ?? const TextStyle())
                    .tabular
                    .copyWith(color: effectiveFg, fontWeight: FontWeight.w600),
              ),
            ),
            if (trailingIcon != null) ...[
              const SizedBox(width: MD3Spacing.space75),
              Icon(trailingIcon, size: 18, color: effectiveFg),
            ],
          ],
        ),
      ),
    );

    return Semantics(
      button: true,
      enabled: enabled,
      label: semanticLabel ?? label,
      child: PrismElasticPress(
        scaleDown: 0.97,
        enabled: enabled,
        child: Material(
          color: effectiveBg,
          surfaceTintColor: Colors.transparent,
          shape: shape,
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            customBorder: shape,
            onTap: enabled
                ? () {
                    if (enableHaptics) {
                      HapticFeedback.selectionClick();
                    }
                    onPressed!();
                  }
                : null,
            child: inner,
          ),
        ),
      ),
    );
  }
}

/// Grouped MD3 inset list section (`16dp` outer / `4dp` inner superellipse corners).
class MotionListSection extends StatelessWidget {
  const MotionListSection({
    super.key,
    required this.children,
    this.gap = MD3Spacing.space25,
  });

  final List<Widget> children;
  final double gap;

  @override
  Widget build(BuildContext context) {
    if (children.isEmpty) return const SizedBox.shrink();
    final cs = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final fill = MD3SurfaceLevel.level1.resolve(cs);
    final border = BorderSide(
      color: cs.outlineVariant.withValues(alpha: isDark ? 0.38 : 0.55),
      width: 0.7,
    );

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < children.length; i++) ...[
          if (i > 0) SizedBox(height: gap),
          Material(
            color: fill,
            surfaceTintColor: Colors.transparent,
            shape: RoundedSuperellipseBorder(
              borderRadius: Md3Shapes.segmentedItem(i, children.length),
              side: border,
            ),
            clipBehavior: Clip.antiAlias,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 56),
              child: children[i],
            ),
          ),
        ],
      ],
    );
  }
}

/// AuraChroma interactive action row supporting toggle, radio, navigation, and custom slots.
class ActionTile extends StatelessWidget {
  const ActionTile({
    super.key,
    this.leading,
    required this.title,
    this.subtitle,
    this.badge,
    this.trailing,
    this.onTap,
    this.selected = false,
    this.enabled = true,
  });

  factory ActionTile.navigation({
    Key? key,
    Widget? leading,
    required Widget title,
    Widget? subtitle,
    Widget? badge,
    Widget? trailing,
    VoidCallback? onTap,
    bool enabled = true,
  }) {
    return ActionTile(
      key: key,
      leading: leading,
      title: title,
      subtitle: subtitle,
      badge: badge,
      trailing: trailing ?? const Icon(Icons.chevron_right_rounded),
      onTap: onTap,
      enabled: enabled,
    );
  }

  factory ActionTile.toggle({
    Key? key,
    Widget? leading,
    required Widget title,
    Widget? subtitle,
    Widget? badge,
    required bool value,
    required ValueChanged<bool>? onChanged,
  }) {
    return ActionTile(
      key: key,
      leading: leading,
      title: title,
      subtitle: subtitle,
      badge: badge,
      enabled: onChanged != null,
      onTap: onChanged == null ? null : () => onChanged(!value),
      trailing: Switch(value: value, onChanged: onChanged),
    );
  }

  factory ActionTile.radio({
    Key? key,
    Widget? leading,
    required Widget title,
    Widget? subtitle,
    Widget? badge,
    required bool selected,
    required VoidCallback? onSelected,
  }) {
    return ActionTile(
      key: key,
      leading: leading,
      title: title,
      subtitle: subtitle,
      badge: badge,
      selected: selected,
      enabled: onSelected != null,
      onTap: onSelected,
      trailing: Icon(
        selected
            ? Icons.radio_button_checked_rounded
            : Icons.radio_button_off_rounded,
      ),
    );
  }

  final Widget? leading;
  final Widget title;
  final Widget? subtitle;
  final Widget? badge;
  final Widget? trailing;
  final VoidCallback? onTap;
  final bool selected;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final titleColor = selected ? cs.primary : cs.onSurface;

    return InkWell(
      onTap: enabled ? onTap : null,
      child: Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(
          MD3Spacing.space200,
          MD3Spacing.space125,
          MD3Spacing.space250,
          MD3Spacing.space125,
        ),
        child: Row(
          children: [
            if (leading != null) ...[
              IconTheme(
                data: IconThemeData(
                  color: selected ? cs.primary : cs.onSurfaceVariant,
                  size: 22,
                ),
                child: leading!,
              ),
              const SizedBox(width: MD3Spacing.space200),
            ],
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  DefaultTextStyle(
                    style: (theme.textTheme.bodyLarge ?? const TextStyle())
                        .copyWith(
                      color: enabled
                          ? titleColor
                          : cs.onSurface.withValues(
                              alpha: MD3StateLayer.disabledContent,
                            ),
                      fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                    ),
                    child: title,
                  ),
                  if (subtitle != null) ...[
                    const SizedBox(height: MD3Spacing.space25),
                    DefaultTextStyle(
                      style: (theme.textTheme.bodySmall ?? const TextStyle())
                          .copyWith(color: cs.onSurfaceVariant),
                      child: subtitle!,
                    ),
                  ],
                ],
              ),
            ),
            if (badge != null) ...[
              const SizedBox(width: MD3Spacing.space100),
              badge!,
            ],
            if (trailing != null) ...[
              const SizedBox(width: MD3Spacing.space125),
              IconTheme(
                data: IconThemeData(
                  color: selected ? cs.primary : cs.onSurfaceVariant,
                ),
                child: trailing!,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

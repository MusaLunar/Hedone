import 'package:flutter/material.dart';

import '../../core/theme/md3_tokens.dart';
import 'prism_motion.dart';

/// Ported from FlClash / `prism_ui/lib/segmented_control.dart`.
///
/// Full-capsule sliding pill segmented control (`AnimatedAlign` thumb +
/// `AnimatedDefaultTextStyle` label transition) with RepaintBoundary thumb isolation.
class PrismSegmentedControl<T> extends StatelessWidget {
  const PrismSegmentedControl({
    super.key,
    required this.segments,
    required this.value,
    required this.onChanged,
  });

  static const double _height = 42;
  static const double _inset = 4;

  final List<(T, String)> segments;
  final T value;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final count = segments.length;
    final index = segments.indexWhere((s) => s.$1 == value);
    final thumbDuration = MD3Motion.resolveDuration(context, MD3Duration.medium1);
    final thumbCurve =
        MD3Motion.resolveCurve(context, MD3Easing.emphasizedDecelerate);
    final textDuration = MD3Motion.resolveDuration(context, MD3Duration.short4);
    final textScale = MediaQuery.textScalerOf(context).scale(1.0);
    final effectiveHeight =
        _height + (textScale - 1.0).clamp(0.0, 1.5) * 14.0;

    return Container(
      height: effectiveHeight,
      padding: const EdgeInsetsDirectional.all(_inset),
      decoration: ShapeDecoration(
        color: MD3SurfaceLevel.level3.resolve(cs),
        shape: StadiumBorder(
          side: BorderSide(
            color: cs.outlineVariant.withValues(alpha: 0.45),
            width: 0.8,
          ),
        ),
      ),
      child: Stack(
        children: [
          if (index >= 0)
            AnimatedAlign(
              duration: thumbDuration,
              curve: thumbCurve,
              alignment: AlignmentDirectional(
                count <= 1 ? 0 : index * 2 / (count - 1) - 1,
                0,
              ),
              child: FractionallySizedBox(
                widthFactor: count > 0 ? 1 / count : 1,
                heightFactor: 1,
                child: RepaintBoundary(
                  child: DecoratedBox(
                    decoration: ShapeDecoration(
                      color: cs.primary,
                      shape: const StadiumBorder(),
                      shadows: [
                        BoxShadow(
                          color: cs.primary.withValues(alpha: 0.20),
                          blurRadius: 8,
                          offset: const Offset(0, 2),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          Row(
            children: [
              for (final (option, label) in segments)
                Expanded(
                  child: PrismElasticPress(
                    scaleDown: 0.96,
                    enabled: option != value,
                    child: Semantics(
                      button: true,
                      selected: option == value,
                      label: label,
                      child: InkWell(
                        customBorder: const StadiumBorder(),
                        onTap: option == value ? null : () => onChanged(option),
                        child: Center(
                          child: Padding(
                            padding: const EdgeInsetsDirectional.symmetric(
                              horizontal: MD3Spacing.space75,
                            ),
                            child: AnimatedDefaultTextStyle(
                              duration: textDuration,
                              curve: thumbCurve,
                              style: (theme.textTheme.labelLarge ??
                                      const TextStyle())
                                  .copyWith(
                                color: option == value
                                    ? cs.onPrimary
                                    : cs.onSurfaceVariant,
                                fontWeight: option == value
                                    ? FontWeight.w600
                                    : FontWeight.w500,
                              ),
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Text(
                                  label,
                                  maxLines: 1,
                                  softWrap: false,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

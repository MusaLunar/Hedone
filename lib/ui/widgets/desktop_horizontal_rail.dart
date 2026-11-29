import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/theme/md3_tokens.dart';

/// Horizontal card rail tailored for desktop & touch:
/// supports mouse drag (via [HedoneScrollBehavior]), Shift+Wheel / horizontal
/// wheel scrolling, interactive hover scrollbar, and subtle start/end arrows.
class DesktopHorizontalCardRail extends StatefulWidget {
  const DesktopHorizontalCardRail({
    super.key,
    required this.height,
    required this.itemCount,
    required this.itemBuilder,
    this.itemSpacing = Md3Spacing.cardHorizontalGap,
    this.padding,
  });

  final double height;
  final int itemCount;
  final IndexedWidgetBuilder itemBuilder;
  final double itemSpacing;
  final EdgeInsetsGeometry? padding;

  @override
  State<DesktopHorizontalCardRail> createState() =>
      _DesktopHorizontalCardRailState();
}

class _DesktopHorizontalCardRailState extends State<DesktopHorizontalCardRail> {
  final ScrollController _controller = ScrollController();
  bool _canScrollStart = false;
  bool _canScrollEnd = false;
  bool _hovered = false;

  @override
  void initState() {
    super.initState();
    _controller.addListener(_syncArrowVisibility);
    WidgetsBinding.instance.addPostFrameCallback((_) => _syncArrowVisibility());
  }

  @override
  void didUpdateWidget(covariant DesktopHorizontalCardRail oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.itemCount != widget.itemCount) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _syncArrowVisibility());
    }
  }

  @override
  void dispose() {
    _controller.removeListener(_syncArrowVisibility);
    _controller.dispose();
    super.dispose();
  }

  void _syncArrowVisibility() {
    if (!mounted || !_controller.hasClients) return;
    final pos = _controller.position;
    final nextStart = pos.pixels > 2.0;
    final nextEnd = pos.maxScrollExtent - pos.pixels > 2.0;
    if (nextStart != _canScrollStart || nextEnd != _canScrollEnd) {
      setState(() {
        _canScrollStart = nextStart;
        _canScrollEnd = nextEnd;
      });
    }
  }

  void _handlePointerSignal(PointerSignalEvent event) {
    if (event is! PointerScrollEvent || !_controller.hasClients) return;
    final dx = event.scrollDelta.dx;
    final dy = event.scrollDelta.dy;
    final isShift = HardwareKeyboard.instance.isShiftPressed;

    double delta = 0.0;
    if (dx.abs() > 0.1) {
      delta = dx;
    } else if (isShift && dy.abs() > 0.1) {
      delta = dy;
    }
    if (delta == 0.0) return;

    final pos = _controller.position;
    final target = (pos.pixels + delta).clamp(0.0, pos.maxScrollExtent);
    if ((target - pos.pixels).abs() > 0.1) {
      _controller.jumpTo(target);
    }
  }

  Future<void> _scrollByViewport(int direction) async {
    if (!_controller.hasClients) return;
    final pos = _controller.position;
    final step =
        (pos.viewportDimension * 0.72).clamp(160.0, pos.viewportDimension);
    final target = (pos.pixels + direction * step).clamp(
      0.0,
      pos.maxScrollExtent,
    );
    if (MediaQuery.disableAnimationsOf(context)) {
      _controller.jumpTo(target);
      return;
    }
    await _controller.animateTo(
      target,
      duration: MD3Motion.resolveDuration(context, MD3Duration.medium1),
      curve: MD3Motion.resolveCurve(context, MD3Easing.emphasizedDecelerate),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final showButtons = _hovered && (_canScrollStart || _canScrollEnd);

    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: SizedBox(
        height: widget.height,
        child: Stack(
          children: [
            Listener(
              onPointerSignal: _handlePointerSignal,
              child: Scrollbar(
                controller: _controller,
                thumbVisibility: _hovered && (_canScrollStart || _canScrollEnd),
                interactive: true,
                child: ListView.separated(
                  controller: _controller,
                  scrollDirection: Axis.horizontal,
                  padding: widget.padding,
                  physics: const AlwaysScrollableScrollPhysics(),
                  itemCount: widget.itemCount,
                  separatorBuilder: (_, _) =>
                      SizedBox(width: widget.itemSpacing),
                  itemBuilder: widget.itemBuilder,
                ),
              ),
            ),
            if (_canScrollStart)
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: Padding(
                  padding: const EdgeInsetsDirectional.fromSTEB(
                    MD3Spacing.space50,
                    0,
                    0,
                    0,
                  ),
                  child: AnimatedOpacity(
                    opacity: showButtons ? 1.0 : 0.72,
                    duration: MD3Motion.resolveDuration(
                      context,
                      MD3Duration.short3,
                    ),
                    child: _RailArrowButton(
                      tooltip: '向左滚动',
                      icon: Icons.chevron_left_rounded,
                      backgroundColor: cs.surfaceContainerHigh,
                      foregroundColor: cs.onSurface,
                      onPressed: () => _scrollByViewport(-1),
                    ),
                  ),
                ),
              ),
            if (_canScrollEnd)
              Align(
                alignment: AlignmentDirectional.centerEnd,
                child: Padding(
                  padding: const EdgeInsetsDirectional.fromSTEB(
                    0,
                    0,
                    MD3Spacing.space50,
                    0,
                  ),
                  child: AnimatedOpacity(
                    opacity: showButtons ? 1.0 : 0.72,
                    duration: MD3Motion.resolveDuration(
                      context,
                      MD3Duration.short3,
                    ),
                    child: _RailArrowButton(
                      tooltip: '向右滚动',
                      icon: Icons.chevron_right_rounded,
                      backgroundColor: cs.surfaceContainerHigh,
                      foregroundColor: cs.onSurface,
                      onPressed: () => _scrollByViewport(1),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _RailArrowButton extends StatelessWidget {
  const _RailArrowButton({
    required this.tooltip,
    required this.icon,
    required this.backgroundColor,
    required this.foregroundColor,
    required this.onPressed,
  });

  final String tooltip;
  final IconData icon;
  final Color backgroundColor;
  final Color foregroundColor;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Material(
      color: backgroundColor.withValues(alpha: 0.92),
      elevation: 2,
      shadowColor: Colors.black.withValues(alpha: 0.25),
      shape: CircleBorder(
        side: BorderSide(color: cs.outlineVariant.withValues(alpha: 0.45)),
      ),
      child: IconButton(
        tooltip: tooltip,
        onPressed: onPressed,
        constraints: const BoxConstraints.tightFor(width: 34, height: 34),
        padding: EdgeInsetsDirectional.zero,
        iconSize: 20,
        icon: Icon(icon, color: foregroundColor),
      ),
    );
  }
}

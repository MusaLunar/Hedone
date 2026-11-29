import 'package:flutter/material.dart';

import '../../core/theme/md3_tokens.dart';
import '../prism/aura_components.dart';

/// M3 Skeleton Loader grid (`01-Foundations/motion.md`: diagonal top-left to bottom-right pulse).
class Md3SkeletonGrid extends StatefulWidget {
  const Md3SkeletonGrid({
    super.key,
    this.itemCount = 12,
    this.padding = const EdgeInsetsDirectional.fromSTEB(
      MD3Spacing.space200,
      MD3Spacing.space100,
      MD3Spacing.space200,
      MD3Spacing.space300,
    ),
  });

  final int itemCount;
  final EdgeInsetsGeometry padding;

  @override
  State<Md3SkeletonGrid> createState() => _Md3SkeletonGridState();
}

class _Md3SkeletonGridState extends State<Md3SkeletonGrid>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: MD3Duration.extraLong4,
    )..repeat(reverse: true);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      if (_controller.isAnimating) {
        _controller.stop();
      }
    } else if (!_controller.isAnimating) {
      _controller.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final disableAnim = MediaQuery.disableAnimationsOf(context);
    final shape = RoundedSuperellipseBorder(
      borderRadius: BorderRadius.circular(MD3Radius.medium),
      side: BorderSide(
        color: cs.outlineVariant.withValues(alpha: 0.35),
        width: 0.8,
      ),
    );

    return GridView.builder(
      padding: widget.padding,
      physics: const NeverScrollableScrollPhysics(),
      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
        maxCrossAxisExtent: 196,
        mainAxisSpacing: Md3Spacing.cardVerticalGap,
        crossAxisSpacing: Md3Spacing.cardHorizontalGap,
        childAspectRatio: 0.62,
      ),
      itemCount: widget.itemCount,
      itemBuilder: (_, index) {
        return RepaintBoundary(
          child: AnimatedBuilder(
            animation: _controller,
            builder: (context, _) {
              final phase = disableAnim
                  ? 0.5
                  : ((_controller.value + (index % 4) * 0.14) % 1.0);
              final alpha = 0.45 + 0.35 * (1.0 - (phase - 0.5).abs() * 2.0);
              return Material(
                color: MD3SurfaceLevel.level1.resolve(cs),
                surfaceTintColor: Colors.transparent,
                shape: shape,
                clipBehavior: Clip.antiAlias,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Container(
                        color: cs.surfaceContainerHighest.withValues(alpha: alpha),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsetsDirectional.all(MD3Spacing.space150),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Container(
                            height: 12,
                            width: double.infinity,
                            decoration: BoxDecoration(
                              color: cs.surfaceContainerHigh.withValues(alpha: alpha),
                              borderRadius: BorderRadius.circular(
                                MD3Radius.extraSmall,
                              ),
                            ),
                          ),
                          const SizedBox(height: MD3Spacing.space100),
                          Container(
                            height: 10,
                            width: 90,
                            decoration: BoxDecoration(
                              color: cs.surfaceContainerHigh.withValues(alpha: alpha),
                              borderRadius: BorderRadius.circular(
                                MD3Radius.extraSmall,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        );
      },
    );
  }
}

/// Material Design 3 empty/loading/error placeholder with actionable recovery CTA.
class AsyncStatePlaceholder extends StatelessWidget {
  const AsyncStatePlaceholder({
    super.key,
    required this.isLoading,
    required this.error,
    required this.isEmpty,
    required this.onRetry,
    this.emptyTitle = '暂无内容',
    this.emptySubtitle = '试试切换分类或下拉刷新',
    this.actionLabel,
    this.onAction,
    this.useSkeletonOnLoad = false,
  });

  final bool isLoading;
  final String? error;
  final bool isEmpty;
  final VoidCallback onRetry;
  final String emptyTitle;
  final String emptySubtitle;
  final String? actionLabel;
  final VoidCallback? onAction;
  final bool useSkeletonOnLoad;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    if (isLoading && isEmpty) {
      if (useSkeletonOnLoad) {
        return const Md3SkeletonGrid();
      }
      return Center(
        child: Padding(
          padding: const EdgeInsetsDirectional.all(MD3Spacing.space400),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const CircularProgressIndicator(),
              const SizedBox(height: MD3Spacing.space200),
              Text('正在加载漫画数据...', style: textTheme.bodyMedium),
            ],
          ),
        ),
      );
    }

    if (error != null && isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsetsDirectional.all(MD3Spacing.space300),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: SurfaceCard(
              backgroundColor: cs.errorContainer,
              borderSide: BorderSide(
                color: cs.error.withValues(alpha: 0.35),
                width: 0.8,
              ),
              padding: const EdgeInsetsDirectional.all(MD3Spacing.space300),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.cloud_off_rounded,
                    size: 40,
                    color: cs.onErrorContainer,
                  ),
                  const SizedBox(height: MD3Spacing.space150),
                  Text(
                    '加载失败',
                    style: textTheme.titleMedium?.copyWith(
                      color: cs.onErrorContainer,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: MD3Spacing.space100),
                  Text(
                    error!,
                    textAlign: TextAlign.center,
                    maxLines: 4,
                    overflow: TextOverflow.ellipsis,
                    style: textTheme.bodySmall?.copyWith(
                      color: cs.onErrorContainer,
                    ),
                  ),
                  const SizedBox(height: MD3Spacing.space200),
                  FluidButton(
                    label: '重新加载',
                    icon: Icons.refresh_rounded,
                    variant: FluidButtonVariant.destructive,
                    onPressed: onRetry,
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    if (isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsetsDirectional.all(MD3Spacing.space300),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 380),
            child: SurfaceCard(
              level: MD3SurfaceLevel.level1,
              padding: const EdgeInsetsDirectional.all(MD3Spacing.space300),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.auto_stories_outlined,
                    size: 44,
                    color: cs.onSurfaceVariant,
                  ),
                  const SizedBox(height: MD3Spacing.space150),
                  Text(
                    emptyTitle,
                    textAlign: TextAlign.center,
                    style: textTheme.titleMedium,
                  ),
                  if (emptySubtitle.isNotEmpty) ...[
                    const SizedBox(height: MD3Spacing.space50),
                    Text(
                      emptySubtitle,
                      textAlign: TextAlign.center,
                      style: textTheme.bodySmall?.copyWith(
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                  ],
                  if (actionLabel != null && onAction != null) ...[
                    const SizedBox(height: MD3Spacing.space200),
                    FluidButton(
                      label: actionLabel!,
                      variant: FluidButtonVariant.tonal,
                      onPressed: onAction,
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      );
    }

    return const SizedBox.shrink();
  }
}

/// Non-destructive inline error banner shown when cached items remain visible.
class InlineErrorBanner extends StatelessWidget {
  const InlineErrorBanner({
    super.key,
    required this.message,
    required this.onRetry,
  });

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return SurfaceCard(
      backgroundColor: cs.errorContainer,
      cornerRadius: MD3Radius.medium,
      borderSide: BorderSide(
        color: cs.error.withValues(alpha: 0.30),
        width: 0.8,
      ),
      padding: const EdgeInsetsDirectional.symmetric(
        horizontal: MD3Spacing.space200,
        vertical: MD3Spacing.space100,
      ),
      child: Row(
        children: [
          Icon(
            Icons.warning_amber_rounded,
            color: cs.onErrorContainer,
            size: 20,
          ),
          const SizedBox(width: MD3Spacing.space150),
          Expanded(
            child: Text(
              message,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context)
                  .textTheme
                  .bodySmall
                  ?.copyWith(color: cs.onErrorContainer),
            ),
          ),
          FluidButton(
            label: '重试',
            size: FluidButtonSize.compact,
            variant: FluidButtonVariant.ghost,
            onPressed: onRetry,
          ),
        ],
      ),
    );
  }
}

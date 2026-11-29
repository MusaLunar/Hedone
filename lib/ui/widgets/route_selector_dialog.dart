import 'package:flutter/material.dart';

import '../../core/network/source_route_models.dart';
import '../../core/theme/md3_tokens.dart';
import '../prism/aura_components.dart';

/// Shared AuraChroma MD3 route probing & selection dialog used across
/// JMComic API routes, JMComic image CDN shunts, and E-Hentai/ExHentai nodes.
Future<void> showUnifiedRouteSelectorDialog({
  required BuildContext context,
  required String title,
  required List<RouteNodeOption> Function() buildOptions,
  required bool Function() isCompleted,
  required String Function() currentSummary,
  required void Function(VoidCallback refreshDialog) onStartProbe,
  required Future<void> Function(RouteNodeOption option) onSelectNode,
  bool popOnSelect = true,
  bool sortByLatency = true,
  String probingHeadline = '正在并发探测节点延迟...',
  String probingBadgeText = '测速中',
  String completedBadgeText = '测速完成',
  String timeoutText = '超时',
  String Function(RouteNodeOption fastest)? fastestActionLabel,
  Future<void> Function(RouteNodeOption fastest)? onApplyFastest,
  Widget Function(BuildContext dialogCtx, VoidCallback refreshDialog)?
  headerBuilder,
  String? customFieldLabel,
  String? customFieldHint,
  String? customSubmitLabel,
  Future<void> Function(String rawInput)? onSubmitCustom,
  String? secondaryActionLabel,
  Future<void> Function(VoidCallback refreshDialog)? onSecondaryAction,
  double dialogWidth = 420,
}) async {
  final hasCustomInput = customFieldLabel != null && onSubmitCustom != null;
  final customCtrl = hasCustomInput ? TextEditingController() : null;
  var started = false;

  try {
    await showDialog<void>(
      context: context,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setDialogState) {
            void safeRefresh() {
              if (ctx.mounted) {
                setDialogState(() {});
              }
            }

            if (!started) {
              started = true;
              onStartProbe(safeRefresh);
            }

            final rawOptions = buildOptions();
            final options = sortByLatency
                ? sortRouteNodes(rawOptions)
                : List<RouteNodeOption>.from(rawOptions);
            final completed = isCompleted();
            final fastest = pickFastestRouteNode(options);
            final cs = Theme.of(ctx).colorScheme;
            final textTheme = Theme.of(ctx).textTheme;

            return AlertDialog(
              title: Text(title),
              content: SizedBox(
                width: dialogWidth,
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (headerBuilder != null) ...[
                        headerBuilder(ctx, safeRefresh),
                        const SizedBox(height: MD3Spacing.space100),
                      ],
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              currentSummary(),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: Md3Typography.tabularFigures(
                                textTheme.bodySmall,
                              ),
                            ),
                          ),
                          const SizedBox(width: MD3Spacing.space100),
                          StatusBadge(
                            label: completed
                                ? completedBadgeText
                                : probingBadgeText,
                            tone: completed
                                ? AuraStatusTone.ok
                                : AuraStatusTone.info,
                            livePulse: !completed,
                          ),
                        ],
                      ),
                      const SizedBox(height: MD3Spacing.space100),
                      if (options.isEmpty)
                        Padding(
                          padding: const EdgeInsetsDirectional.symmetric(
                            vertical: MD3Spacing.space200,
                          ),
                          child: Row(
                            children: [
                              const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              ),
                              const SizedBox(width: MD3Spacing.space150),
                              Expanded(
                                child: Text(
                                  probingHeadline,
                                  style: textTheme.bodySmall,
                                ),
                              ),
                            ],
                          ),
                        )
                      else
                        ...options.map((node) {
                          final ms = node.latencyMs;
                          final (
                            String badgeText,
                            AuraStatusTone tone,
                            Color dotColor,
                            bool pulsing,
                          ) = switch (node.latencyTone) {
                            RouteLatencyTone.probing => (
                              probingBadgeText,
                              AuraStatusTone.neutral,
                              cs.onSurfaceVariant,
                              true,
                            ),
                            RouteLatencyTone.ok => (
                              '${ms}ms',
                              AuraStatusTone.ok,
                              cs.primary,
                              false,
                            ),
                            RouteLatencyTone.warning => (
                              '${ms}ms',
                              AuraStatusTone.warning,
                              cs.tertiary,
                              false,
                            ),
                            RouteLatencyTone.error => (
                              timeoutText,
                              AuraStatusTone.error,
                              cs.error,
                              false,
                            ),
                          };
                          return ListTile(
                            dense: options.length >= 6,
                            selected: node.isSelected,
                            leading: Icon(
                              Icons.circle,
                              size: 12,
                              color: dotColor,
                            ),
                            title: Text(
                              node.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            subtitle: Text(
                              node.subtitle,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: Md3Typography.tabularFigures(null),
                            ),
                            trailing: StatusBadge(
                              label: node.badgeNote != null
                                  ? '${node.badgeNote} · $badgeText'
                                  : badgeText,
                              tone: tone,
                              livePulse: pulsing,
                            ),
                            onTap: () async {
                              await onSelectNode(node);
                              if (popOnSelect && ctx.mounted) {
                                Navigator.pop(ctx);
                              } else {
                                safeRefresh();
                              }
                            },
                          );
                        }),
                      if (fastest != null &&
                          fastestActionLabel != null &&
                          onApplyFastest != null) ...[
                        const SizedBox(height: MD3Spacing.space100),
                        FluidButton(
                          label: fastestActionLabel(fastest),
                          icon: Icons.auto_fix_high_rounded,
                          expanded: true,
                          onPressed: () async {
                            await onApplyFastest(fastest);
                            if (popOnSelect && ctx.mounted) {
                              Navigator.pop(ctx);
                            } else {
                              safeRefresh();
                            }
                          },
                        ),
                      ],
                      if (hasCustomInput && customCtrl != null) ...[
                        const Divider(),
                        TextField(
                          controller: customCtrl,
                          decoration: InputDecoration(
                            labelText: customFieldLabel,
                            hintText: customFieldHint,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              actions: [
                if (secondaryActionLabel != null && onSecondaryAction != null)
                  TextButton(
                    onPressed: () async {
                      await onSecondaryAction(safeRefresh);
                      safeRefresh();
                    },
                    child: Text(secondaryActionLabel),
                  ),
                TextButton(
                  onPressed: () {
                    onStartProbe(safeRefresh);
                    safeRefresh();
                  },
                  child: const Text('重新测速'),
                ),
                TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('关闭'),
                ),
                if (hasCustomInput && customCtrl != null)
                  FilledButton(
                    onPressed: () async {
                      final manual = customCtrl.text.trim();
                      if (manual.isNotEmpty) {
                        await onSubmitCustom(manual);
                      }
                      if (ctx.mounted) Navigator.pop(ctx);
                    },
                    child: Text(customSubmitLabel ?? '使用自定义'),
                  ),
              ],
            );
          },
        );
      },
    );
  } finally {
    customCtrl?.dispose();
  }
}

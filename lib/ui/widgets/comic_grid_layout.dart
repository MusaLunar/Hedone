import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/storage/local_store.dart';
import '../../core/theme/md3_tokens.dart';

/// Supported grid column options (`0` means responsive auto-fit).
const List<int> kGridColumnOptions = [0, 2, 3, 4, 5];

String gridColumnsLabel(int columns) => columns == 0 ? '自动' : '$columns 列';

class ComicCardMetrics {
  const ComicCardMetrics({
    required this.columnCount,
    required this.width,
    required this.height,
    required this.spacing,
    required this.aspectRatio,
  });

  final int columnCount;
  final double width;
  final double height;
  final double spacing;
  final double aspectRatio;
}

/// Computes card dimensions for horizontal strips so they track [gridColumns]
/// (`0` auto or `2..5`) consistently with [buildComicGridDelegate].
ComicCardMetrics computeComicCardMetrics({
  required double availableWidth,
  required int gridColumns,
  double maxCrossAxisExtent = 196,
  double textScale = 1.0,
}) {
  final safeWidth = availableWidth > 0 ? availableWidth : 360.0;
  final int cols;
  final double spacing;
  final double aspectRatio;

  if (gridColumns >= 2 && gridColumns <= 5) {
    cols = gridColumns;
    spacing =
        gridColumns >= 4 ? Md3Spacing.s8 : Md3Spacing.cardHorizontalGap;
    aspectRatio = switch (gridColumns) {
      5 => 0.56,
      4 => 0.59,
      _ => 0.62,
    };
  } else {
    spacing = Md3Spacing.cardHorizontalGap;
    aspectRatio = 0.62;
    cols = ((safeWidth + spacing) / (maxCrossAxisExtent + spacing))
        .ceil()
        .clamp(2, 6);
  }

  final rawWidth = (safeWidth - spacing * (cols - 1)) / cols;
  final width = rawWidth.clamp(62.0, 220.0);
  final naturalHeight = width / aspectRatio;
  final textFloor = textScale > 1.25
      ? 144.0 + (textScale - 1.0) * 32.0
      : 120.0;
  final height = math.max(naturalHeight, textFloor);

  return ComicCardMetrics(
    columnCount: cols,
    width: width,
    height: height,
    spacing: spacing,
    aspectRatio: aspectRatio,
  );
}

SliverGridDelegate buildComicGridDelegate(
  int gridColumns, {
  double maxCrossAxisExtent = 196,
}) {
  if (gridColumns >= 2 && gridColumns <= 5) {
    final spacing = gridColumns >= 4 ? Md3Spacing.s8 : Md3Spacing.cardHorizontalGap;
    final aspect = switch (gridColumns) {
      5 => 0.56,
      4 => 0.59,
      _ => 0.62,
    };
    return SliverGridDelegateWithFixedCrossAxisCount(
      crossAxisCount: gridColumns,
      mainAxisSpacing: spacing,
      crossAxisSpacing: spacing,
      childAspectRatio: aspect,
    );
  }
  return SliverGridDelegateWithMaxCrossAxisExtent(
    maxCrossAxisExtent: maxCrossAxisExtent,
    mainAxisSpacing: Md3Spacing.cardVerticalGap,
    crossAxisSpacing: Md3Spacing.cardHorizontalGap,
    childAspectRatio: 0.62,
  );
}

Future<void> showGridColumnsSheet(BuildContext context, LocalStore store) async {
  await showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (ctx) {
      final horizontal = Md3Breakpoints.pageMargin(MediaQuery.sizeOf(ctx).width);
      return SafeArea(
        child: Padding(
          padding: EdgeInsetsDirectional.fromSTEB(
            horizontal,
            0,
            horizontal,
            MD3Spacing.space300,
          ),
          child: Center(
            widthFactor: 1,
            heightFactor: 1,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 480),
              child: ListenableBuilder(
                listenable: store,
                builder: (ctx, _) {
                  return Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '网格排版列数',
                        style: Md3Typography.emphasized(
                          Theme.of(ctx).textTheme.titleMedium,
                        ),
                      ),
                      const SizedBox(height: Md3Spacing.s4),
                      Text(
                        '可固定为 2 至 5 列，或恢复根据窗口宽度自动适配',
                        style: Theme.of(ctx).textTheme.bodySmall?.copyWith(
                              color: Theme.of(ctx).colorScheme.onSurfaceVariant,
                            ),
                      ),
                      const SizedBox(height: Md3Spacing.s16),
                      Wrap(
                        spacing: Md3Spacing.s8,
                        runSpacing: Md3Spacing.s8,
                        children: kGridColumnOptions.map((cols) {
                          return ChoiceChip(
                            selected: store.gridColumns == cols,
                            label: Text(gridColumnsLabel(cols)),
                            onSelected: (_) {
                              store.setGridColumns(cols);
                              Navigator.pop(ctx);
                            },
                          );
                        }).toList(),
                      ),
                    ],
                  );
                },
              ),
            ),
          ),
        ),
      );
    },
  );
}

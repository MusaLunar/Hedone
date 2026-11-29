import 'package:flutter/material.dart';

import '../../core/theme/md3_tokens.dart';
import '../prism/aura_components.dart';

/// M3 Section header aligned to the 4dp spacing grid.
class Md3SectionHeader extends StatelessWidget {
  const Md3SectionHeader(
    this.title, {
    super.key,
    this.trailing,
  });

  final String title;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(
        MD3Spacing.space50,
        MD3Spacing.space200,
        MD3Spacing.space50,
        MD3Spacing.space100,
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              title,
              style: Theme.of(context).textTheme.titleSmall?.copyWith(
                    color: cs.primary,
                    fontWeight: FontWeight.w600,
                  ),
            ),
          ),
          ?trailing,
        ],
      ),
    );
  }
}

/// M3 Expressive segmented list group delegating to [MotionListSection].
class Md3SegmentedListGroup extends StatelessWidget {
  const Md3SegmentedListGroup({
    super.key,
    required this.children,
  });

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return MotionListSection(children: children);
  }
}

/// Standard M3 list tile adhering to 16dp leading / 24dp trailing directional padding.
class Md3ListTile extends StatelessWidget {
  const Md3ListTile({
    super.key,
    this.leading,
    required this.title,
    this.subtitle,
    this.trailing,
    this.onTap,
    this.selected = false,
  });

  final Widget? leading;
  final Widget title;
  final Widget? subtitle;
  final Widget? trailing;
  final VoidCallback? onTap;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return ListTile(
      selected: selected,
      selectedTileColor: cs.primaryContainer,
      selectedColor: cs.onPrimaryContainer,
      contentPadding: const EdgeInsetsDirectional.only(
        start: MD3Spacing.space200,
        end: MD3Spacing.space300,
        top: MD3Spacing.space50,
        bottom: MD3Spacing.space50,
      ),
      leading: leading,
      title: title,
      subtitle: subtitle,
      trailing: trailing,
      onTap: onTap,
    );
  }
}

import 'package:flutter/material.dart';

import '../../core/app_dependencies.dart';
import '../../core/theme/md3_tokens.dart';
import '../../core/update/github_release_checker.dart';
import '../../domain/models/comic_source.dart';
import '../../domain/models/download_task.dart';
import '../features/downloads/downloads_screen.dart';
import '../features/explore/explore_screen.dart';
import '../features/library/library_screen.dart';
import '../features/search/search_screen.dart';
import '../features/settings/settings_screen.dart';
import '../prism/prism_motion.dart';
import '../prism/prism_navigation_dock.dart';
import '../prism/prism_sidebar.dart';
import '../widgets/app_update_dialog.dart';

class _DestinationSpec {
  const _DestinationSpec({
    required this.icon,
    required this.selectedIcon,
    required this.label,
  });

  final IconData icon;
  final IconData selectedIcon;
  final String label;
}

/// Responsive shell combining the liquid-glass floating capsule dock and
/// collapsible animated sidebar (`lib/ui/prism/`).
/// - Default (`floatingNavBar == true`) or Compact (`< 600dp`): Floating [PrismNavigationDock].
///   - On `>= 600dp` widths, pairs a single detached [PrismGlassActionOrb] beside
///     the dock for instant Dark/Light switching without duplicating AppBar buttons.
/// - Wide (`>= 600dp`) with `floatingNavBar == false`: Animated [PrismSidebar]
///   (`68dp <-> 220dp`) with the single Dark/Light toggle pinned to the footer.
class AdaptiveShell extends StatefulWidget {
  const AdaptiveShell({
    super.key,
    required this.deps,
    this.enableAutoUpdateCheck,
    this.updateCheckerOverride,
    this.onOpenUpdateUrl,
  });

  final AppDependencies deps;
  final bool? enableAutoUpdateCheck;
  final Future<UpdateCheckResult> Function()? updateCheckerOverride;
  final Future<void> Function(String url)? onOpenUpdateUrl;

  @override
  State<AdaptiveShell> createState() => _AdaptiveShellState();
}

class _AdaptiveShellState extends State<AdaptiveShell>
    with SingleTickerProviderStateMixin {
  int _selectedIndex = 0;
  SearchRequest? _searchRequest;
  int _searchTokenCounter = 0;
  bool? _railExpandedOverride;
  bool _updateCheckStarted = false;
  GithubReleaseInfo? _pendingUpdateRelease;

  late final AnimationController _tabAnimController = AnimationController(
    vsync: this,
    duration: fadeTabDuration,
    value: 1.0,
  );
  late final CurvedAnimation _tabAnimCurve = CurvedAnimation(
    parent: _tabAnimController,
    curve: fadeTabCurve,
  );

  static const List<_DestinationSpec> _destinationSpecs = [
    _DestinationSpec(
      icon: Icons.explore_outlined,
      selectedIcon: Icons.explore_rounded,
      label: '探索',
    ),
    _DestinationSpec(
      icon: Icons.search_outlined,
      selectedIcon: Icons.search_rounded,
      label: '搜索',
    ),
    _DestinationSpec(
      icon: Icons.bookmarks_outlined,
      selectedIcon: Icons.bookmarks_rounded,
      label: '书架',
    ),
    _DestinationSpec(
      icon: Icons.download_outlined,
      selectedIcon: Icons.download_rounded,
      label: '下载',
    ),
    _DestinationSpec(
      icon: Icons.settings_outlined,
      selectedIcon: Icons.settings_rounded,
      label: '设置',
    ),
  ];

  @override
  void initState() {
    super.initState();
    widget.deps.store.addListener(_onStoreChanged);
    widget.deps.appLockController.addListener(_onLockChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _maybeCheckUpdateOnStartup();
      }
    });
  }

  @override
  void dispose() {
    widget.deps.store.removeListener(_onStoreChanged);
    widget.deps.appLockController.removeListener(_onLockChanged);
    _tabAnimCurve.dispose();
    _tabAnimController.dispose();
    super.dispose();
  }

  void _onStoreChanged() {
    if (mounted) setState(() {});
  }

  void _onLockChanged() {
    final pending = _pendingUpdateRelease;
    if (pending != null && !widget.deps.appLockController.isLocked && mounted) {
      _pendingUpdateRelease = null;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted &&
            !widget.deps.appLockController.isLocked &&
            !pending.isVersionIgnored(widget.deps.store.ignoredUpdateVersion)) {
          showAppUpdateDialog(
            context,
            release: pending,
            store: widget.deps.store,
            onOpenUrl: widget.onOpenUpdateUrl,
          );
        }
      });
    }
  }

  Future<void> _maybeCheckUpdateOnStartup() async {
    if (_updateCheckStarted) return;
    _updateCheckStarted = true;
    final enabled =
        widget.enableAutoUpdateCheck ?? !widget.deps.store.inMemoryOnly;
    if (!enabled || !widget.deps.store.autoCheckUpdate) return;

    try {
      final result = widget.updateCheckerOverride != null
          ? await widget.updateCheckerOverride!()
          : await GithubReleaseChecker(
              widget.deps.httpClient.dio,
            ).checkLatestRelease();
      if (!mounted) return;
      if (result.status != UpdateCheckStatus.updateAvailable ||
          result.release == null) {
        return;
      }
      final release = result.release!;
      if (release.isVersionIgnored(widget.deps.store.ignoredUpdateVersion)) {
        return;
      }
      if (widget.deps.appLockController.isLocked) {
        _pendingUpdateRelease = release;
        return;
      }
      await showAppUpdateDialog(
        context,
        release: release,
        store: widget.deps.store,
        onOpenUrl: widget.onOpenUpdateUrl,
      );
    } catch (_) {
      // Startup update check is strictly best-effort and silent on errors.
    }
  }

  void _selectTab(int idx) {
    if (idx == _selectedIndex) return;
    setState(() {
      _selectedIndex = idx;
    });
    _tabAnimController.forward(from: 0.0);
  }

  void _navigateToTagSearch(ComicSource source, String tagQuery) {
    final tabChanged = _selectedIndex != 1;
    setState(() {
      _searchTokenCounter++;
      _searchRequest = SearchRequest(
        source: source,
        query: tagQuery,
        token: _searchTokenCounter,
      );
      if (tabChanged) {
        _selectedIndex = 1;
      }
    });
    if (tabChanged) {
      _tabAnimController.forward(from: 0.0);
    }
  }

  void _navigateToScopedSearch(SourceScope scope, String query) {
    final tabChanged = _selectedIndex != 1;
    setState(() {
      _searchTokenCounter++;
      _searchRequest = SearchRequest(
        scope: scope,
        query: query,
        token: _searchTokenCounter,
      );
      if (tabChanged) {
        _selectedIndex = 1;
      }
    });
    if (tabChanged) {
      _tabAnimController.forward(from: 0.0);
    }
  }

  void _openSettings() => _selectTab(4);

  void _openExplore() => _selectTab(0);

  int _activeDownloadCount() {
    return widget.deps.store.downloads
        .where((t) =>
            t.status == DownloadStatus.downloading ||
            t.status == DownloadStatus.queued)
        .length;
  }

  Widget _buildTabContent(List<Widget> pages, BuildContext context) {
    return AnimatedBuilder(
      animation: _tabAnimCurve,
      builder: (context, child) {
        final t = MediaQuery.disableAnimationsOf(context)
            ? 1.0
            : _tabAnimCurve.value;
        return Opacity(
          opacity: 0.88 + 0.12 * t,
          child: Transform.scale(
            scale: 0.992 + 0.008 * t,
            child: child,
          ),
        );
      },
      child: IndexedStack(
        index: _selectedIndex,
        children: [
          for (var i = 0; i < pages.length; i++)
            TickerMode(
              enabled: i == _selectedIndex,
              child: ExcludeFocus(
                excluding: i != _selectedIndex,
                child: RepaintBoundary(child: pages[i]),
              ),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final activeDownloads = _activeDownloadCount();
    final toggleTooltip = isDark ? '切换浅色模式' : '切换深色模式';

    final pages = [
      ExploreScreen(
        deps: widget.deps,
        onSearchTag: _navigateToTagSearch,
        onSearchScope: _navigateToScopedSearch,
        onOpenSettings: _openSettings,
      ),
      SearchScreen(
        deps: widget.deps,
        externalRequest: _searchRequest,
        onSearchTag: _navigateToTagSearch,
        onSearchScope: _navigateToScopedSearch,
        onOpenSettings: _openSettings,
      ),
      LibraryScreen(
        deps: widget.deps,
        onSearchTag: _navigateToTagSearch,
        onSearchScope: _navigateToScopedSearch,
        onOpenSettings: _openSettings,
        onExplore: _openExplore,
      ),
      DownloadsScreen(
        deps: widget.deps,
        onSearchTag: _navigateToTagSearch,
        onSearchScope: _navigateToScopedSearch,
        onOpenSettings: _openSettings,
        onExplore: _openExplore,
      ),
      SettingsScreen(deps: widget.deps),
    ];

    return LayoutBuilder(
      builder: (context, constraints) {
        final sizeClass = Md3Breakpoints.ofWidth(constraints.maxWidth);
        final useSidebar =
            !sizeClass.isCompact && !widget.deps.store.floatingNavBar;
        final isExpanded = _railExpandedOverride ?? sizeClass.isLargeOrWider;

        final dock = PrismNavigationDock(
          destinations: [
            for (var i = 0; i < _destinationSpecs.length; i++)
              PrismDockDestination(
                icon: _destinationSpecs[i].icon,
                selectedIcon: _destinationSpecs[i].selectedIcon,
                label: _destinationSpecs[i].label,
                badgeCount: i == 3 ? activeDownloads : 0,
              ),
          ],
          selectedIndex: _selectedIndex,
          onSelected: _selectTab,
        );

        final bottomOffset = PrismNavigationDock.bottomMargin +
            MediaQuery.paddingOf(context).bottom;
        final snackBarBottomInset = useSidebar
            ? MD3Spacing.space250
            : (PrismNavigationDock.barHeight +
                  PrismNavigationDock.bottomMargin +
                  MD3Spacing.space200);

        return Theme(
          data: theme.copyWith(
            snackBarTheme: theme.snackBarTheme.copyWith(
              behavior: SnackBarBehavior.floating,
              insetPadding: EdgeInsetsDirectional.fromSTEB(
                MD3Spacing.space200,
                0,
                MD3Spacing.space200,
                snackBarBottomInset,
              ).resolve(Directionality.of(context)),
            ),
          ),
          child: Scaffold(
            body: Row(
              children: [
                if (useSidebar) ...[
                  PrismSidebar(
                    destinations: [
                      for (var i = 0; i < _destinationSpecs.length; i++)
                        PrismSidebarDestination(
                          icon: _destinationSpecs[i].icon,
                          selectedIcon: _destinationSpecs[i].selectedIcon,
                          label: _destinationSpecs[i].label,
                          badgeCount: i == 3 ? activeDownloads : 0,
                        ),
                    ],
                    selectedIndex: _selectedIndex,
                    expanded: isExpanded,
                    onSelected: _selectTab,
                    onToggle: () {
                      setState(() {
                        _railExpandedOverride = !isExpanded;
                      });
                    },
                    footerBuilder: (ctx, progress) {
                      final showFull = progress > 0.72;
                      final iconWidget = Icon(
                        isDark
                            ? Icons.light_mode_rounded
                            : Icons.dark_mode_rounded,
                      );
                      if (showFull) {
                        return Opacity(
                          opacity: ((progress - 0.72) / 0.28).clamp(0.0, 1.0),
                          child: OutlinedButton.icon(
                            key: const Key('theme_mode_toggle_button'),
                            onPressed: () =>
                                widget.deps.store.toggleDarkLightMode(
                              theme.brightness,
                            ),
                            icon: iconWidget,
                            label: Text(isDark ? '切换浅色' : '切换深色'),
                          ),
                        );
                      }
                      return Center(
                        child: IconButton(
                          key: const Key('theme_mode_toggle_button'),
                          tooltip: toggleTooltip,
                          onPressed: () =>
                              widget.deps.store.toggleDarkLightMode(
                            theme.brightness,
                          ),
                          icon: iconWidget,
                        ),
                      );
                    },
                  ),
                  const VerticalDivider(width: 1),
                ],
                Expanded(
                  child: Stack(
                    children: [
                      Positioned.fill(
                        child: PrismBottomInsetScope(
                          inset: useSidebar
                              ? 0
                              : PrismNavigationDock.insetOf(context),
                          child: _buildTabContent(pages, context),
                        ),
                      ),
                      if (!useSidebar)
                        PositionedDirectional(
                          start: Md3Spacing.s16,
                          end: Md3Spacing.s16,
                          bottom: bottomOffset,
                          child: sizeClass.isCompact
                              ? Center(child: dock)
                              : Center(
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Flexible(child: dock),
                                      const SizedBox(width: Md3Spacing.s12),
                                      PrismGlassActionOrb(
                                        key: const Key(
                                          'theme_mode_toggle_button',
                                        ),
                                        tooltip: toggleTooltip,
                                        onPressed: () => widget.deps.store
                                            .toggleDarkLightMode(
                                          theme.brightness,
                                        ),
                                        icon: AnimatedSwitcher(
                                          duration: MD3Motion.resolveDuration(
                                            context,
                                            MD3Duration.short3,
                                          ),
                                          child: Icon(
                                            isDark
                                                ? Icons.light_mode_rounded
                                                : Icons.dark_mode_rounded,
                                            key: ValueKey<bool>(isDark),
                                            color: theme.colorScheme.onSurface,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
